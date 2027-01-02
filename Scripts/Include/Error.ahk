global errorImageList := ["Common_Error"
    , "Common_Error_Cache"
    , "Common_Error_NoResponse"
    , "Common_Error_NoResponseDark"
    , "Common_Error_NoBackground_1Button"
    , "Common_Error_3ButtonError_Nodata"
    , "Common_PopupXButtonInMain"] ; keep last: real errors win, the X only gates the News OCR
global errorFuncList := {}
global interceptProc := false
global gameDataUpdateInProgress := false
global g_suppressDownloadPromptModal := false

errorFuncList["Common_Error"] := Func("procError_Common")
errorFuncList["Common_Error_Cache"] := Func("procError_Cache")
errorFuncList["Common_Error_NoResponse"] := Func("procError_NoResponse")
errorFuncList["Common_Error_NoResponseDark"] := Func("procError_NoResponseDark")
errorFuncList["Common_Error_NoBackground_1Button"] := Func("procError_Common")
errorFuncList["Common_Error_3ButtonError_Nodata"] := Func("procError_NoSaveData")
errorFuncList["Common_PopupXButtonInMain"] := Func("procError_NewsPopup")

ErrorCheckInScreen(pBitmap, searchVariation := 20){
    global needlesDict, errorImageList, errorFuncList, interceptProc, gameDataUpdateInProgress
    static lastCheckTick := 0

    if (gameDataUpdateInProgress)
        return

    now := DllCall("GetTickCount64", "Int64")
    if (lastCheckTick && (now - lastCheckTick) < 500)
        return
    lastCheckTick := now

    if (interceptProc) {
        Error_CheckGameDataUpdateModals(pBitmap)
        return
    }

    matched := false
    imagePath := A_ScriptDir . "\Needles\"
    For key, value in errorImageList {
        needleObj := needlesDict.Get(value)

        Path := imagePath . needleObj.imageName . ".png"
        pNeedle := GetNeedle(Path)
        yBias := MuMuBias()
        vRet := ImageSearchClient(pNeedle, needleObj.coords.startX, needleObj.coords.startY
            , needleObj.coords.endX, needleObj.coords.endY, searchVariation, vPosXY, yBias)
        if (vRet = 1) {
            matched := true
            if (value != "Common_PopupXButtonInMain")
                LogThrottled("warn", "errorPopup_" . value, "Game error popup detected | popup=" . value)
            if (value = "Common_PopupXButtonInMain")
                procError_NewsPopup(pBitmap)
            else
                errorFuncList[value].Call()
            break
        }
    }
    if (!matched)
        Error_CheckGameDataUpdateModals(pBitmap)

}

procError_Common(){
    CreateStatusMessage("Found error message in " . A_ScriptName . ". Clicking Button...",,,, false)
    adbClick_wbb(137, 380)
    Sleep, 1000
}

procError_Cache(){
    global botConfig
    static lastClickAttempt := 0

    if (lastClickAttempt = 0 || A_TickCount - lastClickAttempt > 30000) {
        lastClickAttempt := A_TickCount
        CreateStatusMessage("Cache error detected. Clicking X to close popup...",,,, false)
        adbClick_wbb(137, 430)
        Sleep, 2500
        return
    }

    if(botConfig.get("heartBeatOwnerWebHookURL") != "")
        LogToDiscord(A_ScriptName . " It appears a cache deletion error message appeared on the instance, and the X close click did not recover it. Delete the instance, then copy it and reload the script.",, true,,, botConfig.get("heartBeatOwnerWebHookURL"))

    Pause, On
    return
}

; Lightweight 4x3 quantized RGB grid signature inside pBitmap for change detection.
Error_RegionPixelSignature(pBitmap, x, y, w, h) {
    if (!pBitmap || w <= 0 || h <= 0)
        return ""
    imgW := Gdip_GetImageWidth(pBitmap)
    imgH := Gdip_GetImageHeight(pBitmap)
    if (imgW < (x + w) || imgH < (y + h))
        return ""
    sig := ""
    Loop, 3 {
        py := y + Round((h - 1) * (A_Index - 0.5) / 3)
        Loop, 4 {
            px := x + Round((w - 1) * (A_Index - 0.5) / 4)
            argb := Gdip_GetPixel(pBitmap, px, py)
            r := (argb >> 20) & 0xF
            g := (argb >> 12) & 0xF
            b := (argb >> 4) & 0xF
            sig .= Format("{:03X}", (r << 8) | (g << 4) | b)
        }
    }
    return sig
}

; News card frame has light header and footer corners (verified on 540x960 capture).
Error_IsNewsPopupLayout(pBitmap, yBias) {
    if (!pBitmap || !IsFunc("DownloadUpdate_IsLight"))
        return true
    imgW := Gdip_GetImageWidth(pBitmap)
    imgH := Gdip_GetImageHeight(pBitmap)
    if (imgW < 260 || imgH < (490 + yBias))
        return false
    return DownloadUpdate_IsLight(pBitmap, 35, 72 + yBias)
        && DownloadUpdate_IsLight(pBitmap, 247, 72 + yBias)
        && DownloadUpdate_IsLight(pBitmap, 50, 482 + yBias)
        && DownloadUpdate_IsLight(pBitmap, 232, 482 + yBias)
}

; News popup (can appear on top of any screen). The bottom X needle is shared with
; other popups, so it only gates a light-frame check, a pixel signature cache, and
; a RAM-cropped OCR of the popup title; the X is tapped only when the title reads
; News in one of the game languages.
procError_NewsPopup(pBitmap := 0){
    global session
    static lastOcrTick := 0
    static lastNegNewsSig := ""

    ownedBitmap := false
    if (!pBitmap && IsObject(session)) {
        pBitmap := from_window(getMuMuHwnd(session.get("winTitle")))
        if (pBitmap)
            ownedBitmap := true
    }

    yBias := MuMuBias()
    if (pBitmap && !Error_IsNewsPopupLayout(pBitmap, yBias)) {
        lastNegNewsSig := ""
        if (ownedBitmap)
            Gdip_DisposeImage(pBitmap)
        return
    }

    sig := pBitmap ? Error_RegionPixelSignature(pBitmap, 60, 58 + yBias, 162, 38) : ""
    if (sig != "" && sig = lastNegNewsSig) {
        if (ownedBitmap)
            Gdip_DisposeImage(pBitmap)
        return
    }
    if (sig = "" && lastOcrTick && (A_TickCount - lastOcrTick) < 3000) {
        if (ownedBitmap)
            Gdip_DisposeImage(pBitmap)
        return
    }
    if (lastOcrTick && (A_TickCount - lastOcrTick) < 500) {
        if (ownedBitmap)
            Gdip_DisposeImage(pBitmap)
        return
    }
    lastOcrTick := A_TickCount

    isNews := IsNewsPopupTitle(pBitmap)
    if (ownedBitmap)
        Gdip_DisposeImage(pBitmap)

    if (!isNews) {
        lastNegNewsSig := sig
        return
    }

    lastNegNewsSig := ""
    LogInfo("News popup detected, closing it")
    Loop, 5 {
        CreateStatusMessage("News popup detected. Closing it...",,,, false)
        adbClick_wbb(137, 480)
        Sleep, 1000
        if (!IsPopupXButtonVisible() || !IsNewsPopupTitle())
            break
    }
    lastOcrTick := A_TickCount
}

IsPopupXButtonVisible(){
    global needlesDict
    needleObj := needlesDict.Get("Common_PopupXButtonInMain")
    if (!IsObject(needleObj))
        return false
    pNeedle := GetNeedle(A_ScriptDir . "\Needles\" . needleObj.imageName . ".png")
    return ImageSearchClient(pNeedle, needleObj.coords.startX, needleObj.coords.startY
        , needleObj.coords.endX, needleObj.coords.endY, 20, vPosXY, MuMuBias()) = 1
}

; OCR the popup title band (prefers 2x RAM crop from pBitmap; falls back to ADB
; screenshot only if pBitmap cannot be obtained/cropped) and match it against the
; News title in every game language.
IsNewsPopupTitle(pBitmap := 0){
    global session
    ocrFn := Func("RapidOcr_Run"), tagFn := Func("RapidOcr_TagFromClientLang"), shotFn := Func("adbTakeScreenshot")
    if (!ocrFn || !tagFn || !shotFn)
        return false

    shotFile := A_Temp . "\newspopup_" . session.get("scriptName") . ".png"
    usedRamCrop := false
    srcBmp := pBitmap
    ownedSrc := false
    if (!srcBmp && IsObject(session)) {
        srcBmp := from_window(getMuMuHwnd(session.get("winTitle")))
        if (srcBmp)
            ownedSrc := true
    }
    if (srcBmp) {
        yBias := MuMuBias()
        cropX := 60, cropY := 58 + yBias, cropW := 162, cropH := 38
        if (Gdip_GetImageWidth(srcBmp) >= 230 && Gdip_GetImageHeight(srcBmp) >= (cropY + cropH)) {
            pCrop := Gdip_CloneBitmapArea(srcBmp, cropX, cropY, cropW, cropH)
            if (pCrop) {
                pScaled := IsFunc("Gdip_ResizeBitmap") ? Gdip_ResizeBitmap(pCrop, 200, 1) : 0
                if (pScaled) {
                    if (Gdip_SaveBitmapToFile(pScaled, shotFile) = 0 && FileExist(shotFile))
                        usedRamCrop := true
                    Gdip_DisposeImage(pScaled)
                } else {
                    if (Gdip_SaveBitmapToFile(pCrop, shotFile) = 0 && FileExist(shotFile))
                        usedRamCrop := true
                    Gdip_DisposeImage(pCrop)
                }
            }
        }
        if (ownedSrc)
            Gdip_DisposeImage(srcBmp)
    }

    if (usedRamCrop) {
        words := ocrFn.Call(shotFile, tagFn.Call())
    } else {
        shotFn.Call(shotFile)
        if (!FileExist(shotFile))
            return false
        words := ocrFn.Call(shotFile, tagFn.Call(), 120, 45, 300, 55)
    }
    if (FileExist(shotFile))
        FileDelete, %shotFile%
    if (!IsObject(words))
        return false

    for _, w in words {
        txt := RegExReplace(w.text, "[\s\.\-:]", "")
        ; Titles from Common/Locale/*/UI.json key common_web_view_ttl_txt (APK dump).
        if (RegExMatch(txt, "i)^(news|novit[aà]|actualit[eé]s|neuigkeiten|noticias|novidades|おしらせ|알림|通知)$"))
            return true
    }
    return false
}

procError_NoResponse(){
    CreateStatusMessage("No response in " . A_ScriptName . ". Clicking retry...",,,, false)
    adbClick_wbb(46, 299)
    Sleep, 1000
}

procError_NoResponseDark(){
    CreateStatusMessage("No response in " . A_ScriptName . ". Clicking retry...",,,, false)
    adbClick_wbb(46, 299)
    Sleep, 1000
}

procError_NoSaveData(){
    global botConfig, session

    bannedDir := getScriptBaseFolder() . "\Accounts\banned"
    archivedFiles := ""
    archiveErrors := ""

    if !FileExist(bannedDir) {
        FileCreateDir, %bannedDir%
        if (ErrorLevel)
            archiveErrors .= "`n- Could not create Accounts\banned."
    }

    xmlSource := session.get("loadedAccount")
    if (xmlSource = "" && session.get("loadDir") != "" && session.get("accountFileName") != "")
        xmlSource := session.get("loadDir") . "\" . session.get("accountFileName")

    deviceAccount := ""
    if (xmlSource != "" && FileExist(xmlSource)) {
        deviceAccount := AccountMetadata_GetDeviceAccountFromFile(xmlSource)
        SplitPath, xmlSource, xmlFileName
        xmlDestination := bannedDir . "\" . xmlFileName
        FileMove, %xmlSource%, %xmlDestination%, 1
        if (ErrorLevel)
            archiveErrors .= "`n- Could not move XML: " . xmlSource
        else
            archivedFiles .= "`n- " . xmlFileName
    } else {
        archiveErrors .= "`n- The active account XML could not be found."
    }

    if (deviceAccount = "")
        deviceAccount := session.get("deviceAccount")

    if (deviceAccount != "") {
        jsonSource := AccountMetadata_AccountPath(deviceAccount)
        if (FileExist(jsonSource)) {
            SplitPath, jsonSource, jsonFileName
            jsonDestination := bannedDir . "\" . jsonFileName
            FileMove, %jsonSource%, %jsonDestination%, 1
            if (ErrorLevel)
                archiveErrors .= "`n- Could not move JSON: " . jsonSource
            else
                archivedFiles .= "`n- " . jsonFileName
        } else {
            archiveErrors .= "`n- No metadata JSON was found for device account " . deviceAccount . "."
        }
    } else {
        archiveErrors .= "`n- The device account could not be resolved, so its metadata JSON could not be found."
    }

    message := A_ScriptName . " detected an error indicating that no save data exists, or that an unknown account error occurred."
    if (archivedFiles != "")
        message .= "`nMoved the following account files to Accounts\banned:" . archivedFiles
    if (archiveErrors != "")
        message .= "`nSome account files could not be archived:" . archiveErrors

    LogToDiscord(message,, true,,, botConfig.get("heartBeatOwnerWebHookURL"))
    LogInfo("Restarted game. Reason: Banned account found")
    SafeReload("Banned account found")
    return
}

Error_IsCenteredOkModalLayout(pBitmap, yBias) {
    btnY := 367 + yBias
    return DownloadUpdate_IsLight(pBitmap, 60, btnY)
        && DownloadUpdate_IsCyan(pBitmap, 100, btnY)
        && DownloadUpdate_IsCyan(pBitmap, 185, btnY)
        && DownloadUpdate_IsLight(pBitmap, 225, btnY)
        && DownloadUpdate_IsLight(pBitmap, 140, 180 + yBias)
        && DownloadUpdate_IsLight(pBitmap, 140, 260 + yBias)
        && DownloadUpdate_IsLight(pBitmap, 140, 320 + yBias)
}

Error_IsTwoButtonModalLayout(pBitmap, yBias) {
    btnY := 365 + yBias
    return DownloadUpdate_IsLight(pBitmap, 50, btnY)
        && DownloadUpdate_IsLight(pBitmap, 105, btnY)
        && DownloadUpdate_IsCyan(pBitmap, 165, btnY)
        && DownloadUpdate_IsCyan(pBitmap, 230, btnY)
        && DownloadUpdate_IsLight(pBitmap, 140, 220 + yBias)
        && DownloadUpdate_IsLight(pBitmap, 140, 300 + yBias)
}

Error_ReadModalBodyText(pBitmap := 0) {
    global session

    if (!IsObject(session))
        return ""

    ocrFn := Func("RapidOcr_Run")
    tagFn := Func("RapidOcr_TagFromClientLang")
    shotFn := Func("adbTakeScreenshot")
    if (!ocrFn || !tagFn || !shotFn)
        return ""

    shotFile := A_Temp . "\modalbody_" . session.get("scriptName") . ".png"
    if (FileExist(shotFile))
        FileDelete, %shotFile%

    usedRamCrop := false
    srcBmp := pBitmap
    ownedSrc := false
    if (!srcBmp) {
        srcBmp := from_window(getMuMuHwnd(session.get("winTitle")))
        if (srcBmp)
            ownedSrc := true
    }
    if (srcBmp) {
        yBias := MuMuBias()
        cropX := 15, cropY := 200 + yBias, cropW := 253, cropH := 140
        if (Gdip_GetImageWidth(srcBmp) >= 270 && Gdip_GetImageHeight(srcBmp) >= (cropY + cropH)) {
            pCrop := Gdip_CloneBitmapArea(srcBmp, cropX, cropY, cropW, cropH)
            if (pCrop) {
                if (Gdip_SaveBitmapToFile(pCrop, shotFile) = 0 && FileExist(shotFile))
                    usedRamCrop := true
                Gdip_DisposeImage(pCrop)
            }
        }
        if (ownedSrc)
            Gdip_DisposeImage(srcBmp)
    }

    if (usedRamCrop) {
        words := ocrFn.Call(shotFile, tagFn.Call())
    } else {
        shotFn.Call(shotFile)
        if (!FileExist(shotFile))
            return ""
        words := ocrFn.Call(shotFile, tagFn.Call(), 40, 320, 460, 240)
    }
    if (FileExist(shotFile))
        FileDelete, %shotFile%
    if (!IsObject(words))
        return ""
    txt := ""
    for _, w in words {
        if (IsObject(w) && w.text != "")
            txt .= (txt != "" ? " " : "") . w.text
    }
    return txt
}

; Strings from Common/Locale/*/UI.json key common_asset_download_body_01 (APK dump).
Error_IsGameDataUpdateText(txt) {
    if (txt = "")
        return false
    return RegExMatch(txt, "i)(restarting.*update\s*game\s*data|update\s*game\s*data|riavviato.*aggiornare\s*i\s*dati|aggiornare\s*i\s*dati|red[eé]marrer.*mettre\s*[aà]\s*jour|mettre\s*[aà]\s*jour\s*les\s*donn[eé]es|neu\s*gestartet.*spieldaten|spieldaten\s*zu\s*aktualisier|reiniciar.*actualizaci[oó]n|reiniciando.*atualizar\s*dados|atualizar\s*dados\s*de\s*jogo|ゲームデータの更新|ゲームを再起動|데이터를\s*갱신|게임을\s*재시작|更新遊戲資料|遊戲將重新啟動)") ? true : false
}

; Strings from Common/Locale/*/UI.json keys title_dialog_body_07 / title_dialog_body_28 (APK dump).
Error_IsDownloadDataPromptText(txt) {
    if (txt = "")
        return false
    hasSize := RegExMatch(txt, "i)\d[\d,\.]*[\s\x{00A0}]*(KB|MB|GB|Ko|Mo|Go)\b")
    hasDownload := RegExMatch(txt, "i)(download|wi-?fi|wlan|scaric|t[eé]l[eé]charg|herunterlad|heruntergelad|descarg|baixad|baixar|ダウンロード|다운로드|下載)")
    return (hasSize && hasDownload) ? true : false
}

Error_CheckGameDataUpdateModals(pBitmap := 0) {
    global session, gameDataUpdateInProgress, interceptProc, g_suppressDownloadPromptModal
    static lastModalOcrTick := 0
    static lastNegModalSig := ""

    if (gameDataUpdateInProgress || !IsFunc("DownloadUpdate_IsLight") || !IsFunc("DownloadUpdate_IsCyan"))
        return false

    ownedBitmap := false
    if (!pBitmap) {
        if (!IsObject(session))
            return false
        pBitmap := from_window(getMuMuHwnd(session.get("winTitle")))
        if (!pBitmap)
            return false
        ownedBitmap := true
    }

    yBias := MuMuBias()
    isCenteredOk := Error_IsCenteredOkModalLayout(pBitmap, yBias)
    isTwoBtnModal := !isCenteredOk && !interceptProc && !g_suppressDownloadPromptModal && Error_IsTwoButtonModalLayout(pBitmap, yBias)
    if (!isCenteredOk && !isTwoBtnModal) {
        lastNegModalSig := ""
        if (ownedBitmap)
            Gdip_DisposeImage(pBitmap)
        return false
    }

    sig := Error_RegionPixelSignature(pBitmap, 15, 200 + yBias, 253, 140)
    if (sig != "" && sig = lastNegModalSig) {
        if (ownedBitmap)
            Gdip_DisposeImage(pBitmap)
        return false
    }
    if (sig = "" && lastModalOcrTick && (A_TickCount - lastModalOcrTick) < 3000) {
        if (ownedBitmap)
            Gdip_DisposeImage(pBitmap)
        return false
    }
    if (lastModalOcrTick && (A_TickCount - lastModalOcrTick) < 500) {
        if (ownedBitmap)
            Gdip_DisposeImage(pBitmap)
        return false
    }
    lastModalOcrTick := A_TickCount

    txt := Error_ReadModalBodyText(pBitmap)
    if (ownedBitmap)
        Gdip_DisposeImage(pBitmap)

    if (isCenteredOk && Error_IsGameDataUpdateText(txt)) {
        lastNegModalSig := ""
        procError_GameDataUpdate()
        lastModalOcrTick := A_TickCount
        return true
    }
    if (isTwoBtnModal && Error_IsDownloadDataPromptText(txt)) {
        lastNegModalSig := ""
        procError_DownloadDataUpdate()
        lastModalOcrTick := A_TickCount
        return true
    }
    lastNegModalSig := sig
    return false
}

Error_RecoverAfterGameDataUpdate(reason) {
    global session

    if (IsFunc("CardDetection_HasPendingGodPack") && Func("CardDetection_HasPendingGodPack").Call()) {
        if (fnFlush := Func("CardDetection_FlushPendingGodPack"))
            fnFlush.Call()
        return
    }
    if (IsObject(session) && !session.get("keepAccount") && session.get("injectMethod") && session.get("loadedAccount") && session.get("friended")) {
        IniWrite, 1, % session.get("scriptIniFile"), UserSettings, DeadCheck
        if (fn := Func("SetFriendCleanupPending"))
            fn.Call(reason)
    }
    if (fn := Func("PersistStopAfterRunIfNeeded"))
        fn.Call()
    if (fn := Func("CleanupBeforeExit"))
        fn.Call()
    SafeReload(reason)
}

procError_GameDataUpdate() {
    global session, interceptProc, gameDataUpdateInProgress

    gameDataUpdateInProgress := true
    interceptProc := true
    LogWarn("Game data update restart popup detected; clicking OK and waiting for download...")
    CreateStatusMessage("Game data update detected. Restarting...",,,, false)

    Loop, 3 {
        adbClick_wbb(143, 367)
        Sleep, 1500
        pCheck := IsObject(session) ? from_window(getMuMuHwnd(session.get("winTitle"))) : 0
        if (pCheck) {
            stillModal := Error_IsCenteredOkModalLayout(pCheck, MuMuBias())
            Gdip_DisposeImage(pCheck)
            if (!stillModal)
                break
        }
    }

    waitStart := A_TickCount
    welcomeSince := 0
    dlFn := Func("DownloadUpdate")
    Loop {
        if (dlFn && dlFn.Call(true, 10, false))
            break
        if (FindOrLoseImage("Common_ActivatedHomeInMainMenu", 0, 0, , true) || FindOrLoseImage("Common_ActivatedSocialInMainMenu", 0, 0, , true))
            break
        if (FindOrLoseImage("Boot_Welcome", 0, 0, , true) || FindOrLoseImage("Boot_Welcome2", 0, 0, , true)) {
            if (welcomeSince = 0)
                welcomeSince := A_TickCount
            else if ((A_TickCount - welcomeSince) >= 2000) {
                adbClick_wbb(140, 420)
                welcomeSince := A_TickCount
            }
        } else {
            welcomeSince := 0
        }
        if ((A_TickCount - waitStart) >= 45000)
            break
        Sleep, 1000
    }

    interceptProc := false
    gameDataUpdateInProgress := false
    Error_RecoverAfterGameDataUpdate("Game data update completed")
}

procError_DownloadDataUpdate() {
    global interceptProc, gameDataUpdateInProgress

    priorIntercept := interceptProc
    gameDataUpdateInProgress := true
    interceptProc := true
    LogWarn("Mid-run game data download prompt detected; starting download...")
    CreateStatusMessage("Downloading game data update...",,,, false)
    dlFn := Func("DownloadUpdate")
    dlOk := dlFn ? dlFn.Call(true, 10, false) : false
    interceptProc := priorIntercept
    gameDataUpdateInProgress := false
    if (!dlOk) {
        LogWarn("Mid-run game data download prompt handler did not complete download; skipping reload")
        return
    }
    Error_RecoverAfterGameDataUpdate("Game data download completed")
}
