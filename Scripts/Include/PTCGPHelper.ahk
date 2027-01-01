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
        FileDelete, %localPath%
        LogWarn("Downloaded ptcgpb helper is unexpectedly small: " . helperSize . " bytes")
        return false
    }
    pushed := PtcgpbHelper_PushAndVerify(localPath, sdcardTmpPath, remoteTmpPath, remotePath, minHelperSize)
    FileDelete, %localPath%
    if (!pushed)
        return false

    LogInfo("ptcgpb helper installed via Windows download and adb push")
    session.set("ptcgpbHelperVerified", true)
    return true
}

PtcgpbHelper_PushAndVerify(localPath, sdcardTmpPath, remoteTmpPath, remotePath, minHelperSize) {
    global session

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

;-------------------------------------------------------------------------------
; GetPtcgpbPresentsInfo - Queries the in-memory present inbox as JSON via
; `/data/ptcgp/ptcgpb --present --json`, returning item kinds, IDs, amounts,
; server-page and snapshot metadata.
; Returns {ok: bool, presents: [...], items: [{kind, id, amount}, ...], partial: bool, snapshots: N}.
;-------------------------------------------------------------------------------
GetPtcgpbPresentsInfo(maxAttempts := 6, retryDelayMs := 250) {
    prof := Prof_Scope(A_ThisFunc)

    res := {ok: false, presents: [], items: [], partial: false, snapshots: 0}
    if (!EnsurePTCGPBHelperInstalled()) {
        LogWarn("GetPtcgpbPresentsInfo skipped because the ptcgpb helper could not be installed")
        return res
    }

    presentsPath := "/data/ptcgp/presents.rc"
    succeeded := false
    content := ""
    Loop, %maxAttempts% {
        cmd := "rm -f " . presentsPath . " && /data/ptcgp/ptcgpb --present --json --out " . presentsPath . " 2>&1; rc=$?; echo ""__PTCGPB_RC=${rc}__""; [ $rc -eq 0 ] && cat " . presentsPath . " 2>/dev/null; rm -f " . presentsPath . "; echo ""__PTCGPB_END__"""
        rawOut := StrReplace(adbWriteRaw(cmd, true, 15000), "`r")
        preRc := rawOut
        cmdOk := false
        eofOk := false
        bodyOut := ""
        if (RegExMatch(rawOut, "s)^(.*)__PTCGPB_RC=(\d+)__\n?(.*)\n?__PTCGPB_END__\s*$", m)) {
            preRc := Trim(m1, "`n`t ")
            cmdOk := ((m2 + 0) = 0)
            bodyOut := Trim(m3, "`n`t ")
            eofOk := true
        }
        if (eofOk && cmdOk) {
            content := bodyOut
            succeeded := true
            break
        }
        if (!eofOk)
            LogWarn("GetPtcgpbPresentsInfo attempt " . A_Index . "/" . maxAttempts . " truncated or timed out (missing __PTCGPB_END__)", "ADB.txt")
        else
            LogDebug("GetPtcgpbPresentsInfo attempt " . A_Index . "/" . maxAttempts . " failed: " . preRc, "ADB.txt")
        if (A_Index < maxAttempts)
            Sleep, %retryDelayMs%
    }

    if (!succeeded) {
        adbWriteRaw("rm -f " . presentsPath)
        return res
    }

    if (!InStr(content, """presents""")) {
        LogDebug("GetPtcgpbPresentsInfo: invalid or empty JSON output", "ADB.txt")
        return res
    }

    presents := []
    if (RegExMatch(content, """presents""\s*:\s*\[([^\]]*)\]", arrMatch)) {
        pos := 1
        while (p := RegExMatch(arrMatch1, """([^""]*)""", itemMatch, pos)) {
            presents.Push(itemMatch1)
            pos := p + StrLen(itemMatch)
        }
    }

    items := []
    if (RegExMatch(content, """items""\s*:\s*\[([^\]]*)\]", itemsArrMatch)) {
        pos := 1
        while (p := RegExMatch(itemsArrMatch1, "\{([^\}]*)\}", objMatch, pos)) {
            body := objMatch1
            k := "", idVal := "", amtVal := 0, emptyVal := false
            if (RegExMatch(body, """kind""\s*:\s*""([^""]*)""", km))
                k := km1
            if (RegExMatch(body, """id""\s*:\s*""([^""]*)""", im))
                idVal := im1
            if (RegExMatch(body, """amount""\s*:\s*(-?\d+)", am))
                amtVal := am1 + 0
            if (RegExMatch(body, """empty""\s*:\s*true") > 0)
                emptyVal := true
            items.Push({kind: k, id: idVal, amount: amtVal, empty: emptyVal})
            pos := p + StrLen(objMatch)
        }
    } else {
        for _, k in presents
            items.Push({kind: k, id: "", amount: 1, empty: false})
    }

    partial := (RegExMatch(content, """partial""\s*:\s*true") > 0)
    snapshots := 1
    if (RegExMatch(content, """snapshots""\s*:\s*(\d+)", snapMatch))
        snapshots := snapMatch1 + 0

    itemCsv := ""
    for _, it in items {
        lbl := it.kind
        if (it.id != "")
            lbl .= "(" . it.id . (it.amount > 1 ? "x" . it.amount : "") . ")"
        else if (it.amount > 1)
            lbl .= "(x" . it.amount . ")"
        if (it.empty)
            lbl .= "[empty]"
        itemCsv .= (itemCsv = "" ? "" : ", ") . lbl
    }

    res.ok := true
    res.presents := presents
    res.items := items
    res.partial := partial
    res.snapshots := snapshots
    LogDebug("GetPtcgpbPresentsInfo ok | count=" . presents.Length() . " | partial=" . (partial ? 1 : 0) . " | snapshots=" . snapshots . " | items=" . (itemCsv != "" ? itemCsv : "(none)"), "ADB.txt")
    return res
}

Ptcgpb_IsDailyMissionGroup(gid) {
    return (RegExMatch(gid, "i)_[A-Z]*DAILY_") > 0)
}

;-------------------------------------------------------------------------------
; GetPtcgpbMissionClaims - Queries currently claimable missions and group
; milestones (plus per-group completion counts, incomplete IDs and step progress
; with --status) from running game memory via `/data/ptcgp/ptcgpb mission --exact --groups --status`.
; Returns {ok, byGroup, groupStatus, incompleteByGroup, progressById, stepsByGroup, totalCount, hasStatus, groupCount, fetchedAt, hasDailyGroup, isCompleteSnapshot}.
;-------------------------------------------------------------------------------
GetPtcgpbMissionClaims(maxAttempts := 3) {
    prof := Prof_Scope(A_ThisFunc)

    res := {ok: false, byGroup: {}, groupStatus: {}, incompleteByGroup: {}, progressById: {}, stepsByGroup: {}, totalCount: 0, hasStatus: false, groupCount: 0, fetchedAt: 0, hasDailyGroup: false, isCompleteSnapshot: false}
    if (!EnsurePTCGPBHelperInstalled()) {
        LogWarn("GetPtcgpbMissionClaims skipped because the ptcgpb helper could not be installed")
        return res
    }

    missionsPath := "/data/ptcgp/missions.rc"
    succeeded := false
    useStatus := true
    noCacheSupported := true
    lastFailTransient := false
    byGroup := {}
    groupStatus := {}
    incompleteByGroup := {}
    progressById := {}
    stepsByGroup := {}
    hasStatus := false
    totalCount := 0
    groupCount := 0
    fetchedAt := 0
    hasDailyGroup := false
    isCompleteSnapshot := false
    groupList := ""
    Loop, %maxAttempts% {
        cmdOk := false
        eofOk := false
        tryNoCache := (noCacheSupported && A_Index = maxAttempts && maxAttempts >= 2 && lastFailTransient)
        flags := (useStatus ? "--exact --groups --status" : "--exact --groups") . (tryNoCache ? " --no-cache" : "")
        cmd := "rm -f " . missionsPath . " && /data/ptcgp/ptcgpb mission " . flags . " --out " . missionsPath . " 2>&1; rc=$?; echo ""__PTCGPB_RC=${rc}__""; [ $rc -eq 0 ] && cat " . missionsPath . " 2>/dev/null; rm -f " . missionsPath . "; echo ""__PTCGPB_END__"""
        rawOut := StrReplace(adbWriteRaw(cmd, true, 20000), "`r")
        preRc := rawOut
        content := ""
        if (RegExMatch(rawOut, "s)^(.*)__PTCGPB_RC=(\d+)__\n?(.*)\n?__PTCGPB_END__\s*$", m)) {
            preRc := Trim(m1, "`n`t ")
            cmdOk := ((m2 + 0) = 0)
            content := m3
            eofOk := true
        }

        if (!cmdOk && tryNoCache && InStr(preRc, "unknown flag")) {
            noCacheSupported := false
            tryNoCache := false
            flags := useStatus ? "--exact --groups --status" : "--exact --groups"
            cmd := "rm -f " . missionsPath . " && /data/ptcgp/ptcgpb mission " . flags . " --out " . missionsPath . " 2>&1; rc=$?; echo ""__PTCGPB_RC=${rc}__""; [ $rc -eq 0 ] && cat " . missionsPath . " 2>/dev/null; rm -f " . missionsPath . "; echo ""__PTCGPB_END__"""
            rawOut := StrReplace(adbWriteRaw(cmd, true, 20000), "`r")
            preRc := rawOut
            content := ""
            eofOk := false
            cmdOk := false
            if (RegExMatch(rawOut, "s)^(.*)__PTCGPB_RC=(\d+)__\n?(.*)\n?__PTCGPB_END__\s*$", m)) {
                preRc := Trim(m1, "`n`t ")
                cmdOk := ((m2 + 0) = 0)
                content := m3
                eofOk := true
            }
        }

        if (!cmdOk && useStatus && InStr(preRc, "unknown flag")) {
            useStatus := false
            flags := "--exact --groups" . (tryNoCache ? " --no-cache" : "")
            cmd := "rm -f " . missionsPath . " && /data/ptcgp/ptcgpb mission " . flags . " --out " . missionsPath . " 2>&1; rc=$?; echo ""__PTCGPB_RC=${rc}__""; [ $rc -eq 0 ] && cat " . missionsPath . " 2>/dev/null; rm -f " . missionsPath . "; echo ""__PTCGPB_END__"""
            rawOut := StrReplace(adbWriteRaw(cmd, true, 20000), "`r")
            preRc := rawOut
            content := ""
            eofOk := false
            cmdOk := false
            if (RegExMatch(rawOut, "s)^(.*)__PTCGPB_RC=(\d+)__\n?(.*)\n?__PTCGPB_END__\s*$", m)) {
                preRc := Trim(m1, "`n`t ")
                cmdOk := ((m2 + 0) = 0)
                content := m3
                eofOk := true
            }
        }

        if (!eofOk) {
            lastFailTransient := true
            LogWarn("GetPtcgpbMissionClaims attempt " . A_Index . "/" . maxAttempts . " truncated or timed out (missing __PTCGPB_END__)", "ADB.txt")
            if (A_Index < maxAttempts)
                Sleep, 700
            continue
        }

        if (!cmdOk) {
            if (InStr(preRc, "unknown mode") || InStr(preRc, "unknown flag") || InStr(preRc, "not found")) {
                LogWarn("GetPtcgpbMissionClaims unsupported by on-device helper: " . preRc, "ADB.txt")
                break
            }
            lastFailTransient := true
            LogDebug("GetPtcgpbMissionClaims attempt " . A_Index . "/" . maxAttempts . " failed: " . preRc, "ADB.txt")
            if (A_Index < maxAttempts)
                Sleep, 700
            continue
        }

        fetchedAt := 0
        if (RegExMatch(preRc, "mission list built at (\d+)", mFetch))
            fetchedAt := mFetch1 + 0

        byGroup := {}
        groupStatus := {}
        incompleteByGroup := {}
        progressById := {}
        stepsByGroup := {}
        hasStatus := false
        totalCount := 0
        groupCount := 0
        hasDailyGroup := false
        anchorCount := 0
        groupList := ""
        for _, line in StrSplit(content, "`n") {
            line := Trim(line, " `t")
            if (line = "")
                continue
            if (SubStr(line, 1, 6) = "GROUP|") {
                parts := StrSplit(line, "|")
                if (parts.Length() >= 5 && parts[2] != "") {
                    gid := parts[2]
                    if (!groupStatus.HasKey(gid)) {
                        groupCount++
                        if (Ptcgpb_IsDailyMissionGroup(gid))
                            hasDailyGroup := true
                        else if (InStr(gid, "_THEME_") > 0 || InStr(gid, "_ZUKAN_") > 0)
                            anchorCount++
                    }
                    groupStatus[gid] := {claimable: parts[3] + 0, incomplete: parts[4] + 0, completed: parts[5] + 0}
                    hasStatus := true
                }
                continue
            }
            if (SubStr(line, 1, 4) = "INC|") {
                parts := StrSplit(line, "|")
                if (parts.Length() >= 3 && parts[2] != "") {
                    gid := parts[2]
                    arr := []
                    for _, incId in StrSplit(parts[3], ",") {
                        incId := Trim(incId)
                        if (incId != "")
                            arr.Push(incId)
                    }
                    incompleteByGroup[gid] := arr
                    hasStatus := true
                }
                continue
            }
            if (SubStr(line, 1, 5) = "PROG|") {
                parts := StrSplit(line, "|")
                if (parts.Length() >= 5 && parts[3] != "") {
                    curVal := parts[4] + 0
                    tgtVal := parts[5] + 0
                    if (tgtVal > 0) {
                        progressById[parts[3]] := {current: curVal, target: tgtVal}
                        hasStatus := true
                    }
                }
                continue
            }
            if (SubStr(line, 1, 5) = "STEP|") {
                parts := StrSplit(line, "|")
                if (parts.Length() >= 5 && parts[2] != "" && parts[3] != "") {
                    gid := parts[2]
                    if (!stepsByGroup.HasKey(gid))
                        stepsByGroup[gid] := []
                    stepsByGroup[gid].Push({id: parts[3], cleared: parts[4] + 0, needed: parts[5] + 0})
                    hasStatus := true
                }
                continue
            }
            p := InStr(line, "|")
            if (!p)
                continue
            gid := Trim(SubStr(line, 1, p - 1))
            itemId := Trim(SubStr(line, p + 1))
            if (gid = "" || itemId = "")
                continue
            if (!byGroup.HasKey(gid)) {
                byGroup[gid] := []
                groupList .= (groupList = "" ? "" : ", ") . gid
            }
            byGroup[gid].Push(itemId)
            totalCount++
        }

        isCompleteSnapshot := (hasStatus && groupCount >= 10 && hasDailyGroup && anchorCount >= 5)
        if (useStatus && (!hasStatus || groupCount < 5)) {
            lastFailTransient := true
            if (A_Index < maxAttempts) {
                LogDebug("GetPtcgpbMissionClaims attempt " . A_Index . "/" . maxAttempts . " returned incomplete status (groups=" . groupCount . "), retrying", "ADB.txt")
                Sleep, 700
            } else {
                LogWarn("GetPtcgpbMissionClaims returned incomplete status (groups=" . groupCount . ") after " . maxAttempts . " attempt(s); treating as failed", "ADB.txt")
            }
            continue
        }

        succeeded := true
        break
    }

    if (!succeeded) {
        adbWriteRaw("rm -f " . missionsPath)
        return res
    }

    res.ok := true
    res.byGroup := byGroup
    res.groupStatus := groupStatus
    res.incompleteByGroup := incompleteByGroup
    res.progressById := progressById
    res.stepsByGroup := stepsByGroup
    res.hasStatus := hasStatus
    res.totalCount := totalCount
    res.groupCount := groupCount
    res.fetchedAt := fetchedAt
    res.hasDailyGroup := hasDailyGroup
    res.isCompleteSnapshot := isCompleteSnapshot
    LogDebug("GetPtcgpbMissionClaims ok | total=" . totalCount . " | status=" . (hasStatus ? 1 : 0) . " | groupCount=" . groupCount . " | complete=" . (isCompleteSnapshot ? 1 : 0) . " | fetchedAt=" . fetchedAt . " | groups=" . (groupList != "" ? groupList : "(none)"), "ADB.txt")
    return res
}

;-------------------------------------------------------------------------------
; GetPtcgpbBalances - Reads shinedust, shop tickets, pack hourglasses and
; wonder hourglasses in a single fast RAM query via `/data/ptcgp/ptcgpb balances`.
; Returns {ok: bool, shinedust: N, shopTickets: N, packHourglasses: N, wonderHourglasses: N}.
;-------------------------------------------------------------------------------
GetPtcgpbBalances(maxAttempts := 2, maxCacheAgeMs := 0) {
    prof := Prof_Scope(A_ThisFunc)
    global session

    res := {ok: false, shinedust: 0, shopTickets: 0, packHourglasses: 0, wonderHourglasses: 0}
    if (maxCacheAgeMs > 0 && IsObject(session)) {
        cached := session.get("lastBalancesSnapshot")
        if (IsObject(cached) && IsObject(cached.data) && cached.data.ok && (A_TickCount - cached.tick) <= maxCacheAgeMs) {
            LogDebug("GetPtcgpbBalances cache hit | ageMs=" . (A_TickCount - cached.tick) . " | sd=" . cached.data.shinedust . " tickets=" . cached.data.shopTickets . " packHG=" . cached.data.packHourglasses, "ADB.txt")
            return cached.data
        }
    }
    if (!EnsurePTCGPBHelperInstalled()) {
        LogWarn("GetPtcgpbBalances skipped because the ptcgpb helper could not be installed")
        return res
    }

    if (maxAttempts < 1)
        maxAttempts := 1
    cmd := "/data/ptcgp/ptcgpb balances 2>/dev/null; rc=$?; echo ""__PTCGPB_RC=${rc}__""; echo ""__PTCGPB_END__"""
    jsonBody := ""
    succeeded := false
    Loop, %maxAttempts% {
        rawOut := StrReplace(adbWriteRaw(cmd, true, 12000), "`r")
        if (RegExMatch(rawOut, "s)^(.*)__PTCGPB_RC=(\d+)__\n?__PTCGPB_END__\s*$", m) && (m2 + 0) = 0 && InStr(m1, """shinedust""")) {
            jsonBody := Trim(m1, "`n`t ")
            succeeded := true
            break
        }
        LogDebug("GetPtcgpbBalances attempt " . A_Index . "/" . maxAttempts . " unavailable", "ADB.txt")
        if (A_Index < maxAttempts)
            Sleep, 400
    }
    if (!succeeded)
        return res

    if (RegExMatch(jsonBody, """shinedust""\s*:\s*(-?\d+)", mSd))
        res.shinedust := mSd1 + 0
    if (RegExMatch(jsonBody, """shop_tickets""\s*:\s*(-?\d+)", mTk))
        res.shopTickets := mTk1 + 0
    if (RegExMatch(jsonBody, """pack_hourglasses""\s*:\s*(-?\d+)", mPh))
        res.packHourglasses := mPh1 + 0
    if (RegExMatch(jsonBody, """wonder_hourglasses""\s*:\s*(-?\d+)", mWh))
        res.wonderHourglasses := mWh1 + 0

    res.ok := true
    if (IsObject(session))
        session.set("lastBalancesSnapshot", {tick: A_TickCount, data: res})
    LogDebug("GetPtcgpbBalances ok | sd=" . res.shinedust . " tickets=" . res.shopTickets . " packHG=" . res.packHourglasses . " wonderHG=" . res.wonderHourglasses, "ADB.txt")
    return res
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
    proxyEnabled := 0
    proxyServer := ""
    try {
        RegRead, proxyEnabled, HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Internet Settings, ProxyEnable
        RegRead, proxyServer, HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Internet Settings, ProxyServer
    } catch {
        proxyEnabled := 0
        proxyServer := ""
    }

    try {
        whr := ComObjCreate("WinHttp.WinHttpRequest.5.1")
        if (proxyEnabled && proxyServer != "")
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
    } catch e {
        if (FileExist(localPath))
            FileDelete, %localPath%
        LogWarn("ptcgpb helper host download error: " . (IsObject(e) ? e.Message : e))
        return false
    }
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

    if (IsPtcgpbVersionOutdated(versionMatch1, versionMatch2, versionMatch3)) {
        LogInfo("RemoveOldFiles deleting old ptcgpb helper version " . versionMatch1 . "." . versionMatch2 . "." . versionMatch3, "ADB.txt")
        adbWriteRaw("rm -f " . remotePath)
    } else {
        LogTrace("RemoveOldFiles kept ptcgpb helper version " . versionMatch1 . "." . versionMatch2 . "." . versionMatch3, "ADB.txt")
    }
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

;-------------------------------------------------------------------------------
; GetPtcgpbSoloBattleStatus - Reads solo battle clear flags from running game
; memory via `/data/ptcgp/ptcgpb battle-status --lines`.
; Returns {ok, cleared, clearedList, pending, total, clearedCount, tryCounts}.
;-------------------------------------------------------------------------------
PTCGPHelper_ParseSoloBattleStatusLines(output) {
    clearedMap := {}
    clearedList := []
    pendingMap := {}
    tryCounts := {}
    totalCount := 0
    clearedCount := 0

    for _, line in StrSplit(output, "`n") {
        line := Trim(line, " `r`t")
        if (line = "")
            continue
        if (RegExMatch(line, "^CLEAR\|([^|]+)\|(\d+)$", m)) {
            bid := Trim(m1)
            if (bid != "") {
                if (!clearedMap.HasKey(bid)) {
                    clearedMap[bid] := true
                    clearedList.Push(bid)
                    clearedCount++
                    totalCount++
                }
            }
        } else if (RegExMatch(line, "^PENDING\|([^|]+)\|(\d+)$", m)) {
            bid := Trim(m1)
            if (bid != "" && !pendingMap.HasKey(bid) && !clearedMap.HasKey(bid)) {
                pendingMap[bid] := true
                totalCount++
            }
        } else if (RegExMatch(line, "^TRY\|([^|]+)\|([^|]+)\|(-?\d+)$", m)) {
            bid := Trim(m1)
            tid := Trim(m2)
            if (bid != "" && tid != "") {
                if (!tryCounts.HasKey(bid))
                    tryCounts[bid] := {}
                tryCounts[bid][tid] := m3 + 0
            }
        } else if (RegExMatch(line, "^cleared=(.*)$", m)) {
            bid := Trim(m1)
            if (bid != "" && !clearedMap.HasKey(bid)) {
                clearedMap[bid] := true
                clearedList.Push(bid)
            }
        } else if (RegExMatch(line, "^pending=(.*)$", m)) {
            bid := Trim(m1)
            if (bid != "")
                pendingMap[bid] := true
        } else if (RegExMatch(line, "^total=(\d+)$", m)) {
            totalCount := m1 + 0
        } else if (RegExMatch(line, "^cleared_count=(\d+)$", m)) {
            clearedCount := m1 + 0
        }
    }

    if (clearedCount = 0 && clearedList.Length() > 0)
        clearedCount := clearedList.Length()
    return {ok: true, cleared: clearedMap, clearedList: clearedList, pending: pendingMap, total: totalCount, clearedCount: clearedCount, tryCounts: tryCounts}
}

GetPtcgpbSoloBattleStatus(maxAttempts := 3) {
    prof := Prof_Scope(A_ThisFunc)

    res := {ok: false, cleared: {}, clearedList: [], pending: {}, total: 0, clearedCount: 0, tryCounts: {}}
    if (!EnsurePTCGPBHelperInstalled()) {
        LogWarn("GetPtcgpbSoloBattleStatus skipped because the ptcgpb helper could not be installed")
        return res
    }

    parsed := ""
    Loop, %maxAttempts% {
        output := Trim(StrReplace(adbWriteRaw("/data/ptcgp/ptcgpb battle-status --lines 2>&1; echo exit=$?", true, 15000), "`r"), "`n`t ")
        if (!RegExMatch(output, "exit=0$")) {
            LogDebug("GetPtcgpbSoloBattleStatus attempt " . A_Index . "/" . maxAttempts . " failed: " . output, "ADB.txt")
            if (A_Index < maxAttempts)
                Sleep, 400
            continue
        }

        parsed := PTCGPHelper_ParseSoloBattleStatusLines(output)
        if (parsed.total = 0 && parsed.clearedList.Length() = 0) {
            LogDebug("GetPtcgpbSoloBattleStatus attempt " . A_Index . "/" . maxAttempts . " returned empty state", "ADB.txt")
            parsed := ""
            if (A_Index < maxAttempts)
                Sleep, 400
            continue
        }
        break
    }

    if (!IsObject(parsed))
        return res

    LogDebug("GetPtcgpbSoloBattleStatus ok | cleared=" . parsed.clearedCount . "/" . parsed.total, "ADB.txt")
    return parsed
}

;-------------------------------------------------------------------------------
; RunPtcgpbBattleFast - Writes the winning GameRecord payload into
; SoloBattleResumeUserPrefs via `/data/ptcgp/ptcgpb battle`.
;-------------------------------------------------------------------------------
RunPtcgpbBattleFast() {
    prof := Prof_Scope(A_ThisFunc)

    res := {ok: false, output: ""}
    if (!EnsurePTCGPBHelperInstalled()) {
        LogWarn("RunPtcgpbBattleFast skipped because the ptcgpb helper could not be installed")
        return res
    }

    output := Trim(StrReplace(adbWriteRaw("/data/ptcgp/ptcgpb battle 2>&1; echo exit=$?", true, 15000), "`r"), "`n`t ")
    ok := RegExMatch(output, "exit=0$") ? true : false
    LogInfo("RunPtcgpbBattleFast ok=" . (ok ? 1 : 0) . " | out=" . output, "ADB.txt")
    return {ok: ok, output: output}
}

;-------------------------------------------------------------------------------
; RefreshPtcgpbBattleCatalog - Mutex-serialized live extraction + pull of
; Helper\battles_locale.json using `/data/ptcgp/ptcgpb battle-catalog`.
;-------------------------------------------------------------------------------
RefreshPtcgpbBattleCatalog(force := false) {
    global session
    prof := Prof_Scope(A_ThisFunc)

    hMutex := DllCall("CreateMutexW", "Ptr", 0, "Int", 0, "Str", "Local\PTCGPB_BattleCatalogRefresh", "Ptr")
    acquiredMutex := false
    if (hMutex) {
        waitRes := DllCall("WaitForSingleObject", "Ptr", hMutex, "UInt", 35000, "UInt")
        acquiredMutex := (waitRes = 0 || waitRes = 0x80)
        if (!acquiredMutex) {
            DllCall("CloseHandle", "Ptr", hMutex)
            LogWarn("RefreshPtcgpbBattleCatalog mutex wait failed (res=" . waitRes . ")", "ADB.txt")
            return false
        }
    }

    ok := false
    try {
        if (!force) {
            curCat := BattleCatalog_Load(true)
            if (IsObject(curCat) && curCat.ok && !BattleCatalog_NeedsRefresh(curCat)) {
                ok := true
                return true
            }
        } else {
            curCat := BattleCatalog_Load(true)
            if (IsObject(curCat) && curCat.ok && !BattleCatalog_NeedsRefresh(curCat)) {
                FileGetTime, mtime, % BattleCatalog_Path(), M
                if (mtime != "") {
                    diffSec := A_Now
                    EnvSub, diffSec, %mtime%, Seconds
                    if (diffSec >= 0 && diffSec <= 60) {
                        ok := true
                        return true
                    }
                }
            }
        }

        if (!EnsurePTCGPBHelperInstalled()) {
            LogWarn("RefreshPtcgpbBattleCatalog skipped because ptcgpb helper could not be installed")
            return false
        }

        safeScriptName := RegExReplace(session.get("scriptName"), "[^A-Za-z0-9_.-]", "_")
        if (safeScriptName = "")
            safeScriptName := "bot"

        remoteJson := "/data/local/tmp/battles_locale." . safeScriptName . ".json"
        localJson := BattleCatalog_Path()
        localTmp := localJson . "." . safeScriptName . ".tmp"
        if (FileExist(localTmp))
            FileDelete, %localTmp%

        out := Trim(StrReplace(adbWriteRaw("/data/ptcgp/ptcgpb battle-catalog --out " . remoteJson . " --force 2>&1; echo exit=$?", true, 30000), "`r"), "`n`t ")
        isSuccess := (RegExMatch(out, "exit=0$") || RegExMatch(out, """status""\s*:\s*""(updated|up_to_date|kept_existing)"""))
        if (!isSuccess) {
            adbWriteRaw("rm -f " . remoteJson, true, 5000)
            LogWarn("RefreshPtcgpbBattleCatalog extraction failed: " . out, "ADB.txt")
            return false
        }

        adbCommand := """" . session.get("adbPath") . """ -s " . AdbAddress()
        RunWait, % adbCommand . " pull " . remoteJson . " """ . localTmp . """",, Hide UseErrorLevel
        pullExit := ErrorLevel
        adbWriteRaw("rm -f " . remoteJson, true, 5000)

        pulledSize := 0
        if (FileExist(localTmp))
            FileGetSize, pulledSize, %localTmp%
        if (pullExit != 0 || !FileExist(localTmp) || pulledSize <= 200) {
            if (FileExist(localTmp))
                FileDelete, %localTmp%
            LogWarn("RefreshPtcgpbBattleCatalog pull failed (exit=" . pullExit . ", size=" . pulledSize . ")", "ADB.txt")
            return false
        }

        if (!BattleCatalog_ShouldReplaceExisting(localJson, localTmp)) {
            if (FileExist(localTmp))
                FileDelete, %localTmp%
            LogWarn("RefreshPtcgpbBattleCatalog kept existing complete Helper\battles_locale.json because extracted catalog is partial", "ADB.txt")
            return true
        }

        SplitPath, localJson, , helperDir
        if (helperDir != "" && !FileExist(helperDir))
            FileCreateDir, %helperDir%
        moveOk := true
        try {
            FileMove, %localTmp%, %localJson%, 1
        } catch {
            moveOk := false
        }
        if (!moveOk || ErrorLevel) {
            if (FileExist(localTmp))
                FileDelete, %localTmp%
            LogWarn("RefreshPtcgpbBattleCatalog failed moving temp file to " . localJson, "ADB.txt")
            return false
        }

        BattleCatalog_Load(true)
        LogInfo("RefreshPtcgpbBattleCatalog updated Helper\battles_locale.json (" . pulledSize . " bytes)", "ADB.txt")
        ok := true
    } catch e {
        LogWarn("RefreshPtcgpbBattleCatalog exception: " . (IsObject(e) ? e.Message : e), "ADB.txt")
        ok := false
    } finally {
        if (acquiredMutex)
            DllCall("ReleaseMutex", "Ptr", hMutex)
        if (hMutex)
            DllCall("CloseHandle", "Ptr", hMutex)
    }
    return ok
}
