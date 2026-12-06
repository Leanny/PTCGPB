; Resizes a GDI+ bitmap by a percentage or to specific dimensions.
Gdip_ResizeBitmap(pBitmap, PercentOrWH, Dispose=1) {
    ; ------------------------------------------------------------------------------
    ; Source: http://www.autohotkey.com/forum/post-477333.html#477333
    ; Parameters:
    ;   pBitmap (Ptr)        - Pointer to the source GDI+ bitmap.
    ;   PercentOrWH (String | Number) - Percentage (e.g., 50 for 50%) or a string specifying width/height (e.g., "w200,h100").
    ;   Dispose (Boolean)    - If true (default: 1), disposes of the original bitmap after resizing.
    ; Returns:
    ;   (Ptr) - Pointer to the new resized GDI+ bitmap. Caller must dispose of it.
    ; ------------------------------------------------------------------------------
    Gdip_GetImageDimensions(pBitmap, origW, origH)
    if PercentOrWH contains w,h
    {
        RegExMatch(PercentOrWH, "i)w(\d*)", w), RegExMatch(PercentOrWH, "i)h(\d*)", h)
        NewWidth := w1, NewHeight := h1
        NewWidth := (NewWidth = "") ? origW/(origH/NewHeight) : NewWidth
        NewHeight := (NewHeight = "") ? origH/(origW/NewWidth) : NewHeight
    }
    else
        NewWidth := origW*PercentOrWH/100, NewHeight := origH*PercentOrWH/100
    pBitmap2 := Gdip_CreateBitmap(NewWidth, NewHeight)
    G2 := Gdip_GraphicsFromImage(pBitmap2), Gdip_SetSmoothingMode(G2, 4), Gdip_SetInterpolationMode(G2, 7)
    Gdip_DrawImage(G2, pBitmap, 0, 0, NewWidth, NewHeight)
    Gdip_DeleteGraphics(G2)
    if Dispose
        Gdip_DisposeImage(pBitmap)
    return pBitmap2
}
