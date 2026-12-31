#NoEnv
SetBatchLines, -1

global session := new BMTestSessionStub()
global botConfig := new BMTestBotConfigStub()
global g_TestBaseDir := ""
global g_TestFailures := 0
global g_TestTotal := 0
global g_lastErrorPopupTick := 0
global g_lastErrorPopupName := ""

#Include %A_ScriptDir%\..\Scripts\Include\SpecialEvent.ahk
#Include %A_ScriptDir%\..\Scripts\Include\AccountMetadata.ahk
#Include %A_ScriptDir%\..\Scripts\Include\BattleCatalog.ahk
#Include %A_ScriptDir%\..\Scripts\Include\BotSoloBattles.ahk
#Include %A_ScriptDir%\..\Scripts\Include\AccountManager.ahk

Test_AssertTrue(cond, label) {
    global g_TestFailures, g_TestTotal
    g_TestTotal++
    if (!cond) {
        g_TestFailures++
        Test_WriteErr("FAIL: " . label . "`n")
    }
}

Test_AssertEq(actual, expected, label) {
    global g_TestFailures, g_TestTotal
    g_TestTotal++
    if (actual != expected) {
        g_TestFailures++
        Test_WriteErr("FAIL: " . label . " | got=[" . actual . "] want=[" . expected . "]`n")
    }
}

Test_WriteOut(msg) {
    FileAppend, %msg%, *
}

Test_WriteErr(msg) {
    FileAppend, %msg%, **
}

BuildSampleCatalogJson(expDate := "20991231", openAtOverride := "20261201060000", closeAtOverride := "20991231055959", deckNameSuffix := "Deck Alpha") {
    ; Put nested "campaign" and "battles" BEFORE group-level openAt/closeAt/titles
    ; to prove BattleCatalog_StripNestedFields prevents nested fields polluting group headers.
    json := "{""version"": 2, ""extractedAt"": ""2026-12-15 10:30:00"", ""uiLabels"": {"
    json .= """recommended"": {""en_US"": ""Recommended"", ""it_IT"": ""Consigliato"", ""de_DE"": ""Empfohlen"", ""fr_FR"": ""Recommand\u00e9"", ""es_ES"": ""Recomendado"", ""pt_BR"": ""Recomendado"", ""ja_JP"": ""\u304a\u3059\u3059\u3081"", ""ko_KR"": ""\ucd94\ucc9c"", ""zh_TW"": ""\u63a8\u85a6""},"
    json .= """difficulties"": {""1"": {""en_US"": ""Beginner"", ""it_IT"": ""Principiante""}, ""4"": {""en_US"": ""Expert"", ""it_IT"": ""Pro""}}"
    json .= "}, ""stepUpGroups"": [{"
    json .= """battles"": ["
    json .= "{""battleId"": ""SU_01"", ""kind"": ""stepup"", ""groupId"": ""GRP_SU"", ""expansionId"": ""B2"", ""difficulty"": 1, ""difficultyLabel"": ""Beginner"", ""sortOrder"": 1, ""titles"": {""en_US"": ""Centiskorch Deck"", ""it_IT"": ""Mazzo Centiskorch""}, ""npcDeckId"": ""NPC_1"", ""requiredPower"": 0, ""openConditions"": [], ""battleTryCount"": 0, ""clearRewards"": [{""rewardId"": ""RW_1"", ""itemType"": 4, ""itemId"": ""PACK_CHARGER_01"", ""amount"": 4, ""label"": ""Pack Hourglass x4""}], ""dropRewards"": []},"
    json .= "{""battleId"": ""SU_02"", ""kind"": ""stepup"", ""groupId"": ""GRP_SU"", ""expansionId"": ""B2"", ""difficulty"": 2, ""difficultyLabel"": ""Intermediate"", ""sortOrder"": 2, ""titles"": {""en_US"": ""Mega Delphox ex Deck"", ""it_IT"": ""Mazzo Mega Delphox ex""}, ""npcDeckId"": ""NPC_2"", ""requiredPower"": 0, ""openConditions"": [""SU_01""], ""battleTryCount"": 0, ""clearRewards"": [{""rewardId"": ""RW_2"", ""itemType"": 7, ""itemId"": ""SHINEDUST"", ""amount"": 500, ""label"": ""Shinedust x500""}], ""dropRewards"": []},"
    json .= "{""battleId"": ""SU_03"", ""kind"": ""stepup"", ""groupId"": ""GRP_SU"", ""expansionId"": ""B2"", ""difficulty"": 4, ""difficultyLabel"": ""Expert"", ""sortOrder"": 3, ""titles"": {""en_US"": ""Mega Delphox ex Deck"", ""it_IT"": ""Mazzo Mega Delphox ex""}, ""npcDeckId"": ""NPC_3"", ""requiredPower"": 0, ""openConditions"": [""SU_02""], ""battleTryCount"": 0, ""clearRewards"": [{""rewardId"": ""RW_3"", ""itemType"": 4, ""itemId"": ""PACK_CHARGER_01"", ""amount"": 12, ""label"": ""Pack Hourglass x12""}, {""rewardId"": ""RW_4"", ""itemType"": 11, ""itemId"": ""EXP"", ""amount"": 100, ""label"": ""EXP x100""}], ""dropRewards"": []}"
    json .= "],"
    json .= """groupId"": ""GRP_SU"", ""kind"": ""stepup"", ""expansionId"": ""B2"", ""titles"": {""en_US"": ""Mega Blaziken Step-Up""}, "
    json .= """openAt"": """ . openAtOverride . """, ""closeAt"": """ . closeAtOverride . """, ""expiryDate"": """ . expDate . """, ""expiryTime"": ""055959"", ""eventPowerLimit"": 0, ""eventHealSeconds"": 0"
    json .= "}], ""randomGroups"": [{"
    json .= """battles"": ["
    json .= "{""battleId"": ""RND_01"", ""kind"": ""random"", ""groupId"": ""GRP_RND"", ""expansionId"": ""B2"", ""difficulty"": 1, ""difficultyLabel"": ""Beginner"", ""sortOrder"": 1, ""titles"": {""en_US"": ""Random Beginner""}, ""npcDeckId"": """", ""requiredPower"": 0, ""openConditions"": [], ""battleTryCount"": 0, ""clearRewards"": [{""rewardId"": ""RW_5"", ""itemType"": 5, ""itemId"": ""CHALLENGE_CHARGER_01"", ""amount"": 3, ""label"": ""Wonder Hourglass x3""}, {""rewardId"": ""RW_6"", ""itemType"": 7, ""itemId"": ""SHOPTICKET"", ""amount"": 2, ""label"": ""Shop Ticket x2""}], ""dropRewards"": []}"
    json .= "],"
    json .= """groupId"": ""GRP_RND"", ""kind"": ""random"", ""expansionId"": ""B2"", ""titles"": {""en_US"": ""Random Battles""}, "
    json .= """openAt"": """ . openAtOverride . """, ""closeAt"": """ . closeAtOverride . """, ""expiryDate"": """ . expDate . """, ""expiryTime"": ""055959"""
    json .= "}], ""eventGroups"": [{"
    json .= """campaign"": {""campaignId"": ""CMP_OLD"", ""openAt"": ""20200101000000"", ""closeAt"": ""20200201000000"", ""active"": false},"
    json .= """battles"": ["
    json .= "{""battleId"": ""EV_OLD"", ""kind"": ""event"", ""groupId"": ""GRP_EV_OLD"", ""expansionId"": ""PROMO"", ""difficulty"": 1, ""difficultyLabel"": ""Beginner"", ""sortOrder"": 1, ""titles"": {""en_US"": ""Old Drop""}, ""npcDeckId"": ""NPC_EV0"", ""openConditions"": [], ""clearRewards"": [{""rewardId"": ""RW_0"", ""itemType"": 8, ""itemId"": ""PROMO"", ""amount"": 1, ""label"": ""Promo Item (PROMO) x1""}], ""dropRewards"": []}"
    json .= "],"
    json .= """groupId"": ""GRP_EV_OLD"", ""kind"": ""event"", ""expansionId"": ""PROMO"", ""titles"": {""en_US"": ""Expired Drop Event""}, ""openAt"": ""20200101000000"", ""closeAt"": ""20200201000000"", ""expiryDate"": ""20200201"", ""expiryTime"": ""055959"""
    json .= "}, {"
    json .= """campaign"": {""campaignId"": ""CMP_EV"", ""openAt"": ""20261210060000"", ""closeAt"": ""20991231055959"", ""active"": true},"
    json .= """battles"": ["
    json .= "{""battleId"": ""EV_01"", ""kind"": ""event"", ""groupId"": ""GRP_EV"", ""expansionId"": ""PROMO"", ""difficulty"": 1, ""difficultyLabel"": ""Beginner"", ""sortOrder"": 1, ""titles"": {""en_US"": ""Drop Battle 1""}, ""npcDeckId"": ""NPC_EV1"", ""openConditions"": [], ""clearRewards"": [{""rewardId"": ""RW_7"", ""itemType"": 8, ""itemId"": ""PROMO"", ""amount"": 1, ""label"": ""Promo Item (PROMO) x1""}], ""dropRewards"": []}"
    json .= "],"
    json .= """groupId"": ""GRP_EV"", ""kind"": ""event"", ""expansionId"": ""PROMO"", ""titles"": {""en_US"": ""Active Drop Event""}, ""openAt"": """ . openAtOverride . """, ""closeAt"": """ . closeAtOverride . """, ""expiryDate"": """ . expDate . """, ""expiryTime"": ""055959"", ""eventPowerLimit"": 5, ""eventHealSeconds"": 43200"
    json .= "}], ""rentalDecks"": ["
    json .= "{""rentalDeckId"": ""RD_01"", ""expansionId"": ""B2"", ""titles"": {""en_US"": """ . deckNameSuffix . """, ""it_IT"": ""Mazzo Alfa""}}"
    json .= "]}"
    return json
}

WriteUtf8NoBom(path, txt) {
    SplitPath, path, , dir
    if (dir != "" && !FileExist(dir))
        FileCreateDir, %dir%
    FileDelete, %path%
    f := FileOpen(path, "w", "UTF-8-RAW")
    f.Write(txt)
    f.Close()
}

RunAllTests() {
    global session, g_TestBaseDir, g_bmCat, g_bmCfg

    pid := DllCall("GetCurrentProcessId")
    g_TestBaseDir := A_Temp . "\ptcgpb_bm_test_" . pid
    altBaseDir := A_Temp . "\ptcgpb_bm_test_alt_" . pid
    FileRemoveDir, %g_TestBaseDir%, 1
    FileRemoveDir, %altBaseDir%, 1
    FileCreateDir, % g_TestBaseDir . "\Helper"
    FileCreateDir, % altBaseDir . "\Helper"

    catPath := g_TestBaseDir . "\Helper\battles_locale.json"
    altCatPath := altBaseDir . "\Helper\battles_locale.json"

    ; --- 1. BattleCatalog v2 Parsing + StripNestedFields + UI Labels + Rental Decks ---
    WriteUtf8NoBom(catPath, BuildSampleCatalogJson("20991231", "20261201060000", "20991231055959", "Deck Alpha"))
    cat := BattleCatalog_Load(true)
    Test_AssertTrue(IsObject(cat) && cat.ok, "BattleCatalog_Load loads v2 JSON")
    Test_AssertEq(cat.stepUpGroups.Length(), 1, "Parsed 1 stepUpGroup")
    Test_AssertEq(cat.randomGroups.Length(), 1, "Parsed 1 randomGroup")
    Test_AssertEq(cat.eventGroups.Length(), 2, "Parsed 2 eventGroups")
    Test_AssertEq(cat.allBattles.Length(), 6, "Parsed all 6 battles into allBattles")
    Test_AssertEq(cat.rentalDecks.Length(), 1, "Parsed 1 rentalDeck")
    Test_AssertEq(cat.uiLabels.recommended["it_IT"], "Consigliato", "Parsed uiLabels.recommended it_IT")
    Test_AssertEq(cat.uiLabels.difficulties[4]["it_IT"], "Pro", "Parsed uiLabels.difficulties[4] it_IT")

    ; Nested campaign openAt/closeAt must NOT overwrite GRP_EV header openAt/closeAt when after nested blocks
    ev2 := cat.eventGroups[2]
    Test_AssertEq(ev2.openAt, "20261201060000", "StripNestedFields preserves group openAt over nested campaign openAt")
    Test_AssertEq(ev2.closeAt, "20991231055959", "StripNestedFields preserves group closeAt over nested campaign closeAt")
    Test_AssertTrue(IsObject(ev2.campaign) && ev2.campaign.active = true, "Parsed nested campaign.active = true")

    ; --- 2. BattleCatalog_Load Cache Invalidation (hit, mtime/size change, path change) ---
    catSame := BattleCatalog_Load(false)
    Test_AssertTrue(catSame = cat, "BattleCatalog_Load returns cached object when path, mtime and size match")

    ; Same length + forced identical mtime in alt directory -> must still reload because path changed
    WriteUtf8NoBom(altCatPath, BuildSampleCatalogJson("20991231", "20261201060000", "20991231055959", "Deck Bravo"))
    FileSetTime, 20261215120000, %catPath%, M
    FileSetTime, 20261215120000, %altCatPath%, M
    catReloadBase := BattleCatalog_Load(false)
    Test_AssertEq(catReloadBase.rentalById["RD_01"].titles["en_US"], "Deck Alpha", "Main catalog rental deck title is Deck Alpha")

    savedBase := g_TestBaseDir
    g_TestBaseDir := altBaseDir
    catAlt := BattleCatalog_Load(false)
    Test_AssertEq(catAlt.rentalById["RD_01"].titles["en_US"], "Deck Bravo", "BattleCatalog_Load invalidates cache when BattleCatalog_Path changes even with identical mtime/size")
    g_TestBaseDir := savedBase
    cat := BattleCatalog_Load(true)

    ; --- 3. Expiry, Freshness, Date Formatting & 9-Locale Mapping ---
    Test_AssertTrue(BattleCatalog_IsGroupExpired(cat.eventGroups[1], "20261215120000"), "Old event group expired in 2026")
    Test_AssertTrue(!BattleCatalog_IsGroupExpired(cat.eventGroups[2], "20261215120000"), "Future event group active in 2026")
    Test_AssertTrue(!BattleCatalog_IsGroupExpired(cat.stepUpGroups[1], "20991231055958"), "One second before closeAt is not expired")
    Test_AssertTrue(BattleCatalog_IsGroupExpired(cat.stepUpGroups[1], "20991231055959"), "Exact closeAt boundary (>= closeTs) is expired")

    fresh := BattleCatalog_GetFreshness(cat, "20261215120000")
    Test_AssertEq(fresh.activeGroups, 3, "Freshness activeGroups=3")
    Test_AssertEq(fresh.expiredGroups, 1, "Freshness expiredGroups=1")
    Test_AssertTrue(!fresh.allExpired, "Freshness allExpired=false when active groups remain")
    Test_AssertTrue(!BattleCatalog_IsAllExpired(cat, "20261215120000"), "IsAllExpired=false in 2026")
    Test_AssertTrue(BattleCatalog_IsAllExpired(cat, "21000101000000"), "IsAllExpired=true in 2100")

    Test_AssertEq(BattleCatalog_FormatDateEU("20270128"), "28/01/2027", "FormatDateEU converts YYYYMMDD to DD/MM/YYYY")
    Test_AssertEq(BattleCatalog_FormatDateTimeEU("2027-01-28 05:59:00"), "28/01/2027 05:59 UTC", "FormatDateTimeEU converts YYYY-MM-DD HH:MM:SS")
    Test_AssertEq(BattleCatalog_FormatDateTimeEU("20270128055959"), "28/01/2027 05:59 UTC", "FormatDateTimeEU converts compact UTC timestamp")

    localeCases := {"English": "en_US", "French": "fr_FR", "Spanish": "es_ES", "Deutsch": "de_DE", "Italian": "it_IT", "Portuguese": "pt_BR", "Japanese": "ja_JP", "Korean": "ko_KR", "Chinese": "zh_TW", "en": "en_US", "ja": "ja_JP", "zh_TW": "zh_TW"}
    for langIn, wantLoc in localeCases
        Test_AssertEq(BattleCatalog_MapLangToLocale(langIn), wantLoc, "MapLangToLocale maps " . langIn . " -> " . wantLoc)

    ; --- 4. BattleConfig Load/Save Round-Trip, Prerequisite Blocking & Reward Summary ---
    cfg := BattleConfig_Load()
    Test_AssertEq(cfg.enableStepUp, 1, "Default enableStepUp=1")
    Test_AssertEq(cfg.enableRandom, 1, "Default enableRandom=1")
    Test_AssertEq(cfg.enableEvent, 0, "Default enableEvent=0")
    Test_AssertEq(cfg.strategy["StepUp_1"], "auto", "Default StepUp_1=auto")
    Test_AssertEq(cfg.strategy["StepUp_3"], "fast", "Default StepUp_3=fast")

    cfg.enableEvent := 1
    cfg.rentalDeckMode := "specific"
    cfg.rentalDeckId := "RD_01"
    cfg.strategy["StepUp_1"] := "auto"
    cfg.strategy["StepUp_2"] := "auto"
    cfg.strategy["StepUp_4"] := "fast"
    cfg.overrides["SU_03"] := "auto"
    Test_AssertTrue(BattleConfig_Save(cfg), "BattleConfig_Save writes BattleManager.ini")

    cfg2 := BattleConfig_Load()
    Test_AssertEq(cfg2.enableEvent, 1, "Reloaded enableEvent=1")
    Test_AssertEq(cfg2.rentalDeckMode, "specific", "Reloaded rentalDeckMode=specific")
    Test_AssertEq(cfg2.rentalDeckId, "RD_01", "Reloaded rentalDeckId=RD_01")
    Test_AssertEq(cfg2.strategy["StepUp_1"], "auto", "Reloaded StepUp_1=auto")
    Test_AssertEq(cfg2.overrides["SU_03"], "auto", "Reloaded override SU_03=auto")

    sumStepUpOpen := BattleConfig_ComputeRewardSummary(cfg2, cat, "stepup", "20261215120000")
    Test_AssertEq(sumStepUpOpen.enabledCount, 3, "StepUp open summary enabledCount=3")
    Test_AssertEq(sumStepUpOpen.blockedCount, 0, "StepUp open summary blockedCount=0")
    Test_AssertEq(sumStepUpOpen.packHg, 16, "StepUp open summary packHg=16 (4+12)")
    Test_AssertEq(sumStepUpOpen.shinedust, 500, "StepUp open summary shinedust=500")
    Test_AssertEq(sumStepUpOpen.exp, 100, "StepUp open summary exp=100")

    sumAllOpen := BattleConfig_ComputeRewardSummary(cfg2, cat, "", "20261215120000")
    Test_AssertEq(sumAllOpen.wonderHg, 3, "Global summary wonderHg=3 from Random")
    Test_AssertEq(sumAllOpen.shopTickets, 2, "Global summary shopTickets=2 from Random")
    Test_AssertEq(sumAllOpen.promoCount, 1, "Global summary promoCount=1 from Active Event")

    ; Now skip SU_01 -> both SU_02 and SU_03 become blocked by SU_01
    cfg2.strategy["StepUp_1"] := "skip"
    blocked := BattleConfig_GetBlockedMap(cfg2, cat, "20261215120000")
    Test_AssertTrue(!blocked.HasKey("SU_01"), "Skipped SU_01 is not marked blocked")
    Test_AssertTrue(blocked.HasKey("SU_02") && blocked["SU_02"].battleId = "SU_01", "SU_02 blocked directly by SU_01")
    Test_AssertTrue(blocked.HasKey("SU_03") && blocked["SU_03"].battleId = "SU_01", "SU_03 transitively blocked by SU_01")
    missing := BattleConfig_FindMissingPrereqs(cfg2, cat, "20261215120000")
    Test_AssertEq(missing.Length(), 2, "FindMissingPrereqs reports both blocked targets")

    sumStepUpBlocked := BattleConfig_ComputeRewardSummary(cfg2, cat, "stepup", "20261215120000")
    Test_AssertEq(sumStepUpBlocked.enabledCount, 0, "StepUp blocked summary enabledCount=0")
    Test_AssertEq(sumStepUpBlocked.blockedCount, 2, "StepUp blocked summary blockedCount=2")

    ; --- 5. Account Eligibility Reachability & Queue Stamps ---
    targets := BattleConfig_GetTargetBattles(cfg2, cat, "20261215120000")
    metaNoBT := {"flags": {"bt": {"value": false}}, "clearedSoloBattles": []}
    Test_AssertTrue(!AccountEligibility_SoloBattlesEligibleWithContext(metaNoBT, cfg2, cat, targets), "Account without BT is ineligible")

    metaNone := {"flags": {"bt": {"value": true}}, "clearedSoloBattles": ["RND_01"]}
    ; Remaining targets are SU_02 (needs SU_01), SU_03 (needs SU_02), and EV_01 (event skipped in eligibility) -> FALSE
    Test_AssertTrue(!AccountEligibility_SoloBattlesEligibleWithContext(metaNone, cfg2, cat, targets), "Skipped prerequisite makes SU_02/SU_03 unreachable and EV_01 is ignored")

    metaSu1 := {"flags": {"bt": {"value": true}}, "clearedSoloBattles": ["RND_01", "SU_01"]}
    Test_AssertTrue(AccountEligibility_SoloBattlesEligibleWithContext(metaSu1, cfg2, cat, targets), "Account with SU_01 cleared can reach SU_02")

    metaAllCleared := {"flags": {"bt": {"value": true}}, "clearedSoloBattles": ["RND_01", "SU_01", "SU_02", "SU_03"]}
    Test_AssertTrue(!AccountEligibility_SoloBattlesEligibleWithContext(metaAllCleared, cfg2, cat, targets), "All reachable targets cleared -> ineligible even with active event")

    expiredCat := {"ok": true, "stepUpGroups": [cat.eventGroups[1]], "randomGroups": [], "eventGroups": []}
    Test_AssertTrue(AccountEligibility_SoloBattlesEligibleWithContext(metaAllCleared, cfg2, expiredCat, []), "Expired catalog stays eligible to trigger runtime auto-refresh")

    stamp1 := CreateAccountList_SoloBattleStamp()
    Sleep, 1100
    WriteUtf8NoBom(catPath, BuildSampleCatalogJson("20991231", "20261201060000", "20991231055959", "Deck Charlie"))
    stamp2 := CreateAccountList_SoloBattleStamp()
    Test_AssertTrue(stamp1 != stamp2, "SoloBattleStamp changes when BattleCatalog file changes")
    cat := BattleCatalog_Load(true)

    ; --- 6. BotSoloBattles Pure Helpers & Multi-Locale OCR Logic ---
    Test_AssertTrue(SB_ShouldAutoRefreshCatalog("", 100000, 900000), "ShouldAutoRefresh handles empty string without AHK '' + 0 trap")
    Test_AssertTrue(SB_ShouldAutoRefreshCatalog(0, 100000, 900000), "ShouldAutoRefresh refreshes when lastTick=0")
    Test_AssertTrue(!SB_ShouldAutoRefreshCatalog(500000, 600000, 900000), "ShouldAutoRefresh skips within 900s interval")
    Test_AssertTrue(SB_ShouldAutoRefreshCatalog(100000, 1000000, 900000), "ShouldAutoRefresh refreshes at >=900s")

    words := [{text: "ex", x: 180, y: 103, w: 30, h: 18}
        , {text: "Mega", x: 40, y: 100, w: 50, h: 18}
        , {text: "Bottom", x: 40, y: 140, w: 70, h: 18}
        , {text: "Delphox", x: 100, y: 101, w: 70, h: 18}]
    SB_SortOcrWordsReadingOrder(words)
    Test_AssertEq(words[1].text . " " . words[2].text . " " . words[3].text . " " . words[4].text, "Mega Delphox ex Bottom", "SortOcrWordsReadingOrder sorts by 10px row bucket then X")

    ; Verify SB_FoldLatinDiacritics directly using Chr()
    folded := SB_NormOcrText("M" . Chr(0x00E9) . "ga Avan" . Chr(0x00E7) . "ado / " . Chr(0x00DF) . Chr(0x0153) . "!")
    Test_AssertEq(folded, "megaavancadossoe", "SB_FoldLatinDiacritics + SB_NormOcrText folds diacritics and ligatures")

    ; Word-boundary check for short Italian label "Pro": must match "Pro" standalone, NOT "Promo" or "Profilo"
    Test_AssertTrue(SB_TextMatchesDiff("Pro Mazzo Mega Delphox ex", 4, cat, "it_IT"), "TextMatchesDiff matches standalone Italian 'Pro'")
    Test_AssertTrue(!SB_TextMatchesDiff("Promo Mazzo Mega Delphox ex", 4, cat, "it_IT"), "TextMatchesDiff rejects 'Promo' as false positive for 'Pro'")
    Test_AssertTrue(!SB_TextMatchesDiff("Profilo Deck", 4, cat, "it_IT"), "TextMatchesDiff rejects 'Profilo' as false positive for 'Pro'")
    Test_AssertTrue(SB_TextMatchesDiff("Master Pro! Deck", 4, cat, "it_IT"), "TextMatchesDiff matches 'Pro!' with punctuation boundary")

    ; Multi-locale defaults across 9 locales
    Test_AssertEq(SB_DefaultDiffLabel(3, "de_DE"), "Profi", "SB_DefaultDiffLabel de_DE tier 3 = Profi")
    Test_AssertEq(SB_DefaultDiffLabel(4, "de_DE"), "Meister", "SB_DefaultDiffLabel de_DE tier 4 = Meister")
    Test_AssertTrue(SB_TextMatchesDiff(Chr(0x30A8) . Chr(0x30AD) . Chr(0x30B9) . Chr(0x30D1) . Chr(0x30FC) . Chr(0x30C8), 4, "", "ja_JP"), "SB_TextMatchesDiff matches ja_JP Expert katakana")

    session.set("setSpeed", 3)
    Test_AssertEq(SB_BattleSpeed(), 3, "SB_BattleSpeed returns configured 3x speed")
    session.set("setSpeed", "")
    Test_AssertEq(SB_BattleSpeed(), 1, "SB_BattleSpeed defaults empty speed to 1")

    ; --- 7. BattleManager Pure Helpers ---
    g_bmCat := cat
    primEv := BattleMgr_FindPrimaryGroupForKind("event")
    Test_AssertTrue(IsObject(primEv) && primEv.groupId = "GRP_EV", "FindPrimaryGroupForKind('event') skips expired group and selects active GRP_EV")

    Test_AssertEq(BattleMgr_FormatMethodDisplay("auto", false, true), "Auto", "FormatMethodDisplay auto")
    Test_AssertEq(BattleMgr_FormatMethodDisplay("fast", true, true), "Fast *", "FormatMethodDisplay fast override")
    Test_AssertEq(BattleMgr_FormatMethodDisplay("auto", false, false), "(Cat Off)", "FormatMethodDisplay disabled category")
    Test_AssertEq(BattleMgr_MethodIdxFromStr("fast"), 2, "MethodIdxFromStr fast=2")
    Test_AssertEq(BattleMgr_MethodStrFromIdx(3), "skip", "MethodStrFromIdx 3=skip")

    bSample := cat.byId["SU_03"]
    Test_AssertEq(BattleMgr_FormatRewardListShort(bSample.clearRewards), "Pack Hourglass x12, EXP x100", "FormatRewardListShort joins clear rewards")
    Test_AssertEq(BattleMgr_FormatBattleName(bSample), "Expert - Mega Delphox ex Deck", "FormatBattleName prepends difficulty label")

    ; --- 8. Random Battle Hourglass Tasks & FarmRandomTasks Config ---
    tasksJson := "{""hourglassTasks"":[{""battleTryId"":""RB_BT_3"",""targetCount"":3,""packHourglass"":2},{""battleTryId"":""RB_BT_5"",""targetCount"":5,""packHourglass"":3}]}"
    parsedTasks := BattleCatalog_ParseHourglassTasksArray(tasksJson, "hourglassTasks")
    Test_AssertEq(parsedTasks.Length(), 2, "ParseHourglassTasksArray parses 2 entries")
    Test_AssertEq(parsedTasks[1].battleTryId, "RB_BT_3", "ParseHourglassTasksArray preserves battleTryId")
    Test_AssertEq(parsedTasks[2].packHourglass, 3, "ParseHourglassTasksArray preserves packHourglass")

    cfgDef := BattleConfig_Default()
    Test_AssertEq(cfgDef.farmRandomTasks, 0, "BattleConfig_Default sets farmRandomTasks=0 (opt-in)")
    cfgDef.farmRandomTasks := 1
    BattleConfig_Save(cfgDef)
    cfgReload := BattleConfig_Load()
    Test_AssertEq(cfgReload.farmRandomTasks, 1, "BattleConfig Save/Load roundtrips FarmRandomTasks=1")

    ; Synthetic catalog matching C2 Random Battle Pack Hourglass tasks (+1, +3, +13, +25 = +42 HG)
    rCat := {ok: true, stepUpGroups: [], randomGroups: [], eventGroups: [], allBattles: [], byId: {}}
    mkRand := {1: {id: "RB_1", hg: [{battleTryId: "B1", targetCount: 3, packHourglass: 1}]}
        , 2: {id: "RB_2", hg: [{battleTryId: "I1", targetCount: 3, packHourglass: 1}, {battleTryId: "I2", targetCount: 5, packHourglass: 2}]}
        , 3: {id: "RB_3", hg: [{battleTryId: "A1", targetCount: 3, packHourglass: 2}, {battleTryId: "A2", targetCount: 5, packHourglass: 3}, {battleTryId: "A3", targetCount: 10, packHourglass: 4}, {battleTryId: "A4", targetCount: 15, packHourglass: 4}]}
        , 4: {id: "RB_4", hg: [{battleTryId: "E1", targetCount: 10, packHourglass: 3}, {battleTryId: "E2", targetCount: 20, packHourglass: 5}, {battleTryId: "E3", targetCount: 30, packHourglass: 5}, {battleTryId: "E4", targetCount: 40, packHourglass: 6}, {battleTryId: "E5", targetCount: 50, packHourglass: 6}]}}
    rGrp := {groupId: "RG_TEST", kind: "random", expiryDate: "20990101", expiryTime: "060000", battles: []}
    Loop, 4 {
        bInfo := mkRand[A_Index]
        bo := {battleId: bInfo.id, kind: "random", groupId: "RG_TEST", difficulty: A_Index, openConditions: [], clearRewards: [{itemType: 4, itemId: "PACK_CHARGER_100030", amount: 12}], hourglassTasks: bInfo.hg}
        rGrp.battles.Push(bo)
        rCat.allBattles.Push(bo)
        rCat.byId[bo.battleId] := bo
    }
    suOnly := {battleId: "SU_TKT", kind: "stepup", groupId: "SG_TEST", difficulty: 1, openConditions: [], clearRewards: [], hourglassTasks: [{battleTryId: "SU1", targetCount: 1, packHourglass: 5}]}
    rCat.allBattles.Push(suOnly)
    rCat.byId["SU_TKT"] := suOnly
    rCat.randomGroups.Push(rGrp)

    rCfg := BattleConfig_Default()
    rCfg.enableStepUp := 1
    rCfg.enableRandom := 1
    rCfg.strategy["Random_1"] := "fast"
    rCfg.strategy["Random_2"] := "fast"
    rCfg.strategy["Random_3"] := "fast"
    rCfg.strategy["Random_4"] := "skip"
    rCfg.farmRandomTasks := 0
    sOff := BattleConfig_ComputeRewardSummary(rCfg, rCat, "random")
    Test_AssertEq(sOff.taskPackHg, 0, "farmRandomTasks=0 adds 0 taskPackHg")
    Test_AssertEq(sOff.packHg, 36, "farmRandomTasks=0 counts only clear rewards (36 HG)")

    rCfg.farmRandomTasks := 1
    sNoExp := BattleConfig_ComputeRewardSummary(rCfg, rCat, "random")
    Test_AssertEq(sNoExp.taskPackHg, 17, "farmRandomTasks=1 with Expert=skip adds 17 taskPackHg")
    Test_AssertEq(sNoExp.packHg, 53, "farmRandomTasks=1 with Expert=skip totals 53 packHg")

    rCfg.strategy["Random_4"] := "fast"
    sAll := BattleConfig_ComputeRewardSummary(rCfg, rCat, "random")
    Test_AssertEq(sAll.taskPackHg, 42, "farmRandomTasks=1 with all 4 tiers adds 42 taskPackHg")
    Test_AssertEq(sAll.packHg, 90, "farmRandomTasks=1 with all 4 tiers totals 90 packHg")

    sStep := BattleConfig_ComputeRewardSummary(rCfg, rCat, "stepup")
    Test_AssertEq(sStep.taskPackHg, 0, "Step-Up battles never include Random Hourglass task rewards")

    Test_AssertTrue(InStr(BattleConfig_GetSummaryLabel(rCfg, rCat), "+HG tasks") > 0, "SummaryLabel appends +HG tasks when enabled")

    ; Pending task computation from RAM BattleTry counts
    pend0 := SB_GetPendingHourglassTasks(rCat.byId["RB_2"], {}, {})
    Test_AssertEq(pend0.pendingCount, 2, "RB_2 with empty RAM counts has 2 pending tasks")
    Test_AssertEq(pend0.remPoints, 5, "RB_2 with empty RAM counts needs 5 points")

    pend1 := SB_GetPendingHourglassTasks(rCat.byId["RB_2"], {"RB_2": {"I1": 3, "I2": 3}}, {})
    Test_AssertEq(pend1.pendingCount, 1, "RB_2 with I1=3, I2=3 has 1 pending task")
    Test_AssertEq(pend1.remPoints, 2, "RB_2 with I1=3, I2=3 needs 2 remaining points")

    pend2 := SB_GetPendingHourglassTasks(rCat.byId["RB_2"], {"RB_2": {"I1": 3, "I2": 5}}, {})
    Test_AssertEq(pend2.pendingCount, 0, "RB_2 with I1=3, I2=5 has 0 pending tasks")

    Test_AssertEq(cat.version, 2, "BattleCatalog_Load reads version=2 from v2 JSON")
    Test_AssertTrue(BattleCatalog_NeedsUpgrade(cat), "BattleCatalog_NeedsUpgrade returns true for v2 catalog")
    Test_AssertTrue(BattleCatalog_NeedsRefresh(cat, "20261215120000"), "BattleCatalog_NeedsRefresh returns true for non-expired v2 catalog")

    v3Json := StrReplace(BuildSampleCatalogJson("20991231", "20261201060000", "20991231055959", "Deck Delta"), """version"": 2", """version"": 3", , 1)
    WriteUtf8NoBom(altCatPath, v3Json)
    savedBaseV3 := g_TestBaseDir
    g_TestBaseDir := altBaseDir
    cat3 := BattleCatalog_Load(true)
    g_TestBaseDir := savedBaseV3
    Test_AssertEq(cat3.version, 3, "BattleCatalog_Load reads version=3 from v3 JSON")
    Test_AssertTrue(BattleCatalog_NeedsUpgrade(cat3), "BattleCatalog_NeedsUpgrade returns true for v3 catalog (expects v4)")
    Test_AssertTrue(BattleCatalog_NeedsRefresh(cat3, "20261215120000"), "BattleCatalog_NeedsRefresh returns true for active v3 catalog")

    v4Json := StrReplace(BuildSampleCatalogJson("20991231", "20261201060000", "20991231055959", "Deck Delta"), """version"": 2", """version"": 4", , 1)
    WriteUtf8NoBom(altCatPath, v4Json)
    savedBaseV4 := g_TestBaseDir
    g_TestBaseDir := altBaseDir
    cat4 := BattleCatalog_Load(true)
    g_TestBaseDir := savedBaseV4
    Test_AssertEq(cat4.version, 4, "BattleCatalog_Load reads version=4 from v4 JSON")
    Test_AssertTrue(!BattleCatalog_NeedsUpgrade(cat4), "BattleCatalog_NeedsUpgrade returns false for v4 catalog")
    Test_AssertTrue(!BattleCatalog_NeedsRefresh(cat4, "20261215120000"), "BattleCatalog_NeedsRefresh returns false for active v4 catalog")
    Test_AssertTrue(BattleCatalog_NeedsRefresh(cat4, "21000101000000"), "BattleCatalog_NeedsRefresh returns true for expired v4 catalog")

    ; rewardChangesAt due vs future
    cat4Rc := cat4.Clone()
    cat4Rc.rewardChangesAt := ["2026-12-20 06:00:00"]
    Test_AssertTrue(!BattleCatalog_NeedsRefresh(cat4Rc, "20261219120000"), "rewardChangesAt in future does not trigger refresh")
    Test_AssertTrue(BattleCatalog_NeedsRefresh(cat4Rc, "20261220060000"), "rewardChangesAt reached triggers refresh")

    ; BattleCatalog_ShouldReplaceExisting protects complete catalog from partial missingTables candidate
    partialPath := altBaseDir . "\partial.json"
    partialJson := "{""version"": 4, ""missingTables"": [""SoloStepupBattle""], ""stepUpGroups"": [], ""randomGroups"": [], ""eventGroups"": []}"
    WriteUtf8NoBom(partialPath, partialJson)
    Test_AssertTrue(!BattleCatalog_ShouldReplaceExisting(altCatPath, partialPath), "ShouldReplaceExisting keeps complete catalog over partial missingTables candidate")
    Test_AssertTrue(BattleCatalog_ShouldReplaceExisting(partialPath, altCatPath), "ShouldReplaceExisting replaces partial catalog with complete candidate")

    ; scheduleActive: false filtered in reward summary and short formatting
    rwList := [{itemType: 4, itemId: "PACK_CHARGER", amount: 2, label: "2x Pack HG", scheduleActive: true}
        , {itemType: 4, itemId: "PACK_CHARGER", amount: 10, label: "10x Off-Sched HG", scheduleActive: false}]
    Test_AssertEq(BattleMgr_FormatRewardListShort(rwList), "2x Pack HG", "FormatRewardListShort skips scheduleActive=false rewards")
    schedB := {battleId: "S_1", kind: "stepup", difficulty: 1, clearRewards: rwList}
    schedCat := {ok: true, allBattles: [schedB], byId: {"S_1": schedB}, stepUpGroups: [{kind: "stepup", battles: [schedB]}], randomGroups: [], eventGroups: []}
    schedCfg := BattleConfig_Default()
    schedSum := BattleConfig_ComputeRewardSummary(schedCfg, schedCat)
    Test_AssertEq(schedSum.packHg, 2, "ComputeRewardSummary skips scheduleActive=false rewards")

    ; SB_SortOcrWordsReadingOrder clusters words across a 10px bucket boundary (y=399 vs y=400)
    ocrBoundary := [{text: "Right", x: 180, y: 399, w: 50, h: 20}, {text: "Left", x: 40, y: 400, w: 40, h: 20}]
    SB_SortOcrWordsReadingOrder(ocrBoundary)
    Test_AssertEq(ocrBoundary[1].text . " " . ocrBoundary[2].text, "Left Right", "SortOcrWordsReadingOrder preserves Left-to-Right order across 10px boundary")

    cat := BattleCatalog_Load(true)
    pendDone := SB_GetPendingHourglassTasks(rCat.byId["RB_2"], {}, {"RB_2#tasks": true})
    Test_AssertEq(pendDone.pendingCount, 0, "RB_2 marked #tasks done with no RAM entry reports 0 pending")

    ; Eligibility for Random Hourglass tasks and v3 catalog upgrade trigger
    rCat.version := 4
    rCat.stepUpGroups := []
    rCat.eventGroups := []
    rGrp.openAt := "20261201060000"
    rGrp.closeAt := "20991231055959"
    rTargets := BattleConfig_GetTargetBattles(rCfg, rCat, "20261215120000")
    metaClearedNoTasks := {"flags": {"bt": {"value": true}}, "clearedSoloBattles": ["RB_1", "RB_2", "RB_3", "RB_4"]}
    metaClearedAllTasks := {"flags": {"bt": {"value": true}}, "clearedSoloBattles": ["RB_1", "RB_2", "RB_3", "RB_4", "RB_1#tasks", "RB_2#tasks", "RB_3#tasks", "RB_4#tasks"]}

    rCfg.farmRandomTasks := 1
    Test_AssertTrue(AccountEligibility_SoloBattlesEligibleWithContext(metaClearedNoTasks, rCfg, rCat, rTargets), "Random cleared without #tasks stays eligible when farmRandomTasks=1")
    Test_AssertTrue(!AccountEligibility_SoloBattlesEligibleWithContext(metaClearedAllTasks, rCfg, rCat, rTargets), "Random cleared with all #tasks done is ineligible when farmRandomTasks=1")

    rCfg.farmRandomTasks := 0
    Test_AssertTrue(!AccountEligibility_SoloBattlesEligibleWithContext(metaClearedNoTasks, rCfg, rCat, rTargets), "Random cleared without #tasks is ineligible when farmRandomTasks=0")

    rCatV3 := rCat.Clone()
    rCatV3.version := 3
    rCfg.farmRandomTasks := 1
    Test_AssertTrue(AccountEligibility_SoloBattlesEligibleWithContext(metaClearedAllTasks, rCfg, rCatV3, rTargets), "v3 catalog stays eligible when farmRandomTasks=1 to trigger v4 upgrade")
    rCfg.farmRandomTasks := 0
    Test_AssertTrue(!AccountEligibility_SoloBattlesEligibleWithContext(metaClearedAllTasks, rCfg, rCatV3, rTargets), "v3 catalog does not force upgrade when farmRandomTasks=0")

    ; Regression: SB_PrereqsMet ignores non-catalog and expired openConditions
    extCat := {byId: {"SU_ACTIVE": true}}
    extExpired := {"SU_EXPIRED": true}
    bExt := {openConditions: ["EXTERNAL_TUTORIAL_FLAG", "SU_EXPIRED"]}
    Test_AssertTrue(SB_PrereqsMet(bExt, {}, extCat, extExpired), "SB_PrereqsMet ignores external and expired openConditions")
    bReqActive := {openConditions: ["SU_ACTIVE"]}
    Test_AssertTrue(!SB_PrereqsMet(bReqActive, {}, extCat, extExpired), "SB_PrereqsMet still enforces active catalog prerequisite")
    Test_AssertTrue(SB_PrereqsMet(bReqActive, {"SU_ACTIVE": true}, extCat, extExpired), "SB_PrereqsMet passes when active catalog prerequisite is cleared")

    ; Regression: BattleConfig_GetSummaryLabel loads cfg when omitted and shows +HG tasks
    rCfg.enableRandom := 1
    rCfg.farmRandomTasks := 1
    BattleConfig_Save(rCfg)
    Test_AssertTrue(InStr(BattleConfig_GetSummaryLabel("", rCat), "+HG tasks") > 0, "GetSummaryLabel with empty cfg loads config and includes +HG tasks")

    FileRemoveDir, %g_TestBaseDir%, 1
    FileRemoveDir, %altBaseDir%, 1

    Test_SoloBattlesBalance()
}

Test_SoloBattlesBalance() {
    global g_TestBaseDir

    ; 1. ComputeTargets on real 3000-account Solo Battles distribution (2544 eligible, 456 completed, 9 instances)
    t9 := BattleBalance_ComputeTargets(2544, 456, 9)
    Test_AssertEq(t9.elig.Length(), 9, "ComputeTargets(2544,456,9) returns 9 eligible slots")
    Test_AssertEq(t9.comp.Length(), 9, "ComputeTargets(2544,456,9) returns 9 completed slots")
    sumE := 0, sumC := 0
    Loop, 9 {
        i := A_Index
        wantE := (i <= 6) ? 283 : 282
        wantC := (i <= 3 || i >= 7) ? 51 : 50
        wantT := (i <= 3) ? 334 : 333
        Test_AssertEq(t9.elig[i], wantE, "ComputeTargets(2544,456,9) elig[" . i . "]")
        Test_AssertEq(t9.comp[i], wantC, "ComputeTargets(2544,456,9) comp[" . i . "]")
        Test_AssertEq(t9.elig[i] + t9.comp[i], wantT, "ComputeTargets(2544,456,9) total[" . i . "]")
        sumE += t9.elig[i]
        sumC += t9.comp[i]
    }
    Test_AssertEq(sumE, 2544, "ComputeTargets(2544,456,9) eligible sum")
    Test_AssertEq(sumC, 456, "ComputeTargets(2544,456,9) completed sum")

    ; 2. Edge cases
    te1 := BattleBalance_ComputeTargets(0, 10, 3)
    Test_AssertEq(te1.elig[1] . "," . te1.elig[2] . "," . te1.elig[3], "0,0,0", "ComputeTargets(0,10,3) elig")
    Test_AssertEq(te1.comp[1] . "," . te1.comp[2] . "," . te1.comp[3], "4,3,3", "ComputeTargets(0,10,3) comp")

    te2 := BattleBalance_ComputeTargets(5, 0, 9)
    Test_AssertEq(te2.elig[1] . "," . te2.elig[5] . "," . te2.elig[6] . "," . te2.elig[9], "1,1,0,0", "ComputeTargets(5,0,9) elig spread")
    Test_AssertEq(te2.comp[1] . "," . te2.comp[9], "0,0", "ComputeTargets(5,0,9) comp all zero")

    te3 := BattleBalance_ComputeTargets(1, 1, 3)
    Test_AssertEq(te3.elig[1] . "," . te3.elig[2] . "," . te3.elig[3], "1,0,0", "ComputeTargets(1,1,3) elig")
    Test_AssertEq(te3.comp[1] . "," . te3.comp[2] . "," . te3.comp[3], "0,1,0", "ComputeTargets(1,1,3) comp staggered")

    ; 3. PlanMoves minimal-delta check on skewed 3-instance input
    ; inst 1: 5 elig, 0 comp | inst 2: 1 elig, 4 comp | inst 3: 0 elig, 2 comp
    ; total: 6 elig, 6 comp -> targets [2,2,2] elig, [2,2,2] comp -> 3 elig moves + 2 comp moves = 5 minimal moves
    eBy := [[], [], []]
    cBy := [[], [], []]
    Loop, 5
        eBy[1].Push({fileName: "e" . A_Index . ".xml", path: "p1\e" . A_Index . ".xml", deviceAccount: "de" . A_Index})
    eBy[2].Push({fileName: "e6.xml", path: "p2\e6.xml", deviceAccount: "de6"})
    Loop, 4
        cBy[2].Push({fileName: "c" . A_Index . ".xml", path: "p2\c" . A_Index . ".xml", deviceAccount: "dc" . A_Index})
    Loop, 2
        cBy[3].Push({fileName: "c" . (A_Index + 4) . ".xml", path: "p3\c" . (A_Index + 4) . ".xml", deviceAccount: "dc" . (A_Index + 4)})

    plan := BattleBalance_PlanMoves(eBy, cBy, 3)
    Test_AssertEq(plan.totalEligible, 6, "PlanMoves totalEligible=6")
    Test_AssertEq(plan.totalCompleted, 6, "PlanMoves totalCompleted=6")
    Test_AssertEq(plan.moves.Length(), 5, "PlanMoves produces exact minimal 5 moves (3 elig + 2 comp)")
    Test_AssertEq(eBy[1].Length(), 5, "PlanMoves does not mutate input eligByInst[1]")
    Test_AssertEq(cBy[2].Length(), 4, "PlanMoves does not mutate input compByInst[2]")

    simE := [5, 1, 0]
    simC := [0, 4, 2]
    for _, m in plan.moves {
        if (SubStr(m.fileName, 1, 1) = "e") {
            simE[m.srcInst]--
            simE[m.dstInst]++
        } else {
            simC[m.srcInst]--
            simC[m.dstInst]++
        }
    }
    Test_AssertEq(simE[1] . "," . simE[2] . "," . simE[3], "2,2,2", "PlanMoves balances eligible counts to 2,2,2")
    Test_AssertEq(simC[1] . "," . simC[2] . "," . simC[3], "2,2,2", "PlanMoves balances completed counts to 2,2,2")

    ; 4. End-to-end temp-dir test of BattleBalance_RebalanceSoloBattles + BattleBalance_WriteTextAtomic
    pid := DllCall("GetCurrentProcessId")
    tmpBase := A_Temp . "\ptcgpb_bm_bal_" . pid
    tmpSaved := tmpBase . "\Accounts\Saved"
    FileRemoveDir, %tmpBase%, 1
    FileCreateDir, % tmpBase . "\Helper"
    Loop, 3
        FileCreateDir, % tmpSaved . "\" . A_Index

    oldBase := g_TestBaseDir
    g_TestBaseDir := tmpBase
    WriteUtf8NoBom(tmpBase . "\Helper\battles_locale.json", BuildSampleCatalogJson("20991231", "20261201060000", "20991231055959", "Deck Balance"))
    balCat := BattleCatalog_Load(true)
    balCfg := BattleConfig_Default()
    balCfg.enableStepUp := 1
    balCfg.enableRandom := 1
    balCfg.enableEvent := 0
    balCfg.farmRandomTasks := 0
    balCfg.requireBT := 1
    balTargets := BattleConfig_GetTargetBattles(balCfg, balCat, "20261215120000")

    metaLookup := {}
    ; 6 eligible: e1..e5 in inst 1, e6 in inst 2
    eCleared := [[], ["SU_01"], ["RND_01"], ["SU_01", "RND_01"], ["SU_01", "SU_02"], ["SU_01", "SU_02", "RND_01"]]
    Loop, 6 {
        fn := "e" . A_Index . ".xml"
        inst := (A_Index <= 5) ? 1 : 2
        WriteUtf8NoBom(tmpSaved . "\" . inst . "\" . fn, "<map><string name=""deviceAccount"">dev_" . fn . "</string></map>")
        metaLookup[fn] := {"deviceAccount": "dev_" . fn, "flags": {"bt": {"value": true}}, "clearedSoloBattles": eCleared[A_Index]}
    }
    ; 6 completed: c1..c4 in inst 2 (c1 lacks BT, c2..c4 cleared all), c5..c6 in inst 3 (cleared all)
    Loop, 6 {
        fn := "c" . A_Index . ".xml"
        inst := (A_Index <= 4) ? 2 : 3
        WriteUtf8NoBom(tmpSaved . "\" . inst . "\" . fn, "<map><string name=""deviceAccount"">dev_" . fn . "</string></map>")
        if (A_Index = 1)
            metaLookup[fn] := {"deviceAccount": "dev_" . fn, "flags": {"bt": {"value": false}}, "clearedSoloBattles": []}
        else
            metaLookup[fn] := {"deviceAccount": "dev_" . fn, "flags": {"bt": {"value": true}}, "clearedSoloBattles": ["RND_01", "SU_01", "SU_02", "SU_03"]}
    }
    Loop, 3 {
        WriteUtf8NoBom(tmpSaved . "\" . A_Index . "\list.txt", "stale`n")
        WriteUtf8NoBom(tmpSaved . "\" . A_Index . "\list_current.txt", "stale`n")
    }

    eligRes := BattleBalance_RebalanceSoloBattles(3, tmpSaved, false, balCfg, balCat, balTargets, metaLookup, false)
    Test_AssertEq(eligRes, 6, "RebalanceSoloBattles returns exact eligible count 6")

    Loop, 3 {
        i := A_Index
        eCnt := 0, cCnt := 0
        Loop, Files, % tmpSaved . "\" . i . "\*.xml", F
        {
            if (BattleConfig_IsAccountEligibleWithContext(metaLookup[A_LoopFileName], balCfg, balCat, balTargets))
                eCnt++
            else
                cCnt++
        }
        Test_AssertEq(eCnt, 2, "RebalanceSoloBattles inst " . i . " has 2 eligible XMLs on disk")
        Test_AssertEq(cCnt, 2, "RebalanceSoloBattles inst " . i . " has 2 completed XMLs on disk")
        Test_AssertTrue(!FileExist(tmpSaved . "\" . i . "\list.txt"), "RebalanceSoloBattles removes stale list.txt on touched inst " . i)
        Test_AssertTrue(!FileExist(tmpSaved . "\" . i . "\list_current.txt"), "RebalanceSoloBattles removes stale list_current.txt on touched inst " . i)
    }

    atomicPath := tmpBase . "\balance_result.txt"
    Test_AssertTrue(BattleBalance_WriteTextAtomic(atomicPath, eligRes . "`n"), "BattleBalance_WriteTextAtomic returns true")
    FileRead, atomicVal, %atomicPath%
    Test_AssertEq(Trim(atomicVal, "`r`n "), "6", "BattleBalance_WriteTextAtomic writes exact value")

    g_TestBaseDir := oldBase
    FileRemoveDir, %tmpBase%, 1
}

; --- Minimal Test Environment & Dependency Stubs ---
class BMTestSessionStub {
    data := {}
    get(k) {
        return this.data.HasKey(k) ? this.data[k] : ""
    }
    set(k, v) {
        this.data[k] := v
    }
}

class BMTestBotConfigStub {
    data := {"deleteMethod": "Solo Battles", "folderPath": "", "setSpeed": 3}
    get(k) {
        return this.data.HasKey(k) ? this.data[k] : ""
    }
    set(k, v) {
        this.data[k] := v
    }
}

getScriptBaseFolder() {
    global g_TestBaseDir
    return g_TestBaseDir
}

Prof_Scope(p*) {
    return ""
}
LogInfo(p*) {
    return
}
LogWarn(p*) {
    return
}
LogError(p*) {
    return
}
LogDebug(p*) {
    return
}
LogTrace(p*) {
    return
}
ShouldLog(p*) {
    return false
}
CreateStatusMessage(p*) {
    return
}
writeLastActivityEpoch(p*) {
    return
}
adbWriteRaw(p*) {
    return ""
}
adbSwipe(p*) {
    return
}
SetGameSpeed(p*) {
    return
}
SetConfiguredGameSpeed(p*) {
    return
}
closePTCGPApp() {
    return
}
startPTCGPApp() {
    return
}
waitForAppBootScreen() {
    return
}
getPTCGPAppPid() {
    return "1234"
}
FixPTCGPAppUserPreferencesOwnership() {
    return
}
IsTitleWelcomeScreen() {
    return false
}
TapToStartFromWelcome() {
    return
}
FindOrLoseImage(p*) {
    return false
}
FindImageAndClick(p*) {
    return false
}
RapidOcr_TagFromClientLang() {
    return "en"
}
RapidOcr_Run(p*) {
    return []
}
AdbAddress() {
    return "127.0.0.1:16641"
}
RefreshPtcgpbBattleCatalog(p*) {
    return false
}
GetPtcgpbSoloBattleStatus(p*) {
    return {ok: false}
}
RunPtcgpbBattleFast(p*) {
    return {ok: false}
}
BTT_GrabWindowBitmap() {
    return ""
}
BTT_DevShot() {
    return ""
}
BTT_DevRgb(cap, x, y, ByRef r, ByRef g, ByRef b) {
    r := 0, g := 0, b := 0
    return false
}
BTT_DevTap(p*) {
    return
}
BTT_Tap(p*) {
    return
}
BTT_BlindTap(p*) {
    return
}
BTT_Match(p*) {
    return false
}
BTT_StableMatch(p*) {
    return false
}
BTT_PrepScreenOpen(p*) {
    return false
}
BTT_DeckModalOpen(p*) {
    return false
}
BTT_DeckEditorOpen(p*) {
    return false
}
BTT_RentalTabActive() {
    return false
}
BTT_BattleMenuButtonVisible() {
    return false
}
BTT_PostDefeatToastOpen(p*) {
    return false
}
BTT_DefeatScreenOpen(p*) {
    return false
}
BTT_DismissCommunityTut() {
    return true
}
BTT_ReturnHomeFromBattle() {
    return false
}
BTT_SelectFirstRentalDeck() {
    return false
}
getMuMuFolder(p*) {
    return ""
}
MuMuFindAdbPath(p*) {
    return ""
}
MuMuResolveFolder(p*) {
    return ""
}
MuMu_FindOnlineAdbSerial(p*) {
    return ""
}
MuMu_EnsureAdbRoot(p*) {
    return false
}
MuMu_EnsurePtcgpbHelper(p*) {
    return false
}
EnsurePTCGPBHelperInstalled() {
    return false
}
ExtractAllAccountMetadataFromDirectory(p*) {
    return {}
}
RunCardDB(p*) {
    return false
}
ReadAccountPackCount(p*) {
    return 0
}
ReadAccountLastLogin(p*) {
    return ""
}
ReadAccountShinedust(p*) {
    return 0
}
AccountInject(p*) {
    return false
}
CheckPack(p*) {
    return 0
}
DoWonderPickOnly(p*) {
    return {picked: 0, exhausted: false}
}
InjectAccountFromFile(p*) {
    return false
}
getAccountFromFile(p*) {
    return ""
}
getMuMuHwnd(p*) {
    return 0
}
MuMuBias() {
    return 0
}
ImageFrameCache_Invalidate() {
    return
}
ImageFrameCache_Get(p*) {
    return 0
}
ImageSearchClient(p*) {
    return 0
}
Gdip_GetImageDimensions(p, ByRef w, ByRef h) {
    w := 0, h := 0
}
Gdip_LockBits(p, x, y, w, h, ByRef s, ByRef sc, ByRef bd) {
    return 1
}
Gdip_UnlockBits(p, bd) {
    return
}
Gdip_DisposeImage(p) {
    return
}
Gdip_CreateBitmapFromHBITMAP(hbm) {
    return 0
}
Gdip_CreateHBITMAPFromBitmap(pBitmap) {
    return 0
}
DeleteObject(hObject) {
    return 1
}
adbClick(p*) {
    return
}
adbClick_wbb(p*) {
    return
}
adbSwipe_wbb(p*) {
    return
}
adbInputEvent(p*) {
    return
}
adbTakeScreenshot(p*) {
    return
}
Coordinate(p*) {
    return {x: 0, y: 0}
}
Delay(p*) {
    return
}
DelayH(p*) {
    return
}
GoToMain() {
    return
}
TerminateHelper() {
    return
}
StartPTCGP() {
    return
}
LogUserAction(p*) {
    return
}
AutoSizeListViewColumns(p*) {
    return
}

clearMissionCache(p*) {
    return
}
DeviceAccountCache_Invalidate(p*) {
    return
}
generateStatusText(p*) {
    return ""
}
GetDeviceAccountFromXML(p*) {
    return ""
}
GetVRAMByScriptName(p*) {
    return 0
}
LogToDiscord(p*) {
    return
}
Screenshot(p*) {
    return ""
}
SetPackFavorite(p*) {
    return
}
startPTCGPApp_ApplyMetadataLanguage(p*) {
    return
}
updateTotalTime(p*) {
    return
}
waitadb(p*) {
    return
}

RunAllTests()

if (g_TestFailures > 0) {
    Test_WriteErr("Test-BattleManager FAILED: " . g_TestFailures . "/" . g_TestTotal . " assertions failed`n")
    ExitApp, 1
}
Test_WriteOut("Test-BattleManager PASS: " . g_TestTotal . "/" . g_TestTotal . " assertions passed`n")
ExitApp, 0

#Include %A_ScriptDir%\..\Scripts\Include\UiTheme.ahk
#Include %A_ScriptDir%\..\Scripts\Include\BattleManager.ahk
