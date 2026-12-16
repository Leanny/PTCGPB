;===============================================================================
; PTCGPHelper.ahk - Android ptcgpb helper install/runtime utilities
;===============================================================================

;-------------------------------------------------------------------------------
; Pack name → Expansion ID for the --pack favourite command. The mapping is
; maintained in Data/packdata.dat together with the rest of the pack data.
;-------------------------------------------------------------------------------
GetExpansionIDForPack(packName) {
    global session

    packInfo := session.get("pokemonPackObj")[packName]
    if (!IsObject(packInfo))
        return ""
    return Trim(packInfo["ExpansionID"])
}

;-------------------------------------------------------------------------------
; Get the X coordinate for a pack in the Points screen (Y=320) based on its
; position within the expansion. The Points screen always shows one pack in
; the centre; a second pack (if any) is to its right; a third (if any) is to
; the left.
;-------------------------------------------------------------------------------
GetPackFavoritePointsX(packName) {
    global session
    if (packName = "Latest")
        return 140

    packInfo := session.get("pokemonPackObj")[packName]
    if (!IsObject(packInfo))
        return 140
    pos := packInfo["PositionInExtension"]
    numOfPacks := packInfo["NumOfPackInSet"]
    ; Position suffix determines left/centre/right within the expansion.
    isLeft := InStr(pos, "-Left")
    isMiddle := InStr(pos, "-Middle")
    isRight := InStr(pos, "-Right")
    if (numOfPacks = 3) {
        if (isLeft)
            return 60
        else if (isMiddle)
            return 140
        else if (isRight)
            return 215
    }
    else if (numOfPacks = 2) {
        if (isLeft)
            return 140
        else if (isRight)
            return 215
    }
    return 140
}

;-------------------------------------------------------------------------------
; Get the X coordinate for a pack in the Home favourites view (Y=203).
; Favourites show packs symmetrically: 3 packs use Left/Center/Right,
; 2 packs use symmetric Left/Right around centre.
;-------------------------------------------------------------------------------
GetPackFavoriteHomeX(packName) {
    global session
    if (packName = "Latest")
        return 140

    packInfo := session.get("pokemonPackObj")[packName]
    if (!IsObject(packInfo))
        return 140
    pos := packInfo["PositionInExtension"]
    numOfPacks := packInfo["NumOfPackInSet"]
    isLeft := InStr(pos, "-Left")
    isMiddle := InStr(pos, "-Middle")
    isRight := InStr(pos, "-Right")
    if (numOfPacks = 3) {
        if (isLeft)
            return 60
        else if (isMiddle)
            return 140
        else if (isRight)
            return 215
    }
    else if (numOfPacks = 2) {
        if (isLeft)
            return 90
        else if (isRight)
            return 190
    }
    return 140
}

;-------------------------------------------------------------------------------
; SetPackFavorite - set the favourite expansion via ptcgpb helper --pack command.
; Must be called while the game is closed. Returns true on success.
;-------------------------------------------------------------------------------
SetPackFavorite(packName) {
    global session

    expansionId := GetExpansionIDForPack(packName)
    if (expansionId = "") {
        LogWarn("SetPackFavorite: unknown pack name '" . packName . "', skipping")
        return false
    }

    if (!EnsurePTCGPBHelperInstalled()) {
        LogWarn("SetPackFavorite: helper not installed, skipping")
        return false
    }

    output := Trim(adbWriteRaw("/data/ptcgp/ptcgpb --pack " . expansionId . " 2>/dev/null", true, 15000), "`r`n`t ")
    LogInfo("SetPackFavorite: pack=" . packName . " expansion=" . expansionId . " result=" . output, "ADB.txt")

    if (InStr(output, "True") || output = "")
        return true
    return (InStr(output, "True"))
}

; Run ptcgpb via a one-off adb shell so the persistent shell is not desynced by nohup.
StartPtcgpbWatchCards(full := false) {
    global session

    adbCommand := """" . session.get("adbPath") . """ -s " . AdbAddress()
    if (full)
        watchArgs := " watch-cards --full --duplicate"
    else
        watchArgs := " watch-cards --duplicate"
    RunWait, % adbCommand . " shell ""nohup /data/ptcgp/ptcgpb" . watchArgs . " >/dev/null 2>&1 </dev/null &""", , Hide UseErrorLevel
    Sleep, 300
    return (ErrorLevel = 0)
}

; True once the watch-cards Helper has written a card result (result.rc).
HelperHasCardResult() {
    prof := Prof_Scope(A_ThisFunc)

    ; Use test -s via the persistent shell so we only consider the result valid
    ; when the file has actual content, without spawning a new adb.exe per poll.
    res := Trim(adbWriteRaw("if [ -s /data/ptcgp/result.rc ]; then echo 1; else echo 0; fi", true, 5000), "`r`n`t ")
    return (res = "1")
}

GetPtcgpbPackCount() {
    prof := Prof_Scope(A_ThisFunc)
    global session

    output := Trim(adbWriteRaw("/data/ptcgp/ptcgpb packcount 2>/dev/null", true, 10000), "`r`n`t ")
    output := StrReplace(output, "`r")
    output := Trim(output, "`n ")
    if !RegExMatch(output, "^-?\d+$") {
        LogDebug("GetPtcgpbPackCount returned non-numeric output: " . output)
        session.set("ptcgpbHelperVerified", false)
        return 0
    }

    LogDebug("GetPtcgpbPackCount result=" . output)
    return output + 0
}

EnsurePTCGPBHelperInstalled() {
    global session

    if (session.get("ptcgpbHelperVerified"))
        return true

    remotePath := "/data/ptcgp/ptcgpb"
    safeScriptName := RegExReplace(session.get("scriptName"), "[^A-Za-z0-9_.-]", "_")
    if (safeScriptName = "")
        safeScriptName := A_ScriptName
    remoteTmpPath := "/data/ptcgp/ptcgpb." . safeScriptName . ".tmp"
    sdcardTmpPath := "/sdcard/ptcgpb-helper." . safeScriptName . ".tmp"
    helperUrl := "https://leanny.github.io/ptcgpb-helper/ptcgpb-helper-android"
    localPath := A_Temp . "\ptcgpb-helper-android." . safeScriptName
    minHelperSize := 2500000
    adbWriteRaw("mkdir -p /data/ptcgp")
    RepairPtcgpbRarityCache()
    remoteSize := Trim(StrReplace(adbWriteRaw("if [ -x " . remotePath . " ]; then wc -c < " . remotePath . "; else echo 0; fi", true), "`r"), "`n`t ")
    remoteSize := RegExReplace(remoteSize, "[^\d]")
    if (remoteSize >= minHelperSize) {
        LogTrace("ptcgpb helper already exists on device size=" . remoteSize, "ADB.txt")
        session.set("ptcgpbHelperVerified", true)
        return true
    }
    if (remoteSize > 0) {
        LogWarn("Removing incomplete ptcgpb helper from device size=" . remoteSize)
        adbWriteRaw("rm -f " . remotePath)
    }

    LogInfo("ptcgpb helper missing on device; downloading on Windows host")
    if (!DownloadPTCGPBHelperToFile(helperUrl, localPath)) {
        LogWarn("Failed to download ptcgpb helper on Windows host")
        return false
    }

    FileGetSize, helperSize, %localPath%
    if (helperSize < minHelperSize) {
        LogWarn("Downloaded ptcgpb helper is unexpectedly small: " . helperSize . " bytes")
        return false
    }
    adbCommand := """" . session.get("adbPath") . """ -s " . AdbAddress()
    LogTrace("Pushing ptcgpb helper to " . sdcardTmpPath, "ADB.txt")
    RunWait, % adbCommand . " push """ . localPath . """ " . sdcardTmpPath,, Hide UseErrorLevel

    if (ErrorLevel) {
        LogWarn("Failed to push ptcgpb helper to device. ErrorLevel=" . ErrorLevel)
        return false
    }

    adbWriteRaw("cp -f " . sdcardTmpPath . " " . remoteTmpPath . " && mv -f " . remoteTmpPath . " " . remotePath . " && chmod 777 " . remotePath . " && rm -f " . sdcardTmpPath)
    remoteSize := Trim(StrReplace(adbWriteRaw("if [ -x " . remotePath . " ]; then wc -c < " . remotePath . "; else echo 0; fi", true), "`r"), "`n`t ")
    remoteSize := RegExReplace(remoteSize, "[^\d]")
    if (remoteSize < minHelperSize) {
        LogWarn("ptcgpb helper install verification failed size=" . remoteSize)
        return false
    }

    LogInfo("ptcgpb helper installed via Windows download and adb push")
    session.set("ptcgpbHelperVerified", true)
    return true
}

RepairPtcgpbRarityCache() {
    cachePath := "/data/ptcgp/.card/cardrarity.json"
    minCacheSize := 1000
    cacheSize := Trim(adbWriteRaw("if [ -f " . cachePath . " ]; then wc -c < " . cachePath . "; else echo missing; fi", true), "`r`n`t ")

    if (cacheSize = "missing") {
        LogTrace("ptcgpb rarity cache does not exist; helper will build it", "ADB.txt")
        return false
    }

    if (!RegExMatch(cacheSize, "^\d+$")) {
        LogWarn("Could not determine ptcgpb rarity cache size: " . cacheSize, "ADB.txt")
        return false
    }

    cacheSize += 0
    if (cacheSize >= minCacheSize) {
        LogTrace("ptcgpb rarity cache is valid size=" . cacheSize, "ADB.txt")
        return false
    }

    LogWarn("Removing incomplete ptcgpb rarity cache size=" . cacheSize)
    adbWriteRaw("rm -f " . cachePath)
    return true
}

; Let the helper recover its card rarity data after a rarity lookup failed.
RecoverPtcgpbCardRarity() {
    if (!EnsurePTCGPBHelperInstalled()) {
        LogWarn("RecoverPtcgpbCardRarity skipped because the ptcgpb helper could not be installed")
        return false
    }

    LogTrace("Running ptcgpb cardrarity", "ADB.txt")
    output := Trim(StrReplace(adbWriteRaw("/data/ptcgp/ptcgpb cardrarity; echo exit=$?", true), "`r"), "`n`t ")
    if (!RegExMatch(output, "exit=0$")) {
        LogWarn("RecoverPtcgpbCardRarity failed to run ptcgpb cardrarity: " . output, "ADB.txt")
        return false
    }

    LogDebug("RecoverPtcgpbCardRarity result=" . output, "ADB.txt")
    return true
}

GetPtcgpbPresents(maxAttempts := 10) {
    prof := Prof_Scope(A_ThisFunc)

    if (!EnsurePTCGPBHelperInstalled()) {
        LogWarn("GetPtcgpbPresents skipped because the ptcgpb helper could not be installed")
        return ""
    }

    presentsPath := "/data/ptcgp/presents.rc"
    succeeded := false
    Loop, %maxAttempts% {
        output := Trim(StrReplace(adbWriteRaw("rm -f " . presentsPath . " && /data/ptcgp/ptcgpb --present; echo exit=$?", true), "`r"), "`n`t ")
        if (RegExMatch(output, "exit=0$")) {
            succeeded := true
            break
        }
        LogDebug("GetPtcgpbPresents attempt " . A_Index . "/" . maxAttempts . " failed: " . output, "ADB.txt")
        Sleep, 500
    }

    if (!succeeded) {
        adbWriteRaw("rm -f " . presentsPath)
        LogWarn("GetPtcgpbPresents failed after " . maxAttempts . " attempts", "ADB.txt")
        return ""
    }

    content := StrReplace(adbWriteRaw("cat " . presentsPath . " 2>/dev/null", true), "`r")
    adbWriteRaw("rm -f " . presentsPath)

    presents := []
    for _, line in StrSplit(content, "`n") {
        line := Trim(line, " `t")
        if (line != "")
            presents.Push(line)
    }
    LogDebug("GetPtcgpbPresents count=" . presents.Length() . " content=" . Trim(content, "`n`t "), "ADB.txt")
    return presents
}

;-------------------------------------------------------------------------------
; GetPtcgpbCardCount - Queries how many copies of cardId the logged-in account
; owns in RAM via `/data/ptcgp/ptcgpb card-count <card_id>`.
; Returns {ok: bool, count: N}.
;-------------------------------------------------------------------------------
GetPtcgpbCardCount(cardId) {
    prof := Prof_Scope(A_ThisFunc)

    res := {ok: false, count: 0}
    cardId := Trim(cardId)
    if (cardId = "" || !RegExMatch(cardId, "^[A-Za-z0-9_]+$"))
        return res

    if (!EnsurePTCGPBHelperInstalled()) {
        LogWarn("GetPtcgpbCardCount skipped because the ptcgpb helper could not be installed")
        return res
    }

    output := Trim(StrReplace(adbWriteRaw("/data/ptcgp/ptcgpb card-count " . cardId . " 2>/dev/null; echo exit=$?", true, 10000), "`r"), "`n`t ")
    if (!RegExMatch(output, "(?:^|\n)(\d+)\s+exit=0$", mCnt)) {
        LogDebug("GetPtcgpbCardCount unavailable for " . cardId . ": " . output, "ADB.txt")
        return res
    }

    res.ok := true
    res.count := mCnt1 + 0
    LogDebug("GetPtcgpbCardCount ok | card=" . cardId . " | count=" . res.count, "ADB.txt")
    return res
}

DownloadPTCGPBHelperToFile(url, localPath) {
    RegRead, proxyEnabled, HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Internet Settings, ProxyEnable
    RegRead, proxyServer, HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Internet Settings, ProxyServer

    whr := ComObjCreate("WinHttp.WinHttpRequest.5.1")
    if (proxyEnabled)
        whr.SetProxy(2, proxyServer)
    whr.SetTimeouts(10000, 10000, 30000, 120000)
    whr.Open("GET", url, false)
    whr.Send()

    if (whr.Status != 200) {
        LogWarn("ptcgpb helper host download returned HTTP status " . whr.Status)
        return false
    }

    if (FileExist(localPath))
        FileDelete, %localPath%

    stream := ComObjCreate("ADODB.Stream")
    stream.Type := 1
    stream.Open()
    stream.Write(whr.ResponseBody)
    stream.SaveToFile(localPath, 2)
    stream.Close()
    return FileExist(localPath)
}

RemoveOldFiles() {
    remotePath := "/data/ptcgp/ptcgpb"
    exists := Trim(StrReplace(adbWriteRaw("if [ -f " . remotePath . " ]; then echo 1; else echo 0; fi", true), "`r"), "`n`t ")
    if (exists != "1") {
        LogTrace("RemoveOldFiles skipped because ptcgpb helper does not exist", "ADB.txt")
        return
    }

    versionOutput := adbWriteRaw(remotePath . " --version", true)
    if (!RegExMatch(versionOutput, "(\d+)\.(\d+)\.(\d+)", versionMatch)) {
        LogWarn("RemoveOldFiles skipped because ptcgpb helper version could not be parsed: " . Trim(versionOutput), "ADB.txt")
        return
    }

    if (IsPtcgpbVersionLessThan(versionMatch1, versionMatch2, versionMatch3, 0, 14, 0)) {
        LogInfo("RemoveOldFiles deleting old ptcgpb helper version " . versionMatch1 . "." . versionMatch2 . "." . versionMatch3, "ADB.txt")
        adbWriteRaw("rm -f " . remotePath)
    } else {
        LogTrace("RemoveOldFiles kept ptcgpb helper version " . versionMatch1 . "." . versionMatch2 . "." . versionMatch3, "ADB.txt")
    }
}

IsPtcgpbVersionLessThan(major, minor, patch, minMajor, minMinor, minPatch) {
    major += 0
    minor += 0
    patch += 0

    if (major != minMajor)
        return major < minMajor
    if (minor != minMinor)
        return minor < minMinor
    return patch < minPatch
}

StartCleanup() {
    if (!EnsurePTCGPBHelperInstalled()) {
        LogWarn("StartCleanup skipped because the ptcgpb helper could not be installed")
        return false
    }

    LogTrace("Running ptcgpb cleanup", "ADB.txt")
    if (!adbWriteRaw("/data/ptcgp/ptcgpb cleanup")) {
        LogWarn("StartCleanup failed to run ptcgpb cleanup", "ADB.txt")
        return false
    }
    if (!adbWriteRaw("/data/ptcgp/ptcgpb specialpack")) {
        LogWarn("StartCleanup failed to run ptcgpb specialpack", "ADB.txt")
        return false
    }
    return true
}
