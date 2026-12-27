;===============================================================================
; AccountManager.ahk - Account Management Functions
;===============================================================================
; This file contains functions for managing game accounts.
; These functions handle:
;   - Loading accounts from XML files into the game
;   - Saving accounts from the game to XML files
;   - Account metadata management (mission flags, pack counts)
;   - Creating and managing account queue lists
;   - Tracking used accounts to prevent re-use
;   - Cleaning up stale account tracking data
;   - Updating account filenames with pack counts
;
; Dependencies: ADB.ahk (for device communication), Utils.ahk (for sorting)
; Used by: Main bot loop for account injection and management
;===============================================================================

;-------------------------------------------------------------------------------
; Schedule lock - serialize carddb schedule-accounts across instances
;-------------------------------------------------------------------------------
CreateAccountListSchedule_AcquireLock(timeoutMs := 0, instance := "") {
    lockName := (instance != "") ? ("Global\PTCGPB_ScheduleAccounts_" . instance) : "Global\PTCGPB_ScheduleAccounts"
    hMutex := DllCall("CreateMutex", "Ptr", 0, "Int", false, "Str", lockName, "Ptr")
    if (!hMutex)
        return 0

    waitMs := timeoutMs ? timeoutMs : 0xFFFFFFFF
    waitResult := DllCall("WaitForSingleObject", "Ptr", hMutex, "UInt", waitMs, "UInt")
    if (waitResult != 0 && waitResult != 0x80) {
        DllCall("CloseHandle", "Ptr", hMutex)
        return 0
    }
    return hMutex
}

CreateAccountListSchedule_ReleaseLock(hMutex) {
    if (!hMutex)
        return
    DllCall("ReleaseMutex", "Ptr", hMutex)
    DllCall("CloseHandle", "Ptr", hMutex)
}

;-------------------------------------------------------------------------------
; loadAccount - Load an account XML file into the game
;-------------------------------------------------------------------------------
loadAccount(favoritePackName := "") {
    prof := Prof_Scope(A_ThisFunc)
    global botConfig, session

    session.get("missionDoneList")["beginnerMissionsDone"] := 0
    session.get("missionDoneList")["specialMissionsDone"] := 0
    session.get("missionDoneList")["accountHasPackInTesting"] := 0
    session.get("missionDoneList")["receivedGiftDone"] := 0
    session.set("forceReceiveGiftThisRun", 0)

    if (session.get("stopToggle")) {
        CreateStatusMessage("Stopping...",,,, false)
        ExitApp
    }

    CreateStatusMessage("Loading account...",,,, false)

    saveDir := A_ScriptDir "\..\Accounts\Saved\" . session.get("scriptName")
    session.set("loadDir", saveDir)
    outputTxt := saveDir . "\list_current.txt"

    session.set("accountFileName", "")
    session.set("accountOpenPacks", 0)
    session.set("accountFileNameOrig", "")
    session.set("accountHasPackInfo", 0)
    session.set("currentLoadedAccountIndex", 0)
    session.set("language", "")
    session.set("accountFriendInfoChecked", "")

    if FileExist(outputTxt) {
        cycle := 0
        Loop {
            FileRead, fileContent, %outputTxt%
            fileLines := StrSplit(fileContent, "`n", "`r")

            if (fileLines.MaxIndex() >= 1) {
                CreateStatusMessage("Loading first available account from list: " . cycle . " attempts")
                loadFile := ""
                foundValidAccount := false
                skippedIndexes := {}
                skippedCount := 0

                Loop, % fileLines.MaxIndex() {
                    currentFile := fileLines[A_Index]
                    if (StrLen(currentFile) < 5)
                        continue

                    testFile := saveDir . "\" . currentFile
                    if (!FileExist(testFile))
                        continue

                    if (!InStr(currentFile, "xml"))
                        continue

                    accountMeta := AccountMetadata_Get(session.get("scriptName"), currentFile, testFile)
                    if (!AccountEligibility_IsEligible(session.get("scriptName"), currentFile, testFile, accountMeta)) {
                        skippedIndexes[A_Index] := true
                        skippedCount++
                        LogDebug("Skipped ineligible queued account before injection: " . currentFile)
                        continue
                    }

                    ; Reserve FI only when this account is using its one-time force
                    ; override. FI=1 accounts may still enter through normal gates.
                    forceClaimNeeded := InStr(botConfig.get("deleteMethod"), "Inject") && botConfig.get("forceInjectAccounts") && !AccountEligibility_FlagIsSet(accountMeta, "FI")
                    if (forceClaimNeeded && !AccountMetadata_TryClaimForceInject(session.get("scriptName"), currentFile, testFile)) {
                        skippedIndexes[A_Index] := true
                        skippedCount++
                        LogDebug("Skipped account already claimed for force injection: " . currentFile)
                        continue
                    }

                    loadFile := testFile
                    session.set("accountFileName", currentFile)
                    foundValidAccount := true
                    session.set("currentLoadedAccountIndex", A_Index - skippedCount)
                    break
                }

                if (skippedCount > 0) {
                    newListContent := ""
                    Loop, % fileLines.MaxIndex() {
                        if (!skippedIndexes.HasKey(A_Index) && StrLen(fileLines[A_Index]) >= 5)
                            newListContent .= fileLines[A_Index] "`r`n"
                    }
                    FileDelete, %outputTxt%
                    FileAppend, %newListContent%, %outputTxt%
                }

                if (foundValidAccount)
                    break

                cycle++

                if (cycle > 5) {  ; Reduced from 10 to 5 for faster failure
                    LogInfo("No valid accounts found in list_current.txt after " . cycle . " attempts")
                    return false
                }

                ; Reduced delay between attempts
                Sleep, 500  ; Reduced from Delay(1) which could be 250ms+
            } else {
                LogInfo("list_current.txt is empty or doesn't exist")
                return false
            }
        }
    } else {
        LogInfo("list_current.txt file doesn't exist")
        return false
    }

    CreateStatusMessage("Closing Pocket App.",,,, false, true)
    closePTCGPApp()
    Sleep, 50
    clearMissionCache()
    Sleep, 100

    ; Set favourite expansion while the game is closed so the game boots
    ; directly into the correct pack screen. Reset first; SetPackFavorite will
    ; set it to 1 on success.
    session.set("packFavoriteSet", 0)
    if (favoritePackName != "" && IsFunc("SetPackFavorite")) {
        SetPackFavorite(favoritePackName)
        session.set("packFavoriteSet", 1)
    }

    RunWait, % session.get("adbPath") . " -s " . AdbAddress() . " push " . loadFile . " /sdcard/deviceAccount.xml",, Hide
    CreateStatusMessage("Injecting: " . session.get("accountFileName"),,,, false)
    DeviceAccountCache_Invalidate()
    adbWriteRaw("cp /sdcard/deviceAccount.xml /data/data/jp.pokemon.pokemontcgp/shared_prefs/deviceAccount:.xml")
    adbWriteRaw("rm -f /sdcard/deviceAccount.xml")
    Sleep, 100
    ; Reliably restart the app: Wait for launch, and start in a clean, new task without animation.
    saveDir := A_ScriptDir "\..\Accounts\Saved\" . session.get("scriptName")
    loadedAccountPath := saveDir . "\" . session.get("accountFileName")
    loadedAccountMeta := AccountMetadata_Get(session.get("scriptName"), session.get("accountFileName"), loadedAccountPath)
    if (loadedAccountMeta["packCount"] != "") {
        session.set("accountOpenPacks", loadedAccountMeta["packCount"] + 0)
        session.set("accountHasPackInfo", 1)
    } else if (InStr(session.get("accountFileName"), "P")) {
        accountFileNameParts := StrSplit(session.get("accountFileName"), "P")
        session.set("accountOpenPacks", accountFileNameParts[1])
        session.set("accountHasPackInfo", 1)
    } else {
        session.set("accountFileNameOrig", session.get("accountFileName"))
    }

    session.set("deviceAccount", GetDeviceAccountFromXML())
    startPTCGPApp_ApplyMetadataLanguage(loadFile)
    startPTCGPApp()
    currentAccountInfo .= "Account: " . session.get("accountFileName") . "`nDeviceAccount: " . session.get("deviceAccount")
    CreateStatusMessage(currentAccountInfo, "AccountInfo", 0, 46, false)
    SetTimer, DestroyAccountInfoUI, -15000

    getMetaData()

    ; Cockpit: Metrics\currentAccount only (written once on load). Never pack/status text here;
    ; pack counts come from the instance GUIs/account metadata inside the aggregator.
    try {
        cockpitIni := A_ScriptDir . "\" . session.get("scriptName") . ".ini"
        IniWrite, % session.get("accountFileName"), %cockpitIni%, Metrics, currentAccount
    } catch e {
        ; non-fatal
    }

    PersistLoadedAccountForRecovery(loadFile)

    return loadFile
}

DestroyAccountInfoUI(){
    SetTimer, DestroyAccountInfoUI, Off
    guiName := "AccountInfo" . session.get("scriptName")
    Gui, %guiName%:+LastFoundExist
    if WinExist()
        Gui, %guiName%:Destroy
}

;-------------------------------------------------------------------------------
; MarkAccountAsUsed - Mark account as successfully used and remove from queue
;-------------------------------------------------------------------------------
MarkAccountAsUsed() {
    prof := Prof_Scope(A_ThisFunc)
    global session

    if (!session.get("currentLoadedAccountIndex") || !session.get("accountFileName")) {
        LogWarn("MarkAccountAsUsed called but no current account tracked")
        return
    }

    saveDir := A_ScriptDir "\..\Accounts\Saved\" . session.get("scriptName")
    outputTxt := saveDir . "\list_current.txt"
    foundByName := false

    ; Remove the account from list_current.txt
    if FileExist(outputTxt) {
        FileRead, fileContent, %outputTxt%
        fileLines := StrSplit(fileContent, "`n", "`r")

        newListContent := ""
        Loop, % fileLines.MaxIndex() {
            if (fileLines[A_Index] = session.get("accountFileName")) {
                foundByName := true
                continue
            }
            newListContent .= fileLines[A_Index] "`r`n"
        }

        if (!foundByName) {
            newListContent := ""
            Loop, % fileLines.MaxIndex() {
                if (A_Index != session.get("currentLoadedAccountIndex"))
                    newListContent .= fileLines[A_Index] "`r`n"
            }
        }

        FileDelete, %outputTxt%
        FileAppend, %newListContent%, %outputTxt%
    }

    ; Track as used with timestamp
    TrackUsedAccount(session.get("accountFileName"))
    ClearLoadedAccountRecovery()

    ; Reset tracking
    session.set("currentLoadedAccountIndex", 0)
}

;-------------------------------------------------------------------------------
; MarkAccountAsClaimed - Mark account as claimed (Inject Rewards) without 24h lock
;-------------------------------------------------------------------------------
MarkAccountAsClaimed() {
    global session

    accName := Trim(session.get("accountFileName"))
    if (!accName) {
        LogWarn("MarkAccountAsClaimed called but no current account tracked")
        return
    }

    saveDir := A_ScriptDir "\..\Accounts\Saved\" . session.get("scriptName")
    outputTxt := saveDir . "\list_current.txt"

    ; Remove the account from list_current.txt by filename (so mid-run refreshes cannot delete the wrong row)
    if FileExist(outputTxt) {
        FileRead, fileContent, %outputTxt%
        fileLines := StrSplit(fileContent, "`n", "`r")

        newListContent := ""
        removed := false
        Loop, % fileLines.MaxIndex() {
            line := fileLines[A_Index]
            if (!removed && Trim(line) = accName) {
                removed := true
                continue
            }
            if (line != "")
                newListContent .= line "`r`n"
        }

        FileDelete, %outputTxt%
        FileAppend, %newListContent%, %outputTxt%
    }

    ; Do NOT call TrackUsedAccount - account stays available for pack-opening immediately
    LogDebug("Marked account as claimed (no 24h lock): " . session.get("accountFileName"))
    ClearLoadedAccountRecovery()

    ; Reset tracking
    session.set("currentLoadedAccountIndex", 0)
}

PersistLoadedAccountForRecovery(loadedAccountPath := "") {
    global session

    if (loadedAccountPath = "")
        loadedAccountPath := session.get("loadedAccount")

    IniWrite, %loadedAccountPath%, % session.get("scriptIniFile"), Recovery, loadedAccount
    IniWrite, % session.get("accountFileName"), % session.get("scriptIniFile"), Recovery, accountFileName
    IniWrite, % session.get("currentLoadedAccountIndex"), % session.get("scriptIniFile"), Recovery, currentLoadedAccountIndex
    IniWrite, % session.get("loadDir"), % session.get("scriptIniFile"), Recovery, loadDir
}

RestoreLoadedAccountForRecovery() {
    global session

    IniRead, loadedAccount, % session.get("scriptIniFile"), Recovery, loadedAccount,
    IniRead, accountFileName, % session.get("scriptIniFile"), Recovery, accountFileName,
    IniRead, currentLoadedAccountIndex, % session.get("scriptIniFile"), Recovery, currentLoadedAccountIndex, 0
    IniRead, loadDir, % session.get("scriptIniFile"), Recovery, loadDir,

    if (loadedAccount != "")
        session.set("loadedAccount", loadedAccount)
    if (accountFileName != "")
        session.set("accountFileName", accountFileName)
    if (currentLoadedAccountIndex != "")
        session.set("currentLoadedAccountIndex", currentLoadedAccountIndex)
    if (loadDir != "")
        session.set("loadDir", loadDir)

    return (accountFileName != "" && currentLoadedAccountIndex != 0)
}

ClearLoadedAccountRecovery() {
    global session

    IniDelete, % session.get("scriptIniFile"), Recovery
}

SetFriendCleanupPending(reason := "") {
    global session

    IniWrite, 1, % session.get("scriptIniFile"), UserSettings, friendCleanupPending
    if (reason != "")
        IniWrite, %reason%, % session.get("scriptIniFile"), Recovery, friendCleanupReason
}

MarkFriendCleanupPending(reason := "") {
    global session, DeadCheck

    if (!session.get("friended"))
        LogInfo("Friend cleanup marked pending | account=" . session.get("accountFileName") . " | reason=" . reason, "GroupReroll.txt")
    DeadCheck := 1
    session.set("friended", true)
    IniWrite, 1, % session.get("scriptIniFile"), UserSettings, DeadCheck
    SetFriendCleanupPending(reason)
}

ClearFriendCleanupPending() {
    global session

    IniWrite, 0, % session.get("scriptIniFile"), UserSettings, friendCleanupPending
    IniDelete, % session.get("scriptIniFile"), Recovery, friendCleanupReason
}

;-------------------------------------------------------------------------------
; saveAccount - Save current account from game to XML file
;-------------------------------------------------------------------------------
saveAccount(file := "Valid", ByRef filePath := "", packDetails := "", addWFlag := false) {
    prof := Prof_Scope(A_ThisFunc)
    global session, Debug

    filePath := ""
    xmlFile := ""  ; Initialize xmlFile for all branches

    if (file = "All") {
        saveDir := A_ScriptDir "\..\Accounts\Saved\" . session.get("scriptName")

        deviceAccountForFile := GetDeviceAccountFromXML()
        if (deviceAccountForFile != "")
            session.set("deviceAccount", deviceAccountForFile)
        else
            session.set("deviceAccount", "")
        if (deviceAccountForFile != "") {
            safeDeviceAccount := RegExReplace(deviceAccountForFile, "[\\/:*?""<>|]", "_")
            xmlFile := safeDeviceAccount . ".xml"
        } else {
            xmlFile := A_Now . "_" . A_TickCount . "_" . session.get("scriptName") . ".xml"
        }
        filePath := saveDir . "\" . xmlFile

    } else if (file = "Valid" || file = "Invalid") {
        saveDir := A_ScriptDir "\..\Accounts\GodPacks\"
        xmlFile := A_Now . "_" . session.get("scriptName") . "_" . file . "_" . session.get("packsInPool") . "_packs.xml"
        filePath := saveDir . xmlFile

    } else if (file = "Tradeable") {
        saveDir := A_ScriptDir "\..\Accounts\Trades\"
        xmlFile := A_Now . "_" . session.get("scriptName") . (packDetails ? "_" . packDetails : "") . "_" . session.get("packsInPool") . "_packs.xml"
        filePath := saveDir . xmlFile

    } else {
        saveDir := A_ScriptDir "\..\Accounts\SpecificCards\"
        xmlFile := A_Now . "_" . session.get("scriptName") . "_" . file . "_" . session.get("packsInPool") . "_packs.xml"
        filePath := saveDir . xmlFile
    }

    if !FileExist(saveDir) ; Check if the directory exists
        FileCreateDir, %saveDir% ; Create the directory if it doesn't exist

    count := 0
    Loop {
        if (Debug)
            CreateStatusMessage("Attempting to save account - " . count . "/10")
        else
            CreateStatusMessage("Saving account...",,,, false)

        adbWriteRaw("cp -f /data/data/jp.pokemon.pokemontcgp/shared_prefs/deviceAccount:.xml /sdcard/deviceAccount.xml")
        waitadb()
        Sleep, 500

        RunWait, % session.get("adbPath") . " -s " . AdbAddress() . " pull /sdcard/deviceAccount.xml """ . filePath,, Hide

        Sleep, 500

        adbWriteRaw("rm -f /sdcard/deviceAccount.xml")

        Sleep, 500

        FileGetSize, OutputVar, %filePath%

        if(OutputVar > 0)
            break

        if(count > 10 && file != "All") {
            CreateStatusMessage("Account not saved. Pausing...",,,, false)
            LogToDiscord("Attempted to save account in " . session.get("scriptName") . " but was unsuccessful. Pausing. You will need to manually extract.", Screenshot(), true)
            Pause, On
        }
        count++
    }

    ;Add metrics tracking whenever desired card is found
    now := A_NowUTC
    IniWrite, %now%, % session.get("scriptIniFile"), Metrics, LastEndTimeUTC
    EnvSub, now, 1970, seconds
    IniWrite, %now%, % session.get("scriptIniFile"), Metrics, LastEndEpoch

    ; Only update account JSON metadata for canonical Saved-folder writes.
    ; GodPacks/SpecificCards/Trades backups use a different filename and must not
    ; overwrite metadata.fileName (CardDatabase trades resolve XML via Saved).
    if (file = "All" && xmlFile != "" && filePath != "") {
        accountMeta := AccountMetadata_Get(session.get("scriptName"), xmlFile, filePath)

        if (session.get("creationDate") != "")
            accountMeta["createdAt"] := session.get("creationDate")
        accountMeta["packCount"] := session.get("accountOpenPacks")
        flags := {"B": session.get("missionDoneList")["beginnerMissionsDone"]
            , "X": session.get("missionDoneList")["specialMissionsDone"]
            , "T": session.get("missionDoneList")["accountHasPackInTesting"]
            , "R": session.get("missionDoneList")["receivedGiftDone"]}

        for flag, value in flags {
            if (!accountMeta["flags"].HasKey(flag))
                accountMeta["flags"][flag] := AccountMetadata_NewFlag(0)
            oldValue := accountMeta["flags"][flag]["value"]
            accountMeta["flags"][flag]["value"] := value ? 1 : 0
            if (oldValue != accountMeta["flags"][flag]["value"] || accountMeta["flags"][flag]["setAt"] = "")
                accountMeta["flags"][flag]["setAt"] := value ? AccountMetadata_Now() : ""
            if (flag = "T" && value) {
                validUntil := accountMeta["flags"][flag]["setAt"]
                validUntil += 5, Days
                accountMeta["flags"][flag]["validUntil"] := validUntil
            } else if (!value) {
                accountMeta["flags"][flag]["validUntil"] := ""
            }
        }

        AccountMetadata_SaveAccount(session.get("scriptName"), xmlFile, accountMeta)
    }

    return xmlFile  ; Now returns the filename for all branches
}

;-------------------------------------------------------------------------------
; TrackUsedAccount - Track account as used with timestamp
;-------------------------------------------------------------------------------
TrackUsedAccount(fileName) {
    global session
    saveDir := A_ScriptDir "\..\Accounts\Saved\" . session.get("scriptName")
    usedAccountsLog := saveDir . "\used_accounts.txt"

    ; Append with timestamp only (no epoch needed)
    currentTime := A_Now
    FileAppend, % fileName . "|" . currentTime . "`n", %usedAccountsLog%
}

;-------------------------------------------------------------------------------
; CleanupUsedAccounts - Remove stale used account tracking data
;-------------------------------------------------------------------------------
CleanupUsedAccounts() {
    prof := Prof_Scope(A_ThisFunc)
    global botConfig, session
    saveDir := A_ScriptDir "\..\Accounts\Saved\" . session.get("scriptName")
    usedAccountsLog := saveDir . "\used_accounts.txt"

    if (!FileExist(usedAccountsLog)) {
        return
    }

    ; Read current used accounts
    FileRead, usedAccountsContent, %usedAccountsLog%
    if (!usedAccountsContent) {
        return
    }

    ; Calculate current time for comparison (24 hours ago instead of 48)
    cutoffTime := A_Now
    cutoffTime += -24, Hours  ; Reduced from 48 to 24 hours

    ; Keep accounts used within last 24 hours
    cleanedContent := ""
    removedCount := 0
    keptCount := 0

    ; Also check if the account files still exist
    Loop, Parse, usedAccountsContent, `n, `r
    {
        if (!A_LoopField)
            continue

        parts := StrSplit(A_LoopField, "|")
        if (parts.Length() >= 2) {
            fileName := parts[1]
            timestamp := parts[2]

            ; Check if account file still exists
            accountFilePath := saveDir . "\" . fileName
            if (!FileExist(accountFilePath)) {
                removedCount++
                LogDebug("Removed used account entry (file no longer exists): " . fileName)
                continue
            }

            ; Compare timestamps directly (YYYYMMDDHHMISS format)
            if (timestamp > cutoffTime) {
                ; Account was used within last 24 hours, keep it
                cleanedContent .= A_LoopField . "`n"
                keptCount++
            } else {
                ; Account is older than 24 hours, remove it
                removedCount++
                LogDebug("Removed stale used account: " . fileName . " (used: " . timestamp . ")")
            }
        }
    }

    ; Always rewrite the file to update it
    FileDelete, %usedAccountsLog%
    if (cleanedContent) {
        FileAppend, %cleanedContent%, %usedAccountsLog%
    }

    if (removedCount > 0)
        LogDebug("Cleaned up used accounts: kept " . keptCount . ", removed " . removedCount)
}

;-------------------------------------------------------------------------------
; UpdateAccount - Update account metadata with pack count
;-------------------------------------------------------------------------------
UpdateAccount() {
    prof := Prof_Scope(A_ThisFunc)
    global session

    if (session.get("accountFileName") != "" && session.get("accountOpenPacks") > 0) {
        accountMeta := AccountMetadata_NewAccount(session.get("scriptName"), session.get("accountFileName"))
        accountMeta["deviceAccount"] := session.get("deviceAccount")
        accountMeta["packCount"] := session.get("accountOpenPacks") + 0
        AccountMetadata_SaveAccount(session.get("scriptName"), session.get("accountFileName"), accountMeta)
    }

    updateTotalTime()

    session.set("VRAMUsage", GetVRAMByScriptName(session.get("scriptName")))
    ; Direct display of metrics rather than calling function
    CreateStatusMessage(generateStatusText(), "AvgRuns", 0, 605, false, true)
}

;-------------------------------------------------------------------------------
; getMetaData - Read metadata flags
;-------------------------------------------------------------------------------
getMetaData() {
    prof := Prof_Scope(A_ThisFunc)
    global session

    session.get("missionDoneList")["beginnerMissionsDone"] := 0

    session.get("missionDoneList")["specialMissionsDone"] := 0
    session.get("missionDoneList")["accountHasPackInTesting"] := 0
    session.get("missionDoneList")["receivedGiftDone"] := 0
    session.set("forceReceiveGiftThisRun", 0)

    saveDir := A_ScriptDir "\..\Accounts\Saved\" . session.get("scriptName")
    accountPath := saveDir . "\" . session.get("accountFileName")
    accountMeta := AccountMetadata_Get(session.get("scriptName"), session.get("accountFileName"), accountPath)

    if (IsObject(accountMeta["flags"])) {
        if(accountMeta["flags"]["R"]["value"])
            session.get("missionDoneList")["receivedGiftDone"] := 1
        if(accountMeta["flags"]["B"]["value"])
            session.get("missionDoneList")["beginnerMissionsDone"] := 1
        if(accountMeta["flags"]["T"]["value"])
            session.get("missionDoneList")["accountHasPackInTesting"] := 1
    }

    ; Derive completion from every active .sevt entry. X is legacy metadata only.
    session.get("missionDoneList")["specialMissionsDone"] := AccountEligibility_NeedsSpecialMissionClaim(accountMeta) ? 0 : 1

    if (session.get("missionDoneList")["accountHasPackInTesting"]) {
        tFlag := accountMeta["flags"]["T"]
        validUntil := tFlag["validUntil"]
        if (validUntil = "" && tFlag["setAt"] != "") {
            validUntil := tFlag["setAt"]
            validUntil += 5, Days
        }
        if(validUntil != "" && A_Now >= validUntil) {
            session.get("missionDoneList")["accountHasPackInTesting"] := 0
            accountMeta["flags"]["T"] := AccountMetadata_NewFlag(0)
            accountMeta["flags"]["T"]["cleared"] := 1
            setMetaData()
        }
    }
}

;-------------------------------------------------------------------------------
; setMetaData - Write metadata flags
;-------------------------------------------------------------------------------
setMetaData() {
    prof := Prof_Scope(A_ThisFunc)
    global session

    saveDir := A_ScriptDir "\..\Accounts\Saved\" . session.get("scriptName")
    accountFileName := session.get("accountFileName")
    if (accountFileName = "")
        return

    accountPath := saveDir . "\" . accountFileName
    accountMeta := AccountMetadata_Get(session.get("scriptName"), accountFileName, accountPath)
    flags := {"B": session.get("missionDoneList")["beginnerMissionsDone"]
        , "X": session.get("missionDoneList")["specialMissionsDone"]
        , "T": session.get("missionDoneList")["accountHasPackInTesting"]
        , "R": session.get("missionDoneList")["receivedGiftDone"]}

    for flag, value in flags {
        if (!accountMeta["flags"].HasKey(flag))
            accountMeta["flags"][flag] := AccountMetadata_NewFlag(0)
        oldValue := accountMeta["flags"][flag]["value"]
        accountMeta["flags"][flag]["value"] := value ? 1 : 0
        if (oldValue != accountMeta["flags"][flag]["value"])
            accountMeta["flags"][flag]["setAt"] := value ? AccountMetadata_Now() : ""
        if (oldValue && !value)
            accountMeta["flags"][flag]["cleared"] := 1
        else if (value && accountMeta["flags"][flag].HasKey("cleared"))
            accountMeta["flags"][flag].Delete("cleared")
        if (flag = "T" && value && accountMeta["flags"][flag]["setAt"] != "") {
            validUntil := accountMeta["flags"][flag]["setAt"]
            validUntil += 5, Days
            accountMeta["flags"][flag]["validUntil"] := validUntil
        } else if (flag = "X" && value) {
            ; Keep validUntil from AccountMetadata_ApplySpecialMissionXFlag (daily cooldown).
            ; Empty validUntil means permanent / all ClaimSteps done.
        } else if (!value) {
            accountMeta["flags"][flag]["validUntil"] := ""
        }
    }

    AccountMetadata_SaveAccount(session.get("scriptName"), accountFileName, accountMeta)
}

;-------------------------------------------------------------------------------
; HasFlagInMetadata - Check if a specific flag exists in metadata
;-------------------------------------------------------------------------------
HasFlagInMetadata(fileName, flag) {
    global session

    if (!(IsObject(session) && session.get("scriptName") != ""))
        return false

    filePath := ""
    if (session.get("accountFileName") = fileName && session.get("loadedAccount") != "")
        filePath := session.get("loadedAccount")
    else {
        filePath := A_ScriptDir . "\..\Accounts\Saved\" . session.get("scriptName") . "\" . fileName
        if (!FileExist(filePath))
            filePath := ""
    }

    accountMeta := AccountMetadata_Get(session.get("scriptName"), fileName, filePath)
    return AccountEligibility_FlagIsSet(accountMeta, flag)
}

AccountEligibility_HoursSince(timestamp) {
    if (timestamp = "" || timestamp = "0")
        return 999999

    hoursDiff := A_Now
    EnvSub, hoursDiff, %timestamp%, Hours
    return hoursDiff
}

; Whole days since timestamp (local). Unknown/empty → very large (treated as old enough).
AccountEligibility_DaysSince(timestamp) {
    return AccountEligibility_HoursSince(timestamp) // 24
}

; In-game rename cooldown is ~30 days; require 31 full days before retrying.
AccountEligibility_RenameMinAgeDays() {
    return 31
}

AccountEligibility_RenameAccountEligible(accountMeta) {
    if (!IsObject(accountMeta))
        return true

    minDays := AccountEligibility_RenameMinAgeDays()

    createdAt := AccountMetadata_NormalizeCreatedAt(accountMeta["createdAt"])
    if (createdAt != "" && createdAt != "0") {
        if (AccountEligibility_DaysSince(createdAt) < minDays)
            return false
    }

    lastRenamedAt := AccountMetadata_NormalizeCreatedAt(accountMeta["lastRenamedAt"])
    if (lastRenamedAt != "" && lastRenamedAt != "0") {
        if (AccountEligibility_DaysSince(lastRenamedAt) < minDays)
            return false
    }

    return true
}

; Eligible while fewer than 2 shop packs were claimed (only 2 tickets are
; obtainable right now) and no claim was attempted since the last daily reset.
; Mirrors claim_shop_packs_eligible in carddb (main.rs).
AccountEligibility_ClaimShopPacksEligible(accountMeta) {
    if (!IsObject(accountMeta))
        return true
    if (AccountEligibility_WasAfterDailyReset(accountMeta["lastShopClaimAttempt"]))
        return false
    if (!IsObject(accountMeta["claimedShopPacks"]))
        return true
    claimedCount := accountMeta["claimedShopPacks"].MaxIndex()
    return (claimedCount = "" ? 0 : claimedCount) < 2
}

AccountEligibility_ToUTC(timestamp) {
    if (timestamp = "" || timestamp = "0")
        return "0"

    offsetSeconds := A_NowUTC
    nowLocal := A_Now
    EnvSub, offsetSeconds, %nowLocal%, Seconds

    utcTimestamp := timestamp
    utcTimestamp += %offsetSeconds%, Seconds
    return utcTimestamp
}

AccountEligibility_CurrentDailyResetUTC() {
    nowUTC := A_NowUTC
    resetUTC := SubStr(nowUTC, 1, 8) . "060000"
    if (nowUTC < resetUTC)
        resetUTC += -1, Days
    return resetUTC
}

AccountEligibility_WasAfterDailyReset(timestamp) {
    if (timestamp = "" || timestamp = "0")
        return false

    return AccountEligibility_ToUTC(timestamp) >= AccountEligibility_CurrentDailyResetUTC()
}

; Most recent Saturday 01:00 UTC (weekly special pack availability).
AccountEligibility_LastSpecialPackResetUTC() {
    resetUTC := SubStr(A_NowUTC, 1, 8) . "010000"
    ; FormatTime wday: 1=Sunday ... 7=Saturday
    FormatTime, wday, %resetUTC%, WDay
    resetUTC += -Mod(wday, 7), Days
    if (resetUTC > A_NowUTC)
        resetUTC += -7, Days
    return resetUTC
}

; True when the special pack was not pulled since the last Saturday 01:00 UTC.
AccountEligibility_SpecialPackAvailable(accountMeta) {
    last := IsObject(accountMeta) ? accountMeta["lastSpecialPackPulled"] : ""
    if (last = "" || last = "0")
        return true
    return AccountEligibility_ToUTC(last) < AccountEligibility_LastSpecialPackResetUTC()
}

; True when the current injected account may still pull the weekly special
; pack. Non-injected accounts have no metadata, so the attempt is allowed.
AccountEligibility_CanPullSpecialPack() {
    global session
    if (!session.get("injectMethod") || !session.get("loadedAccount") || session.get("accountFileName") = "")
        return true
    accountMeta := AccountMetadata_Get(session.get("scriptName"), session.get("accountFileName"), session.get("loadedAccount"))
    return AccountEligibility_SpecialPackAvailable(accountMeta)
}

AccountEligibility_GetFlag(accountMeta, flag) {
    if (!IsObject(accountMeta["flags"]))
        return AccountMetadata_NewFlag(0)
    if (!accountMeta["flags"].HasKey(flag))
        return AccountMetadata_NewFlag(0)
    if (!IsObject(accountMeta["flags"][flag]))
        return AccountMetadata_NewFlag(0)
    return accountMeta["flags"][flag]
}

AccountEligibility_FlagIsSet(accountMeta, flag) {
    flagObj := AccountEligibility_GetFlag(accountMeta, flag)
    return flagObj["value"] ? true : false
}

; True when at least one active .sevt event is ready for a special mission check/claim.
AccountEligibility_NeedsSpecialMissionClaim(accountMeta) {
    activeEvents := SpecialEvent_ListActiveEventInfos()
    eventCount := activeEvents.MaxIndex()
    if (eventCount = "" || eventCount < 1)
        return false

    utcNow := A_NowUTC
    Loop, % eventCount {
        info := activeEvents[A_Index]
        progress := AccountMetadata_GetSpecialEventProgress(accountMeta, info["eventName"])
        if (progress["done"]) {
            if (info["isModern"] && AccountMetadata_IsBlockedByUnlocked(progress["blockedBy"], info, "", accountMeta))
                return true
            continue
        }
        if (progress["nextCheckAt"] != "") {
            if (utcNow < progress["nextCheckAt"])
                continue
            return true
        }
        if (info["isModern"]) {
            if (SpecialEvent_IsSameGameDay(progress["lastClaimAt"], "", info["expiryTime"]))
                continue
            return true
        }
        if (progress["claimCount"] >= info["claimSteps"])
            continue
        if (SpecialEvent_IsSameGameDay(progress["lastClaimAt"], "", info["expiryTime"]))
            continue
        return true
    }

    return false
}

AccountEligibility_FlagIsExpired(accountMeta, flag, hoursValid) {
    flagObj := AccountEligibility_GetFlag(accountMeta, flag)
    if (!flagObj["value"])
        return true

    if (flagObj["validUntil"] != "")
        return A_Now >= flagObj["validUntil"]

    if (flagObj["setAt"] = "")
        return false

    return AccountEligibility_HoursSince(flagObj["setAt"]) >= hoursValid
}

AccountEligibility_TFlagBlocks(accountMeta) {
    if (!AccountEligibility_FlagIsSet(accountMeta, "T"))
        return false

    return !AccountEligibility_FlagIsExpired(accountMeta, "T", 5 * 24)
}

AccountEligibility_GetShinedustLastUpdatedAt(accountMeta) {
    shinedust := AccountMetadata_NormalizeShinedust(accountMeta["shinedust"])
    return shinedust["lastUpdatedAt"]
}

AccountEligibility_InjectRewardsEligible(accountMeta) {
    global botConfig

    doWonderpick := botConfig.get("wonderpickForEventMissions")
    doDailyMission := botConfig.get("claimDailyMission")
    doSpecialMissions := botConfig.get("claimSpecialMissions")
    doGift := botConfig.get("receiveGift")
    doShinedust := botConfig.get("ocrShinedust")
    doSpecialPack := botConfig.get("claimSpecialPack")

    if (!doWonderpick && !doDailyMission && !doSpecialMissions && !doGift && !doShinedust && !doSpecialPack)
        return !AccountEligibility_WasAfterDailyReset(accountMeta["lastLoggedIn"])

    if (doDailyMission && !AccountEligibility_WasAfterDailyReset(accountMeta["lastLoggedIn"]))
        return true
    if (doWonderpick && AccountEligibility_FlagIsExpired(accountMeta, "W", 24))
        return true
    if (doSpecialMissions && AccountEligibility_NeedsSpecialMissionClaim(accountMeta))
        return true
    if (doGift && !AccountEligibility_FlagIsSet(accountMeta, "R"))
        return true
    if (doShinedust && AccountEligibility_HoursSince(AccountEligibility_GetShinedustLastUpdatedAt(accountMeta)) >= 24)
        return true
    if (doSpecialPack && AccountEligibility_SpecialPackAvailable(accountMeta))
        return true

    return false
}

AccountEligibility_InjectPackEligible(accountMeta, method) {
    global botConfig

    if ((method = "Inject 13P+" || method = "Inject Wonderpick 96P+") && AccountEligibility_TFlagBlocks(accountMeta))
        return false

    if (method = "Inject 13P+" && botConfig.get("spendHourGlass"))
        return AccountEligibility_FlagIsExpired(accountMeta, "SH", 24)

    lastPackPulled := accountMeta["lastPackPulled"]
    if (lastPackPulled = "" || lastPackPulled = "0")
        return true

    return AccountEligibility_HoursSince(lastPackPulled) >= 24
}

AccountEligibility_SoloBattlesEligibleWithContext(accountMeta, cfg, cat, targets) {
    if (IsObject(cfg) && cfg.requireBT && !AccountMetadata_HasBT(accountMeta))
        return false

    if (!IsObject(cat) || !cat.ok || BattleCatalog_IsAllExpired(cat))
        return true
    if (IsObject(cfg) && cfg.farmRandomTasks && cfg.enableRandom && BattleCatalog_NeedsUpgrade(cat))
        return true

    if (!IsObject(targets) || targets.Length() = 0)
        return false

    clearedSet := {}
    if (IsObject(accountMeta) && IsObject(accountMeta["clearedSoloBattles"])) {
        for _, bid in accountMeta["clearedSoloBattles"] {
            bid := Trim(bid)
            if (bid != "")
                clearedSet[bid] := true
        }
    }

    expiredIds := BattleConfig_GetExpiredBattleMap(cat)
    reachable := clearedSet.Clone()
    changed := true
    while (changed) {
        changed := false
        for _, t in targets {
            b := IsObject(t) ? t.battle : ""
            if (!IsObject(b) || b.kind = "event")
                continue
            bid := b.battleId
            if (bid = "")
                continue
            if (clearedSet.HasKey(bid)) {
                if (BattleConfig_RandomTasksEnabled(cfg, b) && !clearedSet.HasKey(bid . "#tasks"))
                    return true
                continue
            }
            if (reachable.HasKey(bid))
                continue
            prereqsOk := true
            if (IsObject(b.openConditions)) {
                for _, reqId in b.openConditions {
                    if (cat.byId.HasKey(reqId) && !expiredIds.HasKey(reqId) && !reachable.HasKey(reqId)) {
                        prereqsOk := false
                        break
                    }
                }
            }
            if (prereqsOk) {
                if (!clearedSet.HasKey(bid))
                    return true
                reachable[bid] := true
                changed := true
            }
        }
    }
    return false
}

AccountEligibility_SoloBattlesEligible(accountMeta) {
    cfg := BattleConfig_Load()
    cat := BattleCatalog_Load()
    targets := (IsObject(cat) && cat.ok) ? BattleConfig_GetTargetBattles(cfg, cat) : ""
    return AccountEligibility_SoloBattlesEligibleWithContext(accountMeta, cfg, cat, targets)
}

AccountEligibility_IsEligible(instance, fileName, filePath, accountMeta := "") {
    global botConfig

    method := botConfig.get("deleteMethod")
    if (method = "Create Bots (13P)")
        return true

    if (!IsObject(accountMeta))
        accountMeta := AccountMetadata_Get(instance, fileName, filePath)

    ; An unused FI slot overrides normal gates once. A consumed FI slot falls
    ; through so daily and per-event eligibility can still schedule the account.
    if (InStr(method, "Inject") && botConfig.get("forceInjectAccounts") && !AccountEligibility_FlagIsSet(accountMeta, "FI"))
        return true

    if (method = "Inject Rewards")
        return AccountEligibility_InjectRewardsEligible(accountMeta)

    if (method = "Rename Account")
        return AccountEligibility_RenameAccountEligible(accountMeta)

    if (method = "Claim Shop Packs")
        return AccountEligibility_ClaimShopPacksEligible(accountMeta)

    if (method = "Battle Tutorial")
        return !AccountEligibility_FlagIsSet(accountMeta, "BT")

    if (method = "Solo Battles")
        return AccountEligibility_SoloBattlesEligible(accountMeta)

    packCount := accountMeta["packCount"] + 0
    if (method = "Inject Wonderpick 96P+" && packCount > 0 && packCount < (botConfig.get("injectWonderpickMinPacks") + 0))
        return false

    if (method = "Inject 13P+" || method = "Inject Wonderpick 96P+")
        return AccountEligibility_InjectPackEligible(accountMeta, method)

    return true
}

;-------------------------------------------------------------------------------
; ClearDeviceAccountXmlMap - Clear tracked XML map for s4t
;-------------------------------------------------------------------------------
ClearDeviceAccountXmlMap() {
    global session
    session.set("deviceAccountXmlMap", {})
}

;-------------------------------------------------------------------------------
; UpdateSavedXml - Update saved XML file with current game state
;-------------------------------------------------------------------------------
UpdateSavedXml(xmlPath) {
    global session

    count := 0
    Loop {
        CreateStatusMessage("Updating saved XML...",,,, false)

        adbWriteRaw("cp -f /data/data/jp.pokemon.pokemontcgp/shared_prefs/deviceAccount:.xml /sdcard/deviceAccount.xml")
        waitadb()
        Sleep, 500

        RunWait, % session.get("adbPath") . " -s " . AdbAddress() . " pull /sdcard/deviceAccount.xml """ . xmlPath,, Hide

        Sleep, 500

        adbWriteRaw("rm -f /sdcard/deviceAccount.xml")
        Sleep, 500

        FileGetSize, OutputVar, %xmlPath%
        if(OutputVar > 0)
            break

        if(count > 5)
            break
        count++
    }

}

AccountManager_CarddbSupportsClaimSpecialPack(helperPath) {
    static cachedPath := "", cachedSupported := false
    if (helperPath = "" || !FileExist(helperPath))
        return false
    if (helperPath = cachedPath)
        return cachedSupported

    tmpOut := A_Temp . "\carddb_help_" . DllCall("GetCurrentProcessId") . "_" . A_TickCount . ".txt"
    FileDelete, %tmpOut%
    cmd := """" . helperPath . """ schedule-accounts --help > """ . tmpOut . """ 2>&1"
    RunWait, %A_ComSpec% /c "%cmd%",, Hide UseErrorLevel
    outText := ""
    if (FileExist(tmpOut)) {
        FileRead, outText, *P65001 %tmpOut%
        FileDelete, %tmpOut%
    }
    cachedPath := helperPath
    cachedSupported := (InStr(outText, "--claim-special-pack") > 0)
    return cachedSupported
}

;-------------------------------------------------------------------------------
; CreateAccountList - Create account queue list for injection
; Note: This is a large function (300+ lines) included in full for completeness
;-------------------------------------------------------------------------------
CreateAccountList_SoloBattleStamp() {
    iniPath := BattleConfig_Path()
    iniSig := "none"
    if (iniPath != "" && FileExist(iniPath)) {
        FileGetTime, mtime, %iniPath%, M
        FileGetSize, fsize, %iniPath%
        iniSig := mtime . "|" . fsize
    }
    catPath := BattleCatalog_Path()
    catSig := "none"
    if (catPath != "" && FileExist(catPath)) {
        FileGetTime, cmtime, %catPath%, M
        FileGetSize, cfsize, %catPath%
        catSig := cmtime . "|" . cfsize
    }
    return "Solo Battles|" . iniSig . "|" . catSig
}

CreateAccountList_WriteText(path, content) {
    f := FileOpen(path, "w")
    if (!IsObject(f))
        return false
    f.Write(content)
    f.Close()
    return true
}

CreateAccountList_BuildSoloBattles(instance, saveDir, outputTxt, outputTxt_current, lastGeneratedFile) {
    global botConfig

    hScheduleLock := CreateAccountListSchedule_AcquireLock(0, instance)
    if (!hScheduleLock) {
        LogError("Could not acquire schedule lock for instance " . instance)
        return false
    }

    cfg := BattleConfig_Load()
    cat := BattleCatalog_Load()
    targets := (IsObject(cat) && cat.ok) ? BattleConfig_GetTargetBattles(cfg, cat) : ""
    sortMethod := botConfig.get("injectSortMethod")

    totalCount := 0
    eligibleCount := 0
    sortBuf := ""

    Loop, Files, %saveDir%\*.xml, F
    {
        totalCount++
        meta := AccountMetadata_Get(instance, A_LoopFileName, A_LoopFileFullPath)
        if (!AccountEligibility_SoloBattlesEligibleWithContext(meta, cfg, cat, targets))
            continue

        eligibleCount++
        if (sortMethod = "PacksAsc" || sortMethod = "PacksDesc") {
            packs := IsObject(meta) ? (meta["packCount"] + 0) : 0
            sortKey := Format("{:08d}", packs)
        } else if (sortMethod = "LastLoginAsc") {
            ll := IsObject(meta) ? meta["lastLoggedIn"] : ""
            sortKey := (ll != "" && ll != "0") ? ll : "00000000000000"
        } else {
            sortKey := A_LoopFileTimeModified
        }
        sortBuf .= (sortBuf != "" ? "`n" : "") . sortKey . "|" . A_LoopFileName
    }

    if (sortBuf != "") {
        if (sortMethod = "ModifiedDesc" || sortMethod = "PacksDesc")
            Sort, sortBuf, R
        else
            Sort, sortBuf
    }

    outContent := ""
    if (sortBuf != "") {
        Loop, Parse, sortBuf, `n, `r
        {
            line := A_LoopField
            if (line = "")
                continue
            pipePos := InStr(line, "|")
            if (pipePos > 0)
                outContent .= SubStr(line, pipePos + 1) . "`r`n"
        }
    }

    CreateAccountList_WriteText(outputTxt, outContent)
    CreateAccountList_WriteText(outputTxt_current, outContent)
    CreateAccountList_WriteText(lastGeneratedFile, A_Now)
    CreateAccountListSchedule_ReleaseLock(hScheduleLock)

    LogInfo("Solo Battles schedule built | instance=" . instance . " | eligible=" . eligibleCount . " | total=" . totalCount)
    return true
}

CreateAccountList(instance) {
    prof := Prof_Scope(A_ThisFunc)
    global botConfig

    ; Clean up stale used accounts first (skipped for maintenance/solo modes - used accounts stay eligible)
    if (botConfig.get("deleteMethod") != "Rename Account" && botConfig.get("deleteMethod") != "Claim Shop Packs" && botConfig.get("deleteMethod") != "Battle Tutorial" && botConfig.get("deleteMethod") != "Solo Battles")
        CleanupUsedAccounts()

    saveDir := A_ScriptDir "\..\Accounts\Saved\" . instance
    outputTxt := saveDir . "\list.txt"
    outputTxt_current := saveDir . "\list_current.txt"
    lastGeneratedFile := saveDir . "\list_last_generated.txt"
    methodStampFile := saveDir . "\list_method.txt"

    curStamp := (botConfig.get("deleteMethod") = "Solo Battles") ? CreateAccountList_SoloBattleStamp() : botConfig.get("deleteMethod")
    savedStamp := ""
    if (FileExist(methodStampFile)) {
        FileRead, savedStamp, %methodStampFile%
        savedStamp := Trim(savedStamp, "`r`n`t ")
    }
    methodChanged := (savedStamp != curStamp)

    ; Check if we need to regenerate the lists
    needRegeneration := false
    forceRegeneration := false

    if (methodChanged)
        needRegeneration := true

    ; First check: Do list files exist and are they not empty?
    if (!FileExist(outputTxt) || !FileExist(outputTxt_current)) {
        needRegeneration := true
        LogInfo("List files don't exist, regenerating...")
    } else {
        ; Check if current list is empty or nearly empty
        FileRead, currentListContent, %outputTxt_current%
        currentListLines := StrSplit(Trim(currentListContent), "`n", "`r")
        eligibleAccountsInList := 0

        ; Count non-empty lines
        for index, line in currentListLines {
            if (StrLen(Trim(line)) > 5) {
                eligibleAccountsInList++
            }
        }

        ; If list is empty or has very few accounts, force regeneration
        if (eligibleAccountsInList <= 1) {
            LogInfo("Current list is empty or nearly empty, forcing regeneration...")
            forceRegeneration := true
            needRegeneration := true
        } else {
            ; Check time-based regeneration
            lastGenTime := 0
            if (FileExist(lastGeneratedFile)) {
                FileRead, lastGenTime, %lastGeneratedFile%
            }

            timeDiff := A_Now
            EnvSub, timeDiff, %lastGenTime%, Minutes

            regenerationInterval := 60  ; in minutes
            if (timeDiff > regenerationInterval || !lastGenTime) {
                needRegeneration := true
            } else if (!methodChanged && !needRegeneration) {
                return
            }
        }
    }

    if (!needRegeneration) {
        return
    }

    if (botConfig.get("deleteMethod") = "Solo Battles") {
        if (CreateAccountList_BuildSoloBattles(instance, saveDir, outputTxt, outputTxt_current, lastGeneratedFile))
            CreateAccountList_WriteText(methodStampFile, curStamp)
        return
    }

    helperPath := AccountMetadata_HelperPath()
    if (!FileExist(helperPath)) {
        LogError("carddb.exe not found; cannot generate account schedule")
        return
    }

    root := getScriptBaseFolder()
    command := """" . helperPath . """ --root """ . root . """ schedule-accounts"
    command .= " --instance """ . instance . """"
    command .= " --delete-method """ . botConfig.get("deleteMethod") . """"
    command .= " --sort-method """ . botConfig.get("injectSortMethod") . """"
    command .= " --inject-wonderpick-min-packs """ . botConfig.get("injectWonderpickMinPacks") . """"
    if (botConfig.get("wonderpickForEventMissions"))
        command .= " --wonderpick-for-event-missions"
    if (botConfig.get("claimDailyMission"))
        command .= " --claim-daily-mission"
    if (botConfig.get("claimSpecialMissions"))
        command .= " --claim-special-missions"
    if (botConfig.get("receiveGift"))
        command .= " --receive-gift"
    if (botConfig.get("ocrShinedust"))
        command .= " --ocr-shinedust"
    if (botConfig.get("s4tEnabled"))
        command .= " --s4t-enabled"
    if (botConfig.get("claimSpecialPack") && AccountManager_CarddbSupportsClaimSpecialPack(helperPath))
        command .= " --claim-special-pack"
    if (botConfig.get("spendHourGlass"))
        command .= " --spend-hourglass"
    if (botConfig.get("forceInjectAccounts") && InStr(botConfig.get("deleteMethod"), "Inject"))
        command .= " --force-inject"
    if (forceRegeneration && botConfig.get("deleteMethod") != "Rename Account" && botConfig.get("deleteMethod") != "Claim Shop Packs" && botConfig.get("deleteMethod") != "Battle Tutorial" && botConfig.get("deleteMethod") != "Solo Battles")
        command .= " --force-clear-used"

    hScheduleLock := CreateAccountListSchedule_AcquireLock(0, instance)
    if (!hScheduleLock) {
        LogError("Could not acquire schedule lock for instance " . instance)
        return
    }
    RunWait, %command%,, Hide
    CreateAccountListSchedule_ReleaseLock(hScheduleLock)
    if (ErrorLevel)
        LogError("carddb schedule-accounts failed for instance " . instance)
    else
        CreateAccountList_WriteText(methodStampFile, curStamp)
}
