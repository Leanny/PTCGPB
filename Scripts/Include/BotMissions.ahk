; Mission navigation and reward claiming

HomeAndMission(homeonly := 0, completeSecondMisson=false) {
    global session

    Sleep, 250
    Leveled := 0
    Loop {
        session.set("failSafe", A_TickCount)
        failSafeTime := 0
        Loop {
            FindImageAndClick("Mission_ThemeCollectionButtonIcon", 261, 478, , 1000, 1)
            Delay(1)

            if(FindOrLoseImage("Mission_ThemeCollectionButtonIcon", 0, failSafeTime)){
                break
            }
            failSafeTime := (A_TickCount - session.get("failSafe")) // 1000
        }
        if(!homeonly){
            FindImageAndClick("Mission_ThemeCollectionButtonIcon", 261, 478, , 1000)

            wonderpicked := 0
            session.set("failSafe", A_TickCount)
            failSafeTime := 0
            Loop {
                Delay(1)

                Loop {
                    if (completeSecondMisson){
                        adbClick_wbb(150, 390)
                    }
                    else {
                        adbClick_wbb(150, 286)
                    }
                    Delay(1)
                    failSafeTime := (A_TickCount - session.get("failSafe")) // 1000

                    if(FindOrLoseImage("Mission_ThemeCollectionButtonIcon", 1, failSafeTime, 10)){
                        break
                    }
                }

                if(FindOrLoseImage("Mission_MissionIconTopAreaInDetails", 0, failSafeTime) || FindOrLoseImage("Mission_MissionIconTopAreaInDetailsAlt", 0, failSafeTime))
                    break

                if(FindOrLoseImage("Create_SoloBattleMissionIconInDetail", 0, failSafeTime)) {
                    SetBeginnerMissionsDone()
                    return
                }

                if (FindOrLoseImage("Mission_FirstWonderpickMissionIconInDetails", 0, failSafeTime)){
                    adbClick_wbb(141, 396) ; click try it and go to wonderpick page
                    DoWonderPickOnly()
                    wonderpicked := 1
                    break
                }

                failSafeTime := (A_TickCount - session.get("failSafe")) // 1000
            }
            if(!wonderpicked)
                break
        } else
            break
    }

    session.set("failSafe", A_TickCount)
    failSafeTime := 0
    Loop {
        Delay(1)

        adbClick_wbb(139, 424) ;clicks complete mission
        Delay(1)
        clickButton := FindOrLoseImage("Common_ColorChangeButton", 0, failSafeTime, 80)
        if(clickButton) {
            adbClick_wbb(110, 435)
            Delay(1)
        }
        else if(FindOrLoseImage("Common_ShopButtonInMain", 1, failSafeTime)) {
            GoToMain()
            break
        }
        else
            break
        failSafeTime := (A_TickCount - session.get("failSafe")) // 1000
        CreateStatusMessage("In failsafe for WonderPick. " . failSafeTime "/45 seconds")
    }
    return Leveled
}

;-------------------------------------------------------------------------------
; ClaimAllMissionRewards - Unified single-pass claim for Daily + Special missions.
; Handles the full Special-event lifecycle: AdvanceSpecialEventSteps, Elite Deck
; claims and per-event metadata (claimCount). X remains legacy status metadata
; and does not decide whether an active event can be claimed.
; Returns {daily: bool, special: bool, eliteDeckRestart: bool}.
;-------------------------------------------------------------------------------
ClaimAllMissionRewards(claimDaily := false, claimSpecial := false, accountMeta := "", isEliteRetry := false) {
    global botConfig, session

    if (!claimDaily && !claimSpecial)
        return {daily: false, special: false, eliteDeckRestart: false}

    LogInfo("Claiming mission rewards | daily=" . (claimDaily ? 1 : 0) . " | special=" . (claimSpecial ? 1 : 0))

    method := botConfig.get("deleteMethod")

    ; --- Special-mission eligibility & advance ---
    specialEligible := false
    if (claimSpecial) {
        if (botConfig.get("claimSpecialMissions") = 1
            && !session.get("missionDoneList")["specialMissionsDone"]
            && (method = "Inject 13P+" || method = "Inject Wonderpick 96P+" || method = "Inject Rewards")) {

            if (!IsObject(accountMeta) && session.get("injectMethod") && session.get("loadedAccount") && session.get("accountFileName") != "") {
                accountMetaPath := A_ScriptDir "\..\Accounts\Saved\" . session.get("scriptName") . "\" . session.get("accountFileName")
                accountMeta := AccountMetadata_Get(session.get("scriptName"), session.get("accountFileName"), accountMetaPath)
            }

            syncSpecialEvents()

            if (!IsObject(accountMeta) || AccountEligibility_NeedsSpecialMissionClaim(accountMeta))
                specialEligible := true
        }
    }

    if (!isEliteRetry) {
        session.set("forceReceiveGiftThisRun", 0)
        session.set("autoWonderPickDoneThisRun", 0)
        session.set("autoSendThanksDoneThisRun", 0)
        session.set("autoBattleDoneThisRun", 0)
        session.set("autoWishlistDoneThisRun", 0)
        session.set("autoAccessoriesDoneThisRun", 0)
    }
    session.set("specialMissionClaimUiEvents", {})

    advance := {"advancedAny": false, "needClaimUi": false, "forceGift": false, "eliteDeckClaim": false, "claimUiEvents": {}, "loginOnlyEvents": {}}
    if (specialEligible) {
        accountMetaPath := ""
        if (session.get("injectMethod") && session.get("loadedAccount") && session.get("accountFileName") != "")
            accountMetaPath := A_ScriptDir "\..\Accounts\Saved\" . session.get("scriptName") . "\" . session.get("accountFileName")

        if (accountMetaPath != "")
            advance := AccountMetadata_AdvanceSpecialEventSteps(session.get("scriptName"), session.get("accountFileName"), accountMetaPath)

        if (advance["forceGift"])
            session.set("forceReceiveGiftThisRun", 1)
        if (IsObject(advance["claimUiEvents"]))
            session.set("specialMissionClaimUiEvents", advance["claimUiEvents"])
    }

    doSpecial := specialEligible && advance["needClaimUi"]
    eliteDeckClaim := advance["eliteDeckClaim"]

    ; --- Check if all Special events are expired ---
    isAllEventExpired := true
    if (doSpecial) {
        for specialEventName, specialEventObj in session.get("specialEventList") {
            if(!specialEventObj.isExpiredSpecialEvent()){
                isAllEventExpired := false
                break
            }
        }
    }

    dailyClaimed := false
    specialDone := !doSpecial || isAllEventExpired
    eliteDeckRestart := false

    eventResult := initEventResult()
    if (doSpecial && !specialDone) {
        claimUiEvents := session.get("specialMissionClaimUiEvents")
        hasClaimFilter := IsObject(claimUiEvents)
        if (hasClaimFilter) {
            filterCount := 0
            for k, v in claimUiEvents
                filterCount++
            if (filterCount < 1)
                hasClaimFilter := false
        }
        for specialEventName, specialEventObj in session.get("specialEventList") {
            if (specialEventObj.isExpiredSpecialEvent() || (hasClaimFilter && !claimUiEvents.HasKey(specialEventName)))
                eventResult[specialEventName] := true
        }
        if (isAllEventGotReward(eventResult))
            specialDone := true
    }

    dailyMasterGid := ""
    dailyClaimItems := ""
    helperClaims := ""
    claimedEventsThisRun := {}
    claimedGiftEventsThisRun := {}
    missingFromListEvents := {}
    session.set("visuallyClearedEventsThisRun", {})
    missionCardWatcherStarted := false
    openedMissionsUi := false

    if ((claimDaily || !specialDone) && Missions_ShouldReadRamBeforeMenu(claimDaily, doSpecial, specialDone, eventResult, botConfig, session.get("packsThisRun"))) {
        helperClaims := GetPtcgpbMissionClaims(2)
        if (IsObject(helperClaims) && helperClaims.ok) {
            if (doSpecial && !specialDone) {
                Missions_RunAutoActions(helperClaims, advance, accountMeta)
            }
            if ((claimDaily || !specialDone) && IsObject(helperClaims) && helperClaims.ok) {
                Missions_ApplyHelperClaimsFilter(helperClaims, claimDaily, doSpecial, specialDone, eventResult, dailyMasterGid, dailyClaimItems, accountMeta)
                if (!claimDaily && specialDone)
                    LogInfo("Missions: helper reports nothing claimable/eligible, skipping Missions menu")
            }
        }
    }

    if (claimDaily || !specialDone) {
        SetGameSpeed(3)

        ; --- Navigate to Missions page and activate the List tab ---
        if (!NavigateToMissions())
            return {daily: false, special: false, eliteDeckRestart: false}
        openedMissionsUi := true

        if (!(IsObject(helperClaims) && helperClaims.ok)) {
            helperClaims := GetPtcgpbMissionClaims(2)
            if (IsObject(helperClaims) && helperClaims.ok) {
                if (doSpecial && !specialDone) {
                    preAutoSig := (session.get("autoWishlistDoneThisRun") ? 1 : 0) . "|" . (session.get("autoSendThanksDoneThisRun") ? 1 : 0) . "|" . (session.get("autoAccessoriesDoneThisRun") ? 1 : 0) . "|" . (session.get("autoWonderPickDoneThisRun") ? 1 : 0) . "|" . (session.get("autoBattleDoneThisRun") ? 1 : 0)
                    didAuto := Missions_RunAutoActions(helperClaims, advance, accountMeta)
                    postAutoSig := (session.get("autoWishlistDoneThisRun") ? 1 : 0) . "|" . (session.get("autoSendThanksDoneThisRun") ? 1 : 0) . "|" . (session.get("autoAccessoriesDoneThisRun") ? 1 : 0) . "|" . (session.get("autoWonderPickDoneThisRun") ? 1 : 0) . "|" . (session.get("autoBattleDoneThisRun") ? 1 : 0)
                    if (didAuto || postAutoSig != preAutoSig) {
                        if (!NavigateToMissions())
                            return {daily: false, special: false, eliteDeckRestart: false}
                        openedMissionsUi := true
                        if (!(IsObject(helperClaims) && helperClaims.ok))
                            helperClaims := GetPtcgpbMissionClaims(2)
                    }
                }
                if (IsObject(helperClaims) && helperClaims.ok) {
                    Missions_ApplyHelperClaimsFilter(helperClaims, claimDaily, doSpecial, specialDone, eventResult, dailyMasterGid, dailyClaimItems, accountMeta)
                    if (!claimDaily && specialDone)
                        LogInfo("Missions: post-navigation helper reports nothing claimable/eligible, skipping tabs")
                }
            } else if (doSpecial && botConfig.get("wonderpickForEventMissions") = 1 && botConfig.get("deleteMethod") != "Create Bots (13P)" && !session.get("autoWonderPickDoneThisRun") && (!IsObject(accountMeta) || AccountEligibility_FlagIsExpired(accountMeta, "W", 24))) {
                LogWarn("Missions: helper claims unavailable; running fallback Wonder Pick for wonderpickForEventMissions=1")
                Missions_MaybeDoAutoWonderPick("", "", accountMeta)
                if ((claimDaily || !specialDone) && !NavigateToMissions())
                    return {daily: false, special: false, eliteDeckRestart: false}
            }
        }

        if (claimDaily || !specialDone) {
            ; --- Mission card watcher (captures cards awarded during special mission claims) ---
            if (doSpecial && !specialDone && Missions_AnyPendingEventMayAwardCards(eventResult, session.get("specialEventList"))) {
                if (InitPackOpening(true))
                    missionCardWatcherStarted := true
            }

            locale := Missions_GetAccountLocale()
            ocrDir := ""
            ocrAvailable := (RapidOcr_FindExe(ocrDir) != "")
            dailyTitlesInfo := (claimDaily && !dailyClaimed) ? Missions_GetDailyTitles(locale) : ""

            claimUiEvents := session.get("specialMissionClaimUiEvents")
            hasClaimFilter := IsObject(claimUiEvents)
            if (hasClaimFilter) {
                filterCount := 0
                for k, v in claimUiEvents
                    filterCount++
                if (filterCount < 1)
                    hasClaimFilter := false
            }

            ; === Fast path: wait for landed tab to settle before touching List ===
            landedTargets := []
            if (ocrAvailable) {
                if (claimDaily && !dailyClaimed)
                    landedTargets.Push({kind: "daily", id: "Daily Missions", header: dailyTitlesInfo.header, indexTitle: dailyTitlesInfo.index})

                if (doSpecial && !specialDone) {
                    for specialEventName, specialEventObj in session.get("specialEventList") {
                        if (eventResult.HasKey(specialEventName) && eventResult[specialEventName])
                            continue
                        if (specialEventObj.isExpiredSpecialEvent()) {
                            eventResult[specialEventName] := true
                            continue
                        }
                        if (hasClaimFilter && !claimUiEvents.HasKey(specialEventName)) {
                            eventResult[specialEventName] := true
                            continue
                        }
                        if (!specialEventObj.hasOcrTitles)
                            continue

                        evHeader := specialEventObj.getTitleForLocale(locale.file)
                        evIndex := specialEventObj.getIndexTitleForLocale(locale.file)
                        matchHdr := (evHeader != "") ? evHeader : evIndex
                        if (matchHdr != "")
                            landedTargets.Push({kind: "special", id: specialEventName, header: matchHdr, indexTitle: evIndex, obj: specialEventObj})
                    }
                    if (isAllEventGotReward(eventResult))
                        specialDone := true
                }
            }

            if ((claimDaily && !dailyClaimed) || (ocrAvailable && landedTargets.Length() > 0)) {
                landed := Missions_WaitForLandedTab(locale, ocrAvailable, (claimDaily && !dailyClaimed), (landedTargets.Length() > 0))
                if (IsObject(landed)) {
                    if (landed.kind = "aborted") {
                        LogWarn("Missions: aborted mission claim after MissionDeck failsafe")
                        if (missionCardWatcherStarted) {
                            TerminateHelper()
                            missionCardWatcherStarted := false
                        }
                        return {daily: false, special: false, eliteDeckRestart: false}
                    } else if (landed.kind = "daily_needle") {
                        LogInfo("Missions: landed directly on Daily Missions, claiming without List navigation")
                        ClaimDailyOnCurrentTab(dailyClaimItems, dailyMasterGid)
                        dailyClaimed := true
                    } else if (landed.kind = "list") {
                        LogInfo("Missions: landed directly on List tab")
                    } else if (landed.kind = "header") {
                        matched := Missions_MatchLandedHeaderTarget(landed.hdr, landedTargets)
                        if (IsObject(matched)) {
                            if (matched.kind = "daily") {
                                LogInfo("Missions: landed directly on Daily Missions (header='" . landed.hdr.joined . "'), claiming without List navigation")
                                ClaimDailyOnCurrentTab(dailyClaimItems, dailyMasterGid)
                                dailyClaimed := true
                            } else {
                                LogInfo("Missions: landed directly on '" . matched.id . "' (header='" . landed.hdr.joined . "'), claiming without List navigation")
                                Missions_ClaimOpenedSpecialEvent(matched.id, matched.obj, eventResult, matched.header, locale, helperClaims, eliteDeckClaim, claimedEventsThisRun, claimedGiftEventsThisRun, specialDone, eliteDeckRestart)
                            }
                        } else {
                            LogInfo("Missions: landed on non-target tab ('" . landed.hdr.joined . "'), switching to List")
                        }
                    }
                }
            }

            ; === Phase A: List-based OCR navigation (direct tile tap + header verification) ===
            if (ocrAvailable && !eliteDeckRestart) {
                if (claimDaily && !dailyClaimed) {
                    if (FindOrLoseImage("Mission_DailyMissionImage", 0, 0, , true)) {
                        LogInfo("Missions: already on Daily Missions after previous claim, claiming without List navigation")
                        ClaimDailyOnCurrentTab(dailyClaimItems, dailyMasterGid)
                        dailyClaimed := true
                    } else if (Missions_OpenTabFromList(dailyTitlesInfo.index, dailyTitlesInfo.header, locale, "Daily Missions") = 1) {
                        ClaimDailyOnCurrentTab(dailyClaimItems, dailyMasterGid)
                        dailyClaimed := true
                    }
                }

                if (!eliteDeckRestart && doSpecial && !specialDone) {
                    for specialEventName, specialEventObj in session.get("specialEventList") {
                        if (specialDone)
                            break
                        if (eventResult.HasKey(specialEventName) && eventResult[specialEventName])
                            continue
                        if (specialEventObj.isExpiredSpecialEvent()) {
                            eventResult[specialEventName] := true
                            continue
                        }
                        if (hasClaimFilter && !claimUiEvents.HasKey(specialEventName)) {
                            eventResult[specialEventName] := true
                            continue
                        }
                        if (!specialEventObj.hasOcrTitles)
                            continue

                        evHeader := specialEventObj.getTitleForLocale(locale.file)
                        evIndex := specialEventObj.getIndexTitleForLocale(locale.file)
                        openRes := Missions_OpenTabFromList(evIndex, evHeader, locale, specialEventName)
                        if (openRes != 1) {
                            if (openRes = 0 && !specialEventObj.hasImageNeedles) {
                                LogInfo("Missions: event tile not found in List for '" . specialEventName . "' (locale=" . locale.file . "), marking done")
                                eventResult[specialEventName] := true
                                missingFromListEvents[specialEventName] := true
                            } else if (openRes = -1) {
                                LogWarn("Missions: transient List navigation failure for '" . specialEventName . "' (locale=" . locale.file . "), not marking done")
                            }
                            continue
                        }

                        claimedOk := Missions_ClaimOpenedSpecialEvent(specialEventName, specialEventObj, eventResult, evHeader, locale, helperClaims, eliteDeckClaim, claimedEventsThisRun, claimedGiftEventsThisRun, specialDone, eliteDeckRestart)
                        if (!claimedOk && !eliteDeckRestart && !specialDone && !(eventResult.HasKey(specialEventName) && eventResult[specialEventName])) {
                            if (Missions_OpenTabFromList(evIndex, evHeader, locale, specialEventName) = 1)
                                Missions_ClaimOpenedSpecialEvent(specialEventName, specialEventObj, eventResult, evHeader, locale, helperClaims, eliteDeckClaim, claimedEventsThisRun, claimedGiftEventsThisRun, specialDone, eliteDeckRestart)
                        }
                        if (eliteDeckRestart)
                            break
                    }
                }
            }

            ; === Phase B: Legacy right-arrow scan fallback ===
            ; Runs only if Daily could not be resolved via OCR or any unclaimed legacy
            ; needle-based (.sevt with RedBox/BlueBox) event still remains.
            needLegacyScan := false
            if (!eliteDeckRestart) {
                needLegacyScan := (claimDaily && !dailyClaimed)
                if (!needLegacyScan && doSpecial && !specialDone) {
                    for specialEventName, specialEventObj in session.get("specialEventList") {
                        if (eventResult.HasKey(specialEventName) && eventResult[specialEventName])
                            continue
                        if (!specialEventObj.isExpiredSpecialEvent() && specialEventObj.hasImageNeedles) {
                            needLegacyScan := true
                            break
                        }
                    }
                }
            }

            if (needLegacyScan) {
                Missions_EnsureListTab()
                session.set("failSafe", A_TickCount)
                failSafeTime := 0
                movedRightCount := 0
                maxMissionPages := 15
                Loop {
                    if ((!claimDaily || dailyClaimed) && specialDone)
                        break

                    Delay(2)

                    ; special case: welcome back / first-mission-completed modal
                    Missions_DismissPreClaimPopup("Missions")

                    ; Check for Daily Missions on this page
                    if (claimDaily && !dailyClaimed && FindOrLoseImage("Mission_DailyMissionImage", 0, failSafeTime)) {
                        ClaimDailyOnCurrentTab()
                        dailyClaimed := true
                        session.set("failSafe", A_TickCount)
                        failSafeTime := 0
                        continue
                    }

                    ; Check for Special Missions on this page (legacy needle events)
                    if (doSpecial && !specialDone) {
                        if (eliteDeckClaim && !isAllEventGotReward(eventResult)) {
                            eliteDeckVisible := false
                            for specialEventName, specialEventObj in session.get("specialEventList") {
                                if (specialEventObj.hasImageNeedles && specialEventObj.isEliteDeck && !specialEventObj.isExpiredSpecialEvent()) {
                                    if (specialEventObj.isExistNeedleInScreen(session.get("winTitle")) = 2) {
                                        eliteDeckVisible := true
                                        break
                                    }
                                }
                            }
                            if (eliteDeckVisible) {
                                session.set("failSafe", A_TickCount)
                                parkTime := 0
                                parked := false
                                Loop {
                                    claimedEventName := ClaimVisibleEventRewards(eventResult)
                                    if (claimedEventName) {
                                        parked := true
                                        evObjLegacy := session.get("specialEventList").HasKey(claimedEventName) ? session.get("specialEventList")[claimedEventName] : ""
                                        Missions_RecordClaimedEvent(claimedEventName, evObjLegacy, claimedEventsThisRun, claimedGiftEventsThisRun, "", false)
                                        if (HelperHasCardResult()) {
                                            eliteDeckRestart := true
                                            specialDone := true
                                        }
                                        break
                                    }
                                    Delay(1)
                                    parkTime := (A_TickCount - session.get("failSafe")) // 1000
                                    CreateStatusMessage("Parking on Elite Deck claim page...`n(" . parkTime . "/45 seconds)")
                                    if (parkTime > 45)
                                        break
                                }
                                if (parked) {
                                    session.set("failSafe", A_TickCount)
                                    failSafeTime := 0
                                    if (eliteDeckRestart)
                                        break
                                    if (isAllEventGotReward(eventResult))
                                        specialDone := true
                                    continue
                                }
                            }
                        }

                        claimedEventName := ClaimVisibleEventRewards(eventResult)
                        if (claimedEventName) {
                            session.set("failSafe", A_TickCount)
                            failSafeTime := 0
                            evObjLegacy := session.get("specialEventList").HasKey(claimedEventName) ? session.get("specialEventList")[claimedEventName] : ""
                            Missions_RecordClaimedEvent(claimedEventName, evObjLegacy, claimedEventsThisRun, claimedGiftEventsThisRun, "", false)
                            if (isAllEventGotReward(eventResult))
                                specialDone := true
                            continue
                        }
                    }

                    ; Wrapped around (Premium Lock = full loop completed)
                    if (FindOrLoseImage("Mission_PremiumLockImage", 0, failSafeTime))
                        break

                    movedRightCount++
                    failSafeTime := (A_TickCount - session.get("failSafe")) // 1000
                    CreateStatusMessage("Scanning mission rewards page " . movedRightCount . "`n(" . failSafeTime . "/60 seconds)")
                    adbClick_wbb(197, 459)
                    Delay(0.2)
                    adbClick_wbb(175, 445)
                    if (failSafeTime > 60 || movedRightCount >= maxMissionPages)
                        break
                }
            }
        }
    }

    ; --- Elite Deck restart: finish claim then re-run for remaining rewards ---
    if (eliteDeckRestart && eliteDeckClaim && HelperHasCardResult()) {
        eliteDeckResult := ReadEliteDeckResult(45)
        FinishEliteDeckClaim(eliteDeckResult)
        return ClaimAllMissionRewards(false, claimSpecial, accountMeta, true)
    }

    if (missionCardWatcherStarted) {
        Missions_RecordClaimedMissionCards(claimedEventsThisRun)
        missionCardWatcherStarted := false
    }

    ; --- Post-claim metadata for Special missions ---
    if (specialEligible) {
        session.get("missionDoneList")["specialMissionsDone"] := 1
        session.set("cantOpenMorePacks", 0)

        if (advance["advancedAny"] && session.get("injectMethod") && session.get("loadedAccount") && session.get("accountFileName") != "") {
            accountMetaPath := A_ScriptDir "\..\Accounts\Saved\" . session.get("scriptName") . "\" . session.get("accountFileName")
            scriptName := session.get("scriptName")
            accFile := session.get("accountFileName")

            if (IsObject(advance["claimUiEvents"])) {
                visuallyClearedMap := session.get("visuallyClearedEventsThisRun")
                anyModernClaimed := false
                needPostClaimsRead := false
                for evName, _ in advance["claimUiEvents"] {
                    if (claimedEventsThisRun.HasKey(evName) && session.get("specialEventList").HasKey(evName) && session.get("specialEventList")[evName].isModernHelperEvent()) {
                        anyModernClaimed := true
                        evObjChk := session.get("specialEventList")[evName]
                        visClr := (IsObject(visuallyClearedMap) && visuallyClearedMap.HasKey(evName)) ? true : false
                        if (!Missions_CanSkipPostClaimRamRead(evObjChk, helperClaims, botConfig, accountMeta, visClr, claimedGiftEventsThisRun.HasKey(evName)))
                            needPostClaimsRead := true
                    }
                }
                postClaims := ""
                if (anyModernClaimed) {
                    cachedPost := session.get("lastMissionClaimsRecheck")
                    if (IsObject(cachedPost) && IsObject(cachedPost.data) && cachedPost.data.ok && Missions_IsCompleteRamSnapshot(cachedPost.data) && Missions_IsPostClaimsFresh(helperClaims, cachedPost.data, claimedEventsThisRun, session.get("specialEventList")) && (A_TickCount - cachedPost.tick) <= 6000) {
                        postClaims := cachedPost.data
                    } else if (needPostClaimsRead) {
                        postClaims := GetPtcgpbMissionClaims(2)
                        if (IsObject(postClaims) && postClaims.ok && !Missions_IsPostClaimsFresh(helperClaims, postClaims, claimedEventsThisRun, session.get("specialEventList"))) {
                            Sleep, 500
                            retryPost := GetPtcgpbMissionClaims(2)
                            if (Missions_IsPostClaimsFresh(helperClaims, retryPost, claimedEventsThisRun, session.get("specialEventList"))) {
                                postClaims := retryPost
                            } else {
                                LogWarn("Missions: post-claim RAM snapshot appears stale (fetchedAt=" . postClaims.fetchedAt . ", pre=" . (IsObject(helperClaims) ? helperClaims.fetchedAt : 0) . "), discarding")
                                postClaims := ""
                            }
                        }
                    } else {
                        LogDebug("Missions: skipping redundant post-claim RAM read (visually cleared + incomplete future missions remain)")
                    }
                }
                session.set("lastMissionClaimsRecheck", "")
                session.set("visuallyClearedEventsThisRun", "")
                finalClaims := (IsObject(postClaims) && postClaims.ok) ? postClaims : helperClaims

                missingConfirmDone := false
                missingConfirmClaims := ""
                for evName, _ in advance["claimUiEvents"] {
                    evObj := session.get("specialEventList").HasKey(evName) ? session.get("specialEventList")[evName] : ""
                    if (!IsObject(evObj) || !evObj.isModernHelperEvent())
                        continue
                    didClaim := claimedEventsThisRun.HasKey(evName) ? true : false
                    mGid := evObj.getMasterGroupId()
                    groupSt := (IsObject(finalClaims) && finalClaims.ok && finalClaims.hasStatus && mGid != "" && finalClaims.groupStatus.HasKey(mGid)) ? finalClaims.groupStatus[mGid] : ""
                    compRem := Missions_CountCompletableIncomplete(evObj, finalClaims, botConfig, accountMeta)
                    methodNow := botConfig.get("deleteMethod")
                    isPackModeNow := (methodNow = "Inject 13P+" || methodNow = "Inject Wonderpick 96P+")
                    pendingGiftCollect := (!isPackModeNow && (claimedGiftEventsThisRun.HasKey(evName) || session.get("forceReceiveGiftThisRun")) && Missions_HasIncompleteKind(evObj, finalClaims, "collect"))
                    onlyIgnoredClaimables := false
                    if (evObj.claimPolicy = "valuable" && IsObject(groupSt) && groupSt.claimable > 0 && IsObject(finalClaims) && finalClaims.ok && mGid != "") {
                        evClaimIds := (IsObject(finalClaims.byGroup) && finalClaims.byGroup.HasKey(mGid)) ? finalClaims.byGroup[mGid] : []
                        if (!Missions_HasValuableOrNoValuables(evObj, evClaimIds, finalClaims))
                            onlyIgnoredClaimables := true
                    }
                    if (IsObject(groupSt) && (groupSt.claimable = 0 || onlyIgnoredClaimables) && compRem = 0 && !pendingGiftCollect) {
                        nextWave := evObj.getNextFutureWaveUtc()
                        if (nextWave != "") {
                            AccountMetadata_MarkSpecialEventState(scriptName, accFile, evName, 0, nextWave, didClaim, accountMetaPath)
                            LogInfo("Special event '" . evName . "': wave complete (incompleteTotal=" . groupSt.incomplete . ", completableLeft=0), next check at " . nextWave . " UTC")
                        } else {
                            blockedBy := Missions_ComputeBlockedCapabilities(evObj, finalClaims, botConfig, accountMeta)
                            AccountMetadata_MarkSpecialEventState(scriptName, accFile, evName, 1, "", didClaim, accountMetaPath, blockedBy)
                            LogInfo("Special event '" . evName . "': completed (incompleteTotal=" . groupSt.incomplete . ", completableLeft=0" . (blockedBy != "" ? ", blockedBy=" . blockedBy : "") . "), marked DONE")
                        }
                    } else {
                        prevEvProg := AccountMetadata_GetSpecialEventProgress(accountMeta, evName)
                        wasInPreClaims := (IsObject(helperClaims) && helperClaims.ok && mGid != ""
                            && ((IsObject(helperClaims.groupStatus) && helperClaims.groupStatus.HasKey(mGid))
                            || (IsObject(helperClaims.byGroup) && helperClaims.byGroup.HasKey(mGid))))
                        wasObservedActive := (didClaim || wasInPreClaims || prevEvProg["claimCount"] > 0)
                        stillInFinalRam := (IsObject(finalClaims) && finalClaims.ok && mGid != "" && ((IsObject(finalClaims.groupStatus) && finalClaims.groupStatus.HasKey(mGid)) || (IsObject(finalClaims.byGroup) && finalClaims.byGroup.HasKey(mGid))))
                        finalRamComplete := Missions_IsCompleteRamSnapshot(finalClaims)
                        missingViaList := (finalRamComplete && !stillInFinalRam && missingFromListEvents.HasKey(evName) && Missions_CanMarkMissingEventDone(evObj, "", wasObservedActive))
                        missingViaRamOnly := (!missingViaList && Missions_IsEventMissingAndDone(evObj, finalClaims, "", wasObservedActive))
                        missingViaRamConfirmed := false
                        if (!pendingGiftCollect && missingViaRamOnly) {
                            if (!missingConfirmDone) {
                                missingConfirmDone := true
                                Sleep, 500
                                missingConfirmClaims := GetPtcgpbMissionClaims(2)
                            }
                            missingViaRamConfirmed := Missions_IsEventMissingAndDone(evObj, missingConfirmClaims, "", wasObservedActive)
                            if (!missingViaRamConfirmed)
                                LogWarn("Special event '" . evName . "': absent in initial RAM read but unconfirmed on re-read, deferring instead of marking DONE")
                        }
                        if (!pendingGiftCollect && (missingViaList || missingViaRamConfirmed)) {
                            AccountMetadata_MarkSpecialEventState(scriptName, accFile, evName, 1, "", didClaim, accountMetaPath)
                            LogInfo("Special event '" . evName . "': absent from active missions (already completed/disappeared), marked DONE")
                        } else {
                            openAt := evObj.getOpenAtUtc()
                            if (openAt != "" && openAt > A_NowUTC) {
                                nextCheck := openAt
                            } else {
                                nextCheck := SpecialEvent_GetNextDailyResetUtc(evObj.expiryTime)
                                if (evObj.isInLast24Hours() && evObj.expiryDate != "") {
                                    if (pendingGiftCollect) {
                                        nextCheck := A_NowUTC
                                    } else if (Missions_HasIncompleteKind(evObj, finalClaims, "wp") && IsObject(accountMeta)) {
                                        wFlag := AccountEligibility_GetFlag(accountMeta, "W")
                                        if (IsObject(wFlag) && wFlag["validUntil"] != "") {
                                            wRemSec := wFlag["validUntil"]
                                            EnvSub, wRemSec, %A_Now%, Seconds
                                            if (wRemSec > 0) {
                                                wNextUtc := A_NowUTC
                                                EnvAdd, wNextUtc, %wRemSec%, Seconds
                                                expUtc := evObj.expiryDate . (evObj.expiryTime != "" ? evObj.expiryTime : "235959")
                                                if (wNextUtc < expUtc && wNextUtc < nextCheck)
                                                    nextCheck := wNextUtc
                                            }
                                        }
                                    }
                                }
                            }
                            AccountMetadata_MarkSpecialEventState(scriptName, accFile, evName, 0, nextCheck, didClaim, accountMetaPath)
                            progSummary := Missions_FormatProgressSummary(evObj, finalClaims)
                            LogInfo("Special event '" . evName . "': next check at " . nextCheck . " UTC (claimed=" . (didClaim ? 1 : 0) . (progSummary != "" ? " | prog: " . progSummary : "") . ")")
                        }
                    }
                }
            }

            if (IsObject(advance["loginOnlyEvents"])) {
                for evName, evStep in advance["loginOnlyEvents"] {
                    AccountMetadata_BumpSpecialEventClaim(scriptName, accFile, evName, accountMetaPath)
                    LogInfo("Special event login-only step recorded: " . evName . " -> step " . evStep)
                }
            }
            accountMeta := AccountMetadata_Get(scriptName, accFile, accountMetaPath)
            AccountMetadata_ApplySpecialMissionXFlag(scriptName, accFile, accountMeta)
            setMetaData()
        }
    }

    if (openedMissionsUi)
        GoToMain()

    return {daily: dailyClaimed, special: specialEligible, eliteDeckRestart: false}
}

Missions_RecordClaimedEvent(evName, evObj, claimedEventsThisRun, claimedGiftEventsThisRun, evClaimItems := "", useExactItems := true) {
    global session

    claimedEventsThisRun[evName] := true
    if (IsObject(evObj) && evObj.isModernHelperEvent()) {
        hasGift := useExactItems ? evObj.claimItemsIncludeGift(evClaimItems) : (evObj.getEffectiveHasGiftRewards() ? true : false)
        if (hasGift) {
            if (evObj.claimGiftBox) {
                claimedGiftEventsThisRun[evName] := true
                session.set("forceReceiveGiftThisRun", 1)
                LogInfo("Missions: auto-enabling Gift Box pickup (claimed gift reward in '" . evName . "')")
            } else {
                LogInfo("Missions: claimed gift reward in '" . evName . "', but Gift Box pickup is disabled for this event")
            }
        } else {
            LogInfo("Missions: claimed non-gift item(s) only in '" . evName . "', skipping Gift Box trigger")
        }
    } else if (session.get("injectMethod") && session.get("loadedAccount") && session.get("accountFileName") != "") {
        accountMetaPath := A_ScriptDir . "\..\Accounts\Saved\" . session.get("scriptName") . "\" . session.get("accountFileName")
        AccountMetadata_BumpSpecialEventClaim(session.get("scriptName"), session.get("accountFileName"), evName, accountMetaPath)
    }
}

Missions_FormatProgressSummary(specialEventObj, helperClaims) {
    if (!IsObject(specialEventObj) || !IsObject(helperClaims) || !helperClaims.ok)
        return ""
    mGid := specialEventObj.getMasterGroupId()
    if (mGid = "" || !IsObject(helperClaims.incompleteByGroup) || !helperClaims.incompleteByGroup.HasKey(mGid))
        return ""
    progById := IsObject(helperClaims.progressById) ? helperClaims.progressById : ""
    if (!IsObject(progById))
        return ""

    kindById := {}
    grp := specialEventObj.getCatalogGroup()
    if (IsObject(grp) && IsObject(grp.missionsByKind)) {
        for kind, idArr in grp.missionsByKind {
            if (IsObject(idArr)) {
                for _, id in idArr {
                    if (id != "" && !kindById.HasKey(id))
                        kindById[id] := kind
                }
            }
        }
    }

    parts := []
    for _, incId in helperClaims.incompleteByGroup[mGid] {
        if (!progById.HasKey(incId))
            continue
        p := progById[incId]
        lbl := kindById.HasKey(incId) ? kindById[incId] : incId
        parts.Push(lbl . " " . (p.current + 0) . "/" . (p.target + 0))
        if (parts.Length() >= 3)
            break
    }
    out := ""
    for _, seg in parts
        out .= (out = "" ? "" : ", ") . seg
    return out
}

Missions_HasIncompleteKind(specialEventObj, helperClaims, kind) {
    if (!IsObject(specialEventObj) || !IsObject(helperClaims) || !helperClaims.ok)
        return false
    mGid := specialEventObj.getMasterGroupId()
    if (mGid = "" || !IsObject(helperClaims.incompleteByGroup) || !helperClaims.incompleteByGroup.HasKey(mGid))
        return false
    kindMap := specialEventObj.getMissionIdsByKind(kind)
    for _, incId in helperClaims.incompleteByGroup[mGid] {
        if (kindMap.HasKey(incId))
            return true
    }
    return false
}

Missions_RefreshAfterAuto(ByRef helperClaims, ByRef didAny, ByRef staleClaims) {
    didAny := true
    preTs := (IsObject(helperClaims) && helperClaims.ok && helperClaims.HasKey("fetchedAt")) ? (helperClaims.fetchedAt + 0) : 0
    ref := GetPtcgpbMissionClaims(2)
    if (IsObject(ref) && ref.ok && !(preTs > 0 && ref.HasKey("fetchedAt") && ref.fetchedAt > 0 && ref.fetchedAt < preTs)) {
        helperClaims := ref
        staleClaims := false
    } else {
        staleClaims := true
    }
}

Missions_RunAutoActions(ByRef helperClaims, advance, ByRef accountMeta) {
    didAny := false
    staleClaims := false
    if (Missions_MaybeDoAutoWishlist(helperClaims, advance, accountMeta))
        Missions_RefreshAfterAuto(helperClaims, didAny, staleClaims)
    if (IsObject(helperClaims) && helperClaims.ok && Missions_MaybeDoAutoSendThanks(helperClaims, advance, accountMeta))
        Missions_RefreshAfterAuto(helperClaims, didAny, staleClaims)
    if (IsObject(helperClaims) && helperClaims.ok && Missions_MaybeDoAutoAccessories(helperClaims, advance, accountMeta))
        Missions_RefreshAfterAuto(helperClaims, didAny, staleClaims)
    if (IsObject(helperClaims) && helperClaims.ok && Missions_MaybeDoAutoWonderPick(helperClaims, advance, accountMeta))
        Missions_RefreshAfterAuto(helperClaims, didAny, staleClaims)
    if (IsObject(helperClaims) && helperClaims.ok && Missions_MaybeDoAutoBattle(helperClaims, advance, accountMeta))
        Missions_RefreshAfterAuto(helperClaims, didAny, staleClaims)
    if (staleClaims)
        helperClaims := ""
    return didAny
}

Missions_CountCompletableIncomplete(specialEventObj, helperClaims, botCfg, accountMeta := "", utcNow := "") {
    if (!IsObject(specialEventObj) || !IsObject(helperClaims) || !helperClaims.ok || !helperClaims.hasStatus)
        return -1
    mGid := specialEventObj.getMasterGroupId()
    if (mGid = "" || !IsObject(helperClaims.groupStatus) || !helperClaims.groupStatus.HasKey(mGid))
        return -1
    groupSt := helperClaims.groupStatus[mGid]
    comp := specialEventObj.getCompletableMissionSet(botCfg, accountMeta)
    if (!comp.hasCatalogKinds)
        return groupSt.incomplete

    wishlistMap := specialEventObj.getMissionIdsByKind("wishlist")
    thanksMap := specialEventObj.getMissionIdsByKind("thanks")
    sleevesMap := specialEventObj.getMissionIdsByKind("sleeves")
    playmatMap := specialEventObj.getMissionIdsByKind("playmat")
    wpMap := specialEventObj.getMissionIdsByKind("wp")
    battlePlayMap := specialEventObj.getMissionIdsByKind("battle_play")
    battleWinMap := specialEventObj.getMissionIdsByKind("battle_win")
    battleRentalMap := specialEventObj.getMissionIdsByKind("battle_rental")
    battleRentalWinMap := specialEventObj.getMissionIdsByKind("battle_rental_win")
    battlePointsMap := specialEventObj.getMissionIdsByKind("battle_points")
    actionable := Missions_GetActionableActiveIds(specialEventObj, helperClaims, botCfg, accountMeta, "", utcNow)

    remMissions := 0
    if (IsObject(helperClaims.incompleteByGroup) && helperClaims.incompleteByGroup.HasKey(mGid)) {
        for _, incId in helperClaims.incompleteByGroup[mGid] {
            if (wishlistMap.HasKey(incId) || thanksMap.HasKey(incId) || sleevesMap.HasKey(incId) || playmatMap.HasKey(incId) || wpMap.HasKey(incId) || battlePlayMap.HasKey(incId) || battleWinMap.HasKey(incId) || battleRentalMap.HasKey(incId) || battleRentalWinMap.HasKey(incId) || battlePointsMap.HasKey(incId)) {
                if (comp.set.HasKey(incId) && actionable.HasKey(incId))
                    remMissions++
            } else if (comp.set.HasKey(incId)) {
                remMissions++
            }
        }
    }
    return remMissions
}

Missions_NeedsDisabledCapability(specialEventObj, helperClaims, botCfg, accountMeta, kind, kindMap, baseAnalysis, utcNow := "") {
    mGid := specialEventObj.getMasterGroupId()
    hasInc := false
    hasValInc := false
    for _, incId in helperClaims.incompleteByGroup[mGid] {
        if (kindMap.HasKey(incId)) {
            hasInc := true
            if (baseAnalysis.valMap.HasKey(incId)) {
                hasValInc := true
                break
            }
        }
    }
    if (!hasInc)
        return false
    if (!baseAnalysis.hasValuable || hasValInc)
        return true
    if (!baseAnalysis.hasUnreachableStep)
        return false
    assumed := Missions_GetActionableActiveIds(specialEventObj, helperClaims, botCfg, accountMeta, kind, utcNow)
    for _, incId in helperClaims.incompleteByGroup[mGid] {
        if (kindMap.HasKey(incId) && assumed.HasKey(incId))
            return true
    }
    return false
}

Missions_ComputeBlockedCapabilities(specialEventObj, helperClaims, botCfg, accountMeta := "", utcNow := "") {
    if (!IsObject(specialEventObj) || !IsObject(helperClaims) || !helperClaims.ok)
        return ""
    mGid := specialEventObj.getMasterGroupId()
    grp := specialEventObj.getCatalogGroup()
    if (mGid = "" || !IsObject(grp) || !IsObject(grp.missionsByKind) || !IsObject(helperClaims.incompleteByGroup) || !helperClaims.incompleteByGroup.HasKey(mGid))
        return ""

    method := IsObject(botCfg) ? botCfg.get("deleteMethod") : ""
    wpOn := (method != "Create Bots (13P)" && ((IsObject(botCfg) && botCfg.get("wonderpickForEventMissions")) || specialEventObj.autoWonderPick))
    thanksOn := (method != "Create Bots (13P)" && specialEventObj.autoSendThanks)
    battleOn := (method != "Create Bots (13P)" && specialEventObj.autoBattle && AccountMetadata_HasBT(accountMeta))
    wishlistOn := (method != "Create Bots (13P)" && specialEventObj.autoWishlist)
    accOn := (method != "Create Bots (13P)" && specialEventObj.autoAccessories && AccountMetadata_HasBT(accountMeta))
    packOn := (method = "Inject 13P+" || method = "Inject Wonderpick 96P+")
    friendOn := (method = "Inject Wonderpick 96P+")

    wpMap := specialEventObj.getMissionIdsByKind("wp")
    thanksMap := specialEventObj.getMissionIdsByKind("thanks")
    wishlistMap := specialEventObj.getMissionIdsByKind("wishlist")
    sleevesMap := specialEventObj.getMissionIdsByKind("sleeves")
    playmatMap := specialEventObj.getMissionIdsByKind("playmat")
    accMap := {}
    for _, aMap in [sleevesMap, playmatMap] {
        for k, v in aMap
            accMap[k] := v
    }
    playMap := specialEventObj.getMissionIdsByKind("battle_play")
    winMap := specialEventObj.getMissionIdsByKind("battle_win")
    rentalMap := specialEventObj.getMissionIdsByKind("battle_rental")
    rentalWinMap := specialEventObj.getMissionIdsByKind("battle_rental_win")
    ptsMap := specialEventObj.getMissionIdsByKind("battle_points")
    battleMap := {}
    for _, bMap in [playMap, winMap, rentalMap, rentalWinMap, ptsMap] {
        for k, v in bMap
            battleMap[k] := v
    }
    packMap := specialEventObj.getMissionIdsByKind("pack")
    collectMap := specialEventObj.getMissionIdsByKind("collect")
    friendMap := specialEventObj.getMissionIdsByKind("friend")

    baseAnalysis := Missions_AnalyzeActiveMissions(specialEventObj, helperClaims, botCfg, accountMeta, "", utcNow)
    needW := (!wpOn && method != "Create Bots (13P)") ? Missions_NeedsDisabledCapability(specialEventObj, helperClaims, botCfg, accountMeta, "wp", wpMap, baseAnalysis, utcNow) : false
    needT := (!thanksOn && method != "Create Bots (13P)") ? Missions_NeedsDisabledCapability(specialEventObj, helperClaims, botCfg, accountMeta, "thanks", thanksMap, baseAnalysis, utcNow) : false
    needL := (!wishlistOn && method != "Create Bots (13P)") ? Missions_NeedsDisabledCapability(specialEventObj, helperClaims, botCfg, accountMeta, "wishlist", wishlistMap, baseAnalysis, utcNow) : false
    needA := (!accOn && method != "Create Bots (13P)") ? Missions_NeedsDisabledCapability(specialEventObj, helperClaims, botCfg, accountMeta, "accessories", accMap, baseAnalysis, utcNow) : false
    needB := (!battleOn && method != "Create Bots (13P)") ? Missions_NeedsDisabledCapability(specialEventObj, helperClaims, botCfg, accountMeta, "battle", battleMap, baseAnalysis, utcNow) : false

    needP := false, needF := false
    for _, incId in helperClaims.incompleteByGroup[mGid] {
        if (!packOn && (packMap.HasKey(incId) || collectMap.HasKey(incId)))
            needP := true
        if (!friendOn && friendMap.HasKey(incId))
            needF := true
    }
    return (needW ? "W" : "") . (needT ? "T" : "") . (needL ? "L" : "") . (needA ? "A" : "") . (needB ? "B" : "") . (needP ? "P" : "") . (needF ? "F" : "")
}

Missions_MaybeDoAutoWonderPick(helperClaims, advance, ByRef accountMeta) {
    global botConfig, session

    if (botConfig.get("deleteMethod") = "Create Bots (13P)" || session.get("autoWonderPickDoneThisRun"))
        return false
    if (IsObject(accountMeta) && !AccountEligibility_FlagIsExpired(accountMeta, "W", 24))
        return false

    claimUiEvents := IsObject(advance) && IsObject(advance["claimUiEvents"]) ? advance["claimUiEvents"] : ""
    maxWp := 0
    firstEvName := ""
    for evName, evObj in session.get("specialEventList") {
        if (!IsObject(evObj) || evObj.isExpiredSpecialEvent() || !evObj.autoWonderPick)
            continue
        if (IsObject(claimUiEvents) && !claimUiEvents.HasKey(evName))
            continue
        cnt := Missions_GetWpRemaining(evObj, helperClaims, botConfig, accountMeta)
        if (cnt > maxWp)
            maxWp := cnt
        if (cnt > 0 && firstEvName = "")
            firstEvName := evName
    }
    if (maxWp > 10)
        maxWp := 10
    if (maxWp > 0) {
        LogInfo("Missions: auto Wonder Pick x" . maxWp . " for '" . firstEvName . "' (incomplete WP mission)")
        if (!FindOrLoseImage("Common_ShopButtonInMain", 0, 0, , true))
            GoToMain()
        FindImageAndClick("WonderPick_WonderPickButtonInHome", 59, 429)
        setFlagOnSuccess := botConfig.get("wonderpickForEventMissions") ? true : false
        wpRes := DoWonderPickOnly(maxWp, setFlagOnSuccess)
        session.set("autoWonderPickDoneThisRun", 1)
        if (session.get("injectMethod") && session.get("loadedAccount") && session.get("accountFileName") != "") {
            metaPath := A_ScriptDir . "\..\Accounts\Saved\" . session.get("scriptName") . "\" . session.get("accountFileName")
            accountMeta := AccountMetadata_Get(session.get("scriptName"), session.get("accountFileName"), metaPath)
        }
        return (IsObject(wpRes) ? (wpRes.picked > 0) : true)
    }
    if (botConfig.get("wonderpickForEventMissions") = 1) {
        LogInfo("Missions: no incomplete AutoWonderPick missions remain; running fallback Wonder Pick")
        if (!FindOrLoseImage("Common_ShopButtonInMain", 0, 0, , true))
            GoToMain()
        FindImageAndClick("WonderPick_WonderPickButtonInHome", 59, 429)
        wpRes := DoWonderPickOnly(1, true)
        session.set("autoWonderPickDoneThisRun", 1)
        if (session.get("injectMethod") && session.get("loadedAccount") && session.get("accountFileName") != "") {
            metaPath := A_ScriptDir . "\..\Accounts\Saved\" . session.get("scriptName") . "\" . session.get("accountFileName")
            accountMeta := AccountMetadata_Get(session.get("scriptName"), session.get("accountFileName"), metaPath)
        }
        return (IsObject(wpRes) ? (wpRes.picked > 0) : true)
    }
    return false
}

Missions_FindActiveShowcaseThumbs(ByRef outXs, ByRef outYs) {
    global session
    outXs := []
    outYs := []
    hwnd := getMuMuHwnd(session.get("winTitle"))
    if (!hwnd)
        return 0
    ImageFrameCache_Invalidate()
    pBitmap := ImageFrameCache_Get(hwnd)
    if (!pBitmap)
        return 0
    Gdip_GetImageDimensions(pBitmap, imgW, imgH)
    if (imgW < 100 || imgH < 400)
        return 0
    yBias := MuMuBias()
    y1 := 358 + yBias, y2 := 372 + yBias
    if (y1 < 0)
        y1 := 0
    if (y2 >= imgH)
        y2 := imgH - 1
    x1 := 8, x2 := imgW - 9
    w := x2 - x1 + 1, h := y2 - y1 + 1
    if (Gdip_LockBits(pBitmap, 0, 0, imgW, imgH, Stride, Scan0, BitmapData) != 0)
        return 0

    inCluster := false
    cStart := 0, cEnd := 0, cDark := 0, gap := 0
    Loop, %w% {
        x := x1 + A_Index - 1
        colDark := 0
        Loop, %h% {
            y := y1 + A_Index - 1
            argb := NumGet(Scan0 + 0, (x * 4) + (y * Stride), "UInt")
            r := (argb >> 16) & 0xFF
            g := (argb >> 8) & 0xFF
            b := argb & 0xFF
            if (((r + g + b) // 3) < 155)
                colDark++
        }
        if (colDark > 0) {
            if (!inCluster) {
                inCluster := true
                cStart := x, cEnd := x, cDark := colDark, gap := 0
            } else {
                cEnd := x, cDark += colDark, gap := 0
            }
        } else if (inCluster) {
            gap++
            if (gap > 14) {
                cw := cEnd - cStart + 1
                mid := ((cStart + cEnd) // 2) + 3
                if (cw >= 14 && cw <= 75 && cDark >= 15 && mid >= 25 && mid <= (imgW - 25)) {
                    outXs.Push(mid)
                    outYs.Push(365)
                }
                inCluster := false
            }
        }
    }
    if (inCluster) {
        cw := cEnd - cStart + 1
        mid := ((cStart + cEnd) // 2) + 3
        if (cw >= 14 && cw <= 75 && cDark >= 15 && mid >= 25 && mid <= (imgW - 25)) {
            outXs.Push(mid)
            outYs.Push(365)
        }
    }
    Gdip_UnlockBits(pBitmap, BitmapData)
    return outXs.Length()
}

Missions_DoCommunityShowcaseThanks(count := 5) {
    global session
    count := count + 0
    if (count < 1)
        count := 1
    else if (count > 10)
        count := 10

    if (!FindOrLoseImage("Common_ShopButtonInMain", 0, 0, , true))
        GoToMain()
    FindImageAndClick("Common_ActivatedSocialInMainMenu", 143, 518, , 500)
    FindImageAndClick("Friend_CommunityShowcaseMain", 152, 335, , 200)
    DelayH(1800)

    sent := 0
    didRefresh := false
    emptyRounds := 0
    Loop, 10 {
        if (sent >= count)
            break
        found := Missions_FindActiveShowcaseThumbs(xs, ys)
        if (found > 0) {
            emptyRounds := 0
            Loop, %found% {
                if (sent >= count)
                    break
                sent++
                CreateStatusMessage("Sending showcase thanks (" . sent . "/" . count . ")...")
                adbClick(xs[A_Index], ys[A_Index])
                DelayH(650)
            }
        } else {
            emptyRounds++
            if (emptyRounds >= 4)
                break
        }
        if (sent >= count)
            break
        if (!didRefresh) {
            adbClick(231, 114) ; Refresh Popular Showcases
            DelayH(1600)
            didRefresh := true
        } else {
            adbSwipe("480 480 150 480 500")
            DelayH(1000)
        }
    }
    if (sent < count)
        LogWarn("Missions: showcase thanks incomplete | sent=" . sent . "/" . count)
    else
        LogInfo("Missions: showcase thanks finished | sent=" . sent . "/" . count)

    ; Return directly to Home via bottom-bar Home icon (ESC on Social opens Quit dialog)
    session.set("failSafe", A_TickCount)
    failSafeTime := 0
    Loop {
        if (FindOrLoseImage("Common_ShopButtonInMain", 0, 0, , true)
            || FindOrLoseImage("Friend_BottomDarkHomeIcon", 0, 0, , true))
            break
        adbClick_wbb(35, 511)
        DelayH(800)
        failSafeTime := (A_TickCount - session.get("failSafe")) // 1000
        CreateStatusMessage("Returning Home from Showcases`n(" . failSafeTime . "/20 seconds)")
        if (failSafeTime >= 20) {
            GoToMain()
            break
        }
    }
    DelayH(1000)
}

; True if an event Wonder Pick mission can still be finished before expiry
; (up to 5 picks immediately when not on W cooldown, then 1 stamina / 12h regen).
Missions_CanFinishWpBeforeExpiry(specialEventObj, helperClaims, wpId, accountMeta := "", utcNow := "") {
    if (!IsObject(specialEventObj) || specialEventObj.expiryDate = "" || specialEventObj.expiryTime = "")
        return true
    if (utcNow = "")
        utcNow := A_NowUTC
    remSec := specialEventObj.expiryDate . specialEventObj.expiryTime
    EnvSub, remSec, %utcNow%, Seconds
    if (remSec <= 0)
        return false

    wpLeft := 1
    if (IsObject(helperClaims) && IsObject(helperClaims.progressById) && helperClaims.progressById.HasKey(wpId)) {
        wpLeft := (helperClaims.progressById[wpId].target + 0) - (helperClaims.progressById[wpId].current + 0)
        if (wpLeft <= 0)
            wpLeft := 1
    }

    canDoNow := true
    if (IsObject(accountMeta))
        canDoNow := AccountEligibility_FlagIsExpired(accountMeta, "W", 24)
    if (canDoNow) {
        neededSec := (wpLeft > 5) ? ((wpLeft - 5) * 43200) : 0
    } else {
        if (IsObject(accountMeta["flags"]) && accountMeta["flags"].HasKey("W") && IsObject(accountMeta["flags"]["W"]) && accountMeta["flags"]["W"]["validUntil"] != "") {
            cooldownRemSec := accountMeta["flags"]["W"]["validUntil"]
            EnvSub, cooldownRemSec, %A_Now%, Seconds
            if (cooldownRemSec < 0)
                cooldownRemSec := 0
        } else {
            cooldownRemSec := 43200
        }
        neededSec := cooldownRemSec + ((wpLeft - 1) * 43200)
    }

    return (remSec > neededSec)
}

; Analyzes incomplete missions in a group using cost priority:
; passive -> wishlist (1) -> thanks (2) -> wp (3) -> battle (4).
Missions_AnalyzeActiveMissions(specialEventObj, helperClaims, botCfg := "", accountMeta := "", assumeKind := "", utcNow := "") {
    global botConfig
    out := {}
    valMap := IsObject(specialEventObj) ? specialEventObj.getValuableMissionIds() : {}
    valTotal := 0
    for _, _ in valMap {
        valTotal++
        break
    }
    res := {actionable: out, hasValuable: (valTotal > 0), hasUnreachableStep: false, valMap: valMap}
    if (!IsObject(specialEventObj) || !IsObject(helperClaims) || !helperClaims.ok || !helperClaims.hasStatus)
        return res
    mGid := specialEventObj.getMasterGroupId()
    if (mGid = "" || !IsObject(helperClaims.incompleteByGroup) || !helperClaims.incompleteByGroup.HasKey(mGid))
        return res

    if (!IsObject(botCfg))
        botCfg := botConfig
    method := IsObject(botCfg) ? botCfg.get("deleteMethod") : ""
    wishlistOn := (method != "Create Bots (13P)" && (specialEventObj.autoWishlist || assumeKind = "wishlist"))
    thanksOn := (method != "Create Bots (13P)" && (specialEventObj.autoSendThanks || assumeKind = "thanks"))
    accOn := (method != "Create Bots (13P)" && ((specialEventObj.autoAccessories && AccountMetadata_HasBT(accountMeta)) || assumeKind = "accessories"))
    wpOn := (method != "Create Bots (13P)" && ((IsObject(botCfg) && botCfg.get("wonderpickForEventMissions")) || specialEventObj.autoWonderPick || assumeKind = "wp"))
    battleOn := (method != "Create Bots (13P)" && ((specialEventObj.autoBattle && AccountMetadata_HasBT(accountMeta)) || assumeKind = "battle"))

    wishlistMap := specialEventObj.getMissionIdsByKind("wishlist")
    thanksMap := specialEventObj.getMissionIdsByKind("thanks")
    sleevesMap := specialEventObj.getMissionIdsByKind("sleeves")
    playmatMap := specialEventObj.getMissionIdsByKind("playmat")
    wpMap := specialEventObj.getMissionIdsByKind("wp")
    playMap := specialEventObj.getMissionIdsByKind("battle_play")
    winMap := specialEventObj.getMissionIdsByKind("battle_win")
    rentalMap := specialEventObj.getMissionIdsByKind("battle_rental")
    rentalWinMap := specialEventObj.getMissionIdsByKind("battle_rental_win")
    ptsMap := specialEventObj.getMissionIdsByKind("battle_points")
    collectMap := specialEventObj.getMissionIdsByKind("collect")
    progById := IsObject(helperClaims.progressById) ? helperClaims.progressById : {}
    fbThanks := specialEventObj.getThanksMaxCount()
    fbPlays := specialEventObj.getBattlePlayMaxCount()
    fbWins := specialEventObj.getBattleWinMaxCount()
    fbRental := specialEventObj.getBattleRentalMaxCount()
    fbRentalWin := specialEventObj.getBattleRentalWinMaxCount()
    fbPoints := specialEventObj.getBattlePointsMaxCount()

    if (valTotal = 0) {
        for _, incId in helperClaims.incompleteByGroup[mGid] {
            if (wishlistMap.HasKey(incId) && wishlistOn)
                out[incId] := true
            else if (thanksMap.HasKey(incId) && thanksOn)
                out[incId] := true
            else if ((sleevesMap.HasKey(incId) || playmatMap.HasKey(incId)) && accOn)
                out[incId] := true
            else if (wpMap.HasKey(incId) && wpOn && Missions_CanFinishWpBeforeExpiry(specialEventObj, helperClaims, incId, accountMeta, utcNow))
                out[incId] := true
            else if ((playMap.HasKey(incId) || winMap.HasKey(incId) || rentalMap.HasKey(incId) || rentalWinMap.HasKey(incId) || ptsMap.HasKey(incId)) && battleOn)
                out[incId] := true
        }
        return res
    }

    hasValuableCollectInc := false
    for _, incId in helperClaims.incompleteByGroup[mGid] {
        if (valMap.HasKey(incId) && collectMap.HasKey(incId)) {
            hasValuableCollectInc := true
            break
        }
    }

    comp := specialEventObj.getCompletableMissionSet(botCfg, accountMeta)
    passiveClears := 0
    valActiveCount := 0
    candidates := []
    for _, incId in helperClaims.incompleteByGroup[mGid] {
        isActive := false
        enabled := false
        prio := 0
        left := 1
        if (wishlistMap.HasKey(incId)) {
            isActive := true, enabled := wishlistOn, prio := 1, left := 1
        } else if (thanksMap.HasKey(incId)) {
            isActive := true, enabled := thanksOn, prio := 2, left := fbThanks
        } else if (sleevesMap.HasKey(incId) || playmatMap.HasKey(incId)) {
            isActive := true, enabled := accOn, prio := 3, left := 1
        } else if (wpMap.HasKey(incId)) {
            isActive := true
            enabled := (wpOn && Missions_CanFinishWpBeforeExpiry(specialEventObj, helperClaims, incId, accountMeta, utcNow))
            prio := 4, left := 1
        } else if (playMap.HasKey(incId) || winMap.HasKey(incId) || rentalMap.HasKey(incId) || rentalWinMap.HasKey(incId) || ptsMap.HasKey(incId)) {
            isActive := true, enabled := battleOn, prio := 5
            if (playMap.HasKey(incId))
                left := fbPlays
            else if (winMap.HasKey(incId))
                left := fbWins
            else if (rentalMap.HasKey(incId))
                left := fbRental
            else if (rentalWinMap.HasKey(incId))
                left := fbRentalWin
            else
                left := (fbPoints > 0) ? Ceil(fbPoints / 3) : 1
        } else {
            if (!(valMap.HasKey(incId) && collectMap.HasKey(incId)) && comp.set.HasKey(incId))
                passiveClears++
        }
        if (isActive && enabled) {
            if (progById.HasKey(incId)) {
                left := (progById[incId].target + 0) - (progById[incId].current + 0)
                if (left < 0)
                    left := 0
                if (ptsMap.HasKey(incId) && left > 0)
                    left := Ceil(left / 3)
            }
            if (left <= 0)
                left := 999
            if (valMap.HasKey(incId)) {
                out[incId] := true
                valActiveCount++
            } else {
                candidates.Push({id: incId, prio: prio, left: left})
            }
        }
    }

    if (!IsObject(helperClaims.stepsByGroup) || !helperClaims.stepsByGroup.HasKey(mGid))
        return res

    stepIdSet := {}
    for _, st in helperClaims.stepsByGroup[mGid]
        stepIdSet[st.id] := true
    claimableClears := 0
    if (IsObject(helperClaims.byGroup) && helperClaims.byGroup.HasKey(mGid)) {
        for _, claimId in helperClaims.byGroup[mGid] {
            if (SubStr(claimId, 1, 9) != "MI_GR_RS_" && !stepIdSet.HasKey(claimId))
                claimableClears++
        }
    }

    baseClears := claimableClears + passiveClears + valActiveCount
    maxReachableClears := baseClears + candidates.Length()
    maxExtraNeeded := 0
    for _, st in helperClaims.stepsByGroup[mGid] {
        if (!(valMap.HasKey(st.id) || hasValuableCollectInc))
            continue
        gap := (st.needed + 0) - (st.cleared + 0)
        if (gap <= 0)
            continue
        if (gap > maxReachableClears) {
            res.hasUnreachableStep := true
            if (assumeKind = "")
                continue
        }
        needExtra := gap - baseClears
        if (needExtra > maxExtraNeeded)
            maxExtraNeeded := needExtra
    }

    if (candidates.Length() = 0 || maxExtraNeeded <= 0)
        return res
    if (maxExtraNeeded > candidates.Length())
        maxExtraNeeded := candidates.Length()

    sortKeys := ""
    for idx, c in candidates
        sortKeys .= Format("{:01d}|{:06d}|{}", c.prio, c.left, idx) . "`n"
    Sort, sortKeys
    added := 0
    Loop, Parse, sortKeys, `n, `r
    {
        if (added >= maxExtraNeeded)
            break
        parts := StrSplit(A_LoopField, "|")
        if (parts.Length() >= 3) {
            idx := parts[3] + 0
            if (idx >= 1 && idx <= candidates.Length()) {
                out[candidates[idx].id] := true
                added++
            }
        }
    }
    return res
}

Missions_GetActionableActiveIds(specialEventObj, helperClaims, botCfg := "", accountMeta := "", assumeKind := "", utcNow := "") {
    return Missions_AnalyzeActiveMissions(specialEventObj, helperClaims, botCfg, accountMeta, assumeKind, utcNow).actionable
}

Missions_HasActionableWp(specialEventObj, helperClaims, botCfg := "", accountMeta := "", utcNow := "") {
    global botConfig
    if (!IsObject(specialEventObj) || !IsObject(helperClaims) || !helperClaims.ok)
        return false
    if (!helperClaims.hasStatus)
        return Missions_HasIncompleteKind(specialEventObj, helperClaims, "wp")
    if (!IsObject(botCfg))
        botCfg := botConfig
    actionable := Missions_GetActionableActiveIds(specialEventObj, helperClaims, botCfg, accountMeta, "", utcNow)
    wpMap := specialEventObj.getMissionIdsByKind("wp")
    for wpId, _ in wpMap {
        if (actionable.HasKey(wpId))
            return true
    }
    return false
}

; Remaining Wonder Pick count for an event: prefer actionable missions & PROG lines, else 1.
Missions_GetWpRemaining(specialEventObj, helperClaims, botCfg := "", accountMeta := "", utcNow := "") {
    global botConfig
    if (!IsObject(specialEventObj) || !IsObject(helperClaims) || !helperClaims.ok)
        return 0
    if (!helperClaims.hasStatus)
        return Missions_HasIncompleteKind(specialEventObj, helperClaims, "wp") ? 1 : 0
    mGid := specialEventObj.getMasterGroupId()
    if (mGid = "" || !IsObject(helperClaims.incompleteByGroup) || !helperClaims.incompleteByGroup.HasKey(mGid))
        return 0
    wpMap := specialEventObj.getMissionIdsByKind("wp")
    if (!IsObject(wpMap))
        return 0
    if (!IsObject(botCfg))
        botCfg := botConfig
    actionable := Missions_GetActionableActiveIds(specialEventObj, helperClaims, botCfg, accountMeta, "", utcNow)

    rem := 0
    progById := IsObject(helperClaims.progressById) ? helperClaims.progressById : {}
    for _, incId in helperClaims.incompleteByGroup[mGid] {
        if (!wpMap.HasKey(incId) || !actionable.HasKey(incId))
            continue
        left := 1
        if (progById.HasKey(incId)) {
            need := progById[incId].target + 0
            cleared := progById[incId].current + 0
            left := need - cleared
            if (left < 0)
                left := 0
        }
        if (left > rem)
            rem := left
    }
    return rem
}

; Remaining thanks taps for an event: prefer actionable missions & PROG lines, else catalog max.
Missions_GetThanksRemaining(specialEventObj, helperClaims, botCfg := "", accountMeta := "", utcNow := "") {
    global botConfig
    if (!IsObject(specialEventObj))
        return 0
    fallback := specialEventObj.getThanksMaxCount()
    if (!IsObject(helperClaims) || !helperClaims.ok || !helperClaims.hasStatus)
        return fallback
    mGid := specialEventObj.getMasterGroupId()
    if (mGid = "" || !IsObject(helperClaims.incompleteByGroup) || !helperClaims.incompleteByGroup.HasKey(mGid))
        return 0
    thanksMap := specialEventObj.getMissionIdsByKind("thanks")
    if (!IsObject(thanksMap))
        return fallback
    if (!IsObject(botCfg))
        botCfg := botConfig
    actionable := Missions_GetActionableActiveIds(specialEventObj, helperClaims, botCfg, accountMeta, "", utcNow)

    rem := 0
    progById := IsObject(helperClaims.progressById) ? helperClaims.progressById : {}
    for _, incId in helperClaims.incompleteByGroup[mGid] {
        if (!thanksMap.HasKey(incId) || !actionable.HasKey(incId))
            continue
        left := fallback
        if (progById.HasKey(incId)) {
            need := progById[incId].target + 0
            cleared := progById[incId].current + 0
            left := need - cleared
            if (left < 0)
                left := 0
        }
        if (left > rem)
            rem := left
    }
    if (rem < 1)
        return 0
    return rem
}

Missions_MaybeDoAutoSendThanks(helperClaims, advance, accountMeta := "") {
    global botConfig, session

    if (botConfig.get("deleteMethod") = "Create Bots (13P)" || session.get("autoSendThanksDoneThisRun"))
        return false

    claimUiEvents := IsObject(advance) && IsObject(advance["claimUiEvents"]) ? advance["claimUiEvents"] : ""
    maxCount := 0
    firstEvName := ""
    for evName, evObj in session.get("specialEventList") {
        if (!IsObject(evObj) || evObj.isExpiredSpecialEvent() || !evObj.autoSendThanks)
            continue
        if (IsObject(claimUiEvents) && !claimUiEvents.HasKey(evName))
            continue
        cnt := Missions_GetThanksRemaining(evObj, helperClaims, botConfig, accountMeta)
        if (cnt > maxCount)
            maxCount := cnt
        if (cnt > 0 && firstEvName = "")
            firstEvName := evName
    }
    if (maxCount > 0) {
        LogInfo("Missions: auto-sending " . maxCount . " showcase thanks for '" . firstEvName . "' (remaining Thanks progress)")
        Missions_DoCommunityShowcaseThanks(maxCount)
        session.set("autoSendThanksDoneThisRun", 1)
        return true
    }
    return false
}

Missions_HasActionableWishlist(specialEventObj, helperClaims, botCfg := "", accountMeta := "", utcNow := "") {
    global botConfig
    if (!IsObject(specialEventObj) || !IsObject(helperClaims) || !helperClaims.ok)
        return false
    if (!helperClaims.hasStatus)
        return Missions_HasIncompleteKind(specialEventObj, helperClaims, "wishlist")
    if (!IsObject(botCfg))
        botCfg := botConfig
    actionable := Missions_GetActionableActiveIds(specialEventObj, helperClaims, botCfg, accountMeta, "", utcNow)
    wlMap := specialEventObj.getMissionIdsByKind("wishlist")
    for wlId, _ in wlMap {
        if (actionable.HasKey(wlId))
            return true
    }
    return false
}

Missions_WishlistHeartState() {
    global session
    if (FindOrLoseImage("Pack_PackPointButton", 0, 0, , true)
        || FindOrLoseImage("Common_ShopButtonInMain", 0, 0, , true))
        return ""
    hwnd := getMuMuHwnd(session.get("winTitle"))
    if (!hwnd)
        return ""
    ImageFrameCache_Invalidate()
    pBitmap := ImageFrameCache_Get(hwnd)
    if (!pBitmap)
        return ""
    Gdip_GetImageDimensions(pBitmap, imgW, imgH)
    if (imgW < 272 || imgH < 480)
        return ""
    yBias := MuMuBias()
    if (Gdip_LockBits(pBitmap, 0, 0, imgW, imgH, Stride, Scan0, BitmapData) != 0)
        return ""

    ; Verify card detail lavender header strip above the card (dev y~50 -> win y~65+yBias)
    bgOk := true
    for _, bx in [50, 141] {
        by := 65 + yBias
        if (by < 0 || by >= imgH || bx >= imgW) {
            bgOk := false
            break
        }
        argb := NumGet(Scan0 + 0, (bx * 4) + (by * Stride), "UInt")
        r := (argb >> 16) & 0xFF, g := (argb >> 8) & 0xFF, b := argb & 0xFF
        if !(r >= 185 && r <= 232 && g >= 185 && g <= 232 && b >= 200 && b <= 245 && Abs(r - g) <= 14) {
            bgOk := false
            break
        }
    }

    pinkCnt := 0
    outlineCnt := 0
    if (bgOk) {
        x1 := 252, x2 := 271
        y1 := 58 + yBias, y2 := 78 + yBias
        if (y1 < 0)
            y1 := 0
        if (y2 >= imgH)
            y2 := imgH - 1
        y := y1
        while (y <= y2) {
            x := x1
            while (x <= x2) {
                argb := NumGet(Scan0 + 0, (x * 4) + (y * Stride), "UInt")
                r := (argb >> 16) & 0xFF, g := (argb >> 8) & 0xFF, b := argb & 0xFF
                if (r > 210 && g >= 70 && g <= 165 && b >= 115 && b <= 205 && (r - g) >= 70)
                    pinkCnt++
                else if (r >= 85 && r <= 155 && g >= 95 && g <= 165 && b >= 115 && b <= 185 && (b - r) >= 12)
                    outlineCnt++
                x++
            }
            y++
        }
    }
    Gdip_UnlockBits(pBitmap, BitmapData)

    if (!bgOk)
        return ""
    if (pinkCnt >= 35)
        return "on"
    if (outlineCnt >= 20)
        return "off"
    return ""
}

Missions_WaitWishlistState(wantState, timeoutMs := 5000) {
    deadline := A_TickCount + timeoutMs
    while (A_TickCount <= deadline) {
        st := Missions_WishlistHeartState()
        if (st = wantState)
            return true
        Sleep, 150
    }
    return false
}

Missions_DoAutoWishlist() {
    global session

    if (!FindOrLoseImage("Common_ShopButtonInMain", 0, 0, , true))
        GoToMain()

    ; 1) Open middle booster pack detail screen
    packDeadline := A_TickCount + 15000
    inPack := false
    while (A_TickCount <= packDeadline) {
        if (FindOrLoseImage("Pack_PackPointButton", 0, 0, , true)) {
            inPack := true
            break
        }
        adbClick_wbb(138, 230)
        DelayH(800)
    }
    if (!inPack) {
        LogWarn("Missions: auto-wishlist failed to open pack detail from Home")
        GoToMain()
        return false
    }

    ; 2) Tap marquee strip above pack to open a random card modal
    modalDeadline := A_TickCount + 10000
    curState := ""
    while (A_TickCount <= modalDeadline) {
        curState := Missions_WishlistHeartState()
        if (curState != "")
            break
        adbClick_wbb(141, 157)
        DelayH(800)
    }
    if (curState = "") {
        LogWarn("Missions: auto-wishlist card modal did not open")
        GoToMain()
        return false
    }

    ; 3) Ensure wishlist is toggled ON (if already pink, toggle OFF first then back ON)
    added := false
    if (curState = "on") {
        adbClick_wbb(262, 68)
        if (Missions_WaitWishlistState("off", 4000)) {
            DelayH(350)
            adbClick_wbb(262, 68)
            added := Missions_WaitWishlistState("on", 5000)
        }
    } else {
        adbClick_wbb(262, 68)
        added := Missions_WaitWishlistState("on", 5000)
    }

    ; 4) Leave wishlist clean by immediately removing it again
    removed := false
    if (added) {
        DelayH(1000)
        adbClick_wbb(262, 68)
        removed := Missions_WaitWishlistState("off", 5000)
        if (!removed) {
            adbClick_wbb(262, 68)
            removed := Missions_WaitWishlistState("off", 4000)
        }
    }

    ; 5) Close card modal & return cleanly to Home
    closeDeadline := A_TickCount + 6000
    while (A_TickCount <= closeDeadline && Missions_WishlistHeartState() != "") {
        adbClick_wbb(141, 499)
        DelayH(500)
    }
    homeDeadline := A_TickCount + 15000
    while (A_TickCount <= homeDeadline) {
        if (FindOrLoseImage("Common_ShopButtonInMain", 0, 0, , true))
            break
        adbClick_wbb(35, 511)
        DelayH(700)
    }
    if (!FindOrLoseImage("Common_ShopButtonInMain", 0, 0, , true))
        GoToMain()

    LogInfo("Missions: auto-wishlist done | added=" . (added ? 1 : 0) . " removed=" . (removed ? 1 : 0))
    return added
}

Missions_MaybeDoAutoWishlist(helperClaims, advance, accountMeta := "") {
    global botConfig, session

    if (botConfig.get("deleteMethod") = "Create Bots (13P)" || session.get("autoWishlistDoneThisRun"))
        return false

    claimUiEvents := IsObject(advance) && IsObject(advance["claimUiEvents"]) ? advance["claimUiEvents"] : ""
    firstEvName := ""
    for evName, evObj in session.get("specialEventList") {
        if (!IsObject(evObj) || evObj.isExpiredSpecialEvent() || !evObj.autoWishlist)
            continue
        if (IsObject(claimUiEvents) && !claimUiEvents.HasKey(evName))
            continue
        if (Missions_HasActionableWishlist(evObj, helperClaims, botConfig, accountMeta)) {
            firstEvName := evName
            break
        }
    }
    if (firstEvName != "") {
        LogInfo("Missions: running auto-wishlist for '" . firstEvName . "'")
        ok := Missions_DoAutoWishlist()
        session.set("autoWishlistDoneThisRun", 1)
        return ok
    }
    return false
}

Missions_GetAccessoriesNeeded(specialEventObj, helperClaims, ByRef outNeedSleeves, ByRef outNeedPlaymat, botCfg := "", accountMeta := "", utcNow := "") {
    global botConfig
    outNeedSleeves := false
    outNeedPlaymat := false
    if (!IsObject(specialEventObj) || !IsObject(helperClaims) || !helperClaims.ok)
        return false
    if (!IsObject(botCfg))
        botCfg := botConfig
    method := IsObject(botCfg) ? botCfg.get("deleteMethod") : ""
    if (method = "Create Bots (13P)" || !specialEventObj.autoAccessories || !AccountMetadata_HasBT(accountMeta))
        return false

    if (!helperClaims.hasStatus) {
        outNeedSleeves := Missions_HasIncompleteKind(specialEventObj, helperClaims, "sleeves")
        outNeedPlaymat := Missions_HasIncompleteKind(specialEventObj, helperClaims, "playmat")
        return (outNeedSleeves || outNeedPlaymat)
    }

    actionable := Missions_GetActionableActiveIds(specialEventObj, helperClaims, botCfg, accountMeta, "", utcNow)
    slMap := specialEventObj.getMissionIdsByKind("sleeves")
    pmMap := specialEventObj.getMissionIdsByKind("playmat")
    for id, _ in slMap {
        if (actionable.HasKey(id)) {
            outNeedSleeves := true
            break
        }
    }
    for id, _ in pmMap {
        if (actionable.HasKey(id)) {
            outNeedPlaymat := true
            break
        }
    }
    return (outNeedSleeves || outNeedPlaymat)
}

Missions_MaybeDoAutoAccessories(helperClaims, advance, accountMeta := "") {
    global botConfig, session

    if (botConfig.get("deleteMethod") = "Create Bots (13P)" || session.get("autoAccessoriesDoneThisRun"))
        return false
    if (!AccountMetadata_HasBT(accountMeta))
        return false

    claimUiEvents := IsObject(advance) && IsObject(advance["claimUiEvents"]) ? advance["claimUiEvents"] : ""
    anySleeves := false
    anyPlaymat := false
    firstEvName := ""
    for evName, evObj in session.get("specialEventList") {
        if (!IsObject(evObj) || evObj.isExpiredSpecialEvent() || !evObj.autoAccessories)
            continue
        if (IsObject(claimUiEvents) && !claimUiEvents.HasKey(evName))
            continue
        if (Missions_GetAccessoriesNeeded(evObj, helperClaims, nSl, nPm, botConfig, accountMeta)) {
            anySleeves := (anySleeves || nSl)
            anyPlaymat := (anyPlaymat || nPm)
            if (firstEvName = "")
                firstEvName := evName
        }
    }
    if (anySleeves || anyPlaymat) {
        LogInfo("Missions: applying deck accessories for '" . firstEvName . "' (sleeves=" . (anySleeves ? 1 : 0) . ", playmat=" . (anyPlaymat ? 1 : 0) . ")")
        ok := BotBattleTutorial_ApplyDeckAccessories(anySleeves, anyPlaymat)
        session.set("autoAccessoriesDoneThisRun", 1)
        return ok
    }
    return false
}

Missions_GetActionableBattleIds(specialEventObj, helperClaims, botCfg, accountMeta := "", assumeBattleOn := false) {
    out := {}
    if (!IsObject(specialEventObj) || !IsObject(helperClaims) || !helperClaims.ok || !helperClaims.hasStatus)
        return out
    assumeKind := (assumeBattleOn || !IsObject(accountMeta)) ? "battle" : ""
    actionable := Missions_GetActionableActiveIds(specialEventObj, helperClaims, botCfg, accountMeta, assumeKind)
    playMap := specialEventObj.getMissionIdsByKind("battle_play")
    winMap := specialEventObj.getMissionIdsByKind("battle_win")
    rentalMap := specialEventObj.getMissionIdsByKind("battle_rental")
    rentalWinMap := specialEventObj.getMissionIdsByKind("battle_rental_win")
    ptsMap := specialEventObj.getMissionIdsByKind("battle_points")
    for id, _ in actionable {
        if (playMap.HasKey(id) || winMap.HasKey(id) || rentalMap.HasKey(id) || rentalWinMap.HasKey(id) || ptsMap.HasKey(id))
            out[id] := true
    }
    return out
}

Missions_GetBattleRemaining(specialEventObj, helperClaims, ByRef outPlays, ByRef outWins, botCfg := "", accountMeta := "", ByRef outForceRental := "", ByRef outPoints := "", ByRef outPointIds := "") {
    global botConfig
    outPlays := 0
    outWins := 0
    outForceRental := false
    outPoints := 0
    outPointIds := {}
    if (!IsObject(specialEventObj) || !IsObject(helperClaims) || !helperClaims.ok || !helperClaims.hasStatus)
        return false
    mGid := specialEventObj.getMasterGroupId()
    if (mGid = "" || !IsObject(helperClaims.incompleteByGroup) || !helperClaims.incompleteByGroup.HasKey(mGid))
        return false

    if (!IsObject(botCfg))
        botCfg := botConfig
    actionable := Missions_GetActionableBattleIds(specialEventObj, helperClaims, botCfg, accountMeta, false)

    playMap := specialEventObj.getMissionIdsByKind("battle_play")
    winMap := specialEventObj.getMissionIdsByKind("battle_win")
    rentalMap := specialEventObj.getMissionIdsByKind("battle_rental")
    rentalWinMap := specialEventObj.getMissionIdsByKind("battle_rental_win")
    ptsMap := specialEventObj.getMissionIdsByKind("battle_points")
    progById := IsObject(helperClaims.progressById) ? helperClaims.progressById : {}
    fbPlays := specialEventObj.getBattlePlayMaxCount()
    fbWins := specialEventObj.getBattleWinMaxCount()
    fbRental := specialEventObj.getBattleRentalMaxCount()
    fbRentalWin := specialEventObj.getBattleRentalWinMaxCount()
    fbPoints := specialEventObj.getBattlePointsMaxCount()

    for _, incId in helperClaims.incompleteByGroup[mGid] {
        if (!actionable.HasKey(incId))
            continue
        if (playMap.HasKey(incId) || rentalMap.HasKey(incId)) {
            left := playMap.HasKey(incId) ? fbPlays : fbRental
            if (progById.HasKey(incId)) {
                left := (progById[incId].target + 0) - (progById[incId].current + 0)
                if (left < 0)
                    left := 0
            } else if (left < 1) {
                left := 1
            }
            if (left > outPlays)
                outPlays := left
            if (rentalMap.HasKey(incId) && left > 0)
                outForceRental := true
        } else if (winMap.HasKey(incId) || rentalWinMap.HasKey(incId)) {
            left := winMap.HasKey(incId) ? fbWins : fbRentalWin
            if (progById.HasKey(incId)) {
                left := (progById[incId].target + 0) - (progById[incId].current + 0)
                if (left < 0)
                    left := 0
            } else if (left < 1) {
                left := 1
            }
            if (left > outWins)
                outWins := left
            if (rentalWinMap.HasKey(incId) && left > 0)
                outForceRental := true
        } else if (ptsMap.HasKey(incId)) {
            left := fbPoints
            if (progById.HasKey(incId)) {
                left := (progById[incId].target + 0) - (progById[incId].current + 0)
                if (left < 0)
                    left := 0
            } else if (left < 1) {
                left := 1
            }
            if (left > 0) {
                outPointIds[incId] := true
                if (left > outPoints)
                    outPoints := left
            }
        }
    }
    return (outPlays > 0 || outWins > 0 || outPoints > 0)
}

Missions_MaybeDoAutoBattle(helperClaims, advance, accountMeta) {
    global botConfig, session

    if (botConfig.get("deleteMethod") = "Create Bots (13P)" || session.get("autoBattleDoneThisRun"))
        return false
    if (!AccountMetadata_HasBT(accountMeta))
        return false

    claimUiEvents := IsObject(advance) && IsObject(advance["claimUiEvents"]) ? advance["claimUiEvents"] : ""
    maxPlays := 0
    maxWins := 0
    anyForceRental := false
    maxPoints := 0
    allPointIds := {}
    firstEvName := ""
    sessionCap := 0
    anyLast24h := false
    for evName, evObj in session.get("specialEventList") {
        if (!IsObject(evObj) || evObj.isExpiredSpecialEvent() || !evObj.autoBattle)
            continue
        if (IsObject(claimUiEvents) && !claimUiEvents.HasKey(evName))
            continue
        if (Missions_GetBattleRemaining(evObj, helperClaims, evPlays, evWins, botConfig, accountMeta, evRental, evPts, evPtIds)) {
            if (evPlays > maxPlays)
                maxPlays := evPlays
            if (evWins > maxWins)
                maxWins := evWins
            if (evRental)
                anyForceRental := true
            if (evPts > maxPoints)
                maxPoints := evPts
            if (IsObject(evPtIds)) {
                for ptId, _ in evPtIds
                    allPointIds[ptId] := true
            }
            if (evObj.isInLast24Hours()) {
                anyLast24h := true
            } else {
                evCap := evObj.autoBattleMaxPerRun + 0
                if (evCap > 0 && (sessionCap = 0 || evCap < sessionCap))
                    sessionCap := evCap
            }
            if (firstEvName = "")
                firstEvName := evName
        }
    }
    if (maxPlays > 0 || maxWins > 0 || maxPoints > 0) {
        effectiveCap := anyLast24h ? 0 : sessionCap
        capLog := (effectiveCap > 0) ? (", cap=" . effectiveCap) : ((sessionCap > 0 && anyLast24h) ? ", cap=bypassed(last24h)" : "")
        LogInfo("Missions: auto Step-Up #1 battles for '" . firstEvName . "' (needPlays=" . maxPlays . ", needWins=" . maxWins . (anyForceRental ? ", rental=1" : "") . (maxPoints > 0 ? ", needPts=" . maxPoints : "") . capLog . ")")
        BotBattleTutorial_RunStepUpBattles(maxPlays, maxWins, anyForceRental, allPointIds, maxPoints, effectiveCap)
        session.set("autoBattleDoneThisRun", 1)
        return true
    }
    return false
}

Missions_ExpandEffectiveClaimItems(specialEventObj, claimableIds, helperClaims) {
    if (!IsObject(claimableIds))
        return claimableIds
    mGid := IsObject(specialEventObj) ? specialEventObj.getMasterGroupId() : ""
    if (mGid = "" || !IsObject(helperClaims) || !helperClaims.ok
        || !IsObject(helperClaims.stepsByGroup) || !helperClaims.stepsByGroup.HasKey(mGid))
        return claimableIds
    stepIdSet := {}
    for _, st in helperClaims.stepsByGroup[mGid] {
        if (st.id != "")
            stepIdSet[st.id] := true
    }
    nonStepClaimables := 0
    seenItems := {}
    effList := []
    for _, cid in claimableIds {
        if (cid != "") {
            effList.Push(cid)
            seenItems[cid] := true
            if (SubStr(cid, 1, 9) != "MI_GR_RS_" && !stepIdSet.HasKey(cid))
                nonStepClaimables++
        }
    }
    if (nonStepClaimables > 0) {
        for _, st in helperClaims.stepsByGroup[mGid] {
            if (st.id != "" && !seenItems.HasKey(st.id) && (st.cleared + 0) < (st.needed + 0) && ((st.cleared + 0) + nonStepClaimables) >= (st.needed + 0)) {
                effList.Push(st.id)
                seenItems[st.id] := true
            }
        }
    }
    return effList
}

Missions_HasValuableOrNoValuables(specialEventObj, claimableIds, helperClaims := "") {
    valMap := specialEventObj.getValuableMissionIds()
    valCount := 0
    for _, _ in valMap {
        valCount++
        break
    }
    if (valCount = 0)
        return true
    effectiveIds := Missions_ExpandEffectiveClaimItems(specialEventObj, claimableIds, helperClaims)
    for _, cid in effectiveIds {
        if (valMap.HasKey(cid))
            return true
    }
    return false
}

Missions_ShouldClaimByPolicy(specialEventObj, claimableIds, groupSt, helperClaims, ByRef deferReason, accountMeta := "") {
    global botConfig
    deferReason := ""
    cCnt := IsObject(claimableIds) ? claimableIds.Length() : 0
    if (cCnt = 0) {
        deferReason := "0 claimable"
        return false
    }

    policy := SpecialEvent_NormalizeClaimPolicy(specialEventObj.claimPolicy)
    if (policy = "any")
        return true

    valReady := Missions_HasValuableOrNoValuables(specialEventObj, claimableIds, helperClaims)
    if (policy = "valuable") {
        if (valReady)
            return true
        deferReason := "no Pack/Hourglass/Shinedust claimable yet (" . cCnt . " other ready)"
        return false
    }

    if (policy = "all_ready") {
        rem := Missions_CountCompletableIncomplete(specialEventObj, helperClaims, botConfig, accountMeta)
        if (rem = 0)
            return true
        if (!specialEventObj.isPermanentEvent() && specialEventObj.isInLast24Hours() && valReady)
            return true
        if (rem > 0) {
            deferReason := "waiting for completable missions (" . rem . " left, " . cCnt . " ready)"
            return false
        }
        if (IsObject(groupSt)) {
            if (groupSt.incomplete = 0)
                return true
            deferReason := "waiting for all missions (" . groupSt.incomplete . " incomplete, " . cCnt . " ready)"
            return false
        }
        return true
    }

    return true
}

Missions_IsDailyMasterGroupId(gid) {
    return (RegExMatch(gid, "i)_[A-Z]*DAILY_") > 0)
}

Missions_ApplyHelperClaimsFilter(helperClaims, ByRef claimDaily, doSpecial, ByRef specialDone, eventResult, ByRef dailyMasterGid, ByRef dailyClaimItems, accountMeta := "") {
    global session

    if (claimDaily) {
        cat := SpecialEvent_LoadMissionsLocaleCatalog()
        if (IsObject(cat) && IsObject(cat.byId) && cat.byId.HasKey("MISSION_DESC_GROUP_0017"))
            dailyMasterGid := cat.byId["MISSION_DESC_GROUP_0017"].masterGroupId
        hasDailyClaimable := (dailyMasterGid != "" && helperClaims.byGroup.HasKey(dailyMasterGid))
        if (hasDailyClaimable) {
            dailyClaimItems := helperClaims.byGroup[dailyMasterGid]
        } else {
            for gKey, gItems in helperClaims.byGroup {
                if (Missions_IsDailyMasterGroupId(gKey)) {
                    dailyMasterGid := gKey
                    dailyClaimItems := gItems
                    hasDailyClaimable := true
                    break
                }
            }
        }
        if (!hasDailyClaimable) {
            LogInfo("Missions: helper reports 0 claimable Daily missions, skipping Daily tab")
            claimDaily := false
        }
    }

    if (doSpecial && !specialDone) {
        for specialEventName, specialEventObj in session.get("specialEventList") {
            if (eventResult.HasKey(specialEventName) && eventResult[specialEventName])
                continue
            mGid := specialEventObj.getMasterGroupId()
            if (mGid != "") {
                claimableIds := helperClaims.byGroup.HasKey(mGid) ? helperClaims.byGroup[mGid] : []
                groupSt := (helperClaims.hasStatus && helperClaims.groupStatus.HasKey(mGid)) ? helperClaims.groupStatus[mGid] : ""
                if (!Missions_ShouldClaimByPolicy(specialEventObj, claimableIds, groupSt, helperClaims, deferReason, accountMeta)) {
                    LogInfo("Missions: skipping '" . specialEventName . "' (" . mGid . ") - " . deferReason)
                    eventResult[specialEventName] := true
                }
            }
        }
        if (isAllEventGotReward(eventResult))
            specialDone := true
    }
}

;-------------------------------------------------------------------------------
; NavigateToMissions - Navigate from Main to the Missions page and leave whichever
; tab the game opens on active (List tab is activated lazily when needed).
; Returns true if the missions page was reached, false on timeout.
;-------------------------------------------------------------------------------
; Dismisses the one-time mission-completed / Welcome Back pre-claim modal
; ("Congratulations! You've completed a mission...").
; Tries 137,389 (Welcome Back OK), then 137,378 and 137,365 (shorter 2-line
; modal OK / MuMu v4 bias) if still visible.
; Returns 1 if detected and dismissed, -1 if still visible after retries, 0 if not present.
Missions_DismissPreClaimPopup(logContext := "Missions") {
    if (!FindOrLoseImage("Mission_WelcomeBackPreClaim", 0, 0, , true))
        return 0
    LogInfo(logContext . ": dismissing WelcomeBackPreClaim", "ADB.txt")
    CreateStatusMessage("Mission popup`nDismissing PreClaim...",,,, false)
    for _, clickY in [389, 378, 365] {
        adbClick_wbb(137, clickY)
        Delay(0.7)
        if (!FindOrLoseImage("Mission_WelcomeBackPreClaim", 0, 0, , true))
            return 1
    }
    LogWarn(logContext . ": WelcomeBackPreClaim still visible after OK retries (389/378/365)", "ADB.txt")
    return -1
}

NavigateToMissions() {
    global session

    session.set("failSafe", A_TickCount)
    failSafeTime := 0
    Loop {
        adbClick(261, 478)
        Delay(1)
        if (Missions_DismissPreClaimPopup("NavigateToMissions") = 1)
            break
        if (FindOrLoseImage("Mission_ActivatedBeginnerMissionTabButton", 0, failSafeTime)
            || FindOrLoseImage("Mission_ActivatedListTabButton", 0, failSafeTime)
            || FindOrLoseImage("Mission_GoToDexButtonIcon", 0, failSafeTime)
            || FindOrLoseImage("Mission_DailyMissionImage", 0, failSafeTime))
            break
        if (FindOrLoseImage("MissionDeck", 0, failSafeTime)) {
            HandleMissionDeckFailsafe()
            return false
        }
        failSafeTime := (A_TickCount - session.get("failSafe")) // 1000
        if (failSafeTime > 60) {
            restartGameInstance("Stuck navigating to Missions")
            return false
        }
        CreateStatusMessage("Moving to Missions...(" . failSafeTime . "/60 seconds)")
    }

    return true
}

; After claiming an Elite Deck event or opening Gift packs: register the cards
; with the Helper (no Discord notification), then restart the game so their
; in-game registration is instant, and go back to Main so the run resumes.
; helperResult may already contain the parsed Helper result; if not, we try to
; recover it with a pre/post restart diff.
FinishEliteDeckClaim(helperResult := false, contextName := "Elite Deck", failedPrefix := "elitedeck") {
    return ; todo
    global session

    CreateStatusMessage("Registering " . contextName . " cards...",,,, false)

    ; Restart the game first: the cards are only reliably written to
    ; MissionUserPrefs after the app boots back up and syncs with the server.
    ; The pre-claim snapshot was already saved by InitPackOpening(true).
    TerminateHelper()
    CreateStatusMessage("Restarting game to speed up " . contextName . " registration...",,,, false)
    closePTCGPApp()
    Sleep, 100
    startPTCGPApp()

    ; Treat the restart as a boot gate: reuse the same sequence used when
    ; loading an injected account (SpeedMod menu), then run the normal
    ; startPreProcess so the game reaches the expected main screen.
    waitForAppBootScreen()
    Delay(1)
    ; Elite Deck restart must always land at Home, regardless of bot mode.
    startPreProcess("Inject Rewards")

    ; After the restart, give the game time to sync the cards into
    ; MissionUserPrefs before capturing the post-restart snapshot.
    Sleep, 3000

    ; Use the Helper result captured during the claim if it is already parseable.
    ; Otherwise fall back to a pre/post restart diff of MissionUserPrefs.
    result := helperResult
    if (!result) {
        SavePackOpeningMissionUserPrefsSnapshot("post")
        result := RecoverPack()
    }
    if (result) {
        LogToCardDatabase(result)
        AddShinedustToDatabase(result.shinedust)
        LogInfo("Instance: " . session.get("scriptName") . " | " . contextName . " cards stored to card database")
    } else {
        ; Save diagnostics (no Discord spam) so we can inspect why the diff failed.
        failedDir := getScriptBaseFolder() . "\Logs\failed"
        uniquePrefix := A_Now . "_" . session.get("scriptName") . "_" . failedPrefix
        PullPackOpeningMissionUserPrefsSnapshot("pre", failedDir, uniquePrefix)
        PullPackOpeningMissionUserPrefsSnapshot("post", failedDir, uniquePrefix)
        PullPackOpeningResultLog(failedDir, uniquePrefix)
        LogWarn("Instance: " . session.get("scriptName") . " | " . contextName . " card recognition failed; diagnostics saved to Logs\failed with prefix " . uniquePrefix)
    }
    GoToMain()
}

ClaimDailyOnCurrentTab(claimItems := "", masterGroupId := "") {
    global session

    session.set("lastMissionClaimsRecheck", "")
    if (IsObject(claimItems))
        LogInfo("Missions: claiming Daily | items=" . claimItems.Length())

    session.set("failSafe", A_TickCount)
    failSafeTime := 0
    Loop {
        if (Missions_DismissPreClaimPopup("ClaimDaily") = 1) {
            session.set("failSafe", A_TickCount)
            continue
        }
        Delay(A_Index = 1 ? 0.3 : 1.0)
        adbClick(174, 427)
        Delay(0.5)
        adbClick(174, 427)
        Delay(0.6)
        if (FindOrLoseImage("Mission_CompleteGotAllClaims", 0, 0))
            break
        if (IsObject(claimItems) && masterGroupId != "" && A_Index >= 3 && Mod(A_Index, 2) = 1) {
            recheck := GetPtcgpbMissionClaims(1)
            if (IsObject(recheck) && recheck.ok && !recheck.byGroup.HasKey(masterGroupId)) {
                session.set("lastMissionClaimsRecheck", {tick: A_TickCount, data: recheck})
                LogInfo("Missions: helper confirms Daily fully claimed")
                break
            }
        }
        failSafeTime := (A_TickCount - session.get("failSafe")) // 1000
        if (failSafeTime > 20)
            break
    }
}

Missions_HandleDailyAutoSwitch(specialEventName, specialEventObj, eventResult, claimItems, masterGroupId) {
    global session
    if (!specialEventObj.isEliteDeck && IsObject(claimItems) && masterGroupId != "") {
        recheck := GetPtcgpbMissionClaims(1)
        if (IsObject(recheck) && recheck.ok) {
            if (recheck.byGroup.HasKey(masterGroupId)) {
                LogWarn("Missions: switched to Daily Missions while '" . specialEventName . "' still has claimables in RAM, retrying via List")
                return false
            }
            session.set("lastMissionClaimsRecheck", {tick: A_TickCount, data: recheck})
        }
    }
    LogInfo("Missions: special event '" . specialEventName . "' auto-switched to Daily Missions, done")
    eventResult[specialEventName] := true
    return true
}

ClaimSpecialEventOnCurrentTab(specialEventName, specialEventObj, eventResult, matchMode := "needle", expectedHeader := "", locale := "", claimItems := "", masterGroupId := "") {
    global session

    session.set("lastMissionClaimsRecheck", "")
    if (IsObject(claimItems)) {
        normalCount := 0, groupCount := 0
        for _, itemId in claimItems {
            if (SubStr(itemId, 1, 9) = "MI_GR_RS_")
                groupCount++
            else
                normalCount++
        }
        LogInfo("Missions: claiming '" . specialEventName . "' | items=" . claimItems.Length() . " (missions=" . normalCount . ", milestones=" . groupCount . ")")
    }

    session.set("failSafe", A_TickCount)
    failSafeTime := 0
    changedWindow := 0
    dexSwipeHits := 0
    Loop {
        if (Missions_DismissPreClaimPopup("ClaimSpecial:" . specialEventName) = 1) {
            session.set("failSafe", A_TickCount)
            changedWindow := 0
            continue
        }
        if (A_Index >= 2 && matchMode != "needle" && FindOrLoseImage("Mission_ActivatedListTabButton", 0, 0, , true)) {
            SkipCardReveal()
            eventResult[specialEventName] := true
            return true
        }
        if (A_Index >= 2 && FindOrLoseImage("Mission_DailyMissionImage", 0, 0, , true))
            return Missions_HandleDailyAutoSwitch(specialEventName, specialEventObj, eventResult, claimItems, masterGroupId)
        adbClick_wbb(175, 422)
        Delay(0.8)
        if (!FindOrLoseImage("Mission_ActivatedListTabButton", 0, 0, , true) && !FindOrLoseImage("Mission_ActivatedBeginnerMissionTabButton", 0, 0, , true)) {
            adbClick_wbb(138, 451)
            Delay(0.6)
        }

        if (DismissCardDexSwipeRegister(dexSwipeHits))
            continue
        if (FindOrLoseImage("Mission_SkipEventReveal", 0, 0, , true) || FindOrLoseImage("Pack_SkipButtonAfterOpenPack", 0, 0, , true) || FindOrLoseImage("Pack_SkipButtonAfterOpenPack2", 0, 0, , true) || FindOrLoseImage("Pack_AnimationToReadyOpenPack", 0, 0, , true)) {
            adbClick_wbb(247, 500)
            Delay(1)
            continue
        }
        if (FindOrLoseImage("Pack_NextButtonAfterOpenPack", 0, 0, , true) || FindOrLoseImage("Next2", 0, 0, , true) || FindOrLoseImage("NextPromo", 0, 0, , true)) {
            adbInputEvent("111") ; ESC closes Card Dex registration screen
            Delay(1)
            continue
        }

        if (specialEventObj.isEliteDeck && HelperHasCardResult()) {
            eventResult[specialEventName] := true
            return true
        }
        if (FindOrLoseImage("Mission_CompleteGotAllClaims", 0, failSafeTime, , true)) {
            visMap := session.get("visuallyClearedEventsThisRun")
            if (IsObject(visMap))
                visMap[specialEventName] := true
            SkipCardReveal()
            eventResult[specialEventName] := true
            return true
        }
        if (!FindOrLoseImage("Mission_ActivatedListTabButton", 0, 0, , true) && !FindOrLoseImage("Mission_ActivatedBeginnerMissionTabButton", 0, 0, , true)) {
            SkipCardReveal()
            if (FindOrLoseImage("Mission_CompleteGotAllClaims", 0, failSafeTime, , true)) {
                visMap := session.get("visuallyClearedEventsThisRun")
                if (IsObject(visMap))
                    visMap[specialEventName] := true
                SkipCardReveal()
                eventResult[specialEventName] := true
                return true
            }
        }
        if (FindOrLoseImage("Mission_DailyMissionImage", 0, 0, , true))
            return Missions_HandleDailyAutoSwitch(specialEventName, specialEventObj, eventResult, claimItems, masterGroupId)
        if (!specialEventObj.isEliteDeck && IsObject(claimItems) && masterGroupId != "" && A_Index >= 2 && Mod(A_Index, 2) = 0) {
            if (FindOrLoseImage("Mission_ActivatedListTabButton", 0, 0, , true) || FindOrLoseImage("Mission_ActivatedBeginnerMissionTabButton", 0, 0, , true)) {
                recheck := GetPtcgpbMissionClaims(1)
                if (IsObject(recheck) && recheck.ok && !recheck.byGroup.HasKey(masterGroupId)) {
                    session.set("lastMissionClaimsRecheck", {tick: A_TickCount, data: recheck})
                    LogInfo("Missions: helper confirms 0 claimable left for '" . specialEventName . "', done")
                    SkipCardReveal()
                    eventResult[specialEventName] := true
                    return true
                }
            }
        }

        checkedTab := false
        stillOnTab := true
        if (matchMode = "needle") {
            checkedTab := true
            stillOnTab := (specialEventObj.isExistNeedleInScreen(session.get("winTitle")) = 2)
        } else {
            if (FindOrLoseImage("Mission_ActivatedListTabButton", 0, 0)) {
                checkedTab := true
                stillOnTab := false
            } else if (Mod(A_Index, 2) = 0 || changedWindow > 0) {
                checkedTab := true
                stillOnTab := Missions_CheckCurrentHeader(expectedHeader, locale)
            }
        }

        if (checkedTab) {
            if (stillOnTab)
                changedWindow := 0
            else
                changedWindow += 1
        }

        if (changedWindow > 3) {
            SkipCardReveal()
            eventResult[specialEventName] := true
            return true
        }

        failSafeTime := (A_TickCount - session.get("failSafe")) // 1000
        CreateStatusMessage("Get reward event: " . specialEventName . "`n(" . failSafeTime . "/45 seconds)")
        if (failSafeTime > 45) {
            if (!specialEventObj.isEliteDeck)
                eventResult[specialEventName] := true
            return false
        }
    }
}

ClaimVisibleEventRewards(eventResult) {
    global session

    claimUiEvents := session.get("specialMissionClaimUiEvents")
    hasClaimFilter := IsObject(claimUiEvents)
    if (hasClaimFilter) {
        filterCount := 0
        for k, v in claimUiEvents
            filterCount++
        if (filterCount < 1)
            hasClaimFilter := false
    }

    for specialEventName, specialEventObj in session.get("specialEventList") {
        if (eventResult.HasKey(specialEventName) && eventResult[specialEventName])
            continue
        if (specialEventObj.isExpiredSpecialEvent()) {
            eventResult[specialEventName] := true
            continue
        }
        ; Only attempt claim UI for events advanced onto a ClaimDay this run.
        if (hasClaimFilter && !claimUiEvents.HasKey(specialEventName)) {
            eventResult[specialEventName] := true
            continue
        }
        if (!specialEventObj.hasImageNeedles)
            continue

        if (specialEventObj.isExistNeedleInScreen(session.get("winTitle")) = 2) {
            ClaimSpecialEventOnCurrentTab(specialEventName, specialEventObj, eventResult, "needle")
            return specialEventName
        }
    }

    return false
}

Missions_LocaleForLang(lang) {
    static ocrMap := {en_US: "en", it_IT: "it", de_DE: "de", fr_FR: "fr", es_ES: "es", pt_BR: "pt", ja_JP: "ja", ko_KR: "ko", zh_TW: "zh-Hant-TW"}
    loc := SpecialEvent_MapLangToLocale(lang)
    if (loc = "" || !ocrMap.HasKey(loc))
        return ""
    return {file: loc, ocr: ocrMap[loc]}
}

Missions_GetAccountLocale() {
    global session, botConfig
    lang := Trim(session.get("language"))
    if (lang = "") {
        accountMeta := AccountMetadata_Get(session.get("scriptName"), session.get("accountFileName"), session.get("loadedAccount"))
        if (IsObject(accountMeta))
            lang := Trim(accountMeta["language"])
    }
    if (lang = "" && IsObject(botConfig))
        lang := Trim(botConfig.get("clientLanguage"))
    loc := Missions_LocaleForLang(lang)
    if (!IsObject(loc))
        loc := {file: "en_US", ocr: "en"}
    return loc
}

Missions_OcrFold(s) {
    return SpecialEvent_FoldLatinDiacritics(s)
}

Missions_OcrUpper(s) {
    out := ""
    Loop, % StrLen(s) {
        c := SubStr(s, A_Index, 1)
        o := Ord(c)
        out .= (o >= 97 and o <= 122) ? Chr(o - 32) : c
    }
    return out
}

Missions_OcrNorm(s) {
    return RegExReplace(Missions_OcrUpper(Missions_OcrFold(s)), "[^\p{L}\p{N}]", "")
}

Missions_HasAnyAutoWonderPickEvent(accountMeta := "") {
    global session
    evList := IsObject(session) ? session.get("specialEventList") : ""
    if (!IsObject(evList))
        return false
    nowUtc := A_NowUTC
    seMap := (IsObject(accountMeta) && IsObject(accountMeta["specialEvents"])) ? accountMeta["specialEvents"] : ""
    for evName, evObj in evList {
        if (!IsObject(evObj) || !evObj.autoWonderPick || evObj.isExpiredSpecialEvent())
            continue
        if (IsObject(seMap) && seMap.HasKey(evName) && IsObject(seMap[evName])) {
            prog := seMap[evName]
            unlocked := AccountMetadata_IsBlockedByUnlocked(prog["blockedBy"], evObj, "", accountMeta)
            if (prog["done"] && !unlocked)
                continue
            if (!unlocked) {
                if (prog["nextCheckAt"] != "" && nowUtc < prog["nextCheckAt"])
                    continue
                if (prog["nextCheckAt"] = "" && !evObj.isModernHelperEvent() && prog["lastClaimAt"] != "" && SpecialEvent_IsSameGameDay(prog["lastClaimAt"], "", evObj.expiryTime))
                    continue
            }
        }
        return true
    }
    return false
}

Missions_ExtractDigits(s) {
    out := []
    pos := 1
    while (p := RegExMatch(s, "\d+", m, pos)) {
        out.Push(m)
        pos := p + StrLen(m)
    }
    return out
}

Missions_TitleMatch(ocrText, expectedTitle, allowPrefix := true) {
    no := Missions_OcrNorm(ocrText)
    ne := Missions_OcrNorm(expectedTitle)
    if (no = "" || ne = "")
        return false

    digitsO := Missions_ExtractDigits(no)
    digitsE := Missions_ExtractDigits(ne)
    if (!allowPrefix) {
        jO := "", jE := ""
        for _, d in digitsO
            jO .= (jO != "" ? "|" : "") . d
        for _, d in digitsE
            jE .= (jE != "" ? "|" : "") . d
        droppedLeadingDigit := false
        if (digitsE.Length() >= 1 && digitsO.Length() = digitsE.Length() - 1 && RegExMatch(ne, "^" . digitsE[1])) {
            tailMatch := true
            Loop, % digitsO.Length() {
                if (digitsO[A_Index] != digitsE[A_Index + 1]) {
                    tailMatch := false
                    break
                }
            }
            droppedLeadingDigit := tailMatch
        }
        if (jO != jE && !droppedLeadingDigit)
            return false
    } else {
        hasEndO := RegExMatch(no, "(\d+)$", numO)
        hasEndE := RegExMatch(ne, "(\d+)$", numE)
        if (hasEndO && hasEndE && numO1 != numE1)
            return false
        if (digitsO.Length() > 0) {
            setE := {}
            for _, d in digitsE
                setE[d] := true
            for _, d in digitsO {
                if (!setE.HasKey(d))
                    return false
            }
        }
    }

    isCjk := RegExMatch(ne, "[\x{3040}-\x{30FF}\x{4E00}-\x{9FFF}\x{AC00}-\x{D7AF}]") ? true : false
    minLen := isCjk ? 2 : 4
    if (StrLen(no) < minLen && no != ne)
        return false

    if (no = ne || SimilarityScore(no, ne) >= 0.78)
        return true

    lenO := StrLen(no), lenE := StrLen(ne)
    if (allowPrefix && lenO >= minLen) {
        pref := SubStr(ne, 1, Min(lenE, lenO))
        if (SimilarityScore(no, pref) >= 0.78)
            return true
        if (lenO >= (isCjk ? 4 : 10) && InStr(ne, no))
            return true
    }

    ; Handle dropped leading digit/symbol icons (e.g. "1 ★★ " at start of title)
    maxShift := Min(3, lenE - minLen)
    Loop, % maxShift {
        s := 1 + A_Index
        tail := SubStr(ne, s)
        if (allowPrefix) {
            if (lenO >= (isCjk ? 3 : 6) && SimilarityScore(no, SubStr(tail, 1, Min(StrLen(tail), lenO))) >= 0.78)
                return true
        } else {
            if (lenO >= (isCjk ? 3 : 6) && SimilarityScore(no, tail) >= 0.80)
                return true
        }
    }
    return false
}

Missions_GroupListTiles(words) {
    if (!IsObject(words))
        return []

    cols := [[], []]
    for _, w in words {
        if (w.y < 165 || (w.y + w.h) > 780)
            continue
        t := Trim(w.text)
        if (t = "" || StrLen(t) < 2)
            continue
        ; Skip centered section banners ("Recommended Missions", "Limited Time", "Regular")
        ; which straddle the center gutter [262..282] between left and right tile columns.
        if (w.x < 282 && (w.x + w.w) > 262)
            continue
        ; Skip timer pills and completion counters/badges inside tiles.
        if (RegExMatch(t, "i)^[^\p{L}0-9]*((left|remaining|あと|残り|剩餘)\s*)?(\d+\s*((days?|hrs?|mins?|secs?|hours?|minutes?|giorn[io]|ore|ora|tag[en]*|std|min|jours?|heures?|d[ií]as?|horas?|d|h|m)\b|(日|時間|分|秒|天|小時|分鐘|일|시간|초))[\s\.\-\x{2022}:]*)+(\s*(left|remaining|rimast[ioae]|restant[ie]s?|verbleibend|[uü]brig|남음|剩餘)[^\p{L}0-9]*)?$"))
            continue
        if (RegExMatch(t, "^\W*\d+\s*/\s*\d+$"))
            continue
        if (RegExMatch(t, "^\d{1,2}$"))
            continue
        if (RegExMatch(t, "i)^clear!?$"))
            continue
        t := Trim(RegExReplace(t, "(\.{2,}|\x{2026}|\.[0oO])$", ""))
        if (t = "" || StrLen(t) < 2)
            continue

        wordObj := {text: t, x: w.x, y: w.y, w: w.w, h: w.h}
        if (w.x + w.w <= 268)
            cols[1].Push(wordObj)
        else if (w.x >= 274)
            cols[2].Push(wordObj)
    }

    tiles := []
    for colIdx, colWords in cols {
        if (colWords.Length() = 0)
            continue
        keys := "", lookup := {}
        for i, w in colWords {
            keys .= Format("{:04d}|{:04d}|{}", Max(0, Round(w.y)), Max(0, Round(w.x)), i) . "`n"
            lookup[i] := w
        }
        Sort, keys
        ordered := []
        Loop, Parse, keys, `n, `r
        {
            if (p := InStr(A_LoopField, "|", , InStr(A_LoopField, "|") + 1)) {
                idx := SubStr(A_LoopField, p + 1) + 0
                ordered.Push(lookup[idx])
            }
        }

        curText := "", curTop := 0, prevBottom := -999
        for _, w in ordered {
            if (curText = "") {
                curText := w.text, curTop := w.y, prevBottom := w.y + w.h
            } else if ((w.y - prevBottom) <= 14) {
                curText .= " " . w.text
                if ((w.y + w.h) > prevBottom)
                    prevBottom := w.y + w.h
            } else {
                tapX := (colIdx = 1) ? 140 : 398
                tapY := Min(755, Max(185, Round(curTop + 50)))
                tiles.Push({text: curText, tapX: tapX, tapY: tapY, col: colIdx, y: curTop})
                curText := w.text, curTop := w.y, prevBottom := w.y + w.h
            }
        }
        if (curText != "") {
            tapX := (colIdx = 1) ? 140 : 398
            tapY := Min(755, Max(185, Round(curTop + 50)))
            tiles.Push({text: curText, tapX: tapX, tapY: tapY, col: colIdx, y: curTop})
        }
    }
    return tiles
}

Missions_GetDailyTitles(locale) {
    dailyTitles := SpecialEvent_DefaultDailyTitles()
    cat := SpecialEvent_LoadMissionsLocaleCatalog()
    if (IsObject(cat) && IsObject(cat.byId) && cat.byId.HasKey("MISSION_DESC_GROUP_0017"))
        grp017 := cat.byId["MISSION_DESC_GROUP_0017"]
    else
        grp017 := ""
    dHeader := (IsObject(grp017) && grp017.titles.HasKey(locale.file)) ? grp017.titles[locale.file] : (dailyTitles.HasKey(locale.file) ? dailyTitles[locale.file] : "Daily Missions")
    dIndex := (IsObject(grp017) && grp017.indexTitles.HasKey(locale.file)) ? grp017.indexTitles[locale.file] : dHeader
    return {header: dHeader, index: dIndex}
}

Missions_ClaimOpenedSpecialEvent(specialEventName, specialEventObj, eventResult, evHeader, locale, helperClaims, eliteDeckClaim, claimedEventsThisRun, claimedGiftEventsThisRun, ByRef specialDone, ByRef eliteDeckRestart) {
    global session

    mGid := specialEventObj.getMasterGroupId()
    evClaimItems := (IsObject(helperClaims) && helperClaims.ok && mGid != "" && helperClaims.byGroup.HasKey(mGid)) ? helperClaims.byGroup[mGid] : ""
    effectiveClaimItems := Missions_ExpandEffectiveClaimItems(specialEventObj, evClaimItems, helperClaims)

    resultOk := false
    if (eliteDeckClaim && specialEventObj.isEliteDeck) {
        session.set("failSafe", A_TickCount)
        parkTime := 0
        parked := false
        Loop {
            if (ClaimSpecialEventOnCurrentTab(specialEventName, specialEventObj, eventResult, "ocr", evHeader, locale, evClaimItems, mGid)) {
                parked := true
                resultOk := true
                Missions_RecordClaimedEvent(specialEventName, specialEventObj, claimedEventsThisRun, claimedGiftEventsThisRun, effectiveClaimItems, true)
                if (HelperHasCardResult()) {
                    eliteDeckRestart := true
                    specialDone := true
                }
                break
            }
            Delay(1)
            parkTime := (A_TickCount - session.get("failSafe")) // 1000
            CreateStatusMessage("Parking on Elite Deck claim page...`n(" . parkTime . "/45 seconds)")
            if (parkTime > 45)
                break
        }
    } else if (ClaimSpecialEventOnCurrentTab(specialEventName, specialEventObj, eventResult, "ocr", evHeader, locale, evClaimItems, mGid)) {
        resultOk := true
        Missions_RecordClaimedEvent(specialEventName, specialEventObj, claimedEventsThisRun, claimedGiftEventsThisRun, effectiveClaimItems, true)
    }

    if (isAllEventGotReward(eventResult))
        specialDone := true
    return resultOk
}

Missions_EnsureListTab() {
    global session

    if (FindOrLoseImage("Mission_ActivatedListTabButton", 0, 0))
        return true

    startTick := A_TickCount
    Loop {
        elapsed := (A_TickCount - startTick) // 1000
        if (elapsed >= 20) {
            LogWarn("Missions_EnsureListTab: timed out waiting for ListActivated")
            return false
        }
        if (Missions_DismissPreClaimPopup("Missions_EnsureListTab") != 0)
            continue
        if (Missions_HasRevealOverlayBtn()) {
            SkipCardReveal()
            continue
        }
        if (FindOrLoseImage("Mission_ActivatedListTabButton", 0, 0)) {
            confirmedStart := A_TickCount
            Loop {
                if (!FindOrLoseImage("Mission_ActivatedListTabButton", 0, 0)) {
                    confirmedStart := 0
                    break
                }
                if (A_TickCount - confirmedStart >= 300)
                    return true
                Delay(0.3)
            }
        }
        adbClick_wbb(31, 495)
        Delay(1.5)
        elapsed := (A_TickCount - startTick) // 1000
        CreateStatusMessage("Activating List tab...(" . elapsed . "/20 seconds)")
    }
}

Missions_WaitForLandedTab(locale, ocrAvailable, checkDailyNeedle, hasOcrTargets) {
    global botConfig

    cfgDelay := (IsObject(botConfig) && (botConfig.get("Delay") + 0) > 0) ? (botConfig.get("Delay") + 0) : 150
    listStableMs := Max(1200, cfgDelay * 8)
    maxWaitMs := Max(20000, cfgDelay * 120)
    startTick := A_TickCount
    listSeenSince := 0
    detailSeenSince := 0

    Loop {
        elapsedMs := A_TickCount - startTick
        if (elapsedMs >= maxWaitMs) {
            LogWarn("Missions: timed out waiting for landed tab to settle (" . (elapsedMs // 1000) . "s), switching to List")
            return {kind: "timeout", hdr: ""}
        }
        if (FindOrLoseImage("MissionDeck", 0, 0)) {
            HandleMissionDeckFailsafe()
            return {kind: "aborted", hdr: ""}
        }
        if (Missions_DismissPreClaimPopup("Missions_WaitForLandedTab") != 0) {
            listSeenSince := 0
            detailSeenSince := 0
            continue
        }
        if (checkDailyNeedle && FindOrLoseImage("Mission_DailyMissionImage", 0, 0))
            return {kind: "daily_needle", hdr: ""}

        if (FindOrLoseImage("Mission_ActivatedListTabButton", 0, 0)) {
            detailSeenSince := 0
            if (listSeenSince = 0)
                listSeenSince := A_TickCount
            if ((A_TickCount - listSeenSince) >= listStableMs)
                return {kind: "list", hdr: ""}
        } else {
            listSeenSince := 0
            onDetailTab := (FindOrLoseImage("Mission_ActivatedBeginnerMissionTabButton", 0, 0) || FindOrLoseImage("Mission_GoToDexButtonIcon", 0, 0))
            if (onDetailTab) {
                if (detailSeenSince = 0)
                    detailSeenSince := A_TickCount
                if (ocrAvailable && hasOcrTargets) {
                    if ((A_TickCount - detailSeenSince) >= 200) {
                        hdr := Missions_ReadCurrentHeader(locale)
                        if (IsObject(hdr) && hdr.joined != "")
                            return {kind: "header", hdr: hdr}
                    }
                } else if ((A_TickCount - detailSeenSince) >= listStableMs) {
                    return {kind: "other", hdr: ""}
                }
            } else {
                detailSeenSince := 0
            }
        }

        if (elapsedMs >= 2000)
            CreateStatusMessage("Waiting for Missions tab...(" . (elapsedMs // 1000) . "/" . (maxWaitMs // 1000) . " seconds)")
        Sleep, 200
    }
}

Missions_ReadCurrentHeader(locale) {
    global session

    shotFile := A_Temp . "\missionhdr_" . session.get("scriptName") . ".png"
    adbTakeScreenshot(shotFile)
    if (!FileExist(shotFile))
        return ""
    words := RapidOcr_Run(shotFile, locale.ocr, 45, 10, 415, 92)
    FileDelete, %shotFile%
    if (!IsObject(words) || words.Length() = 0)
        return ""

    keys := "", lookup := {}
    for i, w in words {
        row := w.y // 25
        keys .= Format("{:04d}|{:04d}|{}", row, Max(0, Round(w.x)), i) . "`n"
        lookup[i] := w
    }
    Sort, keys
    joined := ""
    lines := []
    Loop, Parse, keys, `n, `r
    {
        if (p := InStr(A_LoopField, "|", , InStr(A_LoopField, "|") + 1)) {
            idx := SubStr(A_LoopField, p + 1) + 0
            txt := lookup[idx].text
            joined .= (joined = "" ? "" : " ") . txt
            lines.Push(txt)
        }
    }
    return {joined: joined, lines: lines}
}

Missions_HeaderMatches(hdr, expectedHeaderTitle) {
    if (!IsObject(hdr) || expectedHeaderTitle = "")
        return false
    if (Missions_TitleMatch(hdr.joined, expectedHeaderTitle, false))
        return true
    ; Also check individual lines in case a single-box title had stray noise around it
    if (IsObject(hdr.lines)) {
        for _, line in hdr.lines {
            if (Missions_TitleMatch(line, expectedHeaderTitle, false))
                return true
        }
    }
    return false
}

Missions_CheckCurrentHeader(expectedHeaderTitle, locale) {
    hdr := Missions_ReadCurrentHeader(locale)
    return Missions_HeaderMatches(hdr, expectedHeaderTitle)
}

Missions_MatchLandedHeaderTarget(hdr, targets) {
    if (!IsObject(hdr) || !IsObject(targets) || targets.Length() = 0)
        return ""

    ; Pass 1: exact normalized match takes precedence over fuzzy similarity.
    normJoined := Missions_OcrNorm(hdr.joined)
    normLines := []
    if (IsObject(hdr.lines)) {
        for _, line in hdr.lines
            normLines.Push(Missions_OcrNorm(line))
    }

    for _, t in targets {
        candidates := [t.header]
        if (t.kind = "daily" && t.indexTitle != "" && t.indexTitle != t.header)
            candidates.Push(t.indexTitle)
        for _, cand in candidates {
            ne := Missions_OcrNorm(cand)
            if (ne = "")
                continue
            if (normJoined = ne)
                return t
            for _, nl in normLines {
                if (nl = ne)
                    return t
            }
        }
    }

    ; Pass 2: fuzzy header match fallback.
    for _, t in targets {
        if (Missions_HeaderMatches(hdr, t.header))
            return t
        if (t.kind = "daily" && t.indexTitle != "" && t.indexTitle != t.header && Missions_HeaderMatches(hdr, t.indexTitle))
            return t
    }
    return ""
}

Missions_VerifyTabHeader(expectedHeaderTitle, locale) {
    waitStart := A_TickCount
    While ((A_TickCount - waitStart) < 4000) {
        if (Missions_DismissPreClaimPopup("VerifyTabHeader") != 0)
            continue
        if (!FindOrLoseImage("Mission_ActivatedListTabButton", 0, 0))
            break
        Sleep, 150
    }
    Sleep, 350
    Missions_DismissPreClaimPopup("VerifyTabHeader")
    return Missions_CheckCurrentHeader(expectedHeaderTitle, locale)
}

Missions_OpenTabFromList(expectedIndexTitle, expectedHeaderTitle, locale, targetLabel := "") {
    global session

    if (expectedHeaderTitle = "" && expectedIndexTitle = "")
        return 0
    if (expectedHeaderTitle = "")
        expectedHeaderTitle := expectedIndexTitle
    if (expectedIndexTitle = "")
        expectedIndexTitle := expectedHeaderTitle

    if (!Missions_EnsureListTab())
        return -1

    prevSig := ""
    didScroll := false
    rejectedTiles := {}
    missTapCount := {}
    abortedTransient := false
    scrollCount := 0
    iterCount := 0
    while (iterCount < 8 && scrollCount < 4) {
        iterCount++
        Missions_DismissPreClaimPopup("Missions_OpenTabFromList")

        shotFile := A_Temp . "\missionlist_" . session.get("scriptName") . ".png"
        if (FileExist(shotFile))
            FileDelete, %shotFile%
        adbTakeScreenshot(shotFile)
        if (!FileExist(shotFile))
            return -1
        words := RapidOcr_Run(shotFile, locale.ocr, 15, 165, 510, 615)
        if (FileExist(shotFile))
            FileDelete, %shotFile%
        if (!IsObject(words))
            return -1

        tiles := Missions_GroupListTiles(words)
        sig := "", matchedTile := "", bestScore := -1
        normIdx := Missions_OcrNorm(expectedIndexTitle)
        normHdr := Missions_OcrNorm(expectedHeaderTitle)
        for _, tile in tiles {
            tn := Missions_OcrNorm(tile.text)
            sig .= tn . "|"
            posKey := scrollCount . ":" . tn . ":" . Round(tile.tapX / 120) . ":" . Round(tile.tapY / 80)
            if (tn = "" || rejectedTiles.HasKey(posKey))
                continue
            if (!(Missions_TitleMatch(tile.text, expectedIndexTitle, true)
                || (expectedHeaderTitle != expectedIndexTitle && Missions_TitleMatch(tile.text, expectedHeaderTitle, true))))
                continue
            score := Max(SimilarityScore(tn, normIdx), (normHdr != "" ? SimilarityScore(tn, normHdr) : 0))
            if (tn = normIdx || (normHdr != "" && tn = normHdr))
                score := 2.0
            if (score > bestScore) {
                bestScore := score
                matchedTile := tile
            }
        }

        if (IsObject(matchedTile)) {
            winX := Round(matchedTile.tapX * 283 / 540)
            winY := Round(matchedTile.tapY * 488 / 960) + 40
            LogInfo("Missions: tapping List tile '" . matchedTile.text . "' -> target '" . targetLabel . "'")
            adbClick_wbb(winX, winY)
            if (Missions_VerifyTabHeader(expectedHeaderTitle, locale))
                return 1

            tileKey := Missions_OcrNorm(matchedTile.text)
            posKey := scrollCount . ":" . tileKey . ":" . Round(matchedTile.tapX / 120) . ":" . Round(matchedTile.tapY / 80)
            stillOnList := FindOrLoseImage("Mission_ActivatedListTabButton", 0, 0)
            if (stillOnList) {
                cnt := missTapCount.HasKey(posKey) ? (missTapCount[posKey] + 1) : 1
                missTapCount[posKey] := cnt
                if (cnt >= 2) {
                    rejectedTiles[posKey] := true
                    abortedTransient := true
                }
                LogWarn("Missions: tap on '" . matchedTile.text . "' stayed on List (" . cnt . "/2) for '" . targetLabel . "', retrying")
            } else {
                LogWarn("Missions: header check mismatch after tapping '" . matchedTile.text . "' for '" . targetLabel . "', retrying List")
                rejectedTiles[posKey] := true
            }
            if (!Missions_EnsureListTab())
                return -1
            prevSig := ""
            if (!stillOnList)
                scrollCount := 0
            continue
        }

        if (scrollCount > 0 && sig != "" && sig = prevSig)
            break
        prevSig := sig

        scrollCount++
        if (scrollCount < 4) {
            adbSwipe("270 680 270 280 450")
            didScroll := true
            Delay(1)
        }
    }
    if (didScroll) {
        Loop, 2 {
            adbSwipe("270 280 270 760 350")
            Delay(0.6)
        }
    }
    return (iterCount >= 8 || abortedTransient) ? -1 : 0
}

; Failsafe if Missions page lands on 'Deck' mission tutorial.
HandleMissionDeckFailsafe() {
    Sleep, 500
    adbInputEvent("111") ; ESC
    Sleep, 500
    adbInputEvent("111") ; ESC
    Sleep, 500
    adbInputEvent("111") ; ESC
    Sleep, 500
    adbInputEvent("111") ; ESC
    Sleep, 500
    adbClick(146,438)
    Sleep, 1500
    adbInputEvent("111") ; ESC to home screen
    Sleep, 1000
    return true
}

Missions_HasRevealOverlayBtn() {
    return (FindOrLoseImage("Create_SwipeForRegisterDexIcon", 0, 0, 20, true)
        || FindOrLoseImage("Mission_SkipEventReveal", 0, 0, , true)
        || FindOrLoseImage("Pack_SkipButtonAfterOpenPack", 0, 0, , true)
        || FindOrLoseImage("Pack_SkipButtonAfterOpenPack2", 0, 0, , true)
        || FindOrLoseImage("Pack_AnimationToReadyOpenPack", 0, 0, , true)
        || FindOrLoseImage("Pack_NextButtonAfterOpenPack", 0, 0, , true)
        || FindOrLoseImage("Next2", 0, 0, , true)
        || FindOrLoseImage("NextPromo", 0, 0, , true))
}

; After Mission_CompleteGotAllClaims (the greyed-out Claim All button, NOT a
; toast) or when the helper sees 0 claimable left, a card reveal may still be
; starting or running: it ignores ESC and only shows Skip after a tap. Never
; click (146, 489) unless an explicit Next button is visible, because on the
; normal Missions screen (146, 489) is the X button that closes Missions.
SkipCardReveal() {
    if (!Missions_HasRevealOverlayBtn()
        && !FindOrLoseImage("Mission_WelcomeBackPreClaim", 0, 0, , true)
        && (FindOrLoseImage("Mission_ActivatedBeginnerMissionTabButton", 0, 0, , true) || FindOrLoseImage("Mission_ActivatedListTabButton", 0, 0, , true)))
        return

    dexSwipeHits := 0
    Loop, 25 {
        if (Missions_DismissPreClaimPopup("SkipCardReveal") = 1)
            continue
        if (DismissCardDexSwipeRegister(dexSwipeHits))
            continue
        if (FindOrLoseImage("Mission_SkipEventReveal", 0, 0, , true) || FindOrLoseImage("Pack_SkipButtonAfterOpenPack", 0, 0, , true) || FindOrLoseImage("Pack_SkipButtonAfterOpenPack2", 0, 0, , true) || FindOrLoseImage("Pack_AnimationToReadyOpenPack", 0, 0, , true)) {
            adbClick_wbb(247, 500)
            Delay(1)
            continue
        }
        if (FindOrLoseImage("Pack_NextButtonAfterOpenPack", 0, 0, , true) || FindOrLoseImage("Next2", 0, 0, , true) || FindOrLoseImage("NextPromo", 0, 0, , true)) {
            adbClick_wbb(146, 480)
            Delay(1)
            continue
        }
        if (FindOrLoseImage("Mission_ActivatedBeginnerMissionTabButton", 0, 0, , true) || FindOrLoseImage("Mission_ActivatedListTabButton", 0, 0, , true)) {
            Delay(0.4)
            if ((FindOrLoseImage("Mission_ActivatedBeginnerMissionTabButton", 0, 0, , true) || FindOrLoseImage("Mission_ActivatedListTabButton", 0, 0, , true))
                && !Missions_HasRevealOverlayBtn())
                break ; no reveal/overlay covering screen, and Missions nav bar visible
        }
        if (FindOrLoseImage("Common_ActivatedHomeInMainMenu", 0, 0, , true) || FindOrLoseImage("WonderPick_WonderPickButtonInHome", 0, 0, , true))
            break ; already returned to Home screen
        adbClick_wbb(138, 451) ; safe area above Missions X: closes reward OK popup or wakes Skip during reveal
        if (A_Index >= 6)
            adbInputEvent("111") ; fallback ESC for unrecognized Dex/reward overlays
        Delay(1)
    }
}

Missions_CanMarkMissingEventDone(evObj, utcNow := "", wasObservedActive := false) {
    if (!IsObject(evObj) || !evObj.isModernHelperEvent())
        return false
    grp := evObj.getCatalogGroup()
    if (IsObject(grp) && grp.isPermanent && !wasObservedActive)
        return false
    if (utcNow = "")
        utcNow := A_NowUTC
    openAt := evObj.getOpenAtUtc()
    if (openAt != "" && openAt > utcNow)
        return false
    if (evObj.getNextFutureWaveUtc(utcNow) != "")
        return false
    return true
}

Missions_AnyPendingEventMayAwardCards(eventResult, specialEventList) {
    if (!IsObject(specialEventList))
        return true
    for evName, evObj in specialEventList {
        if (IsObject(eventResult) && eventResult.HasKey(evName) && eventResult[evName])
            continue
        if (!IsObject(evObj))
            return true
        if (evObj.isExpiredSpecialEvent())
            continue
        if (evObj.mayAwardDirectCards())
            return true
    }
    return false
}

Missions_ShouldReadRamBeforeMenu(claimDaily, doSpecial, specialDone, eventResult, botCfg, packsThisRun := 0, specialEventList := "") {
    global session
    if (!claimDaily)
        return true
    if ((packsThisRun + 0) < 2)
        return true
    if (doSpecial && !specialDone) {
        method := IsObject(botCfg) ? botCfg.get("deleteMethod") : ""
        if (method != "Create Bots (13P)" && IsObject(botCfg) && botCfg.get("wonderpickForEventMissions") = 1)
            return true
        evList := IsObject(specialEventList) ? specialEventList : (IsObject(session) ? session.get("specialEventList") : "")
        if (IsObject(evList)) {
            for evName, evObj in evList {
                if (IsObject(eventResult) && eventResult.HasKey(evName) && eventResult[evName])
                    continue
                if (!IsObject(evObj) || evObj.isExpiredSpecialEvent())
                    continue
                if (evObj.autoWishlist || evObj.autoSendThanks || evObj.autoAccessories || evObj.autoWonderPick || evObj.autoBattle)
                    return true
            }
        }
    }
    return false
}

Missions_CanSkipPostClaimRamRead(evObj, helperClaims, botCfg, accountMeta, visuallyCleared := false, claimedGift := false) {
    if (!visuallyCleared || !IsObject(evObj) || !evObj.isModernHelperEvent())
        return false
    if (evObj.isInLast24Hours())
        return false
    if (!Missions_IsCompleteRamSnapshot(helperClaims))
        return false
    mGid := evObj.getMasterGroupId()
    if (mGid = "" || !helperClaims.groupStatus.HasKey(mGid))
        return false
    if (claimedGift && Missions_HasIncompleteKind(evObj, helperClaims, "collect"))
        return false
    return (Missions_CountCompletableIncomplete(evObj, helperClaims, botCfg, accountMeta) > 0)
}

Missions_IsPostClaimsFresh(preClaims, postClaims, claimedEvents := "", specialEventList := "") {
    if (!IsObject(postClaims) || !postClaims.ok)
        return false
    preTs := (IsObject(preClaims) && preClaims.ok && preClaims.HasKey("fetchedAt")) ? (preClaims.fetchedAt + 0) : 0
    postTs := postClaims.HasKey("fetchedAt") ? (postClaims.fetchedAt + 0) : 0
    if (preTs > 0 && postTs > 0) {
        if (postTs < preTs)
            return false
        if (postTs = preTs && IsObject(claimedEvents) && IsObject(specialEventList) && IsObject(postClaims.byGroup)) {
            for evName, _ in claimedEvents {
                if (!specialEventList.HasKey(evName))
                    continue
                evObj := specialEventList[evName]
                if (!IsObject(evObj) || !evObj.isModernHelperEvent())
                    continue
                mGid := evObj.getMasterGroupId()
                if (mGid != "" && postClaims.byGroup.HasKey(mGid) && postClaims.byGroup[mGid].Length() > 0)
                    return false
            }
        }
    }
    return true
}

Missions_IsCompleteRamSnapshot(claims) {
    if (!IsObject(claims) || !claims.ok || !claims.hasStatus || !IsObject(claims.groupStatus))
        return false
    if (claims.HasKey("isCompleteSnapshot"))
        return claims.isCompleteSnapshot ? true : false
    groupCount := 0
    hasDaily := false
    anchorCount := 0
    for gid, _ in claims.groupStatus {
        groupCount++
        if (Missions_IsDailyMasterGroupId(gid))
            hasDaily := true
        else if (InStr(gid, "_THEME_") > 0 || InStr(gid, "_ZUKAN_") > 0)
            anchorCount++
    }
    return (groupCount >= 10 && hasDaily && anchorCount >= 5)
}

Missions_IsEventMissingAndDone(evObj, finalClaims, utcNow := "", wasObservedActive := false) {
    if (!Missions_CanMarkMissingEventDone(evObj, utcNow, wasObservedActive))
        return false
    if (!Missions_IsCompleteRamSnapshot(finalClaims))
        return false
    mGid := evObj.getMasterGroupId()
    if (mGid = "")
        return false
    if (finalClaims.groupStatus.HasKey(mGid))
        return false
    if (IsObject(finalClaims.byGroup) && finalClaims.byGroup.HasKey(mGid))
        return false
    return true
}

Missions_ResolveRewardCardPack(cards) {
    static cachedPath := "", cachedJson := ""

    if (!IsObject(cards) || cards.Length() = 0)
        return "Mission"
    cardmapPath := getScriptBaseFolder() . "\Helper\cardmap.json"
    if (cardmapPath != cachedPath || cachedJson = "") {
        cachedPath := cardmapPath
        cachedJson := ""
        if (FileExist(cardmapPath)) {
            FileRead, rawJson, *P65001 %cardmapPath%
            if (!ErrorLevel)
                cachedJson := rawJson
        }
    }
    if (cachedJson != "") {
        for _, cardId in cards {
            if (cardId = "")
                continue
            escapedId := RegExReplace(cardId, "([\\.*?+[{|()^$])", "\$1")
            if (RegExMatch(cachedJson, """" . escapedId . """\s*:\s*\{[^}]*""ExpansionID""\s*:\s*""([^""]+)""", m))
                return m1
        }
    }
    return "Mission"
}

Missions_RecordClaimedMissionCards(claimedEventsThisRun) {
    claimedCount := 0
    if (IsObject(claimedEventsThisRun)) {
        for evName, _ in claimedEventsThisRun {
            claimedCount++
            break
        }
    }
    if (claimedCount = 0) {
        TerminateHelper()
        return false
    }

    Loop, 8 {
        if (HelperHasCardResult())
            break
        Sleep, 250
    }
    TerminateHelper()
    Sleep, 400

    output := adbWriteRaw("cat /data/ptcgp/result.rc 2>/dev/null", true, 10000)
    result := ParsePackResultOutput(output)
    if (!(IsObject(result) && IsObject(result.cards) && result.cards.Length() > 0)
        && IsFunc("PackOpeningMissionUserPrefsSnapshotPath") && IsFunc("PackOpeningMissionUserPrefsPath")) {
        fnSnap := "PackOpeningMissionUserPrefsSnapshotPath"
        fnPref := "PackOpeningMissionUserPrefsPath"
        pre := %fnSnap%("pre")
        cur := %fnPref%()
        adbWriteRaw("rm -f /data/ptcgp/result.rc && if [ -f " . pre . " ] && [ -f " . cur . " ]; then /data/ptcgp/ptcgpb diff-files --full --duplicate " . pre . " " . cur . " 2>/dev/null; fi", true, 10000)
        output := adbWriteRaw("cat /data/ptcgp/result.rc 2>/dev/null", true, 10000)
        result := ParsePackResultOutput(output)
    }

    if (IsObject(result) && IsObject(result.cards) && result.cards.Length() > 0) {
        if (result.pack = "")
            result.pack := Missions_ResolveRewardCardPack(result.cards)
        if (IsObject(result.pulls)) {
            for _, pull in result.pulls {
                if (pull.pack = "")
                    pull.pack := Missions_ResolveRewardCardPack(pull.cards)
            }
        }
        LogToCardDatabase(result)
        if (result.shinedust > 0)
            AddShinedustToDatabase(result.shinedust)
        LogInfo("Missions: stored " . result.cards.Length() . " reward card(s) to card database | pack=" . result.pack . (result.shinedust > 0 ? " | shinedust=" . result.shinedust : ""))
        return true
    }
    LogDebug("Missions: no reward cards detected in result.rc (len=" . StrLen(output) . ")")
    return false
}
