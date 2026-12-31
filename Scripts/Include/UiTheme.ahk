; Shared dark-mode Win32 theming, custom-drawn buttons/checkboxes/radios,
; edit padding, ListView header locking & column fitting, and text measurement.
; Pure function definitions only (no top-level auto-exec statements).

GuiLabel(labelText) {
    return RegExReplace(labelText, "[:：]\s*$", "")
}

Ui_AddInputFrame(guiName, x, y, w, h, col := "282C34") {
    xL := x - 1, yT := y - 1, xR := x + w, yB := y + h, wH := w + 2
    Gui, %guiName%:Add, Progress, x%xL% y%yT% w%wH% h1 Background%col% c%col% +HwndhT, 100
    Gui, %guiName%:Add, Progress, x%xL% y%yB% w%wH% h1 Background%col% c%col% +HwndhB, 100
    Gui, %guiName%:Add, Progress, x%xL% y%y% w1 h%h% Background%col% c%col% +HwndhL, 100
    Gui, %guiName%:Add, Progress, x%xR% y%y% w1 h%h% Background%col% c%col% +HwndhR, 100
    return [hT, hB, hL, hR]
}

Ui_SetHwndsVisible(guiName, hwndArr, show) {
    if (!IsObject(hwndArr))
        return
    cmd := show ? "Show" : "Hide"
    for _, h in hwndArr
        GuiControl, %guiName%:%cmd%, %h%
}

Ui_MoveInputFrame(guiName, hwndArr, x, y, w, h) {
    if (!IsObject(hwndArr) || hwndArr.Length() < 4)
        return
    xL := x - 1, yT := y - 1, xR := x + w, yB := y + h, wH := w + 2
    GuiControl, %guiName%:MoveDraw, % hwndArr[1], x%xL% y%yT% w%wH% h1
    GuiControl, %guiName%:MoveDraw, % hwndArr[2], x%xL% y%yB% w%wH% h1
    GuiControl, %guiName%:MoveDraw, % hwndArr[3], x%xL% y%y% w1 h%h%
    GuiControl, %guiName%:MoveDraw, % hwndArr[4], x%xR% y%y% w1 h%h%
}

Ui_AddSectionHeader(guiName, x, y, w, title, accentHex := "7AA2F7", showRule := true) {
    Gui, %guiName%:Font, s8 Bold c%accentHex%, Segoe UI
    if (!showRule) {
        Gui, %guiName%:Add, Text, x%x% y%y% w%w% BackgroundTrans +HwndhTxt, %title%
        Gui, %guiName%:Font, s9 Norm cWhite, Segoe UI
        return {txt: hTxt, rule: 0}
    }
    firstLine := InStr(title, "`n") ? SubStr(title, 1, InStr(title, "`n") - 1) : title
    displayLine := StrReplace(firstLine, "&&", "&")
    txtW := Ui_MeasureTextWidth(displayLine, 8, true) + 4
    if (txtW > w)
        txtW := w
    ctrlW := InStr(title, "`n") ? w : txtW
    Gui, %guiName%:Add, Text, x%x% y%y% w%ctrlW% BackgroundTrans +HwndhTxt, %title%
    Gui, %guiName%:Font, s9 Norm cWhite, Segoe UI
    lineX := x + txtW + 6
    lineW := (x + w) - lineX
    lineY := y + 7
    hRule := 0
    if (lineW > 8)
        Gui, %guiName%:Add, Progress, x%lineX% y%lineY% w%lineW% h1 Background22262E c22262E +HwndhRule, 100
    return {txt: hTxt, rule: hRule}
}

Ui_CreateSegoeFont(fontSize := 9, isBold := false) {
    lfHeight := -DllCall("MulDiv", "Int", fontSize, "Int", A_ScreenDPI, "Int", 72)
    weight := isBold ? 700 : 400
    return DllCall("CreateFontW", "Int", lfHeight, "Int", 0, "Int", 0, "Int", 0, "Int", weight, "UInt", 0, "UInt", 0, "UInt", 0, "UInt", 1, "UInt", 0, "UInt", 0, "UInt", 5, "UInt", 0, "WStr", "Segoe UI", "Ptr")
}

Ui_MeasureWrappedTextHeight(text, widthAhk, fontSize := 9, isBold := false) {
    if (text = "")
        return 0
    scale := A_ScreenDPI / 96.0
    widthPx := Round(widthAhk * scale)
    if (widthPx < 16)
        widthPx := 16
    hFont := Ui_CreateSegoeFont(fontSize, isBold)
    hdc := DllCall("GetDC", "Ptr", 0, "Ptr")
    oldFont := (hdc && hFont) ? DllCall("SelectObject", "Ptr", hdc, "Ptr", hFont, "Ptr") : 0
    VarSetCapacity(rc, 16, 0)
    NumPut(widthPx, rc, 8, "Int")
    if (hdc)
        DllCall("DrawTextW", "Ptr", hdc, "WStr", text, "Int", -1, "Ptr", &rc, "UInt", 0x0C10) ; DT_CALCRECT | DT_WORDBREAK | DT_NOPREFIX
    pxH := NumGet(rc, 12, "Int")
    if (oldFont)
        DllCall("SelectObject", "Ptr", hdc, "Ptr", oldFont, "Ptr")
    if (hFont)
        DllCall("DeleteObject", "Ptr", hFont)
    if (hdc)
        DllCall("ReleaseDC", "Ptr", 0, "Ptr", hdc)
    if (pxH < 1)
        pxH := Round(16 * scale)
    return Ceil(pxH / scale) + 2
}

Ui_MeasureTextWidth(text, fontSize := 8, isBold := true) {
    if (text = "")
        return 0
    scale := A_ScreenDPI / 96.0
    hFont := Ui_CreateSegoeFont(fontSize, isBold)
    hdc := DllCall("GetDC", "Ptr", 0, "Ptr")
    oldFont := (hdc && hFont) ? DllCall("SelectObject", "Ptr", hdc, "Ptr", hFont, "Ptr") : 0
    VarSetCapacity(rc, 16, 0)
    if (hdc)
        DllCall("DrawTextW", "Ptr", hdc, "WStr", text, "Int", -1, "Ptr", &rc, "UInt", 0x0C20) ; DT_CALCRECT | DT_SINGLELINE | DT_NOPREFIX
    pxW := NumGet(rc, 8, "Int")
    if (oldFont)
        DllCall("SelectObject", "Ptr", hdc, "Ptr", oldFont, "Ptr")
    if (hFont)
        DllCall("DeleteObject", "Ptr", hFont)
    if (hdc)
        DllCall("ReleaseDC", "Ptr", 0, "Ptr", hdc)
    return Ceil(pxW / scale)
}

Ui_LayoutChipItems(widthAhk, chips, fontSize := 9, padXAhk := 8, pillHAhk := 22, gapXAhk := 6, gapYAhk := 6) {
    if (!IsObject(chips) || chips.Length() = 0)
        return {items: [], totalH: 0}

    scale := A_ScreenDPI / 96.0
    widthPx := Round(widthAhk * scale)
    if (widthPx < 32)
        widthPx := 32
    pillH := Round(pillHAhk * scale)
    padX := Round(padXAhk * scale)
    gapX := Round(gapXAhk * scale)
    gapY := Round(gapYAhk * scale)

    hFontNorm := Ui_CreateSegoeFont(fontSize, false)
    hFontBold := 0
    hdc := DllCall("GetDC", "Ptr", 0, "Ptr")
    oldFont := (hdc && hFontNorm) ? DllCall("SelectObject", "Ptr", hdc, "Ptr", hFontNorm, "Ptr") : 0
    curBold := false
    VarSetCapacity(rcM, 16, 0)

    laidOut := []
    curX := 0
    curY := 0
    for _, ch in chips {
        txt := IsObject(ch) ? ch.text : ch
        if (txt = "")
            continue
        isBold := (IsObject(ch) && ch.bold) ? true : false
        if (hdc && isBold != curBold) {
            if (isBold) {
                if (!hFontBold)
                    hFontBold := Ui_CreateSegoeFont(fontSize, true)
                if (hFontBold)
                    DllCall("SelectObject", "Ptr", hdc, "Ptr", hFontBold, "Ptr")
            } else if (hFontNorm) {
                DllCall("SelectObject", "Ptr", hdc, "Ptr", hFontNorm, "Ptr")
            }
            curBold := isBold
        }
        NumPut(0, rcM, 0, "Int"), NumPut(0, rcM, 4, "Int"), NumPut(0, rcM, 8, "Int"), NumPut(0, rcM, 12, "Int")
        txtW := 24
        if (hdc) {
            DllCall("DrawTextW", "Ptr", hdc, "WStr", txt, "Int", StrLen(txt), "Ptr", &rcM, "UInt", 0x0C20) ; DT_CALCRECT | DT_SINGLELINE | DT_NOPREFIX
            txtW := NumGet(rcM, 8, "Int")
        }
        pillW := txtW + padX * 2
        if (pillW > widthPx)
            pillW := widthPx
        if (curX > 0 && curX + pillW > widthPx) {
            curX := 0
            curY += pillH + gapY
        }
        bgRgb := (IsObject(ch) && ch.bg != "") ? ch.bg : 0x171A21
        borderRgb := (IsObject(ch) && ch.border != "") ? ch.border : 0x2E3442
        fgRgb := (IsObject(ch) && ch.fg != "") ? ch.fg : 0xDCE2EC
        laidOut.Push({text: txt
            , x: curX
            , y: curY
            , w: pillW
            , h: pillH
            , bold: isBold
            , bg: Ui_RgbToBgr(bgRgb)
            , border: Ui_RgbToBgr(borderRgb)
            , fg: Ui_RgbToBgr(fgRgb)})
        curX += pillW + gapX
    }

    if (oldFont)
        DllCall("SelectObject", "Ptr", hdc, "Ptr", oldFont, "Ptr")
    if (hFontNorm)
        DllCall("DeleteObject", "Ptr", hFontNorm)
    if (hFontBold)
        DllCall("DeleteObject", "Ptr", hFontBold)
    if (hdc)
        DllCall("ReleaseDC", "Ptr", 0, "Ptr", hdc)

    if (laidOut.Length() = 0)
        return {items: [], totalH: 0}
    totalH := Ceil((curY + pillH) / scale) + 1
    return {items: laidOut, totalH: totalH}
}

Ui_AddChipCloud(guiName, x, y, widthAhk, chips, bgHex := "0B0C0E") {
    global g_ChipClouds
    Ui_InitDarkMode()
    layout := Ui_LayoutChipItems(widthAhk, chips, 9, 8, 22, 6, 6)
    if (layout.totalH <= 0)
        return 0
    scale := A_ScreenDPI / 96.0
    rad := Round(6 * scale)
    if (rad < 4)
        rad := 4
    totalH := layout.totalH
    Gui, %guiName%:Add, Text, x%x% y%y% w%widthAhk% h%totalH% +HwndrawCtrl
    hCtrl := Ui_NormalizeHwnd(rawCtrl)
    if (hCtrl) {
        bgBgr := Ui_RgbToBgr("0x" . RegExReplace(bgHex, "^0x", ""))
        g_ChipClouds[hCtrl] := {bgBgr: bgBgr, rad: rad, fontSize: 9, items: layout.items}
        DllCall("comctl32\SetWindowSubclass", "Ptr", hCtrl, "Ptr", Ui_GetChipCloudSubclassCb(), "UPtr", 4, "UPtr", 0)
    }
    return totalH
}

Ui_CreateDynamicChipCloud(guiName, x, y, widthAhk, heightAhk, bgHex := "0B0C0E", fontSize := 8) {
    global g_ChipClouds
    Ui_InitDarkMode()
    scale := A_ScreenDPI / 96.0
    rad := Round(5 * scale)
    if (rad < 4)
        rad := 4
    Gui, %guiName%:Add, Text, x%x% y%y% w%widthAhk% h%heightAhk% +HwndrawCtrl
    hCtrl := Ui_NormalizeHwnd(rawCtrl)
    if (hCtrl) {
        bgBgr := Ui_RgbToBgr("0x" . RegExReplace(bgHex, "^0x", ""))
        g_ChipClouds[hCtrl] := {bgBgr: bgBgr, rad: rad, fontSize: fontSize, items: []}
        DllCall("comctl32\SetWindowSubclass", "Ptr", hCtrl, "Ptr", Ui_GetChipCloudSubclassCb(), "UPtr", 4, "UPtr", 0)
    }
    return hCtrl
}

Ui_UpdateChipCloud(hCtrl, widthAhk, chips, bgHex := "0B0C0E", fontSize := 8, padX := 8, pillH := 20, gapX := 6, gapY := 5) {
    global g_ChipClouds
    Ui_InitDarkMode()
    hCtrl := Ui_NormalizeHwnd(hCtrl)
    if (!hCtrl)
        return 0
    layout := Ui_LayoutChipItems(widthAhk, chips, fontSize, padX, pillH, gapX, gapY)
    scale := A_ScreenDPI / 96.0
    rad := Round(5 * scale)
    if (rad < 4)
        rad := 4
    bgBgr := Ui_RgbToBgr("0x" . RegExReplace(bgHex, "^0x", ""))
    g_ChipClouds[hCtrl] := {bgBgr: bgBgr, rad: rad, fontSize: fontSize, items: layout.items}
    DllCall("InvalidateRect", "Ptr", hCtrl, "Ptr", 0, "Int", 1)
    return layout.totalH
}

Ui_EnsureGdiplus() {
    static token := 0, hMod := 0
    if (token)
        return true
    if (!hMod)
        hMod := DllCall("LoadLibrary", "Str", "gdiplus.dll", "Ptr")
    if (!hMod)
        return false
    VarSetCapacity(si, (A_PtrSize = 8) ? 24 : 16, 0)
    NumPut(1, si, 0, "UInt")
    if (DllCall("gdiplus\GdiplusStartup", "Ptr*", token, "Ptr", &si, "Ptr", 0) != 0)
        return false
    return (token != 0)
}

Ui_GdipFillRoundedRect(pG, x, y, w, h, r, fillArgb, strokeArgb := 0, strokeW := 1.0) {
    if (!pG || w <= 0 || h <= 0)
        return
    d := Min(2.0 * r, Min(w, h))
    DllCall("gdiplus\GdipCreatePath", "Int", 0, "Ptr*", pPath)
    if (!pPath)
        return
    if (d > 0.2) {
        DllCall("gdiplus\GdipAddPathArc", "Ptr", pPath, "Float", x, "Float", y, "Float", d, "Float", d, "Float", 180.0, "Float", 90.0)
        DllCall("gdiplus\GdipAddPathArc", "Ptr", pPath, "Float", x + w - d, "Float", y, "Float", d, "Float", d, "Float", 270.0, "Float", 90.0)
        DllCall("gdiplus\GdipAddPathArc", "Ptr", pPath, "Float", x + w - d, "Float", y + h - d, "Float", d, "Float", d, "Float", 0.0, "Float", 90.0)
        DllCall("gdiplus\GdipAddPathArc", "Ptr", pPath, "Float", x, "Float", y + h - d, "Float", d, "Float", d, "Float", 90.0, "Float", 90.0)
        DllCall("gdiplus\GdipClosePathFigure", "Ptr", pPath)
    } else {
        DllCall("gdiplus\GdipAddPathRectangle", "Ptr", pPath, "Float", x, "Float", y, "Float", w, "Float", h)
    }
    if (fillArgb) {
        DllCall("gdiplus\GdipCreateSolidFill", "UInt", fillArgb, "Ptr*", pBr)
        if (pBr) {
            DllCall("gdiplus\GdipFillPath", "Ptr", pG, "Ptr", pBr, "Ptr", pPath)
            DllCall("gdiplus\GdipDeleteBrush", "Ptr", pBr)
        }
    }
    if (strokeArgb && strokeW > 0) {
        DllCall("gdiplus\GdipCreatePen1", "UInt", strokeArgb, "Float", strokeW, "Int", 2, "Ptr*", pPen)
        if (pPen) {
            DllCall("gdiplus\GdipDrawPath", "Ptr", pG, "Ptr", pPen, "Ptr", pPath)
            DllCall("gdiplus\GdipDeletePen", "Ptr", pPen)
        }
    }
    DllCall("gdiplus\GdipDeletePath", "Ptr", pPath)
}

Ui_UpdateMilestoneBar(hCtrl, widthAhk, milestones, reachableCount := -1, bgHex := "0B0C0E") {
    global g_ChipClouds
    Ui_InitDarkMode()
    hCtrl := Ui_NormalizeHwnd(hCtrl)
    if (!hCtrl)
        return 0
    bgBgr := Ui_RgbToBgr("0x" . RegExReplace(bgHex, "^0x", ""))
    if (!IsObject(milestones) || milestones.Length() = 0) {
        g_ChipClouds[hCtrl] := {mode: "milestones", bgBgr: bgBgr, items: [], reach: -1, widthAhk: widthAhk}
        DllCall("InvalidateRect", "Ptr", hCtrl, "Ptr", 0, "Int", 1)
        return 0
    }
    g_ChipClouds[hCtrl] := {mode: "milestones", bgBgr: bgBgr, items: milestones, reach: reachableCount, widthAhk: widthAhk}
    DllCall("InvalidateRect", "Ptr", hCtrl, "Ptr", 0, "Int", 1)
    return 50
}

Ui_DrawMilestoneBar(hdc, wPx, hPx, data) {
    n := IsObject(data.items) ? data.items.Length() : 0
    if (n <= 0 || wPx <= 20 || hPx <= 10)
        return
    s := A_ScreenDPI / 96.0
    reach := data.reach
    padX := Round(((n >= 5) ? 46 : 56) * s)
    x0 := Round(12 * s)
    xEnd := wPx - padX
    if (xEnd <= x0 + Round(30 * s))
        return
    cy := 23.0 * s
    trackH := 5.0 * s
    trackY := cy - (trackH / 2.0)

    nodeX := []
    if (n = 1) {
        nodeX.Push(xEnd)
    } else {
        span := xEnd - padX
        Loop, %n%
            nodeX.Push(padX + Round(((A_Index - 1) / (n - 1)) * span))
    }

    fillX := x0
    maxStep := data.items[n].step + 0
    if (reach > 0) {
        if (reach >= maxStep) {
            fillX := xEnd
        } else {
            prevS := 0
            prevX := x0
            Loop, %n% {
                curS := data.items[A_Index].step + 0
                curX := nodeX[A_Index]
                if (reach <= curS) {
                    segSpan := Max(1, curS - prevS)
                    fillX := prevX + (((reach - prevS) / segSpan) * (curX - prevX))
                    break
                }
                prevS := curS
                prevX := curX
            }
        }
    }

    nr := 7.0 * s
    if (Ui_EnsureGdiplus()) {
        DllCall("gdiplus\GdipCreateFromHDC", "Ptr", hdc, "Ptr*", pG)
        if (pG) {
            DllCall("gdiplus\GdipSetSmoothingMode", "Ptr", pG, "Int", 4)
            DllCall("gdiplus\GdipSetPixelOffsetMode", "Ptr", pG, "Int", 4)

            Ui_GdipFillRoundedRect(pG, x0, trackY, xEnd - x0, trackH, trackH / 2.0, 0xFF1A1F28, 0xFF2C3442, 1.0)
            if (reach > 0 && fillX > x0 + 2.0) {
                hasFirst := (reach >= (data.items[1].step + 0))
                fillArgb := hasFirst ? 0xFF22C55E : 0xFFD99B26
                strokeArgb := hasFirst ? 0xFF4ADE80 : 0xFFE5C07B
                Ui_GdipFillRoundedRect(pG, x0, trackY, fillX - x0, trackH, trackH / 2.0, fillArgb, strokeArgb, 1.0)
            }

            Loop, %n% {
                it := data.items[A_Index]
                cx := nodeX[A_Index] + 0.0
                stepVal := it.step + 0
                known := (reach >= 0)
                reached := (known && reach >= stepVal)

                if (reached) {
                    nFill := 0xFF16A34A, nStroke := 0xFF4ADE80, penW := 1.6 * s
                } else if (known) {
                    nFill := 0xFF141820, nStroke := 0xFF7A3842, penW := 1.6 * s
                } else {
                    nFill := 0xFF141820, nStroke := 0xFF4E5A6E, penW := 1.4 * s
                }

                DllCall("gdiplus\GdipCreateSolidFill", "UInt", nFill, "Ptr*", pBr)
                if (pBr) {
                    DllCall("gdiplus\GdipFillEllipse", "Ptr", pG, "Ptr", pBr, "Float", cx - nr, "Float", cy - nr, "Float", nr * 2.0, "Float", nr * 2.0)
                    DllCall("gdiplus\GdipDeleteBrush", "Ptr", pBr)
                }
                DllCall("gdiplus\GdipCreatePen1", "UInt", nStroke, "Float", penW, "Int", 2, "Ptr*", pPen)
                if (pPen) {
                    DllCall("gdiplus\GdipDrawEllipse", "Ptr", pG, "Ptr", pPen, "Float", cx - nr, "Float", cy - nr, "Float", nr * 2.0, "Float", nr * 2.0)
                    DllCall("gdiplus\GdipDeletePen", "Ptr", pPen)
                }

                if (reached) {
                    DllCall("gdiplus\GdipCreatePen1", "UInt", 0xFFFFFFFF, "Float", 1.7 * s, "Int", 2, "Ptr*", pChkPen)
                    if (pChkPen) {
                        DllCall("gdiplus\GdipSetPenStartCap", "Ptr", pChkPen, "Int", 2)
                        DllCall("gdiplus\GdipSetPenEndCap", "Ptr", pChkPen, "Int", 2)
                        DllCall("gdiplus\GdipSetPenLineJoin", "Ptr", pChkPen, "Int", 2)
                        DllCall("gdiplus\GdipDrawLine", "Ptr", pG, "Ptr", pChkPen, "Float", cx - 2.9 * s, "Float", cy + 0.1 * s, "Float", cx - 0.7 * s, "Float", cy + 2.4 * s)
                        DllCall("gdiplus\GdipDrawLine", "Ptr", pG, "Ptr", pChkPen, "Float", cx - 0.7 * s, "Float", cy + 2.4 * s, "Float", cx + 3.2 * s, "Float", cy - 2.2 * s)
                        DllCall("gdiplus\GdipDeletePen", "Ptr", pChkPen)
                    }
                } else if (known) {
                    dotR := 2.2 * s
                    DllCall("gdiplus\GdipCreateSolidFill", "UInt", 0xFF56343B, "Ptr*", pDotBr)
                    if (pDotBr) {
                        DllCall("gdiplus\GdipFillEllipse", "Ptr", pG, "Ptr", pDotBr, "Float", cx - dotR, "Float", cy - dotR, "Float", dotR * 2.0, "Float", dotR * 2.0)
                        DllCall("gdiplus\GdipDeleteBrush", "Ptr", pDotBr)
                    }
                }
            }
            DllCall("gdiplus\GdipDeleteGraphics", "Ptr", pG)
        }
    }

    prevBk := DllCall("SetBkMode", "Ptr", hdc, "Int", 1)
    hFontBold := Ui_CreateSegoeFont(8, true)
    hFontNorm := Ui_CreateSegoeFont(8, false)
    oldFont := hFontNorm ? DllCall("SelectObject", "Ptr", hdc, "Ptr", hFontNorm, "Ptr") : 0

    colHalf := Round((((n >= 2) ? (nodeX[2] - nodeX[1]) : (wPx - padX)) * 0.48))
    if (colHalf < Round(38 * s))
        colHalf := Round(38 * s)
    if (colHalf > Round(68 * s))
        colHalf := Round(68 * s)

    VarSetCapacity(rcLbl, 16, 0)
    Loop, %n% {
        it := data.items[A_Index]
        cx := nodeX[A_Index]
        stepVal := it.step + 0
        known := (reach >= 0)
        reached := (known && reach >= stepVal)

        if (reached) {
            stepCol := 0x80DE4A
            rwCol := it.valuable ? 0x7AD0F5 : 0xF3EDE6
        } else if (known) {
            stepCol := 0x756CE0
            rwCol := 0x9A8D84
        } else {
            stepCol := 0xA6A09A
            rwCol := 0xECE2DC
        }

        half := Min(colHalf, Min(cx, wPx - cx))
        lx1 := cx - half
        lx2 := cx + half
        stepTxt := stepVal . ""
        if (hFontBold)
            DllCall("SelectObject", "Ptr", hdc, "Ptr", hFontBold, "Ptr")
        NumPut(lx1, rcLbl, 0, "Int"), NumPut(0, rcLbl, 4, "Int"), NumPut(lx2, rcLbl, 8, "Int"), NumPut(Round(14 * s), rcLbl, 12, "Int")
        DllCall("SetTextColor", "Ptr", hdc, "UInt", stepCol)
        DllCall("DrawTextW", "Ptr", hdc, "WStr", stepTxt, "Int", StrLen(stepTxt), "Ptr", &rcLbl, "UInt", 0x0825)

        if (!(it.valuable && reached) && hFontNorm)
            DllCall("SelectObject", "Ptr", hdc, "Ptr", hFontNorm, "Ptr")
        NumPut(lx1, rcLbl, 0, "Int"), NumPut(Round(32 * s), rcLbl, 4, "Int"), NumPut(lx2, rcLbl, 8, "Int"), NumPut(hPx, rcLbl, 12, "Int")
        DllCall("SetTextColor", "Ptr", hdc, "UInt", rwCol)
        DllCall("DrawTextW", "Ptr", hdc, "WStr", it.reward, "Int", StrLen(it.reward), "Ptr", &rcLbl, "UInt", 0x8825)
    }

    DllCall("SetBkMode", "Ptr", hdc, "Int", prevBk)
    if (oldFont)
        DllCall("SelectObject", "Ptr", hdc, "Ptr", oldFont, "Ptr")
    if (hFontNorm)
        DllCall("DeleteObject", "Ptr", hFontNorm)
    if (hFontBold)
        DllCall("DeleteObject", "Ptr", hFontBold)
}

Ui_InitDarkMode() {
    global g_DarkButtons, g_DarkBtnColors, g_DarkBtnAccents, g_DarkBtnBg, g_DarkChecks, g_DarkChkHover, g_DarkChkBg, g_ChipClouds, g_DarkTabs, g_DarkListViews, g_DarkLVCellColors
    static initialized := false
    if (initialized)
        return
    initialized := true
    if (!IsObject(g_DarkButtons))
        g_DarkButtons := {}
    if (!IsObject(g_DarkBtnColors))
        g_DarkBtnColors := {}
    if (!IsObject(g_DarkBtnAccents))
        g_DarkBtnAccents := {}
    if (!IsObject(g_DarkBtnBg))
        g_DarkBtnBg := {}
    if (!IsObject(g_DarkChecks))
        g_DarkChecks := {}
    if (!IsObject(g_DarkChkHover))
        g_DarkChkHover := {}
    if (!IsObject(g_DarkChkBg))
        g_DarkChkBg := {}
    if (!IsObject(g_ChipClouds))
        g_ChipClouds := {}
    if (!IsObject(g_DarkTabs))
        g_DarkTabs := {}
    if (!IsObject(g_DarkListViews))
        g_DarkListViews := {}
    if (!IsObject(g_DarkLVCellColors))
        g_DarkLVCellColors := {}
    hUx := DllCall("GetModuleHandle", "Str", "uxtheme.dll", "Ptr")
    if (!hUx)
        hUx := DllCall("LoadLibrary", "Str", "uxtheme.dll", "Ptr")
    if (hUx) {
        fnSetAppMode := DllCall("GetProcAddress", "Ptr", hUx, "Ptr", 135, "Ptr")
        if (fnSetAppMode)
            DllCall(fnSetAppMode, "Int", 2) ; ForceDark
        fnFlushMenus := DllCall("GetProcAddress", "Ptr", hUx, "Ptr", 136, "Ptr")
        if (fnFlushMenus)
            DllCall(fnFlushMenus)
    }
}

; Non-fast ("") callbacks isolate AHK thread state across nested/re-entrant Win32 subclass messages (WM_PAINT / NM_CUSTOMDRAW).
Ui_GetSubclassCb() {
    static cb := 0
    if (!cb)
        cb := RegisterCallback("Ui_SubclassProc", "", 6)
    return cb
}

Ui_GetListViewSubclassCb() {
    static cb := 0
    if (!cb)
        cb := RegisterCallback("Ui_ListViewSubclassProc", "", 6)
    return cb
}

Ui_GetCheckboxSubclassCb() {
    static cb := 0
    if (!cb)
        cb := RegisterCallback("Ui_CheckboxSubclassProc", "", 6)
    return cb
}

Ui_GetChipCloudSubclassCb() {
    static cb := 0
    if (!cb)
        cb := RegisterCallback("Ui_ChipCloudSubclassProc", "", 6)
    return cb
}

Ui_GetTabSubclassCb() {
    static cb := 0
    if (!cb)
        cb := RegisterCallback("Ui_TabSubclassProc", "", 6)
    return cb
}

Ui_GetComboSubclassCb() {
    static cb := 0
    if (!cb)
        cb := RegisterCallback("Ui_ComboSubclassProc", "", 6)
    return cb
}

Ui_RgbToBgr(rgb) {
    v := rgb + 0
    return ((v & 0xFF) << 16) | (v & 0xFF00) | ((v >> 16) & 0xFF)
}

Ui_GetCachedBrush(bgr) {
    static brushes := 0
    if (!IsObject(brushes))
        brushes := {}
    k := bgr + 0
    if (!brushes.HasKey(k))
        brushes[k] := DllCall("CreateSolidBrush", "UInt", k, "Ptr")
    return brushes[k]
}

Ui_GetCachedPen(bgr, width := 1) {
    static pens := 0
    if (!IsObject(pens))
        pens := {}
    k := (bgr + 0) . "_" . width
    if (!pens.HasKey(k)) {
        if (width <= 1) {
            pens[k] := DllCall("CreatePen", "Int", 0, "Int", 1, "UInt", bgr + 0, "Ptr")
        } else {
            VarSetCapacity(lb, (A_PtrSize = 8) ? 16 : 12, 0)
            NumPut(0, lb, 0, "UInt") ; BS_SOLID
            NumPut(bgr + 0, lb, 4, "UInt")
            pens[k] := DllCall("ExtCreatePen", "UInt", 0x00010200, "UInt", width, "Ptr", &lb, "UInt", 0, "Ptr", 0, "Ptr")
        }
    }
    return pens[k]
}

Ui_ListViewSubclassProc(hWnd, uMsg, wParam, lParam, uIdSubclass, dwRefData) {
    global g_DarkListViews, g_DarkLVCellColors

    if (uMsg = 0x4E) { ; WM_NOTIFY from SysHeader32
        code := NumGet(lParam + 0, A_PtrSize * 2, "Int")
        if (code = -12) { ; NM_CUSTOMDRAW
            stage := NumGet(lParam + 0, A_PtrSize * 3, "UInt")
            if (stage = 1) { ; CDDS_PREPAINT
                hdrHwnd := NumGet(lParam + 0, 0, "Ptr")
                hdc := NumGet(lParam + 0, (A_PtrSize = 8) ? 32 : 16, "Ptr")
                VarSetCapacity(rcH, 16, 0)
                if (hdrHwnd && hdc && DllCall("GetClientRect", "Ptr", hdrHwnd, "Ptr", &rcH)) {
                    DllCall("FillRect", "Ptr", hdc, "Ptr", &rcH, "Ptr", Ui_GetCachedBrush(0x221B18))
                    hw := NumGet(rcH, 8, "Int")
                    hh := NumGet(rcH, 12, "Int")
                    oldPen := DllCall("SelectObject", "Ptr", hdc, "Ptr", Ui_GetCachedPen(0x382D28, 1), "Ptr")
                    DllCall("MoveToEx", "Ptr", hdc, "Int", 0, "Int", hh - 1, "Ptr", 0)
                    DllCall("LineTo", "Ptr", hdc, "Int", hw, "Int", hh - 1)
                    DllCall("SelectObject", "Ptr", hdc, "Ptr", oldPen, "Ptr")
                }
                return 0x30 ; CDRF_NOTIFYITEMDRAW | CDRF_NOTIFYPOSTPAINT
            }
            if (stage = 2) { ; CDDS_POSTPAINT
                hdrHwnd := NumGet(lParam + 0, 0, "Ptr")
                hdc := NumGet(lParam + 0, (A_PtrSize = 8) ? 32 : 16, "Ptr")
                VarSetCapacity(rcH, 16, 0)
                if (hdrHwnd && hdc && DllCall("GetClientRect", "Ptr", hdrHwnd, "Ptr", &rcH)) {
                    hw := NumGet(rcH, 8, "Int")
                    hh := NumGet(rcH, 12, "Int")
                    colCount := DllCall("SendMessage", "Ptr", hdrHwnd, "UInt", 0x1200, "UPtr", 0, "Ptr", 0, "Int") ; HDM_GETITEMCOUNT
                    maxRight := 0
                    VarSetCapacity(rcCol, 16, 0)
                    Loop, % colCount {
                        if (DllCall("SendMessage", "Ptr", hdrHwnd, "UInt", 0x1207, "UPtr", A_Index - 1, "Ptr", &rcCol)) { ; HDM_GETITEMRECT
                            cRight := NumGet(rcCol, 8, "Int")
                            if (cRight > maxRight)
                                maxRight := cRight
                        }
                    }
                    if (maxRight < hw) {
                        VarSetCapacity(rcTail, 16, 0)
                        NumPut(maxRight, rcTail, 0, "Int")
                        NumPut(0, rcTail, 4, "Int")
                        NumPut(hw, rcTail, 8, "Int")
                        NumPut(hh, rcTail, 12, "Int")
                        DllCall("FillRect", "Ptr", hdc, "Ptr", &rcTail, "Ptr", Ui_GetCachedBrush(0x221B18))
                        oldPen := DllCall("SelectObject", "Ptr", hdc, "Ptr", Ui_GetCachedPen(0x382D28, 1), "Ptr")
                        DllCall("MoveToEx", "Ptr", hdc, "Int", maxRight, "Int", hh - 1, "Ptr", 0)
                        DllCall("LineTo", "Ptr", hdc, "Int", hw, "Int", hh - 1)
                        DllCall("SelectObject", "Ptr", hdc, "Ptr", oldPen, "Ptr")
                    }
                }
                return 0
            }
            if (stage = 0x10001) { ; CDDS_ITEMPREPAINT
                hdrHwnd := NumGet(lParam + 0, 0, "Ptr")
                hdc := NumGet(lParam + 0, (A_PtrSize = 8) ? 32 : 16, "Ptr")
                pRect := lParam + ((A_PtrSize = 8) ? 40 : 20)
                itemIdx := NumGet(lParam + 0, (A_PtrSize = 8) ? 56 : 36, "UPtr")
                state := NumGet(lParam + 0, (A_PtrSize = 8) ? 64 : 40, "UInt")

                left := NumGet(pRect + 0, 0, "Int")
                top := NumGet(pRect + 0, 4, "Int")
                right := NumGet(pRect + 0, 8, "Int")
                bottom := NumGet(pRect + 0, 12, "Int")
                isHot := (state & 0x40)

                DllCall("FillRect", "Ptr", hdc, "Ptr", pRect, "Ptr", Ui_GetCachedBrush(isHot ? 0x2E241F : 0x221B18))
                oldPen := DllCall("SelectObject", "Ptr", hdc, "Ptr", Ui_GetCachedPen(0x382D28, 1), "Ptr")
                DllCall("MoveToEx", "Ptr", hdc, "Int", left, "Int", bottom - 1, "Ptr", 0)
                DllCall("LineTo", "Ptr", hdc, "Int", right, "Int", bottom - 1)
                lvStyle := DllCall("GetWindowLong", "Ptr", hWnd, "Int", -16, "UInt")
                VarSetCapacity(rcLvCl, 16, 0)
                lvCw := DllCall("GetClientRect", "Ptr", hWnd, "Ptr", &rcLvCl) ? NumGet(rcLvCl, 8, "Int") : 0
                drawSep := (right - left > 4 && bottom - top > 8)
                if (drawSep && !(lvStyle & 0x100000) && lvCw > 0 && right >= lvCw - 2)
                    drawSep := false
                if (drawSep) {
                    DllCall("SelectObject", "Ptr", hdc, "Ptr", Ui_GetCachedPen(0x332823, 1), "Ptr")
                    DllCall("MoveToEx", "Ptr", hdc, "Int", right - 2, "Int", top + 4, "Ptr", 0)
                    DllCall("LineTo", "Ptr", hdc, "Int", right - 2, "Int", bottom - 4)
                }

                hdiSize := (A_PtrSize = 8) ? 72 : 48
                VarSetCapacity(hdi, hdiSize, 0)
                VarSetCapacity(txtBuf, 256, 0)
                NumPut(0x6, hdi, 0, "UInt") ; HDI_TEXT | HDI_FORMAT
                NumPut(&txtBuf, hdi, 8, "Ptr")
                NumPut(120, hdi, (A_PtrSize = 8) ? 24 : 16, "Int")
                if (hdrHwnd && DllCall("SendMessage", "Ptr", hdrHwnd, "UInt", 0x120B, "UPtr", itemIdx, "Ptr", &hdi)) { ; HDM_GETITEMW
                    fmt := NumGet(hdi, (A_PtrSize = 8) ? 28 : 20, "Int") & 0x3
                    align := (fmt = 1) ? 0x2 : ((fmt = 2) ? 0x1 : 0x0)
                    colTxt := StrGet(&txtBuf, "UTF-16")
                    if (colTxt != "" && right - left > 6) {
                        hFont := Ui_CreateSegoeFont(8, true)
                        oldFont := hFont ? DllCall("SelectObject", "Ptr", hdc, "Ptr", hFont, "Ptr") : 0
                        prevBk := DllCall("SetBkMode", "Ptr", hdc, "Int", 1)
                        prevCol := DllCall("SetTextColor", "Ptr", hdc, "UInt", isHot ? 0xFFFFFF : 0xECE2DC)
                        VarSetCapacity(rcTxt, 16, 0)
                        NumPut(left + 6, rcTxt, 0, "Int")
                        NumPut(top, rcTxt, 4, "Int")
                        NumPut(right - 6, rcTxt, 8, "Int")
                        NumPut(bottom - 1, rcTxt, 12, "Int")
                        DllCall("DrawTextW", "Ptr", hdc, "WStr", colTxt, "Int", StrLen(colTxt), "Ptr", &rcTxt, "UInt", 0x8824 | align)
                        DllCall("SetTextColor", "Ptr", hdc, "UInt", prevCol)
                        DllCall("SetBkMode", "Ptr", hdc, "Int", prevBk)
                        if (oldFont)
                            DllCall("SelectObject", "Ptr", hdc, "Ptr", oldFont, "Ptr")
                        if (hFont)
                            DllCall("DeleteObject", "Ptr", hFont)
                    }
                }
                DllCall("SelectObject", "Ptr", hdc, "Ptr", oldPen, "Ptr")
                return 4 ; CDRF_SKIPDEFAULT
            }
        }
    } else if (uMsg = 0x0F) { ; WM_PAINT
        res := DllCall("comctl32\DefSubclassProc", "Ptr", hWnd, "UInt", uMsg, "UPtr", wParam, "Ptr", lParam, "Ptr")
        style := DllCall("GetWindowLong", "Ptr", hWnd, "Int", -16, "UInt")
        if (!(style & 0x100000)) { ; No WS_HSCROLL: mask Win11 DarkMode_Explorer right-edge column bevel
            VarSetCapacity(rcC, 16, 0)
            if (DllCall("GetClientRect", "Ptr", hWnd, "Ptr", &rcC)) {
                cw := NumGet(rcC, 8, "Int")
                ch := NumGet(rcC, 12, "Int")
                hdrH := 0
                if (!(style & 0x4000)) { ; Not LVS_NOCOLUMNHEADER
                    hHdr := DllCall("SendMessage", "Ptr", hWnd, "UInt", 0x101F, "Ptr", 0, "Ptr", 0, "Ptr") ; LVM_GETHEADER
                    if (hHdr) {
                        VarSetCapacity(rcH, 16, 0)
                        if (DllCall("GetClientRect", "Ptr", hHdr, "Ptr", &rcH))
                            hdrH := NumGet(rcH, 12, "Int")
                    }
                }
                bevelW := Max(2, Round(2 * A_ScreenDPI / 96.0))
                if (cw > bevelW * 3 && ch > hdrH) {
                    hdc := DllCall("GetDC", "Ptr", hWnd, "Ptr")
                    if (hdc) {
                        DllCall("BitBlt", "Ptr", hdc, "Int", cw - bevelW, "Int", hdrH, "Int", bevelW, "Int", ch - hdrH, "Ptr", hdc, "Int", cw - bevelW * 2, "Int", hdrH, "UInt", 0x00CC0020)
                        DllCall("ReleaseDC", "Ptr", hWnd, "Ptr", hdc)
                    }
                }
            }
        }
        return res
    } else if (uMsg = 0x85) { ; WM_NCPAINT
        res := DllCall("comctl32\DefSubclassProc", "Ptr", hWnd, "UInt", uMsg, "UPtr", wParam, "Ptr", lParam, "Ptr")
        style := DllCall("GetWindowLong", "Ptr", hWnd, "Int", -16, "UInt")
        if (style & 0x800000) { ; WS_BORDER
            hdc := DllCall("GetWindowDC", "Ptr", hWnd, "Ptr")
            if (hdc) {
                VarSetCapacity(rcW, 16, 0)
                if (DllCall("GetWindowRect", "Ptr", hWnd, "Ptr", &rcW)) {
                    bw := NumGet(rcW, 8, "Int") - NumGet(rcW, 0, "Int")
                    bh := NumGet(rcW, 12, "Int") - NumGet(rcW, 4, "Int")
                    if (bw > 1 && bh > 1) {
                        oldBr := DllCall("SelectObject", "Ptr", hdc, "Ptr", DllCall("GetStockObject", "Int", 5, "Ptr"), "Ptr")
                        oldPen := DllCall("SelectObject", "Ptr", hdc, "Ptr", Ui_GetCachedPen(0x352B26, 1), "Ptr")
                        DllCall("Rectangle", "Ptr", hdc, "Int", 0, "Int", 0, "Int", bw, "Int", bh)
                        DllCall("SelectObject", "Ptr", hdc, "Ptr", oldPen, "Ptr")
                        DllCall("SelectObject", "Ptr", hdc, "Ptr", oldBr, "Ptr")
                    }
                }
                DllCall("ReleaseDC", "Ptr", hWnd, "Ptr", hdc)
            }
        }
        return res
    } else if (uMsg = 0x82) { ; WM_NCDESTROY
        if (IsObject(g_DarkListViews) && g_DarkListViews.HasKey(hWnd))
            g_DarkListViews.Delete(hWnd)
        if (IsObject(g_DarkLVCellColors) && g_DarkLVCellColors.HasKey(hWnd))
            g_DarkLVCellColors.Delete(hWnd)
        DllCall("comctl32\RemoveWindowSubclass", "Ptr", hWnd, "Ptr", Ui_GetListViewSubclassCb(), "UPtr", uIdSubclass)
    }
    return DllCall("comctl32\DefSubclassProc", "Ptr", hWnd, "UInt", uMsg, "UPtr", wParam, "Ptr", lParam, "Ptr")
}

Ui_SetListViewCellColors(hCtrl, rowColMap) {
    global g_DarkLVCellColors
    Ui_InitDarkMode()
    hCtrl := Ui_NormalizeHwnd(hCtrl)
    if (!hCtrl)
        return
    if (IsObject(rowColMap))
        g_DarkLVCellColors[hCtrl] := rowColMap
    else if (g_DarkLVCellColors.HasKey(hCtrl))
        g_DarkLVCellColors.Delete(hCtrl)
    DllCall("InvalidateRect", "Ptr", hCtrl, "Ptr", 0, "Int", 1)
}

Ui_HandleListViewCustomDraw(lParam) {
    global g_DarkListViews, g_DarkLVCellColors

    code := NumGet(lParam + 0, A_PtrSize * 2, "Int")
    if (code != -12) ; NM_CUSTOMDRAW
        return ""
    hCtrl := Ui_NormalizeHwnd(NumGet(lParam + 0, 0, "UPtr"))
    if (!IsObject(g_DarkListViews) || !g_DarkListViews.HasKey(hCtrl))
        return ""
    stage := NumGet(lParam + 0, A_PtrSize * 3, "UInt")
    if (stage = 1) ; CDDS_PREPAINT
        return 0x20 ; CDRF_NOTIFYITEMDRAW
    if (stage = 0x10001) { ; CDDS_ITEMPREPAINT
        if (IsObject(g_DarkLVCellColors) && g_DarkLVCellColors.HasKey(hCtrl))
            return 0x20 ; CDRF_NOTIFYSUBITEMDRAW
        rowIdx := NumGet(lParam + 0, (A_PtrSize = 8) ? 56 : 36, "UPtr")
        clrTextOff := (A_PtrSize = 8) ? 80 : 48
        clrTextBkOff := (A_PtrSize = 8) ? 84 : 52
        NumPut(0xF5F4F2, lParam + 0, clrTextOff, "UInt")
        NumPut(Mod(rowIdx, 2) ? 0x151210 : 0x1B1715, lParam + 0, clrTextBkOff, "UInt")
        return 0 ; CDRF_DODEFAULT
    }
    if (stage = 0x30001) { ; CDDS_SUBITEM | CDDS_ITEMPREPAINT
        rowIdx := NumGet(lParam + 0, (A_PtrSize = 8) ? 56 : 36, "UPtr")
        subItem := NumGet(lParam + 0, (A_PtrSize = 8) ? 88 : 56, "Int")
        clrTextOff := (A_PtrSize = 8) ? 80 : 48
        clrTextBkOff := (A_PtrSize = 8) ? 84 : 52
        txtBgr := 0xF5F4F2
        cellMap := g_DarkLVCellColors[hCtrl]
        row1 := rowIdx + 1
        if (IsObject(cellMap) && cellMap.HasKey(row1)) {
            rowCols := cellMap[row1]
            if (IsObject(rowCols) && rowCols.HasKey(subItem))
                txtBgr := rowCols[subItem]
        }
        NumPut(txtBgr, lParam + 0, clrTextOff, "UInt")
        NumPut(Mod(rowIdx, 2) ? 0x151210 : 0x1B1715, lParam + 0, clrTextBkOff, "UInt")
        return 0 ; CDRF_DODEFAULT
    }
    return ""
}

Ui_SubclassProc(hWnd, uMsg, wParam, lParam, uIdSubclass, dwRefData) {
    if (uMsg = 0x4E) { ; WM_NOTIFY
        res := Ui_HandleCustomDraw(lParam)
        if (res != "")
            return res
        res := Ui_HandleListViewCustomDraw(lParam)
        if (res != "")
            return res
    } else if (uMsg = 0x82) { ; WM_NCDESTROY
        DllCall("comctl32\RemoveWindowSubclass", "Ptr", hWnd, "Ptr", Ui_GetSubclassCb(), "UPtr", uIdSubclass)
    }
    return DllCall("comctl32\DefSubclassProc", "Ptr", hWnd, "UInt", uMsg, "UPtr", wParam, "Ptr", lParam, "Ptr")
}

Ui_ComboSubclassProc(hWnd, uMsg, wParam, lParam, uIdSubclass, dwRefData) {
    if (uMsg = 0x0134) { ; WM_CTLCOLORLISTBOX
        DllCall("SetTextColor", "Ptr", wParam, "UInt", 0xE8E8E8)
        DllCall("SetBkColor", "Ptr", wParam, "UInt", 0x1B1715) ; #15171B (BGR)
        return Ui_GetCachedBrush(0x1B1715)
    } else if (uMsg = 0x82) { ; WM_NCDESTROY
        DllCall("comctl32\RemoveWindowSubclass", "Ptr", hWnd, "Ptr", Ui_GetComboSubclassCb(), "UPtr", uIdSubclass)
    }
    return DllCall("comctl32\DefSubclassProc", "Ptr", hWnd, "UInt", uMsg, "UPtr", wParam, "Ptr", lParam, "Ptr")
}

Ui_CheckboxSubclassProc(hWnd, uMsg, wParam, lParam, uIdSubclass, dwRefData) {
    global g_DarkChecks, g_DarkChkHover, g_DarkChkBg

    if (uMsg = 0x14) { ; WM_ERASEBKGND
        return 1
    } else if (uMsg = 0x0F) { ; WM_PAINT
        VarSetCapacity(ps, (A_PtrSize = 8) ? 72 : 64, 0)
        hdc := DllCall("BeginPaint", "Ptr", hWnd, "Ptr", &ps, "Ptr")
        if (hdc) {
            VarSetCapacity(rc, 16, 0)
            DllCall("GetClientRect", "Ptr", hWnd, "Ptr", &rc)
            clientW := NumGet(rc, 8, "Int")
            clientH := NumGet(rc, 12, "Int")

            bgBgr := (IsObject(g_DarkChkBg) && g_DarkChkBg.HasKey(hWnd)) ? g_DarkChkBg[hWnd] : 0x0E0C0B
            DllCall("FillRect", "Ptr", hdc, "Ptr", &rc, "Ptr", Ui_GetCachedBrush(bgBgr))

            checked := DllCall("SendMessage", "Ptr", hWnd, "UInt", 0x00F0, "Ptr", 0, "Ptr", 0) ; BM_GETCHECK
            disabled := !DllCall("IsWindowEnabled", "Ptr", hWnd)
            hovered := (IsObject(g_DarkChkHover) && g_DarkChkHover.HasKey(hWnd))
            focused := (DllCall("GetFocus", "Ptr") = hWnd)
            isRadio := (IsObject(g_DarkChecks) && g_DarkChecks.HasKey(hWnd) && g_DarkChecks[hWnd] = 2)

            scale := A_ScreenDPI / 96.0
            boxSize := Round(15 * scale)
            if (boxSize < 12)
                boxSize := 12
            bx := Round(1 * scale)
            by := (clientH - boxSize) // 2
            if (by < 0)
                by := 0

            if (disabled) {
                fillBgr := (checked = 1) ? 0x59351D : 0x191513
                borderBgr := 0x342C28
                txtBgr := 0x6E6E6E
            } else if (checked = 1) {
                fillBgr := hovered ? 0xD17438 : 0xBC632A
                borderBgr := focused ? 0xEB9B66 : 0xD98046
                txtBgr := hovered ? 0xFFFFFF : 0xE9DED8
            } else {
                fillBgr := hovered ? 0x28211E : 0x1B1715
                borderBgr := focused ? 0xD98046 : (hovered ? 0x857066 : 0x52443D)
                txtBgr := hovered ? 0xFFFFFF : 0xE9DED8
            }

            oldBr := DllCall("SelectObject", "Ptr", hdc, "Ptr", Ui_GetCachedBrush(fillBgr), "Ptr")
            oldPen := DllCall("SelectObject", "Ptr", hdc, "Ptr", Ui_GetCachedPen(borderBgr, 1), "Ptr")

            if (isRadio) {
                DllCall("Ellipse", "Ptr", hdc, "Int", bx, "Int", by, "Int", bx + boxSize, "Int", by + boxSize)
                if (checked = 1) {
                    dotCol := disabled ? 0x908880 : 0xFFFFFF
                    inset := Round(4.2 * scale)
                    if (inset < 3)
                        inset := 3
                    DllCall("SelectObject", "Ptr", hdc, "Ptr", Ui_GetCachedBrush(dotCol), "Ptr")
                    DllCall("SelectObject", "Ptr", hdc, "Ptr", Ui_GetCachedPen(dotCol, 1), "Ptr")
                    DllCall("Ellipse", "Ptr", hdc, "Int", bx + inset, "Int", by + inset, "Int", bx + boxSize - inset, "Int", by + boxSize - inset)
                }
            } else {
                rad := Round(4 * scale)
                if (rad < 3)
                    rad := 3
                DllCall("RoundRect", "Ptr", hdc, "Int", bx, "Int", by, "Int", bx + boxSize, "Int", by + boxSize, "Int", rad, "Int", rad)
                if (checked = 1) {
                    tickCol := disabled ? 0x908880 : 0xFFFFFF
                    penW := Round(1.8 * scale)
                    if (penW < 2)
                        penW := 2
                    DllCall("SelectObject", "Ptr", hdc, "Ptr", Ui_GetCachedPen(tickCol, penW), "Ptr")
                    x1 := bx + Round(3.4 * scale)
                    y1 := by + Round(7.6 * scale)
                    x2 := bx + Round(6.2 * scale)
                    y2 := by + Round(10.5 * scale)
                    x3 := bx + Round(11.6 * scale)
                    y3 := by + Round(4.6 * scale)
                    DllCall("MoveToEx", "Ptr", hdc, "Int", x1, "Int", y1, "Ptr", 0)
                    DllCall("LineTo", "Ptr", hdc, "Int", x2, "Int", y2)
                    DllCall("LineTo", "Ptr", hdc, "Int", x3, "Int", y3)
                }
            }

            len := DllCall("GetWindowTextLengthW", "Ptr", hWnd, "Int")
            if (len > 0 && clientW > bx + boxSize + 4) {
                VarSetCapacity(txtBuf, (len + 1) * 2, 0)
                DllCall("GetWindowTextW", "Ptr", hWnd, "Ptr", &txtBuf, "Int", len + 1)
                hFont := DllCall("SendMessage", "Ptr", hWnd, "UInt", 0x0031, "Ptr", 0, "Ptr", 0, "Ptr")
                oldFont := hFont ? DllCall("SelectObject", "Ptr", hdc, "Ptr", hFont, "Ptr") : 0
                prevBk := DllCall("SetBkMode", "Ptr", hdc, "Int", 1)
                prevCol := DllCall("SetTextColor", "Ptr", hdc, "UInt", txtBgr)
                VarSetCapacity(rcTxt, 16, 0)
                NumPut(bx + boxSize + Round(7 * scale), rcTxt, 0, "Int")
                NumPut(0, rcTxt, 4, "Int")
                NumPut(clientW, rcTxt, 8, "Int")
                NumPut(clientH, rcTxt, 12, "Int")
                DllCall("DrawTextW", "Ptr", hdc, "Ptr", &txtBuf, "Int", len, "Ptr", &rcTxt, "UInt", 0x8024) ; DT_LEFT | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS
                if (oldFont)
                    DllCall("SelectObject", "Ptr", hdc, "Ptr", oldFont, "Ptr")
                DllCall("SetTextColor", "Ptr", hdc, "UInt", prevCol)
                DllCall("SetBkMode", "Ptr", hdc, "Int", prevBk)
            }

            DllCall("SelectObject", "Ptr", hdc, "Ptr", oldPen, "Ptr")
            DllCall("SelectObject", "Ptr", hdc, "Ptr", oldBr, "Ptr")
            DllCall("EndPaint", "Ptr", hWnd, "Ptr", &ps)
        }
        return 0
    } else if (uMsg = 0x200) { ; WM_MOUSEMOVE
        if (!IsObject(g_DarkChkHover))
            g_DarkChkHover := {}
        if (!g_DarkChkHover.HasKey(hWnd)) {
            g_DarkChkHover[hWnd] := 1
            tmeSize := (A_PtrSize = 8) ? 24 : 16
            VarSetCapacity(tme, tmeSize, 0)
            NumPut(tmeSize, tme, 0, "UInt")
            NumPut(2, tme, 4, "UInt") ; TME_LEAVE
            NumPut(hWnd, tme, 8, "Ptr")
            DllCall("TrackMouseEvent", "Ptr", &tme)
            DllCall("InvalidateRect", "Ptr", hWnd, "Ptr", 0, "Int", 0)
        }
    } else if (uMsg = 0x2A3) { ; WM_MOUSELEAVE
        if (IsObject(g_DarkChkHover) && g_DarkChkHover.HasKey(hWnd)) {
            g_DarkChkHover.Delete(hWnd)
            DllCall("InvalidateRect", "Ptr", hWnd, "Ptr", 0, "Int", 0)
        }
    } else if (uMsg = 0xF1 || uMsg = 0xF3 || uMsg = 0x0A || uMsg = 0x07 || uMsg = 0x08 || uMsg = 0x201 || uMsg = 0x202 || uMsg = 0x215 || uMsg = 0x101 || uMsg = 0x0C) {
        res := DllCall("comctl32\DefSubclassProc", "Ptr", hWnd, "UInt", uMsg, "UPtr", wParam, "Ptr", lParam, "Ptr")
        DllCall("InvalidateRect", "Ptr", hWnd, "Ptr", 0, "Int", 0)
        return res
    } else if (uMsg = 0x82) { ; WM_NCDESTROY
        if (IsObject(g_DarkChecks) && g_DarkChecks.HasKey(hWnd))
            g_DarkChecks.Delete(hWnd)
        if (IsObject(g_DarkChkHover) && g_DarkChkHover.HasKey(hWnd))
            g_DarkChkHover.Delete(hWnd)
        if (IsObject(g_DarkChkBg) && g_DarkChkBg.HasKey(hWnd))
            g_DarkChkBg.Delete(hWnd)
        DllCall("comctl32\RemoveWindowSubclass", "Ptr", hWnd, "Ptr", Ui_GetCheckboxSubclassCb(), "UPtr", uIdSubclass)
    }
    return DllCall("comctl32\DefSubclassProc", "Ptr", hWnd, "UInt", uMsg, "UPtr", wParam, "Ptr", lParam, "Ptr")
}

Ui_ChipCloudSubclassProc(hWnd, uMsg, wParam, lParam, uIdSubclass, dwRefData) {
    global g_ChipClouds

    if (uMsg = 0x14) { ; WM_ERASEBKGND
        return 1
    } else if (uMsg = 0x0F) { ; WM_PAINT
        data := (IsObject(g_ChipClouds) && g_ChipClouds.HasKey(hWnd)) ? g_ChipClouds[hWnd] : ""
        VarSetCapacity(ps, (A_PtrSize = 8) ? 72 : 64, 0)
        hdc := DllCall("BeginPaint", "Ptr", hWnd, "Ptr", &ps, "Ptr")
        if (hdc && IsObject(data)) {
            VarSetCapacity(rc, 16, 0)
            DllCall("GetClientRect", "Ptr", hWnd, "Ptr", &rc)
            DllCall("FillRect", "Ptr", hdc, "Ptr", &rc, "Ptr", Ui_GetCachedBrush(data.bgBgr))

            if (data.mode = "milestones") {
                Ui_DrawMilestoneBar(hdc, NumGet(rc, 8, "Int"), NumGet(rc, 12, "Int"), data)
            } else {
                hFontNorm := Ui_CreateSegoeFont(data.fontSize, false)
                hFontBold := 0
                oldFont := hFontNorm ? DllCall("SelectObject", "Ptr", hdc, "Ptr", hFontNorm, "Ptr") : 0
                curBold := false
                oldBr := DllCall("SelectObject", "Ptr", hdc, "Ptr", Ui_GetCachedBrush(data.bgBgr), "Ptr")
                oldPen := DllCall("SelectObject", "Ptr", hdc, "Ptr", Ui_GetCachedPen(data.bgBgr, 1), "Ptr")
                prevBk := DllCall("SetBkMode", "Ptr", hdc, "Int", 1)

                VarSetCapacity(rcItem, 16, 0)
                for _, it in data.items {
                    isBold := it.bold ? true : false
                    if (isBold != curBold) {
                        if (isBold) {
                            if (!hFontBold)
                                hFontBold := Ui_CreateSegoeFont(data.fontSize, true)
                            if (hFontBold)
                                DllCall("SelectObject", "Ptr", hdc, "Ptr", hFontBold, "Ptr")
                        } else if (hFontNorm) {
                            DllCall("SelectObject", "Ptr", hdc, "Ptr", hFontNorm, "Ptr")
                        }
                        curBold := isBold
                    }
                    DllCall("SelectObject", "Ptr", hdc, "Ptr", Ui_GetCachedBrush(it.bg), "Ptr")
                    DllCall("SelectObject", "Ptr", hdc, "Ptr", Ui_GetCachedPen(it.border, 1), "Ptr")
                    DllCall("RoundRect", "Ptr", hdc, "Int", it.x, "Int", it.y, "Int", it.x + it.w, "Int", it.y + it.h, "Int", data.rad, "Int", data.rad)
                    NumPut(it.x, rcItem, 0, "Int")
                    NumPut(it.y, rcItem, 4, "Int")
                    NumPut(it.x + it.w, rcItem, 8, "Int")
                    NumPut(it.y + it.h, rcItem, 12, "Int")
                    DllCall("SetTextColor", "Ptr", hdc, "UInt", it.fg)
                    DllCall("DrawTextW", "Ptr", hdc, "WStr", it.text, "Int", StrLen(it.text), "Ptr", &rcItem, "UInt", 0x0825) ; DT_SINGLELINE | DT_CENTER | DT_VCENTER | DT_NOPREFIX
                }

                DllCall("SetBkMode", "Ptr", hdc, "Int", prevBk)
                DllCall("SelectObject", "Ptr", hdc, "Ptr", oldPen, "Ptr")
                DllCall("SelectObject", "Ptr", hdc, "Ptr", oldBr, "Ptr")
                if (oldFont)
                    DllCall("SelectObject", "Ptr", hdc, "Ptr", oldFont, "Ptr")
                if (hFontNorm)
                    DllCall("DeleteObject", "Ptr", hFontNorm)
                if (hFontBold)
                    DllCall("DeleteObject", "Ptr", hFontBold)
            }
        }
        if (hdc)
            DllCall("EndPaint", "Ptr", hWnd, "Ptr", &ps)
        return 0
    } else if (uMsg = 0x82) { ; WM_NCDESTROY
        if (IsObject(g_ChipClouds) && g_ChipClouds.HasKey(hWnd))
            g_ChipClouds.Delete(hWnd)
        DllCall("comctl32\RemoveWindowSubclass", "Ptr", hWnd, "Ptr", Ui_GetChipCloudSubclassCb(), "UPtr", uIdSubclass)
    }
    return DllCall("comctl32\DefSubclassProc", "Ptr", hWnd, "UInt", uMsg, "UPtr", wParam, "Ptr", lParam, "Ptr")
}

Ui_TabSubclassProc(hWnd, uMsg, wParam, lParam, uIdSubclass, dwRefData) {
    global g_DarkTabs

    if (uMsg = 0x14) { ; WM_ERASEBKGND
        return 1
    } else if (uMsg = 0x0F) { ; WM_PAINT
        VarSetCapacity(ps, (A_PtrSize = 8) ? 72 : 64, 0)
        hdc := DllCall("BeginPaint", "Ptr", hWnd, "Ptr", &ps, "Ptr")
        if (hdc) {
            VarSetCapacity(rc, 16, 0)
            DllCall("GetClientRect", "Ptr", hWnd, "Ptr", &rc)
            clientW := NumGet(rc, 8, "Int")
            clientH := NumGet(rc, 12, "Int")

            bgBgr := (IsObject(g_DarkTabs) && g_DarkTabs.HasKey(hWnd)) ? g_DarkTabs[hWnd] : 0x0E0C0B
            DllCall("FillRect", "Ptr", hdc, "Ptr", &rc, "Ptr", Ui_GetCachedBrush(bgBgr))

            cnt := DllCall("SendMessage", "Ptr", hWnd, "UInt", 0x1304, "Ptr", 0, "Ptr", 0, "Int") ; TCM_GETITEMCOUNT
            curSel := DllCall("SendMessage", "Ptr", hWnd, "UInt", 0x130B, "Ptr", 0, "Ptr", 0, "Int") ; TCM_GETCURSEL

            paneTop := 24
            VarSetCapacity(rcTab, 16, 0)
            if (cnt > 0 && DllCall("SendMessage", "Ptr", hWnd, "UInt", 0x130A, "Ptr", 0, "Ptr", &rcTab)) { ; TCM_GETITEMRECT
                candTop := NumGet(rcTab, 12, "Int")
                if (candTop >= 16)
                    paneTop := candTop
            }

            nullBr := DllCall("GetStockObject", "Int", 5, "Ptr") ; NULL_BRUSH
            oldBr := DllCall("SelectObject", "Ptr", hdc, "Ptr", nullBr, "Ptr")
            oldPen := DllCall("SelectObject", "Ptr", hdc, "Ptr", Ui_GetCachedPen(0x2E2622, 1), "Ptr")
            if (clientW > 2 && clientH > paneTop)
                DllCall("Rectangle", "Ptr", hdc, "Int", 0, "Int", paneTop - 1, "Int", clientW, "Int", clientH)

            hFontNorm := Ui_CreateSegoeFont(9, false)
            hFontBold := Ui_CreateSegoeFont(9, true)
            oldFont := hFontNorm ? DllCall("SelectObject", "Ptr", hdc, "Ptr", hFontNorm, "Ptr") : 0
            prevBk := DllCall("SetBkMode", "Ptr", hdc, "Int", 1)
            prevCol := DllCall("SetTextColor", "Ptr", hdc, "UInt", 0xFFFFFF)

            tciSize := (A_PtrSize = 8) ? 40 : 28
            pszOff := (A_PtrSize = 8) ? 16 : 12
            cchOff := (A_PtrSize = 8) ? 24 : 16
            VarSetCapacity(tci, tciSize, 0)
            VarSetCapacity(txtBuf, 256, 0)
            VarSetCapacity(rcItem, 16, 0)

            Loop, %cnt% {
                i := A_Index - 1
                NumPut(0, rcTab, 0, "Int"), NumPut(0, rcTab, 4, "Int"), NumPut(0, rcTab, 8, "Int"), NumPut(0, rcTab, 12, "Int")
                if (!DllCall("SendMessage", "Ptr", hWnd, "UInt", 0x130A, "Ptr", i, "Ptr", &rcTab))
                    continue
                l := NumGet(rcTab, 0, "Int")
                t := NumGet(rcTab, 4, "Int")
                r := NumGet(rcTab, 8, "Int")
                b := NumGet(rcTab, 12, "Int")

                DllCall("RtlZeroMemory", "Ptr", &tci, "UPtr", tciSize)
                DllCall("RtlZeroMemory", "Ptr", &txtBuf, "UPtr", 256)
                NumPut(1, tci, 0, "UInt") ; TCIF_TEXT
                NumPut(&txtBuf, tci, pszOff, "Ptr")
                NumPut(120, tci, cchOff, "Int")
                DllCall("SendMessage", "Ptr", hWnd, "UInt", 0x133C, "Ptr", i, "Ptr", &tci) ; TCM_GETITEMW
                tabTxt := StrGet(&txtBuf, "UTF-16")

                if (i = curSel) {
                    NumPut(l, rcItem, 0, "Int"), NumPut(t, rcItem, 4, "Int"), NumPut(r, rcItem, 8, "Int"), NumPut(paneTop, rcItem, 12, "Int")
                    DllCall("FillRect", "Ptr", hdc, "Ptr", &rcItem, "Ptr", Ui_GetCachedBrush(0x1B1715))
                    NumPut(l, rcItem, 0, "Int"), NumPut(t, rcItem, 4, "Int"), NumPut(r, rcItem, 8, "Int"), NumPut(t + 2, rcItem, 12, "Int")
                    DllCall("FillRect", "Ptr", hdc, "Ptr", &rcItem, "Ptr", Ui_GetCachedBrush(0xD98046))
                    DllCall("SelectObject", "Ptr", hdc, "Ptr", Ui_GetCachedPen(0x40342F, 1), "Ptr")
                    DllCall("MoveToEx", "Ptr", hdc, "Int", l, "Int", t + 2, "Ptr", 0)
                    DllCall("LineTo", "Ptr", hdc, "Int", l, "Int", paneTop)
                    DllCall("MoveToEx", "Ptr", hdc, "Int", r - 1, "Int", t + 2, "Ptr", 0)
                    DllCall("LineTo", "Ptr", hdc, "Int", r - 1, "Int", paneTop)
                    if (hFontBold)
                        DllCall("SelectObject", "Ptr", hdc, "Ptr", hFontBold, "Ptr")
                    DllCall("SetTextColor", "Ptr", hdc, "UInt", 0xFFFFFF)
                    NumPut(l, rcItem, 0, "Int"), NumPut(t + 2, rcItem, 4, "Int"), NumPut(r, rcItem, 8, "Int"), NumPut(paneTop, rcItem, 12, "Int")
                } else {
                    NumPut(l, rcItem, 0, "Int"), NumPut(t + 2, rcItem, 4, "Int"), NumPut(r, rcItem, 8, "Int"), NumPut(paneTop - 1, rcItem, 12, "Int")
                    DllCall("FillRect", "Ptr", hdc, "Ptr", &rcItem, "Ptr", Ui_GetCachedBrush(0x120F0D))
                    DllCall("SelectObject", "Ptr", hdc, "Ptr", Ui_GetCachedPen(0x2E2622, 1), "Ptr")
                    DllCall("MoveToEx", "Ptr", hdc, "Int", l, "Int", paneTop - 1, "Ptr", 0)
                    DllCall("LineTo", "Ptr", hdc, "Int", l, "Int", t + 2)
                    DllCall("LineTo", "Ptr", hdc, "Int", r - 1, "Int", t + 2)
                    DllCall("LineTo", "Ptr", hdc, "Int", r - 1, "Int", paneTop - 1)
                    if (hFontNorm)
                        DllCall("SelectObject", "Ptr", hdc, "Ptr", hFontNorm, "Ptr")
                    DllCall("SetTextColor", "Ptr", hdc, "UInt", 0xA8A195)
                }
                if (tabTxt != "")
                    DllCall("DrawTextW", "Ptr", hdc, "WStr", tabTxt, "Int", StrLen(tabTxt), "Ptr", &rcItem, "UInt", 0x0825) ; DT_SINGLELINE | DT_CENTER | DT_VCENTER | DT_NOPREFIX
            }

            DllCall("SetTextColor", "Ptr", hdc, "UInt", prevCol)
            DllCall("SetBkMode", "Ptr", hdc, "Int", prevBk)
            if (oldFont)
                DllCall("SelectObject", "Ptr", hdc, "Ptr", oldFont, "Ptr")
            if (hFontNorm)
                DllCall("DeleteObject", "Ptr", hFontNorm)
            if (hFontBold)
                DllCall("DeleteObject", "Ptr", hFontBold)
            DllCall("SelectObject", "Ptr", hdc, "Ptr", oldPen, "Ptr")
            DllCall("SelectObject", "Ptr", hdc, "Ptr", oldBr, "Ptr")
            DllCall("EndPaint", "Ptr", hWnd, "Ptr", &ps)
        }
        return 0
    } else if (uMsg = 0x82) { ; WM_NCDESTROY
        if (IsObject(g_DarkTabs) && g_DarkTabs.HasKey(hWnd))
            g_DarkTabs.Delete(hWnd)
        DllCall("comctl32\RemoveWindowSubclass", "Ptr", hWnd, "Ptr", Ui_GetTabSubclassCb(), "UPtr", uIdSubclass)
    }
    return DllCall("comctl32\DefSubclassProc", "Ptr", hWnd, "UInt", uMsg, "UPtr", wParam, "Ptr", lParam, "Ptr")
}

Ui_NormalizeHwnd(raw) {
    if (SubStr(raw, 1, 2) = "0x" && StrLen(raw) > 10) {
        lowHex := "0x" . SubStr(raw, StrLen(raw) - 7)
        u32 := lowHex + 0
        return (u32 >= 0x80000000) ? (u32 - 0x100000000) : u32
    }
    return raw + 0
}

Ui_GetClassName(hCtrl) {
    VarSetCapacity(clsBuf, 128, 0)
    len := DllCall("GetClassNameW", "Ptr", hCtrl, "Ptr", &clsBuf, "Int", 64, "Int")
    return len > 0 ? StrGet(&clsBuf, len, "UTF-16") : ""
}

Ui_SetButtonTextColor(ctrlVar, rgbColor := "") {
    global g_DarkBtnColors
    if (!IsObject(g_DarkBtnColors))
        g_DarkBtnColors := {}
    GuiControlGet, rawCtrl, 1:Hwnd, %ctrlVar%
    hCtrl := Ui_NormalizeHwnd(rawCtrl)
    if (!hCtrl)
        return
    if (rgbColor = "") {
        if (g_DarkBtnColors.HasKey(hCtrl))
            g_DarkBtnColors.Delete(hCtrl)
    } else {
        g_DarkBtnColors[hCtrl] := Ui_RgbToBgr(rgbColor)
    }
    DllCall("InvalidateRect", "Ptr", hCtrl, "Ptr", 0, "Int", 0)
}

Ui_SetButtonAccent(guiName, ctrlVar, fillRgb, hotRgb, pressRgb, borderRgb, hotBorderRgb := "") {
    global g_DarkBtnAccents
    if (!IsObject(g_DarkBtnAccents))
        g_DarkBtnAccents := {}
    prevDHW := A_DetectHiddenWindows
    DetectHiddenWindows, On
    GuiControlGet, rawCtrl, %guiName%:Hwnd, %ctrlVar%
    DetectHiddenWindows, %prevDHW%
    hCtrl := Ui_NormalizeHwnd(rawCtrl)
    if (!hCtrl)
        return
    g_DarkBtnAccents[hCtrl] := {fill: Ui_RgbToBgr(fillRgb)
        , hot: Ui_RgbToBgr(hotRgb)
        , press: Ui_RgbToBgr(pressRgb)
        , border: Ui_RgbToBgr(borderRgb)
        , hotBorder: Ui_RgbToBgr(hotBorderRgb != "" ? hotBorderRgb : borderRgb)}
    DllCall("InvalidateRect", "Ptr", hCtrl, "Ptr", 0, "Int", 0)
}

Ui_ClearButtonAccent(guiName, ctrlVar) {
    global g_DarkBtnAccents
    if (!IsObject(g_DarkBtnAccents))
        return
    prevDHW := A_DetectHiddenWindows
    DetectHiddenWindows, On
    GuiControlGet, rawCtrl, %guiName%:Hwnd, %ctrlVar%
    DetectHiddenWindows, %prevDHW%
    hCtrl := Ui_NormalizeHwnd(rawCtrl)
    if (!hCtrl)
        return
    if (g_DarkBtnAccents.HasKey(hCtrl))
        g_DarkBtnAccents.Delete(hCtrl)
    DllCall("InvalidateRect", "Ptr", hCtrl, "Ptr", 0, "Int", 0)
}

Ui_SetButtonBg(guiName, ctrlVar, bgRgb) {
    global g_DarkBtnBg
    if (!IsObject(g_DarkBtnBg))
        g_DarkBtnBg := {}
    prevDHW := A_DetectHiddenWindows
    DetectHiddenWindows, On
    GuiControlGet, rawCtrl, %guiName%:Hwnd, %ctrlVar%
    DetectHiddenWindows, %prevDHW%
    hCtrl := Ui_NormalizeHwnd(rawCtrl)
    if (!hCtrl)
        return
    g_DarkBtnBg[hCtrl] := Ui_RgbToBgr(bgRgb)
    DllCall("InvalidateRect", "Ptr", hCtrl, "Ptr", 0, "Int", 0)
}

Ui_AllowDarkWindow(hWnd) {
    static fnAllow := 0, lookedUp := false
    if (!lookedUp) {
        lookedUp := true
        hUx := DllCall("GetModuleHandle", "Str", "uxtheme.dll", "Ptr")
        if (!hUx)
            hUx := DllCall("LoadLibrary", "Str", "uxtheme.dll", "Ptr")
        if (hUx)
            fnAllow := DllCall("GetProcAddress", "Ptr", hUx, "Ptr", 133, "Ptr") ; AllowDarkModeForWindow
    }
    if (fnAllow && hWnd)
        DllCall(fnAllow, "Ptr", hWnd, "Int", 1)
}

Ui_SetDarkTitleBar(hWnd, captionBgr := 0x0E0C0B, borderBgr := 0x352B27) {
    hWnd := Ui_NormalizeHwnd(hWnd)
    if (!hWnd)
        return
    Ui_AllowDarkWindow(hWnd)
    if (DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hWnd, "UInt", 20, "Int*", 1, "UInt", 4) != 0)
        DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hWnd, "UInt", 19, "Int*", 1, "UInt", 4)
    DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hWnd, "UInt", 35, "UInt*", captionBgr, "UInt", 4) ; DWMWA_CAPTION_COLOR
    DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hWnd, "UInt", 34, "UInt*", borderBgr, "UInt", 4) ; DWMWA_BORDER_COLOR
}

Ui_CleanupDeadHandles(mapObj) {
    if (!IsObject(mapObj))
        return
    dead := []
    for k in mapObj {
        if (!DllCall("IsWindow", "Ptr", k))
            dead.Push(k)
    }
    for _, k in dead
        mapObj.Delete(k)
}

Ui_ApplyDarkTheme(guiName, bgHex := "0B0C0E") {
    global g_DarkButtons, g_DarkBtnColors, g_DarkBtnAccents, g_DarkBtnBg, g_DarkChecks, g_DarkChkHover, g_DarkChkBg, g_ChipClouds, g_DarkTabs, g_DarkListViews, g_DarkLVCellColors, g_EditPads
    Ui_InitDarkMode()
    Ui_CleanupDeadHandles(g_DarkButtons)
    Ui_CleanupDeadHandles(g_DarkBtnColors)
    Ui_CleanupDeadHandles(g_DarkBtnAccents)
    Ui_CleanupDeadHandles(g_DarkBtnBg)
    Ui_CleanupDeadHandles(g_DarkChecks)
    Ui_CleanupDeadHandles(g_DarkChkHover)
    Ui_CleanupDeadHandles(g_DarkChkBg)
    Ui_CleanupDeadHandles(g_ChipClouds)
    Ui_CleanupDeadHandles(g_DarkTabs)
    Ui_CleanupDeadHandles(g_DarkListViews)
    Ui_CleanupDeadHandles(g_DarkLVCellColors)
    Ui_CleanupDeadHandles(g_EditPads)

    bgBgr := Ui_RgbToBgr("0x" . RegExReplace(bgHex, "^0x", ""))

    prevDHW := A_DetectHiddenWindows
    DetectHiddenWindows, On
    Gui, %guiName%:+HwndrawHwnd
    hWnd := Ui_NormalizeHwnd(rawHwnd)
    if (!hWnd) {
        DetectHiddenWindows, %prevDHW%
        return
    }
    Ui_SetDarkTitleBar(hWnd, bgBgr)

    subclassedParents := {}
    subclassedParents[hWnd] := 1

    WinGet, ctrlList, ControlListHwnd, ahk_id %rawHwnd%
    Loop, Parse, ctrlList, `n
    {
        hCtrl := Ui_NormalizeHwnd(A_LoopField)
        if (!hCtrl)
            continue
        cls := Ui_GetClassName(hCtrl)
        if (cls = "Button") {
            style := DllCall("GetWindowLong", "Ptr", hCtrl, "Int", -16, "UInt")
            btnType := style & 0xF
            if (btnType = 0 || btnType = 1) {
                g_DarkButtons[hCtrl] := (btnType = 1) ? 1 : 0
                hBtnParent := Ui_NormalizeHwnd(DllCall("GetParent", "Ptr", hCtrl, "Ptr"))
                if (hBtnParent && !subclassedParents.HasKey(hBtnParent)) {
                    subclassedParents[hBtnParent] := 1
                    DllCall("comctl32\SetWindowSubclass", "Ptr", hBtnParent, "Ptr", Ui_GetSubclassCb(), "UPtr", 1, "UPtr", 0)
                }
            } else if (btnType = 2 || btnType = 3 || btnType = 4 || btnType = 5 || btnType = 6 || btnType = 9) {
                g_DarkChecks[hCtrl] := (btnType = 4 || btnType = 9) ? 2 : 1
                g_DarkChkBg[hCtrl] := bgBgr
                DllCall("comctl32\SetWindowSubclass", "Ptr", hCtrl, "Ptr", Ui_GetCheckboxSubclassCb(), "UPtr", 3, "UPtr", 0)
            }
        } else if (cls = "ComboBox") {
            Ui_AllowDarkWindow(hCtrl)
            DllCall("uxtheme\SetWindowTheme", "Ptr", hCtrl, "Str", "DarkMode_CFD", "Ptr", 0)
            cbSize := (A_PtrSize = 8) ? 64 : 52
            VarSetCapacity(cbi, cbSize, 0)
            NumPut(cbSize, cbi, 0, "UInt")
            if (DllCall("GetComboBoxInfo", "Ptr", hCtrl, "Ptr", &cbi)) {
                hList := NumGet(cbi, cbSize - A_PtrSize, "Ptr")
                if (hList) {
                    Ui_AllowDarkWindow(hList)
                    DllCall("uxtheme\SetWindowTheme", "Ptr", hList, "Str", "DarkMode_Explorer", "Ptr", 0)
                }
            }
            DllCall("comctl32\SetWindowSubclass", "Ptr", hCtrl, "Ptr", Ui_GetComboSubclassCb(), "UPtr", 6, "UPtr", 0)
        } else if (cls = "SysListView32") {
            Ui_AllowDarkWindow(hCtrl)
            DllCall("uxtheme\SetWindowTheme", "Ptr", hCtrl, "Str", "DarkMode_Explorer", "Ptr", 0)
            hHdr := DllCall("SendMessage", "Ptr", hCtrl, "UInt", 0x101F, "Ptr", 0, "Ptr", 0, "Ptr") ; LVM_GETHEADER
            if (hHdr) {
                Ui_AllowDarkWindow(hHdr)
                DllCall("uxtheme\SetWindowTheme", "Ptr", hHdr, "Str", "DarkMode_ItemsView", "Ptr", 0)
            }
            g_DarkListViews[hCtrl] := 1
            hLvParent := Ui_NormalizeHwnd(DllCall("GetParent", "Ptr", hCtrl, "Ptr"))
            if (hLvParent && !subclassedParents.HasKey(hLvParent)) {
                subclassedParents[hLvParent] := 1
                DllCall("comctl32\SetWindowSubclass", "Ptr", hLvParent, "Ptr", Ui_GetSubclassCb(), "UPtr", 1, "UPtr", 0)
            }
            DllCall("comctl32\SetWindowSubclass", "Ptr", hCtrl, "Ptr", Ui_GetListViewSubclassCb(), "UPtr", 2, "UPtr", 0)
        } else if (cls = "Edit" || cls = "ListBox") {
            Ui_AllowDarkWindow(hCtrl)
            DllCall("uxtheme\SetWindowTheme", "Ptr", hCtrl, "Str", "DarkMode_Explorer", "Ptr", 0)
        } else if (cls = "SysTabControl32") {
            g_DarkTabs[hCtrl] := bgBgr
            DllCall("comctl32\SetWindowSubclass", "Ptr", hCtrl, "Ptr", Ui_GetTabSubclassCb(), "UPtr", 5, "UPtr", 0)
        }
    }
    DllCall("comctl32\SetWindowSubclass", "Ptr", hWnd, "Ptr", Ui_GetSubclassCb(), "UPtr", 1, "UPtr", 0)
    DllCall("RedrawWindow", "Ptr", hWnd, "Ptr", 0, "Ptr", 0, "UInt", 0x0585)
    DetectHiddenWindows, %prevDHW%
    ; SetWindowTheme resets EM_SETRECT, so re-center every edit after theming.
    Ui_RepadEdits()
    SetTimer, Ui_RepadEdits, -120
}

Ui_LockListViewHeader(hwnd) {
    hwnd := Ui_NormalizeHwnd(hwnd)
    if (!hwnd)
        return
    hHdr := DllCall("SendMessage", "Ptr", hwnd, "UInt", 0x101F, "Ptr", 0, "Ptr", 0, "Ptr") ; LVM_GETHEADER
    if (!hHdr)
        return
    fnGet := (A_PtrSize = 8) ? "GetWindowLongPtr" : "GetWindowLong"
    fnSet := (A_PtrSize = 8) ? "SetWindowLongPtr" : "SetWindowLong"
    style := DllCall(fnGet, "Ptr", hHdr, "Int", -16, "Ptr") ; GWL_STYLE
    DllCall(fnSet, "Ptr", hHdr, "Int", -16, "Ptr", style | 0x0800, "Ptr") ; HDS_NOSIZING
    DllCall("SetWindowPos", "Ptr", hHdr, "Ptr", 0, "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", 0x27) ; SWP_FRAMECHANGED
}

Ui_FitListViewCols(hwnd, colWidths, flexCol) {
    hwnd := Ui_NormalizeHwnd(hwnd)
    if (!hwnd || !IsObject(colWidths) || colWidths.Length() = 0)
        return
    scale := A_ScreenDPI / 96.0
    w := []
    for _, cw in colWidths
        w.Push(Round(cw * scale))
    colCnt := w.Length()
    Loop, 2 {
        VarSetCapacity(rc, 16, 0)
        if (!DllCall("GetClientRect", "Ptr", hwnd, "Ptr", &rc))
            return
        clientW := NumGet(rc, 8, "Int")
        if (clientW <= 0)
            return
        other := 0
        Loop, %colCnt% {
            if (A_Index != flexCol)
                other += w[A_Index]
        }
        flexW := clientW - other
        minFlex := Round(40 * scale)
        w[flexCol] := (flexW >= minFlex) ? flexW : minFlex
        Loop, %colCnt% {
            colIdx := A_Index - 1
            DllCall("SendMessage", "Ptr", hwnd, "UInt", 0x101E, "Ptr", colIdx, "Ptr", w[A_Index], "Ptr")
        }
        VarSetCapacity(rc2, 16, 0)
        if (!DllCall("GetClientRect", "Ptr", hwnd, "Ptr", &rc2))
            return
        if (NumGet(rc2, 8, "Int") = clientW)
            break
    }
    hHdr := DllCall("SendMessage", "Ptr", hwnd, "UInt", 0x101F, "Ptr", 0, "Ptr", 0, "Ptr") ; LVM_GETHEADER
    if (hHdr)
        DllCall("InvalidateRect", "Ptr", hHdr, "Ptr", 0, "Int", 0)
    DllCall("InvalidateRect", "Ptr", hwnd, "Ptr", 0, "Int", 0)
}

; Vertical center for compact edits across the whole GUI. leftPad is remembered
; so a later theme pass can restore it. Tall notes keep the caller's topPad.
Ui_PadEdit(hwnd, leftPad := 6, topPad := 4) {
    global g_EditPads
    if (!hwnd)
        return
    if (!IsObject(g_EditPads))
        g_EditPads := {}
    g_EditPads[hwnd] := {l: leftPad, t: topPad}
    Ui_PadEditNow(hwnd, leftPad, topPad)
}

Ui_RepadEdits() {
    global g_EditPads
    if (!IsObject(g_EditPads))
        return
    for hwnd, pad in g_EditPads {
        if (DllCall("IsWindow", "Ptr", hwnd))
            Ui_PadEditNow(hwnd, pad.l, pad.t)
    }
}

Ui_PadEditNow(hwnd, leftPad, topPad) {
    if (!hwnd || !DllCall("IsWindow", "Ptr", hwnd))
        return
    fnGet := (A_PtrSize = 8) ? "GetWindowLongPtr" : "GetWindowLong"
    style := DllCall(fnGet, "Ptr", hwnd, "Int", -16, "Ptr")
    if (!(style & 0x0004)) { ; Single-line Edit ignores EM_SETRECT; use EM_SETMARGINS
        mVal := ((leftPad & 0xFFFF) << 16) | (leftPad & 0xFFFF)
        DllCall("SendMessage", "Ptr", hwnd, "UInt", 0x00D3, "Ptr", 3, "Ptr", mVal)
        return
    }
    VarSetCapacity(rc, 16, 0)
    if (!DllCall("GetClientRect", "Ptr", hwnd, "Ptr", &rc))
        return
    clientW := NumGet(rc, 8, "Int")
    clientH := NumGet(rc, 12, "Int")
    if (clientW < 4 || clientH < 4)
        return

    textH := 0
    hFont := DllCall("SendMessage", "Ptr", hwnd, "UInt", 0x31, "Ptr", 0, "Ptr", 0, "Ptr")
    hdc := DllCall("GetDC", "Ptr", hwnd, "Ptr")
    if (hdc && hFont) {
        oldFont := DllCall("SelectObject", "Ptr", hdc, "Ptr", hFont, "Ptr")
        VarSetCapacity(sz, 8, 0)
        if (DllCall("GetTextExtentPoint32W", "Ptr", hdc, "WStr", "Ag", "Int", 2, "Ptr", &sz))
            textH := NumGet(sz, 4, "Int")
        DllCall("SelectObject", "Ptr", hdc, "Ptr", oldFont, "Ptr")
    }
    if (hdc)
        DllCall("ReleaseDC", "Ptr", hwnd, "Ptr", hdc)
    if (textH < 1)
        textH := 15

    if (clientH > textH * 2 + 8) {
        vTop := topPad
        vBot := topPad
    } else {
        vTop := (clientH - textH) // 2
        if (vTop < 0)
            vTop := 0
        vBot := clientH - textH - vTop
        if (vBot < 0)
            vBot := 0
    }

    NumPut(leftPad, rc, 0, "Int")
    NumPut(vTop, rc, 4, "Int")
    NumPut(clientW - leftPad, rc, 8, "Int")
    NumPut(clientH - vBot, rc, 12, "Int")
    DllCall("SendMessage", "Ptr", hwnd, "UInt", 0xB3, "Ptr", 0, "Ptr", &rc) ; EM_SETRECT
}

Ui_HandleCustomDraw(lParam) {
    global g_DarkButtons, g_DarkBtnColors, g_DarkBtnAccents, g_DarkBtnBg
    static initGdi := false
    static brBg, brNorm, brHot, brPress, brDis, brPrim, brPrimHot, brPrimPress
    static penNorm, penHot, penFocus, penDis, penPrim, penPrimHot

    code := NumGet(lParam + 0, A_PtrSize * 2, "Int")
    if (code != -12) ; NM_CUSTOMDRAW
        return ""
    hCtrl := Ui_NormalizeHwnd(NumGet(lParam + 0, 0, "UPtr"))
    if (!IsObject(g_DarkButtons) || !g_DarkButtons.HasKey(hCtrl))
        return ""
    stage := NumGet(lParam + 0, A_PtrSize * 3, "UInt")
    if (stage != 1) ; CDDS_PREPAINT
        return ""

    if (!initGdi) {
        initGdi := true
        brBg := DllCall("CreateSolidBrush", "UInt", 0x0E0C0B, "Ptr")
        brNorm := DllCall("CreateSolidBrush", "UInt", 0x1E1917, "Ptr")
        brHot := DllCall("CreateSolidBrush", "UInt", 0x2D2522, "Ptr")
        brPress := DllCall("CreateSolidBrush", "UInt", 0x171311, "Ptr")
        brDis := DllCall("CreateSolidBrush", "UInt", 0x191513, "Ptr")
        brPrim := DllCall("CreateSolidBrush", "UInt", 0x9B5020, "Ptr")
        brPrimHot := DllCall("CreateSolidBrush", "UInt", 0xBC632A, "Ptr")
        brPrimPress := DllCall("CreateSolidBrush", "UInt", 0x7A3E19, "Ptr")
        penNorm := DllCall("CreatePen", "Int", 0, "Int", 1, "UInt", 0x40342F, "Ptr")
        penHot := DllCall("CreatePen", "Int", 0, "Int", 1, "UInt", 0x6B5A52, "Ptr")
        penFocus := DllCall("CreatePen", "Int", 0, "Int", 1, "UInt", 0xD98046, "Ptr")
        penDis := DllCall("CreatePen", "Int", 0, "Int", 1, "UInt", 0x2E2622, "Ptr")
        penPrim := DllCall("CreatePen", "Int", 0, "Int", 1, "UInt", 0xD98046, "Ptr")
        penPrimHot := DllCall("CreatePen", "Int", 0, "Int", 1, "UInt", 0xEB9B66, "Ptr")
    }

    hdc := NumGet(lParam + 0, (A_PtrSize = 8) ? 32 : 16, "Ptr")
    pRect := lParam + ((A_PtrSize = 8) ? 40 : 20)
    state := NumGet(lParam + 0, (A_PtrSize = 8) ? 64 : 40, "UInt")
    isPrimary := g_DarkButtons[hCtrl]
    hasAccent := (IsObject(g_DarkBtnAccents) && g_DarkBtnAccents.HasKey(hCtrl))

    if (state & 0x4) { ; CDIS_DISABLED
        brFill := brDis
        penBorder := penDis
        txtCol := 0x6E6E6E
    } else if (hasAccent) {
        acc := g_DarkBtnAccents[hCtrl]
        if (state & 0x1) { ; CDIS_SELECTED
            brFill := Ui_GetCachedBrush(acc.press)
            penBorder := Ui_GetCachedPen(acc.border, 1)
            txtCol := 0xD0D0D0
        } else if (state & 0x40) { ; CDIS_HOT
            brFill := Ui_GetCachedBrush(acc.hot)
            penBorder := Ui_GetCachedPen(acc.hotBorder, 1)
            txtCol := 0xFFFFFF
        } else {
            brFill := Ui_GetCachedBrush(acc.fill)
            penBorder := Ui_GetCachedPen((state & 0x10) ? acc.hotBorder : acc.border, 1)
            txtCol := 0xFFFFFF
        }
    } else if (isPrimary) {
        if (state & 0x1) { ; CDIS_SELECTED
            brFill := brPrimPress
            penBorder := penPrim
            txtCol := 0xD0D0D0
        } else if (state & 0x40) { ; CDIS_HOT
            brFill := brPrimHot
            penBorder := penPrimHot
            txtCol := 0xFFFFFF
        } else {
            brFill := brPrim
            penBorder := penPrim
            txtCol := 0xFFFFFF
        }
    } else {
        if (state & 0x1) { ; CDIS_SELECTED
            brFill := brPress
            penBorder := penFocus
            txtCol := 0xD0D0D0
        } else if (state & 0x40) { ; CDIS_HOT
            brFill := brHot
            penBorder := penHot
            txtCol := 0xFFFFFF
        } else if (state & 0x10) { ; CDIS_FOCUS
            brFill := brNorm
            penBorder := penFocus
            txtCol := 0xE8E8E8
        } else {
            brFill := brNorm
            penBorder := penNorm
            txtCol := 0xE8E8E8
        }
        if (!(state & 0x1) && IsObject(g_DarkBtnColors) && g_DarkBtnColors.HasKey(hCtrl))
            txtCol := g_DarkBtnColors[hCtrl]
    }

    brCorner := (IsObject(g_DarkBtnBg) && g_DarkBtnBg.HasKey(hCtrl)) ? Ui_GetCachedBrush(g_DarkBtnBg[hCtrl]) : brBg
    DllCall("FillRect", "Ptr", hdc, "Ptr", pRect, "Ptr", brCorner)
    oldBr := DllCall("SelectObject", "Ptr", hdc, "Ptr", brFill, "Ptr")
    oldPen := DllCall("SelectObject", "Ptr", hdc, "Ptr", penBorder, "Ptr")
    left := NumGet(pRect + 0, 0, "Int")
    top := NumGet(pRect + 0, 4, "Int")
    right := NumGet(pRect + 0, 8, "Int")
    bottom := NumGet(pRect + 0, 12, "Int")
    DllCall("RoundRect", "Ptr", hdc, "Int", left, "Int", top, "Int", right, "Int", bottom, "Int", 4, "Int", 4)

    len := DllCall("GetWindowTextLengthW", "Ptr", hCtrl, "Int")
    if (len > 0) {
        VarSetCapacity(txtBuf, (len + 1) * 2, 0)
        DllCall("GetWindowTextW", "Ptr", hCtrl, "Ptr", &txtBuf, "Int", len + 1)
        hFont := DllCall("SendMessage", "Ptr", hCtrl, "UInt", 0x0031, "Ptr", 0, "Ptr", 0, "Ptr") ; WM_GETFONT
        oldFont := hFont ? DllCall("SelectObject", "Ptr", hdc, "Ptr", hFont, "Ptr") : 0
        prevBk := DllCall("SetBkMode", "Ptr", hdc, "Int", 1)
        prevCol := DllCall("SetTextColor", "Ptr", hdc, "UInt", txtCol)
        pad := (right - left <= 40) ? 1 : 3
        VarSetCapacity(rcTxt, 16, 0)
        NumPut(left + pad, rcTxt, 0, "Int")
        NumPut(top, rcTxt, 4, "Int")
        NumPut(right - pad, rcTxt, 8, "Int")
        NumPut(bottom, rcTxt, 12, "Int")
        DllCall("DrawTextW", "Ptr", hdc, "Ptr", &txtBuf, "Int", len, "Ptr", &rcTxt, "UInt", 0x8025)
        if (oldFont)
            DllCall("SelectObject", "Ptr", hdc, "Ptr", oldFont, "Ptr")
        DllCall("SetTextColor", "Ptr", hdc, "UInt", prevCol)
        DllCall("SetBkMode", "Ptr", hdc, "Int", prevBk)
    }

    DllCall("SelectObject", "Ptr", hdc, "Ptr", oldPen, "Ptr")
    DllCall("SelectObject", "Ptr", hdc, "Ptr", oldBr, "Ptr")
    return 4 ; CDRF_SKIPDEFAULT
}
