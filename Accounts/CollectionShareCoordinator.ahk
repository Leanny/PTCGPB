;===============================================================================
; CollectionShareCoordinator.ahk - Daily share task coordinator (Main.ahk only)
;
; Included by Main.ahk after HistoryImport.ahk: it re-exports the Main game
; history, re-imports the configured collection and computes the daily share
; target, writing a task file under Accounts\Cards\share\ (file names are
; described in CollectionShare.ahk).
;===============================================================================

;-------------------------------------------------------------------------------
; ShareTaskPruneOld - delete task and attempt files left by previous days
;-------------------------------------------------------------------------------
ShareTaskPruneOld(day, maxAgeSec := 900) {
    Loop, Files, % ShareTaskDir() . "\*", F
    {
        if (RegExMatch(A_LoopFileName, "^(\d{4}-\d{2}-\d{2})_", m) && m1 < day) {
            if (InStr(A_LoopFileName, "_share-in-progress.json")) {
                age := A_Now
                EnvSub, age, %A_LoopFileTimeModified%, Seconds
                if (age <= maxAgeSec)
                    continue
            }
            FileDelete, % A_LoopFileFullPath
        }
    }
}

ShareTask_JsonEscape(str) {
    if (IsFunc("AccountMetadata_Escape"))
        return Func("AccountMetadata_Escape").Call(str)
    s := StrReplace(str, "\", "\\")
    s := StrReplace(s, """", "\""")
    s := StrReplace(s, "`r", "\r")
    s := StrReplace(s, "`n", "\n")
    s := StrReplace(s, "`t", "\t")
    return s
}

ShareTask_WriteAtomic(path, text) {
    if (IsFunc("AccountMetadata_WriteFileAtomic"))
        return Func("AccountMetadata_WriteFileAtomic").Call(path, text)
    tmpPath := path . ".tmp." . DllCall("GetCurrentProcessId", "UInt") . "." . A_TickCount
    f := FileOpen(tmpPath, "w", "UTF-8-RAW")
    if (!IsObject(f))
        return false
    f.Write(text)
    f.Close()
    FileMove, %tmpPath%, %path%, 1
    if (ErrorLevel) {
        try FileDelete, %tmpPath%
        return false
    }
    return true
}

;-------------------------------------------------------------------------------
; CollectionShare_CoordinateDaily - ensure today's share task exists
;-------------------------------------------------------------------------------
CollectionShare_CoordinateDaily() {
    global session, botConfig

    static lastCheck := 0
    nowTick := DllCall("kernel32\GetTickCount64", "UInt64")
    if (lastCheck && (nowTick - lastCheck) < 60000)
        return
    lastCheck := nowTick

    if (botConfig.get("deleteMethod") != "Inject Wonderpick 96P+")
        return
    mainIndex := ShareSettings_MainIndex(session.get("scriptName"))
    if (mainIndex < 1)
        return
    shareCfg := ShareSettings_MainConfig(mainIndex)
    if (!shareCfg.enabled)
        return

    day := ShareTaskDay()
    dir := ShareTaskDir()
    instanceName := session.get("scriptName")
    ; Any file of this Main for today, in whatever state, closes the day for it
    Loop, Files, % dir . "\" . day . "_" . instanceName . "_*", F
        return

    collection := shareCfg.collection
    friendCode := shareCfg.friendCode
    if (collection = "" || friendCode = "")
        return

    ShareTaskPruneOld(day)

    LogInfo("CollectionShare: computing daily share target for " . session.get("scriptName"))
    localPath := ""
    exportResult := ExportGameHistoryToFile(localPath)
    if (!IsObject(exportResult) || !exportResult.ok) {
        LogWarn("CollectionShare: history export failed, will retry later")
        return
    }
    deviceAccount := exportResult.deviceAccount
    if (!FileExist(dir))
        FileCreateDir, % dir

    helperPath := AccountMetadata_HelperPath()
    if (!FileExist(helperPath)) {
        LogWarn("CollectionShare: carddb helper missing, cannot compute share target")
        return
    }
    root := getScriptBaseFolder()

    importArgs := """" . helperPath . """ --root """ . root . """ import-collection --device-account """ . deviceAccount . """ --input """ . localPath . """ --instance """ . instanceName . """ --into """ . collection . """"
    RunWait, % importArgs, , Hide UseErrorLevel
    importExitCode := ErrorLevel
    FileDelete, % localPath
    if (importExitCode) {
        LogWarn("CollectionShare: import-collection failed, will retry later")
        return
    }
    InvalidateDashboardAccountsCache()

    outFile := A_Temp . "\ptcgpb_share_target_" . instanceName . ".json"
    FileDelete, % outFile
    targetArgs := """" . helperPath . """ --root """ . root . """ share-target --collection """ . collection . """ --sort """ . shareCfg.sort . """ --out """ . outFile . """"
    if (shareCfg.expansion != "")
        targetArgs .= " --expansion """ . shareCfg.expansion . """"
    RunWait, % targetArgs, , Hide UseErrorLevel
    if (ErrorLevel || !FileExist(outFile)) {
        if (FileExist(outFile))
            FileDelete, % outFile
        LogWarn("CollectionShare: share-target produced no output, will retry later")
        return
    }
    FileRead, targetJson, % "*P65001 " . outFile
    FileDelete, % outFile

    if (!RegExMatch(targetJson, """cardId""\s*:\s*""([^""]+)""", m) || m1 = "") {
        skipLine := "{""day"":""" . ShareTask_JsonEscape(day) . """,""mainInstance"":""" . ShareTask_JsonEscape(instanceName) . """,""collection"":""" . ShareTask_JsonEscape(collection) . """,""reason"":""no account owns a card this collection is missing""}" . "`n"
        if (!ShareTask_WriteAtomic(ShareTaskPath(day, instanceName, "no-card-available"), skipLine))
            LogWarn("CollectionShare: failed to write no-card-available task file for " . instanceName)
        LogInfo("CollectionShare: no shareable card for " . instanceName . " today")
        expLabel := (shareCfg.expansion != "") ? shareCfg.expansion : "Latest"
        CollectionShare_NotifyDiscord("Collection Share: no shareable card available for **" . instanceName . "** (" . collection . ", expansion ``" . expLabel . "``) on " . day)
        return
    }

    cardId := m1
    ; A pick equal to the current latest needs no picker navigation on the
    ; donor: the card screen already shows that expansion by default.
    taskExpansion := (shareCfg.expansion != "" && shareCfg.expansion != ShareExpansionLatestCode()) ? shareCfg.expansion : ""
    taskLine := "{""day"":""" . ShareTask_JsonEscape(day) . """,""mainInstance"":""" . ShareTask_JsonEscape(instanceName) . """,""collection"":""" . ShareTask_JsonEscape(collection) . """,""cardId"":""" . ShareTask_JsonEscape(cardId) . """,""sortMode"":""" . ShareTask_JsonEscape(shareCfg.sort) . """,""friendCode"":""" . ShareTask_JsonEscape(friendCode) . """,""expansion"":""" . ShareTask_JsonEscape(taskExpansion) . """}" . "`n"
    if (!ShareTask_WriteAtomic(ShareTaskPath(day, instanceName, "waiting-for-donor"), taskLine)) {
        LogWarn("CollectionShare: failed to write waiting-for-donor task file for " . instanceName)
        return
    }
    LogInfo("CollectionShare: daily share target set: " . cardId . " -> " . instanceName)
}
