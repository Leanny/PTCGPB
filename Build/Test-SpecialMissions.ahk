#NoEnv
SetBatchLines, -1

global session := new TestSessionStub()
global botConfig := new TestBotConfigStub()
global receivedGiftOnly := false
global g_TestBaseDir := ""
global g_TestFailures := 0
global g_TestTotal := 0

#Include %A_ScriptDir%\..\Scripts\Include\StringCompare.ahk
#Include %A_ScriptDir%\..\Scripts\Include\SpecialEvent.ahk
#Include %A_ScriptDir%\..\Scripts\Include\AccountMetadata.ahk
#Include %A_ScriptDir%\..\Scripts\Include\BotMissions.ahk
#Include %A_ScriptDir%\..\Scripts\Include\BotPackOpening.ahk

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

RunAllTests() {
    global g_TestBaseDir, g_TestFailures, g_TestTotal

    ; --- 1. OCR List Tile Grouping & Fuzzy Title Match ---
    words := []
    words.Push({text: "Recommended Missions", x: 180, y: 180, w: 180, h: 20}) ; straddles center gutter [262..282] -> skipped
    words.Push({text: "1 ★* Card+", x: 30, y: 240, w: 140, h: 22})
    words.Push({text: "10", x: 110, y: 266, w: 28, h: 18}) ; background Pokeball digit noise -> skipped
    words.Push({text: "Guaranteed Boo.0", x: 30, y: 268, w: 190, h: 22}) ; truncated ellipsis ".0" -> stripped & merged
    words.Push({text: "4 days left", x: 30, y: 295, w: 80, h: 16}) ; timer pill -> skipped
    words.Push({text: "2/5", x: 200, y: 295, w: 30, h: 16}) ; counter -> skipped
    tiles := Missions_GroupListTiles(words)
    Test_AssertEq(tiles.Length(), 1, "GroupListTiles merges two-line title and drops noise")
    tileText := (tiles.Length() >= 1) ? tiles[1].text : ""
    Test_AssertTrue(InStr(tileText, "Guaranteed Boo") > 0 && !InStr(tileText, ".0") && !InStr(tileText, "10"), "GroupListTiles stripped .0 and 10")
    Test_AssertTrue(Missions_TitleMatch(tileText, "1 ★+ Card Guaranteed Booster Pack Missions", true), "TitleMatch matches 1-star Guaranteed Booster Pack Missions after OCR noise")
    Test_AssertTrue(Missions_TitleMatch("Card+ Guaranteed Booster", "1 ★+ Card Guaranteed Booster Pack Missions", true), "TitleMatch handles dropped leading digit/symbol prefix")
    Test_AssertTrue(!Missions_TitleMatch("Wonder Pick Event 2", "Wonder Pick Event", true), "TitleMatch rejects extra trailing digit")
    Test_AssertTrue(!Missions_TitleMatch("Part 1 Missions", "Part 2 Missions", true), "TitleMatch rejects mismatched non-trailing digit")
    Test_AssertTrue(!Missions_TitleMatch("Wonder Pick Event", "Wonder Pick Event 2", false), "Strict header TitleMatch rejects missing digit")
    Test_AssertTrue(Missions_TitleMatch("Card Guaranteed Booster Pack Missions", "1 ★+ Card Guaranteed Booster Pack Missions", false), "Strict header TitleMatch allows dropped leading rarity digit")
    Test_AssertTrue(Missions_TitleMatch("Card Guaranteed Booster Pack Missions 2", "1 ★+ Card Guaranteed Booster Pack Missions 2", false), "Strict header TitleMatch allows dropped leading digit with second number")
    Test_AssertTrue(Missions_TitleMatch("Part 1", "Part 1 Missions", true), "TitleMatch allows truncated mid-title number")

    ; --- 1a. AccountMetadata cleared: 1 round-trip ---
    clrBase := AccountMetadata_NewAccount("1", "a.xml")
    clrBase["flags"]["T"] := AccountMetadata_NewFlag(1, "20261201000000", "20261206000000")
    clrPatch := AccountMetadata_NewAccount("1", "a.xml")
    clrPatch["flags"]["T"] := AccountMetadata_NewFlag(0)
    clrPatch["flags"]["T"]["cleared"] := 1
    clrTemp := AccountMetadata_MergeAccount(AccountMetadata_NewAccount("1", "a.xml"), clrPatch, true)
    Test_AssertEq(clrTemp["flags"]["T"]["cleared"], 1, "MergeAccount(preserveCleared=true) preserves cleared flag for temp store")
    clrTempJson := AccountMetadata_SerializeAccount(clrTemp)
    Test_AssertTrue(InStr(clrTempJson, """cleared"": 1") > 0, "SerializeAccount emits cleared: 1 when cleared flag is set")
    clrPerm := AccountMetadata_MergeAccount(clrBase, clrTemp, false)
    Test_AssertEq(clrPerm["flags"]["T"]["value"], 0, "MergeAccount clears existing flag when cleared: 1 is present")
    Test_AssertEq(clrPerm["flags"]["T"]["cleared"], "", "MergeAccount(preserveCleared=false) drops cleared marker from permanent record")
    clrReSet := AccountMetadata_NewAccount("1", "a.xml")
    clrReSet["flags"]["T"] := AccountMetadata_NewFlag(1, "20261207000000", "20261212000000")
    clrReSet["flags"]["T"]["cleared"] := 1
    clrReMerged := AccountMetadata_MergeAccount(clrBase, clrReSet, false)
    Test_AssertEq(clrReMerged["flags"]["T"]["value"], 1, "MergeAccount preserves value=1 even if stale cleared=1 exists")

    ; --- 1b. Multilingual / CJK timer pills skipped without dropping "30 Days of Gifts" ---
    mlWords := []
    mlWords.Push({text: "30 Days of Gifts", x: 30, y: 240, w: 190, h: 22})
    mlWords.Push({text: "① 08 hr 01 min", x: 30, y: 268, w: 110, h: 16})
    mlWords.Push({text: "30日プレゼント", x: 30, y: 360, w: 170, h: 22})
    mlWords.Push({text: "12時間 30分", x: 30, y: 388, w: 95, h: 16})
    mlWords.Push({text: "30天禮物", x: 30, y: 480, w: 130, h: 22})
    mlWords.Push({text: "12小時 30分鐘", x: 30, y: 508, w: 105, h: 16})
    mlWords.Push({text: "30일 선물", x: 300, y: 240, w: 130, h: 22})
    mlWords.Push({text: "3일 남음", x: 300, y: 268, w: 80, h: 16})
    mlWords.Push({text: "30 giorni di regali", x: 300, y: 360, w: 190, h: 22})
    mlWords.Push({text: "3 giorni rimasti", x: 300, y: 388, w: 110, h: 16})
    mlWords.Push({text: "3日", x: 300, y: 480, w: 40, h: 16})
    mlWords.Push({text: "3天", x: 300, y: 504, w: 40, h: 16})
    mlTiles := Missions_GroupListTiles(mlWords)
    Test_AssertEq(mlTiles.Length(), 5, "Multilingual GroupListTiles keeps all 5 day-count titles and drops CJK/circled timers")
    mlJoined := ""
    for _, mt in mlTiles
        mlJoined .= "|" . mt.text
    Test_AssertTrue(InStr(mlJoined, "30 Days of Gifts") > 0 && InStr(mlJoined, "30日プレゼント") > 0 && InStr(mlJoined, "30天禮物") > 0 && InStr(mlJoined, "30일 선물") > 0 && InStr(mlJoined, "30 giorni di regali") > 0, "All 5 localized 30-day event titles preserved")
    Test_AssertTrue(!InStr(mlJoined, "08 hr") && !InStr(mlJoined, "12時間") && !InStr(mlJoined, "12小時") && !InStr(mlJoined, "남음") && !InStr(mlJoined, "giorni rimasti") && !InStr(mlJoined, "3日") && !InStr(mlJoined, "3天"), "All CJK, IT, and circled-digit timer pills stripped")

    ; --- 2. SpecialEvent_LoadMissionsLocaleCatalog mtime reload + Missions_GetThanksRemaining ---
    g_TestBaseDir := A_Temp . "\ptcgpb_test_" . DllCall("GetCurrentProcessId")
    helperDir := g_TestBaseDir . "\Helper"
    FileRemoveDir, %g_TestBaseDir%, 1
    FileCreateDir, %helperDir%
    catPath := helperDir . "\missions_locale.json"

    json1 := "{""version"": 2, ""extractedAt"": ""2026-12-13 10:00:00"", ""groups"": {"
    json1 .= """MISSION_DESC_GROUP_0099"": {""id"": ""MISSION_DESC_GROUP_0099"", ""num"": 99, "
    json1 .= """titles"": {""en_US"": ""Alpha Event""}, ""indexTitles"": {""en_US"": ""Alpha Event""}, "
    json1 .= """masterGroupId"": ""MI_GR_ALPHA"", ""category"": 40, ""isPermanent"": 0, "
    json1 .= """missionsByKind"": {""thanks"": [""MI_AC_T1""]}, ""thanksMaxCount"": 5"
    json1 .= "}}}"
    f1 := FileOpen(catPath, "w", "UTF-8")
    f1.Write(json1)
    f1.Close()

    cat1 := SpecialEvent_LoadMissionsLocaleCatalog()
    Test_AssertTrue(IsObject(cat1) && IsObject(cat1.byId) && cat1.byId.HasKey("MISSION_DESC_GROUP_0099"), "Initial catalog loads MISSION_DESC_GROUP_0099")
    Test_AssertEq(cat1.byId["MISSION_DESC_GROUP_0099"].enTitle, "Alpha Event", "Initial catalog title is Alpha Event")

    Sleep, 1200 ; ensure mtime differs on Windows NTFS/FAT timestamp resolution
    json2 := StrReplace(json1, "Alpha Event", "Beta Event")
    f2 := FileOpen(catPath, "w", "UTF-8")
    f2.Write(json2)
    f2.Close()
    ; Explicitly bump LastWriteTime via touch if needed (Sleep 1.2s already advances FILETIME, force distinct seconds)
    FileSetTime, 20261214010102, %catPath%, M

    cat2 := SpecialEvent_LoadMissionsLocaleCatalog()
    Test_AssertTrue(IsObject(cat2) && IsObject(cat2.byId) && cat2.byId.HasKey("MISSION_DESC_GROUP_0099"), "Reloaded catalog keeps group after mtime change")
    Test_AssertEq(cat2.byId["MISSION_DESC_GROUP_0099"].enTitle, "Beta Event", "Catalog auto-reloads when missions_locale.json mtime changes")

    ev := new SpecialEvent("Alpha", "20991231", "055959", "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_0099", "", "", "MI_GR_ALPHA", "any", 1, 1, 0, 0, 1, 1)
    hcProg := {ok: true, hasStatus: true, incompleteByGroup: {MI_GR_ALPHA: ["MI_AC_T1"]}, progressById: {MI_AC_T1: {current: 2, target: 5}}}
    Test_AssertEq(Missions_GetThanksRemaining(ev, hcProg), 3, "GetThanksRemaining uses PROG 2/5 -> 3")

    hcDone := {ok: true, hasStatus: true, incompleteByGroup: {MI_GR_ALPHA: ["MI_AC_T1"]}, progressById: {MI_AC_T1: {current: 5, target: 5}}}
    Test_AssertEq(Missions_GetThanksRemaining(ev, hcDone), 0, "GetThanksRemaining 5/5 -> 0")

    hcNoProg := {ok: true, hasStatus: true, incompleteByGroup: {MI_GR_ALPHA: ["MI_AC_T1"]}, progressById: {}}
    Test_AssertEq(Missions_GetThanksRemaining(ev, hcNoProg), 5, "GetThanksRemaining without PROG falls back to thanksMaxCount=5")

    FileRemoveDir, %g_TestBaseDir%, 1

    ; --- 3. ReceiveGift_AnalyzePresents batch & empty analysis ---
    pi10 := {ok: true, partial: false, items: [{kind: "pack", id: "PK_A", amount: 10, empty: false}]}
    a10 := ReceiveGift_AnalyzePresents(pi10)
    Test_AssertTrue(a10.hasClaimable && a10.singleBatchPacks, "10 packs single expansion -> singleBatchPacks=true")

    pi11 := {ok: true, partial: false, items: [{kind: "pack", id: "PK_A", amount: 11, empty: false}]}
    a11 := ReceiveGift_AnalyzePresents(pi11)
    Test_AssertTrue(a11.hasClaimable && !a11.singleBatchPacks, "11 packs same expansion -> singleBatchPacks=false")

    pi2x5 := {ok: true, partial: false, items: [{kind: "pack", id: "PK_A", amount: 5, empty: false}, {kind: "pack", id: "PK_B", amount: 5, empty: false}]}
    a2x5 := ReceiveGift_AnalyzePresents(pi2x5)
    Test_AssertTrue(a2x5.hasClaimable && a2x5.singleBatchPacks && a2x5.distinctPackIdCount = 2, "2 distinct expansions x 5 -> singleBatchPacks=true")

    piOther := {ok: true, partial: false, items: [{kind: "item", id: "PACK_HG", amount: 12, empty: false}]}
    aOther := ReceiveGift_AnalyzePresents(piOther)
    Test_AssertTrue(aOther.hasClaimable && aOther.packCount = 0 && aOther.otherClaimableCount = 1, "Non-pack gift only -> hasClaimable=true packCount=0")

    piEmpty := {ok: true, partial: false, items: [{kind: "pack", id: "PK_A", amount: 0, empty: true}]}
    aEmpty := ReceiveGift_AnalyzePresents(piEmpty)
    Test_AssertTrue(!aEmpty.hasClaimable && aEmpty.emptyCount = 1, "Empty flag entry -> emptyCount=1 hasClaimable=false")

    ; --- 4. AccountMetadata_ResetEventInAccount per-event reset ---
    accReset := {"specialEvents": {"evA": {"done": 1}, "evB": {"done": 1}}, "flags": {"X": {"value": 1, "validUntil": "20990101000000"}}}
    didReset := AccountMetadata_ResetEventInAccount(accReset, "evA")
    Test_AssertTrue(didReset, "ResetEventInAccount returns true when target event exists")
    Test_AssertTrue(!accReset["specialEvents"].HasKey("evA"), "ResetEventInAccount removes target event entry")
    Test_AssertTrue(accReset["specialEvents"].HasKey("evB") && accReset["specialEvents"]["evB"]["done"] = 1, "ResetEventInAccount preserves other events")
    Test_AssertTrue(accReset["flags"]["X"]["value"] = 0 && accReset["flags"]["X"]["validUntil"] = "", "ResetEventInAccount clears X flag and validUntil")

    accOtherOnly := {"specialEvents": {"evB": {"done": 1}}, "flags": {"X": {"value": 1, "validUntil": "20990101000000"}}}
    didOtherReset := AccountMetadata_ResetEventInAccount(accOtherOnly, "evA")
    Test_AssertTrue(!didOtherReset, "ResetEventInAccount returns false when event is absent")
    Test_AssertTrue(accOtherOnly["specialEvents"].HasKey("evB") && accOtherOnly["flags"]["X"]["value"] = 1, "Absent event leaves other events and X flag intact")

    ; --- 5. Missions_IsEventMissingAndDone ---
    g_TestBaseDir := A_Temp . "\ptcgpb_test_missing_" . DllCall("GetCurrentProcessId")
    helperDir5 := g_TestBaseDir . "\Helper"
    FileRemoveDir, %g_TestBaseDir%, 1
    FileCreateDir, %helperDir5%
    catPath5 := helperDir5 . "\missions_locale.json"

    json5 := "{""version"": 2, ""extractedAt"": ""2026-12-15 10:00:00"", ""groups"": {"
    json5 .= """MISSION_DESC_GROUP_0101"": {""id"": ""MISSION_DESC_GROUP_0101"", ""num"": 101, ""titles"": {""en_US"": ""Miss Ok""}, ""indexTitles"": {""en_US"": ""Miss Ok""}, ""masterGroupId"": ""MI_GR_MISS_OK"", ""category"": 40, ""isPermanent"": 0, ""openAt"": ""20260101060000"", ""waveOpens"": [""20260101060000""]},"
    json5 .= """MISSION_DESC_GROUP_0102"": {""id"": ""MISSION_DESC_GROUP_0102"", ""num"": 102, ""titles"": {""en_US"": ""Miss Perm""}, ""indexTitles"": {""en_US"": ""Miss Perm""}, ""masterGroupId"": ""MI_GR_MISS_PERM"", ""category"": 30, ""isPermanent"": 1, ""openAt"": ""20260101060000"", ""waveOpens"": [""20260101060000""]},"
    json5 .= """MISSION_DESC_GROUP_0103"": {""id"": ""MISSION_DESC_GROUP_0103"", ""num"": 103, ""titles"": {""en_US"": ""Miss Future""}, ""indexTitles"": {""en_US"": ""Miss Future""}, ""masterGroupId"": ""MI_GR_MISS_FUTURE"", ""category"": 40, ""isPermanent"": 0, ""openAt"": ""20990101060000"", ""waveOpens"": [""20990101060000""]},"
    json5 .= """MISSION_DESC_GROUP_0104"": {""id"": ""MISSION_DESC_GROUP_0104"", ""num"": 104, ""titles"": {""en_US"": ""Miss Wave""}, ""indexTitles"": {""en_US"": ""Miss Wave""}, ""masterGroupId"": ""MI_GR_MISS_WAVE"", ""category"": 40, ""isPermanent"": 0, ""openAt"": ""20260101060000"", ""waveOpens"": [""20260101060000"", ""20990201060000""]}"
    json5 .= "}}"
    f5 := FileOpen(catPath5, "w", "UTF-8")
    f5.Write(json5)
    f5.Close()
    SpecialEvent_LoadMissionsLocaleCatalog(true)

    now5 := "20261215120000"
    completeGroups := {}
    completeGroups["MI_GR_2612000_DAILY_01"] := {claimable: 0, incomplete: 0, completed: 5}
    Loop, 5
        completeGroups["MI_GR_260" . A_Index . "000_THEME_01"] := {claimable: 0, incomplete: 1, completed: 1}
    Loop, 4
        completeGroups["MI_GR_260" . A_Index . "000_ZUKAN_01"] := {claimable: 0, incomplete: 0, completed: 3}
    claimsComplete := {ok: true, hasStatus: true, groupStatus: completeGroups, byGroup: {}}

    claimsPartial1 := {ok: true, hasStatus: true, groupStatus: {MI_GR_OTHER: {claimable: 0, incomplete: 0, completed: 1}}, byGroup: {}}

    noDailyGroups := {}
    Loop, 6
        noDailyGroups["MI_GR_260" . A_Index . "000_THEME_01"] := {claimable: 0, incomplete: 1, completed: 1}
    Loop, 4
        noDailyGroups["MI_GR_260" . A_Index . "000_ZUKAN_01"] := {claimable: 0, incomplete: 0, completed: 3}
    claimsNoDaily := {ok: true, hasStatus: true, groupStatus: noDailyGroups, byGroup: {}}

    fewAnchorGroups := {}
    fewAnchorGroups["MI_GR_2612000_DAILY_01"] := {claimable: 0, incomplete: 0, completed: 5}
    Loop, 4
        fewAnchorGroups["MI_GR_260" . A_Index . "000_THEME_01"] := {claimable: 0, incomplete: 1, completed: 1}
    Loop, 5
        fewAnchorGroups["MI_GR_MISC_" . A_Index] := {claimable: 0, incomplete: 0, completed: 1}
    claimsTooFewAnchors := {ok: true, hasStatus: true, groupStatus: fewAnchorGroups, byGroup: {}}

    claimsFlagFalse := {ok: true, hasStatus: true, groupStatus: completeGroups, byGroup: {}, isCompleteSnapshot: false}
    claimsEmpty := {ok: true, hasStatus: true, groupStatus: {}, byGroup: {}}
    presentGroups := completeGroups.Clone()
    presentGroups["MI_GR_MISS_OK"] := {claimable: 0, incomplete: 1, completed: 0}
    claimsPresent := {ok: true, hasStatus: true, groupStatus: presentGroups, byGroup: {}}

    evMissOk := new SpecialEvent("MissOk", "20991231", "055959", "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_0101", "", "", "MI_GR_MISS_OK", "any", 1, 1, 0, 0, 0, 1)
    evMissPerm := new SpecialEvent("MissPerm", "20991231", "055959", "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_0102", "", "", "MI_GR_MISS_PERM", "any", 1, 1, 0, 0, 0, 1)
    evMissFuture := new SpecialEvent("MissFuture", "20991231", "055959", "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_0103", "", "", "MI_GR_MISS_FUTURE", "any", 1, 1, 0, 0, 0, 1)
    evMissWave := new SpecialEvent("MissWave", "20991231", "055959", "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_0104", "", "", "MI_GR_MISS_WAVE", "any", 1, 1, 0, 0, 0, 1)

    Test_AssertTrue(Missions_IsCompleteRamSnapshot(claimsComplete), "Complete 10-group anchored snapshot -> true")
    Test_AssertTrue(Missions_IsDailyMasterGroupId("MI_GR_2612000_DAILY_01"), "Daily matcher accepts _DAILY_")
    Test_AssertTrue(Missions_IsDailyMasterGroupId("MI_GR_2612000_DRDAILY_01"), "Daily matcher accepts _DRDAILY_")
    Test_AssertTrue(!Missions_IsDailyMasterGroupId("MI_GR_2612000_NEWYEAR_01"), "Daily matcher rejects _NEWYEAR_")
    drDailyGroups := {}
    drDailyGroups["MI_GR_2612000_DRDAILY_01"] := {claimable: 3, incomplete: 8, completed: 0}
    Loop, 5
        drDailyGroups["MI_GR_260" . A_Index . "000_THEME_01"] := {claimable: 0, incomplete: 1, completed: 1}
    Loop, 4
        drDailyGroups["MI_GR_260" . A_Index . "000_ZUKAN_01"] := {claimable: 0, incomplete: 0, completed: 3}
    claimsDrDaily := {ok: true, hasStatus: true, groupStatus: drDailyGroups, byGroup: {}}
    Test_AssertTrue(Missions_IsCompleteRamSnapshot(claimsDrDaily), "Complete 10-group snapshot with _DRDAILY_ anchor -> true")
    drDailyFilterClaims := {ok: true, hasStatus: true, groupStatus: drDailyGroups, byGroup: {"MI_GR_2612000_DRDAILY_01": ["MI_AC_2612000_05_01", "MI_AC_2612000_05_02", "MI_AC_2612000_05_03"]}}
    tClaimDaily := true, tSpecialDone := true, tDailyGid := "", tDailyItems := ""
    Missions_ApplyHelperClaimsFilter(drDailyFilterClaims, tClaimDaily, false, tSpecialDone, {}, tDailyGid, tDailyItems)
    Test_AssertTrue(tClaimDaily, "Helper filter keeps claimDaily=true for _DRDAILY_")
    Test_AssertEq(tDailyGid, "MI_GR_2612000_DRDAILY_01", "Helper filter resolves _DRDAILY_ master group ID")
    Test_AssertEq(IsObject(tDailyItems) ? tDailyItems.Length() : 0, 3, "Helper filter returns 3 _DRDAILY_ claimable items")
    Test_AssertTrue(!Missions_IsCompleteRamSnapshot(claimsNoDaily), "Snapshot without _DAILY_ anchor -> false")
    Test_AssertTrue(!Missions_IsCompleteRamSnapshot(claimsTooFewAnchors), "Snapshot with <5 THEME/ZUKAN anchors -> false")
    Test_AssertTrue(!Missions_IsCompleteRamSnapshot(claimsFlagFalse), "Snapshot with isCompleteSnapshot=false -> false")
    Test_AssertTrue(Missions_IsEventMissingAndDone(evMissOk, claimsComplete, now5), "Missing open event without future waves + complete anchored snapshot -> true")
    Test_AssertTrue(!Missions_IsEventMissingAndDone(evMissOk, claimsPartial1, now5), "Missing event with only 1 unanchored group -> false")
    Test_AssertTrue(!Missions_IsEventMissingAndDone(evMissOk, claimsNoDaily, now5), "Missing event without _DAILY_ group -> false")
    Test_AssertTrue(!Missions_IsEventMissingAndDone(evMissOk, claimsTooFewAnchors, now5), "Missing event with <5 THEME/ZUKAN anchors -> false")
    Test_AssertTrue(!Missions_IsEventMissingAndDone(evMissOk, claimsFlagFalse, now5), "Missing event with isCompleteSnapshot=false -> false")
    Test_AssertTrue(!Missions_IsEventMissingAndDone(evMissPerm, claimsComplete, now5), "Missing permanent event -> false")
    Test_AssertTrue(!Missions_IsEventMissingAndDone(evMissFuture, claimsComplete, now5), "Missing future openAt event -> false")
    Test_AssertTrue(!Missions_IsEventMissingAndDone(evMissWave, claimsComplete, now5), "Missing event with future waveOpens -> false")
    Test_AssertTrue(!Missions_IsEventMissingAndDone(evMissOk, claimsEmpty, now5), "Empty groupStatus -> false")
    Test_AssertTrue(!Missions_IsEventMissingAndDone(evMissOk, claimsPresent, now5), "Event present in groupStatus -> false")

    FileRemoveDir, %g_TestBaseDir%, 1

    ; --- 6. Missions_ResolveRewardCardPack ---
    g_TestBaseDir := A_Temp . "\ptcgpb_test_cardmap_" . DllCall("GetCurrentProcessId")
    helperDir6 := g_TestBaseDir . "\Helper"
    FileRemoveDir, %g_TestBaseDir%, 1
    FileCreateDir, %helperDir6%
    cmPath6 := helperDir6 . "\cardmap.json"
    cmJson6 := "{""PK_90_013980_00"": {""CollectionNumber"": 12, ""ExpansionID"": ""PROMO-C""}}"
    f6 := FileOpen(cmPath6, "w", "UTF-8")
    f6.Write(cmJson6)
    f6.Close()
    Test_AssertEq(Missions_ResolveRewardCardPack(["PK_90_013980_00"]), "PROMO-C", "ResolveRewardCardPack resolves promo ExpansionID from cardmap")
    Test_AssertEq(Missions_ResolveRewardCardPack(["UNKNOWN_CARD_999"]), "Mission", "ResolveRewardCardPack falls back to Mission for unknown cards")
    FileRemoveDir, %g_TestBaseDir%, 1

    ; --- 7. Missions_MatchLandedHeaderTarget & Missions_HeaderMatches ---
    targets7 := []
    targets7.Push({kind: "daily", id: "Daily Missions", header: "Daily Missions", indexTitle: "Daily"})
    targets7.Push({kind: "special", id: "HolidayEvent", header: "Holiday Missions", indexTitle: "Holiday Missions", obj: ""})
    targets7.Push({kind: "special", id: "Pika1", header: "Pika-Pika Missions", indexTitle: "Pika-Pika Missions", obj: ""})
    targets7.Push({kind: "special", id: "Pika2", header: "Pika-Pika Missions 2", indexTitle: "Pika-Pika Missions 2", obj: ""})

    mDaily7 := Missions_MatchLandedHeaderTarget({joined: "Daily Missions", lines: ["Daily Missions"]}, targets7)
    Test_AssertEq(IsObject(mDaily7) ? mDaily7.id : "", "Daily Missions", "Landed header Daily Missions matches daily target")

    mHoliday7 := Missions_MatchLandedHeaderTarget({joined: "Holiday Missions", lines: ["Holiday Missions"]}, targets7)
    Test_AssertEq(IsObject(mHoliday7) ? mHoliday7.id : "", "HolidayEvent", "Landed header Holiday Missions matches HolidayEvent target")

    mOther7 := Missions_MatchLandedHeaderTarget({joined: "Dex Missions", lines: ["Dex Missions"]}, targets7)
    Test_AssertTrue(!IsObject(mOther7), "Landed non-target Dex Missions returns empty")

    mPika2 := Missions_MatchLandedHeaderTarget({joined: "Pika-Pika Missions 2", lines: ["Pika-Pika Missions 2"]}, targets7)
    Test_AssertEq(IsObject(mPika2) ? mPika2.id : "", "Pika2", "Exact normalized match prefers Pika-Pika Missions 2 over Pika-Pika Missions")

    mNoisy7 := Missions_MatchLandedHeaderTarget({joined: "12d left Holiday Missions", lines: ["12d left", "Holiday Missions"]}, targets7)
    Test_AssertEq(IsObject(mNoisy7) ? mNoisy7.id : "", "HolidayEvent", "Multi-line header with noise still matches Holiday Missions")

    mEmpty7 := Missions_MatchLandedHeaderTarget("", targets7)
    Test_AssertTrue(!IsObject(mEmpty7), "Empty header returns empty")

    ; --- 8. AutoBattle Step-Up #1 catalog, remaining counts & BT=1 gating ---
    g_TestBaseDir := A_Temp . "\ptcgpb_test_battle_" . DllCall("GetCurrentProcessId")
    helperDir8 := g_TestBaseDir . "\Helper"
    FileRemoveDir, %g_TestBaseDir%, 1
    FileCreateDir, %helperDir8%
    catPath8 := helperDir8 . "\missions_locale.json"
    json8 := "{""version"": 3, ""extractedAt"": ""2026-12-16 14:00:00"", ""groups"": {"
    json8 .= """MISSION_DESC_GROUP_0200"": {""id"": ""MISSION_DESC_GROUP_0200"", ""num"": 200, "
    json8 .= """titles"": {""en_US"": ""Battle Test Event""}, ""indexTitles"": {""en_US"": ""Battle Test Event""}, "
    json8 .= """masterGroupId"": ""MI_GR_BTEST"", ""category"": 40, ""isPermanent"": 0, "
    json8 .= """missionsByKind"": {""login"": [""M_L1""], ""battle_play"": [""M_P1"", ""M_P2""], ""battle_win"": [""M_W1""]}, "
    json8 .= """battlePlayMaxCount"": 5, ""battleWinMaxCount"": 3"
    json8 .= "}}}"
    f8 := FileOpen(catPath8, "w", "UTF-8")
    f8.Write(json8)
    f8.Close()

    cat8 := SpecialEvent_LoadMissionsLocaleCatalog(true)
    Test_AssertTrue(IsObject(cat8) && cat8.byId.HasKey("MISSION_DESC_GROUP_0200"), "Battle catalog loads group 0200")
    Test_AssertEq(cat8.byId["MISSION_DESC_GROUP_0200"].hasBattleMissions, 1, "Catalog marks group with battle missions hasBattleMissions=1")
    Test_AssertEq(cat8.byId["MISSION_DESC_GROUP_0200"].battlePlayMaxCount, 5, "Catalog reads battlePlayMaxCount=5")
    Test_AssertEq(cat8.byId["MISSION_DESC_GROUP_0200"].battleWinMaxCount, 3, "Catalog reads battleWinMaxCount=3")

    evBOn := new SpecialEvent("BattleOn", "20991231", "055959", "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_0200", "", "", "MI_GR_BTEST", "any", 1, 1, 0, 0, 0, 1, 1)
    evBOff := new SpecialEvent("BattleOff", "20991231", "055959", "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_0200", "", "", "MI_GR_BTEST", "any", 1, 1, 0, 0, 0, 1, 0)
    Test_AssertTrue(evBOn.hasBattleMissions(), "SpecialEvent.hasBattleMissions() true")

    hcBProg := {ok: true, hasStatus: true, incompleteByGroup: {MI_GR_BTEST: ["M_P1", "M_P2", "M_W1"]}, progressById: {M_P1: {current: 1, target: 3}, M_P2: {current: 2, target: 5}, M_W1: {current: 1, target: 3}}}
    Test_AssertTrue(Missions_GetBattleRemaining(evBOn, hcBProg, outP, outW), "GetBattleRemaining returns true when plays/wins remain")
    Test_AssertEq(outP, 3, "GetBattleRemaining plays 5-2 -> 3")
    Test_AssertEq(outW, 2, "GetBattleRemaining wins 3-1 -> 2")

    hcBNoProg := {ok: true, hasStatus: true, incompleteByGroup: {MI_GR_BTEST: ["M_P1", "M_W1"]}, progressById: {}}
    Test_AssertTrue(Missions_GetBattleRemaining(evBOn, hcBNoProg, outP2, outW2), "GetBattleRemaining fallback without PROG returns true")
    Test_AssertEq(outP2, 5, "Fallback battlePlayMaxCount=5")
    Test_AssertEq(outW2, 3, "Fallback battleWinMaxCount=3")

    hcBDone := {ok: true, hasStatus: true, incompleteByGroup: {MI_GR_BTEST: ["M_L1"]}, progressById: {}}
    Test_AssertTrue(!Missions_GetBattleRemaining(evBOn, hcBDone, outP3, outW3), "No incomplete battle missions -> false")

    metaBt0 := {"flags": {"BT": {"value": 0}}}
    metaBt1 := {"flags": {"BT": {"value": 1}}}
    botConfig.set("deleteMethod", "Inject Rewards")

    compBt0 := evBOn.getCompletableMissionSet(botConfig, metaBt0)
    Test_AssertTrue(compBt0.set.HasKey("M_L1") && !compBt0.set.HasKey("M_P1") && !compBt0.set.HasKey("M_W1"), "BT=0 excludes battle missions from completable set")

    compBt1 := evBOn.getCompletableMissionSet(botConfig, metaBt1)
    Test_AssertTrue(compBt1.set.HasKey("M_L1") && compBt1.set.HasKey("M_P1") && compBt1.set.HasKey("M_W1"), "BT=1 + autoBattle=1 includes battle missions")

    compOff := evBOff.getCompletableMissionSet(botConfig, metaBt1)
    Test_AssertTrue(!compOff.set.HasKey("M_P1") && !compOff.set.HasKey("M_W1"), "autoBattle=0 excludes battle missions even with BT=1")

    Test_AssertEq(Missions_ComputeBlockedCapabilities(evBOn, hcBProg, botConfig, metaBt0), "B", "BT=0 emits blockedBy B")
    Test_AssertEq(Missions_ComputeBlockedCapabilities(evBOff, hcBProg, botConfig, metaBt1), "B", "autoBattle=0 emits blockedBy B")
    Test_AssertEq(Missions_ComputeBlockedCapabilities(evBOn, hcBProg, botConfig, metaBt1), "", "BT=1 + autoBattle=1 clears blockedBy B")

    infoBOn := {"autoWonderPick": 0, "autoSendThanks": 0, "autoBattle": 1}
    infoBOff := {"autoWonderPick": 0, "autoSendThanks": 0, "autoBattle": 0}
    Test_AssertTrue(!AccountMetadata_IsBlockedByUnlocked("B", infoBOff, botConfig, metaBt1), "blockedBy B stays locked when autoBattle=0")
    Test_AssertTrue(!AccountMetadata_IsBlockedByUnlocked("B", infoBOn, botConfig, metaBt0), "blockedBy B stays locked when BT=0")
    Test_AssertTrue(AccountMetadata_IsBlockedByUnlocked("B", infoBOn, botConfig, metaBt1), "blockedBy B unlocks when autoBattle=1 and BT=1")
    botConfig.set("deleteMethod", "Create Bots (13P)")
    Test_AssertTrue(!AccountMetadata_IsBlockedByUnlocked("B", infoBOn, botConfig, metaBt1), "blockedBy B stays locked in Create Bots mode")

    ; Shared locale, diacritic folding & EU date helpers
    Test_AssertEq(SpecialEvent_MapLangToLocale("English"), "en_US", "MapLangToLocale English -> en_US")
    Test_AssertEq(SpecialEvent_MapLangToLocale("Italian"), "it_IT", "MapLangToLocale Italian -> it_IT")
    Test_AssertEq(SpecialEvent_MapLangToLocale("Deutsch"), "de_DE", "MapLangToLocale Deutsch -> de_DE")
    Test_AssertEq(SpecialEvent_MapLangToLocale("fr"), "fr_FR", "MapLangToLocale fr -> fr_FR")
    Test_AssertEq(SpecialEvent_MapLangToLocale("es_ES"), "es_ES", "MapLangToLocale es_ES -> es_ES")
    Test_AssertEq(SpecialEvent_MapLangToLocale("Portuguese"), "pt_BR", "MapLangToLocale Portuguese -> pt_BR")
    Test_AssertEq(SpecialEvent_MapLangToLocale("jp"), "ja_JP", "MapLangToLocale jp -> ja_JP")
    Test_AssertEq(SpecialEvent_MapLangToLocale("Korean"), "ko_KR", "MapLangToLocale Korean -> ko_KR")
    Test_AssertEq(SpecialEvent_MapLangToLocale("Chinese"), "zh_TW", "MapLangToLocale Chinese -> zh_TW")
    Test_AssertEq(SpecialEvent_FoldLatinDiacritics("ßœæéçšž"), "ssoeaeecsz", "SpecialEvent_FoldLatinDiacritics folds ligatures and diacritics")
    Test_AssertEq(Missions_OcrFold("ßœæéçšž"), "ssoeaeecsz", "Missions_OcrFold delegates to SpecialEvent_FoldLatinDiacritics")
    Test_AssertEq(SpecialEvent_FormatDateEu("20270128"), "28/01/2027", "SpecialEvent_FormatDateEu formats YYYYMMDD")
    locIt := Missions_LocaleForLang("Italian")
    Test_AssertTrue(IsObject(locIt) && locIt.file = "it_IT" && locIt.ocr = "it", "Missions_LocaleForLang Italian -> it_IT/it")
    locZh := Missions_LocaleForLang("Chinese")
    Test_AssertTrue(IsObject(locZh) && locZh.file = "zh_TW" && locZh.ocr = "zh-Hant-TW", "Missions_LocaleForLang Chinese -> zh_TW/zh-Hant-TW")

    ; Regression: trailing-digit guard prevents Part 1 matching Part 2
    Test_AssertTrue(!Missions_TitleMatch("Wonder Pick Event Part 1", "Wonder Pick Event Part 2", true), "Missions_TitleMatch rejects Part 1 vs Part 2")
    Test_AssertTrue(Missions_TitleMatch("Wonder Pick Event Part 2", "Wonder Pick Event Part 2", true), "Missions_TitleMatch accepts exact Part 2")

    ; Regression: UTC offset in minutes is a clean 15-min multiple within [-720, 840]
    offMin := SpecialEvent_GetLocalUtcOffsetMinutes()
    Test_AssertTrue(offMin >= -720 && offMin <= 840 && Mod(Abs(offMin), 15) = 0, "SpecialEvent_GetLocalUtcOffsetMinutes returns valid 15-min multiple")

    ; Regression: AccountMetadata_MergeAccount clears flag when cleared=1
    baseAcc := AccountMetadata_NewAccount("1", "a.xml")
    baseAcc["flags"]["T"] := AccountMetadata_NewFlag(1, "20261201000000", "20261206000000")
    patchAcc := AccountMetadata_NewAccount("1", "a.xml")
    patchAcc["flags"]["T"] := AccountMetadata_NewFlag(0)
    patchAcc["flags"]["T"]["cleared"] := 1
    mergedAcc := AccountMetadata_MergeAccount(baseAcc, patchAcc)
    Test_AssertEq(mergedAcc["flags"]["T"]["value"], 0, "AccountMetadata_MergeAccount clears flag T when cleared=1")

    ; Regression: OCR .sevt with ClaimPolicy=any and empty group IDs is NOT treated as modern
    ocrEventsDir := g_TestBaseDir . "\SpecialEvents\Events"
    FileCreateDir, %ocrEventsDir%
    ocrSevtPath := ocrEventsDir . "\ocr_only.sevt"
    FileDelete, %ocrSevtPath%
    SpecialEvent_SaveOcrSevt(ocrSevtPath, "OcrOnlyEvent", "20991231", "055959", 1, "", "", 0, "", {"en_US": "OCR Only"}, {"en_US": "OCR Only"}, "", "any", 1, 1)
    ocrInfos := SpecialEvent_ListActiveEventInfos()
    foundOcr := false
    for _, oi in ocrInfos {
        if (oi["eventName"] = "OcrOnlyEvent") {
            foundOcr := true
            Test_AssertEq(oi["isModern"], 0, "OCR-only .sevt with ClaimPolicy=any has isModern=0")
        }
    }
    Test_AssertTrue(foundOcr, "OCR-only .sevt was listed as active")

    FileRemoveDir, %g_TestBaseDir%, 1

    ; --- 9. Value-aware Step-Up battle selection (AdvancedMissions & WinterHolidays) ---
    g_TestBaseDir := A_Temp . "\ptcgpb_test_bval_" . DllCall("GetCurrentProcessId")
    helperDir9 := g_TestBaseDir . "\Helper"
    FileRemoveDir, %g_TestBaseDir%, 1
    FileCreateDir, %helperDir9%
    catPath9 := helperDir9 . "\missions_locale.json"
    json9 := "{""version"": 3, ""extractedAt"": ""2026-12-16 14:40:00"", ""groups"": {"
    json9 .= """MISSION_DESC_GROUP_0201"": {""id"": ""MISSION_DESC_GROUP_0201"", ""num"": 201, "
    json9 .= """titles"": {""en_US"": ""Adv Event""}, ""indexTitles"": {""en_US"": ""Adv Event""}, "
    json9 .= """masterGroupId"": ""MI_GR_ADV"", ""category"": 70, ""isPermanent"": 1, "
    json9 .= """valuableMissionIds"": [""M_ADV_STEP9""], "
    json9 .= """missionsByKind"": {""thanks"": [""M_ADV_T""], ""battle_win"": [""M_ADV_WIN3""]}, "
    json9 .= """battleWinMaxCount"": 3}, "
    json9 .= """MISSION_DESC_GROUP_0202"": {""id"": ""MISSION_DESC_GROUP_0202"", ""num"": 202, "
    json9 .= """titles"": {""en_US"": ""Holiday Event""}, ""indexTitles"": {""en_US"": ""Holiday Event""}, "
    json9 .= """masterGroupId"": ""MI_GR_HOL"", ""category"": 40, ""isPermanent"": 0, "
    json9 .= """valuableMissionIds"": [""M_HOL_P3"", ""M_HOL_COL""], "
    json9 .= """missionsByKind"": {""battle_play"": [""M_HOL_P1"", ""M_HOL_P3"", ""M_HOL_P5""], ""collect"": [""M_HOL_COL""]}, "
    json9 .= """battlePlayMaxCount"": 5}"
    json9 .= "}}}"
    f9 := FileOpen(catPath9, "w", "UTF-8")
    f9.Write(json9)
    f9.Close()

    SpecialEvent_LoadMissionsLocaleCatalog(true)
    botConfig.set("deleteMethod", "Inject 13P+")

    evAdv := new SpecialEvent("Adv", "20991231", "055959", "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_0201", "", "", "MI_GR_ADV", "any", 1, 1, 0, 0, 0, 1, 1)
    hcAdv8 := {ok: true, hasStatus: true, groupStatus: {MI_GR_ADV: {claimable: 0, incomplete: 1, completed: 8}}, incompleteByGroup: {MI_GR_ADV: ["M_ADV_WIN3"]}, progressById: {M_ADV_WIN3: {current: 1, target: 3}}, stepsByGroup: {MI_GR_ADV: [{id: "M_ADV_STEP9", cleared: 8, needed: 9}]}}
    Test_AssertTrue(Missions_GetBattleRemaining(evAdv, hcAdv8, advP8, advW8, botConfig, metaBt1), "Adv 8/9: Win solo needed for 9/9 HG milestone")
    Test_AssertEq(advW8, 2, "Adv 8/9: needWins=2")
    Test_AssertEq(Missions_CountCompletableIncomplete(evAdv, hcAdv8, botConfig, metaBt1), 1, "Adv 8/9 counts battle mission as completable")
    Test_AssertEq(Missions_ComputeBlockedCapabilities(evAdv, hcAdv8, botConfig, metaBt0), "B", "Adv 8/9 with BT=0 emits blockedBy B")

    hcAdv9 := {ok: true, hasStatus: true, groupStatus: {MI_GR_ADV: {claimable: 0, incomplete: 1, completed: 9}}, incompleteByGroup: {MI_GR_ADV: ["M_ADV_WIN3"]}, progressById: {M_ADV_WIN3: {current: 1, target: 3}}, stepsByGroup: {}}
    Test_AssertTrue(!Missions_GetBattleRemaining(evAdv, hcAdv9, advP9, advW9, botConfig, metaBt1), "Adv 9/9: skips unnecessary non-valuable Win solo")
    Test_AssertEq(Missions_CountCompletableIncomplete(evAdv, hcAdv9, botConfig, metaBt1), 0, "Adv 9/9 marks 0 completable left")

    hcAdv6 := {ok: true, hasStatus: true, groupStatus: {MI_GR_ADV: {claimable: 0, incomplete: 1, completed: 6}}, incompleteByGroup: {MI_GR_ADV: ["M_ADV_WIN3"]}, progressById: {M_ADV_WIN3: {current: 0, target: 3}}, stepsByGroup: {MI_GR_ADV: [{id: "M_ADV_STEP9", cleared: 6, needed: 9}]}}
    Test_AssertTrue(!Missions_GetBattleRemaining(evAdv, hcAdv6, advP6, advW6, botConfig, metaBt1), "Adv 6/9 unreachable: skips Win solo")

    evHol := new SpecialEvent("Hol", "20991231", "055959", "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_0202", "", "", "MI_GR_HOL", "any", 1, 1, 1, 0, 0, 1, 1)
    hcHol15 := {ok: true, hasStatus: true, groupStatus: {MI_GR_HOL: {claimable: 0, incomplete: 1, completed: 15}}, incompleteByGroup: {MI_GR_HOL: ["M_HOL_P5"]}, progressById: {M_HOL_P5: {current: 0, target: 5}}, stepsByGroup: {}}
    Test_AssertTrue(!Missions_GetBattleRemaining(evHol, hcHol15, holP15, holW15, botConfig, metaBt1), "Holiday 15/15: skips 5-battle ticket mission")
    Test_AssertEq(Missions_CountCompletableIncomplete(evHol, hcHol15, botConfig, metaBt1), 0, "Holiday 15/15 reports 0 completable left")
    Test_AssertEq(Missions_ComputeBlockedCapabilities(evHol, hcHol15, botConfig, metaBt0), "", "Holiday 15/15 with BT=0 omits blockedBy B")

    hcHol14Both := {ok: true, hasStatus: true, groupStatus: {MI_GR_HOL: {claimable: 0, incomplete: 3, completed: 14}}, incompleteByGroup: {MI_GR_HOL: ["M_HOL_P3", "M_HOL_P5", "M_HOL_COL"]}, progressById: {M_HOL_P3: {current: 0, target: 3}, M_HOL_P5: {current: 0, target: 5}}, stepsByGroup: {MI_GR_HOL: [{id: "M_HOL_STEP15", cleared: 14, needed: 15}]}}
    Test_AssertTrue(Missions_GetBattleRemaining(evHol, hcHol14Both, holP14a, holW14a, botConfig, metaBt1), "Holiday 14/15 with 3+5 left runs battles")
    Test_AssertEq(holP14a, 3, "Holiday 14/15 caps at 3 (skips 5-battle ticket mission)")

    hcHol14Only5 := {ok: true, hasStatus: true, groupStatus: {MI_GR_HOL: {claimable: 0, incomplete: 2, completed: 14}}, incompleteByGroup: {MI_GR_HOL: ["M_HOL_P5", "M_HOL_COL"]}, progressById: {M_HOL_P5: {current: 3, target: 5}}, stepsByGroup: {MI_GR_HOL: [{id: "M_HOL_STEP15", cleared: 14, needed: 15}]}}
    Test_AssertTrue(Missions_GetBattleRemaining(evHol, hcHol14Only5, holP14b, holW14b, botConfig, metaBt1), "Holiday 14/15 with only P5 left uses it for 15/15")
    Test_AssertEq(holP14b, 2, "Holiday 14/15 P5 at 3/5 -> needPlays=2")

    ; --- 10. Permanent event DONE when missing after observed active + metadata splice write ---
    hcAdvMissing := {ok: true, hasStatus: true, groupStatus: completeGroups, byGroup: {}}
    Test_AssertTrue(!Missions_IsEventMissingAndDone(evAdv, hcAdvMissing, "", false), "Permanent event missing without active observation stays not-DONE")
    Test_AssertTrue(Missions_IsEventMissingAndDone(evAdv, hcAdvMissing, "", true), "Permanent event missing after observed active marks DONE")

    spliceDev := "testsplice1234"
    splicePath := AccountMetadata_AccountPath(spliceDev)
    FileCreateDir, % AccountMetadata_AccountDir()
    sampleJson := "{`r`n"
    sampleJson .= "  ""deviceAccount"": """ . spliceDev . """,`r`n"
    sampleJson .= "  ""metadata"": { ""fileName"": ""orig.xml"", ""packCount"": 10 },`r`n"
    sampleJson .= "  ""pulls"": [{""timestamp"":""2026-12-16 01:00:00"",""pack"":""C1"",""cards"":[""PK_10_0001""]}],`r`n"
    sampleJson .= "  ""registeredCards"": [""PK_10_0001""],`r`n"
    sampleJson .= "  ""tradedCards"": {""PK_10_0001"": 1},`r`n"
    sampleJson .= "  ""sharedCards"": {""PK_10_0002"": 2}`r`n"
    sampleJson .= "}`r`n"
    fSp := FileOpen(splicePath, "w", "UTF-8-RAW")
    fSp.Write(sampleJson)
    fSp.Close()

    accSp := AccountMetadata_ReadAccountUnlocked(spliceDev)
    accSp["packCount"] := 42
    accSp["specialEvents"]["Adv"] := AccountMetadata_NewSpecialEventProgress(2, "20261216144349", 1, "", "")
    Test_AssertTrue(AccountMetadata_WriteAccountUnlocked(spliceDev, accSp), "Metadata splice write succeeds")
    accSpRead := AccountMetadata_ReadAccountUnlocked(spliceDev)
    Test_AssertEq(accSpRead["packCount"], 42, "Metadata splice updated packCount")
    Test_AssertEq(accSpRead["specialEvents"]["Adv"]["done"], 1, "Metadata splice persisted specialEvent done=1")
    rawAfter := AccountMetadata_ReadUtf8(splicePath)
    Test_AssertTrue(InStr(rawAfter, """pulls"": [{""timestamp"":""2026-12-16 01:00:00"",""pack"":""C1"",""cards"":[""PK_10_0001""]}]") > 0, "Metadata splice preserved pulls verbatim")
    Test_AssertTrue(InStr(rawAfter, """sharedCards"": {""PK_10_0002"": 2}") > 0, "Metadata splice preserved trailing fields verbatim")

    FileRemoveDir, %g_TestBaseDir%, 1

    ; --- 11. Unified cost-priority planner (passive -> thanks -> wp -> battle + last-day WP fallback) ---
    g_TestBaseDir := A_Temp . "\ptcgpb_test_prio_" . DllCall("GetCurrentProcessId")
    helperDir11 := g_TestBaseDir . "\Helper"
    FileRemoveDir, %g_TestBaseDir%, 1
    FileCreateDir, %helperDir11%
    catPath11 := helperDir11 . "\missions_locale.json"
    json11 := "{""version"": 3, ""extractedAt"": ""2026-12-16 16:00:00"", ""groups"": {"
    json11 .= """MISSION_DESC_GROUP_0301"": {""id"": ""MISSION_DESC_GROUP_0301"", ""num"": 301, "
    json11 .= """titles"": {""en_US"": ""Priority Event""}, ""indexTitles"": {""en_US"": ""Priority Event""}, "
    json11 .= """masterGroupId"": ""MI_GR_PRIO"", ""category"": 40, ""isPermanent"": 0, "
    json11 .= """valuableMissionIds"": [""M_PR_STEP3"", ""M_PR_STEP4"", ""M_PR_STEP5""], "
    json11 .= """missionsByKind"": {""pack"": [""M_PR_PK""], ""thanks"": [""M_PR_THK""], ""wp"": [""M_PR_WP""], ""battle_play"": [""M_PR_BAT""]}, "
    json11 .= """thanksMaxCount"": 5, ""battlePlayMaxCount"": 5"
    json11 .= "}}}"
    f11 := FileOpen(catPath11, "w", "UTF-8")
    f11.Write(json11)
    f11.Close()

    SpecialEvent_LoadMissionsLocaleCatalog(true)
    botConfig.set("deleteMethod", "Inject 13P+")

    evPrioLong := new SpecialEvent("Prio", "20991225", "055959", "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_0301", "", "", "MI_GR_PRIO", "any", 1, 1, 0, 1, 1, 1, 1)
    evPrioLast12h := new SpecialEvent("Prio", "20991220", "180000", "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_0301", "", "", "MI_GR_PRIO", "any", 1, 1, 0, 1, 1, 1, 1)
    utcRef11 := "20991220060000"
    prog11 := {M_PR_THK: {current: 0, target: 5}, M_PR_WP: {current: 0, target: 3}, M_PR_BAT: {current: 0, target: 5}}

    ; Case 1: Milestone 3 (cleared=2): only Thanks selected; skips WP & Battle
    hcM3 := {ok: true, hasStatus: true, groupStatus: {MI_GR_PRIO: {claimable: 0, incomplete: 3, completed: 2}}, incompleteByGroup: {MI_GR_PRIO: ["M_PR_THK", "M_PR_WP", "M_PR_BAT"]}, progressById: prog11, stepsByGroup: {MI_GR_PRIO: [{id: "M_PR_STEP3", cleared: 2, needed: 3}]}}
    Test_AssertEq(Missions_GetThanksRemaining(evPrioLong, hcM3, botConfig, metaBt1, utcRef11), 5, "Prio M3: thanks runs (5 left)")
    Test_AssertTrue(!Missions_HasActionableWp(evPrioLong, hcM3, botConfig, metaBt1, utcRef11), "Prio M3: skips WP")
    Test_AssertTrue(!Missions_GetBattleRemaining(evPrioLong, hcM3, p11a, w11a, botConfig, metaBt1), "Prio M3: skips Battle")
    Test_AssertEq(Missions_CountCompletableIncomplete(evPrioLong, hcM3, botConfig, metaBt1, utcRef11), 1, "Prio M3: 1 completable left")

    ; Case 2: Milestone 4 (cleared=2, 5 days left, wp 0/3): Thanks + WP selected; skips Battle
    hcM4 := {ok: true, hasStatus: true, groupStatus: {MI_GR_PRIO: {claimable: 0, incomplete: 3, completed: 2}}, incompleteByGroup: {MI_GR_PRIO: ["M_PR_THK", "M_PR_WP", "M_PR_BAT"]}, progressById: prog11, stepsByGroup: {MI_GR_PRIO: [{id: "M_PR_STEP4", cleared: 2, needed: 4}]}}
    Test_AssertEq(Missions_GetThanksRemaining(evPrioLong, hcM4, botConfig, metaBt1, utcRef11), 5, "Prio M4: thanks runs")
    Test_AssertTrue(Missions_HasActionableWp(evPrioLong, hcM4, botConfig, metaBt1, utcRef11), "Prio M4: WP selected")
    Test_AssertTrue(!Missions_GetBattleRemaining(evPrioLong, hcM4, p11b, w11b, botConfig, metaBt1), "Prio M4: skips Battle when WP covers gap")
    Test_AssertEq(Missions_CountCompletableIncomplete(evPrioLong, hcM4, botConfig, metaBt1, utcRef11), 2, "Prio M4: 2 completable left")

    ; Case 3: Milestone 4 after thanks done (cleared=3, 5 days left, wp 1/3): only WP selected; skips Battle
    prog11Wp1 := {M_PR_WP: {current: 1, target: 3}, M_PR_BAT: {current: 0, target: 5}}
    hcM4Wp1 := {ok: true, hasStatus: true, groupStatus: {MI_GR_PRIO: {claimable: 0, incomplete: 2, completed: 3}}, incompleteByGroup: {MI_GR_PRIO: ["M_PR_WP", "M_PR_BAT"]}, progressById: prog11Wp1, stepsByGroup: {MI_GR_PRIO: [{id: "M_PR_STEP4", cleared: 3, needed: 4}]}}
    Test_AssertTrue(Missions_HasActionableWp(evPrioLong, hcM4Wp1, botConfig, metaBt1, utcRef11), "Prio M4 3/4 5d: WP runs")
    Test_AssertTrue(!Missions_GetBattleRemaining(evPrioLong, hcM4Wp1, p11c, w11c, botConfig, metaBt1), "Prio M4 3/4 5d: Battle skipped")

    ; Case 4a: Milestone 4 last-day (12h left, wp 1/3 -> 2 left <= 5 stamina, no W cooldown): WP doable in 1 run!
    Test_AssertTrue(Missions_HasActionableWp(evPrioLast12h, hcM4Wp1, botConfig, metaBt1, utcRef11), "Prio M4 12h left wp 1/3 no cooldown: multi-WP doable")
    actM4Last := Missions_GetActionableActiveIds(evPrioLast12h, hcM4Wp1, botConfig, metaBt1, "", utcRef11)
    Test_AssertTrue(actM4Last.HasKey("M_PR_WP") && !actM4Last.HasKey("M_PR_BAT"), "Prio M4 12h left wp 1/3 no cooldown: skips Battle")

    ; Case 4b: Milestone 4 last-day (12h left, wp 1/3 -> 2 left, +2h W cooldown -> 12h+2h needed): unfinishable, falls back to Battle
    wCd2hUntil := A_Now
    wCd2hUntil += 2, Hours
    metaBt1W2h := {"flags": {"BT": {"value": 1}, "W": {"value": 1, "validUntil": wCd2hUntil}}}
    Test_AssertTrue(!Missions_HasActionableWp(evPrioLast12h, hcM4Wp1, botConfig, metaBt1W2h, utcRef11), "Prio M4 12h left wp 1/3 +2h cooldown: WP unfinishable")
    actM4Last2h := Missions_GetActionableActiveIds(evPrioLast12h, hcM4Wp1, botConfig, metaBt1W2h, "", utcRef11)
    Test_AssertTrue(actM4Last2h.HasKey("M_PR_BAT") && !actM4Last2h.HasKey("M_PR_WP"), "Prio M4 12h left wp 1/3 +2h cooldown: falls back to Battle")

    ; Case 4c: Milestone 4 last-day (12h left, wp 0/7 -> 7 left -> needs 2 regen * 12h = 24h > 12h): unfinishable, falls back to Battle
    prog11Wp0of7 := {M_PR_WP: {current: 0, target: 7}, M_PR_BAT: {current: 0, target: 5}}
    hcM4Wp0of7 := {ok: true, hasStatus: true, groupStatus: {MI_GR_PRIO: {claimable: 0, incomplete: 2, completed: 3}}, incompleteByGroup: {MI_GR_PRIO: ["M_PR_WP", "M_PR_BAT"]}, progressById: prog11Wp0of7, stepsByGroup: {MI_GR_PRIO: [{id: "M_PR_STEP4", cleared: 3, needed: 4}]}}
    Test_AssertTrue(!Missions_HasActionableWp(evPrioLast12h, hcM4Wp0of7, botConfig, metaBt1, utcRef11), "Prio M4 12h left wp 0/7: exceeds 5 stamina + regen, WP skipped")
    actM4Last7 := Missions_GetActionableActiveIds(evPrioLast12h, hcM4Wp0of7, botConfig, metaBt1, "", utcRef11)
    Test_AssertTrue(actM4Last7.HasKey("M_PR_BAT") && !actM4Last7.HasKey("M_PR_WP"), "Prio M4 12h left wp 0/7: falls back to Battle")

    ; Case 5: Milestone 4 last-day WP doable (12h left, wp 2/3 -> 1 left, no W cooldown): selects WP, skips Battle
    prog11Wp2 := {M_PR_WP: {current: 2, target: 3}, M_PR_BAT: {current: 0, target: 5}}
    hcM4Wp2 := {ok: true, hasStatus: true, groupStatus: {MI_GR_PRIO: {claimable: 0, incomplete: 2, completed: 3}}, incompleteByGroup: {MI_GR_PRIO: ["M_PR_WP", "M_PR_BAT"]}, progressById: prog11Wp2, stepsByGroup: {MI_GR_PRIO: [{id: "M_PR_STEP4", cleared: 3, needed: 4}]}}
    Test_AssertTrue(Missions_HasActionableWp(evPrioLast12h, hcM4Wp2, botConfig, metaBt1, utcRef11), "Prio M4 12h left wp 2/3 no cooldown: WP doable")
    actM4LastDo := Missions_GetActionableActiveIds(evPrioLast12h, hcM4Wp2, botConfig, metaBt1, "", utcRef11)
    Test_AssertTrue(actM4LastDo.HasKey("M_PR_WP") && !actM4LastDo.HasKey("M_PR_BAT"), "Prio M4 12h left wp 2/3 no cooldown: skips Battle")

    ; Case 6: Milestone 4 last-day WP blocked by W cooldown (+20h > 12h left): skips WP, falls back to Battle
    wCdUntil := A_Now
    wCdUntil += 20, Hours
    metaBt1WCd := {"flags": {"BT": {"value": 1}, "W": {"value": 1, "validUntil": wCdUntil}}}
    Test_AssertTrue(!Missions_HasActionableWp(evPrioLast12h, hcM4Wp2, botConfig, metaBt1WCd, utcRef11), "Prio M4 12h left W cooldown +20h: skips WP")
    actM4Cd := Missions_GetActionableActiveIds(evPrioLast12h, hcM4Wp2, botConfig, metaBt1WCd, "", utcRef11)
    Test_AssertTrue(actM4Cd.HasKey("M_PR_BAT") && !actM4Cd.HasKey("M_PR_WP"), "Prio M4 12h left W cooldown +20h: falls back to Battle")

    ; Case 7: Milestone 5 (cleared=2): Thanks + WP + Battle all needed
    hcM5 := {ok: true, hasStatus: true, groupStatus: {MI_GR_PRIO: {claimable: 0, incomplete: 3, completed: 2}}, incompleteByGroup: {MI_GR_PRIO: ["M_PR_THK", "M_PR_WP", "M_PR_BAT"]}, progressById: prog11, stepsByGroup: {MI_GR_PRIO: [{id: "M_PR_STEP5", cleared: 2, needed: 5}]}}
    Test_AssertEq(Missions_GetThanksRemaining(evPrioLong, hcM5, botConfig, metaBt1, utcRef11), 5, "Prio M5: thanks runs")
    Test_AssertTrue(Missions_HasActionableWp(evPrioLong, hcM5, botConfig, metaBt1, utcRef11), "Prio M5: WP runs")
    Test_AssertTrue(Missions_GetBattleRemaining(evPrioLong, hcM5, p11d, w11d, botConfig, metaBt1), "Prio M5: Battle runs")

    ; Case 8: Milestone 3 with passive pack incomplete (cleared=1): pack + thanks selected, skips WP & Battle
    hcM3Pack := {ok: true, hasStatus: true, groupStatus: {MI_GR_PRIO: {claimable: 0, incomplete: 4, completed: 1}}, incompleteByGroup: {MI_GR_PRIO: ["M_PR_PK", "M_PR_THK", "M_PR_WP", "M_PR_BAT"]}, progressById: prog11, stepsByGroup: {MI_GR_PRIO: [{id: "M_PR_STEP3", cleared: 1, needed: 3}]}}
    Test_AssertEq(Missions_GetThanksRemaining(evPrioLong, hcM3Pack, botConfig, metaBt1, utcRef11), 5, "Prio M3+Pack: thanks selected alongside passive pack")
    Test_AssertTrue(!Missions_HasActionableWp(evPrioLong, hcM3Pack, botConfig, metaBt1, utcRef11), "Prio M3+Pack: skips WP")
    Test_AssertEq(Missions_CountCompletableIncomplete(evPrioLong, hcM3Pack, botConfig, metaBt1, utcRef11), 2, "Prio M3+Pack: 2 completable left (pack + thanks)")

    ; Case 9: Milestone already reached (3/3): skips all three and emits no blockedBy
    hcDone3 := {ok: true, hasStatus: true, groupStatus: {MI_GR_PRIO: {claimable: 0, incomplete: 3, completed: 3}}, incompleteByGroup: {MI_GR_PRIO: ["M_PR_THK", "M_PR_WP", "M_PR_BAT"]}, progressById: prog11, stepsByGroup: {}}
    Test_AssertEq(Missions_GetThanksRemaining(evPrioLong, hcDone3, botConfig, metaBt1, utcRef11), 0, "Prio Done 3/3: skips Thanks")
    Test_AssertTrue(!Missions_HasActionableWp(evPrioLong, hcDone3, botConfig, metaBt1, utcRef11), "Prio Done 3/3: skips WP")
    Test_AssertTrue(!Missions_GetBattleRemaining(evPrioLong, hcDone3, p11e, w11e, botConfig, metaBt1), "Prio Done 3/3: skips Battle")
    Test_AssertEq(Missions_CountCompletableIncomplete(evPrioLong, hcDone3, botConfig, metaBt1, utcRef11), 0, "Prio Done 3/3: 0 completable left")
    evPrioNone := new SpecialEvent("Prio", "20991225", "055959", "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_0301", "", "", "MI_GR_PRIO", "any", 1, 1, 0, 0, 0, 1, 0)
    Test_AssertEq(Missions_ComputeBlockedCapabilities(evPrioNone, hcDone3, botConfig, metaBt0, utcRef11), "", "Prio Done 3/3: emits empty blockedBy")

    ; --- 12. Missions_GetWpRemaining & multi-WP finishability math ---
    hcWp0of5 := {ok: true, hasStatus: true, groupStatus: {MI_GR_PRIO: {claimable: 0, incomplete: 1, completed: 3}}, incompleteByGroup: {MI_GR_PRIO: ["M_PR_WP"]}, progressById: {M_PR_WP: {current: 0, target: 5}}, stepsByGroup: {MI_GR_PRIO: [{id: "M_PR_STEP4", cleared: 3, needed: 4}]}}
    Test_AssertEq(Missions_GetWpRemaining(evPrioLong, hcWp0of5, botConfig, metaBt1, utcRef11), 5, "GetWpRemaining 0/5 -> 5")

    hcWp2of3 := {ok: true, hasStatus: true, groupStatus: {MI_GR_PRIO: {claimable: 0, incomplete: 1, completed: 3}}, incompleteByGroup: {MI_GR_PRIO: ["M_PR_WP"]}, progressById: {M_PR_WP: {current: 2, target: 3}}, stepsByGroup: {MI_GR_PRIO: [{id: "M_PR_STEP4", cleared: 3, needed: 4}]}}
    Test_AssertEq(Missions_GetWpRemaining(evPrioLong, hcWp2of3, botConfig, metaBt1, utcRef11), 1, "GetWpRemaining 2/3 -> 1")

    hcWp5of5 := {ok: true, hasStatus: true, groupStatus: {MI_GR_PRIO: {claimable: 0, incomplete: 1, completed: 3}}, incompleteByGroup: {MI_GR_PRIO: ["M_PR_WP"]}, progressById: {M_PR_WP: {current: 5, target: 5}}, stepsByGroup: {MI_GR_PRIO: [{id: "M_PR_STEP4", cleared: 3, needed: 4}]}}
    Test_AssertEq(Missions_GetWpRemaining(evPrioLong, hcWp5of5, botConfig, metaBt1, utcRef11), 0, "GetWpRemaining 5/5 -> 0")

    ; Non-actionable WP (already reached 3/3 milestone) returns 0
    Test_AssertEq(Missions_GetWpRemaining(evPrioLong, hcDone3, botConfig, metaBt1, utcRef11), 0, "GetWpRemaining non-actionable WP -> 0")

    ; CanFinishWpBeforeExpiry multi-WP boundary: 13h left (2026-12-20 19:00:00 from 06:00:00) + wp 0/6 -> 6 left needs 1*12h=12h < 13h (true)
    ev13h := new SpecialEvent("Prio13h", "20991220", "190000", "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_0301", "", "", "MI_GR_PRIO", "any", 1, 1, 0, 1, 1, 1, 1)
    hcWp0of6 := {progressById: {M_PR_WP: {current: 0, target: 6}}}
    Test_AssertTrue(Missions_CanFinishWpBeforeExpiry(ev13h, hcWp0of6, "M_PR_WP", metaBt1, utcRef11), "CanFinishWpBeforeExpiry: 6 left with 13h remaining (5 now + 1 in 12h) -> true")
    Test_AssertTrue(!Missions_CanFinishWpBeforeExpiry(evPrioLast12h, hcWp0of6, "M_PR_WP", metaBt1, utcRef11), "CanFinishWpBeforeExpiry: 6 left with exactly 12h remaining -> false")

    ; --- 13. Claim policy normalization, 3 policies & auto last-24h safety net ---
    Test_AssertEq(SpecialEvent_NormalizeClaimPolicy("all_ready"), "all_ready", "NormalizeClaimPolicy keeps all_ready")
    Test_AssertEq(SpecialEvent_NormalizeClaimPolicy("valuable"), "valuable", "NormalizeClaimPolicy keeps valuable")
    Test_AssertEq(SpecialEvent_NormalizeClaimPolicy("any"), "any", "NormalizeClaimPolicy keeps any")
    Test_AssertEq(SpecialEvent_NormalizeClaimPolicy("min_ready"), "all_ready", "NormalizeClaimPolicy maps legacy min_ready -> all_ready")
    Test_AssertEq(SpecialEvent_NormalizeClaimPolicy("last_day"), "all_ready", "NormalizeClaimPolicy maps legacy last_day -> all_ready")
    Test_AssertEq(SpecialEvent_NormalizeClaimPolicy(""), "any", "NormalizeClaimPolicy defaults empty -> any")
    Test_AssertEq(SpecialEvent_NormalizeClaimPolicy("unknown_val"), "any", "NormalizeClaimPolicy defaults unknown -> any")

    json13 := "{""version"": 3, ""extractedAt"": ""2026-12-16 16:00:00"", ""groups"": {"
    json13 .= """MISSION_DESC_GROUP_0301"": {""id"": ""MISSION_DESC_GROUP_0301"", ""num"": 301, "
    json13 .= """titles"": {""en_US"": ""Priority Event""}, ""indexTitles"": {""en_US"": ""Priority Event""}, "
    json13 .= """masterGroupId"": ""MI_GR_PRIO"", ""category"": 40, ""isPermanent"": 0, "
    json13 .= """valuableMissionIds"": [""M_PR_VAL"", ""MI_GR_RS_PRIO_01""], "
    json13 .= """missionsByKind"": {""pack"": [""M_PR_PK""], ""thanks"": [""M_PR_THK""], ""passive"": [""M_PR_PASSIVE""]}}, "
    json13 .= """MISSION_DESC_GROUP_0302"": {""id"": ""MISSION_DESC_GROUP_0302"", ""num"": 302, "
    json13 .= """titles"": {""en_US"": ""Tickets Only""}, ""indexTitles"": {""en_US"": ""Tickets Only""}, "
    json13 .= """masterGroupId"": ""MI_GR_TIX"", ""category"": 40, ""isPermanent"": 0, "
    json13 .= """valuableMissionIds"": [], "
    json13 .= """missionsByKind"": {""pack"": [""M_TIX_PK""], ""manual"": [""M_TIX_MAN""]}}"
    json13 .= "}}"
    f13 := FileOpen(catPath11, "w", "UTF-8")
    f13.Write(json13)
    f13.Close()
    FileSetTime, 20261217020202, %catPath11%, M
    SpecialEvent_LoadMissionsLocaleCatalog(true)

    expFar := A_NowUTC
    expFar += 5, Days
    expSoon := A_NowUTC
    expSoon += 6, Hours
    meta13 := {"flags": {"BT": {"value": 1}}}
    botConfig.set("deleteMethod", "Inject 13P+")

    hc13Rem := {ok: true, hasStatus: true, groupStatus: {MI_GR_PRIO: {claimable: 1, incomplete: 1, completed: 1}}, incompleteByGroup: {MI_GR_PRIO: ["M_PR_PK"]}, progressById: {}, stepsByGroup: {}}
    hc13Done := {ok: true, hasStatus: true, groupStatus: {MI_GR_PRIO: {claimable: 1, incomplete: 0, completed: 2}}, incompleteByGroup: {MI_GR_PRIO: []}, progressById: {}, stepsByGroup: {}}
    hc13TixRem := {ok: true, hasStatus: true, groupStatus: {MI_GR_TIX: {claimable: 1, incomplete: 1, completed: 0}}, incompleteByGroup: {MI_GR_TIX: ["M_TIX_PK"]}, progressById: {}, stepsByGroup: {}}

    evAny := new SpecialEvent("PolAny", SubStr(expFar, 1, 8), SubStr(expFar, 9, 6), "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_0301", "", "", "MI_GR_PRIO", "any", 1, 1, 0, 1, 1, 1, 0)
    Test_AssertTrue(Missions_ShouldClaimByPolicy(evAny, ["M_PR_OTHER"], hc13Rem.groupStatus.MI_GR_PRIO, hc13Rem, polDef, meta13), "Policy any: 1 claimable -> true")
    Test_AssertTrue(!Missions_ShouldClaimByPolicy(evAny, [], hc13Rem.groupStatus.MI_GR_PRIO, hc13Rem, polDef, meta13), "Policy any: 0 claimable -> false")

    evVal := new SpecialEvent("PolVal", SubStr(expFar, 1, 8), SubStr(expFar, 9, 6), "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_0301", "", "", "MI_GR_PRIO", "valuable", 1, 1, 0, 1, 1, 1, 0)
    Test_AssertTrue(!Missions_ShouldClaimByPolicy(evVal, ["M_PR_OTHER"], hc13Rem.groupStatus.MI_GR_PRIO, hc13Rem, polDef, meta13), "Policy valuable: non-valuable only -> false")
    Test_AssertTrue(InStr(polDef, "Shinedust") > 0, "Policy valuable deferReason mentions Shinedust")
    Test_AssertTrue(Missions_ShouldClaimByPolicy(evVal, ["M_PR_VAL"], hc13Rem.groupStatus.MI_GR_PRIO, hc13Rem, polDef, meta13), "Policy valuable: valuable id ready -> true")

    ; Milestone unlock projection: non-valuable claimable that crosses a valuable milestone (e.g. New Year Day 1 -> 120 Pack HG)
    hc13StepUnlock := {ok: true, hasStatus: true, groupStatus: {MI_GR_PRIO: {claimable: 1, incomplete: 1, completed: 0}}, incompleteByGroup: {MI_GR_PRIO: ["M_PR_PK"]}, progressById: {}, stepsByGroup: {MI_GR_PRIO: [{id: "MI_GR_RS_PRIO_01", cleared: 0, needed: 1}]}}
    Test_AssertTrue(Missions_ShouldClaimByPolicy(evVal, ["M_PR_OTHER"], hc13StepUnlock.groupStatus.MI_GR_PRIO, hc13StepUnlock, polDef, meta13), "Policy valuable: non-valuable claim unlocks valuable milestone (0+1>=1) -> true")

    hc13StepNotYet := {ok: true, hasStatus: true, groupStatus: {MI_GR_PRIO: {claimable: 1, incomplete: 1, completed: 0}}, incompleteByGroup: {MI_GR_PRIO: ["M_PR_PK"]}, progressById: {}, stepsByGroup: {MI_GR_PRIO: [{id: "MI_GR_RS_PRIO_01", cleared: 0, needed: 2}]}}
    Test_AssertTrue(!Missions_ShouldClaimByPolicy(evVal, ["M_PR_OTHER"], hc13StepNotYet.groupStatus.MI_GR_PRIO, hc13StepNotYet, polDef, meta13), "Policy valuable: non-valuable claim does not reach valuable milestone (0+1<2) -> false")

    hc13StepNonVal := {ok: true, hasStatus: true, groupStatus: {MI_GR_PRIO: {claimable: 1, incomplete: 1, completed: 0}}, incompleteByGroup: {MI_GR_PRIO: ["M_PR_PK"]}, progressById: {}, stepsByGroup: {MI_GR_PRIO: [{id: "MI_GR_RS_PRIO_NONVAL", cleared: 0, needed: 1}]}}
    Test_AssertTrue(!Missions_ShouldClaimByPolicy(evVal, ["M_PR_OTHER"], hc13StepNonVal.groupStatus.MI_GR_PRIO, hc13StepNonVal, polDef, meta13), "Policy valuable: non-valuable claim unlocking non-valuable milestone -> false")

    ; Claimable milestone ID itself must not be counted as a normal mission clear towards another milestone
    Test_AssertTrue(!Missions_ShouldClaimByPolicy(evVal, ["MI_GR_RS_PRIO_NONVAL"], hc13StepUnlock.groupStatus.MI_GR_PRIO, hc13StepUnlock, polDef, meta13), "Policy valuable: claimable non-valuable milestone does not count as normal clear")

    evValNoList := new SpecialEvent("PolValEmpty", SubStr(expFar, 1, 8), SubStr(expFar, 9, 6), "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_0302", "", "", "MI_GR_TIX", "valuable", 1, 1, 0, 0, 0, 0, 0)
    Test_AssertTrue(Missions_ShouldClaimByPolicy(evValNoList, ["M_TIX_OTHER"], hc13TixRem.groupStatus.MI_GR_TIX, hc13TixRem, polDef, meta13), "Policy valuable with no valuableMissionIds -> true")

    evAllFar := new SpecialEvent("PolAllFar", SubStr(expFar, 1, 8), SubStr(expFar, 9, 6), "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_0301", "", "", "MI_GR_PRIO", "all_ready", 1, 1, 0, 1, 1, 1, 0)
    Test_AssertTrue(!Missions_ShouldClaimByPolicy(evAllFar, ["M_PR_VAL"], hc13Rem.groupStatus.MI_GR_PRIO, hc13Rem, polDef, meta13), "Policy all_ready >24h left with rem>0 -> false")
    Test_AssertTrue(Missions_ShouldClaimByPolicy(evAllFar, ["M_PR_OTHER"], hc13Done.groupStatus.MI_GR_PRIO, hc13Done, polDef, meta13), "Policy all_ready with rem=0 -> true")

    evAllSoon := new SpecialEvent("PolAllSoon", SubStr(expSoon, 1, 8), SubStr(expSoon, 9, 6), "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_0301", "", "", "MI_GR_PRIO", "all_ready", 1, 0, 0, 1, 1, 1, 0)
    Test_AssertTrue(Missions_ShouldClaimByPolicy(evAllSoon, ["M_PR_VAL"], hc13Rem.groupStatus.MI_GR_PRIO, hc13Rem, polDef, meta13), "Policy all_ready last 24h non-permanent with valuable ready -> auto safety net true")
    Test_AssertTrue(Missions_ShouldClaimByPolicy(evAllSoon, ["M_PR_OTHER"], hc13StepUnlock.groupStatus.MI_GR_PRIO, hc13StepUnlock, polDef, meta13), "Policy all_ready last 24h non-permanent unlocking valuable milestone -> auto safety net true")
    Test_AssertTrue(!Missions_ShouldClaimByPolicy(evAllSoon, ["M_PR_OTHER"], hc13Rem.groupStatus.MI_GR_PRIO, hc13Rem, polDef, meta13), "Policy all_ready last 24h non-permanent with non-valuable only -> false while rem>0")

    evAllSoonNoVal := new SpecialEvent("PolAllSoonNoVal", SubStr(expSoon, 1, 8), SubStr(expSoon, 9, 6), "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_0302", "", "", "MI_GR_TIX", "all_ready", 1, 0, 0, 0, 0, 0, 0)
    Test_AssertTrue(Missions_ShouldClaimByPolicy(evAllSoonNoVal, ["M_TIX_OTHER"], hc13TixRem.groupStatus.MI_GR_TIX, hc13TixRem, polDef, meta13), "Policy all_ready last 24h with no valuableMissionIds -> auto safety net true")

    evAllPerm := new SpecialEvent("PolAllPerm", "", "055959", "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_0301", "", "", "MI_GR_PRIO", "all_ready", 1, 1, 0, 1, 1, 1, 0)
    Test_AssertTrue(!Missions_ShouldClaimByPolicy(evAllPerm, ["M_PR_VAL"], hc13Rem.groupStatus.MI_GR_PRIO, hc13Rem, polDef, meta13), "Policy all_ready permanent with rem>0 -> no last-24h safety net")

    evLegMin := new SpecialEvent("PolLegMin", SubStr(expFar, 1, 8), SubStr(expFar, 9, 6), "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_0301", "", "", "MI_GR_PRIO", "min_ready", 1, 1, 0, 1, 1, 1, 0)
    Test_AssertEq(evLegMin.claimPolicy, "all_ready", "SpecialEvent normalizes legacy min_ready -> all_ready")
    Test_AssertTrue(!Missions_ShouldClaimByPolicy(evLegMin, ["M_PR_VAL"], hc13Rem.groupStatus.MI_GR_PRIO, hc13Rem, polDef, meta13), "Normalized legacy min_ready waits when rem>0")

    evLegLast := new SpecialEvent("PolLegLast", SubStr(expSoon, 1, 8), SubStr(expSoon, 9, 6), "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_0301", "", "", "MI_GR_PRIO", "last_day", 1, 0, 0, 1, 1, 1, 0)
    Test_AssertEq(evLegLast.claimPolicy, "all_ready", "SpecialEvent normalizes legacy last_day -> all_ready")
    Test_AssertTrue(Missions_ShouldClaimByPolicy(evLegLast, ["M_PR_VAL"], hc13Rem.groupStatus.MI_GR_PRIO, hc13Rem, polDef, meta13), "Normalized legacy last_day claims valuable in last 24h")

    passiveIds := evAllFar.getMissionIdsByKind("passive")
    Test_AssertTrue(passiveIds.HasKey("M_PR_PASSIVE"), "Catalog parser loads passive mission IDs")
    comp13 := evAllFar.getCompletableMissionSet(botConfig, meta13)
    Test_AssertTrue(comp13.set.HasKey("M_PR_PK") && !comp13.set.HasKey("M_PR_PASSIVE"), "getCompletableMissionSet excludes passive IDs from all_ready blocking")

    indJson := """titles"": {""en_US"": ""  Trimmed Title  ""}, ""summaryLines"": [""Week 1:"", ""  - Log in: Day 1-3 (3x)"", ""- Top bonus""]"
    indArr := SpecialEvent_ReadJsonStringArray(indJson, "summaryLines", true)
    Test_AssertEq(indArr.Length(), 3, "summaryLines preserveLead parses 3 lines")
    Test_AssertEq(indArr[2], "  - Log in: Day 1-3 (3x)", "summaryLines preserves 2 leading spaces for nested wave mission")
    Test_AssertEq(indArr[3], "- Top bonus", "summaryLines preserves unindented top-level mission")
    normArr := SpecialEvent_ReadJsonStringArray(indJson, "summaryLines", false)
    Test_AssertEq(normArr[2], "- Log in: Day 1-3 (3x)", "Default ReadJsonStringArray trims leading spaces")

    ; === 14. Block 1 fixes: blockedBy B with BT flag & non-valuable collect passiveClears ===
    infoBlk14 := {"autoBattle": 1, "autoWonderPick": 0, "autoSendThanks": 0}
    metaNoBt14 := {"flags": {}}
    metaBt14 := {"flags": {"BT": {"value": 1}}}
    Test_AssertTrue(!AccountMetadata_IsBlockedByUnlocked("B", infoBlk14, "", metaNoBt14), "blockedBy B stays locked when account lacks BT flag")
    Test_AssertTrue(AccountMetadata_IsBlockedByUnlocked("B", infoBlk14, "", metaBt14), "blockedBy B unlocks when BT=1 and autoBattle=1")

    promoJson := "{""version"": 3, ""extractedAt"": ""2026-12-16 16:00:00"", ""groups"": {"
    promoJson .= """MISSION_DESC_GROUP_0399"": {""id"": ""MISSION_DESC_GROUP_0399"", ""num"": 399, "
    promoJson .= """titles"": {""en_US"": ""Promo Test""}, ""indexTitles"": {""en_US"": ""Promo Test""}, "
    promoJson .= """masterGroupId"": ""MI_GR_PROMO_T"", ""category"": 40, ""isPermanent"": 0, "
    promoJson .= """valuableMissionIds"": [""M_PR_3PROMO"", ""M_PR_MS3""], "
    promoJson .= """missionsByKind"": {""collect"": [""M_PR_3PROMO"", ""M_PR_COL25"", ""M_PR_COL50""], ""wp"": [""M_PR_WP1"", ""M_PR_WP3""]}}}}"
    f14 := FileOpen(catPath11, "w", "UTF-8")
    f14.Write(promoJson)
    f14.Close()
    FileSetTime, 20261217030303, %catPath11%, M
    SpecialEvent_LoadMissionsLocaleCatalog(true)

    hcPromo := {"ok": true, "hasStatus": true
        , "incompleteByGroup": {"MI_GR_PROMO_T": ["M_PR_3PROMO", "M_PR_COL25", "M_PR_COL50", "M_PR_WP1", "M_PR_WP3"]}
        , "progressById": {"M_PR_WP1": {"current": 0, "target": 1}, "M_PR_WP3": {"current": 0, "target": 3}}
        , "stepsByGroup": {"MI_GR_PROMO_T": [{"id": "M_PR_MS3", "needed": 3, "cleared": 0}]}}
    botCfg14 := new TestBotConfigStub()
    botCfg14.set("deleteMethod", "Inject 13P+")
    evPromo14 := new SpecialEvent("PromoTest14", SubStr(expFar, 1, 8), SubStr(expFar, 9, 6), "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_0399", "", "", "MI_GR_PROMO_T", "all_ready", 1, 0, 0, 1, 0, 0, 0)
    plan14 := Missions_AnalyzeActiveMissions(evPromo14, hcPromo, botCfg14, meta13, "", A_NowUTC)
    Test_AssertTrue(plan14.actionable.HasKey("M_PR_WP1") && !plan14.actionable.HasKey("M_PR_WP3"), "Normal non-valuable collect missions count as passiveClears (2+1=3 -> only 1 WP needed)")

    ; === 15. Block 2A: battle_rental, battle_points, and first-class Permanent events ===
    b2Json := "{""version"": 4, ""extractedAt"": ""2026-12-17 12:00:00"", ""groups"": {"
    b2Json .= """MISSION_DESC_GROUP_0401"": {""id"": ""MISSION_DESC_GROUP_0401"", ""num"": 401, "
    b2Json .= """titles"": {""en_US"": ""Rental Event""}, ""indexTitles"": {""en_US"": ""Rental Event""}, "
    b2Json .= """masterGroupId"": ""MI_GR_B2_RENTAL"", ""category"": 40, ""isPermanent"": 0, "
    b2Json .= """valuableMissionIds"": [""M_RN_3X""], "
    b2Json .= """missionsByKind"": {""battle_rental"": [""M_RN_3X""]}, ""battleRentalMaxCount"": 3}, "
    b2Json .= """MISSION_DESC_GROUP_0402"": {""id"": ""MISSION_DESC_GROUP_0402"", ""num"": 402, "
    b2Json .= """titles"": {""en_US"": ""Points Event""}, ""indexTitles"": {""en_US"": ""Points Event""}, "
    b2Json .= """masterGroupId"": ""MI_GR_B2_PTS"", ""category"": 40, ""isPermanent"": 0, "
    b2Json .= """valuableMissionIds"": [], "
    b2Json .= """missionsByKind"": {""battle_points"": [""M_PT_10"", ""M_PT_20""]}, ""battlePointsMaxCount"": 20}, "
    b2Json .= """MISSION_DESC_GROUP_0403"": {""id"": ""MISSION_DESC_GROUP_0403"", ""num"": 403, "
    b2Json .= """titles"": {""en_US"": ""Perm Event""}, ""indexTitles"": {""en_US"": ""Perm Event""}, "
    b2Json .= """masterGroupId"": ""MI_GR_B2_PERM"", ""category"": 70, ""isPermanent"": 1, "
    b2Json .= """valuableMissionIds"": [], ""missionsByKind"": {""battle_win"": [""M_PM_W3""]}, ""battleWinMaxCount"": 3}, "
    b2Json .= """MISSION_DESC_GROUP_0404"": {""id"": ""MISSION_DESC_GROUP_0404"", ""num"": 404, "
    b2Json .= """titles"": {""en_US"": ""Rental Win Event""}, ""indexTitles"": {""en_US"": ""Rental Win Event""}, "
    b2Json .= """masterGroupId"": ""MI_GR_B2_RENTAL_WIN"", ""category"": 40, ""isPermanent"": 0, "
    b2Json .= """valuableMissionIds"": [""M_RW_3X""], "
    b2Json .= """missionsByKind"": {""battle_rental_win"": [""M_RW_3X""]}, ""battleRentalWinMaxCount"": 3}"
    b2Json .= "}}"
    f15 := FileOpen(catPath11, "w", "UTF-8")
    f15.Write(b2Json)
    f15.Close()
    FileSetTime, 20261217040404, %catPath11%, M
    SpecialEvent_LoadMissionsLocaleCatalog(true)

    evRental15 := new SpecialEvent("RentalTest15", SubStr(expFar, 1, 8), SubStr(expFar, 9, 6), "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_0401", "", "", "MI_GR_B2_RENTAL", "any", 1, 1, 0, 0, 0, 1, 1)
    hcRental15 := {ok: true, hasStatus: true, groupStatus: {MI_GR_B2_RENTAL: {claimable: 0, incomplete: 1, completed: 0}}, incompleteByGroup: {MI_GR_B2_RENTAL: ["M_RN_3X"]}, progressById: {M_RN_3X: {current: 1, target: 3}}, stepsByGroup: {}}
    Test_AssertTrue(Missions_GetBattleRemaining(evRental15, hcRental15, rPlays15, rWins15, botCfg14, metaBt14, rForce15, rPts15, rPtIds15), "battle_rental triggers GetBattleRemaining")
    Test_AssertEq(rPlays15, 2, "battle_rental 1/3 -> plays=2")
    Test_AssertTrue(rForce15, "battle_rental sets outForceRental=true")

    evRentalWin15 := new SpecialEvent("RentalWinTest15", SubStr(expFar, 1, 8), SubStr(expFar, 9, 6), "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_0404", "", "", "MI_GR_B2_RENTAL_WIN", "any", 1, 1, 0, 0, 0, 1, 1)
    hcRentalWin15 := {ok: true, hasStatus: true, groupStatus: {MI_GR_B2_RENTAL_WIN: {claimable: 0, incomplete: 1, completed: 0}}, incompleteByGroup: {MI_GR_B2_RENTAL_WIN: ["M_RW_3X"]}, progressById: {M_RW_3X: {current: 1, target: 3}}, stepsByGroup: {}}
    Test_AssertTrue(Missions_GetBattleRemaining(evRentalWin15, hcRentalWin15, rwPlays15, rwWins15, botCfg14, metaBt14, rwForce15, rwPts15, rwPtIds15), "battle_rental_win triggers GetBattleRemaining")
    Test_AssertEq(rwPlays15, 0, "battle_rental_win does not inflate outPlays")
    Test_AssertEq(rwWins15, 2, "battle_rental_win 1/3 -> wins=2")
    Test_AssertTrue(rwForce15, "battle_rental_win sets outForceRental=true")
    evRentalWinOff15 := new SpecialEvent("RentalWinOff15", SubStr(expFar, 1, 8), SubStr(expFar, 9, 6), "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_0404", "", "", "MI_GR_B2_RENTAL_WIN", "any", 1, 0, 0, 0, 0, 1, 0)
    Test_AssertTrue(InStr(Missions_ComputeBlockedCapabilities(evRentalWinOff15, hcRentalWin15, botCfg14, metaBt14), "B") > 0, "battle_rental_win marks blockedBy B when autoBattle=0")
    rwPlan15 := Missions_AnalyzeActiveMissions(evRentalWin15, hcRentalWin15, botCfg14, metaBt14, "", A_NowUTC)
    Test_AssertTrue(rwPlan15.actionable.HasKey("M_RW_3X"), "battle_rental_win included in AnalyzeActiveMissions when autoBattle=1")

    evPts15 := new SpecialEvent("PtsTest15", SubStr(expFar, 1, 8), SubStr(expFar, 9, 6), "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_0402", "", "", "MI_GR_B2_PTS", "any", 1, 1, 0, 0, 0, 1, 1)
    hcPts15 := {ok: true, hasStatus: true, groupStatus: {MI_GR_B2_PTS: {claimable: 0, incomplete: 2, completed: 0}}, incompleteByGroup: {MI_GR_B2_PTS: ["M_PT_10", "M_PT_20"]}, progressById: {M_PT_10: {current: 6, target: 10}, M_PT_20: {current: 6, target: 20}}, stepsByGroup: {}}
    Test_AssertTrue(Missions_GetBattleRemaining(evPts15, hcPts15, pPlays15, pWins15, botCfg14, metaBt14, pForce15, pPts15, pPtIds15), "battle_points triggers GetBattleRemaining")
    Test_AssertEq(pPts15, 14, "battle_points 6/20 -> remPoints=14")
    Test_AssertTrue(pPtIds15.HasKey("M_PT_10") && pPtIds15.HasKey("M_PT_20"), "battle_points populates outPointIds map")

    evPerm15 := new SpecialEvent("PermTest15", "", "055959", "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_0403", "", "", "MI_GR_B2_PERM", "all_ready", 1, 1, 0, 0, 0, 1, 1, 1)
    Test_AssertTrue(evPerm15.getValidate(), "Permanent event with empty ExpiryDate validates cleanly")
    Test_AssertTrue(!evPerm15.isExpiredSpecialEvent(), "Permanent event never reports expired")
    Test_AssertTrue(!SpecialEvent_IsExpiredByDateTime("", "055959", 1), "SpecialEvent_IsExpiredByDateTime with isPermanent=1 returns false")
    Test_AssertTrue(SpecialEvent_IsExpiredByDateTime("", "055959", 0), "SpecialEvent_IsExpiredByDateTime with empty date and isPermanent=0 returns true")

    ; === 16. Block 2B: Auto-Wishlist priority, blockedBy L, and SpecialEvent autoWishlist ===
    wlJson := "{""version"": 4, ""extractedAt"": ""2026-12-17 14:00:00"", ""groups"": {"
    wlJson .= """MISSION_DESC_GROUP_0410"": {""id"": ""MISSION_DESC_GROUP_0410"", ""num"": 410, "
    wlJson .= """titles"": {""en_US"": ""Wishlist Event""}, ""indexTitles"": {""en_US"": ""Wishlist Event""}, "
    wlJson .= """masterGroupId"": ""MI_GR_B2_WL"", ""category"": 40, ""isPermanent"": 0, "
    wlJson .= """valuableMissionIds"": [""M_WL_MS1""], "
    wlJson .= """missionsByKind"": {""wishlist"": [""M_WL_1""], ""thanks"": [""M_WL_THK""]}}}}"
    f16 := FileOpen(catPath11, "w", "UTF-8")
    f16.Write(wlJson)
    f16.Close()
    FileSetTime, 20261217050505, %catPath11%, M
    SpecialEvent_LoadMissionsLocaleCatalog(true)

    evWlOn := new SpecialEvent("WlOn16", SubStr(expFar, 1, 8), SubStr(expFar, 9, 6), "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_0410", "", "", "MI_GR_B2_WL", "all_ready", 1, 1, 0, 0, 1, 1, 0, 0, 1)
    evWlOff := new SpecialEvent("WlOff16", SubStr(expFar, 1, 8), SubStr(expFar, 9, 6), "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_0410", "", "", "MI_GR_B2_WL", "all_ready", 1, 1, 0, 0, 1, 1, 0, 0, 0)
    hcWl16 := {ok: true, hasStatus: true, groupStatus: {MI_GR_B2_WL: {claimable: 0, incomplete: 2, completed: 0}}, incompleteByGroup: {MI_GR_B2_WL: ["M_WL_THK", "M_WL_1"]}, progressById: {M_WL_THK: {current: 0, target: 3}}, stepsByGroup: {MI_GR_B2_WL: [{id: "M_WL_MS1", cleared: 0, needed: 1}]}}
    Test_AssertTrue(Missions_HasActionableWishlist(evWlOn, hcWl16, botCfg14, metaBt14, A_NowUTC), "Wishlist actionable when autoWishlist=1 and 1 clear needed")
    actWl16 := Missions_GetActionableActiveIds(evWlOn, hcWl16, botCfg14, metaBt14, "", A_NowUTC)
    Test_AssertTrue(actWl16.HasKey("M_WL_1") && !actWl16.HasKey("M_WL_THK"), "Wishlist prioritized over Thanks when only 1 extra mission needed")
    Test_AssertTrue(!Missions_HasActionableWishlist(evWlOff, hcWl16, botCfg14, metaBt14, A_NowUTC), "Wishlist not actionable when autoWishlist=0")
    hcWlBlock16 := {ok: true, hasStatus: true, groupStatus: {MI_GR_B2_WL: {claimable: 0, incomplete: 2, completed: 0}}, incompleteByGroup: {MI_GR_B2_WL: ["M_WL_THK", "M_WL_1"]}, progressById: {M_WL_THK: {current: 0, target: 3}}, stepsByGroup: {MI_GR_B2_WL: [{id: "M_WL_MS1", cleared: 0, needed: 2}]}}
    Test_AssertEq(Missions_ComputeBlockedCapabilities(evWlOff, hcWlBlock16, botCfg14, metaBt14, A_NowUTC), "L", "Wishlist disabled emits blockedBy L")
    Test_AssertTrue(AccountMetadata_IsBlockedByUnlocked("L", {"autoWishlist": 1}, botCfg14, metaBt14), "blockedBy L unlocks when autoWishlist=1")
    Test_AssertTrue(!AccountMetadata_IsBlockedByUnlocked("L", {"autoWishlist": 0}, botCfg14, metaBt14), "blockedBy L stays locked when autoWishlist=0")

    ; === 17. Block 2C: Auto Deck Accessories (sleeves/playmat, BT=1) & blockedBy A ===
    accJson := "{""version"": 4, ""extractedAt"": ""2026-12-17 15:00:00"", ""groups"": {"
    accJson .= """MISSION_DESC_GROUP_0420"": {""id"": ""MISSION_DESC_GROUP_0420"", ""num"": 420, "
    accJson .= """titles"": {""en_US"": ""Accessories Event""}, ""indexTitles"": {""en_US"": ""Accessories Event""}, "
    accJson .= """masterGroupId"": ""MI_GR_B2_ACC"", ""category"": 40, ""isPermanent"": 0, "
    accJson .= """valuableMissionIds"": [""M_ACC_MS1""], "
    accJson .= """missionsByKind"": {""sleeves"": [""M_ACC_SL""], ""playmat"": [""M_ACC_PM""], ""thanks"": [""M_ACC_THK""], ""battle_play"": [""M_ACC_BTL""]}}}}"
    f17 := FileOpen(catPath11, "w", "UTF-8")
    f17.Write(accJson)
    f17.Close()
    FileSetTime, 20261217050606, %catPath11%, M
    SpecialEvent_LoadMissionsLocaleCatalog(true)

    evAccOn := new SpecialEvent("AccOn17", SubStr(expFar, 1, 8), SubStr(expFar, 9, 6), "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_0420", "", "", "MI_GR_B2_ACC", "all_ready", 1, 1, 0, 0, 1, 1, 1, 0, 0, 1)
    evAccOff := new SpecialEvent("AccOff17", SubStr(expFar, 1, 8), SubStr(expFar, 9, 6), "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_0420", "", "", "MI_GR_B2_ACC", "all_ready", 1, 1, 0, 0, 1, 1, 1, 0, 0, 0)
    hcAcc17 := {ok: true, hasStatus: true, groupStatus: {MI_GR_B2_ACC: {claimable: 0, incomplete: 4, completed: 0}}, incompleteByGroup: {MI_GR_B2_ACC: ["M_ACC_BTL", "M_ACC_SL", "M_ACC_THK", "M_ACC_PM"]}, progressById: {M_ACC_THK: {current: 0, target: 3}, M_ACC_BTL: {current: 0, target: 5}}, stepsByGroup: {MI_GR_B2_ACC: [{id: "M_ACC_MS1", cleared: 0, needed: 2}]}}
    Test_AssertTrue(Missions_GetAccessoriesNeeded(evAccOn, hcAcc17, needSl17, needPm17, botCfg14, metaBt14, A_NowUTC), "Accessories actionable with BT=1 and autoAccessories=1")
    Test_AssertTrue(needSl17 && !needPm17, "Needed=2 selects Thanks + Sleeves before Playmat")
    Test_AssertTrue(!Missions_GetAccessoriesNeeded(evAccOn, hcAcc17, needSlNoBt, needPmNoBt, botCfg14, metaNoBt14, A_NowUTC), "Accessories blocked when BT=0")
    actAcc17 := Missions_GetActionableActiveIds(evAccOn, hcAcc17, botCfg14, metaBt14, "", A_NowUTC)
    Test_AssertTrue(actAcc17.HasKey("M_ACC_THK") && (actAcc17.HasKey("M_ACC_SL") || actAcc17.HasKey("M_ACC_PM")) && !actAcc17.HasKey("M_ACC_BTL"), "Accessories prioritized above Battle when 2 clears needed")

    hcAccBlock17 := {ok: true, hasStatus: true, groupStatus: {MI_GR_B2_ACC: {claimable: 0, incomplete: 3, completed: 0}}, incompleteByGroup: {MI_GR_B2_ACC: ["M_ACC_THK", "M_ACC_SL", "M_ACC_BTL"]}, progressById: {M_ACC_THK: {current: 0, target: 3}, M_ACC_BTL: {current: 0, target: 5}}, stepsByGroup: {MI_GR_B2_ACC: [{id: "M_ACC_MS1", cleared: 0, needed: 3}]}}
    Test_AssertEq(Missions_ComputeBlockedCapabilities(evAccOff, hcAccBlock17, botCfg14, metaBt14, A_NowUTC), "A", "Accessories disabled emits blockedBy A")
    Test_AssertTrue(AccountMetadata_IsBlockedByUnlocked("A", {"autoAccessories": 1}, botCfg14, metaBt14), "blockedBy A unlocks when autoAccessories=1 and BT=1")
    Test_AssertTrue(!AccountMetadata_IsBlockedByUnlocked("A", {"autoAccessories": 1}, botCfg14, metaNoBt14), "blockedBy A stays locked when BT=0")
    Test_AssertTrue(!AccountMetadata_IsBlockedByUnlocked("A", {"autoAccessories": 0}, botCfg14, metaBt14), "blockedBy A stays locked when autoAccessories=0")

    ; Claimable normal missions count toward baseClears; claimable milestones do not
    hcAccClaimed1 := {ok: true, hasStatus: true, groupStatus: {MI_GR_B2_ACC: {claimable: 1, incomplete: 2, completed: 1}}, byGroup: {MI_GR_B2_ACC: ["MI_ACC_DONE1"]}, incompleteByGroup: {MI_GR_B2_ACC: ["M_ACC_SL", "M_ACC_PM"]}, progressById: {}, stepsByGroup: {MI_GR_B2_ACC: [{id: "M_ACC_MS1", cleared: 1, needed: 2}]}}
    Test_AssertTrue(!Missions_GetAccessoriesNeeded(evAccOn, hcAccClaimed1, needSlCl1, needPmCl1, botCfg14, metaBt14, A_NowUTC), "Claimable normal mission covers gap=1 so no extra accessories needed")

    hcAccClaimed0 := {ok: true, hasStatus: true, groupStatus: {MI_GR_B2_ACC: {claimable: 1, incomplete: 2, completed: 0}}, byGroup: {MI_GR_B2_ACC: ["MI_ACC_DONE1"]}, incompleteByGroup: {MI_GR_B2_ACC: ["M_ACC_SL", "M_ACC_PM"]}, progressById: {}, stepsByGroup: {MI_GR_B2_ACC: [{id: "M_ACC_MS1", cleared: 0, needed: 2}]}}
    Test_AssertTrue(Missions_GetAccessoriesNeeded(evAccOn, hcAccClaimed0, needSlCl0, needPmCl0, botCfg14, metaBt14, A_NowUTC) && needSlCl0 && !needPmCl0, "Claimable normal mission covers 1 of gap=2 so only sleeves needed")

    hcAccMsClaim := {ok: true, hasStatus: true, groupStatus: {MI_GR_B2_ACC: {claimable: 1, incomplete: 2, completed: 1}}, byGroup: {MI_GR_B2_ACC: ["MI_GR_RS_ACC_MS0"]}, incompleteByGroup: {MI_GR_B2_ACC: ["M_ACC_SL", "M_ACC_PM"]}, progressById: {}, stepsByGroup: {MI_GR_B2_ACC: [{id: "M_ACC_MS1", cleared: 1, needed: 2}]}}
    Test_AssertTrue(Missions_GetAccessoriesNeeded(evAccOn, hcAccMsClaim, needSlMs, needPmMs, botCfg14, metaBt14, A_NowUTC) && needSlMs && !needPmMs, "Claimable milestone ID does not count toward baseClears")

    hcAccReach1 := {ok: true, hasStatus: true, groupStatus: {MI_GR_B2_ACC: {claimable: 1, incomplete: 1, completed: 0}}, byGroup: {MI_GR_B2_ACC: ["MI_ACC_DONE1"]}, incompleteByGroup: {MI_GR_B2_ACC: ["M_ACC_SL"]}, progressById: {}, stepsByGroup: {MI_GR_B2_ACC: [{id: "M_ACC_MS1", cleared: 0, needed: 2}]}}
    planAccReach := Missions_AnalyzeActiveMissions(evAccOn, hcAccReach1, botCfg14, metaBt14, "", A_NowUTC)
    Test_AssertTrue(!planAccReach.hasUnreachableStep && planAccReach.actionable.HasKey("M_ACC_SL"), "Claimable normal mission makes gap=2 reachable with 1 candidate")

    ; === 18. Per-mission Reward column parsing & formatting ===
    SpecialEventMgr_SplitMissionSummaryLine("  - Participate in battles: 1, 3, 5 => 1500 Shinedust, 100 Shop Ticket(s), 1x Booster Pack (Gift)", mRaw18, rRaw18)
    Test_AssertEq(mRaw18, "  - Participate in battles: 1, 3, 5", "SplitMissionSummaryLine strips reward suffix from mission raw text")
    Test_AssertEq(rRaw18, "1500 Shinedust, 100 Shop Ticket(s), 1x Booster Pack (Gift)", "SplitMissionSummaryLine extracts reward suffix")
    Test_AssertEq(SpecialEventMgr_CleanMissionLabel(mRaw18), "Battles (1, 3, 5)", "CleanMissionLabel works cleanly after splitting reward suffix")
    Test_AssertEq(SpecialEventMgr_FormatMissionReward(rRaw18), "1,500 Dust, 100 Shop Tkt, 1 Gift", "FormatMissionReward compacts multi-reward string")

    SpecialEventMgr_SplitMissionSummaryLine("- Log in", mNoRw18, rNoRw18)
    Test_AssertEq(mNoRw18, "- Log in", "SplitMissionSummaryLine leaves line unchanged without separator")
    Test_AssertEq(rNoRw18, "", "SplitMissionSummaryLine yields empty reward without separator")
    Test_AssertEq(SpecialEventMgr_FormatMissionReward(""), "-", "Empty mission reward formats as '-'")
    Test_AssertEq(SpecialEventMgr_FormatMissionReward("60x Pack HG"), "60 Pack HG", "Single Pack HG keeps full formatting")
    Test_AssertEq(SpecialEventMgr_FormatMissionReward("100 Shop Ticket(s)"), "100 Shop Tkt", "Single Shop Ticket abbreviates to Shop Tkt")
    Test_AssertEq(SpecialEventMgr_FormatMissionReward("36x Wonder HG"), "36 Wonder HG", "Single Wonder HG formats cleanly")

    Test_AssertTrue(SpecialEventMgr_IsValuableRewardText("1,500 Dust, 100 Shop Tkt, 1 Gift"), "Mixed Dust/Gift row marked valuable")
    Test_AssertTrue(SpecialEventMgr_IsValuableRewardText("36 Wonder HG"), "Wonder HG row marked valuable")
    Test_AssertTrue(SpecialEventMgr_IsValuableRewardText("60 Pack HG"), "Pack HG row marked valuable")
    Test_AssertTrue(!SpecialEventMgr_IsValuableRewardText("100 Shop Tkt"), "Shop Tkt only row not marked valuable")
    Test_AssertTrue(!SpecialEventMgr_IsValuableRewardText("2 Accessories"), "Accessory only row not marked valuable")
    Test_AssertTrue(!SpecialEventMgr_IsValuableRewardText("12 Trade HG"), "Trade HG only row not marked valuable")
    Test_AssertTrue(!SpecialEventMgr_IsValuableRewardText("-"), "Dash row not marked valuable")

    Test_AssertTrue(SpecialEventMgr_IsExcludedCatalogGroup({id: "MISSION_DESC_GROUP_0022", category: 50}, false), "Premium Missions 0022 excluded without masterData")
    Test_AssertTrue(SpecialEventMgr_IsExcludedCatalogGroup({id: "MISSION_DESC_GROUP_0022", category: 50}, true), "Premium Missions 0022 excluded with masterData")
    Test_AssertTrue(SpecialEventMgr_IsExcludedCatalogGroup({id: "MISSION_DESC_GROUP_0999", category: 50}, true), "Category 50 (Premium) excluded with masterData")
    Test_AssertTrue(!SpecialEventMgr_IsExcludedCatalogGroup({id: "MISSION_DESC_GROUP_0095", category: 40}, true), "Special event category 40 stays included")

    ; === 19. Audit fixes: time range validation, EU dates, Wonder HG milestones, legacy empty date ===
    Test_AssertTrue(SpecialEventMgr_IsValidTime6("055959"), "IsValidTime6 accepts 05:59:59")
    Test_AssertTrue(!SpecialEventMgr_IsValidTime6("259999"), "IsValidTime6 rejects 25:99:99")
    Test_AssertTrue(!SpecialEventMgr_IsValidTime6("240000"), "IsValidTime6 rejects 24:00:00")
    Test_AssertTrue(!SpecialEventMgr_IsValidTime6("126000"), "IsValidTime6 rejects 12:60:00")
    Test_AssertEq(SpecialEventMgr_FormatDateEu("20261225"), "25/12/2026", "FormatDateEu converts YYYYMMDD to DD/MM/YYYY")
    Test_AssertEq(SpecialEventMgr_NormalizeExpiryDateInput("25/12/2026"), "20261225", "NormalizeExpiryDateInput parses EU DD/MM/YYYY")
    Test_AssertEq(SpecialEventMgr_NormalizeExpiryDateInput("31/02/2026"), "", "NormalizeExpiryDateInput rejects invalid calendar date 31/02/2026")
    msWonder19 := SpecialEventMgr_BuildMilestoneSteps("5: 36x Wonder HG | 10: 1x Emblem")
    Test_AssertEq(msWonder19.Length(), 2, "BuildMilestoneSteps parses 2 milestone entries")
    Test_AssertTrue(msWonder19[1].valuable && !msWonder19[2].valuable, "BuildMilestoneSteps highlights Wonder HG as valuable and leaves Emblem non-valuable")

    evLegEmpty19 := new SpecialEvent("LegEmpty19", "", "055959")
    Test_AssertTrue(!evLegEmpty19.isPermanentEvent(), "Legacy event with empty ExpiryDate is NOT treated as permanent")
    evPermWithDate19 := new SpecialEvent("PermDated19", SubStr(expSoon, 1, 8), SubStr(expSoon, 9, 6), "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_0403", "", "", "MI_GR_B2_PERM", "all_ready", 1, 1, 0, 0, 0, 1, 1, 1)
    Test_AssertTrue(!evPermWithDate19.isInLast24Hours(A_NowUTC), "Permanent event ignores isInLast24Hours even with non-empty ExpiryDate")
    Test_AssertEq(evPermWithDate19.getLast24StartUtc(), "", "Permanent event getLast24StartUtc returns empty")

    ; === 20. Per-event daily battle cap helpers & .sevt round-trip ===
    JoinOpts := Func("Test_JoinCsv")
    Test_AssertEq(SpecialEvent_ComputeBattleCapCeiling({battlePlayMaxCount: 1}), 0, "Cap ceiling: play=1 -> 0 (hidden)")
    Test_AssertEq(SpecialEvent_ComputeBattleCapCeiling({battleWinMaxCount: 1}), 0, "Cap ceiling: win=1 -> 0 (hidden)")
    Test_AssertEq(SpecialEvent_ComputeBattleCapCeiling({battleWinMaxCount: 3}), 3, "Cap ceiling: win=3 -> 3")
    Test_AssertEq(SpecialEvent_ComputeBattleCapCeiling({battlePlayMaxCount: 5}), 4, "Cap ceiling: play=5 -> 4")
    Test_AssertEq(SpecialEvent_ComputeBattleCapCeiling({battlePlayMaxCount: 10}), 9, "Cap ceiling: play=10 -> 9")
    Test_AssertEq(SpecialEvent_ComputeBattleCapCeiling({battlePlayMaxCount: 15}), 14, "Cap ceiling: play=15 -> 14")
    Test_AssertEq(SpecialEvent_ComputeBattleCapCeiling({battlePointsMaxCount: 20}), 7, "Cap ceiling: pts=20 -> ceil(20/3)=7")
    Test_AssertEq(SpecialEvent_ComputeBattleCapCeiling({battleWinMaxCount: 150}), 25, "Cap ceiling: win=150 -> clamped at 25")
    Test_AssertEq(SpecialEvent_ComputeBattleCapCeiling({battleRentalWinMaxCount: 4}), 4, "Cap ceiling: rentalWin=4 -> 4")

    Test_AssertEq(SpecialEvent_BuildBattleCapOptions({battlePlayMaxCount: 1}).Length(), 0, "Cap options: play=1 -> []")
    Test_AssertEq(JoinOpts.Call(SpecialEvent_BuildBattleCapOptions({battleWinMaxCount: 3})), "All,1,2,3", "Cap options: win=3")
    Test_AssertEq(JoinOpts.Call(SpecialEvent_BuildBattleCapOptions({battlePlayMaxCount: 5})), "All,1,2,3,4", "Cap options: play=5")
    Test_AssertEq(JoinOpts.Call(SpecialEvent_BuildBattleCapOptions({battlePlayMaxCount: 10})), "All,1,2,3,4,5,6,8", "Cap options: play=10")
    Test_AssertEq(JoinOpts.Call(SpecialEvent_BuildBattleCapOptions({battlePlayMaxCount: 15})), "All,1,2,3,4,5,6,8,10,12", "Cap options: play=15")
    Test_AssertEq(JoinOpts.Call(SpecialEvent_BuildBattleCapOptions({battlePointsMaxCount: 20})), "All,1,2,3,4,5,6", "Cap options: pts=20")
    Test_AssertEq(JoinOpts.Call(SpecialEvent_BuildBattleCapOptions({battleWinMaxCount: 150})), "All,1,2,3,4,5,6,8,10,12,15,20,25", "Cap options: win=150")
    Test_AssertEq(JoinOpts.Call(SpecialEvent_BuildBattleCapOptions({battlePlayMaxCount: 10}, 7)), "All,1,2,3,4,5,6,7,8", "Cap options: preserves custom savedCap=7 in order")

    capAllFile := g_TestBaseDir . "\CapAll.sevt"
    cap5File := g_TestBaseDir . "\Cap5.sevt"
    capOffFile := g_TestBaseDir . "\CapOff.sevt"
    Test_AssertTrue(SpecialEvent_SaveOcrSevt(capAllFile, "CapAll", "20991231", "055959", "", "", "", 0, "MISSION_DESC_GROUP_0900", "", "", "", "any", 1, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0), "SaveOcrSevt with cap=0 (All)")
    FileRead, capAllTxt, %capAllFile%
    Test_AssertTrue(!InStr(capAllTxt, "AutoBattleMaxPerRun="), "cap=0 omits AutoBattleMaxPerRun from .sevt")
    Test_AssertEq(SpecialEvent_ReadAutoBattleMaxPerRun(capAllFile), 0, "ReadAutoBattleMaxPerRun returns 0 when omitted")

    Test_AssertTrue(SpecialEvent_SaveOcrSevt(cap5File, "Cap5", "20991231", "055959", "", "", "", 0, "MISSION_DESC_GROUP_0901", "", "", "", "any", 1, 1, 0, 0, 0, 0, 1, 0, 0, 0, 5), "SaveOcrSevt with cap=5")
    Test_AssertEq(SpecialEvent_ReadAutoBattleMaxPerRun(cap5File), 5, "ReadAutoBattleMaxPerRun round-trips 5")

    Test_AssertTrue(SpecialEvent_SaveOcrSevt(capOffFile, "CapOff", "20991231", "055959", "", "", "", 0, "MISSION_DESC_GROUP_0902", "", "", "", "any", 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 5), "SaveOcrSevt with autoBattle=0 omits cap")
    FileRead, capOffTxt, %capOffFile%
    Test_AssertTrue(!InStr(capOffTxt, "AutoBattleMaxPerRun="), "autoBattle=0 omits AutoBattleMaxPerRun even when cap=5 passed")

    evCap5 := new SpecialEvent("Cap5", "20991231", "055959", "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_0901", "", "", "MI_GR_CAP5", "any", 1, 1, 0, 0, 0, 0, 1, 0, 0, 0, 5)
    Test_AssertEq(evCap5.autoBattleMaxPerRun, 5, "SpecialEvent stores autoBattleMaxPerRun=5 when autoBattle=1")
    evCapOff := new SpecialEvent("CapOff", "20991231", "055959", "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_0902", "", "", "MI_GR_CAPOFF", "any", 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 5)
    Test_AssertEq(evCapOff.autoBattleMaxPerRun, 0, "SpecialEvent zeroes autoBattleMaxPerRun when autoBattle=0")

    FileRemoveDir, %g_TestBaseDir%, 1

    ; --- 12. RAM read scheduling (pre-menu skip, post-claim skip, fetchedAt freshness) ---
    g_TestBaseDir := A_Temp . "\ptcgpb_test_ramopt_" . DllCall("GetCurrentProcessId")
    helperDir12 := g_TestBaseDir . "\Helper"
    FileRemoveDir, %g_TestBaseDir%, 1
    FileCreateDir, %helperDir12%
    catPath12 := helperDir12 . "\missions_locale.json"
    json12 := "{""version"": 3, ""extractedAt"": ""2026-12-30 12:00:00"", ""groups"": {"
    json12 .= """MISSION_DESC_GROUP_1201"": {""id"": ""MISSION_DESC_GROUP_1201"", ""num"": 1201, "
    json12 .= """titles"": {""en_US"": ""Login Event""}, ""indexTitles"": {""en_US"": ""Login Event""}, "
    json12 .= """masterGroupId"": ""MI_GR_OPT_LOGIN"", ""category"": 40, ""isPermanent"": 0, "
    json12 .= """missionsByKind"": {""login"": [""M_L1"", ""M_L2""]}"
    json12 .= "}}}"
    f12 := FileOpen(catPath12, "w", "UTF-8")
    f12.Write(json12)
    f12.Close()
    SpecialEvent_LoadMissionsLocaleCatalog(true)

    evOptLogin := new SpecialEvent("OptLogin", "20991231", "055959", "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_1201", "", "", "MI_GR_OPT_LOGIN", "any", 1, 1, 0, 0, 0, 0, 0)
    evOptBattle := new SpecialEvent("OptBattle", "20991231", "055959", "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_1201", "", "", "MI_GR_OPT_LOGIN", "any", 1, 1, 0, 0, 0, 0, 1)
    evOptLast24h := new SpecialEvent("OptLast24", SubStr(A_NowUTC, 1, 8), "235959", "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_1201", "", "", "MI_GR_OPT_LOGIN", "any", 1, 1, 0, 0, 0, 0, 0)
    botConfig.set("deleteMethod", "Inject Wonderpick 96P+")
    botConfig.set("wonderpickForEventMissions", 0)

    Test_AssertTrue(!Missions_ShouldReadRamBeforeMenu(true, true, false, {}, botConfig, 2, {OptLogin: evOptLogin}), "Pre-menu skip: Daily + 2 packs + login-only event -> false")
    Test_AssertTrue(Missions_ShouldReadRamBeforeMenu(true, true, false, {}, botConfig, 2, {OptBattle: evOptBattle}), "Pre-menu read: event with autoBattle=1 -> true")
    Test_AssertTrue(Missions_ShouldReadRamBeforeMenu(true, true, false, {}, botConfig, 0, {OptLogin: evOptLogin}), "Pre-menu read: 0 packs opened (Inject Rewards) -> true")
    Test_AssertTrue(Missions_ShouldReadRamBeforeMenu(false, true, false, {}, botConfig, 2, {OptLogin: evOptLogin}), "Pre-menu read: claimDaily=false -> true")
    botConfig.set("wonderpickForEventMissions", 1)
    Test_AssertTrue(Missions_ShouldReadRamBeforeMenu(true, true, false, {}, botConfig, 2, {OptLogin: evOptLogin}), "Pre-menu read: wonderpickForEventMissions=1 -> true")
    botConfig.set("wonderpickForEventMissions", 0)

    optGroups := completeGroups.Clone()
    optGroups["MI_GR_OPT_LOGIN"] := {claimable: 1, incomplete: 2, completed: 1}
    hcOptFull := {ok: true, hasStatus: true, groupStatus: optGroups, incompleteByGroup: {MI_GR_OPT_LOGIN: ["M_L1", "M_L2"]}, byGroup: {MI_GR_OPT_LOGIN: ["M_L0"]}, fetchedAt: 1000, isCompleteSnapshot: true}
    hcOptDone := {ok: true, hasStatus: true, groupStatus: optGroups, incompleteByGroup: {MI_GR_OPT_LOGIN: []}, byGroup: {MI_GR_OPT_LOGIN: ["M_L0"]}, fetchedAt: 1000, isCompleteSnapshot: true}
    hcOptPart := {ok: true, hasStatus: true, groupStatus: {MI_GR_OPT_LOGIN: {claimable: 1, incomplete: 2, completed: 1}}, incompleteByGroup: {MI_GR_OPT_LOGIN: ["M_L1", "M_L2"]}, byGroup: {}, fetchedAt: 1000, isCompleteSnapshot: false}

    Test_AssertTrue(Missions_CanSkipPostClaimRamRead(evOptLogin, hcOptFull, botConfig, {}, true, false), "Post-claim skip: visually cleared + complete + future incomplete -> true")
    Test_AssertTrue(!Missions_CanSkipPostClaimRamRead(evOptLogin, hcOptFull, botConfig, {}, false, false), "Post-claim read: not visually cleared -> false")
    Test_AssertTrue(!Missions_CanSkipPostClaimRamRead(evOptLogin, hcOptDone, botConfig, {}, true, false), "Post-claim read: compRem=0 -> false")
    Test_AssertTrue(!Missions_CanSkipPostClaimRamRead(evOptLast24h, hcOptFull, botConfig, {}, true, false), "Post-claim read: last 24h -> false")
    Test_AssertTrue(!Missions_CanSkipPostClaimRamRead(evOptLogin, hcOptPart, botConfig, {}, true, false), "Post-claim read: incomplete snapshot -> false")

    evListOpt := {OptLogin: evOptLogin}
    claimedOpt := {OptLogin: true}
    Test_AssertTrue(Missions_IsPostClaimsFresh(hcOptFull, {ok: true, fetchedAt: 1005, byGroup: {MI_GR_OPT_LOGIN: ["M_L0"]}}, claimedOpt, evListOpt), "Freshness: post.fetchedAt > pre.fetchedAt -> true")
    Test_AssertTrue(!Missions_IsPostClaimsFresh(hcOptFull, {ok: true, fetchedAt: 999, byGroup: {}}, claimedOpt, evListOpt), "Freshness: post.fetchedAt < pre.fetchedAt -> false")
    Test_AssertTrue(!Missions_IsPostClaimsFresh(hcOptFull, {ok: true, fetchedAt: 1000, byGroup: {MI_GR_OPT_LOGIN: ["M_L0"]}}, claimedOpt, evListOpt), "Freshness: same fetchedAt + claimed event still present -> false")
    Test_AssertTrue(Missions_IsPostClaimsFresh(hcOptFull, {ok: true, fetchedAt: 1000, byGroup: {}}, claimedOpt, evListOpt), "Freshness: same fetchedAt + claimed event cleared -> true")
    Test_AssertTrue(Missions_IsPostClaimsFresh(hcOptFull, {ok: true, fetchedAt: 0, byGroup: {}}, claimedOpt, evListOpt), "Freshness: legacy helper fetchedAt=0 -> true")

    ; === 22. Skip watch-cards when no pending special event can award direct cards ===
    FileCreateDir, %g_TestBaseDir%\Helper
    testCatJson := "{""extractedAt"":""2026-12-30T00:00:00Z"",""groups"":{"
        . """MISSION_DESC_GROUP_9001"":{""category"":2,""isPermanent"":0,""titles"":{""en_US"":""No Card Event""},""summaryLines"":[""Rewards: 120x Pack HG, 120x Wonder HG, 10000 Shinedust, 90 Shop Ticket(s), 15x Booster Pack (Gift), 3x Accessory, 24x Trade HG""]},"
        . """MISSION_DESC_GROUP_9002"":{""category"":2,""isPermanent"":0,""titles"":{""en_US"":""Promo Card Event""},""summaryLines"":[""Rewards: 3x Promo Card, 84x Pack HG""]},"
        . """MISSION_DESC_GROUP_9003"":{""category"":2,""isPermanent"":0,""titles"":{""en_US"":""Trainer Card Event""},""summaryLines"":[""Rewards: 6x Trainer Card""]},"
        . """MISSION_DESC_GROUP_9004"":{""category"":2,""isPermanent"":0,""titles"":{""en_US"":""Deck Event""},""summaryLines"":[""Rewards: 1x Elite/Theme Deck""]},"
        . """MISSION_DESC_GROUP_9005"":{""category"":2,""isPermanent"":0,""titles"":{""en_US"":""No Rewards Line""},""summaryLines"":[""Period: 2026-12-25""]},"
        . """MISSION_DESC_GROUP_9006"":{""category"":2,""isPermanent"":0,""titles"":{""en_US"":""Empty Summary""},""summaryLines"":[]}"
        . "}}"
    catFile := FileOpen(g_TestBaseDir . "\Helper\missions_locale.json", "w", "UTF-8-RAW")
    catFile.Write(testCatJson)
    catFile.Close()
    SpecialEvent_LoadMissionsLocaleCatalog(true)

    evNoCard := new SpecialEvent("NoCard", "20990101", "055959", "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_9001")
    evPromo := new SpecialEvent("Promo", "20990101", "055959", "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_9002")
    evTrainer := new SpecialEvent("Trainer", "20990101", "055959", "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_9003")
    evDeck := new SpecialEvent("Deck", "20990101", "055959", "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_9004")
    evNoLine := new SpecialEvent("NoLine", "20990101", "055959", "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_9005")
    evEmpty := new SpecialEvent("Empty", "20990101", "055959", "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_9006")
    evElite := new SpecialEvent("Elite", "20990101", "055959", "", "", "", "", 1, "", "", 1, "MISSION_DESC_GROUP_9001")
    evLegacy := new SpecialEvent("Legacy", "20990101", "055959", "", "", "", "", 1, "", "", 0, "")
    evMissing := new SpecialEvent("Missing", "20990101", "055959", "", "", "", "", 1, "", "", 0, "MISSION_DESC_GROUP_9999")

    Test_AssertTrue(!evNoCard.mayAwardDirectCards(), "mayAwardDirectCards: Gift Pack / HG / Shinedust / Accessory only -> false")
    Test_AssertTrue(evPromo.mayAwardDirectCards(), "mayAwardDirectCards: Promo Card -> true")
    Test_AssertTrue(evTrainer.mayAwardDirectCards(), "mayAwardDirectCards: Trainer Card -> true")
    Test_AssertTrue(evDeck.mayAwardDirectCards(), "mayAwardDirectCards: Elite/Theme Deck -> true")
    Test_AssertTrue(evNoLine.mayAwardDirectCards(), "mayAwardDirectCards: missing Rewards line fails safe -> true")
    Test_AssertTrue(evEmpty.mayAwardDirectCards(), "mayAwardDirectCards: empty summaryLines fails safe -> true")
    Test_AssertTrue(evElite.mayAwardDirectCards(), "mayAwardDirectCards: isEliteDeck=1 overrides catalog -> true")
    Test_AssertTrue(evLegacy.mayAwardDirectCards(), "mayAwardDirectCards: legacy non-modern event fails safe -> true")
    Test_AssertTrue(evMissing.mayAwardDirectCards(), "mayAwardDirectCards: missing catalog group fails safe -> true")

    Test_AssertTrue(!Missions_AnyPendingEventMayAwardCards({}, {NoCard: evNoCard}), "AnyPendingEventMayAwardCards: only non-card event -> false")
    Test_AssertTrue(Missions_AnyPendingEventMayAwardCards({}, {NoCard: evNoCard, Promo: evPromo}), "AnyPendingEventMayAwardCards: pending card event -> true")
    Test_AssertTrue(!Missions_AnyPendingEventMayAwardCards({Promo: true}, {NoCard: evNoCard, Promo: evPromo}), "AnyPendingEventMayAwardCards: card event already done -> false")
    Test_AssertTrue(Missions_AnyPendingEventMayAwardCards({}, ""), "AnyPendingEventMayAwardCards: invalid event map fails safe -> true")

    FileRemoveDir, %g_TestBaseDir%, 1

    if (g_TestFailures > 0) {
        Test_WriteErr("Test-SpecialMissions FAILED: " . g_TestFailures . "/" . g_TestTotal . " assertions failed`n")
        ExitApp, 1
    }
    Test_WriteOut("Test-SpecialMissions PASS: " . g_TestTotal . "/" . g_TestTotal . " assertions passed`n")
    ExitApp, 0
}

RunAllTests()

; === Minimal test harness classes & no-op stubs for standalone AHK load ===
class TestSessionStub {
    data := {}
    get(k) {
        return this.data.HasKey(k) ? this.data[k] : ""
    }
    set(k, v) {
        this.data[k] := v
    }
}

class TestBotConfigStub {
    data := {}
    get(k) {
        return this.data.HasKey(k) ? this.data[k] : ""
    }
    set(k, v, sec := "") {
        this.data[k] := v
    }
}

getScriptBaseFolder() {
    global g_TestBaseDir
    return g_TestBaseDir
}
DismissMainCloseAlertWindow(p*) {
    return false
}
DownloadUpdate(p*) {
    return false
}
getPackCoordXInHome(p*) {
    return 0
}
GetPackFavoriteHomeX(p*) {
    return 0
}
GetPackFavoritePointsX(p*) {
    return 0
}
TryRecoverWelcomeBackMissionsAfterPack(p*) {
    return false
}
SetBeginnerMissionsDone(p*) {
    return
}
SetConfiguredGameSpeed(p*) {
    return
}
SetLastPackPulledNow(p*) {
    return
}
writeLastActivityEpoch(p*) {
    return
}
FindPackStats(p*) {
    return false
}
LogThrottled(p*) {
    return
}
PackMethod_RenewFriends(p*) {
    return
}
RemoveFriends(p*) {
    return
}
adbSwipe_wbb(p*) {
    return
}
CardDetection_FlushPendingGodPack(p*) {
    return
}
Coordinate(p*) {
    return {x: 0, y: 0}
}
LogInfo(p*) {
    return
}
LogWarn(p*) {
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
Delay(p*) {
    return
}
DelayH(p*) {
    return
}
adbClick(p*) {
    return
}
adbClick_wbb(p*) {
    return
}
adbInputEvent(p*) {
    return
}
adbSwipe(p*) {
    return
}
adbWriteRaw(p*) {
    return ""
}
adbTakeScreenshot(p*) {
    return
}
FindOrLoseImage(p*) {
    return false
}
FindImageAndClick(p*) {
    return false
}
getMuMuHwnd(t := "") {
    return 0
}
MuMuBias() {
    return 0
}
ImageFrameCache_Invalidate() {
    return
}
ImageFrameCache_Get(h) {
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
CreateStatusMessage(p*) {
    return
}
GoToMain() {
    return
}
SetGameSpeed(s) {
    return
}
RapidOcr_FindExe(ByRef d := "") {
    return ""
}
RapidOcr_Run(f, l, x1 := 0, y1 := 0, x2 := 0, y2 := 0) {
    return []
}
AdbAddress() {
    return ""
}
TerminateHelper() {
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
startPreProcess(m := "") {
    return
}
restartGameInstance(r := "") {
    return
}
CheckPack(f := false) {
    return
}
DoWonderPickOnly(maxPicks := 1, setFlagOnSuccess := true) {
    return {picked: maxPicks, exhausted: false}
}
EnsurePTCGPBHelperInstalled() {
    return false
}
GetPtcgpbMissionClaims(t := 1) {
    return {ok: false}
}
GetPtcgpbPresentsInfo(t := 1, m := 200) {
    return {ok: false}
}
AccountEligibility_NeedsSpecialMissionClaim(m) {
    return false
}
AccountEligibility_GetFlag(m, f) {
    if (!IsObject(m) || !IsObject(m["flags"]) || !m["flags"].HasKey(f) || !IsObject(m["flags"][f]))
        return ""
    return m["flags"][f]
}
AccountEligibility_FlagIsExpired(m, f, h := 24) {
    if (!IsObject(m) || !IsObject(m["flags"]) || !m["flags"].HasKey(f) || !IsObject(m["flags"][f]))
        return true
    fo := m["flags"][f]
    if (!fo["value"])
        return true
    if (fo["validUntil"] != "")
        return A_Now >= fo["validUntil"]
    return false
}
setMetaData() {
    return
}
Test_JoinCsv(arr) {
    out := ""
    for i, v in arr
        out .= (i > 1 ? "," : "") . v
    return out
}
HasFlagInMetadata(f, fl) {
    return false
}
InitPackOpening(e := false) {
    return
}
isTerminatePTCGPHelperApp() {
    return false
}
HelperHasCardResult() {
    return false
}
ReadEliteDeckResult(t := 45) {
    return false
}
SavePackOpeningMissionUserPrefsSnapshot(s := "") {
    return
}
PullPackOpeningMissionUserPrefsSnapshot(s := "", d := "", p := "") {
    return
}
PullPackOpeningResultLog(d := "", p := "") {
    return
}
RecoverPack() {
    return false
}
LogToCardDatabase(r) {
    return
}
AddShinedustToDatabase(v) {
    return
}
doesMissionUserPrefsExist() {
    return true
}
OpenPack(n := "") {
    return
}
getColorChangeButton() {
    return false
}
Missions_StubOnly() {
    return
}
BotBattleTutorial_RunStepUpBattles(p := 0, w := 0, r := false, pids := "", pts := 0, cap := 0) {
    return {ok: true, capped: false, plays: p, wins: w, attempts: p}
}
BotBattleTutorial_ApplyDeckAccessories(sl := true, pm := true) {
    return true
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
Prof_Scope(p*) {
    return ""
}
CardDetection_HasPendingGodPack(p*) {
    return false
}
ParsePackResultOutput(p*) {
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
LogUserAction(p*) {
    return
}
DismissCardDexSwipeRegister(ByRef hits) {
    return false
}

#Include %A_ScriptDir%\..\Scripts\Include\UiTheme.ahk
#Include %A_ScriptDir%\..\Scripts\Include\SpecialEventManager.ahk
