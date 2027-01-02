;===============================================================================
; Database.ahk - Database and Logging Functions
;===============================================================================
; This file contains functions for database operations and data persistence.
; These functions handle:
;   - Trade database logging (CSV format)
;   - JSON index updates
;   - Database searching and statistics
;   - Device account extraction from XML
;   - Shinedust tracking
;   - Screenshot cropping and saving
;   - General JSON file operations
;
; Dependencies: Logging.ahk (for LogToFile), Gdip_All.ahk (for image operations)
; Used by: Card detection, trading, account management
;===============================================================================

;-------------------------------------------------------------------------------
; GetDeviceAccountFromXML - Extract device account ID from XML
;-------------------------------------------------------------------------------
global DeviceAccountCache := ""

DeviceAccountCache_Invalidate() {
    global DeviceAccountCache
    DeviceAccountCache := ""
}

GetDeviceAccountFromXML() {
    prof := Prof_Scope(A_ThisFunc)
    global session, DeviceAccountCache

    deviceAccount := ""

    if (session.get("loadDir") && session.get("accountFileName")) {
        xmlPath := session.get("loadDir") . "\" . session.get("accountFileName")
        deviceAccount := AccountMetadata_GetDeviceAccountFromFile(xmlPath)
        if (deviceAccount != "")
            return deviceAccount

        targetClean := RegExReplace(session.get("accountFileName"), "^\d+P_", "")
        targetClean := RegExReplace(targetClean, "_\d+(\([^)]+\))?\.xml$", "")
        matchedDeviceAccount := ""
        matchCount := 0

        Loop, Files, % session.get("loadDir") . "\*.xml"
        {
            currentClean := RegExReplace(A_LoopFileName, "^\d+P_", "")
            currentClean := RegExReplace(currentClean, "_\d+(\([^)]+\))?\.xml$", "")

            if (currentClean = targetClean) {
                matchCount++
                fallbackPath := session.get("loadDir") . "\" . A_LoopFileName
                fallbackDeviceAccount := AccountMetadata_GetDeviceAccountFromFile(fallbackPath)
                if (fallbackDeviceAccount != "")
                    matchedDeviceAccount := fallbackDeviceAccount
            }
        }

        if (matchCount = 1 && matchedDeviceAccount != "")
            return matchedDeviceAccount
        if (matchCount > 1)
            LogWarn("Ambiguous XML match for " . session.get("accountFileName") . " in " . session.get("loadDir") . "; falling back to current device XML.")
    }

    if (DeviceAccountCache != "")
        return DeviceAccountCache

    tempDir := A_ScriptDir . "\temp"
    if !FileExist(tempDir)
        FileCreateDir, %tempDir%

    tempPath := tempDir . "\current_device_" . session.get("scriptName") . ".xml"

    adbWriteRaw("cp -f /data/data/jp.pokemon.pokemontcgp/shared_prefs/deviceAccount:.xml /sdcard/deviceAccount.xml")
    Sleep, 500

    RunWait, % session.get("adbPath") . " -s " . AdbAddress() . " pull /sdcard/deviceAccount.xml """ . tempPath . """",, Hide

    Sleep, 500

    if (FileExist(tempPath)) {
        FileRead, xmlContent, %tempPath%

        if (RegExMatch(xmlContent, "i)<string name=""deviceAccount"">([^<]+)</string>", match)) {
            deviceAccount := match1
        }
        FileDelete, %tempPath%

        adbWriteRaw("rm -f /sdcard/deviceAccount.xml")
    }

    DeviceAccountCache := deviceAccount
    return deviceAccount
}

;-------------------------------------------------------------------------------
; LogToTradesDatabase - Compatibility no-op
;-------------------------------------------------------------------------------
LogToTradesDatabase(deviceAccount, cardTypes, cardCounts, screenShotFileName := "", shinedustValue := "") {
    prof := Prof_Scope(A_ThisFunc)
    return true
}

;-------------------------------------------------------------------------------
; LogToCardDatabase - Log cards to CSV database
;-------------------------------------------------------------------------------
CardDatabase_HelperPath() {
    return getScriptBaseFolder() . "\Helper\carddb.exe"
}

CloseCardDatabase(deviceAccount := "") {
    return true
}

LogToCardDatabase(result) {
    prof := Prof_Scope(A_ThisFunc)
    deviceAccount := GetDeviceAccountFromXML()
    if (deviceAccount = "")
        return false

    timestamp := A_Now
    FormatTime, timestamp, %timestamp%, yyyy-MM-dd HH:mm:ss

    helperPath := CardDatabase_HelperPath()
    if (!FileExist(helperPath))
        return false

    root := getScriptBaseFolder()

    if (IsObject(result.pulls) && result.pulls.Length() > 1) {
        success := true
        for _, pull in result.pulls {
            if (!LogSinglePullToCardDatabase(helperPath, root, deviceAccount, timestamp, pull.pack, pull.cards))
                success := false
        }
        return success
    }

    return LogSinglePullToCardDatabase(helperPath, root, deviceAccount, timestamp, result.pack, result.cards)
}

LogSinglePullToCardDatabase(helperPath, root, deviceAccount, timestamp, pack, cards) {
    prof := Prof_Scope(A_ThisFunc)
    cardStr := ""

    if (IsObject(cards)) {
        for _, card in cards {
            if (cardStr != "")
                cardStr .= "|"
            cardStr .= card
        }
    }

    if (cardStr = "")
        return false

    command := """" . helperPath . """ --root """ . root . """ append-pull --device-account """ . deviceAccount . """ --timestamp """ . timestamp . """ --pack """ . pack . """ --cards """ . cardStr . """"

    ; The full command, including the installation path, counts toward the
    ; Windows command-line limit. Leave some headroom below its maximum.
    if (StrLen(command) > 30000) {
        cardsFile := A_Temp . "\ptcgpb_cards_" . DllCall("GetCurrentProcessId") . "_" . A_TickCount . ".txt"
        FileDelete, %cardsFile%
        FileAppend, %cardStr%, %cardsFile%, UTF-8-RAW
        if (ErrorLevel)
            return false

        RunWait, % """" . helperPath . """ --root """ . root . """ append-pull --device-account """ . deviceAccount . """ --timestamp """ . timestamp . """ --pack """ . pack . """ --cards-file """ . cardsFile . """",, Hide
        helperExitCode := ErrorLevel
        FileDelete, %cardsFile%
        return !helperExitCode
    }

    RunWait, %command%,, Hide
    return !ErrorLevel
}

EnsureDirExists(dir) {
    if (InStr(FileExist(dir), "D"))
        return true

    SplitPath, dir,, parent
    if (parent && !InStr(FileExist(parent), "D")) {
        if (!EnsureDirExists(parent))
            return false
    }

    FileCreateDir, %dir%
    return InStr(FileExist(dir), "D")
}

;-------------------------------------------------------------------------------
; UpdateTradesJSON - Compatibility no-op
;-------------------------------------------------------------------------------
UpdateTradesJSON(deviceAccount, cardTypes, cardCounts, timestamp, screenShotFileName := "", shinedustValue := "") {
    return true
}

;-------------------------------------------------------------------------------
; SearchTradesDatabase - Search the trades database with filters
;-------------------------------------------------------------------------------
SearchTradesDatabase(searchPackType := "", searchCardType := "") {
    return []
}

;-------------------------------------------------------------------------------
; GetTradesDatabaseStats - Get statistics from trades database
;-------------------------------------------------------------------------------
GetTradesDatabaseStats() {
    return ""
}

;-------------------------------------------------------------------------------
; SaveCroppedImage - Crop and save a portion of an image
;-------------------------------------------------------------------------------
SaveCroppedImage(sourceFile, destFile, x, y, w, h) {
    prof := Prof_Scope(A_ThisFunc)
    if (!FileExist(sourceFile)) {
        LogWarn("SaveCroppedImage: Source file not found: " . sourceFile, "OCR.txt")
        return false
    }

    pBitmap := Gdip_CreateBitmapFromFile(sourceFile)

    if (!pBitmap || pBitmap <= 0) {
        LogWarn("SaveCroppedImage: Failed to load bitmap from: " . sourceFile, "OCR.txt")
        return false
    }

    Gdip_GetImageDimensions(pBitmap, imageWidth, imageHeight)

    if (x < 0 || y < 0 || x + w > imageWidth || y + h > imageHeight) {
        LogWarn("SaveCroppedImage: Invalid crop coordinates - Image: " . imageWidth . "x" . imageHeight . ", Crop: " . x . "," . y . "," . w . "," . h, "OCR.txt")
        Gdip_DisposeImage(pBitmap)
        return false
    }

    pCroppedBitmap := Gdip_CloneBitmapArea(pBitmap, x, y, w, h)

    if (!pCroppedBitmap || pCroppedBitmap <= 0) {
        LogWarn("SaveCroppedImage: Failed to crop bitmap", "OCR.txt")
        Gdip_DisposeImage(pBitmap)
        return false
    }

    saveResult := Gdip_SaveBitmapToFile(pCroppedBitmap, destFile)

    if (saveResult != 0) {
        LogWarn("SaveCroppedImage: Failed to save cropped image to: " . destFile . " (Error: " . saveResult . ")", "OCR.txt")
    }

    Gdip_DisposeImage(pCroppedBitmap)
    Gdip_DisposeImage(pBitmap)

    return (saveResult = 0)
}

;-------------------------------------------------------------------------------
; LogShinedustToDatabase - Persist shinedust to account metadata
;-------------------------------------------------------------------------------
LogShinedustToDatabase(shinedustValue) {
    prof := Prof_Scope(A_ThisFunc)
    global session

    shinedustValueClean := Trim(StrReplace(shinedustValue, ",", ""))

    if (!RegExMatch(shinedustValueClean, "^\d+$") || (shinedustValueClean + 0) < 9 || (shinedustValueClean + 0) > 9999999) {
        CreateStatusMessage("Invalid shinedust value: " . shinedustValue . " - not logging")
        Sleep, 2000
        return
    }

    deviceAccount := GetDeviceAccountFromXML()
    if (deviceAccount != "")
        AccountMetadata_SetShinedust(deviceAccount, shinedustValueClean, session.get("scriptName"), session.get("accountFileName"))
}

AddShinedustToDatabase(shinedustValue) {
    prof := Prof_Scope(A_ThisFunc)
    global session

    shinedustValueClean := StrReplace(shinedustValue, ",", "")
    shinedustValueClean := Trim(shinedustValueClean)
    if (!RegExMatch(shinedustValueClean, "^-?\d+$"))
        return false

    shinedustDelta := shinedustValueClean + 0
    if (shinedustDelta < 0)
        return false

    deviceAccount := GetDeviceAccountFromXML()
    if (deviceAccount = "")
        return false

    instance := session.get("scriptName")
    fileName := session.get("accountFileName")
    hFileLock := AccountMetadata_AcquireAccountFileLock(deviceAccount)
    if (!hFileLock)
        return false

    saved := false
    try {
        account := AccountMetadata_ReadAccountUnlocked(deviceAccount, instance, fileName)
        account["deviceAccount"] := deviceAccount
        if (instance != "")
            account["instance"] := instance
        if (fileName != "") {
            account["fileName"] := fileName
            if (account["packCount"] = "")
                account["packCount"] := AccountMetadata_ExtractPackCount(fileName)
        }

        shinedust := AccountMetadata_NormalizeShinedust(account["shinedust"])
        currentValue := shinedust["value"] + 0
        if (currentValue < 0)
            return false

        shinedust["value"] := currentValue + shinedustDelta
        shinedust["lastUpdatedAt"] := AccountMetadata_Now()
        account["shinedust"] := shinedust

        saved := AccountMetadata_WriteAccountUnlocked(deviceAccount, account)
    } finally {
        AccountMetadata_ReleaseAccountFileLock(hFileLock)
    }
    return saved
}

;-------------------------------------------------------------------------------
; UpdateShinedustJSON - Compatibility no-op
;-------------------------------------------------------------------------------
UpdateShinedustJSON(deviceAccount, shinedustValue, timestamp, cleanFilename) {
    return true
}

SendMetadataToPTCGPB(valueToSend) {
    global session

    Random, randNum, 10000, 99999
    msgID := A_Now . "_" . A_TickCount . "_" . randNum

    payload := msgID . "|" . session.get("scriptName") . "|" . valueToSend

    VarSetCapacity(CopyDataStruct, 3*A_PtrSize, 0)
    SizeInBytes := (StrLen(payload) + 1) * (A_IsUnicode ? 2 : 1)
    NumPut(SizeInBytes, CopyDataStruct, A_PtrSize)
    NumPut(&payload, CopyDataStruct, 2*A_PtrSize)

    prevDHW := A_DetectHiddenWindows
    prevTMM := A_TitleMatchMode
    DetectHiddenWindows, On
    SetTitleMatchMode, 1
    targetWin := getScriptBaseFolder() . "\PTCGPB.ahk ahk_class AutoHotkey"
    SendMessage, 0x4A, 0, &CopyDataStruct,, %targetWin%
    response := ErrorLevel
    SetTitleMatchMode, %prevTMM%
    DetectHiddenWindows, %prevDHW%

    if (response == "FAIL") {
        return 0
    }

    return response
}
