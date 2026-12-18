global errorImageList := ["Common_Error"
    , "Common_Error_Cache"
    , "Common_Error_NoResponse"
    , "Common_Error_NoResponseDark"
    , "Common_Error_NoBackground_1Button"
    , "Common_Error_3ButtonError_Nodata"
    , "Common_PopupXButtonInMain"] ; keep last: real errors win, the X only gates the News OCR
global errorFuncList := {}
global interceptProc := false
global g_lastErrorPopupTick := 0
global g_lastErrorPopupName := ""

errorFuncList["Common_Error"] := Func("procError_Common")
errorFuncList["Common_Error_Cache"] := Func("procError_Cache")
errorFuncList["Common_Error_NoResponse"] := Func("procError_NoResponse")
errorFuncList["Common_Error_NoResponseDark"] := Func("procError_NoResponseDark")
errorFuncList["Common_Error_NoBackground_1Button"] := Func("procError_Common")
errorFuncList["Common_Error_3ButtonError_Nodata"] := Func("procError_NoSaveData")
errorFuncList["Common_PopupXButtonInMain"] := Func("procError_NewsPopup")

ErrorCheckInScreen(pBitmap, searchVariation := 20){
    global needlesDict, errorImageList, errorFuncList, interceptProc, g_lastErrorPopupTick, g_lastErrorPopupName
    static lastCheckTick := 0

    if (interceptProc)
        return

    now := A_TickCount
    if (lastCheckTick && (now - lastCheckTick) < 500)
        return
    lastCheckTick := now

    imagePath := A_ScriptDir . "\Needles\"
    For key, value in errorImageList {
        needleObj := needlesDict.Get(value)

        Path := imagePath . needleObj.imageName . ".png"
        pNeedle := GetNeedle(Path)
        yBias := MuMuBias()
        vRet := ImageSearchClient(pNeedle, needleObj.coords.startX, needleObj.coords.startY
            , needleObj.coords.endX, needleObj.coords.endY, searchVariation, vPosXY, yBias)
        if (vRet = 1) {
            if (value != "Common_PopupXButtonInMain") {
                g_lastErrorPopupTick := A_TickCount
                g_lastErrorPopupName := value
                LogThrottled("warn", "errorPopup_" . value, "Game error popup detected | popup=" . value)
            }
            errorFuncList[value].Call()
            break
        }
    }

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

; News popup (can appear on top of any screen). The bottom X needle is shared with
; other popups, so it only gates an OCR of the popup title; the X is tapped only
; when the title reads News in one of the game languages.
procError_NewsPopup(){
    static lastOcrTick := 0

    if (lastOcrTick && (A_TickCount - lastOcrTick) < 3000)
        return
    lastOcrTick := A_TickCount

    if (!IsNewsPopupTitle())
        return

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

; OCR the popup title band (device coords 540x960) and match it against the News
; title in every game language.
IsNewsPopupTitle(){
    global session
    ocrFn := Func("RapidOcr_Run"), tagFn := Func("RapidOcr_TagFromClientLang"), shotFn := Func("adbTakeScreenshot")
    if (!ocrFn || !tagFn || !shotFn)
        return false

    shotFile := A_Temp . "\newspopup_" . session.get("scriptName") . ".png"
    shotFn.Call(shotFile)
    if (!FileExist(shotFile))
        return false
    words := ocrFn.Call(shotFile, tagFn.Call(), 120, 45, 300, 55)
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
