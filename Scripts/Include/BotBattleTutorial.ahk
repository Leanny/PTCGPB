;===============================================================================
; BotBattleTutorial.ahk - "Battle Tutorial" mode
;===============================================================================
; Ported from BattleTutorialTest.ahk onto bot primitives:
;   BT_Tap   -> adbClick_wbb (same window->device conversion)
;   BT_Adb   -> adbWriteRaw / adbSwipe (device coords)
;   BT_Match -> ImageSearchClient on the needle box; masks still use from_window
;   BT_Ocr   -> RapidOcr_Run (RapidOCR-json.exe, device space)
;   BT_Log   -> LogInfo / LogWarn to Logs\BattleTutorial.txt
;   BTT_Status -> CreateStatusMessage (status bar) + BTT_Log
;
; Flow: battle screen -> Guide -> tutorial hub -> missions 00-06 at the blue
; frontier -> post-06 Solo/StepUp chain or Guide->StepUp repeat path ->
; BattleLobby -> first battle with auto on, retried until BattleWon ->
; BattleTutorialComplete confirms the account is done (flags.BT=1, written
; by the caller).
;===============================================================================

BTT_Log(msg) {
    global session
    LogInfo("[" . session.get("scriptName") . "] " . msg, "BattleTutorial.txt")
}

BTT_Fail(msg) {
    BTT_Log("FAIL: " . msg)
    CreateStatusMessage("Battle fail: " . msg,,,, false, true)
    return false
}

; Flow milestones on the status bar (bottom of the MuMu window), same
; channel the other modes use. Persist=true: the message stays up until
; the next one replaces it, since milestones can be minutes apart.
BTT_Status(msg) {
    BTT_Log(msg)
    CreateStatusMessage("Battle: " . msg,,,, false, true)
}

; ---- needle table: window-space coords, same as the test script ----
; fmt: [imageFile, x1, y1, x2, y2, tapX, tapY, variation]
BTT_Needles() {
    global g_bttNeedles
    if (IsObject(g_bttNeedles))
        return g_bttNeedles
    g_bttNeedles := {}
    g_bttNeedles["BattleActivated"] := ["BattleActivated.png", 176, 503, 194, 520, 185, 512, 25]
    g_bttNeedles["BattleGuide"]     := ["BattleGuide.png",     235, 339, 242, 350, 238, 344, 25]
    g_bttNeedles["BattleTutorial"]  := ["BattleTutorial.png",  115, 118, 152, 150, 134, 134, 25]
    g_bttNeedles["BattleTutorialEnd"] := ["BattleTutorialEnd.png", 176, 202, 213, 259, 194, 230, 25]
    g_bttNeedles["BattleInTutorial"] := ["BattleInTutorial.png", 127, 226, 140, 247, 134, 236, 25]
    g_bttNeedles["00Hand"]          := ["HandPointingUp.png",  110, 308, 172, 372, 143, 354, 85]
    g_bttNeedles["01TapAndHold"]    := ["HandPointingUp.png@180", 105, 441, 165, 495, 132, 461, 85]
    g_bttNeedles["01Hand"] := ["HandPointingTopLeft.png", 136, 320, 179, 356, 158, 338, 85]
    g_bttNeedles["01HandBench"] := ["HandPointingTopLeft.png", 136, 425, 180, 462, 158, 444, 85]
    g_bttNeedles["01Start"]         := ["HandPointingTopLeft.png@90", 194, 245, 250, 305, 228, 258, 85]
    g_bttNeedles["02Hand"] := ["HandPointingTopLeft.png", 129, 314, 177, 356, 138, 330, 85]
    g_bttNeedles["02Gnaw"] := ["HandPointingTopLeft.png", 149, 427, 197, 469, 154, 438, 85]
    g_bttNeedles["03Hand"] := ["HandPointingTopLeft.png", 132, 316, 180, 358, 156, 345, 85]
    g_bttNeedles["03Energy"]        := ["EnergyAssigned.png",  219, 474, 263, 522, 100, 376, 50]
    g_bttNeedles["04Hand"] := ["HandPointingTopLeft.png", 135, 320, 176, 351, 156, 336, 85]
    g_bttNeedles["04Tackle"] := ["HandPointingTopLeft.png", 145, 423, 193, 465, 245, 436, 85]
    g_bttNeedles["04HandBench"] := ["HandPointingTopLeft.png", 133, 422, 181, 464, 138, 450, 85]
    g_bttNeedles["04HandBench2"] := ["HandPointingTopLeft.png", 130, 434, 178, 476, 0, 0, 85]
    g_bttNeedles["05Energy"]        := ["EnergyAssigned.png",  219, 474, 263, 522, 146, 342, 50]
    g_bttNeedles["05Energy2"]       := ["EnergyAssigned.png",  219, 474, 263, 522, 246, 436, 50]
    g_bttNeedles["05Rollout"] := ["HandPointingTopLeft.png", 145, 423, 193, 465, 245, 436, 85]
    g_bttNeedles["05EnergyHand"] := ["HandPointingTopLeft.png", 132, 316, 180, 358, 157, 340, 85]
    g_bttNeedles["05TapAndHold"]    := ["HandPointingUp.png",  110, 308, 172, 372, 146, 345, 85]
    g_bttNeedles["06TapAndHold"]    := ["HandPointingUp.png@180", 105, 443, 165, 498, 132, 466, 85]
    g_bttNeedles["06Drag"] := ["HandPointingTopLeft.png", 127, 480, 187, 534, 153, 509, 85]
    g_bttNeedles["06Hand"] := ["HandPointingTopLeft.png", 123, 308, 183, 362, 154, 336, 85]
    g_bttNeedles["06CrimsonStorm"] := ["HandPointingTopLeft.png", 145, 417, 193, 459, 146, 430, 85]
    g_bttNeedles["06Solo"] := ["HandPointingTopLeft.png", 190, 386, 250, 440, 202, 402, 85]
    g_bttNeedles["06StepUp"] := ["HandPointingTopLeft.png", 190, 386, 250, 440, 202, 402, 85]
    g_bttNeedles["06StepUpBattle"] := ["HandPointingTopLeft.png", 124, 261, 184, 315, 146, 286, 85]
    g_bttNeedles["AutoOff"]         := ["AutoOff.png",         242, 493, 256, 507, 249, 500, 25]
    g_bttNeedles["StepUp"]          := ["StepUp.png",          200, 377, 212, 389, 206, 383, 25]
    g_bttNeedles["BattleLobby"]     := ["BattleLobby.png",     116,  89, 151, 120, 134, 104, 120]
    g_bttNeedles["AutoOn"]          := ["AutoOn.png",          242, 493, 256, 507, 249, 500, 25]
    g_bttNeedles["BattleToast"] := ["BattleToast.png", 127, 425, 140, 440, 134, 432, 25]
    g_bttNeedles["BattleWon"]       := ["BattleWon.png",       240,  42, 273,  69, 256,  56, 35]
    g_bttNeedles["BattleLost"]      := ["BattleLost.png",      240,  42, 273,  69, 256,  56, 35]
    g_bttNeedles["BattleTie"]       := ["BattleTie.png",       240,  42, 273,  69, 256,  56, 35]
    g_bttNeedles["BattleTutorialComplete"] := ["BattleTutorialComplete.png", 198, 271, 256, 325, 227, 298, 25]
    g_bttNeedles["BattleSingleTutorialComplete"] := ["BattleSingleTutorialComplete.png", 129, 252, 150, 271, 140, 262, 25]
    g_bttNeedles["CommunityTut"] := ["HandPointingTopLeft.png", 99, 446, 159, 500, 0, 0, 85]
    return g_bttNeedles
}

; Needles that match by shape instead of color: name -> min score %.
; Their PNGs are two-state masks (opaque dark = navy pixel required,
; opaque bright = non-navy pixel required). See MaskMatch.ahk.
BTT_MaskThreshold(name) {
    static m
    if (!IsObject(m))
        m := { "00Hand": 85, "01Hand": 85, "01HandBench": 85, "01TapAndHold": 85
            , "01Start": 85, "02Hand": 85, "02Gnaw": 85
            , "03Hand": 85, "04Hand": 85, "04HandBench": 85, "04HandBench2": 85
            , "04Tackle": 85, "05EnergyHand": 85, "05Rollout": 85, "06Drag": 85
            , "05TapAndHold": 85, "06TapAndHold": 85
            , "06CrimsonStorm": 85, "06Hand": 85, "06Solo": 85, "06StepUp": 85
            , "06StepUpBattle": 85, "CommunityTut": 85 }
    return m.HasKey(name) ? m[name] : 0
}

; window -> device conversion (same as adbClick)
BTT_DevX(wx) {
    return Round(wx * 540.0 / 283.0)
}

BTT_DevY(wy) {
    return Round((wy - 40) * 960.0 / 488.0)
}

BTT_DevTap(dx, dy) {
    adbWriteRaw("input tap " . dx . " " . dy)
    ImageFrameCache_Invalidate()
    waitadb()
}

BTT_Tap(wx, wy) {
    adbClick_wbb(wx, wy)
}

; (30,360) and (268,370) sit on mission rows while the hub list is at the
; top (02 and 03). Advance taps use the top edge until the header is gone.
BTT_BlindTap(wx, wy) {
    if (BTT_Match("BattleTutorial"))
        BTT_Tap(250, 90)
    else
        BTT_Tap(wx, wy)
}

BTT_Drag(wx1, wy1, wx2, wy2, durMs) {
    Sleep, 450   ; settle: let the previous spam tap's touch-up land first
    x1 := BTT_DevX(wx1), y1 := BTT_DevY(wy1)
    x2 := BTT_DevX(wx2), y2 := BTT_DevY(wy2)
    adbSwipe(x1 . " " . y1 . " " . x2 . " " . y2 . " " . durMs)
    BTT_Log("drag win(" . wx1 . "," . wy1 . ")->(" . wx2 . "," . wy2 . ") dev(" . x1 . "," . y1 . ")->(" . x2 . "," . y2 . ") " . durMs . "ms")
}

; ErrorCheckInScreen minus Common_Error_NoBackground_1Button. That needle
; is a flat blue patch and matches tutorial UI that is not an error.
BTT_ErrorCheck(pBitmap) {
    global needlesDict, errorImageList, errorFuncList, interceptProc, g_lastErrorPopupTick, g_lastErrorPopupName
    if (interceptProc)
        return
    imagePath := A_ScriptDir . "\Needles\"
    For key, value in errorImageList {
        if (value = "Common_Error_NoBackground_1Button" || value = "Common_PopupXButtonInMain")
            continue
        needleObj := needlesDict.Get(value)
        pNeedle := GetNeedle(imagePath . needleObj.imageName . ".png")
        if (pBitmap)
            vRet := Gdip_ImageSearch_wbb(pBitmap, pNeedle, vPosXY
                , needleObj.coords.startX
                , needleObj.coords.startY
                , needleObj.coords.endX
                , needleObj.coords.endY
                , 20)
        else
            vRet := ImageSearchClient(pNeedle, needleObj.coords.startX, needleObj.coords.startY
                , needleObj.coords.endX, needleObj.coords.endY, 20, vPosXY)
        if (vRet = 1) {
            g_lastErrorPopupTick := A_TickCount
            g_lastErrorPopupName := value
            LogThrottled("warn", "errorPopup_" . value, "Game error popup detected | popup=" . value)
            errorFuncList[value].Call()
        }
    }
}

; Pack mask offsets once. Object string fields truncate at the first 0,
; so the bytes live in the object's capacity buffer.
BTT_StoreOffs(o, key, list) {
    n := list.Length()
    bytes := (n < 1 ? 1 : n) * 2
    VarSetCapacity(buf, bytes, 0)
    Loop, % n
        NumPut(list[A_Index], buf, (A_Index - 1) * 2, "UShort")
    o.SetCapacity(key, bytes)
    DllCall("RtlMoveMemory", "ptr", o.GetAddress(key), "ptr", &buf, "ptr", bytes)
    o[key . "N"] := n
}

BTT_MaskPacked(name) {
    static cache := {}
    if (cache.HasKey(name))
        return cache[name]
    n := BTT_Needles()[name]
    mask := MM_LoadMask(A_ScriptDir . "\Needles\" . n[1])
    o := {}
    BTT_StoreOffs(o, "navy", mask.navy)
    BTT_StoreOffs(o, "yellow", mask.yellow)
    BTT_StoreOffs(o, "other", mask.other)
    o.total := mask.total
    o.w := mask.w
    o.h := mask.h
    cache[name] := o
    return o
}

BTT_MaskDll() {
    static path := "", tried := false
    if (tried)
        return path
    tried := true
    candidate := A_ScriptDir . "\Include\MaskMatch.dll"
    if (FileExist(candidate) && DllCall("LoadLibrary", "Str", candidate, "Ptr"))
        path := candidate
    return path
}

; The window's already-composed surface. No print message, so the window is not asked to redraw.
BTT_HandDll() {
    ; Same switch as the other captures: until RegionCap_SelfTest picks a method, BTT_Match uses the normal needle search.
    return RegionCap_DllPath()
}

BTT_GrabFast(x, y, rw, rh) {
    global session, g_bttScan, g_bttStride
    static hdc := 0, hbm := 0, obm := 0, bits := 0, cw := 0, ch := 0, announced := 0
    dll := BTT_HandDll()
    if (!dll || rw < 2 || rh < 2)
        return false
    hwnd := getMuMuHwnd(session.get("winTitle"))
    if (!hwnd)
        return false
    if (rw != cw || rh != ch) {
        if (hdc) {
            DllCall("SelectObject", "ptr", hdc, "ptr", obm)
            DllCall("DeleteObject", "ptr", hbm)
            DllCall("DeleteDC", "ptr", hdc)
        }
        hdc := DllCall("CreateCompatibleDC", "ptr", 0, "ptr")
        VarSetCapacity(bi, 40, 0)
        NumPut(40, bi, 0, "uint"), NumPut(rw, bi, 4, "uint"), NumPut(-rh, bi, 8, "int")
        NumPut(1, bi, 12, "ushort"), NumPut(32, bi, 14, "ushort"), NumPut(0, bi, 16, "uint")
        hbm := DllCall("CreateDIBSection", "ptr", hdc, "ptr", &bi, "uint", 0, "ptr*", bits:=0, "ptr", 0, "uint", 0, "ptr")
        obm := DllCall("SelectObject", "ptr", hdc, "ptr", hbm, "ptr")
        cw := rw, ch := rh
    }
    if (!DllCall(dll . "\HC_Copy", "ptr", hwnd, "int", x, "int", y, "int", rw, "int", rh, "ptr", bits, "int", rw * 4, "int"))
        return false
    if (!announced) {
        announced := 1
        BTT_Log("hand capture from the composed surface")
    }
    g_bttScan := bits
    g_bttStride := rw * 4
    return bits != 0
}

; Small rectangle for the completion banner only. Hands do not use this.
BTT_GrabRect(x, y, rw, rh) {
    global session, g_bttScan, g_bttStride, g_bttRectHbm
    static hdc := 0, hbm := 0, obm := 0, bits := 0, cw := 0, ch := 0
    if (rw < 2 || rh < 2)
        return false
    hwnd := getMuMuHwnd(session.get("winTitle"))
    if (!hwnd)
        return false
    if DllCall("IsIconic", "ptr", hwnd)
        DllCall("ShowWindow", "ptr", hwnd, "int", 4)
    if (rw != cw || rh != ch) {
        if (hdc) {
            DllCall("SelectObject", "ptr", hdc, "ptr", obm)
            DllCall("DeleteObject", "ptr", hbm)
            DllCall("DeleteDC", "ptr", hdc)
        }
        hdc := DllCall("CreateCompatibleDC", "ptr", 0, "ptr")
        VarSetCapacity(bi, 40, 0)
        NumPut(40, bi, 0, "uint"), NumPut(rw, bi, 4, "uint"), NumPut(-rh, bi, 8, "int")
        NumPut(1, bi, 12, "ushort"), NumPut(32, bi, 14, "ushort"), NumPut(0, bi, 16, "uint")
        hbm := DllCall("CreateDIBSection", "ptr", hdc, "ptr", &bi, "uint", 0, "ptr*", bits:=0, "ptr", 0, "uint", 0, "ptr")
        obm := DllCall("SelectObject", "ptr", hdc, "ptr", hbm, "ptr")
        cw := rw, ch := rh
        g_bttRectHbm := hbm
    }
    VarSetCapacity(pt, 8, 0)
    NumPut(x, pt, 0, "int"), NumPut(y, pt, 4, "int")
    DllCall("ClientToScreen", "ptr", hwnd, "ptr", &pt)
    sx := NumGet(pt, 0, "int"), sy := NumGet(pt, 4, "int")
    sdc := DllCall("GetDC", "ptr", 0, "ptr")
    DllCall("BitBlt", "ptr", hdc, "int", 0, "int", 0, "int", rw, "int", rh, "ptr", sdc, "int", sx, "int", sy, "uint", 0x00CC0020)
    DllCall("ReleaseDC", "ptr", 0, "ptr", sdc)
    g_bttScan := bits, g_bttStride := rw * 4
    return bits != 0
}

; BattleSingleTutorialComplete, copied from its own rectangle.
BTT_BannerUp() {
    global g_bttRectHbm
    static pToken := 0
    n := BTT_Needles()["BattleSingleTutorialComplete"]
    if (!pToken)
        pToken := Gdip_Startup()
    x1 := n[2] - 20, y1 := n[3] - 20
    rw := n[4] + 20 - x1, rh := n[5] + 20 - y1
    if (!BTT_GrabRect(x1, y1, rw, rh))
        return false
    DllCall("gdiplus\GdipCreateBitmapFromHBITMAP", "ptr", g_bttRectHbm, "ptr", 0, "ptr*", pBitmap:=0)
    if (!pBitmap)
        return false
    pNeedle := GetNeedle(A_ScriptDir . "\Needles\" . n[1])
    found := Gdip_ImageSearch(pBitmap, pNeedle.needle, pos, 0, 0, rw, rh, n[8])
    Gdip_DisposeImage(pBitmap)
    return found = 1
}

; Hand mask inside its box, read from the composed surface. Returns [x,y] or 0.
; ran is set to true only when both DLLs loaded and the copy succeeded, so a
; false ran means "not searched" and the caller must use the AHK path.
BTT_MaskAt(name, expand, ByRef ran) {
    global session, g_bttScan, g_bttStride
    ran := false
    n := BTT_Needles()[name]
    dll := BTT_MaskDll()
    mask := BTT_MaskPacked(name)
    if (!dll || !mask.total)
        return 0
    hwnd := getMuMuHwnd(session.get("winTitle"))
    if (!hwnd)
        return 0
    VarSetCapacity(Rect, 16)
    DllCall("GetClientRect", "ptr", hwnd, "ptr", &Rect)
    fw := NumGet(Rect, 8, "int"), fh := NumGet(Rect, 12, "int")
    x1 := n[2] - expand, y1 := n[3] - expand, x2 := n[4] + expand, y2 := n[5] + expand
    if (x1 < 0)
        x1 := 0
    if (y1 < 0)
        y1 := 0
    if (x2 > fw)
        x2 := fw
    if (y2 > fh)
        y2 := fh
    rw := x2 - x1, rh := y2 - y1
    if (rw < mask.w || rh < mask.h)
        return 0
    if (!BTT_GrabFast(x1, y1, rw, rh))
        return 0
    ran := true
    thr := BTT_MaskThreshold(name)
    minHits := Ceil(mask.total * thr / 100.0)
    VarSetCapacity(outX, 4, 0), VarSetCapacity(outY, 4, 0), VarSetCapacity(outHits, 4, 0)
    found := DllCall(dll . "\MM_Search"
        , "Ptr", g_bttScan, "Int", g_bttStride, "Int", rw, "Int", rh
        , "Ptr", mask.GetAddress("navy"), "Int", mask.navyN
        , "Ptr", mask.GetAddress("yellow"), "Int", mask.yellowN
        , "Ptr", mask.GetAddress("other"), "Int", mask.otherN
        , "Int", mask.w, "Int", mask.h, "Int", minHits
        , "Ptr", &outX, "Ptr", &outY, "Ptr", &outHits, "Int")
    if (!found)
        return 0
    x := x1 + NumGet(outX, 0, "Int"), y := y1 + NumGet(outY, 0, "Int")
    score := NumGet(outHits, 0, "Int") / mask.total * 100
    static lastName := "", lastX := -999, lastY := -999
    if (name != lastName || Abs(x - lastX) > 3 || Abs(y - lastY) > 3) {
        BTT_Log(name . " mask " . Format("{:.1f}", score) . "% at " . x . "," . y)
        lastName := name, lastX := x, lastY := y
    }
    return [x, y]
}

; Search needle inside its authored region on a fresh capture. Returns [x,y] or 0.
; expand=20: tutorial pointers bounce, a tight region misses them mid-animation
BTT_Match(name, expand := 20) {
    global session
    static pTokenLocal := 0, nextErrCheck := 0
    if (!pTokenLocal)
        pTokenLocal := Gdip_Startup()
    ; heartbeat: BT runs outlive the monitor's 11-minute stuck threshold
    ; (7 missions + unbounded battle retries). Every wait loop funnels
    ; through here, so this keeps the watchdog fed the whole run.
    writeLastActivityEpoch(session.get("scriptName"), 4000)
    if (BTT_MaskThreshold(name)) {
        pos := BTT_MaskAt(name, expand, ran)
        if (ran) {
            ; The fast path never sees the whole window, so error popups
            ; are checked on a throttled full capture.
            if (A_TickCount >= nextErrCheck) {
                nextErrCheck := A_TickCount + 1500
                if (pErr := from_window(getMuMuHwnd(session.get("winTitle")))) {
                    BTT_ErrorCheck(pErr)
                    Gdip_DisposeImage(pErr)
                }
            }
            return pos
        }
    }
    n := BTT_Needles()[name]
    file := n[1]
    if (p := InStr(file, "@"))
        file := SubStr(file, 1, p - 1)
    pNeedle := GetNeedle(A_ScriptDir . "\Needles\" . file)
    x1 := n[2] - expand, y1 := n[3] - expand, x2 := n[4] + expand, y2 := n[5] + expand
    if (x1 < 0)
        x1 := 0
    if (y1 < 0)
        y1 := 0
    if (thr := BTT_MaskThreshold(name)) {
        pBitmap := from_window(getMuMuHwnd(session.get("winTitle")))
        if (!pBitmap) {
            BTT_Log(name . ": capture failed")
            return 0
        }
        Gdip_GetImageDimensions(pBitmap, bw, bh)
        if (x2 > bw)
            x2 := bw
        if (y2 > bh)
            y2 := bh
        r := MM_MaskSearch(pBitmap, MM_LoadMask(A_ScriptDir . "\Needles\" . n[1]), x1, y1, x2, y2)
        BTT_ErrorCheck(pBitmap)
        Gdip_DisposeImage(pBitmap)
        if (r && r[3] * 100 >= thr) {
            BTT_Log(name . " mask " . Format("{:.1f}", r[3] * 100) . "% at " . r[1] . "," . r[2])
            return [r[1], r[2]]
        }
        return 0
    }
    found := ImageSearchClient(pNeedle, x1, y1, x2, y2, n[8], pos)
    BTT_ErrorCheck(0)
    if (found && RegExMatch(pos, "(\d+)\s*,\s*(\d+)", m))
        return [m1 + 0, m2 + 0]
    return 0
}

; Tap (tx,ty) until needle matches, or timeout. Returns true when matched.
BTT_ClickUntilNeedle(name, tx, ty, timeoutSec) {
    deadline := A_TickCount + timeoutSec * 1000
    Loop {
        if (pos := BTT_Match(name)) {
            BTT_Log(name . " matched at " . pos[1] . "," . pos[2])
            return true
        }
        if (A_TickCount > deadline)
            return BTT_Fail(name . " not found within " . timeoutSec . "s")
        BTT_BlindTap(tx, ty)
        Sleep, 120
    }
}

; Repeat the action while the prompt needle is up. Drag prompts animate the
; hand glyph along the drag path, so a next-step needle at the destination
; can fire mid-animation - instead this waits for the prompt to be absent
; for gonePolls consecutive polls, longer than the animation's excursion
; away from its source spot (the hand always returns to it).
BTT_ActUntilGone(cur, action, timeoutSec := 45, settleMs := 2000, gonePolls := 8) {
    deadline := A_TickCount + timeoutSec * 1000
    lastAct := 0, acts := 0, misses := 0, seen := false
    Loop {
        if (BTT_Match(cur)) {
            misses := 0, seen := true
            if (A_TickCount - lastAct >= settleMs) {
                if (acts)
                    BTT_Log(cur . " still up - repeating the action")
                action.Call()
                acts++
                lastAct := A_TickCount
            }
        } else {
            ; misses only count after the prompt was seen once - otherwise an
            ; animated hand in transit (or a delayed prompt) would read as
            ; "already done" and silently skip a step the game still wants
            if (seen) {
                misses++
                if (misses >= gonePolls) {
                    BTT_Log(cur . " gone for " . gonePolls . " polls")
                    return true
                }
            }
            BTT_BlindTap(30, 360)
        }
        if (A_TickCount > deadline)
            return BTT_Fail(cur . (seen ? " still present" : " never appeared") . " after " . timeoutSec . "s")
        Sleep, 120
    }
}

; Tap (tx,ty) until the needle stops matching twice in a row.
BTT_ClickUntilGone(name, tx, ty, timeoutSec, appearGraceMs := 2000) {
    deadline := A_TickCount + timeoutSec * 1000
    start := A_TickCount
    misses := 0, seen := false
    Loop {
        if (BTT_Match(name)) {
            misses := 0
            seen := true
        } else if (seen) {
            misses++
            if (misses >= 2) {
                BTT_Log(name . " gone")
                return true
            }
        } else if (A_TickCount - start > appearGraceMs) {
            BTT_Log(name . " never appeared - already gone")
            return true
        }
        if (A_TickCount > deadline)
            return BTT_Fail(name . " still present after " . timeoutSec . "s")
        BTT_BlindTap(tx, ty)
        Sleep, 120
    }
}

; True only if the needle matches continuously for the whole window -
; result banners persist, a transient frame that false-matches does not.
BTT_StableMatch(name, ms) {
    deadline := A_TickCount + ms
    while (A_TickCount < deadline) {
        if (!BTT_Match(name))
            return false
        Sleep, 200
    }
    return true
}

BTT_WaitNeedle(name, timeoutSec) {
    deadline := A_TickCount + timeoutSec * 1000
    Loop {
        if (pos := BTT_Match(name)) {
            BTT_Log(name . " matched at " . pos[1] . "," . pos[2])
            return pos
        }
        if (A_TickCount > deadline)
            return BTT_Fail(name . " not found within " . timeoutSec . "s")
        Sleep, 100
    }
}

; ---- device-space screenshot + OCR ----
BTT_DevShot() {
    global session
    f := A_Temp . "\btt_shot_" . session.get("scriptName") . ".png"
    cmd := """" . session.get("adbPath") . """ -s " . AdbAddress() . " exec-out screencap -p > """ . f . """"
    RunWait, %ComSpec% /c "%cmd%", , Hide
    if (!FileExist(f))
        BTT_Log("screencap failed")
    return f
}

; ARGB -> {r,g,b}; avg of a 5x5 patch around (x,y) on the shot file
BTT_PixelAvg(shotFile, x, y) {
    static pTokenLocal := 0
    if (!pTokenLocal)
        pTokenLocal := Gdip_Startup()
    pBmp := Gdip_CreateBitmapFromFile(shotFile)
    if (!pBmp)
        return ""
    r := 0, g := 0, b := 0, n := 0
    Loop, 5 {
        yy := y - 2 + A_Index - 1
        Loop, 5 {
            xx := x - 2 + A_Index - 1
            ARGB := Gdip_GetPixel(pBmp, xx, yy)
            r += (ARGB >> 16) & 0xFF
            g += (ARGB >> 8) & 0xFF
            b += ARGB & 0xFF
            n++
        }
    }
    Gdip_DisposeImage(pBmp)
    return {r: r//n, g: g//n, b: b//n}
}

BTT_IsBlue(c) {
    ; active badge = saturated blue; locked = light gray
    return (c.b - c.r > 50 && c.b > 140)
}

; Scan visible mission badges: OCR digits + color classify.
; Device space: badge column ~x 45-115, rows y ~300-900.
BTT_ScanMissions() {
    shot := BTT_DevShot()
    if (!FileExist(shot))
        return BTT_Fail("screencap failed")
    words := RapidOcr_Run(shot, "", 30, 290, 140, 610)
    if (!IsObject(words) || words.MaxIndex() = "")
        return BTT_Fail("OCR returned nothing on badge column")

    missions := []
    for _, w in words {
        t := Trim(w.text)
        if RegExMatch(t, "^\d{1,2}$") {
            ; badge pill is left of the digits: sample inside the colored arc
            c := BTT_PixelAvg(shot, w.x - 14, w.y + w.h // 2)
            if (!c)
                c := BTT_PixelAvg(shot, w.x + w.w + 8, w.y + w.h // 2)
            missions.Push({num: t + 0, y: w.y, cy: w.y + w.h // 2, cx: w.x + w.w // 2, blue: c ? BTT_IsBlue(c) : "?", rgb: c})
        }
    }
    if (missions.MaxIndex() = "")
        return BTT_Fail("no mission numbers found in column")

    ; sort by y
    Loop, % missions.MaxIndex() - 1 {
        i := A_Index
        Loop, % missions.MaxIndex() - i {
            j := A_Index
            if (missions[j].y > missions[j+1].y) {
                tmp := missions[j], missions[j] := missions[j+1], missions[j+1] := tmp
            }
        }
    }

    ; one-line report: B = blue/active, - = gray/locked
    s := "", lastBlue := ""
    for _, m in missions {
        s .= Format("{:02}", m.num) . (m.blue = 1 ? "B" : (m.blue = 0 ? "-" : "?")) . " "
        if (m.blue = 1)
            lastBlue := m.num
    }
    BTT_Log("scan: " . s . "| last blue " . (lastBlue = "" ? "none" : Format("{:02}", lastBlue)))
    return missions
}

; Contiguous mission numbers, at least two, blues as a prefix of grays.
; A lone digit or a blue after a gray is not a frontier.
BTT_ScanValid(missions) {
    if (!IsObject(missions) || missions.MaxIndex() < 2)
        return false
    arr := []
    for _, m in missions
        arr.Push(m)
    Loop, % arr.MaxIndex() - 1 {
        i := A_Index
        Loop, % arr.MaxIndex() - i {
            j := A_Index
            if (arr[j].num > arr[j+1].num) {
                tmp := arr[j], arr[j] := arr[j+1], arr[j+1] := tmp
            }
        }
    }
    prev := "", seenGray := false
    for _, m in arr {
        if (m.blue = "?")
            return false
        if (m.blue != 0 && m.blue != 1)
            return false
        if (prev != "" && m.num != prev + 1)
            return false
        if (m.blue = 0)
            seenGray := true
        else if (seenGray)
            return false
        prev := m.num
    }
    return true
}

; Last blue badge before the first gray. Scrolls down until a valid read
; shows that gray (or mission 7+). Does not accept a broken OCR read, and
; does not scroll back up: the caller enters the mission on this window.
BTT_Frontier(missions) {
    Loop, 8 {
        if (!IsObject(missions))
            missions := BTT_ScanMissions()
        if (!IsObject(missions))
            return BTT_Fail("frontier scan failed")
        valid := BTT_ScanValid(missions)
        lastBlue := "", firstGray := "", maxSeen := ""
        for _, m in missions {
            if (m.blue = 1 && (lastBlue = "" || m.num > lastBlue))
                lastBlue := m.num
            else if (m.blue = 0 && lastBlue != "" && m.num > lastBlue && (firstGray = "" || m.num < firstGray))
                firstGray := m.num
            if (maxSeen = "" || m.num > maxSeen)
                maxSeen := m.num
        }
        BTT_Log("frontier step: lastBlue " . (lastBlue = "" ? "none" : Format("{:02}", lastBlue))
            . " gray " . (firstGray = "" ? "none" : Format("{:02}", firstGray))
            . " max " . maxSeen . " valid " . valid)
        if (valid && (lastBlue = "" || firstGray != "" || maxSeen >= 7)) {
            startNum := (lastBlue = "" ? 0 : lastBlue)
            BTT_Log("frontier: mission " . Format("{:02}", startNum) . (firstGray != "" ? " (next locked " . Format("{:02}", firstGray) . ")" : ""))
            return {num: startNum, missions: missions}
        }
        BTT_ScrollMissions("down")
        missions := BTT_ScanMissions()
    }
    return BTT_Fail("no valid frontier")
}

; OCR the badge column: returns count of mission-number boxes still visible.
; Zero = we left the hub (inside a mission or a dialog covers the column).
BTT_HubNumbersVisible() {
    shot := BTT_DevShot()
    if (!FileExist(shot))
        return -1
    words := RapidOcr_Run(shot, "", 30, 290, 140, 610)
    n := 0
    if (IsObject(words))
        for _, w in words
            if RegExMatch(Trim(w.text), "^\d{1,2}$")
                n++
    return n
}

; Swipe over the mission rows to reveal missions outside the visible window.
BTT_ScrollMissions(dir) {
    if (dir = "down")
        adbSwipe("8 700 8 350 400")
    else
        adbSwipe("8 350 8 700 400")
    BTT_Log("scroll missions " . dir)
    Sleep, 800
}

; Scan the badge column with retries: post-mission reward banners (BSTC),
; BTEnd and overlay tutorials can cover it. Dismisses them while retrying.
BTT_ScanHubRobust(timeoutSec := 15) {
    deadline := A_TickCount + timeoutSec * 1000
    missions := ""
    while (!IsObject(missions) && A_TickCount < deadline) {
        if (BTT_Match("BattleSingleTutorialComplete")) {
            BTT_Tap(140, 358)            ; reward banner OK
            Sleep, 800
        } else if (BTT_Match("BattleTutorialEnd")) {
            BTT_Tap(142, 432)            ; dev(271,771)
            Sleep, 600
        } else {
            missions := BTT_ScanMissions()
            if (!IsObject(missions)) {
                BTT_BlindTap(268, 370)        ; dev(511,649) - overlay dismiss
                Sleep, 700
            }
        }
    }
    return missions
}

; Scroll the hub mission list until every number in want[] shows up in the
; scan, or the list stops moving (top/bottom reached).
BTT_RevealMissions(missions, want, maxScrolls := 6) {
    prevKey := ""
    Loop, % maxScrolls + 1 {
        if (!IsObject(missions))
            return false
        minSeen := "", maxSeen := "", seen := {}
        for _, m in missions {
            seen[m.num] := 1
            if (minSeen = "" || m.num < minSeen)
                minSeen := m.num
            if (maxSeen = "" || m.num > maxSeen)
                maxSeen := m.num
        }
        allVisible := true, wantMax := ""
        for _, n in want {
            if (!seen.HasKey(n))
                allVisible := false
            if (wantMax = "" || n > wantMax)
                wantMax := n
        }
        if (allVisible)
            return missions
        key := minSeen . "-" . maxSeen
        ; 07 always follows 06 after a wider gap: only a repeated window with
        ; 07 already seen proves the list cannot reveal more - otherwise the
        ; gap may just have scrolled through without new numbers
        if ((key = prevKey && maxSeen >= 7) || A_Index > maxScrolls) {
            BTT_Log("list cannot reveal more (window " . key . ")")
            return missions
        }
        prevKey := key
        BTT_ScrollMissions(wantMax > maxSeen ? "down" : "up")
        missions := BTT_ScanMissions()
    }
    return missions
}

; Tap the mission number until BattleInTutorial proves we're inside (or the
; badge column is covered by something we dismiss). If the target isn't in
; the scan, scroll the list and rescan (BTT_RevealMissions).
BTT_EnterMission(ByRef missions, num) {
    missions := BTT_RevealMissions(missions, [num])
    if (!IsObject(missions))
        return false
    rowX := "", rowY := "", rowBlue := ""
    for _, m in missions
        if (m.num = num)
            rowX := m.cx, rowY := m.cy, rowBlue := m.blue
    if (rowY = "")
        return BTT_Fail("mission " . Format("{:02}", num) . " not found")
    if (rowBlue = 0) {
        ; the badge may still be unlocking after the previous mission -
        ; give it one rescan before failing instead of tapping a gray row
        Sleep, 2000
        missions := BTT_ScanMissions()
        if (IsObject(missions))
            for _, m in missions
                if (m.num = num)
                    rowX := m.cx, rowY := m.cy, rowBlue := m.blue
        if (rowBlue = 0)
            return BTT_Fail("mission " . Format("{:02}", num) . " still locked (gray)")
    }
    deadline := A_TickCount + 45000
    Loop {
        if (BTT_Match("BattleInTutorial")) {
            BTT_Log("BattleInTutorial matched - inside mission " . Format("{:02}", num))
            return true
        }
        if (BTT_Match("BattleTutorialEnd")) {
            BTT_Log("BTEnd during entry - dismissing")
            BTT_Tap(142, 432)
            Sleep, 600
            continue
        }
        if (BTT_Match("BattleSingleTutorialComplete")) {
            BTT_Log("reward banner during entry - dismissing OK")
            BTT_Tap(140, 358)
            Sleep, 600
            continue
        }
        if (BTT_HubNumbersVisible() = 0) {
            ; numbers gone could mean entering the mission - or a big
            ; tutorial covering the column. Confirm inside a short window.
            inner := A_TickCount + 8000
            covered := false
            while (A_TickCount < inner && A_TickCount < deadline) {
                if (BTT_Match("BattleInTutorial")) {
                    BTT_Log("BattleInTutorial matched - inside mission " . Format("{:02}", num))
                    return true
                }
                if (BTT_Match("BattleTutorialEnd")) {
                    BTT_Log("BTEnd covered the list - dismissing")
                    BTT_Tap(142, 432)
                    Sleep, 600
                    covered := true
                    break
                }
                if (BTT_Match("BattleSingleTutorialComplete")) {
                    BTT_Log("reward banner covered the list - dismissing OK")
                    BTT_Tap(140, 358)
                    Sleep, 600
                    covered := true
                    break
                }
                if (BTT_HubNumbersVisible() > 0) {
                    covered := true
                    break
                }
                Sleep, 300
            }
            if (!covered) {
                BTT_Log("badge numbers gone - inside mission " . Format("{:02}", num))
                return true
            }
            continue
        }
        if (A_TickCount > deadline)
            return BTT_Fail("still in hub after 45s")
        BTT_DevTap(rowX, rowY)
        BTT_Log("tap mission number dev(" . rowX . "," . rowY . ")")
        Sleep, 1500
    }
}

; Long-press at (devX,devY) until the needle stays unmatched for goneMs
; straight (the pointer flickers during the press, bursts of misses lie).
BTT_HoldUntilGone(name, devX, devY, timeoutSec, holdMs := 300, goneMs := 700) {
    deadline := A_TickCount + timeoutSec * 1000
    lastMatch := A_TickCount
    Loop {
        if (BTT_Match(name))
            lastMatch := A_TickCount
        else if (A_TickCount - lastMatch >= goneMs) {
            BTT_Log(name . " gone")
            return true
        }
        if (A_TickCount > deadline)
            return BTT_Fail(name . " still present after " . timeoutSec . "s")
        adbSwipe(devX . " " . devY . " " . devX . " " . devY . " " . holdMs)
        Sleep, 200
    }
}

; hub detection: header needle, plus visible mission numbers via OCR as
; a second proof. OCR is slow (~1.5s) so callers should not run it every
; loop iteration.
BTT_SeesHub() {
    if (BTT_Match("BattleTutorial"))
        return true
    n := BTT_HubNumbersVisible()
    if (n > 0) {
        BTT_Log("hub numbers visible (" . n . ") - in hub")
        return true
    }
    return false
}

; Shared mission ending: tap until the completion banner shows (dismiss its
; OK) or we're back in the hub (already-completed missions skip the banner).
BTT_FinishMission(tag) {
    deadline := A_TickCount + 120000
    nextOcr := 0
    Loop {
        if (BTT_Match("BattleSingleTutorialComplete")) {
            BTT_Log("BattleSingleTutorialComplete matched")
            BTT_Tap(140, 358)
            BTT_Log("dismissed completion OK")
            Sleep, 1500
            return "first"
        }
        if (A_TickCount >= nextOcr) {
            nextOcr := A_TickCount + 3000
            n := BTT_HubNumbersVisible()
            if (n > 0) {
                ; grace: a first-time banner can land just after the hub
                ; does - confirm "repeat" only if BSTC stays absent
                Sleep, 2000
                if (BTT_Match("BattleSingleTutorialComplete"))
                    continue
                BTT_Log("hub numbers visible (" . n . ") - back in hub")
                return "repeat"
            }
        }
        if (A_TickCount > deadline)
            return BTT_Fail("mission " . tag . " never finished")
        BTT_BlindTap(30, 360)
        Sleep, 120
        if (BTT_Match("BattleTutorial")) {
            ; same grace before calling it a repeat
            Sleep, 2000
            if (BTT_Match("BattleSingleTutorialComplete"))
                continue
            BTT_Log("back in hub - mission " . tag . " ended without banner")
            return "repeat"
        }
        if (A_TickCount > deadline)
            return BTT_Fail("mission " . tag . " never finished")
        BTT_BlindTap(30, 360)
        Sleep, 120
    }
}

BTT_RunMission00(missions) {
    if (!BTT_EnterMission(missions, 0))
        return BTT_Fail("could not enter mission 00")
    if (!BTT_ClickUntilNeedle("00Hand", 30, 360, 45))
        return BTT_Fail("00Hand never appeared")
    ; 00Hand center win(143,354) -> dev(273,618)
    if (!BTT_HoldUntilGone("00Hand", 273, 618, 45))
        return false
    return BTT_FinishMission("00")
}

BTT_RunMission01(missions) {
    if (!BTT_EnterMission(missions, 1))
        return BTT_Fail("could not enter mission 01")
    if (!BTT_ClickUntilNeedle("01TapAndHold", 30, 360, 45))
        return BTT_Fail("01TapAndHold never appeared")
    ; tap-and-hold at win(136,506) -> dev(260,917) until it clears
    if (!BTT_HoldUntilGone("01TapAndHold", 260, 917, 45))
        return false
    if (!BTT_ClickUntilNeedle("01Hand", 30, 360, 45))
        return BTT_Fail("01Hand never reappeared for first drag")
    if (!BTT_ActUntilGone("01Hand", Func("BTT_Drag").Bind(112, 503, 142, 330, 350)))
        return BTT_Fail("01Hand never cleared")
    if (!BTT_ActUntilGone("01HandBench", Func("BTT_Drag").Bind(140, 499, 137, 440, 350)))
        return BTT_Fail("01HandBench never cleared")
    if (!BTT_ClickUntilGone("01Start", 228, 258, 45))
        return BTT_Fail("01Start never dismissed")
    return BTT_FinishMission("01")
}

; Shared attack phase: at 1x tap the active pokemon, then press the attack
; button when its needle shows. Back to 3x on the way out.
BTT_AttackMove(needle, tx, ty, altNeedle := "", altTx := 0, altTy := 0, alreadySlow := false) {
    ; the card tap always runs at 1x - the active card is often still zooming
    ; and a 3x tap misses it. Stay at 1x and retap until the hand has been
    ; gone for 400ms, then restore 3x. Callers that already left the game at
    ; 1x pass alreadySlow to skip the menu.
    slowed := true, altTapped := false, altSince := 0
    attackTapped := false, nextAttackTap := 0, goneSince := 0
    if (!alreadySlow)
        SetGameSpeed(1)
    BTT_Tap(138, 330)          ; active pokemon -> dev(263,570) - opens the attack list
    lastCardTap := A_TickCount
    Sleep, 800
    deadline := A_TickCount + 45000
    nextOcr := A_TickCount + 1500
    nextBlind := 0
    nextBstc := 0
    Loop {
        needlePos := BTT_Match(needle)
        altPos := 0
        if (altNeedle != "")
            altPos := BTT_Match(altNeedle)
        bstc := 0
        if (A_TickCount >= nextBstc) {
            nextBstc := A_TickCount + 400
            bstc := BTT_BannerUp()
        }
        if (needlePos) {
            goneSince := 0
            if (!slowed) {
                SetGameSpeed(1)
                slowed := true
            }
            if (A_TickCount >= nextAttackTap) {
                BTT_Log(needle . " matched at " . needlePos[1] . "," . needlePos[2])
                BTT_Tap(tx, ty)
                attackTapped := true
                nextAttackTap := A_TickCount + 600
            }
        } else if (attackTapped) {
            if (!goneSince)
                goneSince := A_TickCount
            if (A_TickCount - goneSince >= 400) {
                BTT_Log(needle . " click taken")
                if (slowed)
                    SetGameSpeed(3)
                return true
            }
        } else
            goneSince := 0
        ; alternate parked spot for an intermediate prompt (e.g. hand on the
        ; zoomed card that opens the attack list). Its region sits on the
        ; drag animation path, so it has to stay for 350ms - a passing hand
        ; must not fake it. The tap dismisses the intermediate step only.
        if (altPos && !needlePos && !attackTapped) {
            if (!altSince)
                altSince := A_TickCount
            if (A_TickCount - altSince >= 350) {
                if (!slowed) {
                    SetGameSpeed(1)
                    slowed := true
                }
                BTT_Log(altNeedle . " held 350ms at " . altPos[1] . "," . altPos[2] . " - intermediate prompt")
                BTT_Tap(altTx, altTy)
                altSince := 0, altTapped := true
                Sleep, 800
            }
        } else
            altSince := 0
        if (bstc) {
            BTT_Log("BSTC before " . needle . " - attack already fired")
            if (slowed)
                SetGameSpeed(3)
            return true
        }
        if (A_TickCount >= nextOcr) {
            nextOcr := A_TickCount + 3000
            if (BTT_SeesHub()) {
                BTT_Log("back in hub already - attack auto-fired")
                if (slowed)
                    SetGameSpeed(3)
                return true
            }
        }
        if (A_TickCount > deadline) {
            if (slowed)
                SetGameSpeed(3)
            if (attackTapped)
                return BTT_Fail(needle . " click never taken")
            return BTT_Fail(needle . " never appeared")
        }
        if (!altTapped && !attackTapped && A_TickCount - lastCardTap >= 2000) {
            BTT_Tap(138, 330)
            lastCardTap := A_TickCount
        }
        if (!needlePos && !attackTapped && A_TickCount >= nextBlind) {
            BTT_BlindTap(30, 360)
            nextBlind := A_TickCount + 300
        }
        if (!BTT_MaskDll())
            Sleep, 120
    }
}

BTT_AttackGnaw(alreadySlow := false) {
    return BTT_AttackMove("02Gnaw", 154, 438, "", 0, 0, alreadySlow)
}

; Shared energy drag (missions 03+): at 1x drag win(244,496)->(136,334)
; dev(466,897)->(260,578), confirmed by 03Energy. Retries the drag.
BTT_EnergyDrag(restore3x := true) {
    SetGameSpeed(1)
    ok := false
    Loop, 3 {
        BTT_Drag(244, 496, 136, 334, 350)
        if (BTT_WaitNeedle("03Energy", 8)) {
            ok := true
            break
        }
        BTT_Log("energy drag not confirmed - retrying")
    }
    if (!ok)
        return BTT_Fail("03Energy never confirmed the drag")
    ; callers chaining straight into an attack pass restore3x=false - no
    ; point paying the 3x menu round-trip just to drop to 1x right after
    if (restore3x)
        SetGameSpeed(3)
    return true
}

; Energy attach: spam until the shared pointer, drop to 1x, drag the energy
; onto the active pokemon, retry until the confirm needle shows.
BTT_EnergyAttach(pointerNeedle, confirmNeedle, restore3x := true) {
    if (!BTT_ClickUntilNeedle(pointerNeedle, 30, 360, 45))
        return BTT_Fail(pointerNeedle . " never appeared for energy")
    SetGameSpeed(1)
    ok := false
    Loop, 3 {
        BTT_Drag(244, 496, 136, 334, 350)
        Sleep, 600
        deadline := A_TickCount + 8000
        misses := 0
        while (A_TickCount < deadline) {
            if (BTT_Match(confirmNeedle)) {
                ok := true
                break
            }
            if (BTT_Match(pointerNeedle))
                misses := 0
            else if (++misses >= 2) {
                ok := true
                break
            }
            Sleep, 100
        }
        if (ok)
            break
        BTT_Log(pointerNeedle . " still up - retrying")
    }
    ; callers chaining straight into an attack pass restore3x=false - no
    ; point paying the 3x menu round-trip just to drop to 1x right after
    if (restore3x)
        SetGameSpeed(3)
    if (!ok)
        return BTT_Fail(pointerNeedle . " pointer never moved on")
    return true
}

BTT_RunMission02(missions) {
    if (!BTT_EnterMission(missions, 2))
        return BTT_Fail("could not enter mission 02")
    if (!BTT_ClickUntilNeedle("02Hand", 30, 360, 45))
        return BTT_Fail("02Hand never appeared")
    if (!BTT_AttackGnaw())
        return false
    return BTT_FinishMission("02")
}

BTT_RunMission03(missions) {
    if (!BTT_EnterMission(missions, 3))
        return BTT_Fail("could not enter mission 03")
    if (!BTT_ClickUntilNeedle("03Hand", 30, 360, 45))
        return BTT_Fail("03Hand never appeared")
    if (!BTT_EnergyDrag())
        return false
    if (!BTT_ClickUntilNeedle("02Hand", 30, 360, 45))
        return BTT_Fail("02Hand never appeared for attack")
    if (!BTT_AttackGnaw())
        return false
    return BTT_FinishMission("03")
}

BTT_RunMission04(missions) {
    if (!BTT_EnterMission(missions, 4))
        return BTT_Fail("could not enter mission 04")
    if (!BTT_ClickUntilNeedle("04HandBench2", 30, 360, 45))
        return BTT_Fail("04HandBench2 never appeared")
    BTT_Drag(140, 499, 137, 440, 350)
    if (!BTT_ClickUntilNeedle("04Hand", 30, 360, 45))
        return BTT_Fail("04Hand never appeared")
    if (!BTT_AttackMove("04Tackle", 245, 436))
        return false
    ; bench tap at win(138,450) -> dev(263,807), at 1x so it registers
    if (!BTT_ClickUntilNeedle("04HandBench", 30, 360, 45))
        return BTT_Fail("04HandBench never appeared")
    SetGameSpeed(1)
    BTT_Tap(138, 450)
    Sleep, 800
    SetGameSpeed(3)
    if (!BTT_ClickUntilNeedle("03Hand", 30, 360, 45))
        return BTT_Fail("03Hand never appeared")
    if (!BTT_EnergyDrag(false))
        return false
    if (!BTT_ClickUntilNeedle("02Hand", 30, 360, 45))
        return BTT_Fail("02Hand never appeared for attack")
    if (!BTT_AttackGnaw(true))
        return false
    return BTT_FinishMission("04")
}

BTT_RunMission05(missions) {
    if (!BTT_EnterMission(missions, 5))
        return BTT_Fail("could not enter mission 05")
    if (!BTT_EnergyAttach("05EnergyHand", "05Energy"))
        return false
    if (!BTT_ClickUntilNeedle("05TapAndHold", 30, 360, 45))
        return BTT_Fail("05TapAndHold never appeared")
    if (!BTT_HoldUntilGone("05TapAndHold", 279, 600, 45))
        return false
    if (!BTT_ClickUntilNeedle("01Start", 30, 360, 45))
        return BTT_Fail("01Start never appeared")
    if (!BTT_ClickUntilGone("01Start", 228, 258, 45))
        return BTT_Fail("01Start never dismissed")
    if (!BTT_EnergyAttach("05EnergyHand", "05Energy2", false))
        return false
    if (!BTT_AttackMove("05Rollout", 245, 436, "", 0, 0, true))
        return false
    return BTT_FinishMission("05")
}

BTT_RunMission06(missions) {
    if (!BTT_EnterMission(missions, 6))
        return BTT_Fail("could not enter mission 06")
    if (!BTT_ClickUntilNeedle("06TapAndHold", 30, 360, 45))
        return BTT_Fail("06TapAndHold never appeared")
    if (!BTT_HoldUntilGone("06TapAndHold", 260, 915, 60, 500, 1500))
        return false
    ; drag hand -> active pokemon: win(153,509)->(136,334)
    if (!BTT_ClickUntilNeedle("06Drag", 30, 360, 45))
        return BTT_Fail("06Drag never appeared")
    if (!BTT_ActUntilGone("06Drag", Func("BTT_Drag").Bind(153, 509, 136, 334, 350)))
        return BTT_Fail("06Drag never cleared")
    if (!BTT_AttackMove("06CrimsonStorm", 146, 430, "06Hand", 154, 336))
        return false
    branch := BTT_FinishMission("06")
    if (!branch)
        return false
    return BTT_PostMission06(branch)
}

; After mission 06. BTT_FinishMission already resolved the branch: the BSTC
; completion banner only shows on first completion. First: spam the
; bottom-left corner dev(6,763) until the Solo prompt glyph shows. Solo and
; StepUp share the same glyph at the same spot and their buttons sit at the
; same point dev(387,708): keep tapping it until the 06StepUpBattle prompt
; appears -> dev(279,484) -> real battle screen. Repeat: walk back to
; Guide -> StepUp.
BTT_PostMission06(branch) {
    if (branch = "repeat") {
        BTT_Log("post-06 path: repeat")
        return BTT_RepeatToBattles()
    }
    deadline := A_TickCount + 45000
    while (!BTT_Match("06Solo")) {
        if (A_TickCount > deadline)
            return BTT_Fail("06Solo never appeared")
        BTT_Tap(3, 428)              ; dev(6,763)
        Sleep, 300
    }
    BTT_Log("post-06 path: first")
    ; Solo and StepUp are the same prompt glyph in the same spot, and the
    ; button to advance stays at dev(387,708): tap it until the
    ; StepUpBattle prompt appears
    if (!BTT_ClickUntilNeedle("06StepUpBattle", 203, 400, 90))
        return BTT_Fail("06StepUpBattle never appeared")
    BTT_Tap(146, 286)                    ; dev(279,484)
    Sleep, 800
    if (!BTT_ClickUntilNeedle("AutoOff", 3, 428, 90))
        return BTT_Fail("AutoOff never appeared - not at real battle")
    BTT_Status("Real battle screen reached")
    return BTT_BattleUntilWon()
}

; On Guide (BattleGuide): dev(387,708) opens StepUp, dev(389,704) enters
; the battle list, then the first battle. Repeated while Guide is still up,
; because one tap often lands before StepUp has opened.
BTT_RepeatFromGuide() {
    deadline := A_TickCount + 45000
    nextStep := 0
    Loop {
        if (BTT_Match("AutoOn") || BTT_Match("AutoOff")) {
            BTT_Log("battle screen reached from Guide")
            return BTT_BattleUntilWon()
        }
        if (BTT_Match("BattleLobby") && !BTT_Match("BattleGuide")) {
            if (BTT_Match("BattleTutorialComplete")) {
                BTT_Status("Account completed")
                BTT_Log("first battle already complete")
                return true
            }
            BTT_Status("Battle lobby reached")
            BTT_Log("lobby -> first battle")
            BTT_Tap(135, 282)            ; dev(258,476)
            Sleep, 800
            continue
        }
        if (A_TickCount >= nextStep) {
            BTT_Log("Guide -> StepUp")
            BTT_Tap(203, 400)            ; dev(387,708)
            Sleep, 700
            if (!(BTT_Match("AutoOn") || BTT_Match("AutoOff"))) {
                BTT_Log("StepUp -> battles")
                BTT_Tap(204, 398)        ; dev(389,704)
            }
            nextStep := A_TickCount + 900
        }
        if (A_TickCount > deadline)
            return BTT_Fail("never reached the first battle from Guide")
        Sleep, 200
    }
}

; Missions already finished. Guide is where this account lands: from there
; open StepUp and take the first battle. Back is only for the mission hub.
BTT_RepeatToBattles() {
    if (BTT_Match("BattleGuide"))
        return BTT_RepeatFromGuide()
    deadline := A_TickCount + 20000
    Loop {
        if (A_TickCount > deadline || BTT_Match("BattleGuide"))
            break
        BTT_Log("tutorial hub still up - tapping back")
        BTT_Tap(137, 467)            ; dev(261,840)
        Sleep, 500
    }
    if (!BTT_Match("BattleGuide"))
        return BTT_Fail("BattleGuide never appeared")
    return BTT_RepeatFromGuide()
}

; After a win the lobby comes back scrolled down. Drag the far-left edge
; until the completion badge is at the top. Not used on the first entry.
BTT_LobbyComplete(timeoutSec := 6) {
    deadline := A_TickCount + timeoutSec * 1000
    Loop {
        if (BTT_Match("BattleTutorialComplete")) {
            BTT_Status("Account completed")
            return true
        }
        if (A_TickCount > deadline)
            return false
        adbSwipe("8 400 8 800 400")
        Sleep, 700
    }
}

; Battle flow: flip the auto toggle on (verified by AutoOn, retried), start
; the battle with dev(260,822), then spam until BattleWon, BattleLost or
; BattleTie shows. A loss shows BattleToast (dismiss dev 271,775) then
; lands back on the auto-toggle screen - retries until it wins. On victory
; tap dev(263,913) until back at the lobby.
BTT_BattleUntilWon() {
    attempt := 0
    maxAttempts := 5
    totalDeadline := DllCall("kernel32\GetTickCount64", "Int64") + 1800000
    Loop {
        attempt++
        if (attempt > maxAttempts)
            return BTT_Fail("exceeded max battle attempts (" . maxAttempts . ")")
        if (DllCall("kernel32\GetTickCount64", "Int64") > totalDeadline)
            return BTT_Fail("exceeded total battle time limit")
        BTT_Status("Battle attempt " . attempt)
        deadline := A_TickCount + 45000
        ready := false
        while (!ready) {
            if (BTT_Match("AutoOn")) {
                BTT_Log("AutoOn already on")
                ready := true
            } else if (BTT_Match("AutoOff")) {
                BTT_Log("AutoOff matched - toggling auto on")
                BTT_Tap(254, 500)        ; dev(485,905) - toggle auto on
                Sleep, 700
            } else if (A_TickCount > deadline) {
                return BTT_Fail("pre-battle auto toggle never showed")
            } else {
                ; retries come straight from the defeat toast - the game
                ; auto-navigates to the auto page, so the advance spam is
                ; only needed on the first attempt (entry path)
                if (attempt = 1)
                    BTT_BlindTap(30, 360)
                Sleep, 300
            }
        }
        BTT_Tap(136, 458)                ; dev(260,822) - start battle
        Sleep, 1000
        ; auto battle: taps until a result banner shows
        deadline := A_TickCount + 600000
        nextPidCheck := DllCall("kernel32\GetTickCount64", "Int64") + 15000
        result := ""
        while (result = "") {
            now64 := DllCall("kernel32\GetTickCount64", "Int64")
            if (now64 >= nextPidCheck) {
                nextPidCheck := now64 + 15000
                if ((pidFn := Func("getPTCGPAppPid")) && pidFn.Call() = "")
                    return BTT_Fail("app closed during battle")
            }
            ; persist check: result needles can false-match on
            ; transient battle frames - the real banner stays up
            if (BTT_Match("BattleWon") && BTT_StableMatch("BattleWon", 1500))
                result := "win"
            else if (BTT_Match("BattleLost") && BTT_StableMatch("BattleLost", 1500))
                result := "loss"
            else if (BTT_Match("BattleTie") && BTT_StableMatch("BattleTie", 1500))
                result := "loss"
            else if (A_TickCount > deadline)
                return BTT_Fail("battle never resolved")
            else {
                BTT_BlindTap(30, 360)         ; same spam point as the missions
                Sleep, 300
            }
        }
        if (result = "win") {
            BTT_Status("Battle won" . (attempt > 1 ? " on attempt " . attempt : ""))
            ; tap to the lobby - but a lingering BattleToast means
            ; the "win" was a false positive on a defeat screen
            winDeadline := A_TickCount + 45000
            confirmed := false
            while (!confirmed) {
                if (BTT_Match("BattleLobby")) {
                    confirmed := true
                } else if (BTT_Match("BattleToast")) {
                    BTT_Log("not a win - defeat toast showed")
                    result := "loss"
                    break
                } else if (A_TickCount > winDeadline) {
                    return BTT_Fail("won but BattleLobby never returned")
                } else {
                    BTT_Tap(138, 504)        ; dev(263,913)
                    Sleep, 300
                }
            }
            if (result = "win") {
                BTT_Log("back at battle lobby")
                ; the lobby comes back scrolled down - scroll to top and
                ; the completion badge confirms the account is done
                if (!BTT_LobbyComplete(45))
                    return BTT_Fail("won but BattleTutorialComplete never showed")
                return true
            }
        }
        ; lost: the defeat toast slides in a beat after the banner. Wait for
        ; it to actually appear (or for the auto-toggle if none comes) -
        ; ClickUntilGone's early misses would see "gone" mid-transition
        BTT_Status("Battle lost - retrying")
        ; Result page. The corner color is the same in every language; the
        ; button is the pill at the bottom, so the label is not read.
        toastDeadline := A_TickCount + 10000
        while (A_TickCount < toastDeadline) {
            if (BTT_Match("BattleToast") || BTT_Match("AutoOn") || BTT_Match("AutoOff"))
                break
            if (BTT_Match("BattleLost") || BTT_Match("BattleTie"))
                BTT_Tap(137, 500)
            else
                BTT_BlindTap(30, 360)
            Sleep, 300
        }
        if (BTT_Match("BattleToast")) {
            if (!BTT_ClickUntilGone("BattleToast", 134, 432, 45))
                return BTT_Fail("BattleToast never dismissed")
        }
    }
}

; Press the Guide button until the tutorial hub shows. The second tutorial
; chain can pop up at any point until the hub is confirmed, so the prompt
; glyph is re-checked every poll and the CommunityDeck dismiss flow runs
; whenever it appears.
BTT_TapForHub(timeoutSec := 45) {
    deadline := A_TickCount + timeoutSec * 1000
    nextClick := 0
    nextOcr := 0
    Loop {
        if (pos := BTT_Match("BattleTutorial")) {
            BTT_Log("BattleTutorial matched at " . pos[1] . "," . pos[2])
            return pos
        }
        if (A_TickCount > deadline)
            return BTT_Fail("BattleTutorial never appeared")
        ; the Guide tap sits on mission row 02 once the list is up. If the
        ; badges are already readable, stop tapping and call it the hub.
        if (A_TickCount >= nextOcr) {
            n := BTT_HubNumbersVisible()
            if (n > 0) {
                BTT_Log("hub numbers visible (" . n . ") - in hub")
                return true
            }
            nextOcr := A_TickCount + 1500
        }
        if (!BTT_DismissCommunityTut())
            return false
        if (A_TickCount >= nextClick) {
            ; Tie and loss share the result page. Next is the bottom pill.
            if (BTT_Match("BattleLost") || BTT_Match("BattleTie"))
                BTT_Tap(137, 500)
            else
                BTT_BlindTap(239, 346)
            nextClick := A_TickCount + 1000
        }
        Sleep, 100
    }
}

; Moving to the battle tab can raise a second tutorial chain, confirmed by
; the TopLeft prompt glyph at win(111,458). dev(219,832) dismisses it into
; the CommunityDeck screen. A slow Next clears each deck tutorial. Guide is
; confirmed by its needle before anything else is tapped; dev(261,838) is
; only used while Guide is still missing.
BTT_DismissCommunityTut() {
    if (!BTT_Match("CommunityTut"))
        return true
    BTT_Log("second tutorial prompt - dismissing")
    ; the hand sits on the Community Decks button. One tap often misses,
    ; so keep tapping the button until the glyph has been gone for 3 polls.
    deadline := A_TickCount + 45000, gone := 0, nextTap := 0
    while (gone < 3) {
        if (A_TickCount > deadline)
            return BTT_Fail("second tutorial glyph never cleared")
        if (BTT_Match("CommunityTut")) {
            gone := 0
            if (A_TickCount >= nextTap) {
                BTT_Tap(115, 463)        ; dev(219,832)
                nextTap := A_TickCount + 600
            }
        } else
            gone++
        Sleep, 200
    }
    ; The hand on Community Decks means the deck tutorials follow.
    ; The battle tab is still sharp for a moment after the tap, so wait
    ; until the tutorial covers it, then tap Next once a second until the
    ; tab returns. Faster than that walks out of the deck.
    BTT_Log("community hand gone - deck tutorials follow")
    deadline := A_TickCount + 45000
    while (BTT_Match("BattleActivated")) {
        if (A_TickCount > deadline)
            return BTT_Fail("deck tutorial never covered the battle tab")
        Sleep, 200
    }
    while (!BTT_Match("BattleActivated")) {
        if (A_TickCount > deadline)
            return BTT_Fail("BattleActivated never reappeared")
        BTT_Tap(186, 432)            ; dev(355,771), Next
        Sleep, 1000
    }
    ; The battle tab coming back is not Guide. Leave only while Guide is
    ; still missing, and stop at the first match.
    deadline := A_TickCount + 20000
    while (!BTT_Match("BattleGuide")) {
        if (A_TickCount > deadline)
            return BTT_Fail("BattleGuide never appeared")
        BTT_Tap(137, 466)            ; dev(261,838)
        Sleep, 1000
    }
    BTT_Log("Guide visible")
    return true
}

; ---- entry point: called after startPreProcess lands on the battle screen
; (BattleActivated confirmed). Returns true when the account is marked
; complete for this mode (BattleTutorialComplete seen).
BotBattleTutorial_Run() {
    global session
    BTT_Log("=== Battle Tutorial run start | account=" . session.get("accountFileName") . " ===")
    BTT_Status("Starting")

    ; press the Guide button until the tutorial hub shows. The second
    ; tutorial chain is re-checked every poll until the hub is confirmed.
    if (!BTT_TapForHub(45))
        return false
    BTT_Status("In tutorial hub")

    ; the hub itself may chain first-time tutorials. Exit only when numbers
    ; are readable AND BattleTutorialEnd is gone. OCR before any tap: the
    ; dismiss point sits on a mission row while the list is already up.
    deadline := A_TickCount + 45000
    nextOcr := 0
    Loop {
        if (A_TickCount > deadline)
            return BTT_Fail("hub tutorials never cleared")
        if (BTT_Match("BattleTutorialEnd")) {
            BTT_Log("BattleTutorialEnd - dismissing")
            BTT_Tap(142, 432)            ; dev(271,771)
            Sleep, 300
            continue
        }
        ; OCR is slow (~1.5s) - check numbers periodically, not per tap
        if (A_TickCount >= nextOcr) {
            if (BTT_HubNumbersVisible() > 0)
                break
            nextOcr := A_TickCount + 1500
        }
        BTT_BlindTap(268, 370)            ; dev(511,649), top edge while the header is up
        Sleep, 150
    }

    ; each pass rereads the frontier. A reload that lands on the hub
    ; enters the last blue badge, not whatever mission was in progress
    ; when the script died.
    Loop, 8 {
        missions := BTT_ScanHubRobust()
        if (!IsObject(missions))
            return BTT_Fail("no mission list found")
        frontier := BTT_Frontier(missions)
        if (!IsObject(frontier))
            return false
        startNum := frontier.num
        if (startNum > 6) {
            BTT_Status("Tutorial already done - heading to battles")
            return BTT_RepeatToBattles()
        }
        BTT_Status("Running mission 0" . startNum)
        fn := "BTT_RunMission0" . startNum
        if (!%fn%(frontier.missions))
            return BTT_Fail("mission 0" . startNum . " failed - aborting sequence")
        BTT_Status("Mission 0" . startNum . " done")
        BTT_Log("mission 0" . startNum . " finished - rescanning hub")
        ; 06's post-flow lands outside the hub - nothing left to rescan
        if (startNum >= 6) {
            BTT_Log("sequence complete")
            return true
        }
        Sleep, 500
    }
    return BTT_Fail("mission sequence ended without reaching the battle")
}

; Sets flags.BT=1 on the loaded account's metadata JSON.
BotBattleTutorial_MarkDone() {
    global session
    accountMeta := AccountMetadata_Get(session.get("scriptName"), session.get("accountFileName"), session.get("loadedAccount"))
    accountMeta["deviceAccount"] := GetCurrentDeviceAccountForMetadata()
    if (!accountMeta["flags"].HasKey("BT"))
        accountMeta["flags"]["BT"] := AccountMetadata_NewFlag(0)
    accountMeta["flags"]["BT"]["value"] := 1
    accountMeta["flags"]["BT"]["setAt"] := AccountMetadata_Now()
    accountMeta["flags"]["BT"]["validUntil"] := ""
    AccountMetadata_SaveAccount(session.get("scriptName"), session.get("accountFileName"), accountMeta)
    BTT_Log("flags.BT=1 written for " . session.get("accountFileName"))
}

; ---- Step-Up Battle lobby navigation helper ----

BTT_NavigateHomeToStepUpLobby() {
    ; Home -> Battle tab
    deadline := A_TickCount + 30000
    nextTap := 0
    while (!BTT_Match("BattleActivated")) {
        if (A_TickCount > deadline) {
            BTT_Log("Step-Up fail: BattleActivated never appeared")
            return false
        }
        tutStart := A_TickCount
        if (!BTT_DismissCommunityTut())
            return false
        tutElapsed := A_TickCount - tutStart
        if (tutElapsed > 500)
            deadline += tutElapsed
        if (A_TickCount >= nextTap) {
            BTT_Tap(185, 512)
            nextTap := A_TickCount + 900
        }
        Sleep, 150
    }

    ; Short settle on BattleActivated to catch delayed Community Decks tutorial hand
    Loop, 3 {
        if (!BTT_DismissCommunityTut())
            return false
        Sleep, 200
    }

    ; Battle tab -> Solo -> Step-Up Lobby
    deadline := A_TickCount + 45000
    nextTap := 0
    Loop {
        if (BTT_Match("AutoOn") || BTT_Match("AutoOff"))
            return true
        if (BTT_Match("BattleLobby") && !BTT_Match("BattleGuide"))
            return true
        tutStart := A_TickCount
        if (!BTT_DismissCommunityTut())
            return false
        tutElapsed := A_TickCount - tutStart
        if (tutElapsed > 500)
            deadline += tutElapsed
        if (A_TickCount > deadline) {
            BTT_Log("Step-Up fail: never reached Step-Up BattleLobby")
            return false
        }
        if (A_TickCount >= nextTap) {
            if (BTT_Match("StepUp")) {
                BTT_Tap(204, 398)
            } else if (BTT_Match("BattleGuide")) {
                BTT_Tap(203, 400)
            } else {
                BTT_Tap(203, 400)
                Sleep, 700
                if (!(BTT_Match("AutoOn") || BTT_Match("AutoOff") || (BTT_Match("BattleLobby") && !BTT_Match("BattleGuide"))) && !BTT_Match("CommunityTut"))
                    BTT_Tap(204, 398)
            }
            nextTap := A_TickCount + 900
        }
        Sleep, 150
    }
}

BTT_FormatStepUpProgress(playsDone, needPlays, winsDone, needWins, ptsDone := 0, needPts := 0) {
    parts := []
    if (needPlays > 0)
        parts.Push("P:" . playsDone . "/" . needPlays)
    if (needWins > 0)
        parts.Push("W:" . winsDone . "/" . needWins)
    if (needPts > 0)
        parts.Push("Pts:" . ptsDone . "/" . needPts)
    if (parts.Length() = 0)
        return "P:" . playsDone . "/" . needPlays . " W:" . winsDone . "/" . needWins
    out := ""
    for i, p in parts
        out .= (i > 1 ? " " : "") . p
    return out
}

BTT_RunConcedeBattleAttempt(attempt, playsDone, needPlays, winsDone, needWins, cap := 0) {
    global session

    ; Run concede attempts at authentic 1x game speed so server-side anti-cheat
    ; does not flag impossible 3x-accelerated concede timing. Stay at 1x across
    ; consecutive concedes (the caller restores configured speed when the loop
    ; exits) instead of bouncing 3x -> 1x between attempts, and send 1x twice
    ; when stepping down so a dropped Qt Ctrl+1 PostMessage cannot leave 3x on.
    if (session.get("currentGameSpeed") != 1) {
        SetGameSpeed(1)
        Sleep, 250
        SetGameSpeed(1)
        Sleep, 250
    }
    if (BTT_Match("AutoOn")) {
        BTT_Tap(254, 500)
        Sleep, 500
    }
    BTT_Log("Step-Up battle #" . attempt . " (concede, speed 1x): tapping Battle!")
    CreateStatusMessage("Step-Up concede " . attempt . (cap > 0 ? "/" . cap : "") . " (" . BTT_FormatStepUpProgress(playsDone, needPlays, winsDone, needWins) . ")",,,, false, true)
    t0 := A_TickCount

    ; Stage A: start battle and wait until prep screen is visually gone
    BTT_Tap(136, 458)
    startDeadline := A_TickCount + 15000
    prepPolls := 0
    while (A_TickCount <= startDeadline) {
        writeLastActivityEpoch(session.get("scriptName"), 4000)
        cap := BTT_GrabWindowBitmap()
        if (IsObject(cap) && !BTT_PrepScreenOpen(cap))
            break
        prepPolls++
        if (prepPolls >= 8) {
            BTT_Tap(136, 458)
            prepPolls := 0
        }
        Sleep, 150
    }

    ; Stage B: pure visual state loop to open menu, tap Concede, and confirm
    concedeDone := false
    sawBattleMenu := false
    exitReason := ""
    tMenu := 0
    endedFrames := 0
    concedeDeadline := A_TickCount + 75000
    while (A_TickCount <= concedeDeadline) {
        writeLastActivityEpoch(session.get("scriptName"), 4000)
        cap := BTT_GrabWindowBitmap()
        if (!IsObject(cap)) {
            Sleep, 150
            continue
        }
        elapsed := A_TickCount - t0
        if (elapsed >= 5000 && sawBattleMenu && BTT_ConcedeConfirmOpen(cap)) {
            endedFrames := 0
            if (!tMenu)
                tMenu := elapsed
            BTT_DevTap(270, 552)
            closedCount := 0
            Loop, 10 {
                Sleep, 150
                c2 := BTT_GrabWindowBitmap()
                if (!IsObject(c2))
                    continue
                if ((!BTT_ConcedeConfirmOpen(c2) && !BTT_ConcedeMenuOpen(c2)) || BTT_DefeatScreenOpen(c2)) {
                    closedCount++
                    if (closedCount >= 2) {
                        concedeDone := true
                        exitReason := "menu"
                        break
                    }
                } else {
                    closedCount := 0
                }
            }
            if (concedeDone)
                break
        } else if (elapsed >= 5000 && BTT_ConcedeMenuOpen(cap)) {
            sawBattleMenu := true
            endedFrames := 0
            if (!tMenu)
                tMenu := elapsed
            BTT_DevTap(233, 626)
            Sleep, 250
        } else if (elapsed >= 5000 && BTT_BattleMenuButtonVisible(cap)) {
            sawBattleMenu := true
            endedFrames := 0
            BTT_DevTap(42, 796)
            Sleep, 350
        } else if (elapsed >= 20000 && BTT_DefeatScreenOpen(cap)) {
            endedFrames++
            if (endedFrames >= 2) {
                concedeDone := true
                exitReason := "ended"
                break
            }
            Sleep, 150
        } else if (BTT_PrepScreenOpen(cap) && !tMenu) {
            endedFrames := 0
            BTT_Tap(136, 458)
            Sleep, 300
        } else {
            endedFrames := 0
            Sleep, 150
        }
    }
    if (!concedeDone) {
        BTT_Log("Step-Up concede fail: confirm dialog did not complete")
        return false
    }
    tConfirm := A_TickCount - t0

    ; Stage C: advance Defeat -> Next -> post-defeat modal back to clean prep/lobby
    returned := false
    toastDismissed := 0
    cleanFrames := 0
    endDeadline := A_TickCount + 45000
    while (A_TickCount <= endDeadline) {
        writeLastActivityEpoch(session.get("scriptName"), 4000)
        cap := BTT_GrabWindowBitmap()
        if (!IsObject(cap)) {
            Sleep, 150
            continue
        }
        if (BTT_PostDefeatToastOpen(cap) || BTT_Match("BattleToast")) {
            cleanFrames := 0
            toastDismissed++
            BTT_DevTap(270, 770)
            Sleep, 250
        } else if (BTT_DefeatScreenOpen(cap) || BTT_Match("BattleLost") || BTT_Match("BattleTie")) {
            cleanFrames := 0
            BTT_DevTap(270, 902)
            Sleep, 250
        } else if (BTT_ConcedeConfirmOpen(cap)) {
            cleanFrames := 0
            BTT_DevTap(270, 552)
            Sleep, 250
        } else if ((BTT_PrepScreenOpen(cap) && (BTT_Match("AutoOn") || BTT_Match("AutoOff")))
            || (BTT_Match("BattleLobby") && !BTT_PostDefeatToastOpen(cap))) {
            cleanFrames++
            if (cleanFrames >= 2) {
                returned := true
                break
            }
            Sleep, 200
        } else {
            cleanFrames := 0
            Sleep, 150
        }
    }
    tTotal := A_TickCount - t0
    BTT_Log("Step-Up battle #" . attempt . " (concede) | speed=1x ok=" . (returned ? 1 : 0) . " src=" . exitReason . " toast=" . toastDismissed . " menu=" . tMenu . "ms confirm=" . tConfirm . "ms total=" . tTotal . "ms")
    return returned
}

BTT_ComputeRemainingBattlePoints(helperClaims, pointMissionIds) {
    if (!IsObject(helperClaims) || !helperClaims.ok || !helperClaims.hasStatus || !IsObject(helperClaims.incompleteByGroup))
        return -1
    if (!IsObject(pointMissionIds))
        return 0
    progById := IsObject(helperClaims.progressById) ? helperClaims.progressById : {}
    maxRem := 0
    for _, incArr in helperClaims.incompleteByGroup {
        if (!IsObject(incArr))
            continue
        for _, incId in incArr {
            if (!pointMissionIds.HasKey(incId))
                continue
            left := 1
            if (progById.HasKey(incId)) {
                left := (progById[incId].target + 0) - (progById[incId].current + 0)
                if (left < 0)
                    left := 0
            }
            if (left > maxRem)
                maxRem := left
        }
    }
    return maxRem
}

; Repeats Step-Up Battle #1 for BT=1 accounts until needPlays battles have
; completed (any outcome), needWins battles have been won, and needPoints
; solo battle points remain = 0 (or maxBattlesPerRun attempts are hit when > 0).
; Returns {ok, capped, plays, wins, attempts}.
BotBattleTutorial_RunStepUpBattles(needPlays, needWins, forceRental := false, pointMissionIds := "", needPoints := 0, maxBattlesPerRun := 0) {
    global session

    needPlays := (needPlays + 0 > 0) ? (needPlays + 0) : 0
    needWins := (needWins + 0 > 0) ? (needWins + 0) : 0
    needPts := (needPoints + 0 > 0) ? (needPoints + 0) : 0
    remPoints := needPts
    cap := (maxBattlesPerRun + 0 > 0) ? (maxBattlesPerRun + 0) : 0
    forceRental := forceRental ? true : false
    if (needPlays <= 0 && needWins <= 0 && remPoints <= 0)
        return {ok: true, capped: false, plays: 0, wins: 0, attempts: 0}

    SetGameSpeed(3)
    if (!FindOrLoseImage("Common_ShopButtonInMain", 0, 0, , true))
        GoToMain()

    BTT_Log("Step-Up battles start | needPlays=" . needPlays . " needWins=" . needWins . (forceRental ? " forceRental=1" : "") . (remPoints > 0 ? " needPts=" . remPoints : "") . (cap > 0 ? " cap=" . cap : ""))
    CreateStatusMessage("Entering Step-Up battles...",,,, false, true)

    if (!BTT_NavigateHomeToStepUpLobby()) {
        SetConfiguredGameSpeed()
        BTT_ReturnHomeFromBattle()
        return {ok: false, capped: false, plays: 0, wins: 0, attempts: 0}
    }

    playsDone := 0
    winsDone := 0
    attempt := 0
    rentalDeckAttempted := false
    estWins := (remPoints > 0 && Ceil(remPoints / 2) > needWins) ? Ceil(remPoints / 2) : needWins
    maxAttempts := (estWins > 0) ? Min(30, (needPlays > estWins ? needPlays : estWins) + estWins * 3 + 4) : (needPlays + 2)

    while (playsDone < needPlays || winsDone < needWins || remPoints > 0) {
        if (cap > 0 && attempt >= cap) {
            BTT_Log("Step-Up cap reached (" . attempt . "/" . cap . ") | plays=" . playsDone . "/" . needPlays . " wins=" . winsDone . "/" . needWins . (remPoints > 0 ? " ptsRem=" . remPoints : ""))
            break
        }
        if (attempt >= maxAttempts) {
            BTT_Log("Step-Up fail: reached max attempts (" . maxAttempts . ") | plays=" . playsDone . "/" . needPlays . " wins=" . winsDone . "/" . needWins . (remPoints > 0 ? " ptsRem=" . remPoints : ""))
            break
        }

        ; If on BattleLobby (initial entry or after a win), open battle #1
        if (!BTT_OpenStepUpBattle1()) {
            SetConfiguredGameSpeed()
            BTT_ReturnHomeFromBattle()
            return {ok: false, plays: playsDone, wins: winsDone, attempts: attempt}
        }

        wantConcede := (winsDone >= needWins && remPoints <= 0)

        if ((!wantConcede || forceRental) && !rentalDeckAttempted) {
            rentalDeckAttempted := true
            rentalOk := BTT_SelectFirstRentalDeck()
            if (forceRental && !rentalOk) {
                BTT_Log("Step-Up fail: rental deck required but none selectable")
                SetConfiguredGameSpeed()
                BTT_ReturnHomeFromBattle()
                return {ok: false, plays: playsDone, wins: winsDone, attempts: attempt}
            }
        }

        if (wantConcede) {
            attempt++
            if (BTT_RunConcedeBattleAttempt(attempt, playsDone, needPlays, winsDone, needWins, cap)) {
                playsDone++
                BTT_Log("Step-Up battle #" . attempt . ": CONCEDE (plays=" . playsDone . "/" . needPlays . ", wins=" . winsDone . "/" . needWins . ")")
                continue
            }
            BTT_Log("Step-Up battle #" . attempt . ": concede battle failed (plays=" . playsDone . "/" . needPlays . ", wins=" . winsDone . "/" . needWins . ")")
            SetConfiguredGameSpeed()
            BTT_ReturnHomeFromBattle()
            return {ok: false, plays: playsDone, wins: winsDone, attempts: attempt}
        }

        ; Ensure Auto is enabled
        autoDeadline := A_TickCount + 30000
        ready := false
        while (!ready) {
            if (BTT_Match("AutoOn")) {
                ready := true
            } else if (BTT_Match("AutoOff")) {
                BTT_Tap(254, 500)
                Sleep, 700
            } else if (A_TickCount > autoDeadline) {
                BTT_Log("Step-Up fail: pre-battle auto toggle never confirmed")
                SetConfiguredGameSpeed()
                BTT_ReturnHomeFromBattle()
                return {ok: false, plays: playsDone, wins: winsDone, attempts: attempt}
            } else {
                Sleep, 200
            }
        }

        attempt++
        ptsDone := (needPts > remPoints) ? (needPts - remPoints) : 0
        CreateStatusMessage("Step-Up battle " . attempt . (cap > 0 ? "/" . cap : "") . " (" . BTT_FormatStepUpProgress(playsDone, needPlays, winsDone, needWins, ptsDone, needPts) . ")",,,, false, true)
        BTT_Tap(136, 458) ; start battle
        Sleep, 1000

        battleDeadline := A_TickCount + 360000
        result := ""
        while (result = "") {
            if (BTT_Match("BattleWon") && BTT_StableMatch("BattleWon", 1500))
                result := "win"
            else if (BTT_Match("BattleLost") && BTT_StableMatch("BattleLost", 1500))
                result := "loss"
            else if (BTT_Match("BattleTie") && BTT_StableMatch("BattleTie", 1500))
                result := "tie"
            else if (A_TickCount > battleDeadline) {
                BTT_Log("Step-Up fail: battle timed out after 360s")
                SetConfiguredGameSpeed()
                BTT_ReturnHomeFromBattle()
                return {ok: false, plays: playsDone, wins: winsDone, attempts: attempt}
            } else {
                BTT_BlindTap(30, 360)
                Sleep, 300
            }
        }

        if (result = "win") {
            winDeadline := A_TickCount + 45000
            confirmed := false
            while (!confirmed) {
                if (BTT_Match("BattleLobby")) {
                    confirmed := true
                } else if (BTT_Match("BattleToast")) {
                    result := "loss"
                    break
                } else if (A_TickCount > winDeadline) {
                    BTT_Log("Step-Up fail: won battle but BattleLobby never returned")
                    SetConfiguredGameSpeed()
                    BTT_ReturnHomeFromBattle()
                    return {ok: false, plays: playsDone, wins: winsDone, attempts: attempt}
                } else {
                    BTT_Tap(138, 504)
                    Sleep, 300
                }
            }
            if (result = "win") {
                winsDone++
                playsDone++
                ptsSuffix := ""
                if (remPoints > 0) {
                    oldRem := remPoints
                    hcPts := GetPtcgpbMissionClaims(1)
                    ramRem := BTT_ComputeRemainingBattlePoints(hcPts, pointMissionIds)
                    remPoints := (ramRem >= 0) ? ramRem : ((oldRem > 1) ? (oldRem - 1) : 0)
                    ptsSuffix := ", ptsRem=" . oldRem . "->" . remPoints . (ramRem >= 0 ? " [RAM]" : " [fallback]")
                }
                BTT_Log("Step-Up battle #" . attempt . ": WIN (plays=" . playsDone . "/" . needPlays . ", wins=" . winsDone . "/" . needWins . ptsSuffix . ")")
                continue
            }
        }

        ; loss or tie
        playsDone++
        BTT_Log("Step-Up battle #" . attempt . ": " . (result = "tie" ? "TIE" : "LOSS") . " (plays=" . playsDone . "/" . needPlays . ", wins=" . winsDone . "/" . needWins . ")")
        lossCleanFrames := 0
        toastDeadline := A_TickCount + 25000
        while (A_TickCount < toastDeadline) {
            writeLastActivityEpoch(session.get("scriptName"), 4000)
            lossBmp := BTT_GrabWindowBitmap()
            if (!IsObject(lossBmp)) {
                Sleep, 150
                continue
            }
            if (BTT_PostDefeatToastOpen(lossBmp) || BTT_Match("BattleToast")) {
                lossCleanFrames := 0
                BTT_DevTap(270, 770)
                Sleep, 250
            } else if (BTT_DefeatScreenOpen(lossBmp) || BTT_Match("BattleLost") || BTT_Match("BattleTie")) {
                lossCleanFrames := 0
                BTT_DevTap(270, 902)
                Sleep, 250
            } else if ((BTT_PrepScreenOpen(lossBmp) && (BTT_Match("AutoOn") || BTT_Match("AutoOff")))
                || (BTT_Match("BattleLobby") && !BTT_PostDefeatToastOpen(lossBmp))) {
                lossCleanFrames++
                if (lossCleanFrames >= 2)
                    break
                Sleep, 200
            } else {
                lossCleanFrames := 0
                Sleep, 150
            }
        }
        if (remPoints > 0) {
            oldRem := remPoints
            hcPts := GetPtcgpbMissionClaims(1)
            ramRem := BTT_ComputeRemainingBattlePoints(hcPts, pointMissionIds)
            if (ramRem >= 0) {
                remPoints := ramRem
                BTT_Log("Step-Up battle #" . attempt . ": post-" . (result = "tie" ? "TIE" : "LOSS") . " ptsRem=" . oldRem . "->" . remPoints . " [RAM]")
            }
        }
    }

    SetConfiguredGameSpeed()
    BTT_ReturnHomeFromBattle()
    allOk := (playsDone >= needPlays && winsDone >= needWins && remPoints <= 0)
    capped := (cap > 0 && attempt >= cap && !allOk)
    BTT_Log("Step-Up battles done | ok=" . (allOk ? 1 : 0) . (capped ? " capped=" . cap : "") . " plays=" . playsDone . "/" . needPlays . " wins=" . winsDone . "/" . needWins . (needPoints > 0 ? " ptsRem=" . remPoints : "") . " attempts=" . attempt)
    return {ok: allOk, capped: capped, plays: playsDone, wins: winsDone, attempts: attempt}
}

class BTT_OwnedBitmap {
    __New(bmp, w, h, yBias) {
        this.bmp := bmp
        this.w := w
        this.h := h
        this.yBias := yBias
    }
    __Delete() {
        if (this.bmp) {
            Gdip_DisposeImage(this.bmp)
            this.bmp := 0
        }
    }
}

BTT_GrabWindowBitmap() {
    global session
    hwnd := getMuMuHwnd(session.get("winTitle"))
    if (!hwnd)
        return ""
    pBitmap := from_window(hwnd)
    if (!pBitmap)
        return ""
    Gdip_GetImageDimensions(pBitmap, imgW, imgH)
    if (imgW < 200 || imgH < 400) {
        Gdip_DisposeImage(pBitmap)
        return ""
    }
    return new BTT_OwnedBitmap(pBitmap, imgW, imgH, MuMuBias())
}

BTT_DeckModalOpen(cap := "") {
    if (!IsObject(cap))
        cap := BTT_GrabWindowBitmap()
    if (!IsObject(cap))
        return false
    if (BTT_DeckEditorOpen(cap))
        return false
    x := Max(0, Min(cap.w - 1, 173))
    y := Max(0, Min(cap.h - 1, 502 + cap.yBias))
    argb := Gdip_GetPixel(cap.bmp, x, y)
    r := (argb >> 16) & 0xFF
    g := (argb >> 8) & 0xFF
    b := argb & 0xFF
    if !(r < 135 && g > 195 && b > 215)
        return false
    tx := Max(0, Min(cap.w - 1, 141))
    ty := Max(0, Min(cap.h - 1, 100 + cap.yBias))
    targb := Gdip_GetPixel(cap.bmp, tx, ty)
    tr := (targb >> 16) & 0xFF
    tg := (targb >> 8) & 0xFF
    tb := targb & 0xFF
    return (tr > 220 && tg > 230 && tb > 235)
}

BTT_RentalTabActive() {
    cap := BTT_GrabWindowBitmap()
    if (!IsObject(cap))
        return false
    lx := Max(0, Min(cap.w - 1, 73))
    rx := Max(0, Min(cap.w - 1, 207))
    leftSum := 0
    rightSum := 0
    Loop, 4 {
        y := Max(0, Min(cap.h - 1, 446 + A_Index + cap.yBias))
        al := Gdip_GetPixel(cap.bmp, lx, y)
        ar := Gdip_GetPixel(cap.bmp, rx, y)
        leftSum += ((al >> 16) & 0xFF) + ((al >> 8) & 0xFF) + (al & 0xFF)
        rightSum += ((ar >> 16) & 0xFF) + ((ar >> 8) & 0xFF) + (ar & 0xFF)
    }
    return (leftSum > 2820 && (rightSum + 80 < leftSum))
}

BTT_FirstRentalDeckSelected() {
    if (!BTT_RentalTabActive())
        return false
    cap := BTT_GrabWindowBitmap()
    if (!IsObject(cap))
        return false
    navyCnt := 0
    yMin := 259 + cap.yBias
    yMax := 350 + cap.yBias
    y := yMin
    while (y <= yMax) {
        yy := Max(0, Min(cap.h - 1, y))
        x := 11
        while (x <= 16) {
            xx := Max(0, Min(cap.w - 1, x))
            argb := Gdip_GetPixel(cap.bmp, xx, yy)
            r := (argb >> 16) & 0xFF
            g := (argb >> 8) & 0xFF
            b := argb & 0xFF
            if (r < 110 && g < 125 && b < 150 && b >= (r + 12))
                navyCnt++
            x++
        }
        y += 2
    }
    return (navyCnt >= 35)
}

BTT_ConcedeIsWhite(cap, wx, wy) {
    x := Max(0, Min(cap.w - 1, wx))
    y := Max(0, Min(cap.h - 1, wy + cap.yBias))
    argb := Gdip_GetPixel(cap.bmp, x, y)
    r := (argb >> 16) & 0xFF
    g := (argb >> 8) & 0xFF
    b := argb & 0xFF
    return (r > 225 && g > 230 && b > 235)
}

BTT_ConcedeCountRed(cap, x1, x2, y1, y2) {
    cnt := 0
    y := y1
    while (y <= y2) {
        yy := Max(0, Min(cap.h - 1, y + cap.yBias))
        x := x1
        while (x <= x2) {
            xx := Max(0, Min(cap.w - 1, x))
            argb := Gdip_GetPixel(cap.bmp, xx, yy)
            r := (argb >> 16) & 0xFF
            g := (argb >> 8) & 0xFF
            b := argb & 0xFF
            if (r > 170 && (r - g) >= 45 && (r - b) >= 45)
                cnt++
            x += 2
        }
        y++
    }
    return cnt
}

BTT_PrepScreenOpen(cap := "") {
    if (!IsObject(cap))
        cap := BTT_GrabWindowBitmap()
    if (!IsObject(cap))
        return false
    cnt := 0
    y := 450
    while (y <= 470) {
        yy := Max(0, Min(cap.h - 1, y + cap.yBias))
        x := 100
        while (x <= 182) {
            xx := Max(0, Min(cap.w - 1, x))
            argb := Gdip_GetPixel(cap.bmp, xx, yy)
            r := (argb >> 16) & 0xFF
            g := (argb >> 8) & 0xFF
            b := argb & 0xFF
            if (r < 135 && g > 195 && b > 215)
                cnt++
            x += 4
        }
        y += 2
    }
    return (cnt >= 80)
}

BTT_ConcedeMenuOpen(cap := "") {
    if (!IsObject(cap))
        cap := BTT_GrabWindowBitmap()
    if (!IsObject(cap))
        return false
    if (BTT_PrepScreenOpen(cap))
        return false
    if (!(BTT_ConcedeIsWhite(cap, 31, 358) && BTT_ConcedeIsWhite(cap, 204, 358)))
        return false
    return (BTT_ConcedeCountRed(cap, 70, 174, 346, 353) >= 12
        && BTT_ConcedeCountRed(cap, 70, 174, 364, 371) >= 12)
}

BTT_ConcedeConfirmOpen(cap := "") {
    if (!IsObject(cap))
        cap := BTT_GrabWindowBitmap()
    if (!IsObject(cap))
        return false
    if (BTT_PrepScreenOpen(cap))
        return false
    if (!(BTT_ConcedeIsWhite(cap, 141, 220) && BTT_ConcedeIsWhite(cap, 50, 320)))
        return false
    return (BTT_ConcedeCountRed(cap, 82, 200, 304, 312) >= 10
        && BTT_ConcedeCountRed(cap, 82, 200, 330, 338) >= 10)
}

BTT_BattleMenuButtonVisible(cap := "") {
    if (!IsObject(cap))
        cap := BTT_GrabWindowBitmap()
    if (!IsObject(cap))
        return false
    slate := 0
    bars := 0
    y := 434
    while (y <= 456) {
        yy := Max(0, Min(cap.h - 1, y + cap.yBias))
        x := 17
        while (x <= 35) {
            xx := Max(0, Min(cap.w - 1, x))
            argb := Gdip_GetPixel(cap.bmp, xx, yy)
            r := (argb >> 16) & 0xFF
            g := (argb >> 8) & 0xFF
            b := argb & 0xFF
            if (r >= 60 && r <= 105 && g >= 72 && g <= 120 && b >= 90 && b <= 142 && (b - r) >= 20)
                slate++
            else if (r > 175 && g > 180 && b > 185)
                bars++
            x += 2
        }
        y += 2
    }
    return (slate >= 40 && bars >= 8)
}

BTT_DefeatScreenOpen(cap := "") {
    if (!IsObject(cap))
        cap := BTT_GrabWindowBitmap()
    if (!IsObject(cap))
        return false
    if (!(BTT_ConcedeIsWhite(cap, 34, 141) && BTT_ConcedeIsWhite(cap, 248, 141)))
        return false
    warm := 0
    y := 46
    while (y <= 68) {
        yy := Max(0, Min(cap.h - 1, y + cap.yBias))
        x := 55
        while (x <= 106) {
            xx := Max(0, Min(cap.w - 1, x))
            argb := Gdip_GetPixel(cap.bmp, xx, yy)
            r := (argb >> 16) & 0xFF
            g := (argb >> 8) & 0xFF
            b := argb & 0xFF
            if (r > 215 && g >= 110 && g <= 195 && (r - b) >= 55)
                warm++
            x += 3
        }
        x := 177
        while (x <= 258) {
            xx := Max(0, Min(cap.w - 1, x))
            argb := Gdip_GetPixel(cap.bmp, xx, yy)
            r := (argb >> 16) & 0xFF
            g := (argb >> 8) & 0xFF
            b := argb & 0xFF
            if (r > 215 && g >= 110 && g <= 195 && (r - b) >= 55)
                warm++
            x += 3
        }
        y += 2
    }
    return (warm >= 220)
}

BTT_PostDefeatToastOpen(cap := "") {
    if (!IsObject(cap))
        cap := BTT_GrabWindowBitmap()
    if (!IsObject(cap))
        return false
    if (!(BTT_ConcedeIsWhite(cap, 34, 141) && BTT_ConcedeIsWhite(cap, 248, 141)
        && BTT_ConcedeIsWhite(cap, 34, 432) && BTT_ConcedeIsWhite(cap, 248, 432)))
        return false
    if (BTT_PrepScreenOpen(cap) || BTT_DefeatScreenOpen(cap) || BTT_ConcedeConfirmOpen(cap))
        return false
    xDark := 0
    xWhite := 0
    y := 425
    while (y <= 439) {
        yy := Max(0, Min(cap.h - 1, y + cap.yBias))
        x := 134
        while (x <= 148) {
            xx := Max(0, Min(cap.w - 1, x))
            argb := Gdip_GetPixel(cap.bmp, xx, yy)
            r := (argb >> 16) & 0xFF
            g := (argb >> 8) & 0xFF
            b := argb & 0xFF
            if (r < 165 && g < 175 && b < 190 && (b - r) >= 12)
                xDark++
            else if (r > 225 && g > 230 && b > 235)
                xWhite++
            x++
        }
        y++
    }
    return (xDark >= 16 && xWhite >= 60)
}

BTT_SelectFirstRentalDeck() {
    BTT_Log("Step-Up: selecting first Rental Deck (speed 1x)")
    SetGameSpeed(1)
    Sleep, 400
    t0 := A_TickCount

    ; 1) Open Select a Deck modal by tapping the deck card at center
    deadline := A_TickCount + 8000
    nextTap := 0
    modalOpen := false
    while (A_TickCount <= deadline) {
        if (!(BTT_Match("AutoOn") || BTT_Match("AutoOff")) && BTT_DeckModalOpen()) {
            modalOpen := true
            break
        }
        if (A_TickCount >= nextTap) {
            BTT_DevTap(270, 620)
            nextTap := A_TickCount + 1400
        }
        Sleep, 150
    }
    if (!modalOpen) {
        BTT_Log("Step-Up: deck modal did not open, keeping current deck")
        SetGameSpeed(3)
        return false
    }
    Sleep, 500
    tModal := A_TickCount - t0

    ; 2) Switch to Rental Decks tab
    deadline := A_TickCount + 6000
    nextTap := 0
    rentalTab := false
    while (A_TickCount <= deadline) {
        if (BTT_RentalTabActive()) {
            rentalTab := true
            break
        }
        if (A_TickCount >= nextTap) {
            BTT_DevTap(395, 822)
            nextTap := A_TickCount + 1400
        }
        Sleep, 150
    }
    if (!rentalTab) {
        BTT_Log("Step-Up: Rental Decks tab did not activate, keeping current deck")
        BTT_DevTap(140, 908)
        cancelDeadline := A_TickCount + 5000
        while (A_TickCount <= cancelDeadline && !(BTT_Match("AutoOn") || BTT_Match("AutoOff")))
            Sleep, 200
        SetGameSpeed(3)
        return false
    }
    Sleep, 500
    tTab := A_TickCount - t0

    ; 3) Select the first Rental Deck (top-left slot)
    deadline := A_TickCount + 7000
    nextTap := 0
    deckSelected := false
    while (A_TickCount <= deadline) {
        if (BTT_FirstRentalDeckSelected()) {
            Sleep, 250
            if (BTT_FirstRentalDeckSelected()) {
                deckSelected := true
                break
            }
        }
        if (A_TickCount >= nextTap) {
            BTT_DevTap(144, 520)
            nextTap := A_TickCount + 1400
        }
        Sleep, 150
    }
    if (!deckSelected) {
        BTT_Log("Step-Up: no Rental Deck selectable, keeping current deck")
        BTT_DevTap(140, 908)
        cancelDeadline := A_TickCount + 5000
        while (A_TickCount <= cancelDeadline && !(BTT_Match("AutoOn") || BTT_Match("AutoOff")))
            Sleep, 200
        SetGameSpeed(3)
        return false
    }
    tPick := A_TickCount - t0

    ; 4) Confirm OK back to battle prep screen
    Sleep, 200
    deadline := A_TickCount + 10000
    nextTap := 0
    confirmed := false
    while (A_TickCount <= deadline) {
        if ((BTT_Match("AutoOn") || BTT_Match("AutoOff")) && !BTT_DeckModalOpen()) {
            confirmed := true
            break
        }
        if (A_TickCount >= nextTap) {
            BTT_DevTap(395, 908)
            nextTap := A_TickCount + 1500
        }
        Sleep, 150
    }
    tOk := A_TickCount - t0

    Sleep, 400
    SetGameSpeed(3)
    Sleep, 300
    BTT_Log("Step-Up: first Rental Deck " . (confirmed ? "selected" : "confirm timeout") . " (modal=" . tModal . "ms, tab=" . tTab . "ms, pick=" . tPick . "ms, ok=" . tOk . "ms, speed 3x)")
    return confirmed
}

BTT_ReturnHomeFromBattle() {
    global session
    deadline := A_TickCount + 30000
    Loop {
        writeLastActivityEpoch(session.get("scriptName"), 4000)
        if (FindOrLoseImage("Common_ShopButtonInMain", 0, 0, , true)
            || FindOrLoseImage("Friend_BottomDarkHomeIcon", 0, 0, , true))
            break
        cap := BTT_GrabWindowBitmap()
        if (BTT_Match("BattleActivated")) {
            adbClick_wbb(35, 511)
            DelayH(700)
        } else if ((IsObject(cap) && BTT_PostDefeatToastOpen(cap)) || BTT_Match("BattleToast")) {
            BTT_DevTap(270, 770)
            Sleep, 350
        } else if ((IsObject(cap) && BTT_PrepScreenOpen(cap)) || BTT_Match("AutoOn") || BTT_Match("AutoOff")) {
            BTT_DevTap(270, 905)
            Sleep, 450
        } else if (IsObject(cap) && BTT_ConcedeConfirmOpen(cap)) {
            BTT_DevTap(270, 552)
            Sleep, 350
        } else if (IsObject(cap) && BTT_ConcedeMenuOpen(cap)) {
            BTT_DevTap(233, 626)
            Sleep, 350
        } else if (IsObject(cap) && BTT_BattleMenuButtonVisible(cap)) {
            BTT_DevTap(42, 796)
            Sleep, 350
        } else if (IsObject(cap) && BTT_DefeatScreenOpen(cap)) {
            BTT_DevTap(270, 902)
            Sleep, 350
        } else if (IsObject(cap) && BTT_AccPickerOpen(cap)) {
            BTT_DevTap(142, 905)
            Sleep, 450
        } else if (IsObject(cap) && BTT_AccessoriesSummaryOpen(cap)) {
            BTT_DevTap(270, 760)
            Sleep, 450
        } else if (IsObject(cap) && BTT_UnsavedDeckModalOpen(cap)) {
            BTT_DevTap(388, 638)
            Sleep, 450
        } else if (IsObject(cap) && BTT_DeckEditorOpen(cap)) {
            BTT_DevTap(142, 905)
            Sleep, 550
            if (BTT_UnsavedDeckModalOpen() || (!BTT_DeckEditorOpen() && !BTT_DeckModalOpen())) {
                BTT_DevTap(388, 638)
                Sleep, 450
            }
        } else if (BTT_DeckModalOpen(cap)) {
            BTT_DevTap(142, 905)
            Sleep, 450
        } else {
            BTT_Tap(137, 467)
            Sleep, 500
        }
        if (A_TickCount > deadline) {
            BTT_Log("Step-Up warn: timed out returning to Home via icon; falling back to GoToMain")
            GoToMain()
            break
        }
    }
    DelayH(600)
    session.set("failSafe", A_TickCount)
    return true
}

BTT_DevRgb(cap, dx, dy, ByRef r, ByRef g, ByRef b) {
    if (!IsObject(cap) || !cap.bmp)
        return false
    wx := Max(0, Min(cap.w - 1, Round(dx * 283.0 / 540.0)))
    wy := Max(0, Min(cap.h - 1, Round(dy * 488.0 / 960.0) + 40 + cap.yBias))
    argb := Gdip_GetPixel(cap.bmp, wx, wy)
    r := (argb >> 16) & 0xFF
    g := (argb >> 8) & 0xFF
    b := argb & 0xFF
    return true
}

BTT_DevHasRedArc(cap, dx, y1, y2) {
    y := y1
    while (y <= y2) {
        if (BTT_DevRgb(cap, dx, y, r, g, b) && r > 175 && g < 90 && b < 90)
            return true
        y += 2
    }
    return false
}

BTT_DeckEditorOpen(cap := "") {
    if (!IsObject(cap))
        cap := BTT_GrabWindowBitmap()
    if (!IsObject(cap) || !cap.bmp)
        return false
    ; Top-left Public/Private dropdown pill bottom margin (slate-blue, language-invariant)
    pillHits := 0
    for _, px in [65, 90, 150] {
        if (BTT_DevRgb(cap, px, 65, pr, pg, pb)
            && pr >= 45 && pr <= 115 && pg >= 60 && pg <= 130 && pb >= 80 && pb <= 155 && (pb - pr) >= 15)
            pillHits++
    }
    if (pillHits < 2)
        return false
    ; Cool-white Energy / Accessories / Highlight card frame & strip above card grid
    ; Use x=515 (outer white margin) instead of x=495, which overlaps the 2nd Highlight card art.
    for _, pt in [[45, 415], [515, 375], [270, 435], [100, 475], [450, 475]] {
        if (!BTT_DevRgb(cap, pt[1], pt[2], fr, fg, fb) || !(fr > 210 && fg > 220 && fb > 228))
            return false
    }
    ; Deck Editor has the 3D deck box, Accessories row, and 3-column card grid
    ; straddling x=270; Select a Deck has a uniform cool-white 2-column gutter there.
    centerContent := 0
    for _, cy in [220, 260, 380, 540, 580, 620, 660, 700, 740, 780] {
        if (BTT_DevRgb(cap, 270, cy, mr, mg, mb) && !(mr > 210 && mg > 220 && mb > 228))
            centerContent++
    }
    if (centerContent < 3)
        return false
    ; Bottom Cancel pill (light) and Save pill (grey disabled or sky-blue enabled)
    if (!BTT_DevRgb(cap, 100, 905, cr, cg, cb) || !(cr > 215 && cg > 225 && cb > 230))
        return false
    return (BTT_DevRgb(cap, 330, 905, sr, sg, sb) && sg >= 175 && sb >= 205)
}

BTT_DeckEditorSaveEnabled(cap := "") {
    if (!IsObject(cap))
        cap := BTT_GrabWindowBitmap()
    if (!BTT_DeckEditorOpen(cap))
        return false
    return (BTT_DevRgb(cap, 450, 905, r, g, b) && r < 160 && g > 195 && b > 230 && (b - r) >= 70)
}

BTT_UnsavedDeckModalOpen(cap := "") {
    if (!IsObject(cap))
        cap := BTT_GrabWindowBitmap()
    if (!IsObject(cap) || !cap.bmp)
        return false
    ; White left Cancel pill, cyan right OK pill, white modal body, dimmed backdrop above/below
    if (!BTT_DevRgb(cap, 100, 638, lr, lg, lb) || !(lr > 220 && lg > 230 && lb > 235))
        return false
    for _, ox in [340, 440] {
        if (!BTT_DevRgb(cap, ox, 638, rr, rg, rb)
            || !(rr < 125 && rg > 210 && rb > 235 && (rb - rr) >= 120))
            return false
    }
    if (!BTT_DevRgb(cap, 270, 380, t1r, t1g, t1b) || !(t1r > 225 && t1g > 232 && t1b > 238))
        return false
    if (!BTT_DevRgb(cap, 270, 560, t2r, t2g, t2b) || !(t2r > 225 && t2g > 232 && t2b > 238))
        return false
    if (!BTT_DevRgb(cap, 270, 220, tr, tg, tb) || !(tr < 232))
        return false
    if (!BTT_DevRgb(cap, 270, 740, br, bg, bb) || !(br < 232))
        return false
    ; Language-invariant title text check (distinguishes "Go Back Without Saving" from Resume Battle modal)
    titleDark := 0
    x := 140
    while (x <= 400) {
        y := 305
        while (y <= 325) {
            if (BTT_DevRgb(cap, x, y, dr, dg, db) && dr < 110 && dg < 120 && db < 135) {
                titleDark++
                if (titleDark >= 4)
                    return true
            }
            y += 4
        }
        x += 6
    }
    return false
}

BTT_AccessoriesSummaryOpen(cap := "") {
    if (!IsObject(cap))
        cap := BTT_GrabWindowBitmap()
    if (!BTT_DevRgb(cap, 270, 376, tr, tg, tb) || !(tr > 215 && tg > 225 && tb > 230))
        return false
    if (!BTT_DevHasRedArc(cap, 270, 560, 574))
        return false
    return (BTT_DevRgb(cap, 270, 608, br, bg, bb) && br > 215 && bg > 215 && bb > 215)
}

BTT_AccPickerOpen(cap := "") {
    if (!IsObject(cap))
        cap := BTT_GrabWindowBitmap()
    if (!IsObject(cap) || BTT_DeckModalOpen(cap))
        return false
    if (!BTT_DevRgb(cap, 270, 760, sr, sg, sb) || !(sr > 210 && sg > 225 && sb > 235))
        return false
    if (!BTT_DevRgb(cap, 120, 907, lr, lg, lb) || !(lr > 215 && lg > 225 && lb > 235))
        return false
    return (BTT_DevRgb(cap, 330, 905, br, bg, bb) && br > 205 && bg > 218 && bb > 228)
}

BTT_AccPickerTabActive(tabName, cap := "") {
    if (!IsObject(cap))
        cap := BTT_GrabWindowBitmap()
    if (!BTT_AccPickerOpen(cap))
        return false
    lSum := 0, rSum := 0
    for _, py in [812, 833] {
        if (!BTT_DevRgb(cap, 60, py, lr, lg, lb) || !BTT_DevRgb(cap, 480, py, rr, rg, rb))
            return false
        lSum += lr + lg + lb
        rSum += rr + rg + rb
    }
    if (tabName = "sleeves")
        return (rSum - lSum >= 12)
    if (tabName = "playmats")
        return (lSum - rSum >= 12)
    return false
}

BTT_AccPickerSlotHasItem(slotIdx, cap := "") {
    if (!IsObject(cap))
        cap := BTT_GrabWindowBitmap()
    if (!IsObject(cap) || !cap.bmp)
        return false
    x1 := (slotIdx = 3) ? 403 : 235
    x2 := (slotIdx = 3) ? 473 : 305
    nonBg := 0
    y := 195
    while (y <= 280) {
        x := x1
        while (x <= x2) {
            if (BTT_DevRgb(cap, x, y, r, g, b) && (r < 210 || g < 218 || b < 224)) {
                nonBg++
                if (nonBg >= 15)
                    return true
            }
            x += 6
        }
        y += 6
    }
    return false
}

BTT_AccPickerSlot2Selected(cap := "") {
    if (!IsObject(cap))
        cap := BTT_GrabWindowBitmap()
    if (!IsObject(cap) || !cap.bmp)
        return false
    dark := 0
    x := 258
    while (x <= 282) {
        y := 151
        while (y <= 157) {
            if (BTT_DevRgb(cap, x, y, r, g, b) && r < 140 && g < 150 && b < 170) {
                dark++
                if (dark >= 3)
                    return true
            }
            y += 2
        }
        x += 4
    }
    return false
}

BTT_AccTapUntil(checkFn, checkArg, tapX, tapY, timeoutMs := 6000, tapEveryMs := 1100) {
    deadline := A_TickCount + timeoutMs
    nextTap := 0
    fn := Func(checkFn)
    while (A_TickCount <= deadline) {
        ok := (checkArg != "") ? fn.Call(checkArg) : fn.Call()
        if (ok)
            return true
        if (A_TickCount >= nextTap) {
            BTT_DevTap(tapX, tapY)
            nextTap := A_TickCount + tapEveryMs
        }
        Sleep, 150
    }
    return false
}

BTT_AccApplyTabSlot(tabName, label, ByRef applied) {
    tabX := (tabName = "playmats") ? 436 : 104
    if (!BTT_AccPickerTabActive(tabName)) {
        if (!BTT_AccTapUntil("BTT_AccPickerTabActive", tabName, tabX, 822, 5000, 900)) {
            BTT_Log("Step-Up: could not switch to " . label . " tab")
            return false
        }
        Sleep, 300
    }
    if (!BTT_AccPickerSlotHasItem(2)) {
        BTT_Log("Step-Up: no owned " . label . " available")
        return false
    }
    if (BTT_AccPickerSlot2Selected() && BTT_AccPickerSlotHasItem(3))
        BTT_DevTap(438, 240)
    else
        BTT_DevTap(270, 240)
    Sleep, 450
    applied := true
    return true
}

BTT_OpenStepUpBattle1() {
    if (BTT_Match("AutoOn") || BTT_Match("AutoOff")) {
        prepDeadline := A_TickCount + 2000
        while (A_TickCount < prepDeadline && !BTT_PrepScreenOpen())
            Sleep, 100
        return true
    }
    Loop, 2 {
        if (BTT_Match("BattleTutorialComplete"))
            break
        adbSwipe("8 400 8 800 400")
        Sleep, 500
    }
    lobbyDeadline := A_TickCount + 45000
    nextCardTap := 0
    while (!((BTT_Match("AutoOn") || BTT_Match("AutoOff")) && BTT_PrepScreenOpen())) {
        if (A_TickCount > lobbyDeadline) {
            BTT_Log("Step-Up fail: battle prep screen never opened from BattleLobby")
            return false
        }
        if (!(BTT_Match("AutoOn") || BTT_Match("AutoOff")) && A_TickCount >= nextCardTap) {
            BTT_Tap(135, 282)
            nextCardTap := A_TickCount + 1500
        }
        Sleep, 200
    }
    return true
}

BotBattleTutorial_ApplyDeckAccessories(needSleeves := true, needPlaymat := true) {
    if (!needSleeves && !needPlaymat)
        return false

    BTT_Log("Step-Up: applying deck accessories (sleeves=" . (needSleeves ? 1 : 0) . ", playmat=" . (needPlaymat ? 1 : 0) . ")")
    if (!BTT_DeckModalOpen()) {
        SetGameSpeed(3)
        if (!FindOrLoseImage("Common_ShopButtonInMain", 0, 0, , true))
            GoToMain()
    }
    if (!BTT_DeckModalOpen() && (!BTT_NavigateHomeToStepUpLobby() || !BTT_OpenStepUpBattle1())) {
        BTT_Log("Step-Up: could not reach Step-Up battle #1 for deck accessories")
        SetConfiguredGameSpeed()
        BTT_ReturnHomeFromBattle()
        return false
    }

    SetGameSpeed(1)
    Sleep, 400
    appliedSleeves := false
    appliedPlaymat := false
    saved := false

    if (!BTT_AccTapUntil("BTT_DeckModalOpen", "", 270, 620, 8000, 1400)) {
        BTT_Log("Step-Up: deck modal did not open for accessories")
        SetConfiguredGameSpeed()
        BTT_ReturnHomeFromBattle()
        return false
    }
    Sleep, 400

    if (BTT_RentalTabActive()) {
        deadline := A_TickCount + 5000
        nextTap := 0
        while (A_TickCount <= deadline && BTT_RentalTabActive()) {
            if (A_TickCount >= nextTap) {
                BTT_DevTap(140, 822)
                nextTap := A_TickCount + 1100
            }
            Sleep, 150
        }
        if (BTT_RentalTabActive()) {
            BTT_Log("Step-Up: My Decks tab did not activate")
            BTT_DevTap(142, 905)
            SetConfiguredGameSpeed()
            BTT_ReturnHomeFromBattle()
            return false
        }
        Sleep, 350
    }

    ; Open slot 01 Deck Editor via 900ms long-press
    editorOpen := false
    deadline := A_TickCount + 9000
    nextHold := 0
    while (A_TickCount <= deadline) {
        if (BTT_DeckEditorOpen()) {
            editorOpen := true
            break
        }
        if (A_TickCount >= nextHold) {
            adbSwipe("398 370 398 370 900")
            ImageFrameCache_Invalidate()
            nextHold := A_TickCount + 2200
        }
        Sleep, 180
    }
    if (!editorOpen) {
        BTT_Log("Step-Up: Deck Editor did not open via hold")
        if (BTT_UnsavedDeckModalOpen())
            BTT_DevTap(388, 638)
        else
            BTT_DevTap(142, 905)
        SetConfiguredGameSpeed()
        BTT_ReturnHomeFromBattle()
        return false
    }
    Sleep, 350

    if (BTT_AccTapUntil("BTT_AccessoriesSummaryOpen", "", 270, 395, 6000, 1200)) {
        Sleep, 300
        if (BTT_AccTapUntil("BTT_AccPickerOpen", "", 102, 615, 6000, 1200)) {
            Sleep, 350
            if (needSleeves)
                BTT_AccApplyTabSlot("sleeves", "card sleeves", appliedSleeves)
            if (needPlaymat)
                BTT_AccApplyTabSlot("playmats", "playmats", appliedPlaymat)
            BTT_AccTapUntil("BTT_AccessoriesSummaryOpen", "", 270, 907, 5000, 900)
            Sleep, 250
        } else {
            BTT_Log("Step-Up: Select Accessories picker did not open")
        }
        BTT_AccTapUntil("BTT_DeckEditorOpen", "", 270, 760, 5000, 900)
        Sleep, 300
    } else {
        BTT_Log("Step-Up: Accessories summary modal did not open")
    }

    if (BTT_DeckEditorOpen()) {
        if ((appliedSleeves || appliedPlaymat) && BTT_DeckEditorSaveEnabled()) {
            saveDeadline := A_TickCount + 8000
            nextSaveTap := 0
            while (A_TickCount <= saveDeadline) {
                cap := BTT_GrabWindowBitmap()
                if (!BTT_DeckEditorOpen(cap) && (BTT_DeckModalOpen(cap) || BTT_Match("AutoOn") || BTT_Match("AutoOff"))) {
                    saved := true
                    break
                }
                if (BTT_DeckEditorOpen(cap) && A_TickCount >= nextSaveTap) {
                    BTT_DevTap(398, 905)
                    nextSaveTap := A_TickCount + 2000
                }
                Sleep, 150
            }
        }
        if (!saved && BTT_DeckEditorOpen()) {
            BTT_DevTap(142, 905)
            Sleep, 550
            if (BTT_UnsavedDeckModalOpen()) {
                BTT_DevTap(388, 638)
                Sleep, 450
            }
            BTT_AccTapUntil("BTT_DeckModalOpen", "", 142, 905, 4000, 1100)
            if (BTT_UnsavedDeckModalOpen()) {
                BTT_DevTap(388, 638)
                BTT_AccTapUntil("BTT_DeckModalOpen", "", 142, 905, 3000, 1100)
            }
        }
    }

    if (BTT_DeckModalOpen()) {
        deadline := A_TickCount + 5000
        nextTap := 0
        while (A_TickCount <= deadline && BTT_DeckModalOpen()) {
            if (A_TickCount >= nextTap) {
                BTT_DevTap(142, 905)
                nextTap := A_TickCount + 1100
            }
            Sleep, 150
        }
    }

    SetConfiguredGameSpeed()
    BTT_ReturnHomeFromBattle()
    BTT_Log("Step-Up: deck accessories done | sleeves=" . (appliedSleeves ? 1 : 0) . " playmat=" . (appliedPlaymat ? 1 : 0) . " saved=" . (saved ? 1 : 0))
    return saved
}
