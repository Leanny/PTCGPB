/* RegionCap.dll
   Copies one client rectangle of a window into a caller-owned 32bpp BGRA buffer.
   Exports stay HC_Copy and HC_Last: AutoHotkey already calls those names.

   Two GPU capture paths:
   1. Windows.Graphics.Capture (WGC), the primary path. It captures the window as
      DWM composes it, including child windows owned by other processes that present
      their own swapchains.
   2. DwmGetDxSharedSurface, the fallback. It reads the top-level redirection surface only.
      On some GPU/driver setups the emulator's child swapchain is never drawn into that surface,
      so this path returns MuMu's blank placeholder while still reporting success.
*/
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <d3d11_4.h>
#include <dxgi.h>
#include <dwmapi.h>
#include <roapi.h>
#include <stdint.h>

#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Graphics.h>
#include <winrt/Windows.Graphics.Capture.h>
#include <winrt/Windows.Graphics.DirectX.h>
#include <winrt/Windows.Graphics.DirectX.Direct3D11.h>
#include <windows.graphics.capture.interop.h>
#include <windows.graphics.directx.direct3d11.interop.h>

namespace wgc = winrt::Windows::Graphics::Capture;
namespace wdx = winrt::Windows::Graphics::DirectX;
namespace wd3d = winrt::Windows::Graphics::DirectX::Direct3D11;

static int g_last = 0;
static int g_mode = 0; /* 1 = WGC, 2 = DWM shared surface */

/* ---------------------------------------------------------------- helpers */

static int copy_out(ID3D11DeviceContext *ctx, ID3D11Texture2D *stage, int w, int h, void *dst, int dstStride)
{
    D3D11_MAPPED_SUBRESOURCE map;
    if (FAILED(ctx->Map(stage, 0, D3D11_MAP_READ, 0, &map)))
        return 0;
    const unsigned char *src = (const unsigned char *)map.pData;
    unsigned char *out = (unsigned char *)dst;
    for (int row = 0; row < h; row++)
        memcpy(out + (size_t)row * dstStride, src + (size_t)row * map.RowPitch, (size_t)w * 4);
    ctx->Unmap(stage, 0);
    return 1;
}

static int ensure_stage(ID3D11Device *dev, const D3D11_TEXTURE2D_DESC &like, int w, int h,
                        ID3D11Texture2D **stage, int *sw, int *sh)
{
    if (*stage && *sw == w && *sh == h)
        return 1;
    if (*stage)
    {
        (*stage)->Release();
        *stage = NULL;
    }
    D3D11_TEXTURE2D_DESC sd = like;
    sd.Width = w;
    sd.Height = h;
    sd.MipLevels = 1;
    sd.ArraySize = 1;
    sd.SampleDesc.Count = 1;
    sd.SampleDesc.Quality = 0;
    sd.Usage = D3D11_USAGE_STAGING;
    sd.BindFlags = 0;
    sd.CPUAccessFlags = D3D11_CPU_ACCESS_READ;
    sd.MiscFlags = 0;
    if (FAILED(dev->CreateTexture2D(&sd, NULL, stage)))
        return 0;
    *sw = w;
    *sh = h;
    return 1;
}

/* Offset of the client origin inside a capture whose top-left is at (left, top) on screen. */
static void client_offset(HWND hwnd, LONG left, LONG top, int *ox, int *oy)
{
    POINT origin = {0, 0};
    ClientToScreen(hwnd, &origin);
    *ox = origin.x - left;
    *oy = origin.y - top;
}

/* ------------------------------------------------- Windows.Graphics.Capture */

/* WGC only produces a frame when the window's content changes, and a frame pool whose
   buffers are all held drops new frames. Draining the pool only inside HC_Copy therefore
   left stale frames queued between calls: the pool filled up, the frame for the screen
   the game actually settled on was dropped, and once that screen stopped animating
   (a popup, the boot screen) no newer frame ever came. Instead, FrameArrived drains the
   pool on a WGC worker thread as frames are produced and keeps only the newest one, so
   a free buffer is always available and g_wLatest always matches what is on screen. */

static bool g_rtInit = false;
static bool g_wgcUnsupported = false;
static HWND g_wHwnd = NULL;
static ID3D11Device *g_wDev = NULL;
static ID3D11DeviceContext *g_wCtx = NULL; /* used on the caller's thread only */
static wd3d::IDirect3DDevice g_wRtDev{nullptr};
static wgc::GraphicsCaptureItem g_wItem{nullptr};
static wgc::Direct3D11CaptureFramePool g_wPool{nullptr};
static wgc::GraphicsCaptureSession g_wSession{nullptr};
static ID3D11Texture2D *g_wStage = NULL;
static int g_wSw = 0, g_wSh = 0;
static volatile LONG g_wClosed = 0;

static SRWLOCK g_wLock = SRWLOCK_INIT;
static wgc::Direct3D11CaptureFrame g_wLatest{nullptr};        /* guarded by g_wLock */
static LONG g_wGen = 0;                                       /* guarded by g_wLock; bumped per session */
static winrt::Windows::Graphics::SizeInt32 g_wPoolSize{0, 0}; /* touched by FrameArrived only */

static const int WGC_BUFFERS = 3;

static void wgc_stop()
{
    wgc::Direct3D11CaptureFrame old{nullptr};
    AcquireSRWLockExclusive(&g_wLock);
    g_wGen++; /* a FrameArrived still in flight for the old session drops its frame */
    old = g_wLatest;
    g_wLatest = nullptr;
    ReleaseSRWLockExclusive(&g_wLock);
    try
    {
        if (old)
            old.Close();
        if (g_wSession)
            g_wSession.Close();
        if (g_wPool)
            g_wPool.Close();
    }
    catch (...)
    {
    }
    g_wSession = nullptr;
    g_wPool = nullptr;
    g_wItem = nullptr;
    g_wRtDev = nullptr;
    if (g_wStage)
    {
        g_wStage->Release();
        g_wStage = NULL;
    }
    if (g_wCtx)
    {
        g_wCtx->Release();
        g_wCtx = NULL;
    }
    if (g_wDev)
    {
        g_wDev->Release();
        g_wDev = NULL;
    }
    g_wSw = g_wSh = 0;
    g_wHwnd = NULL;
    g_wClosed = 0;
}

/* Runs on a WGC worker thread (free-threaded pool). Never touches g_wCtx. */
static void wgc_on_frame(wgc::Direct3D11CaptureFramePool const &pool, LONG gen, wd3d::IDirect3DDevice const &rtDev)
{
    try
    {
        wgc::Direct3D11CaptureFrame newest{nullptr};
        for (;;)
        {
            auto f = pool.TryGetNextFrame();
            if (!f)
                break;
            if (newest)
                newest.Close();
            newest = f;
        }
        if (!newest)
            return;
        auto size = newest.ContentSize();

        wgc::Direct3D11CaptureFrame old{nullptr};
        AcquireSRWLockExclusive(&g_wLock);
        if (gen == g_wGen)
        {
            old = g_wLatest;
            g_wLatest = newest;
        }
        else
            old = newest; /* session already stopped */
        ReleaseSRWLockExclusive(&g_wLock);
        if (old)
            old.Close();

        /* Window was resized: rebuild the pool so later frames are not cropped. */
        if (gen == g_wGen && (size.Width != g_wPoolSize.Width || size.Height != g_wPoolSize.Height))
        {
            g_wPoolSize = size;
            pool.Recreate(rtDev, wdx::DirectXPixelFormat::B8G8R8A8UIntNormalized, WGC_BUFFERS, size);
        }
    }
    catch (...)
    {
    }
}

static int wgc_start(HWND hwnd)
{
    wgc_stop();
    if (!g_rtInit)
    {
        /* The AutoHotkey thread may already be an STA; that is fine for a free-threaded pool. */
        RoInitialize(RO_INIT_MULTITHREADED);
        g_rtInit = true;
    }
    try
    {
        if (!wgc::GraphicsCaptureSession::IsSupported())
        {
            g_wgcUnsupported = true;
            return 0;
        }

        D3D_FEATURE_LEVEL fl;
        if (FAILED(D3D11CreateDevice(NULL, D3D_DRIVER_TYPE_HARDWARE, NULL, D3D11_CREATE_DEVICE_BGRA_SUPPORT,
                                     NULL, 0, D3D11_SDK_VERSION, &g_wDev, &fl, &g_wCtx)))
            return 0;
        /* WGC uses the device from its own threads; serialize it against ours. */
        ID3D11Multithread *mt = NULL;
        if (SUCCEEDED(g_wCtx->QueryInterface(__uuidof(ID3D11Multithread), (void **)&mt)))
        {
            mt->SetMultithreadProtected(TRUE);
            mt->Release();
        }

        IDXGIDevice *dxgi = NULL;
        if (FAILED(g_wDev->QueryInterface(__uuidof(IDXGIDevice), (void **)&dxgi)))
            return 0;
        winrt::com_ptr<::IInspectable> insp;
        HRESULT hr = CreateDirect3D11DeviceFromDXGIDevice(dxgi, insp.put());
        dxgi->Release();
        if (FAILED(hr))
            return 0;
        g_wRtDev = insp.as<wd3d::IDirect3DDevice>();

        auto interop = winrt::get_activation_factory<wgc::GraphicsCaptureItem, IGraphicsCaptureItemInterop>();
        hr = interop->CreateForWindow(hwnd, winrt::guid_of<wgc::GraphicsCaptureItem>(), winrt::put_abi(g_wItem));
        if (FAILED(hr) || !g_wItem)
            return 0;
        g_wItem.Closed([](auto &&, auto &&)
                       { InterlockedExchange(&g_wClosed, 1); });

        auto size = g_wItem.Size();
        g_wPoolSize = size;
        g_wPool = wgc::Direct3D11CaptureFramePool::CreateFreeThreaded(
            g_wRtDev, wdx::DirectXPixelFormat::B8G8R8A8UIntNormalized, WGC_BUFFERS, size);

        AcquireSRWLockShared(&g_wLock);
        LONG gen = g_wGen;
        ReleaseSRWLockShared(&g_wLock);
        g_wPool.FrameArrived([gen, rtDev = g_wRtDev](auto &&pool, auto &&)
                             { wgc_on_frame(pool, gen, rtDev); });

        g_wSession = g_wPool.CreateCaptureSession(g_wItem);
        try
        {
            g_wSession.IsCursorCaptureEnabled(false);
        }
        catch (...)
        {
        }
        try
        {
            g_wSession.IsBorderRequired(false);
        }
        catch (...)
        {
        } /* Windows 11: no yellow frame */
        g_wSession.StartCapture();
        g_wHwnd = hwnd;
        return 1;
    }
    catch (...)
    {
        wgc_stop();
        return 0;
    }
}

static int wgc_copy(HWND hwnd, int x, int y, int w, int h, void *dst, int dstStride)
{
    if (g_wgcUnsupported)
    {
        g_last = 10;
        return 0;
    }
    if (hwnd != g_wHwnd || g_wClosed || !g_wSession)
    {
        if (!wgc_start(hwnd))
        {
            g_last = 11;
            return 0;
        }
    }
    /* First frame after StartCapture usually arrives within one composition pass. */
    DWORD start = GetTickCount();
    for (;;)
    {
        AcquireSRWLockShared(&g_wLock);
        bool have = (bool)g_wLatest;
        ReleaseSRWLockShared(&g_wLock);
        if (have)
            break;
        if (GetTickCount() - start >= 500)
        {
            g_last = 12;
            return 0;
        }
        Sleep(5);
    }
    /* A window capture starts at the window's visible frame bounds (no invisible resize border). */
    RECT fb;
    if (FAILED(DwmGetWindowAttribute(hwnd, DWMWA_EXTENDED_FRAME_BOUNDS, &fb, sizeof(fb))))
        GetWindowRect(hwnd, &fb);
    int ox, oy;
    client_offset(hwnd, fb.left, fb.top, &ox, &oy);
    int sx = x + ox, sy = y + oy;

    /* Hold the lock until Map() returns: once the frame is closed, WGC may reuse its
       surface, so the GPU copy out of it must finish first. */
    int rc = 0;
    AcquireSRWLockExclusive(&g_wLock);
    try
    {
        if (!g_wLatest)
            g_last = 12;
        else
        {
            auto size = g_wLatest.ContentSize();
            auto access = g_wLatest.Surface().as<::Windows::Graphics::DirectX::Direct3D11::IDirect3DDxgiInterfaceAccess>();
            winrt::com_ptr<ID3D11Texture2D> tex;
            D3D11_TEXTURE2D_DESC td;
            if (FAILED(access->GetInterface(__uuidof(ID3D11Texture2D), tex.put_void())))
                g_last = 12;
            else
            {
                tex->GetDesc(&td);
                int fw = size.Width < (int)td.Width ? size.Width : (int)td.Width;
                int fh = size.Height < (int)td.Height ? size.Height : (int)td.Height;
                if (sx < 0 || sy < 0 || sx + w > fw || sy + h > fh)
                    g_last = 13;
                else if (!ensure_stage(g_wDev, td, w, h, &g_wStage, &g_wSw, &g_wSh))
                    g_last = 14;
                else
                {
                    D3D11_BOX box = {(UINT)sx, (UINT)sy, 0, (UINT)(sx + w), (UINT)(sy + h), 1};
                    g_wCtx->CopySubresourceRegion(g_wStage, 0, 0, 0, 0, tex.get(), 0, &box);
                    if (copy_out(g_wCtx, g_wStage, w, h, dst, dstStride))
                        rc = 1;
                    else
                        g_last = 15;
                }
            }
        }
    }
    catch (...)
    {
        g_last = 12;
    }
    ReleaseSRWLockExclusive(&g_wLock);
    return rc;
}

/* ------------------------------------------------ DwmGetDxSharedSurface */

typedef BOOL(WINAPI *PFN_GetSurf)(HWND, HANDLE *, LUID *, ULONG *, ULONG *, ULONGLONG *);

static PFN_GetSurf pGetSurf = NULL;
static ID3D11Device *g_dev = NULL;
static ID3D11DeviceContext *g_ctx = NULL;
static ID3D11Texture2D *g_shared = NULL;
static ID3D11Texture2D *g_stage = NULL;
static HANDLE g_handle = NULL;
static LUID g_luid = {};
static int g_sw = 0, g_sh = 0;

static void drop_shared()
{
    if (g_shared)
    {
        g_shared->Release();
        g_shared = NULL;
    }
    g_handle = NULL;
}

static void drop_all()
{
    drop_shared();
    if (g_stage)
    {
        g_stage->Release();
        g_stage = NULL;
    }
    g_sw = g_sh = 0;
    if (g_ctx)
    {
        g_ctx->Release();
        g_ctx = NULL;
    }
    if (g_dev)
    {
        g_dev->Release();
        g_dev = NULL;
    }
}

static int ensure_device(LUID luid)
{
    if (g_dev && g_luid.LowPart == luid.LowPart && g_luid.HighPart == luid.HighPart)
        return 1;
    drop_all();
    IDXGIFactory1 *factory = NULL;
    if (FAILED(CreateDXGIFactory1(__uuidof(IDXGIFactory1), (void **)&factory)))
        return 0;
    IDXGIAdapter1 *adapter = NULL;
    IDXGIAdapter1 *chosen = NULL;
    for (UINT i = 0; factory->EnumAdapters1(i, &adapter) != DXGI_ERROR_NOT_FOUND; i++)
    {
        DXGI_ADAPTER_DESC1 desc;
        adapter->GetDesc1(&desc);
        if (!chosen && desc.AdapterLuid.LowPart == luid.LowPart && desc.AdapterLuid.HighPart == luid.HighPart)
            chosen = adapter;
        else
            adapter->Release();
    }
    factory->Release();
    if (!chosen)
        return 0;
    D3D_FEATURE_LEVEL fl;
    HRESULT hr = D3D11CreateDevice(chosen, D3D_DRIVER_TYPE_UNKNOWN, NULL,
                                   D3D11_CREATE_DEVICE_BGRA_SUPPORT, NULL, 0, D3D11_SDK_VERSION,
                                   &g_dev, &fl, &g_ctx);
    chosen->Release();
    if (FAILED(hr))
        return 0;
    g_luid = luid;
    return 1;
}

static int dwm_copy(HWND hwnd, int x, int y, int w, int h, void *dst, int dstStride)
{
    if (!pGetSurf)
    {
        pGetSurf = (PFN_GetSurf)GetProcAddress(GetModuleHandleA("user32.dll"), "DwmGetDxSharedSurface");
        if (!pGetSurf)
        {
            g_last = 2;
            return 0;
        }
    }
    HANDLE surface = NULL;
    LUID luid = {};
    ULONG fmt = 0, present = 0;
    ULONGLONG update = 0;
    if (!pGetSurf(hwnd, &surface, &luid, &fmt, &present, &update) || !surface)
    {
        g_last = 3;
        return 0;
    }
    if (!ensure_device(luid))
    {
        g_last = 4;
        return 0;
    }
    if (surface != g_handle)
    {
        drop_shared();
        HRESULT hr = g_dev->OpenSharedResource(surface, __uuidof(ID3D11Texture2D), (void **)&g_shared);
        if (FAILED(hr) || !g_shared)
        {
            g_last = 5;
            return 0;
        }
        g_handle = surface;
    }
    RECT wr;
    GetWindowRect(hwnd, &wr);
    int ox, oy;
    client_offset(hwnd, wr.left, wr.top, &ox, &oy);
    int sx = x + ox, sy = y + oy;
    D3D11_TEXTURE2D_DESC td;
    g_shared->GetDesc(&td);
    if (sx < 0 || sy < 0 || sx + w > (int)td.Width || sy + h > (int)td.Height)
    {
        g_last = 6;
        return 0;
    }
    if (!ensure_stage(g_dev, td, w, h, &g_stage, &g_sw, &g_sh))
    {
        g_last = 7;
        return 0;
    }
    IDXGIKeyedMutex *mutex = NULL;
    g_shared->QueryInterface(__uuidof(IDXGIKeyedMutex), (void **)&mutex);
    if (mutex)
        mutex->AcquireSync(0, 8);
    D3D11_BOX box = {(UINT)sx, (UINT)sy, 0, (UINT)(sx + w), (UINT)(sy + h), 1};
    g_ctx->CopySubresourceRegion(g_stage, 0, 0, 0, 0, g_shared, 0, &box);
    if (mutex)
    {
        mutex->ReleaseSync(0);
        mutex->Release();
    }
    if (!copy_out(g_ctx, g_stage, w, h, dst, dstStride))
    {
        g_last = 8;
        return 0;
    }
    return 1;
}

/* ---------------------------------------------------------------- exports */

/* HC_Last codes: 0 ok; 1 bad args; 2-8 DWM path; 10-15 WGC path (reported only if DWM also failed). */
extern "C" __declspec(dllexport) int HC_Copy(HWND hwnd, int x, int y, int w, int h, void *dst, int dstStride)
{
    g_last = 1;
    if (!hwnd || !dst || w < 2 || h < 2 || dstStride < w * 4)
        return 0;
    if (wgc_copy(hwnd, x, y, w, h, dst, dstStride))
    {
        g_mode = 1;
        g_last = 0;
        return 1;
    }
    int wgcErr = g_last;
    if (dwm_copy(hwnd, x, y, w, h, dst, dstStride))
    {
        g_mode = 2;
        g_last = 0;
        return 1;
    }
    if (g_last == 1)
        g_last = wgcErr;
    g_mode = 0;
    return 0;
}

extern "C" __declspec(dllexport) int HC_Last() { return g_last; }

/* Which path served the last successful HC_Copy: 1 = WGC, 2 = DWM surface, 0 = none. */
extern "C" __declspec(dllexport) int HC_Mode() { return g_mode; }
