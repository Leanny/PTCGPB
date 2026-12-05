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
static int g_mode = 0;  /* 1 = WGC, 2 = DWM shared surface */
static int g_force = 0; /* HC_SetMode: 0 = WGC then DWM, 1 = WGC only, 2 = DWM only */

/* WGC stage telemetry for hang diagnosis (HC_Stage / HC_Diag).
   Stages in wgc_copy: 1 enter, 2 shared_ok, 3 start_begin, 4 start_ok, 5 frame_wait,
   6 have_frame, 7 exclusive_wait, 8 exclusive_ok, 9 copy, 10 done;
   fail: 11 shared_to, 12 start_fail, 13 no_frame, 14 exclusive_to, 15 copy_fail, 16 bounds/fmt.
   FrameArrived: 20 enter, 21 drained, 22 locked, 23 done, 24 lock_to. */
static volatile LONG g_wStageCode = 0;
static volatile LONG g_wStageMs = 0;     /* elapsed ms for the last HC_Copy (WGC path) */
static volatile LONG g_frameArrived = 0; /* FrameArrived callbacks since last session start */
static ULONGLONG g_copyTick = 0;

static void stage_set(int s)
{
    InterlockedExchange(&g_wStageCode, s);
    if (g_copyTick)
        InterlockedExchange(&g_wStageMs, (LONG)(GetTickCount64() - g_copyTick));
}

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

/* The staging texture must match the source format too: CopySubresourceRegion between
   incompatible formats is silently dropped, leaving stale pixels that copy_out reports as success. */
static int ensure_stage(ID3D11Device *dev, const D3D11_TEXTURE2D_DESC &like, int w, int h,
                        ID3D11Texture2D **stage, int *sw, int *sh, DXGI_FORMAT *sf)
{
    if (*stage && *sw == w && *sh == h && *sf == like.Format)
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
    *sf = like.Format;
    return 1;
}

/* copy_out writes 4 bytes per pixel in B,G,R,A order, and a multisampled texture cannot be
   copied into a single-sample staging texture. */
static bool is_readable(const D3D11_TEXTURE2D_DESC &td)
{
    if (td.SampleDesc.Count != 1)
        return false;
    DXGI_FORMAT f = td.Format;
    return f == DXGI_FORMAT_B8G8R8A8_UNORM || f == DXGI_FORMAT_B8G8R8A8_UNORM_SRGB ||
           f == DXGI_FORMAT_B8G8R8A8_TYPELESS || f == DXGI_FORMAT_B8G8R8X8_UNORM ||
           f == DXGI_FORMAT_B8G8R8X8_UNORM_SRGB || f == DXGI_FORMAT_B8G8R8X8_TYPELESS;
}

/* A removed device (driver reset, TDR) fails every Map from then on: callers rebuild it. */
static bool device_lost(ID3D11Device *dev)
{
    return dev && FAILED(dev->GetDeviceRemovedReason());
}

/* Offset of the client origin inside a capture whose top-left is at (left, top) on screen.
   Fails when the window is gone; the caller must not use the offset then. */
static bool client_offset(HWND hwnd, LONG left, LONG top, int *ox, int *oy)
{
    POINT origin = {0, 0};
    if (!ClientToScreen(hwnd, &origin))
        return false;
    *ox = origin.x - left;
    *oy = origin.y - top;
    return true;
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
static DXGI_FORMAT g_wSf = DXGI_FORMAT_UNKNOWN;
static winrt::event_token g_wClosedToken{};

/* Lock order: g_wResizeLock before g_wLock. Nothing that holds g_wLock takes g_wResizeLock. */
static SRWLOCK g_wLock = SRWLOCK_INIT;
static SRWLOCK g_wResizeLock = SRWLOCK_INIT;                  /* serializes pool.Recreate across FrameArrived callbacks */

/* SRWLOCK has no timed wait: spin TryAcquire so a stuck FrameArrived/Recreate cannot freeze AHK forever. */
static bool acquire_exclusive_timeout(SRWLOCK *lock, DWORD timeoutMs)
{
    DWORD start = GetTickCount();
    for (;;)
    {
        if (TryAcquireSRWLockExclusive(lock))
            return true;
        if (GetTickCount() - start >= timeoutMs)
            return false;
        Sleep(1);
    }
}

static bool acquire_shared_timeout(SRWLOCK *lock, DWORD timeoutMs)
{
    DWORD start = GetTickCount();
    for (;;)
    {
        if (TryAcquireSRWLockShared(lock))
            return true;
        if (GetTickCount() - start >= timeoutMs)
            return false;
        Sleep(1);
    }
}
static LONG g_wClosed = 0;                                    /* guarded by g_wLock */
static wgc::Direct3D11CaptureFrame g_wLatest{nullptr};        /* guarded by g_wLock */
static LONG g_wGen = 0;                                       /* guarded by g_wLock; bumped per session */
static winrt::Windows::Graphics::SizeInt32 g_wPoolSize{0, 0}; /* guarded by g_wLock */

static const int WGC_BUFFERS = 3;

static void wgc_stop()
{
    wgc::Direct3D11CaptureFrame old{nullptr};
    /* Timed: a stuck FrameArrived must not freeze HC_SetMode / wgc_start forever. */
    if (!acquire_exclusive_timeout(&g_wLock, 2000))
    {
        /* Still bump generation so a late callback drops its frame; session objects closed below. */
        InterlockedIncrement(&g_wGen);
    }
    else
    {
        g_wGen++; /* a FrameArrived or Closed still in flight for the old session is ignored */
        old = g_wLatest;
        g_wLatest = nullptr;
        g_wClosed = 0;
        ReleaseSRWLockExclusive(&g_wLock);
    }
    try
    {
        if (g_wItem && g_wClosedToken)
            g_wItem.Closed(g_wClosedToken);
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
    g_wClosedToken = {};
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
    g_wSf = DXGI_FORMAT_UNKNOWN;
    g_wHwnd = NULL;
}

/* Runs on a WGC worker thread (free-threaded pool). Never touches g_wCtx. */
static void wgc_on_frame(wgc::Direct3D11CaptureFramePool const &pool, LONG gen, wd3d::IDirect3DDevice const &rtDev)
{
    try
    {
        InterlockedExchange(&g_wStageCode, 20);
        InterlockedIncrement(&g_frameArrived);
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
        InterlockedExchange(&g_wStageCode, 21);
        auto size = newest.ContentSize();

        wgc::Direct3D11CaptureFrame old{nullptr};
        bool resized = false;
        /* The generation check and the g_wPoolSize update share one lock hold: otherwise a
           callback from a session that wgc_stop() ends in between could overwrite the pool
           size wgc_start() has just set for the next session. */
        /* Timed acquire: if HC_Copy holds exclusive across Map, drop this frame instead of
           wedging the WGC worker (and every later copy that waits on the same lock). */
        if (!acquire_exclusive_timeout(&g_wLock, 500))
        {
            newest.Close();
            InterlockedExchange(&g_wStageCode, 24); /* FrameArrived lock timeout */
            return;
        }
        InterlockedExchange(&g_wStageCode, 22);
        if (gen == g_wGen)
        {
            old = g_wLatest;
            g_wLatest = newest;
            if (size.Width != g_wPoolSize.Width || size.Height != g_wPoolSize.Height)
            {
                g_wPoolSize = size;
                resized = true;
            }
        }
        else
            old = newest; /* session already stopped */
        ReleaseSRWLockExclusive(&g_wLock);
        if (old)
            old.Close();
        InterlockedExchange(&g_wStageCode, 23);

        /* Window was resized: rebuild the pool so later frames are not cropped.
           WGC does not document that FrameArrived callbacks never overlap, so two callbacks
           that saw different sizes could rebuild in the wrong order and leave the pool at the
           older size. Rebuilds are serialized, and each one uses the newest recorded size
           instead of the size this callback saw, so the last rebuild always wins. */
        if (resized)
        {
            AcquireSRWLockExclusive(&g_wResizeLock);
            AcquireSRWLockShared(&g_wLock);
            const bool current = (gen == g_wGen);
            const auto target = g_wPoolSize;
            ReleaseSRWLockShared(&g_wLock);
            if (current && target.Width > 0 && target.Height > 0)
            {
                try
                {
                    pool.Recreate(rtDev, wdx::DirectXPixelFormat::B8G8R8A8UIntNormalized, WGC_BUFFERS, target);
                }
                catch (...)
                {
                    /* g_wPoolSize already says the pool has this size: forget it so the next frame
                       retries instead of staying cropped. A stopped session (closed pool) also
                       throws here; the generation check leaves the next session's size alone. */
                    AcquireSRWLockExclusive(&g_wLock);
                    if (gen == g_wGen && g_wPoolSize.Width == target.Width && g_wPoolSize.Height == target.Height)
                        g_wPoolSize = {0, 0};
                    ReleaseSRWLockExclusive(&g_wLock);
                }
            }
            ReleaseSRWLockExclusive(&g_wResizeLock);
        }
    }
    catch (...)
    {
    }
}

/* Builds a session into the g_w* globals. On failure the caller cleans up with wgc_stop(). */
static int wgc_open(HWND hwnd)
{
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

        /* Only wgc_stop() changes g_wGen, and it runs on this thread, so gen names this session. */
        auto size = g_wItem.Size();
        AcquireSRWLockExclusive(&g_wLock);
        g_wPoolSize = size;
        LONG gen = g_wGen;
        ReleaseSRWLockExclusive(&g_wLock);

        /* The flag is set under the lock and only for this session: a late Closed from a stopped
           session either lands before wgc_stop() clears the flag or sees a newer generation. */
        g_wClosedToken = g_wItem.Closed([gen](auto &&, auto &&)
                                        {
                                            AcquireSRWLockExclusive(&g_wLock);
                                            if (gen == g_wGen)
                                                g_wClosed = 1;
                                            ReleaseSRWLockExclusive(&g_wLock); });
        g_wPool = wgc::Direct3D11CaptureFramePool::CreateFreeThreaded(
            g_wRtDev, wdx::DirectXPixelFormat::B8G8R8A8UIntNormalized, WGC_BUFFERS, size);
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
        /* WGC is used only where the yellow capture border can be turned off (Windows 11).
           Windows 10 throws here; it is treated as unsupported and HC_Copy falls back to DWM.
           This runs before StartCapture, so the border never shows. */
        try
        {
            g_wSession.IsBorderRequired(false);
        }
        catch (...)
        {
            g_wgcUnsupported = true;
            return 0;
        }
        g_wSession.StartCapture();
        g_wHwnd = hwnd;
        return 1;
    }
    catch (...)
    {
        return 0;
    }
}

static int wgc_start(HWND hwnd)
{
    stage_set(3);
    wgc_stop();
    InterlockedExchange(&g_frameArrived, 0);
    if (!g_rtInit)
    {
        /* The AutoHotkey thread may already be an STA; that is fine for a free-threaded pool. */
        RoInitialize(RO_INIT_MULTITHREADED);
        g_rtInit = true;
    }
    if (wgc_open(hwnd))
    {
        stage_set(4);
        return 1;
    }
    wgc_stop(); /* one cleanup path for every failure, so no half-built session stays behind */
    return 0;
}

static int wgc_copy(HWND hwnd, int x, int y, int w, int h, void *dst, int dstStride)
{
    g_copyTick = GetTickCount64();
    stage_set(1);
    if (g_wgcUnsupported)
    {
        g_last = 10;
        stage_set(12);
        return 0;
    }
    if (!acquire_shared_timeout(&g_wLock, 1000))
    {
        g_last = 19; /* lock timeout */
        stage_set(11);
        return 0;
    }
    const bool closed = (g_wClosed != 0);
    ReleaseSRWLockShared(&g_wLock);
    stage_set(2);
    if (hwnd != g_wHwnd || closed || !g_wSession)
    {
        if (!wgc_start(hwnd))
        {
            g_last = 11;
            stage_set(12);
            return 0;
        }
    }
    /* First frame after StartCapture usually arrives within one composition pass. */
    stage_set(5);
    DWORD start = GetTickCount();
    for (;;)
    {
        if (!acquire_shared_timeout(&g_wLock, 1000))
        {
            g_last = 19;
            stage_set(11);
            return 0;
        }
        bool have = (bool)g_wLatest;
        ReleaseSRWLockShared(&g_wLock);
        if (have)
            break;
        if (GetTickCount() - start >= 500)
        {
            g_last = 12;
            stage_set(13);
            return 0;
        }
        Sleep(5);
    }
    stage_set(6);
    /* A window capture starts at the window's visible frame bounds (no invisible resize border). */
    RECT fb;
    int ox, oy;
    if ((FAILED(DwmGetWindowAttribute(hwnd, DWMWA_EXTENDED_FRAME_BOUNDS, &fb, sizeof(fb))) &&
         !GetWindowRect(hwnd, &fb)) ||
        !client_offset(hwnd, fb.left, fb.top, &ox, &oy))
    {
        g_last = 17;
        stage_set(16);
        return 0;
    }
    /* 64-bit so that no x/y/w/h the caller passes can overflow the bounds checks. */
    int64_t sx = (int64_t)x + ox, sy = (int64_t)y + oy;

    /* Take the frame out under the lock, Copy+Map unlocked (avoids FrameArrived deadlock on
       Win10/MuMu), then put it back if nothing newer arrived so static screens can be re-read. */
    int rc = 0;
    stage_set(7);
    if (!acquire_exclusive_timeout(&g_wLock, 1500))
    {
        /* Do not leave a wedged WGC session selected: next call can try DWM after HC_SetMode(2). */
        g_last = 19;
        stage_set(14);
        return 0;
    }
    stage_set(8);
    wgc::Direct3D11CaptureFrame frame{nullptr};
    winrt::com_ptr<ID3D11Texture2D> tex;
    D3D11_TEXTURE2D_DESC td{};
    int64_t fw = 0, fh = 0;
    ID3D11Device *dev = g_wDev;
    ID3D11DeviceContext *ctx = g_wCtx;
    bool have = false;
    try
    {
        if (g_wLatest)
        {
            frame = g_wLatest;
            g_wLatest = nullptr;
            auto size = frame.ContentSize();
            auto access = frame.Surface().as<::Windows::Graphics::DirectX::Direct3D11::IDirect3DDxgiInterfaceAccess>();
            if (SUCCEEDED(access->GetInterface(__uuidof(ID3D11Texture2D), tex.put_void())))
            {
                tex->GetDesc(&td);
                fw = size.Width < (int)td.Width ? size.Width : (int)td.Width;
                fh = size.Height < (int)td.Height ? size.Height : (int)td.Height;
                have = true;
            }
            else
                g_last = 12;
        }
        else
            g_last = 12;
    }
    catch (...)
    {
        g_last = 12;
        have = false;
        tex = nullptr;
        frame = nullptr;
    }
    ReleaseSRWLockExclusive(&g_wLock);

    if (!have)
    {
        if (frame)
        {
            /* Put an unusable frame back only if the slot is still empty; else close it. */
            if (acquire_exclusive_timeout(&g_wLock, 500))
            {
                if (!g_wLatest)
                    g_wLatest = frame;
                else
                    frame.Close();
                frame = nullptr;
                ReleaseSRWLockExclusive(&g_wLock);
            }
            else
                frame.Close();
        }
        if (g_wStageCode < 11)
            stage_set(15);
        return 0;
    }

    try
    {
        if (!is_readable(td))
        {
            g_last = 18;
            stage_set(16);
        }
        else if (sx < 0 || sy < 0 || sx + w > fw || sy + h > fh)
        {
            g_last = 13;
            stage_set(16);
        }
        else if (!ensure_stage(dev, td, w, h, &g_wStage, &g_wSw, &g_wSh, &g_wSf))
        {
            g_last = 14;
            stage_set(15);
        }
        else
        {
            stage_set(9);
            D3D11_BOX box = {(UINT)sx, (UINT)sy, 0, (UINT)(sx + w), (UINT)(sy + h), 1};
            ctx->CopySubresourceRegion(g_wStage, 0, 0, 0, 0, tex.get(), 0, &box);
            tex = nullptr;
            if (device_lost(dev))
            {
                if (frame)
                    frame.Close();
                wgc_stop();
                g_last = 16;
                stage_set(15);
                return 0;
            }
            if (copy_out(ctx, g_wStage, w, h, dst, dstStride))
            {
                rc = 1;
                stage_set(10);
            }
            else
            {
                g_last = 15;
                stage_set(15);
            }
        }
    }
    catch (...)
    {
        g_last = 12;
        stage_set(15);
    }

    /* Re-cache for the next HC_Copy when the screen has not produced a newer frame. */
    if (frame)
    {
        if (acquire_exclusive_timeout(&g_wLock, 500))
        {
            if (!g_wLatest)
                g_wLatest = frame;
            else
                frame.Close();
            frame = nullptr;
            ReleaseSRWLockExclusive(&g_wLock);
        }
        else
            frame.Close();
    }
    if (!rc && device_lost(dev))
    {
        wgc_stop();
        g_last = 16;
        stage_set(15);
    }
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
static DXGI_FORMAT g_sf = DXGI_FORMAT_UNKNOWN;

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
    g_sf = DXGI_FORMAT_UNKNOWN;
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

/* Records a DWM-path failure. On a removed device it also drops the device, which
   ensure_device() would otherwise keep reusing because the adapter LUID has not changed. */
static int dwm_fail(int code)
{
    if (device_lost(g_dev))
    {
        drop_all();
        code = 21;
    }
    g_last = code;
    return 0;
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
            return dwm_fail(5);
        g_handle = surface;
    }
    RECT wr;
    int ox, oy;
    if (!GetWindowRect(hwnd, &wr) || !client_offset(hwnd, wr.left, wr.top, &ox, &oy))
    {
        g_last = 22;
        return 0;
    }
    /* 64-bit so that no x/y/w/h the caller passes can overflow the bounds checks. */
    int64_t sx = (int64_t)x + ox, sy = (int64_t)y + oy;
    D3D11_TEXTURE2D_DESC td;
    g_shared->GetDesc(&td);
    /* An HDR / advanced-color surface is 64bpp: copying w*4 bytes per row would return garbage as success. */
    if (!is_readable(td))
    {
        g_last = 9;
        return 0;
    }
    if (sx < 0 || sy < 0 || sx + w > (int64_t)td.Width || sy + h > (int64_t)td.Height)
    {
        g_last = 6;
        return 0;
    }
    if (!ensure_stage(g_dev, td, w, h, &g_stage, &g_sw, &g_sh, &g_sf))
        return dwm_fail(7);
    /* Redirection surfaces usually have no keyed mutex; when one does, copy only while holding it.
       AcquireSync reports WAIT_TIMEOUT and WAIT_ABANDONED as success codes, so FAILED() misses them.
       WAIT_ABANDONED does acquire the mutex (it must be released) but leaves the surface inconsistent. */
    IDXGIKeyedMutex *mutex = NULL;
    g_shared->QueryInterface(__uuidof(IDXGIKeyedMutex), (void **)&mutex);
    if (mutex)
    {
        HRESULT hr = mutex->AcquireSync(0, 8);
        if (hr != S_OK)
        {
            if (hr == (HRESULT)WAIT_ABANDONED)
                mutex->ReleaseSync(0);
            mutex->Release();
            return dwm_fail(20);
        }
    }
    D3D11_BOX box = {(UINT)sx, (UINT)sy, 0, (UINT)(sx + w), (UINT)(sy + h), 1};
    g_ctx->CopySubresourceRegion(g_stage, 0, 0, 0, 0, g_shared, 0, &box);
    if (mutex)
    {
        mutex->ReleaseSync(0);
        mutex->Release();
    }
    if (!copy_out(g_ctx, g_stage, w, h, dst, dstStride))
        return dwm_fail(8);
    return 1;
}

/* ---------------------------------------------------------------- exports */

/* HC_Last codes (a WGC code is reported only if DWM also failed or was not tried):
     0 ok                                       1 bad arguments
   DWM path:
     2 DwmGetDxSharedSurface not exported       3 no surface for the window
     4 no D3D device on the surface's adapter   5 OpenSharedResource failed
     6 rectangle outside the surface            7 staging texture not created
     8 Map failed                               9 surface is not single-sample 32bpp BGRA (e.g. HDR)
    20 keyed mutex not acquired                21 device removed; rebuilt on the next call
    22 window rect or client origin unavailable (window gone)
   WGC path:
    10 WGC not supported                       11 capture session could not start
    12 no frame (none within 500 ms, or its texture was unreadable)
    13 rectangle outside the frame             14 staging texture not created
    15 Map failed                              16 device removed; session restarts on the next call
    17 window rect or client origin unavailable 18 frame is not single-sample 32bpp BGRA */
extern "C" __declspec(dllexport) int HC_Copy(HWND hwnd, int x, int y, int w, int h, void *dst, int dstStride)
{
    g_last = 1;
    g_mode = 0;
    if (!hwnd || !dst || w < 2 || h < 2 || (int64_t)dstStride < (int64_t)w * 4)
        return 0;
    if (g_force != 2 && wgc_copy(hwnd, x, y, w, h, dst, dstStride))
    {
        g_mode = 1;
        g_last = 0;
        return 1;
    }
    int wgcErr = g_last;
    if (g_force == 1)
    {
        g_mode = 0;
        return 0;
    }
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

/* Which path served the last HC_Copy: 1 = WGC, 2 = DWM surface, 0 = that call failed. */
extern "C" __declspec(dllexport) int HC_Mode() { return g_mode; }

/* Last WGC stage code reached (see comment above g_wStageCode). 0 if never entered wgc_copy. */
extern "C" __declspec(dllexport) int HC_Stage() { return (int)g_wStageCode; }

/* Packed diag for the last WGC copy: stage | (ms << 8) | ((frameArrived & 0xFF) << 24). */
extern "C" __declspec(dllexport) int HC_Diag()
{
    int stage = (int)g_wStageCode & 0xFF;
    int ms = (int)g_wStageMs & 0xFFFF;
    int frames = (int)g_frameArrived & 0xFF;
    return stage | (ms << 8) | (frames << 24);
}

/* Restrict HC_Copy to one path: 0 = WGC then DWM (default), 1 = WGC only, 2 = DWM only.
   AutoHotkey tests both paths at startup and pins the one that returns real pixels.
   Leaving WGC stops its capture session. Returns 0 for an unknown mode. */
extern "C" __declspec(dllexport) int HC_SetMode(int mode)
{
    if (mode < 0 || mode > 2)
        return 0;
    g_force = mode;
    if (mode == 2)
        wgc_stop();
    return 1;
}
