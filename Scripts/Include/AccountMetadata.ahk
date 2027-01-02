;===============================================================================
; AccountMetadata.ahk - File-backed account metadata store
;===============================================================================
; Stores account metadata in Accounts\Cards\accounts\<deviceAccount>.json.
;===============================================================================

AccountMetadata_Path() {
    return getScriptBaseFolder() . "\Accounts\Cards\metadata.json"
}

AccountMetadata_AccountDir() {
    return getScriptBaseFolder() . "\Accounts\Cards\accounts"
}

AccountMetadata_AccountPath(deviceAccount) {
    safeName := RegExReplace(deviceAccount, "[\\/:*?""<>|]", "_")
    return AccountMetadata_AccountDir() . "\" . safeName . ".json"
}

; Account JSON is written as UTF-8 by both AHK and carddb. FileRead without an
; explicit encoding uses the active Windows code page, so every read/write cycle
; would expand any non-ASCII text into another generation of mojibake.
AccountMetadata_ReadUtf8(path) {
    file := FileOpen(path, "r", "UTF-8")
    if (!IsObject(file))
        return ""
    text := file.Read()
    file.Close()
    return text
}

AccountMetadata_AccountHasPulls(deviceAccount) {
    if (deviceAccount = "")
        return false

    path := AccountMetadata_AccountPath(deviceAccount)
    if (!FileExist(path))
        return false

    jsonText := AccountMetadata_ReadUtf8(path)
    pullsJson := AccountMetadata_ExtractArrayValue(jsonText, "pulls")
    pullsJson := RegExReplace(Trim(pullsJson), "\s")
    return pullsJson != "" && pullsJson != "[]"
}

AccountMetadata_HelperPath() {
    return getScriptBaseFolder() . "\Helper\carddb.exe"
}

AccountMetadata_SnapshotIntervalHours := 1

AccountMetadata_SnapshotAccounts(async := true) {
    helperPath := AccountMetadata_HelperPath()
    if (!FileExist(helperPath))
        return false
    root := getScriptBaseFolder()
    command := """" . helperPath . """ --root """ . root . """ snapshot-accounts"
    if (async)
        Run, %command%, %root%, Hide
    else
        RunWait, %command%, %root%, Hide
    return !ErrorLevel
}

AccountMetadata_RepairAccountsFromSnapshot() {
    helperPath := AccountMetadata_HelperPath()
    if (!FileExist(helperPath))
        return false
    root := getScriptBaseFolder()
    RunWait, % """" . helperPath . """ --root """ . root . """ repair-accounts-from-snapshot", %root%, Hide
    return !ErrorLevel
}

AccountMetadata_CurrentInstance() {
    global session

    if (IsObject(session) && session.get("scriptName") != "")
        return session.get("scriptName")

    SplitPath, A_ScriptName,,,, nameNoExt
    return nameNoExt
}

AccountMetadata_CurrentDeviceAccount() {
    global session

    if (IsObject(session) && session.get("deviceAccount") != "")
        return session.get("deviceAccount")

    return ""
}

AccountMetadata_UseTempWrites() {
    return RegExMatch(A_ScriptName, "i)^\d+\.ahk$") || (InStr(FileExist(AccountMetadata_AccountDir()), "D") > 0)
}

AccountMetadata_MigrateOldStore(path) {
    if (FileExist(path))
        return

    oldPaths := []
    oldPaths.Push(getScriptBaseFolder() . "\Accounts\Saved\metadata.json")
    oldPaths.Push(getScriptBaseFolder() . "\Accounts\Saved\tmp\metadata.json")

    Loop, % oldPaths.MaxIndex() {
        oldPath := oldPaths[A_Index]
        if (FileExist(oldPath)) {
            SplitPath, path,, dir
            if (!FileExist(dir))
                FileCreateDir, %dir%
            FileCopy, %oldPath%, %path%, 1
            return
        }
    }
}

AccountMetadata_Now() {
    return A_Now
}

AccountMetadata_Key(instance, fileName) {
    return "legacy:" . instance . "/" . fileName
}

AccountMetadata_DeviceKey(deviceAccount) {
    return deviceAccount
}

AccountMetadata_DeviceFromKey(key) {
    if (SubStr(key, 1, 14) = "deviceAccount:")
        return SubStr(key, 15)
    if (SubStr(key, 1, 7) = "legacy:")
        return ""
    return key
}

AccountMetadata_GetDeviceAccountFromFile(filePath) {
    if (filePath = "" || !FileExist(filePath))
        return ""

    FileRead, xmlContent, %filePath%
    if (RegExMatch(xmlContent, "i)<string name=""deviceAccount"">([^<]+)</string>", match))
        return match1

    return ""
}

AccountMetadata_Escape(value) {
    quote := Chr(34)
    slash := Chr(92)
    value := StrReplace(value, slash, slash . slash)
    value := StrReplace(value, quote, slash . quote)
    value := StrReplace(value, "`r", "\r")
    value := StrReplace(value, "`n", "\n")
    value := StrReplace(value, "`t", "\t")
    return value
}

AccountMetadata_Unescape(value) {
    if (!InStr(value, "\"))
        return value

    out := ""
    pos := 1
    len := StrLen(value)
    while (pos <= len) {
        bsPos := InStr(value, "\", false, pos)
        if (!bsPos) {
            out .= SubStr(value, pos)
            break
        }
        if (bsPos > pos)
            out .= SubStr(value, pos, bsPos - pos)
        if (bsPos = len) {
            out .= "\"
            break
        }
        esc := SubStr(value, bsPos + 1, 1)
        if (esc == "n")
            out .= "`n"
        else if (esc == "r")
            out .= "`r"
        else if (esc == "t")
            out .= "`t"
        else if (esc == "b")
            out .= Chr(8)
        else if (esc == "f")
            out .= Chr(12)
        else if (esc == """" || esc == "\" || esc == "/")
            out .= esc
        else if (esc == "u" && bsPos + 5 <= len) {
            hex := SubStr(value, bsPos + 2, 4)
            if (RegExMatch(hex, "^[0-9A-Fa-f]{4}$")) {
                out .= Chr("0x" . hex)
                pos := bsPos + 6
                continue
            }
            out .= "\u"
        } else {
            out .= "\" . esc
        }
        pos := bsPos + 2
    }
    return out
}

AccountMetadata_AccountLockPath(deviceAccount) {
    safeName := RegExReplace(deviceAccount, "[\\/:*?""<>|]", "_")
    return AccountMetadata_AccountDir() . "\.locks\" . safeName . ".lock"
}

; Acquires the exact same Win32 LockFileEx exclusive byte-range lock that
; carddb.exe uses on Accounts\Cards\accounts\.locks\<safe>.lock.
AccountMetadata_AcquireAccountFileLock(deviceAccount, timeoutMs := 10000) {
    if (deviceAccount = "")
        return 0

    lockPath := AccountMetadata_AccountLockPath(deviceAccount)
    SplitPath, lockPath,, lockDir
    if (!FileExist(lockDir))
        FileCreateDir, %lockDir%

    ; GENERIC_READ | GENERIC_WRITE = 0xC0000000, FILE_SHARE_READ | FILE_SHARE_WRITE = 3, OPEN_ALWAYS = 4
    hFile := DllCall("CreateFileW", "WStr", lockPath, "UInt", 0xC0000000, "UInt", 3, "Ptr", 0, "UInt", 4, "UInt", 0x80, "Ptr", 0, "Ptr")
    if (!hFile || hFile = -1)
        return 0

    deadline := A_TickCount + timeoutMs
    VarSetCapacity(ov, 32, 0)
    Loop {
        ; LOCKFILE_EXCLUSIVE_LOCK | LOCKFILE_FAIL_IMMEDIATELY = 3
        if (DllCall("LockFileEx", "Ptr", hFile, "UInt", 3, "UInt", 0, "UInt", 0xFFFFFFFF, "UInt", 0xFFFFFFFF, "Ptr", &ov))
            return hFile
        if (A_TickCount >= deadline) {
            DllCall("CloseHandle", "Ptr", hFile)
            return 0
        }
        Sleep, 15
    }
}

AccountMetadata_ReleaseAccountFileLock(hFile) {
    if (!hFile || hFile = -1)
        return
    VarSetCapacity(ov, 32, 0)
    DllCall("UnlockFileEx", "Ptr", hFile, "UInt", 0, "UInt", 0xFFFFFFFF, "UInt", 0xFFFFFFFF, "Ptr", &ov)
    DllCall("CloseHandle", "Ptr", hFile)
}

AccountMetadata_WriteFileAtomic(path, text) {
    static seq := 0
    seq += 1
    pid := DllCall("GetCurrentProcessId", "UInt")
    tempPath := path . "." . pid . "." . A_TickCount . "." . seq . ".tmp"

    f := FileOpen(tempPath, "w", "UTF-8-RAW")
    if (!IsObject(f))
        return false
    expectedBytes := (text = "") ? 0 : (StrPut(text, "UTF-8") - 1)
    written := f.Write(text)
    if (written = "" || (expectedBytes > 0 && written < expectedBytes)) {
        f.Close()
        FileDelete, %tempPath%
        return false
    }
    DllCall("FlushFileBuffers", "Ptr", f.__Handle)
    f.Close()

    Loop, 10 {
        FileMove, %tempPath%, %path%, 1
        if (!ErrorLevel)
            return true
        Sleep, % (20 * A_Index)
    }
    FileDelete, %tempPath%
    return false
}

AccountMetadata_AcquireLock(timeoutMs := 10000) {
    lockName := "Global\PTCGPB_AccountMetadata"
    hMutex := DllCall("CreateMutex", "Ptr", 0, "Int", false, "Str", lockName, "Ptr")
    if (!hMutex)
        return 0

    waitResult := DllCall("WaitForSingleObject", "Ptr", hMutex, "UInt", timeoutMs, "UInt")
    ; WAIT_OBJECT_0 = 0, WAIT_ABANDONED = 0x80
    if (waitResult != 0 && waitResult != 0x80) {
        DllCall("CloseHandle", "Ptr", hMutex)
        return 0
    }
    return hMutex
}

AccountMetadata_ReleaseLock(hMutex) {
    if (!hMutex)
        return
    DllCall("ReleaseMutex", "Ptr", hMutex)
    DllCall("CloseHandle", "Ptr", hMutex)
}

AccountMetadata_NewStore() {
    return {"accounts": {}}
}

AccountMetadata_NewFlag(value := 0, setAt := "", validUntil := "") {
    return {"value": value ? 1 : 0, "setAt": setAt, "validUntil": validUntil}
}

;-------------------------------------------------------------------------------
; Special-event helpers (no Gdip). Shared by AccountManager / Cockpit / SpecialEvent.
;-------------------------------------------------------------------------------
SpecialEvent_GetLocalUtcOffsetMinutes() {
    diffSec := A_Now
    utcNow := A_NowUTC
    EnvSub, diffSec, %utcNow%, Seconds
    return Round(diffSec / 60)
}

SpecialEvent_GetLocalUtcOffsetHours() {
    return Round(SpecialEvent_GetLocalUtcOffsetMinutes() / 60)
}

; Game-day key (UTC YYYYMMDD of the cutoff that ends the current period).
SpecialEvent_GetGameDayKey(timestamp := "", expiryTime := "055959") {
    if (timestamp = "" || timestamp = "0")
        timestamp := A_Now
    if (expiryTime = "" || expiryTime = "ERROR")
        expiryTime := "055959"

    offsetMin := SpecialEvent_GetLocalUtcOffsetMinutes()
    utcTs := timestamp
    utcTs += -offsetMin, Minutes
    utcDate := SubStr(utcTs, 1, 8)
    utcTime := SubStr(utcTs, 9, 6)
    if (utcTime >= expiryTime) {
        nextDay := utcDate
        nextDay += 1, Days
        return SubStr(nextDay, 1, 8)
    }
    return utcDate
}

SpecialEvent_GetNextDailyResetLocal(expiryTime := "055959") {
    if (expiryTime = "" || expiryTime = "ERROR")
        expiryTime := "055959"

    offsetMin := SpecialEvent_GetLocalUtcOffsetMinutes()
    utcNow := A_NowUTC
    utcDate := SubStr(utcNow, 1, 8)
    utcTime := SubStr(utcNow, 9, 6)
    nextResetUtc := utcDate . expiryTime
    if (utcTime >= expiryTime) {
        nextResetUtc += 1, Days
    }
    nextResetLocal := nextResetUtc
    nextResetLocal += offsetMin, Minutes
    return nextResetLocal
}

SpecialEvent_GetNextDailyResetUtc(expiryTime := "055959") {
    if (expiryTime = "" || expiryTime = "ERROR")
        expiryTime := "055959"

    utcNow := A_NowUTC
    utcDate := SubStr(utcNow, 1, 8)
    utcTime := SubStr(utcNow, 9, 6)
    nextResetUtc := utcDate . expiryTime
    if (utcTime >= expiryTime) {
        nextResetUtc += 1, Days
    }
    nextResetUtc += 1, Seconds
    return nextResetUtc
}

SpecialEvent_UtcToLocal(utcTs) {
    if (!RegExMatch(utcTs, "^\d{14}$"))
        return ""
    offsetMin := SpecialEvent_GetLocalUtcOffsetMinutes()
    localTs := utcTs
    localTs += offsetMin, Minutes
    return localTs
}

SpecialEvent_IsSameGameDay(timestampA, timestampB := "", expiryTime := "055959") {
    if (timestampA = "" || timestampA = "0")
        return false
    return SpecialEvent_GetGameDayKey(timestampA, expiryTime) = SpecialEvent_GetGameDayKey(timestampB, expiryTime)
}

SpecialEvent_ReadSevtValue(filePath, section, key, defaultVal := "") {
    if (!FileExist(filePath))
        return defaultVal
    FileRead, raw, *P65001 %filePath%
    if (raw = "")
        return defaultVal
    inSection := false
    targetSec := Trim(section)
    targetKey := Trim(key)
    Loop, Parse, raw, `n, `r
    {
        line := Trim(A_LoopField)
        if (line = "" || SubStr(line, 1, 1) = ";")
            continue
        if (SubStr(line, 1, 1) = "[" && SubStr(line, 0) = "]") {
            secName := Trim(SubStr(line, 2, StrLen(line) - 2))
            inSection := (secName = targetSec)
            continue
        }
        if (!inSection)
            continue
        eqPos := InStr(line, "=")
        if (!eqPos)
            continue
        curKey := Trim(SubStr(line, 1, eqPos - 1))
        if (curKey = targetKey)
            return Trim(SubStr(line, eqPos + 1))
    }
    return defaultVal
}

; Lightweight list for eligibility (no bitmaps).
; Returns {eventName, claimSteps, claimDays, giftDays, isEliteDeck, expiryDate, expiryTime}.
; claimDays/giftDays are arrays of ints; empty claimDays = claim every step.
SpecialEvent_ListActiveEventInfos() {
    infos := []
    TargetPath := getScriptBaseFolder() . "\SpecialEvents\Events"
    Loop, Files, %TargetPath%\*.sevt, F
    {
        FilePath := A_LoopFileFullPath
        vName := SpecialEvent_ReadSevtValue(FilePath, "TargetInfo", "EventName", "")
        if (vName = "ERROR" || vName = "")
            continue
        IniRead, vDate, %FilePath%, TargetInfo, ExpiryDate, % ""
        if (vDate = "ERROR")
            vDate := ""
        IniRead, vTime, %FilePath%, TargetInfo, ExpiryTime, % "055959"
        if (vTime = "ERROR" || vTime = "")
            vTime := "055959"
        IniRead, vIsPermRaw, %FilePath%, TargetInfo, IsPermanent, 0
        vIsPermanent := (vIsPermRaw != "ERROR" && vIsPermRaw != "" && (vIsPermRaw + 0) != 0) ? 1 : 0
        IniRead, vMissionGroupId, %FilePath%, TargetInfo, MissionGroupId, % ""
        if (vMissionGroupId = "ERROR")
            vMissionGroupId := ""
        IniRead, vMasterGroupId, %FilePath%, TargetInfo, MasterGroupId, % ""
        if (vMasterGroupId = "ERROR")
            vMasterGroupId := ""
        IniRead, vClaimPolicy, %FilePath%, TargetInfo, ClaimPolicy, % ""
        if (vClaimPolicy = "ERROR")
            vClaimPolicy := ""
        IniRead, vAutoWp, %FilePath%, TargetInfo, AutoWonderPick, 0
        if (vAutoWp = "ERROR")
            vAutoWp := 0
        IniRead, vAutoThanks, %FilePath%, TargetInfo, AutoSendThanks, 0
        if (vAutoThanks = "ERROR")
            vAutoThanks := 0
        IniRead, vAutoBattle, %FilePath%, TargetInfo, AutoBattle, 0
        if (vAutoBattle = "ERROR")
            vAutoBattle := 0
        IniRead, vAutoWishlist, %FilePath%, TargetInfo, AutoWishlist, 0
        if (vAutoWishlist = "ERROR")
            vAutoWishlist := 0
        IniRead, vAutoAccessories, %FilePath%, TargetInfo, AutoAccessories, 0
        if (vAutoAccessories = "ERROR")
            vAutoAccessories := 0
        IniRead, vClaimGiftBox, %FilePath%, TargetInfo, ClaimGiftBox, % ""
        if (vClaimGiftBox = "ERROR" || vClaimGiftBox = "")
            vClaimGiftBox := 1
        else
            vClaimGiftBox := (vClaimGiftBox + 0) ? 1 : 0
        vClaimSteps := SpecialEvent_ReadClaimSteps(FilePath)
        vClaimDays := SpecialEvent_ReadDayList(FilePath, "ClaimDays")
        vGiftDays := SpecialEvent_ReadDayList(FilePath, "GiftDays")
        vIsEliteDeck := SpecialEvent_ReadEliteDeck(FilePath)
        isModern := (Trim(vMasterGroupId) != "" || Trim(vMissionGroupId) != "") ? 1 : 0
        isPerm := (vIsPermanent || (isModern && Trim(vDate) = "")) ? 1 : 0
        if (SpecialEvent_IsExpiredByDateTime(vDate, vTime, isPerm))
            continue
        infos.Push({"eventName": vName, "claimSteps": vClaimSteps, "claimDays": vClaimDays, "giftDays": vGiftDays, "isEliteDeck": vIsEliteDeck, "expiryDate": vDate, "expiryTime": vTime, "isPermanent": isPerm, "missionGroupId": Trim(vMissionGroupId), "masterGroupId": Trim(vMasterGroupId), "claimPolicy": Trim(vClaimPolicy), "autoWonderPick": (vAutoWp + 0) ? 1 : 0, "autoSendThanks": (vAutoThanks + 0) ? 1 : 0, "autoBattle": (vAutoBattle + 0) ? 1 : 0, "autoWishlist": (vAutoWishlist + 0) ? 1 : 0, "autoAccessories": (vAutoAccessories + 0) ? 1 : 0, "claimGiftBox": vClaimGiftBox, "isModern": isModern})
    }
    return infos
}

; ClaimSteps = number of daily claim days. Falls back to legacy MaxClaims.
SpecialEvent_ReadClaimSteps(filePath) {
    IniRead, vClaimSteps, %filePath%, TargetInfo, ClaimSteps, ERROR
    if (vClaimSteps = "ERROR" || vClaimSteps = "") {
        IniRead, vClaimSteps, %filePath%, TargetInfo, MaxClaims, 1
    }
    if (vClaimSteps = "ERROR" || vClaimSteps = "" || (vClaimSteps + 0) < 1)
        return 1
    return vClaimSteps + 0
}

; Parse comma-separated day list from .sevt (e.g. "2,4"). Empty/missing → [].
SpecialEvent_ReadDayList(filePath, keyName) {
    days := []
    IniRead, raw, %filePath%, TargetInfo, %keyName%, ERROR
    if (raw = "ERROR" || raw = "")
        return days
    raw := RegExReplace(raw, "\s+", "")
    Loop, Parse, raw, `,
    {
        part := A_LoopField
        if (part = "" || !RegExMatch(part, "^\d+$"))
            continue
        n := part + 0
        if (n < 1)
            continue
        days.Push(n)
    }
    return days
}

; Returns 1 if the .sevt marks this event as an Elite Deck (restart+Helper after claim), otherwise 0.
SpecialEvent_ReadEliteDeck(filePath) {
    IniRead, raw, %filePath%, TargetInfo, EliteDeck, 0
    if (raw = "ERROR" || raw = "" || raw = "0")
        return 0
    return (raw + 0) ? 1 : 0
}

; Empty list = "all steps" when forClaim=true; empty = "none" when forClaim=false (gift).
SpecialEvent_DayListContains(dayList, step, emptyMeansAll := false) {
    step := step + 0
    if (step < 1)
        return false
    maxIndex := IsObject(dayList) ? dayList.MaxIndex() : ""
    if (maxIndex = "" || maxIndex < 1)
        return emptyMeansAll ? true : false
    Loop, % maxIndex {
        if ((dayList[A_Index] + 0) = step)
            return true
    }
    return false
}

SpecialEvent_IsExpiredByDateTime(expiryDate, expiryTime, isPermanent := 0) {
    if (isPermanent)
        return false
    if (expiryDate = "" || expiryTime = "" || expiryDate = "ERROR" || expiryTime = "ERROR")
        return true
    expireEventUtc := expiryDate . expiryTime
    expireEventUtc += -5, Minutes
    return A_NowUTC > expireEventUtc
}

AccountMetadata_NewSpecialEventProgress(claimCount := 0, lastClaimAt := "", done := 0, nextCheckAt := "", blockedBy := "") {
    return {"claimCount": claimCount + 0, "lastClaimAt": lastClaimAt, "done": (done ? 1 : 0), "nextCheckAt": Trim(nextCheckAt), "blockedBy": Trim(blockedBy)}
}

AccountMetadata_NormalizeSpecialEvents(specialEvents) {
    normalized := {}
    if (!IsObject(specialEvents))
        return normalized
    for eventName, progress in specialEvents {
        if (!IsObject(progress))
            continue
        claimCount := progress.HasKey("claimCount") ? progress["claimCount"] + 0 : 0
        lastClaimAt := progress.HasKey("lastClaimAt") ? progress["lastClaimAt"] : ""
        done := (progress.HasKey("done") && progress["done"]) ? 1 : 0
        nextCheckAt := progress.HasKey("nextCheckAt") ? Trim(progress["nextCheckAt"]) : ""
        blockedBy := (done && progress.HasKey("blockedBy")) ? Trim(progress["blockedBy"]) : ""
        if (claimCount <= 0 && lastClaimAt = "" && !done && nextCheckAt = "")
            continue
        normalized[eventName] := AccountMetadata_NewSpecialEventProgress(claimCount, lastClaimAt, done, nextCheckAt, blockedBy)
    }
    return normalized
}

AccountMetadata_GetSpecialEventProgress(accountMeta, eventName) {
    if (!IsObject(accountMeta) || eventName = "")
        return AccountMetadata_NewSpecialEventProgress(0, "", 0, "", "")
    if (!IsObject(accountMeta["specialEvents"]) || !accountMeta["specialEvents"].HasKey(eventName))
        return AccountMetadata_NewSpecialEventProgress(0, "", 0, "", "")
    progress := accountMeta["specialEvents"][eventName]
    if (!IsObject(progress))
        return AccountMetadata_NewSpecialEventProgress(0, "", 0, "", "")
    claimCount := progress.HasKey("claimCount") ? progress["claimCount"] + 0 : 0
    lastClaimAt := progress.HasKey("lastClaimAt") ? progress["lastClaimAt"] : ""
    done := (progress.HasKey("done") && progress["done"]) ? 1 : 0
    nextCheckAt := progress.HasKey("nextCheckAt") ? Trim(progress["nextCheckAt"]) : ""
    blockedBy := (done && progress.HasKey("blockedBy")) ? Trim(progress["blockedBy"]) : ""
    return AccountMetadata_NewSpecialEventProgress(claimCount, lastClaimAt, done, nextCheckAt, blockedBy)
}

AccountMetadata_HasBT(account) {
    return (IsObject(account) && IsObject(account["flags"]) && account["flags"].HasKey("BT") && IsObject(account["flags"]["BT"]) && (account["flags"]["BT"]["value"] + 0) = 1) ? true : false
}

AccountMetadata_IsBlockedByUnlocked(blockedBy, eventInfo := "", botCfg := "", account := "") {
    global botConfig
    blockedBy := Trim(blockedBy)
    if (blockedBy = "")
        return false
    if (!IsObject(botCfg))
        botCfg := botConfig
    method := IsObject(botCfg) ? botCfg.get("deleteMethod") : ""
    wpOn := (method != "Create Bots (13P)" && ((IsObject(botCfg) && botCfg.get("wonderpickForEventMissions")) || (IsObject(eventInfo) && eventInfo["autoWonderPick"])))
    thanksOn := (method != "Create Bots (13P)" && IsObject(eventInfo) && eventInfo["autoSendThanks"])
    battleOn := (method != "Create Bots (13P)" && IsObject(eventInfo) && eventInfo["autoBattle"] && AccountMetadata_HasBT(account))
    wishlistOn := (method != "Create Bots (13P)" && IsObject(eventInfo) && eventInfo["autoWishlist"])
    accOn := (method != "Create Bots (13P)" && IsObject(eventInfo) && eventInfo["autoAccessories"] && AccountMetadata_HasBT(account))
    packOn := (method = "Inject 13P+" || method = "Inject Wonderpick 96P+")
    friendOn := (method = "Inject Wonderpick 96P+")
    if (wpOn && InStr(blockedBy, "W"))
        return true
    if (thanksOn && InStr(blockedBy, "T"))
        return true
    if (battleOn && InStr(blockedBy, "B"))
        return true
    if (wishlistOn && InStr(blockedBy, "L"))
        return true
    if (accOn && InStr(blockedBy, "A"))
        return true
    if (packOn && InStr(blockedBy, "P"))
        return true
    if (friendOn && InStr(blockedBy, "F"))
        return true
    return false
}

AccountMetadata_MarkSpecialEventState(instance, fileName, eventName, done, nextCheckAtUtc := "", bumpClaim := false, filePath := "", blockedBy := "") {
    if (eventName = "" || instance = "" || fileName = "")
        return false

    account := AccountMetadata_Get(instance, fileName, filePath)
    if (account["deviceAccount"] = "") {
        deviceAccount := AccountMetadata_CurrentDeviceAccount()
        if (deviceAccount = "")
            deviceAccount := AccountMetadata_GetDeviceAccountFromFile(filePath)
        if (deviceAccount != "")
            account["deviceAccount"] := deviceAccount
    }
    if (!IsObject(account["specialEvents"]))
        account["specialEvents"] := {}
    progress := AccountMetadata_GetSpecialEventProgress(account, eventName)
    progress["done"] := done ? 1 : 0
    progress["nextCheckAt"] := done ? "" : Trim(nextCheckAtUtc)
    progress["blockedBy"] := done ? Trim(blockedBy) : ""
    if (bumpClaim) {
        progress["claimCount"] := progress["claimCount"] + 1
        progress["lastClaimAt"] := AccountMetadata_Now()
    }
    account["specialEvents"][eventName] := progress
    return AccountMetadata_SaveAccount(instance, fileName, account)
}

AccountMetadata_BumpSpecialEventClaim(instance, fileName, eventName, filePath := "") {
    if (eventName = "" || instance = "" || fileName = "")
        return false

    account := AccountMetadata_Get(instance, fileName, filePath)
    if (account["deviceAccount"] = "") {
        deviceAccount := AccountMetadata_CurrentDeviceAccount()
        if (deviceAccount = "")
            deviceAccount := AccountMetadata_GetDeviceAccountFromFile(filePath)
        if (deviceAccount != "")
            account["deviceAccount"] := deviceAccount
    }
    if (!IsObject(account["specialEvents"]))
        account["specialEvents"] := {}
    progress := AccountMetadata_GetSpecialEventProgress(account, eventName)
    progress["claimCount"] := progress["claimCount"] + 1
    progress["lastClaimAt"] := AccountMetadata_Now()
    account["specialEvents"][eventName] := progress
    return AccountMetadata_SaveAccount(instance, fileName, account)
}

; Plan each active event's next step without persisting it. Returns:
; { advancedAny, needClaimUi, forceGift, eliteDeckClaim, claimUiEvents, loginOnlyEvents }
; claimUiEvents maps eventName → newStep for events that should open claim UI.
; loginOnlyEvents maps eventName → newStep for events whose step is skipped in UI (not in ClaimDays).
; eliteDeckClaim is true when any advanced event is an Elite Deck event.
AccountMetadata_AdvanceSpecialEventSteps(instance, fileName, filePath := "") {
    result := {"advancedAny": false, "needClaimUi": false, "forceGift": false, "eliteDeckClaim": false, "claimUiEvents": {}, "loginOnlyEvents": {}}
    if (instance = "" || fileName = "")
        return result

    account := AccountMetadata_Get(instance, fileName, filePath)
    if (account["deviceAccount"] = "") {
        deviceAccount := AccountMetadata_CurrentDeviceAccount()
        if (deviceAccount = "")
            deviceAccount := AccountMetadata_GetDeviceAccountFromFile(filePath)
        if (deviceAccount != "")
            account["deviceAccount"] := deviceAccount
    }
    if (!IsObject(account["specialEvents"]))
        account["specialEvents"] := {}

    activeEvents := SpecialEvent_ListActiveEventInfos()
    utcNow := A_NowUTC
    eventCount := activeEvents.MaxIndex()
    if (eventCount = "")
        eventCount := 0
    Loop, % eventCount {
        info := activeEvents[A_Index]
        eventName := info["eventName"]
        progress := AccountMetadata_GetSpecialEventProgress(account, eventName)
        unlocked := false
        if (progress["done"]) {
            if (!info["isModern"] || !AccountMetadata_IsBlockedByUnlocked(progress["blockedBy"], info, "", account))
                continue
            unlocked := true
        }

        if (info["isModern"]) {
            if (!unlocked) {
                if (progress["nextCheckAt"] != "") {
                    if (utcNow < progress["nextCheckAt"])
                        continue
                } else if (SpecialEvent_IsSameGameDay(progress["lastClaimAt"], "", info["expiryTime"])) {
                    continue
                }
            }
            newStep := progress["claimCount"] + 1
            result["advancedAny"] := true
            result["needClaimUi"] := true
            result["claimUiEvents"][eventName] := newStep
            if (info["isEliteDeck"])
                result["eliteDeckClaim"] := true
            continue
        }

        if (progress["claimCount"] >= info["claimSteps"])
            continue
        if (SpecialEvent_IsSameGameDay(progress["lastClaimAt"], "", info["expiryTime"]))
            continue

        newStep := progress["claimCount"] + 1
        result["advancedAny"] := true

        ; Empty ClaimDays = claim every step.
        if (SpecialEvent_DayListContains(info["claimDays"], newStep, true)) {
            result["needClaimUi"] := true
            result["claimUiEvents"][eventName] := newStep
            if (info["isEliteDeck"])
                result["eliteDeckClaim"] := true
        } else {
            result["loginOnlyEvents"][eventName] := newStep
        }
        ; Empty GiftDays = no forced gift.
        if (info["claimGiftBox"] && SpecialEvent_DayListContains(info["giftDays"], newStep, false))
            result["forceGift"] := true
    }

    return result
}

; After successful claims: X=1 with validUntil=next check/reset while events remain pending; permanent when all done.
AccountMetadata_ApplySpecialMissionXFlag(instance, fileName, accountMeta := "") {
    if (instance = "" || fileName = "")
        return false
    if (!IsObject(accountMeta))
        accountMeta := AccountMetadata_Get(instance, fileName, "")

    activeEvents := SpecialEvent_ListActiveEventInfos()
    stillNeeds := false
    earliestReset := ""
    eventCount := activeEvents.MaxIndex()
    if (eventCount = "")
        eventCount := 0
    Loop, % eventCount {
        info := activeEvents[A_Index]
        progress := AccountMetadata_GetSpecialEventProgress(accountMeta, info["eventName"])
        candReset := ""
        if (info["isModern"]) {
            if (progress["done"]) {
                if (!AccountMetadata_IsBlockedByUnlocked(progress["blockedBy"], info, "", accountMeta))
                    continue
                stillNeeds := true
                candReset := A_Now
            } else {
                stillNeeds := true
                if (progress["nextCheckAt"] != "")
                    candReset := SpecialEvent_UtcToLocal(progress["nextCheckAt"])
                if (candReset = "")
                    candReset := SpecialEvent_GetNextDailyResetLocal(info["expiryTime"])
            }
        } else {
            if (progress["claimCount"] >= info["claimSteps"])
                continue
            stillNeeds := true
            candReset := SpecialEvent_GetNextDailyResetLocal(info["expiryTime"])
        }
        if (candReset != "" && (earliestReset = "" || candReset < earliestReset))
            earliestReset := candReset
    }
    if (stillNeeds && earliestReset = "")
        earliestReset := SpecialEvent_GetNextDailyResetLocal("055959")

    if (!IsObject(accountMeta["flags"]))
        accountMeta["flags"] := {}
    if (!accountMeta["flags"].HasKey("X") || !IsObject(accountMeta["flags"]["X"]))
        accountMeta["flags"]["X"] := AccountMetadata_NewFlag(0)

    accountMeta["flags"]["X"]["value"] := 1
    if (accountMeta["flags"]["X"]["setAt"] = "")
        accountMeta["flags"]["X"]["setAt"] := AccountMetadata_Now()
    accountMeta["flags"]["X"]["validUntil"] := stillNeeds ? earliestReset : ""
    return AccountMetadata_SaveAccount(instance, fileName, accountMeta)
}

AccountMetadata_ClearSpecialEventsEverywhere() {
    helperPath := AccountMetadata_HelperPath()
    if (FileExist(helperPath)) {
        root := getScriptBaseFolder()
        resultPath := root . "\Accounts\Saved\clear_flag_result.txt"
        errorPath := root . "\Accounts\Saved\carddb_error.txt"
        progressPath := root . "\Accounts\Saved\clear_flag_progress.txt"
        FileDelete, %resultPath%
        FileDelete, %errorPath%
        FileDelete, %progressPath%
        command := """" . helperPath . """ --root """ . root . """ clear-special-events"
        RunWait, %command%,, Hide UseErrorLevel
        if (!ErrorLevel && !FileExist(errorPath) && FileExist(resultPath)) {
            FileRead, resultText, %resultPath%
            resultText := Trim(resultText, "`r`n ")
            FileDelete, %progressPath%
            return resultText = "" ? 0 : resultText + 0
        }
        FileDelete, %errorPath%
        FileDelete, %progressPath%
    }

    changed := 0
    accountDir := AccountMetadata_AccountDir()
    if (FileExist(accountDir)) {
        Loop, Files, %accountDir%\*.json, F
        {
            SplitPath, A_LoopFileName,,,, deviceAccount
            if (deviceAccount = "")
                continue
            hFileLock := AccountMetadata_AcquireAccountFileLock(deviceAccount)
            if (!hFileLock)
                continue
            try {
                account := AccountMetadata_ReadAccountUnlocked(deviceAccount)
                if (IsObject(account["specialEvents"])) {
                    hasAny := false
                    for k, v in account["specialEvents"] {
                        hasAny := true
                        break
                    }
                    if (hasAny) {
                        account["specialEvents"] := {}
                        AccountMetadata_WriteAccountUnlocked(deviceAccount, account)
                        changed++
                    }
                }
            } finally {
                AccountMetadata_ReleaseAccountFileLock(hFileLock)
            }
        }
    }

    hMutex := AccountMetadata_AcquireLock()
    if (hMutex) {
        store := AccountMetadata_ReadStoreUnlocked()
        for key, account in store["accounts"] {
            if (!IsObject(account["specialEvents"]))
                continue
            hasAny := false
            for k, v in account["specialEvents"] {
                hasAny := true
                break
            }
            if (!hasAny)
                continue
            account["specialEvents"] := {}
            store["accounts"][key] := account
            changed++
        }
        AccountMetadata_WriteStoreUnlocked(store)
        AccountMetadata_ReleaseLock(hMutex)
    }
    return changed
}

AccountMetadata_InvalidateEventInAccount(account, eventName, utcNow, clearLegacyDone := false) {
    if (!IsObject(account) || !IsObject(account["specialEvents"]) || !account["specialEvents"].HasKey(eventName))
        return false
    prog := AccountMetadata_GetSpecialEventProgress(account, eventName)
    changedAcc := false
    if (prog["done"]) {
        if (clearLegacyDone && prog["blockedBy"] = "") {
            prog["done"] := 0
            prog["nextCheckAt"] := utcNow
            changedAcc := true
        }
    } else if (prog["nextCheckAt"] != "" && prog["nextCheckAt"] > utcNow) {
        prog["nextCheckAt"] := utcNow
        changedAcc := true
    }
    if (!changedAcc)
        return false
    account["specialEvents"][eventName] := prog
    if (IsObject(account["flags"]) && account["flags"].HasKey("X") && IsObject(account["flags"]["X"])) {
        account["flags"]["X"]["value"] := 0
        account["flags"]["X"]["validUntil"] := ""
    }
    return true
}

AccountMetadata_InvalidateSpecialEventWait(eventName, clearLegacyDone := false) {
    if (eventName = "")
        return 0
    helperPath := AccountMetadata_HelperPath()
    if (FileExist(helperPath)) {
        root := getScriptBaseFolder()
        resultPath := root . "\Accounts\Saved\clear_flag_result.txt"
        errorPath := root . "\Accounts\Saved\carddb_error.txt"
        progressPath := root . "\Accounts\Saved\clear_flag_progress.txt"
        FileDelete, %resultPath%
        FileDelete, %errorPath%
        FileDelete, %progressPath%
        command := """" . helperPath . """ --root """ . root . """ invalidate-event-wait --event """ . eventName . """"
        if (clearLegacyDone)
            command .= " --clear-legacy-done"
        RunWait, %command%,, Hide UseErrorLevel
        if (!ErrorLevel && !FileExist(errorPath) && FileExist(resultPath)) {
            FileRead, resultText, %resultPath%
            resultText := Trim(resultText, "`r`n ")
            FileDelete, %progressPath%
            return resultText = "" ? 0 : resultText + 0
        }
        FileDelete, %errorPath%
        FileDelete, %progressPath%
    }
    changed := 0
    utcNow := A_NowUTC
    accountDir := AccountMetadata_AccountDir()
    fileStems := []
    if (FileExist(accountDir)) {
        Loop, Files, %accountDir%\*.json, F
        {
            SplitPath, A_LoopFileName,,,, deviceAccount
            if (deviceAccount != "")
                fileStems.Push(deviceAccount)
        }
    }

    totalFiles := fileStems.Length()
    title := "Update Special Event"
    showProgress := (totalFiles > 50)
    if (showProgress)
        Progress, M B1 FS10 ZH0 FM10 WM700 W480, Updating account schedules..., %title%, %title%

    needle := """" . eventName . """"
    For idx, deviceAccount in fileStems {
        accPath := AccountMetadata_AccountPath(deviceAccount)
        rawText := AccountMetadata_ReadUtf8(accPath)
        if (InStr(rawText, needle)) {
            hFileLock := AccountMetadata_AcquireAccountFileLock(deviceAccount)
            if (hFileLock) {
                try {
                    account := AccountMetadata_ReadAccountUnlocked(deviceAccount)
                    if (AccountMetadata_InvalidateEventInAccount(account, eventName, utcNow, clearLegacyDone)) {
                        AccountMetadata_WriteAccountUnlocked(deviceAccount, account)
                        changed++
                    }
                } finally {
                    AccountMetadata_ReleaseAccountFileLock(hFileLock)
                }
            }
        }
        if (showProgress && (Mod(idx, 25) = 0 || idx = totalFiles)) {
            pct := Round((idx * 95) / totalFiles)
            Progress, %pct%, % "Updating account schedules (" . idx . "/" . totalFiles . ")...", %title%, %title%
        }
    }

    hMutex := AccountMetadata_AcquireLock()
    if (hMutex) {
        store := AccountMetadata_ReadStoreUnlocked()
        storeDirty := false
        for key, account in store["accounts"] {
            if (!AccountMetadata_InvalidateEventInAccount(account, eventName, utcNow, clearLegacyDone))
                continue
            store["accounts"][key] := account
            storeDirty := true
            changed++
        }
        if (storeDirty)
            AccountMetadata_WriteStoreUnlocked(store)
        AccountMetadata_ReleaseLock(hMutex)
    }

    if (showProgress) {
        Progress, 100, Update complete, %title%, %title%
        Sleep, 150
        Progress, Off
    }
    return changed
}

AccountMetadata_ResetEventInAccount(account, eventName) {
    if (!IsObject(account) || !IsObject(account["specialEvents"]) || !account["specialEvents"].HasKey(eventName))
        return false
    account["specialEvents"].Delete(eventName)
    if (IsObject(account["flags"]) && account["flags"].HasKey("X") && IsObject(account["flags"]["X"])) {
        account["flags"]["X"]["value"] := 0
        account["flags"]["X"]["validUntil"] := ""
    }
    return true
}

AccountMetadata_ResetSpecialEventEverywhere(eventName) {
    eventName := Trim(eventName)
    if (eventName = "")
        return 0
    if (AccountMetadata_MigrationNeeded())
        AccountMetadata_Ensure()

    title := "Reset Event Claims"
    helperPath := AccountMetadata_HelperPath()
    if (FileExist(helperPath)) {
        root := getScriptBaseFolder()
        resultPath := root . "\Accounts\Saved\clear_flag_result.txt"
        errorPath := root . "\Accounts\Saved\carddb_error.txt"
        progressPath := root . "\Accounts\Saved\clear_flag_progress.txt"
        FileDelete, %resultPath%
        FileDelete, %errorPath%
        FileDelete, %progressPath%

        command := """" . helperPath . """ --root """ . root . """ clear-flag --flag ""X"" --event """ . eventName . """"
        Progress, M B1 FS10 ZH0 FM10 WM700 W480, Starting reset..., %title%, %title%
        Run, %command%,, Hide, helperPid
        if (!ErrorLevel) {
            lastPercent := 0
            lastMessage := "Starting reset..."
            Loop {
                if (FileExist(progressPath)) {
                    FileRead, progressText, %progressPath%
                    progressText := Trim(progressText, "`r`n ")
                    if (progressText != "") {
                        parts := StrSplit(progressText, "|")
                        if (parts.MaxIndex() >= 1)
                            lastPercent := parts[1] + 0
                        if (parts.MaxIndex() >= 2 && parts[2] != "")
                            lastMessage := parts[2]
                        Progress, %lastPercent%, %lastMessage%, %title%, %title%
                    }
                } else if (lastPercent < 5) {
                    Progress, 5, Preparing reset..., %title%, %title%
                }
                Process, Exist, %helperPid%
                if (!ErrorLevel)
                    break
                Sleep, 250
            }

            if (!FileExist(errorPath) && FileExist(resultPath)) {
                Progress, 100, Reset complete, %title%, %title%
                Sleep, 300
                Progress, Off
                FileRead, resultText, %resultPath%
                resultText := Trim(resultText, "`r`n ")
                return resultText = "" ? 0 : resultText + 0
            }
        }
        Progress, Off
        FileDelete, %errorPath%
        FileDelete, %progressPath%
    }

    accountDir := AccountMetadata_AccountDir()
    fileStems := []
    if (FileExist(accountDir)) {
        Loop, Files, %accountDir%\*.json, F
        {
            SplitPath, A_LoopFileName,,,, deviceAccount
            if (deviceAccount != "")
                fileStems.Push(deviceAccount)
        }
    }

    changed := 0
    totalFiles := fileStems.Length()
    if (totalFiles > 0) {
        Progress, M B1 FS10 ZH0 FM10 WM700 W480, Scanning account files..., %title%, %title%
        For idx, deviceAccount in fileStems {
            account := AccountMetadata_ReadAccountUnlocked(deviceAccount)
            if (AccountMetadata_ResetEventInAccount(account, eventName)) {
                AccountMetadata_WriteAccountUnlocked(deviceAccount, account)
                changed++
            }
            if (Mod(idx, 25) = 0 || idx = totalFiles) {
                pct := Round((idx * 90) / totalFiles)
                Progress, %pct%, Resetting event claims..., %title%, %title%
            }
        }
    }

    hMutex := AccountMetadata_AcquireLock()
    if (hMutex) {
        store := AccountMetadata_ReadStoreUnlocked()
        storeDirty := false
        for key, account in store["accounts"] {
            if (!AccountMetadata_ResetEventInAccount(account, eventName))
                continue
            store["accounts"][key] := account
            storeDirty := true
            changed++
        }
        if (storeDirty)
            AccountMetadata_WriteStoreUnlocked(store)
        AccountMetadata_ReleaseLock(hMutex)
    }

    if (totalFiles > 0) {
        Progress, 100, Reset complete, %title%, %title%
        Sleep, 300
        Progress, Off
    }
    return changed
}

AccountMetadata_NewShinedust(value := -1, lastUpdatedAt := "0") {
    if (value = "")
        value := -1
    if (lastUpdatedAt = "")
        lastUpdatedAt := "0"
    return {"value": value + 0, "lastUpdatedAt": lastUpdatedAt}
}

AccountMetadata_NormalizeShinedust(shinedust) {
    if (IsObject(shinedust))
        return AccountMetadata_NewShinedust(shinedust["value"], shinedust["lastUpdatedAt"])

    return AccountMetadata_NewShinedust(shinedust, "0")
}

AccountMetadata_NewBalances(packHG := -1, wonderHG := -1, shopTickets := -1, lastUpdatedAt := "0") {
    if (packHG = "")
        packHG := -1
    if (wonderHG = "")
        wonderHG := -1
    if (shopTickets = "")
        shopTickets := -1
    if (lastUpdatedAt = "")
        lastUpdatedAt := "0"
    return {"packHourglasses": packHG + 0, "wonderHourglasses": wonderHG + 0, "shopTickets": shopTickets + 0, "lastUpdatedAt": lastUpdatedAt . ""}
}

AccountMetadata_NormalizeBalances(balances) {
    if (IsObject(balances))
        return AccountMetadata_NewBalances(balances["packHourglasses"], balances["wonderHourglasses"], balances["shopTickets"], balances["lastUpdatedAt"])
    return AccountMetadata_NewBalances()
}

AccountMetadata_NormalizeCreatedAt(value) {
    value := Trim(value)
    if (RegExMatch(value, "^\d{14}$"))
        return value
    if (RegExMatch(value, "^\d{9,12}$")) {
        createdAt := "19700101000000"
        EnvAdd, createdAt, %value%, Seconds
        return createdAt
    }
    return value
}

AccountMetadata_NewAccount(instance, fileName) {
    account := {}
    account["deviceAccount"] := ""
    account["instance"] := instance
    account["fileName"] := fileName
    account["accountName"] := ""
    account["friendCode"] := ""
    account["language"] := ""
    account["packCount"] := 0
    account["createdAt"] := "0"
    account["lastRenamedAt"] := "0"
    account["claimedShopPacks"] := []
    account["lastShopClaimAttempt"] := "0"
    account["lastPackPulled"] := 0
    account["lastSpecialPackPulled"] := "0"
    account["lastLoggedIn"] := "0"
    account["shinedust"] := AccountMetadata_NewShinedust()
    account["balances"] := AccountMetadata_NewBalances()
    account["flags"] := {}
    account["specialEvents"] := {}

    flags := ["B", "X", "T", "R", "W", "H", "SH", "FI", "BT"]
    Loop, % flags.MaxIndex()
        account["flags"][flags[A_Index]] := AccountMetadata_NewFlag(0)

    return account
}

AccountMetadata_ExtractPackCount(fileName) {
    return 0
}

AccountMetadata_ExtractCreatedAt(fileName) {
    if (RegExMatch(fileName, "^\d+P_(\d{14})_", match))
        return match1
    return "0"
}

AccountMetadata_ReadStoreUnlocked() {
    path := AccountMetadata_Path()
    AccountMetadata_MigrateOldStore(path)
    if (!FileExist(path))
        return AccountMetadata_NewStore()

    jsonText := AccountMetadata_ReadUtf8(path)
    if (Trim(jsonText) = "")
        return AccountMetadata_NewStore()

    return AccountMetadata_ParseStore(jsonText)
}

AccountMetadata_WriteStoreUnlocked(store) {
    path := AccountMetadata_Path()
    SplitPath, path,, dir
    if (!FileExist(dir))
        FileCreateDir, %dir%

    tempPath := path . ".tmp"
    jsonText := AccountMetadata_SerializeStore(store)

    if FileExist(tempPath)
        FileDelete, %tempPath%
    FileAppend, %jsonText%, %tempPath%, UTF-8
    FileMove, %tempPath%, %path%, 1
}

AccountMetadata_ReadAccountUnlocked(deviceAccount, instance := "", fileName := "") {
    if (deviceAccount = "")
        return AccountMetadata_NewAccount(instance, fileName)

    path := AccountMetadata_AccountPath(deviceAccount)
    if (!FileExist(path))
        return AccountMetadata_NewAccount(instance, fileName)

    jsonText := AccountMetadata_ReadUtf8(path)
    metadataJson := AccountMetadata_ExtractObjectValue(jsonText, "metadata")
    if (metadataJson = "")
        account := AccountMetadata_NewAccount(instance, fileName)
    else
        account := AccountMetadata_ParseAccount(metadataJson)

    account["deviceAccount"] := deviceAccount
    if (account["instance"] = "" && instance != "")
        account["instance"] := instance
    if (account["fileName"] = "" && fileName != "")
        account["fileName"] := fileName
    return account
}

AccountMetadata_WriteAccountUnlocked(deviceAccount, account, pullsJsonOverride := "") {
    if (deviceAccount = "")
        deviceAccount := account["deviceAccount"]
    if (deviceAccount = "")
        return false

    path := AccountMetadata_AccountPath(deviceAccount)
    SplitPath, path,, dir
    if (!FileExist(dir))
        FileCreateDir, %dir%

    pullsJson := pullsJsonOverride != "" ? pullsJsonOverride : "[]"
    registeredCardsJson := "[]"
    tradedCardsJson := "{}"
    sharedCardsJson := "{}"
    if (FileExist(path)) {
        oldJson := AccountMetadata_ReadUtf8(path)
        if (pullsJsonOverride = "") {
            metaKeyPos := RegExMatch(oldJson, """metadata""\s*:\s*\{")
            metaBrace := metaKeyPos ? InStr(oldJson, "{", false, metaKeyPos) : 0
            if (metaBrace > 0) {
                metaBody := AccountMetadata_ExtractObjectBody(oldJson, metaBrace)
                metaEnd := metaBrace + StrLen(metaBody) + 1
                if (SubStr(oldJson, metaEnd, 1) = "}") {
                    jsonText := SubStr(oldJson, 1, metaBrace - 1) . AccountMetadata_SerializeAccount(account) . SubStr(oldJson, metaEnd + 1)
                    return AccountMetadata_WriteFileAtomic(path, jsonText)
                }
            }
            pullsJson := AccountMetadata_ExtractArrayValue(oldJson, "pulls")
            if (pullsJson = "")
                pullsJson := "[]"
        }
        registeredCardsJson := AccountMetadata_ExtractArrayValue(oldJson, "registeredCards")
        if (registeredCardsJson = "")
            registeredCardsJson := "[]"
        tradedCardsJson := AccountMetadata_ExtractObjectValue(oldJson, "tradedCards")
        if (tradedCardsJson = "")
            tradedCardsJson := "{}"
        sharedCardsJson := AccountMetadata_ExtractObjectValue(oldJson, "sharedCards")
        if (sharedCardsJson = "")
            sharedCardsJson := "{}"
    }

    jsonText := "{`r`n"
    jsonText .= "  ""deviceAccount"": """ . AccountMetadata_Escape(deviceAccount) . """,`r`n"
    jsonText .= "  ""metadata"": " . AccountMetadata_SerializeAccount(account) . ",`r`n"
    jsonText .= "  ""pulls"": " . pullsJson . ",`r`n"
    jsonText .= "  ""registeredCards"": " . registeredCardsJson . ",`r`n"
    jsonText .= "  ""tradedCards"": " . tradedCardsJson . ",`r`n"
    jsonText .= "  ""sharedCards"": " . sharedCardsJson . "`r`n"
    jsonText .= "}`r`n"

    return AccountMetadata_WriteFileAtomic(path, jsonText)
}

AccountMetadata_ReadTempStoreUnlocked(instance := "", deviceAccount := "") {
    store := AccountMetadata_NewStore()
    account := AccountMetadata_ReadAccountUnlocked(deviceAccount, instance, "")
    key := deviceAccount != "" ? AccountMetadata_DeviceKey(deviceAccount) : AccountMetadata_Key(instance, account["fileName"])
    store["accounts"][key] := account
    return store
}

AccountMetadata_WriteTempStoreUnlocked(store, instance := "", deviceAccount := "") {
    for key, account in store["accounts"] {
        targetDevice := account["deviceAccount"] != "" ? account["deviceAccount"] : AccountMetadata_DeviceFromKey(key)
        if (targetDevice != "")
            AccountMetadata_WriteAccountUnlocked(targetDevice, account)
    }
}

AccountMetadata_ParseStore(jsonText) {
    store := AccountMetadata_NewStore()
    accountsPos := InStr(jsonText, """accounts""")
    if (!accountsPos)
        return store

    accountsBrace := InStr(jsonText, "{", false, accountsPos)
    accountsBody := AccountMetadata_ExtractObjectBody(jsonText, accountsBrace)
    if (accountsBody = "")
        return store

    pos := 1
    while (RegExMatch(accountsBody, "s)""((?:[^""\\]|\\.)*)""\s*:", keyMatch, pos)) {
        key := AccountMetadata_Unescape(keyMatch1)
        valueStart := InStr(accountsBody, "{", false, pos + StrLen(keyMatch))
        if (!valueStart)
            break

        accountJson := "{" . AccountMetadata_ExtractObjectBody(accountsBody, valueStart) . "}"
        if (accountJson = "{}")
            break

        store["accounts"][key] := AccountMetadata_ParseAccount(accountJson)
        if (store["accounts"][key]["deviceAccount"] = "")
            store["accounts"][key]["deviceAccount"] := AccountMetadata_DeviceFromKey(key)
        pos := valueStart + StrLen(accountJson)
    }

    return store
}

AccountMetadata_ExtractObjectBody(ByRef text, bracePos) {
    if (!bracePos || SubStr(text, bracePos, 1) != "{")
        return ""

    depth := 0
    inString := false
    escaped := false
    len := StrLen(text)

    Loop, % len - bracePos + 1 {
        idx := bracePos + A_Index - 1
        ch := SubStr(text, idx, 1)

        if (inString) {
            if (escaped) {
                escaped := false
            } else if (ch = "\") {
                escaped := true
            } else if (ch = """") {
                inString := false
            }
            continue
        }

        if (ch = """") {
            inString := true
        } else if (ch = "{") {
            depth++
        } else if (ch = "}") {
            depth--
            if (depth = 0)
                return SubStr(text, bracePos + 1, idx - bracePos - 1)
        }
    }

    return ""
}

AccountMetadata_ExtractArrayBody(ByRef text, bracketPos) {
    if (!bracketPos || SubStr(text, bracketPos, 1) != "[")
        return ""

    depth := 0
    inString := false
    escaped := false
    len := StrLen(text)

    Loop, % len - bracketPos + 1 {
        idx := bracketPos + A_Index - 1
        ch := SubStr(text, idx, 1)

        if (inString) {
            if (escaped) {
                escaped := false
            } else if (ch = "\") {
                escaped := true
            } else if (ch = """") {
                inString := false
            }
            continue
        }

        if (ch = """") {
            inString := true
        } else if (ch = "[") {
            depth++
        } else if (ch = "]") {
            depth--
            if (depth = 0)
                return SubStr(text, bracketPos + 1, idx - bracketPos - 1)
        }
    }

    return ""
}

AccountMetadata_ExtractObjectValue(ByRef jsonText, key) {
    keyPos := InStr(jsonText, """" . key . """")
    objStart := keyPos ? InStr(jsonText, "{", false, keyPos) : 0
    if (!objStart)
        return ""
    return "{" . AccountMetadata_ExtractObjectBody(jsonText, objStart) . "}"
}

AccountMetadata_ExtractArrayValue(ByRef jsonText, key) {
    keyPos := InStr(jsonText, """" . key . """")
    arrStart := keyPos ? InStr(jsonText, "[", false, keyPos) : 0
    if (!arrStart)
        return "[]"
    return "[" . AccountMetadata_ExtractArrayBody(jsonText, arrStart) . "]"
}

AccountMetadata_ParseStringArray(json, key) {
    result := []
    arrayJson := AccountMetadata_ExtractArrayValue(json, key)
    pos := 1
    while (pos := RegExMatch(arrayJson, "s)""((?:[^""\\]|\\.)*)""", match, pos)) {
        result.Push(AccountMetadata_Unescape(match1))
        pos += StrLen(match)
    }
    return result
}

AccountMetadata_ParseString(json, key, defaultValue := "") {
    pattern := "s)""" . key . """\s*:\s*""((?:[^""\\]|\\.)*)"""
    if (RegExMatch(json, pattern, match))
        return AccountMetadata_Unescape(match1)
    return defaultValue
}

AccountMetadata_ParseNumber(json, key, defaultValue := 0) {
    pattern := "s)""" . key . """\s*:\s*(-?\d+)"
    if (RegExMatch(json, pattern, match))
        return match1 + 0
    return defaultValue
}

AccountMetadata_ParseBool(json, key, defaultValue := 0) {
    pattern := "s)""" . key . """\s*:\s*(true|false|1|0)"
    if (RegExMatch(json, pattern, match))
        return (match1 = "true" || match1 = "1") ? 1 : 0
    return defaultValue
}

AccountMetadata_ParseAccount(accountJson) {
    account := AccountMetadata_NewAccount(AccountMetadata_ParseString(accountJson, "instance"), AccountMetadata_ParseString(accountJson, "fileName"))
    account["deviceAccount"] := AccountMetadata_ParseString(accountJson, "deviceAccount")
    account["accountName"] := AccountMetadata_ParseString(accountJson, "accountName")
    if (account["accountName"] = "")
        account["accountName"] := AccountMetadata_ParseString(accountJson, "name")
    account["friendCode"] := AccountMetadata_ParseString(accountJson, "friendCode")
    account["language"] := AccountMetadata_ParseString(accountJson, "language")
    account["packCount"] := AccountMetadata_ParseNumber(accountJson, "packCount", account["packCount"])
    account["createdAt"] := AccountMetadata_NormalizeCreatedAt(AccountMetadata_ParseString(accountJson, "createdAt", AccountMetadata_ParseNumber(accountJson, "createdAt", account["createdAt"])))
    account["lastRenamedAt"] := AccountMetadata_NormalizeCreatedAt(AccountMetadata_ParseString(accountJson, "lastRenamedAt", AccountMetadata_ParseNumber(accountJson, "lastRenamedAt", account["lastRenamedAt"])))
    account["claimedShopPacks"] := AccountMetadata_ParseStringArray(accountJson, "claimedShopPacks")
    account["lastShopClaimAttempt"] := AccountMetadata_ParseString(accountJson, "lastShopClaimAttempt", AccountMetadata_ParseNumber(accountJson, "lastShopClaimAttempt", 0))
    account["lastPackPulled"] := AccountMetadata_ParseString(accountJson, "lastPackPulled", AccountMetadata_ParseNumber(accountJson, "lastPackPulled", 0))
    if (account["lastPackPulled"] = "" || account["lastPackPulled"] = "0")
        account["lastPackPulled"] := AccountMetadata_ParseString(accountJson, "lastModified", account["lastPackPulled"])
    account["lastSpecialPackPulled"] := AccountMetadata_ParseString(accountJson, "lastSpecialPackPulled", AccountMetadata_ParseNumber(accountJson, "lastSpecialPackPulled", 0))
    account["lastLoggedIn"] := AccountMetadata_ParseString(accountJson, "lastLoggedIn", AccountMetadata_ParseNumber(accountJson, "lastLoggedIn", 0))

    shinedustPos := InStr(accountJson, """shinedust""")
    shinedustBrace := shinedustPos ? InStr(accountJson, "{", false, shinedustPos) : 0
    if (shinedustBrace) {
        shinedustBody := AccountMetadata_ExtractObjectBody(accountJson, shinedustBrace)
        shinedustJson := "{" . shinedustBody . "}"
        account["shinedust"] := AccountMetadata_NewShinedust(AccountMetadata_ParseNumber(shinedustJson, "value", AccountMetadata_ParseString(shinedustJson, "value", -1)), AccountMetadata_ParseString(shinedustJson, "lastUpdatedAt", "0"))
    } else {
        account["shinedust"] := AccountMetadata_NewShinedust(AccountMetadata_ParseNumber(accountJson, "shinedust", -1), "0")
    }

    balancesPos := InStr(accountJson, """balances""")
    balancesBrace := balancesPos ? InStr(accountJson, "{", false, balancesPos) : 0
    if (balancesBrace) {
        balancesBody := AccountMetadata_ExtractObjectBody(accountJson, balancesBrace)
        balancesJson := "{" . balancesBody . "}"
        account["balances"] := AccountMetadata_NewBalances(AccountMetadata_ParseNumber(balancesJson, "packHourglasses", -1), AccountMetadata_ParseNumber(balancesJson, "wonderHourglasses", -1), AccountMetadata_ParseNumber(balancesJson, "shopTickets", -1), AccountMetadata_ParseString(balancesJson, "lastUpdatedAt", "0"))
    } else {
        account["balances"] := AccountMetadata_NewBalances()
    }

    flagsPos := InStr(accountJson, """flags""")
    flagsBrace := flagsPos ? InStr(accountJson, "{", false, flagsPos) : 0
    flagsBody := AccountMetadata_ExtractObjectBody(accountJson, flagsBrace)
    if (flagsBody != "") {
        flags := ["B", "X", "T", "R", "W", "H", "SH", "FI", "BT"]
        Loop, % flags.MaxIndex() {
            flag := flags[A_Index]
            flagPos := InStr(flagsBody, """" . flag . """")
            flagBrace := flagPos ? InStr(flagsBody, "{", false, flagPos) : 0
            flagBody := AccountMetadata_ExtractObjectBody(flagsBody, flagBrace)
            if (flagBody != "") {
                flagJson := "{" . flagBody . "}"
                flagObj := AccountMetadata_NewFlag(AccountMetadata_ParseBool(flagJson, "value"), AccountMetadata_ParseString(flagJson, "setAt"), AccountMetadata_ParseString(flagJson, "validUntil"))
                if (AccountMetadata_ParseBool(flagJson, "cleared"))
                    flagObj["cleared"] := 1
                account["flags"][flag] := flagObj
            }
        }
    }

    account["specialEvents"] := {}
    specialPos := InStr(accountJson, """specialEvents""")
    specialBrace := specialPos ? InStr(accountJson, "{", false, specialPos) : 0
    specialBody := AccountMetadata_ExtractObjectBody(accountJson, specialBrace)
    if (specialBody != "") {
        pos := 1
        Loop {
            if (!RegExMatch(specialBody, "s)""([^""]+)""\s*:\s*\{", m, pos))
                break
            eventName := m1
            eventNamePos := InStr(specialBody, """" . eventName . """", false, pos)
            eventBrace := eventNamePos ? InStr(specialBody, "{", false, eventNamePos) : 0
            eventBody := AccountMetadata_ExtractObjectBody(specialBody, eventBrace)
            if (eventBody = "" || eventBrace < 1) {
                pos := pos + 1
                continue
            }
            eventJson := "{" . eventBody . "}"
            claimCount := AccountMetadata_ParseNumber(eventJson, "claimCount", 0)
            lastClaimAt := AccountMetadata_ParseString(eventJson, "lastClaimAt", "")
            done := AccountMetadata_ParseBool(eventJson, "done", 0) ? 1 : 0
            nextCheckAt := AccountMetadata_ParseString(eventJson, "nextCheckAt", "")
            blockedBy := AccountMetadata_ParseString(eventJson, "blockedBy", "")
            if (claimCount > 0 || lastClaimAt != "" || done || nextCheckAt != "" || blockedBy != "")
                account["specialEvents"][eventName] := AccountMetadata_NewSpecialEventProgress(claimCount, lastClaimAt, done, nextCheckAt, blockedBy)
            pos := eventBrace + StrLen(eventBody) + 2
        }
    }

    return account
}

AccountMetadata_SerializeStore(store) {
    json := "{`r`n"
    json .= "  ""accounts"": {"

    firstAccount := true
    for key, account in store["accounts"] {
        if (SubStr(key, 1, 14) = "deviceAccount:")
            key := SubStr(key, 15)
        if (!firstAccount)
            json .= ","
        json .= "`r`n    """ . AccountMetadata_Escape(key) . """: " . AccountMetadata_SerializeAccount(account)
        firstAccount := false
    }

    if (!firstAccount)
        json .= "`r`n  "
    json .= "}`r`n"
    json .= "}`r`n"
    return json
}

AccountMetadata_SerializeAccount(account, indent := "") {
    flags := ["B", "X", "T", "R", "W", "H", "SH", "FI", "BT"]
    json := "{`r`n"
    firstField := true

    if (account["instance"] != "")
        AccountMetadata_AppendJsonString(json, firstField, "instance", account["instance"], "      ")
    if (account["fileName"] != "")
        AccountMetadata_AppendJsonString(json, firstField, "fileName", account["fileName"], "      ")
    if (account["accountName"] != "")
        AccountMetadata_AppendJsonString(json, firstField, "accountName", account["accountName"], "      ")
    if (account["friendCode"] != "")
        AccountMetadata_AppendJsonString(json, firstField, "friendCode", account["friendCode"], "      ")
    if (account["language"] != "")
        AccountMetadata_AppendJsonString(json, firstField, "language", account["language"], "      ")

    if (account["packCount"] != "" && (account["packCount"] + 0) != 0)
        AccountMetadata_AppendJsonNumber(json, firstField, "packCount", account["packCount"] + 0, "      ")

    createdAt := AccountMetadata_NormalizeCreatedAt(account["createdAt"])
    if (createdAt != "" && createdAt != "0")
        AccountMetadata_AppendJsonString(json, firstField, "createdAt", createdAt, "      ")

    lastRenamedAt := AccountMetadata_NormalizeCreatedAt(account["lastRenamedAt"])
    if (lastRenamedAt != "" && lastRenamedAt != "0")
        AccountMetadata_AppendJsonString(json, firstField, "lastRenamedAt", lastRenamedAt, "      ")

    claimedShopPacks := account["claimedShopPacks"]
    if (IsObject(claimedShopPacks) && claimedShopPacks.MaxIndex() != "") {
        AccountMetadata_AppendComma(json, firstField)
        json .= "      ""claimedShopPacks"": ["
        Loop, % claimedShopPacks.MaxIndex() {
            if (A_Index > 1)
                json .= ", "
            json .= """" . AccountMetadata_Escape(claimedShopPacks[A_Index]) . """"
        }
        json .= "]"
    }
    if (account["lastShopClaimAttempt"] != "" && account["lastShopClaimAttempt"] != "0")
        AccountMetadata_AppendJsonString(json, firstField, "lastShopClaimAttempt", account["lastShopClaimAttempt"], "      ")

    if (account["lastPackPulled"] != "" && account["lastPackPulled"] != "0")
        AccountMetadata_AppendJsonString(json, firstField, "lastPackPulled", account["lastPackPulled"], "      ")
    if (account["lastSpecialPackPulled"] != "" && account["lastSpecialPackPulled"] != "0")
        AccountMetadata_AppendJsonString(json, firstField, "lastSpecialPackPulled", account["lastSpecialPackPulled"], "      ")
    if (account["lastLoggedIn"] != "" && account["lastLoggedIn"] != "0")
        AccountMetadata_AppendJsonString(json, firstField, "lastLoggedIn", account["lastLoggedIn"], "      ")

    shinedust := AccountMetadata_NormalizeShinedust(account["shinedust"])
    if (shinedust["value"] != -1 || shinedust["lastUpdatedAt"] != "0") {
        AccountMetadata_AppendComma(json, firstField)
        json .= "      ""shinedust"": {"
        firstShinedust := true
        if (shinedust["value"] != -1)
            AccountMetadata_AppendJsonNumber(json, firstShinedust, "value", shinedust["value"] + 0, "")
        if (shinedust["lastUpdatedAt"] != "0")
            AccountMetadata_AppendJsonString(json, firstShinedust, "lastUpdatedAt", shinedust["lastUpdatedAt"], "")
        json .= "}"
    }

    balances := AccountMetadata_NormalizeBalances(account["balances"])
    if (balances["packHourglasses"] != -1 || balances["wonderHourglasses"] != -1 || balances["shopTickets"] != -1 || balances["lastUpdatedAt"] != "0") {
        AccountMetadata_AppendComma(json, firstField)
        json .= "      ""balances"": {"
        firstBal := true
        if (balances["packHourglasses"] != -1)
            AccountMetadata_AppendJsonNumber(json, firstBal, "packHourglasses", balances["packHourglasses"] + 0, "")
        if (balances["wonderHourglasses"] != -1)
            AccountMetadata_AppendJsonNumber(json, firstBal, "wonderHourglasses", balances["wonderHourglasses"] + 0, "")
        if (balances["shopTickets"] != -1)
            AccountMetadata_AppendJsonNumber(json, firstBal, "shopTickets", balances["shopTickets"] + 0, "")
        if (balances["lastUpdatedAt"] != "0")
            AccountMetadata_AppendJsonString(json, firstBal, "lastUpdatedAt", balances["lastUpdatedAt"], "")
        json .= "}"
    }

    flagsJson := ""
    firstFlag := true
    Loop, % flags.MaxIndex() {
        flag := flags[A_Index]
        flagObj := account["flags"][flag]
        if (!IsObject(flagObj))
            flagObj := AccountMetadata_NewFlag(0)

        if (!flagObj["value"] && flagObj["setAt"] = "" && flagObj["validUntil"] = "" && !flagObj["cleared"])
            continue

        if (!firstFlag)
            flagsJson .= ","
        flagsJson .= "`r`n        """ . flag . """: {"
        firstFlagField := true
        if (flagObj["value"])
            AccountMetadata_AppendJsonNumber(flagsJson, firstFlagField, "value", 1, "")
        if (flagObj["setAt"] != "")
            AccountMetadata_AppendJsonString(flagsJson, firstFlagField, "setAt", flagObj["setAt"], "")
        if (flagObj["validUntil"] != "")
            AccountMetadata_AppendJsonString(flagsJson, firstFlagField, "validUntil", flagObj["validUntil"], "")
        if (!flagObj["value"] && flagObj["cleared"])
            AccountMetadata_AppendJsonNumber(flagsJson, firstFlagField, "cleared", 1, "")
        flagsJson .= "}"
        firstFlag := false
    }

    if (flagsJson != "") {
        AccountMetadata_AppendComma(json, firstField)
        json .= "      ""flags"": {" . flagsJson . "`r`n      }"
    }

    specialEvents := AccountMetadata_NormalizeSpecialEvents(account["specialEvents"])
    specialJson := ""
    firstSpecial := true
    for eventName, progress in specialEvents {
        if (!firstSpecial)
            specialJson .= ","
        specialJson .= "`r`n        """ . AccountMetadata_Escape(eventName) . """: {"
        firstSpecialField := true
        if ((progress["claimCount"] + 0) != 0)
            AccountMetadata_AppendJsonNumber(specialJson, firstSpecialField, "claimCount", progress["claimCount"] + 0, "")
        if (progress["lastClaimAt"] != "")
            AccountMetadata_AppendJsonString(specialJson, firstSpecialField, "lastClaimAt", progress["lastClaimAt"], "")
        if (progress["done"]) {
            AccountMetadata_AppendJsonBool(specialJson, firstSpecialField, "done", true, "")
            if (progress["blockedBy"] != "")
                AccountMetadata_AppendJsonString(specialJson, firstSpecialField, "blockedBy", progress["blockedBy"], "")
        }
        if (progress["nextCheckAt"] != "")
            AccountMetadata_AppendJsonString(specialJson, firstSpecialField, "nextCheckAt", progress["nextCheckAt"], "")
        specialJson .= "}"
        firstSpecial := false
    }
    if (specialJson != "") {
        AccountMetadata_AppendComma(json, firstField)
        json .= "      ""specialEvents"": {" . specialJson . "`r`n      }"
    }

    if (!firstField)
        json .= "`r`n"
    json .= "    }"
    return json
}

AccountMetadata_AppendComma(ByRef json, ByRef firstField) {
    if (!firstField)
        json .= ",`r`n"
    firstField := false
}

AccountMetadata_AppendJsonString(ByRef json, ByRef firstField, key, value, indent) {
    AccountMetadata_AppendComma(json, firstField)
    json .= indent . """" . key . """: """ . AccountMetadata_Escape(value) . """"
}

AccountMetadata_AppendJsonNumber(ByRef json, ByRef firstField, key, value, indent) {
    AccountMetadata_AppendComma(json, firstField)
    json .= indent . """" . key . """: " . value
}

AccountMetadata_AppendJsonBool(ByRef json, ByRef firstField, key, value, indent) {
    AccountMetadata_AppendComma(json, firstField)
    json .= indent . """" . key . """: " . (value ? "true" : "false")
}

AccountMetadata_FindKey(ByRef store, instance, fileName, filePath := "", deviceAccount := "") {
    if (deviceAccount = "")
        deviceAccount := AccountMetadata_GetDeviceAccountFromFile(filePath)

    if (deviceAccount != "") {
        deviceKey := AccountMetadata_DeviceKey(deviceAccount)
        if (store["accounts"].HasKey(deviceKey))
            return deviceKey

        legacyKey := AccountMetadata_Key(instance, fileName)
        if (store["accounts"].HasKey(legacyKey)) {
            account := store["accounts"][legacyKey]
            store["accounts"].Delete(legacyKey)
            account["deviceAccount"] := deviceAccount
            store["accounts"][deviceKey] := account
            return deviceKey
        }

        for key, account in store["accounts"] {
            if (account["deviceAccount"] = deviceAccount) {
                if (key != deviceKey) {
                    store["accounts"].Delete(key)
                    store["accounts"][deviceKey] := account
                }
                return deviceKey
            }
        }
    }

    legacyKey := AccountMetadata_Key(instance, fileName)
    if (store["accounts"].HasKey(legacyKey))
        return legacyKey

    for key, account in store["accounts"] {
        if (account["instance"] = instance && account["fileName"] = fileName)
            return key
    }

    return deviceAccount != "" ? AccountMetadata_DeviceKey(deviceAccount) : legacyKey
}

AccountMetadata_EnsureAccount(ByRef store, instance, fileName, filePath := "", deviceAccount := "") {
    key := AccountMetadata_FindKey(store, instance, fileName, filePath, deviceAccount)
    if (!store["accounts"].HasKey(key)) {
        account := AccountMetadata_NewAccount(instance, fileName)
        if (deviceAccount = "")
            deviceAccount := AccountMetadata_GetDeviceAccountFromFile(filePath)
        account["deviceAccount"] := deviceAccount

        store["accounts"][key] := account
    }

    if (deviceAccount = "")
        deviceAccount := AccountMetadata_GetDeviceAccountFromFile(filePath)
    if (deviceAccount != "" && store["accounts"][key]["deviceAccount"] = "")
        store["accounts"][key]["deviceAccount"] := deviceAccount
    store["accounts"][key]["instance"] := instance
    store["accounts"][key]["fileName"] := fileName
    if (store["accounts"][key]["createdAt"] = "" || store["accounts"][key]["createdAt"] = "0")
        store["accounts"][key]["createdAt"] := AccountMetadata_ExtractCreatedAt(fileName)

    return store["accounts"][key]
}

AccountMetadata_MergeAccount(baseAccount, patchAccount, preserveCleared := false) {
    if (!IsObject(baseAccount))
        baseAccount := AccountMetadata_NewAccount(patchAccount["instance"], patchAccount["fileName"])

    if (patchAccount["deviceAccount"] != "")
        baseAccount["deviceAccount"] := patchAccount["deviceAccount"]
    if (patchAccount["instance"] != "")
        baseAccount["instance"] := patchAccount["instance"]
    if (patchAccount["fileName"] != "")
        baseAccount["fileName"] := patchAccount["fileName"]
    if (patchAccount["accountName"] != "" && patchAccount["accountName"] != "Unknown")
        baseAccount["accountName"] := patchAccount["accountName"]
    if (patchAccount["friendCode"] != "" && patchAccount["friendCode"] != "Unknown") {
        cleanFriendCode := RegExReplace(patchAccount["friendCode"], "\D", "")
        if (RegExMatch(cleanFriendCode, "^\d{16}$"))
            baseAccount["friendCode"] := cleanFriendCode
    }
    if (patchAccount["language"] != "")
        baseAccount["language"] := patchAccount["language"]

    if (patchAccount["packCount"] != "" && (patchAccount["packCount"] + 0) > 0)
        baseAccount["packCount"] := patchAccount["packCount"] + 0
    if (patchAccount["createdAt"] != "" && patchAccount["createdAt"] != "0")
        baseAccount["createdAt"] := patchAccount["createdAt"]
    if (patchAccount["lastRenamedAt"] != "" && patchAccount["lastRenamedAt"] != "0")
        baseAccount["lastRenamedAt"] := patchAccount["lastRenamedAt"]
    if (IsObject(patchAccount["claimedShopPacks"]) && patchAccount["claimedShopPacks"].MaxIndex() != "")
        baseAccount["claimedShopPacks"] := patchAccount["claimedShopPacks"]
    if (patchAccount["lastShopClaimAttempt"] != "" && patchAccount["lastShopClaimAttempt"] != "0")
        baseAccount["lastShopClaimAttempt"] := patchAccount["lastShopClaimAttempt"]
    if (patchAccount["lastPackPulled"] != "" && patchAccount["lastPackPulled"] != "0")
        baseAccount["lastPackPulled"] := patchAccount["lastPackPulled"]
    if (patchAccount["lastSpecialPackPulled"] != "" && patchAccount["lastSpecialPackPulled"] != "0")
        baseAccount["lastSpecialPackPulled"] := patchAccount["lastSpecialPackPulled"]
    if (patchAccount["lastLoggedIn"] != "" && patchAccount["lastLoggedIn"] != "0")
        baseAccount["lastLoggedIn"] := patchAccount["lastLoggedIn"]

    patchShinedust := AccountMetadata_NormalizeShinedust(patchAccount["shinedust"])
    if (patchShinedust["lastUpdatedAt"] != "0" || patchShinedust["value"] != -1)
        baseAccount["shinedust"] := patchShinedust

    patchBalances := AccountMetadata_NormalizeBalances(patchAccount["balances"])
    if (patchBalances["lastUpdatedAt"] != "0" || patchBalances["packHourglasses"] != -1 || patchBalances["wonderHourglasses"] != -1 || patchBalances["shopTickets"] != -1)
        baseAccount["balances"] := patchBalances

    if (!IsObject(baseAccount["flags"]))
        baseAccount["flags"] := {}
    flags := ["B", "X", "T", "R", "W", "H", "SH", "FI", "BT"]
    Loop, % flags.MaxIndex() {
        flag := flags[A_Index]
        patchFlag := patchAccount["flags"][flag]
        if (!IsObject(patchFlag))
            continue
        if (!patchFlag["value"] && patchFlag["cleared"]) {
            clearedObj := AccountMetadata_NewFlag(0)
            if (preserveCleared)
                clearedObj["cleared"] := 1
            baseAccount["flags"][flag] := clearedObj
        } else if (patchFlag["value"] || patchFlag["setAt"] != "" || patchFlag["validUntil"] != "")
            baseAccount["flags"][flag] := patchFlag
        else if (!baseAccount["flags"].HasKey(flag))
            baseAccount["flags"][flag] := AccountMetadata_NewFlag(0)
    }

    if (!IsObject(baseAccount["specialEvents"]))
        baseAccount["specialEvents"] := {}
    patchSpecial := AccountMetadata_NormalizeSpecialEvents(patchAccount["specialEvents"])
    for eventName, progress in patchSpecial {
        baseAccount["specialEvents"][eventName] := progress
    }

    return baseAccount
}

AccountMetadata_SaveTempAccount(instance, fileName, account) {
    if (instance = "" && RegExMatch(A_ScriptName, "i)^\d+\.ahk$"))
        instance := AccountMetadata_CurrentInstance()
    deviceAccount := account["deviceAccount"]
    if (deviceAccount = "")
        deviceAccount := AccountMetadata_CurrentDeviceAccount()
    if (deviceAccount = "")
        return false
    hFileLock := AccountMetadata_AcquireAccountFileLock(deviceAccount)
    if (!hFileLock)
        return false
    account["deviceAccount"] := deviceAccount
    tempStore := AccountMetadata_ReadTempStoreUnlocked(instance, deviceAccount)
    key := AccountMetadata_FindKey(tempStore, instance, fileName, "", account["deviceAccount"])
    baseAccount := tempStore["accounts"].HasKey(key) ? tempStore["accounts"][key] : AccountMetadata_NewAccount(instance, fileName)
    if (instance != "")
        account["instance"] := instance
    if (fileName != "")
        account["fileName"] := fileName
    mergedAccount := AccountMetadata_MergeAccount(baseAccount, account, false)
    newKey := mergedAccount["deviceAccount"] != "" ? AccountMetadata_DeviceKey(mergedAccount["deviceAccount"]) : AccountMetadata_Key(instance, fileName)
    if (key != newKey && tempStore["accounts"].HasKey(key))
        tempStore["accounts"].Delete(key)
    tempStore["accounts"][newKey] := mergedAccount
    AccountMetadata_WriteTempStoreUnlocked(tempStore, instance, deviceAccount)
    AccountMetadata_ReleaseAccountFileLock(hFileLock)
    return true
}

AccountMetadata_CloseTempForInstance(instance := "", deviceAccount := "") {
    return true
}

AccountMetadata_MergeAllTemp() {
    helperPath := AccountMetadata_HelperPath()
    if (FileExist(helperPath)) {
        root := getScriptBaseFolder()
        RunWait, % """" . helperPath . """ --root """ . root . """ merge-metadata",, Hide
        return !ErrorLevel
    }

    return AccountMetadata_MergeAllTemp_AhkFallback()
}

AccountMetadata_Ensure() {
    helperPath := AccountMetadata_HelperPath()
    if (!FileExist(helperPath))
        return false

    root := getScriptBaseFolder()
    command := """" . helperPath . """ --root """ . root . """ ensure-metadata"
    if (AccountMetadata_MigrationNeeded()) {
        MsgBox, 64, Account Data Migration, PTCGPB needs to convert your legacy metadata and card database into per-account files.`n`nThis can take longer when you have many accounts. A progress window will be shown while the conversion runs.
        return AccountMetadata_RunWithMigrationProgress(command)
    }

    RunWait, %command%,, Hide
    return !ErrorLevel
}

AccountMetadata_MigrationNeeded() {
    accountDir := AccountMetadata_AccountDir()
    hasAccountFiles := false
    if (FileExist(accountDir)) {
        Loop, Files, %accountDir%\*.json, F
        {
            hasAccountFiles := true
            break
        }
    }

    if (FileExist(AccountMetadata_Path()))
        return true

    if (FileExist(getScriptBaseFolder() . "\Accounts\Cards\Card_Database.csv"))
        return true

    if (!hasAccountFiles) {
        savedDir := getScriptBaseFolder() . "\Accounts\Saved"
        if (FileExist(savedDir)) {
            Loop, Files, %savedDir%\*.xml, R
                return true
        }
    }

    return false
}

AccountMetadata_RunWithMigrationProgress(command) {
    progressPath := getScriptBaseFolder() . "\Accounts\Saved\metadata_migration_progress.txt"
    FileDelete, %progressPath%

    Run, %command%,, Hide, helperPid
    if (ErrorLevel)
        return false

    Progress, M B1 FS10 ZH0 FM10 WM700 W480, Starting account data migration..., Account Data Migration, Account Data Migration
    lastPercent := 0
    lastMessage := "Starting account data migration..."

    Loop {
        if (FileExist(progressPath)) {
            FileRead, progressText, %progressPath%
            progressText := Trim(progressText, "`r`n ")
            if (progressText != "") {
                parts := StrSplit(progressText, "|")
                if (parts.MaxIndex() >= 1)
                    lastPercent := parts[1] + 0
                if (parts.MaxIndex() >= 2 && parts[2] != "")
                    lastMessage := parts[2]
                Progress, %lastPercent%, %lastMessage%, Account Data Migration, Account Data Migration
            }
        } else {
            if (lastPercent < 5)
                Progress, 5, Preparing account data migration..., Account Data Migration, Account Data Migration
        }

        Process, Exist, %helperPid%
        if (!ErrorLevel)
            break
        Sleep, 250
    }

    Progress, 100, Account data migration complete, Account Data Migration, Account Data Migration
    Sleep, 300
    Progress, Off

    Process, WaitClose, %helperPid%, 1
    return true
}

AccountMetadata_MergeAllTemp_AhkFallback() {
    return true
}

AccountMetadata_Get(instance, fileName, filePath := "") {
    deviceAccount := AccountMetadata_GetDeviceAccountFromFile(filePath)
    if (deviceAccount = "")
        deviceAccount := AccountMetadata_CurrentDeviceAccount()

    if (deviceAccount != "")
        return AccountMetadata_ReadAccountUnlocked(deviceAccount, instance, fileName)

    hMutex := AccountMetadata_AcquireLock()
    if (!hMutex)
        return AccountMetadata_NewAccount(instance, fileName)

    store := AccountMetadata_ReadStoreUnlocked()
    account := AccountMetadata_EnsureAccount(store, instance, fileName, filePath, deviceAccount)
    AccountMetadata_ReleaseLock(hMutex)

    return account
}

AccountMetadata_GetPackCountMap() {
    static fileCache := "", helperCache := "", helperCacheAt := 0
    if (!IsObject(fileCache))
        fileCache := {}

    if (IsObject(helperCache) && helperCache.Count() > 0 && helperCacheAt && (DllCall("kernel32\GetTickCount64", "Int64") - helperCacheAt) < 15000)
        return helperCache

    result := {}
    accountDir := AccountMetadata_AccountDir()

    if (FileExist(accountDir)) {
        if (fileCache.Count() = 0) {
            helperPath := AccountMetadata_HelperPath()
            if (FileExist(helperPath)) {
                root := getScriptBaseFolder()
                outPath := A_Temp . "\ptcgpb_pack_counts_" . DllCall("GetCurrentProcessId", "UInt") . "_" . A_TickCount . ".tsv"
                if (FileExist(outPath))
                    FileDelete, %outPath%
                command := """" . helperPath . """ --root """ . root . """ export-pack-counts --out """ . outPath . """"
                RunWait, %command%,, Hide UseErrorLevel
                if (!ErrorLevel && FileExist(outPath)) {
                    FileRead, tsvText, % "*P65001 " . outPath
                    FileDelete, %outPath%
                    Loop, Parse, tsvText, `n, `r
                    {
                        if (A_LoopField = "")
                            continue
                        tabPos := InStr(A_LoopField, "`t")
                        if (!tabPos)
                            continue
                        fn := SubStr(A_LoopField, 1, tabPos - 1)
                        pc := SubStr(A_LoopField, tabPos + 1) + 0
                        if (fn != "")
                            result[fn] := pc
                    }
                    if (result.Count() > 0) {
                        helperCache := result
                        helperCacheAt := DllCall("kernel32\GetTickCount64", "Int64")
                        return result
                    }
                }
                if (FileExist(outPath))
                    FileDelete, %outPath%
            }
        }
        seen := {}
        Loop, Files, %accountDir%\*.json, F
        {
            fname := A_LoopFileName
            seen[fname] := true
            sig := A_LoopFileTimeModified . "|" . A_LoopFileSize
            entry := fileCache.HasKey(fname) ? fileCache[fname] : ""
            if (!IsObject(entry) || entry.sig != sig) {
                jsonText := AccountMetadata_ReadUtf8(A_LoopFileFullPath)
                metadataJson := AccountMetadata_ExtractObjectValue(jsonText, "metadata")
                fileName := metadataJson != "" ? AccountMetadata_ParseString(metadataJson, "fileName") : ""
                packCount := metadataJson != "" ? (AccountMetadata_ParseNumber(metadataJson, "packCount", 0) + 0) : 0
                entry := {sig: sig, fileName: fileName, packCount: packCount}
                fileCache[fname] := entry
            }
            if (entry.fileName != "")
                result[entry.fileName] := entry.packCount
        }

        if (fileCache.Count() > seen.Count()) {
            stale := []
            for fname in fileCache {
                if (!seen.HasKey(fname))
                    stale.Push(fname)
            }
            for idx, fname in stale
                fileCache.Delete(fname)
        }

        if (result.Count() > 0)
            return result
    }

    hMutex := AccountMetadata_AcquireLock()
    if (!hMutex)
        return result

    store := AccountMetadata_ReadStoreUnlocked()
    for key, account in store["accounts"] {
        fileName := account["fileName"]
        if (fileName = "")
            continue

        packCount := account["packCount"]
        if (packCount = "")
            packCount := AccountMetadata_ExtractPackCount(fileName)

        result[fileName] := packCount + 0
    }

    AccountMetadata_ReleaseLock(hMutex)
    return result
}

AccountMetadata_SaveAccount(instance, fileName, account) {
    deviceAccount := account["deviceAccount"]
    if (deviceAccount = "")
        deviceAccount := AccountMetadata_CurrentDeviceAccount()
    if (deviceAccount != "") {
        hFileLock := AccountMetadata_AcquireAccountFileLock(deviceAccount)
        if (!hFileLock)
            return false
        account["deviceAccount"] := deviceAccount
        existing := AccountMetadata_ReadAccountUnlocked(deviceAccount, instance, fileName)
        account["instance"] := instance
        account["fileName"] := fileName
        if ((account["packCount"] = "" || (account["packCount"] + 0) = 0) && (existing["packCount"] + 0) > 0)
            account["packCount"] := existing["packCount"]
        merged := AccountMetadata_MergeAccount(existing, account)
        saved := AccountMetadata_WriteAccountUnlocked(deviceAccount, merged)
        AccountMetadata_ReleaseAccountFileLock(hFileLock)
        return saved
    }

    hMutex := AccountMetadata_AcquireLock()
    if (!hMutex)
        return false

    store := AccountMetadata_ReadStoreUnlocked()
    key := AccountMetadata_FindKey(store, instance, fileName, "", account["deviceAccount"])
    account["instance"] := instance
    account["fileName"] := fileName
    if ((account["createdAt"] = "" || account["createdAt"] = "0") && store["accounts"].HasKey(key) && store["accounts"][key]["createdAt"] != "" && store["accounts"][key]["createdAt"] != "0")
        account["createdAt"] := store["accounts"][key]["createdAt"]
    else if (account["createdAt"] = "" || account["createdAt"] = "0")
        account["createdAt"] := AccountMetadata_ExtractCreatedAt(fileName)
    if (store["accounts"].HasKey(key))
        account["shinedust"] := AccountMetadata_NormalizeShinedust(store["accounts"][key]["shinedust"])
    else
        account["shinedust"] := AccountMetadata_NormalizeShinedust(account["shinedust"])
    if (store["accounts"].HasKey(key) && store["accounts"][key]["lastLoggedIn"] != "")
        account["lastLoggedIn"] := store["accounts"][key]["lastLoggedIn"]
    else if (account["lastLoggedIn"] = "")
        account["lastLoggedIn"] := "0"
    if (store["accounts"].HasKey(key) && store["accounts"][key]["lastPackPulled"] != "" && store["accounts"][key]["lastPackPulled"] != "0")
        account["lastPackPulled"] := store["accounts"][key]["lastPackPulled"]
    else if (account["lastPackPulled"] = "")
        account["lastPackPulled"] := "0"
    if (store["accounts"].HasKey(key) && store["accounts"][key]["lastSpecialPackPulled"] != "" && store["accounts"][key]["lastSpecialPackPulled"] != "0")
        account["lastSpecialPackPulled"] := store["accounts"][key]["lastSpecialPackPulled"]
    else if (account["lastSpecialPackPulled"] = "")
        account["lastSpecialPackPulled"] := "0"
    if (!IsObject(account["flags"]))
        account["flags"] := {}
    if (store["accounts"].HasKey(key) && IsObject(store["accounts"][key]["flags"]) && store["accounts"][key]["flags"].HasKey("W"))
        account["flags"]["W"] := store["accounts"][key]["flags"]["W"]
    store["accounts"][key] := account
    AccountMetadata_WriteStoreUnlocked(store)
    AccountMetadata_ReleaseLock(hMutex)
    return true
}

AccountMetadata_BulkMoveToInstances(moves) {
    if (AccountMetadata_UseTempWrites() && !FileExist(AccountMetadata_Path())) {
        if (!IsObject(moves))
            return true
        for _, move in moves {
            fileName := move["fileName"]
            newInstance := move["instance"]
            deviceAccount := move["deviceAccount"]
            if (deviceAccount = "" || fileName = "" || newInstance = "")
                continue
            hFileLock := AccountMetadata_AcquireAccountFileLock(deviceAccount)
            if (!hFileLock)
                continue
            account := AccountMetadata_ReadAccountUnlocked(deviceAccount, newInstance, fileName)
            if (account["instance"] != newInstance || account["fileName"] != fileName || account["createdAt"] = "" || account["createdAt"] = "0") {
                account["deviceAccount"] := deviceAccount
                account["instance"] := newInstance
                account["fileName"] := fileName
                if (account["packCount"] = "")
                    account["packCount"] := AccountMetadata_ExtractPackCount(fileName)
                if (account["createdAt"] = "" || account["createdAt"] = "0")
                    account["createdAt"] := AccountMetadata_ExtractCreatedAt(fileName)
                AccountMetadata_WriteAccountUnlocked(deviceAccount, account)
            }
            AccountMetadata_ReleaseAccountFileLock(hFileLock)
        }
        return true
    }

    hMutex := AccountMetadata_AcquireLock()
    if (!hMutex)
        return false

    store := AccountMetadata_ReadStoreUnlocked()
    fileNameToKey := {}
    deviceToKey := {}

    for key, account in store["accounts"] {
        existingFileName := account["fileName"]
        if (existingFileName != "")
            fileNameToKey[existingFileName] := key

        existingDevice := account["deviceAccount"]
        if (existingDevice != "")
            deviceToKey[existingDevice] := key
    }

    if (IsObject(moves)) {
        for _, move in moves {
            fileName := move["fileName"]
            newInstance := move["instance"]
            if (fileName = "" || newInstance = "")
                continue

            deviceAccount := move["deviceAccount"]
            foundKey := ""

            if (deviceAccount != "" && deviceToKey.HasKey(deviceAccount))
                foundKey := deviceToKey[deviceAccount]
            else if (fileNameToKey.HasKey(fileName))
                foundKey := fileNameToKey[fileName]

            account := ""
            if (foundKey != "" && store["accounts"].HasKey(foundKey)) {
                account := store["accounts"][foundKey]
                store["accounts"].Delete(foundKey)
            }
            if (!IsObject(account))
                account := AccountMetadata_NewAccount(newInstance, fileName)

            if (deviceAccount != "")
                account["deviceAccount"] := deviceAccount
            account["instance"] := newInstance
            account["fileName"] := fileName
            if (account["packCount"] = "")
                account["packCount"] := AccountMetadata_ExtractPackCount(fileName)
            if (account["createdAt"] = "" || account["createdAt"] = "0")
                account["createdAt"] := AccountMetadata_ExtractCreatedAt(fileName)

            newKey := account["deviceAccount"] != "" ? AccountMetadata_DeviceKey(account["deviceAccount"]) : AccountMetadata_Key(newInstance, fileName)
            store["accounts"][newKey] := account

            fileNameToKey[fileName] := newKey
            if (account["deviceAccount"] != "")
                deviceToKey[account["deviceAccount"]] := newKey
        }
    }

    AccountMetadata_WriteStoreUnlocked(store)
    AccountMetadata_ReleaseLock(hMutex)
    return true
}

AccountMetadata_SetFlag(instance, fileName, flag, value, validUntil := "") {
    if (AccountMetadata_UseTempWrites()) {
        deviceAccount := AccountMetadata_CurrentDeviceAccount()
        if (deviceAccount = "" && instance != "" && fileName != "") {
            xmlPath := getScriptBaseFolder() . "\Accounts\Saved\" . instance . "\" . fileName
            deviceAccount := AccountMetadata_GetDeviceAccountFromFile(xmlPath)
        }
        if (deviceAccount != "") {
            hFileLock := AccountMetadata_AcquireAccountFileLock(deviceAccount)
            if (!hFileLock)
                return false
            existing := AccountMetadata_ReadAccountUnlocked(deviceAccount, instance, fileName)
            if (!IsObject(existing["flags"]))
                existing["flags"] := {}
            if (!existing["flags"].HasKey(flag))
                existing["flags"][flag] := AccountMetadata_NewFlag(0)

            oldValue := existing["flags"][flag]["value"]
            newValue := value ? 1 : 0
            existing["flags"][flag]["value"] := newValue
            if (newValue) {
                if (oldValue != newValue || existing["flags"][flag]["setAt"] = "")
                    existing["flags"][flag]["setAt"] := AccountMetadata_Now()
                if (validUntil != "")
                    existing["flags"][flag]["validUntil"] := validUntil
                existing["flags"][flag].Delete("cleared")
            } else {
                existing["flags"][flag]["setAt"] := ""
                existing["flags"][flag]["validUntil"] := ""
                existing["flags"][flag]["cleared"] := 1
            }
            existing["deviceAccount"] := deviceAccount
            if (instance != "")
                existing["instance"] := instance
            if (fileName != "")
                existing["fileName"] := fileName
            saved := AccountMetadata_WriteAccountUnlocked(deviceAccount, existing)
            AccountMetadata_ReleaseAccountFileLock(hFileLock)
            return saved
        }
        if (!FileExist(AccountMetadata_Path()))
            return false
    }

    hMutex := AccountMetadata_AcquireLock()
    if (!hMutex)
        return false

    store := AccountMetadata_ReadStoreUnlocked()
    account := AccountMetadata_EnsureAccount(store, instance, fileName, "")
    if (!account["flags"].HasKey(flag))
        account["flags"][flag] := AccountMetadata_NewFlag(0)

    oldValue := account["flags"][flag]["value"]
    account["flags"][flag]["value"] := value ? 1 : 0
    if (oldValue != account["flags"][flag]["value"] || account["flags"][flag]["setAt"] = "")
        account["flags"][flag]["setAt"] := value ? AccountMetadata_Now() : ""
    if (!value) {
        account["flags"][flag]["setAt"] := ""
        account["flags"][flag]["validUntil"] := ""
    } else if (validUntil != "") {
        account["flags"][flag]["validUntil"] := validUntil
    }

    key := account["deviceAccount"] != "" ? AccountMetadata_DeviceKey(account["deviceAccount"]) : AccountMetadata_Key(instance, fileName)
    store["accounts"][key] := account
    AccountMetadata_WriteStoreUnlocked(store)
    AccountMetadata_ReleaseLock(hMutex)
    return true
}

; Atomically reserve an account for one forced injection. The shared metadata
; mutex prevents duplicate XMLs in concurrent instances from both claiming it.
AccountMetadata_TryClaimForceInject(instance, fileName, filePath) {
    deviceAccount := AccountMetadata_GetDeviceAccountFromFile(filePath)
    if (deviceAccount = "")
        return false

    hFileLock := AccountMetadata_AcquireAccountFileLock(deviceAccount)
    if (!hFileLock)
        return false

    account := AccountMetadata_ReadAccountUnlocked(deviceAccount, instance, fileName)
    if (!IsObject(account["flags"]))
        account["flags"] := {}
    if (!account["flags"].HasKey("FI"))
        account["flags"]["FI"] := AccountMetadata_NewFlag(0)

    if (account["flags"]["FI"]["value"]) {
        AccountMetadata_ReleaseAccountFileLock(hFileLock)
        return false
    }

    account["deviceAccount"] := deviceAccount
    account["instance"] := instance
    account["fileName"] := fileName
    account["flags"]["FI"]["value"] := 1
    account["flags"]["FI"]["setAt"] := AccountMetadata_Now()
    account["flags"]["FI"]["validUntil"] := ""
    saved := AccountMetadata_WriteAccountUnlocked(deviceAccount, account)
    AccountMetadata_ReleaseAccountFileLock(hFileLock)
    return saved
}

; Sets fields on the account of a device account, creating it if needed. The caller
; passes the values (fields). fillFromFileName names the field that is derived from the
; file name ("createdAt" or "packCount"); onlyIfUnset skips the update when that field
; already has a value.
AccountMetadata_SetDeviceFields(deviceAccount, fields, instance := "", fileName := "", fillFromFileName := "createdAt", onlyIfUnset := "") {
    if (AccountMetadata_UseTempWrites()) {
        if (deviceAccount = "")
            return false
        hFileLock := AccountMetadata_AcquireAccountFileLock(deviceAccount)
        if (!hFileLock)
            return false
        account := AccountMetadata_ReadAccountUnlocked(deviceAccount, instance, fileName)
        if (onlyIfUnset != "" && account[onlyIfUnset] != "") {
            AccountMetadata_ReleaseAccountFileLock(hFileLock)
            return true
        }
        account["deviceAccount"] := deviceAccount
        if (instance != "")
            account["instance"] := instance
        if (fileName != "") {
            account["fileName"] := fileName
            if (fillFromFileName = "packCount") {
                if (account["packCount"] = "")
                    account["packCount"] := AccountMetadata_ExtractPackCount(fileName)
            } else if (account["createdAt"] = "" || account["createdAt"] = "0") {
                account["createdAt"] := AccountMetadata_ExtractCreatedAt(fileName)
            }
        }
        for field, value in fields
            account[field] := value
        saved := AccountMetadata_WriteAccountUnlocked(deviceAccount, account)
        AccountMetadata_ReleaseAccountFileLock(hFileLock)
        return saved
    }

    hMutex := AccountMetadata_AcquireLock()
    if (!hMutex)
        return false

    store := AccountMetadata_ReadStoreUnlocked()
    key := AccountMetadata_FindKey(store, instance, fileName, "", deviceAccount)
    if (store["accounts"].HasKey(key)) {
        account := store["accounts"][key]
    } else {
        account := AccountMetadata_NewAccount(instance, fileName)
        account["deviceAccount"] := deviceAccount
    }

    if (onlyIfUnset != "" && account[onlyIfUnset] != "") {
        AccountMetadata_ReleaseLock(hMutex)
        return true
    }

    account["deviceAccount"] := deviceAccount
    if (instance != "")
        account["instance"] := instance
    if (fileName != "") {
        account["fileName"] := fileName
        if (fillFromFileName = "packCount") {
            if (account["packCount"] = "")
                account["packCount"] := AccountMetadata_ExtractPackCount(fileName)
        } else if (account["createdAt"] = "" || account["createdAt"] = "0") {
            account["createdAt"] := AccountMetadata_ExtractCreatedAt(fileName)
        }
    }
    for field, value in fields
        account[field] := value

    newKey := AccountMetadata_DeviceKey(deviceAccount)
    if (key != newKey && store["accounts"].HasKey(key))
        store["accounts"].Delete(key)
    store["accounts"][newKey] := account
    AccountMetadata_WriteStoreUnlocked(store)
    AccountMetadata_ReleaseLock(hMutex)
    return true
}

AccountMetadata_SetShinedust(deviceAccount, shinedustValue, instance := "", fileName := "") {
    if (deviceAccount = "")
        return false
    return AccountMetadata_SetDeviceFields(deviceAccount, {"shinedust": AccountMetadata_NewShinedust(shinedustValue, AccountMetadata_Now())}, instance, fileName, "packCount")
}

AccountMetadata_SetBalances(deviceAccount, shinedustValue, packHG, wonderHG, shopTickets, instance := "", fileName := "") {
    if (deviceAccount = "")
        return false
    nowTs := AccountMetadata_Now()
    fields := {"balances": AccountMetadata_NewBalances(packHG, wonderHG, shopTickets, nowTs)}
    if (shinedustValue != "" && (shinedustValue + 0) >= 9 && (shinedustValue + 0) <= 9999999)
        fields["shinedust"] := AccountMetadata_NewShinedust(shinedustValue + 0, nowTs)
    return AccountMetadata_SetDeviceFields(deviceAccount, fields, instance, fileName, "packCount")
}

AccountMetadata_SetLastPackPulledNow(deviceAccount, instance := "", fileName := "") {
    if (deviceAccount = "")
        return false
    return AccountMetadata_SetDeviceFields(deviceAccount, {"lastPackPulled": AccountMetadata_Now()}, instance, fileName)
}

AccountMetadata_SetLastSpecialPackPulledNow(deviceAccount, instance := "", fileName := "") {
    if (deviceAccount = "")
        return false
    return AccountMetadata_SetDeviceFields(deviceAccount, {"lastSpecialPackPulled": AccountMetadata_Now()}, instance, fileName)
}

AccountMetadata_SetLastLoggedInNow(deviceAccount, instance := "", fileName := "") {
    if (deviceAccount = "")
        return false
    return AccountMetadata_SetDeviceFields(deviceAccount, {"lastLoggedIn": AccountMetadata_Now()}, instance, fileName)
}

AccountMetadata_SetLanguage(deviceAccount, language, instance := "", fileName := "") {
    language := Trim(language)
    if (deviceAccount = "" || language = "")
        return false
    return AccountMetadata_SetDeviceFields(deviceAccount, {"language": language}, instance, fileName)
}

AccountMetadata_ClearFlagEverywhere(flag) {
    if (AccountMetadata_MigrationNeeded())
        AccountMetadata_Ensure()

    helperPath := AccountMetadata_HelperPath()
    if (FileExist(helperPath)) {
        root := getScriptBaseFolder()
        resultPath := root . "\Accounts\Saved\clear_flag_result.txt"
        errorPath := root . "\Accounts\Saved\carddb_error.txt"
        progressPath := root . "\Accounts\Saved\clear_flag_progress.txt"
        FileDelete, %resultPath%
        FileDelete, %errorPath%
        FileDelete, %progressPath%

        title := flag = "X" ? "Reset Claim Status" : (flag = "R" ? "Reset Receive Gift Status" : (flag = "H" ? "Clear History Flag" : "Reset Account Status"))
        command := """" . helperPath . """ --root """ . root . """ clear-flag --flag """ . flag . """"
        Progress, M B1 FS10 ZH0 FM10 WM700 W480, Starting reset..., %title%, %title%
        Run, %command%,, Hide, helperPid
        if (ErrorLevel) {
            Progress, Off
            return 0
        }

        lastPercent := 0
        lastMessage := "Starting reset..."
        Loop {
            if (FileExist(progressPath)) {
                FileRead, progressText, %progressPath%
                progressText := Trim(progressText, "`r`n ")
                if (progressText != "") {
                    parts := StrSplit(progressText, "|")
                    if (parts.MaxIndex() >= 1)
                        lastPercent := parts[1] + 0
                    if (parts.MaxIndex() >= 2 && parts[2] != "")
                        lastMessage := parts[2]
                    Progress, %lastPercent%, %lastMessage%, %title%, %title%
                }
            } else {
                if (lastPercent < 5)
                    Progress, 5, Preparing reset..., %title%, %title%
            }

            Process, Exist, %helperPid%
            if (!ErrorLevel)
                break
            Sleep, 250
        }

        Progress, 100, Reset complete, %title%, %title%
        Sleep, 300
        Progress, Off

        if (FileExist(errorPath))
            return 0

        if (FileExist(resultPath)) {
            FileRead, resultText, %resultPath%
            resultText := Trim(resultText, "`r`n ")
            return resultText = "" ? 0 : resultText + 0
        }
        return 0
    }

    changed := AccountMetadata_ClearFlagInAccountFiles(flag)
    if (changed != "")
        return changed + 0

    hMutex := AccountMetadata_AcquireLock()
    if (!hMutex)
        return 0

    store := AccountMetadata_ReadStoreUnlocked()
    changed := 0
    for key, account in store["accounts"] {
        accountChanged := false
        if (IsObject(account["flags"]) && account["flags"].HasKey(flag) && account["flags"][flag]["value"]) {
            account["flags"][flag]["value"] := 0
            account["flags"][flag]["setAt"] := ""
            account["flags"][flag]["validUntil"] := ""
            accountChanged := true
        }
        if (flag = "X" && IsObject(account["specialEvents"])) {
            hasSpecial := false
            for k, v in account["specialEvents"] {
                hasSpecial := true
                break
            }
            if (hasSpecial) {
                account["specialEvents"] := {}
                accountChanged := true
            }
        }
        if (accountChanged) {
            store["accounts"][key] := account
            changed++
        }
    }

    AccountMetadata_WriteStoreUnlocked(store)
    AccountMetadata_ReleaseLock(hMutex)
    return changed
}

AccountMetadata_ClearPullHistoryEverywhere() {
    if (AccountMetadata_MigrationNeeded())
        AccountMetadata_Ensure()

    helperPath := AccountMetadata_HelperPath()
    if (FileExist(helperPath)) {
        root := getScriptBaseFolder()
        resultPath := root . "\Accounts\Saved\clear_flag_result.txt"
        errorPath := root . "\Accounts\Saved\carddb_error.txt"
        progressPath := root . "\Accounts\Saved\clear_flag_progress.txt"
        FileDelete, %resultPath%
        FileDelete, %errorPath%
        FileDelete, %progressPath%

        title := "Clear Pull History"
        command := """" . helperPath . """ --root """ . root . """ clear-pull-history"
        Progress, M B1 FS10 ZH0 FM10 WM700 W480, Starting reset..., %title%, %title%
        Run, %command%,, Hide, helperPid
        if (ErrorLevel) {
            Progress, Off
            return 0
        }

        lastPercent := 0
        lastMessage := "Starting reset..."
        Loop {
            if (FileExist(progressPath)) {
                FileRead, progressText, %progressPath%
                progressText := Trim(progressText, "`r`n ")
                if (progressText != "") {
                    parts := StrSplit(progressText, "|")
                    if (parts.MaxIndex() >= 1)
                        lastPercent := parts[1] + 0
                    if (parts.MaxIndex() >= 2 && parts[2] != "")
                        lastMessage := parts[2]
                    Progress, %lastPercent%, %lastMessage%, %title%, %title%
                }
            } else if (lastPercent < 5) {
                Progress, 5, Preparing reset..., %title%, %title%
            }

            Process, Exist, %helperPid%
            if (!ErrorLevel)
                break
            Sleep, 250
        }

        Progress, 100, Reset complete, %title%, %title%
        Sleep, 300
        Progress, Off

        if (FileExist(errorPath))
            return 0
        if (FileExist(resultPath)) {
            FileRead, resultText, %resultPath%
            resultText := Trim(resultText, "`r`n ")
            return resultText = "" ? 0 : resultText + 0
        }
        return 0
    }

    accountDir := AccountMetadata_AccountDir()
    if (!FileExist(accountDir))
        return 0

    changed := 0
    Loop, Files, %accountDir%\*.json, F
    {
        SplitPath, A_LoopFileName,,,, deviceAccount
        if (deviceAccount = "")
            continue

        hFileLock := AccountMetadata_AcquireAccountFileLock(deviceAccount)
        if (!hFileLock)
            continue

        jsonText := AccountMetadata_ReadUtf8(A_LoopFileFullPath)
        pullsJson := RegExReplace(Trim(AccountMetadata_ExtractArrayValue(jsonText, "pulls")), "\s")
        account := AccountMetadata_ReadAccountUnlocked(deviceAccount)
        hasHistoryFlag := IsObject(account["flags"]) && account["flags"].HasKey("H")
        if (hasHistoryFlag || (pullsJson != "" && pullsJson != "[]")) {
            if (hasHistoryFlag) {
                account["flags"]["H"]["value"] := 0
                account["flags"]["H"]["setAt"] := ""
                account["flags"]["H"]["validUntil"] := ""
            }
            if (AccountMetadata_WriteAccountUnlocked(deviceAccount, account, "[]"))
                changed++
        }
        AccountMetadata_ReleaseAccountFileLock(hFileLock)
    }
    return changed
}

AccountMetadata_ClearFlagInAccountFiles(flag) {
    accountDir := AccountMetadata_AccountDir()
    if (!FileExist(accountDir))
        return ""

    changed := 0
    foundAny := false
    Loop, Files, %accountDir%\*.json, F
    {
        foundAny := true
        SplitPath, A_LoopFileName,,,, deviceAccount
        if (deviceAccount = "")
            continue

        hFileLock := AccountMetadata_AcquireAccountFileLock(deviceAccount)
        if (!hFileLock)
            continue

        account := AccountMetadata_ReadAccountUnlocked(deviceAccount)
        accountChanged := false
        if (IsObject(account["flags"]) && account["flags"].HasKey(flag) && (account["flags"][flag]["value"] || account["flags"][flag]["setAt"] != "" || account["flags"][flag]["validUntil"] != "")) {
            account["flags"][flag]["value"] := 0
            account["flags"][flag]["setAt"] := ""
            account["flags"][flag]["validUntil"] := ""
            accountChanged := true
        }
        if (flag = "X" && IsObject(account["specialEvents"])) {
            hasSpecial := false
            for k, v in account["specialEvents"] {
                hasSpecial := true
                break
            }
            if (hasSpecial) {
                account["specialEvents"] := {}
                accountChanged := true
            }
        }
        if (accountChanged) {
            if (AccountMetadata_WriteAccountUnlocked(deviceAccount, account))
                changed++
        }
        AccountMetadata_ReleaseAccountFileLock(hFileLock)
    }

    if (!foundAny)
        return ""
    return changed
}
