;===============================================================================
; BattleCatalog.ahk - Solo battle catalog parser, Config\BattleManager.ini persistence,
;                     target selection, prerequisite checks & reward summaries.
;===============================================================================

BattleCatalog_Path() {
    return getScriptBaseFolder() . "\Helper\battles_locale.json"
}

BattleConfig_Path() {
    baseDir := getScriptBaseFolder()
    cfgDir := baseDir . "\Config"
    if (!FileExist(cfgDir))
        FileCreateDir, %cfgDir%
    newPath := cfgDir . "\BattleManager.ini"
    legacyPath := baseDir . "\BattleManager.ini"
    if (!FileExist(newPath) && FileExist(legacyPath)) {
        try FileMove, %legacyPath%, %newPath%, 0
        if (!FileExist(newPath)) {
            try FileCopy, %legacyPath%, %newPath%, 0
        }
    }
    return newPath
}

BattleCatalog_FindMatchingBracket(ByRef text, openPos, openCh := "[", closeCh := "]") {
    len := StrLen(text)
    if (openPos <= 0 || openPos > len)
        return 0
    depth := 0
    inStr := false
    i := openPos
    While (i <= len) {
        ch := SubStr(text, i, 1)
        if (inStr) {
            if (ch = "\") {
                i += 2
                continue
            }
            if (ch = """")
                inStr := false
        } else {
            if (ch = """") {
                inStr := true
            } else if (ch = openCh) {
                depth++
            } else if (ch = closeCh) {
                depth--
                if (depth = 0)
                    return i
            }
        }
        i++
    }
    return 0
}

BattleCatalog_SplitTopLevelObjects(ByRef arrayBody) {
    objs := []
    len := StrLen(arrayBody)
    i := 1
    While (i <= len) {
        p := InStr(arrayBody, "{", , i)
        if (!p)
            break
        q := InStr(arrayBody, """", , i)
        if (q && q < p) {
            if (SpecialEvent_ReadJsonString(arrayBody, q, dummy, nextP)) {
                i := nextP
                continue
            }
        }
        endPos := SpecialEvent_FindMatchingBrace(arrayBody, p)
        if (!endPos)
            break
        objs.Push(SubStr(arrayBody, p + 1, endPos - p - 1))
        i := endPos + 1
    }
    return objs
}

BattleCatalog_ReadJsonFieldBool(ByRef body, fieldName, defaultVal := false) {
    pat := """" . fieldName . """\s*:\s*(true|false)"
    if (RegExMatch(body, "i)" . pat, m)) {
        StringLower, val, m1
        return (val = "true")
    }
    return defaultVal ? true : false
}

BattleCatalog_ParseStringMap(ByRef body, fieldName) {
    pat := """" . fieldName . """\s*:\s*\{"
    p := RegExMatch(body, pat, m)
    if (!p)
        return {}
    sPos := p + StrLen(m) - 1
    ePos := SpecialEvent_FindMatchingBrace(body, sPos)
    if (!ePos)
        return {}
    return SpecialEvent_ParseFlatStringObject(SubStr(body, sPos, ePos - sPos + 1))
}

BattleCatalog_ExtractArrayBody(ByRef body, fieldName) {
    pat := """" . fieldName . """\s*:\s*\["
    p := RegExMatch(body, pat, m)
    if (!p)
        return ""
    sPos := p + StrLen(m) - 1
    ePos := BattleCatalog_FindMatchingBracket(body, sPos, "[", "]")
    if (!ePos || ePos <= sPos + 1)
        return ""
    return SubStr(body, sPos + 1, ePos - sPos - 1)
}

BattleCatalog_ParseRewardsArray(ByRef body, fieldName) {
    rewards := []
    arrBody := BattleCatalog_ExtractArrayBody(body, fieldName)
    if (arrBody = "")
        return rewards
    for _, objBody in BattleCatalog_SplitTopLevelObjects(arrBody) {
        rw := {}
        rw.rewardId := SpecialEvent_ReadJsonFieldStr(objBody, "rewardId")
        rw.itemType := SpecialEvent_ReadJsonFieldInt(objBody, "itemType", 0)
        rw.itemId := SpecialEvent_ReadJsonFieldStr(objBody, "itemId")
        rw.amount := SpecialEvent_ReadJsonFieldInt(objBody, "amount", 0)
        rw.probabilityPerMil := SpecialEvent_ReadJsonFieldInt(objBody, "probabilityPerMil", 0)
        rw.scheduleActive := BattleCatalog_ReadJsonFieldBool(objBody, "scheduleActive", true)
        rw.label := SpecialEvent_ReadJsonFieldStr(objBody, "label")
        if (rw.label = "" && rw.rewardId != "")
            rw.label := rw.rewardId
        rewards.Push(rw)
    }
    return rewards
}

BattleCatalog_ParseHourglassTasksArray(ByRef body, fieldName := "hourglassTasks") {
    tasks := []
    arrBody := BattleCatalog_ExtractArrayBody(body, fieldName)
    if (arrBody = "")
        return tasks
    for _, objBody in BattleCatalog_SplitTopLevelObjects(arrBody) {
        tid := SpecialEvent_ReadJsonFieldStr(objBody, "battleTryId")
        target := SpecialEvent_ReadJsonFieldInt(objBody, "targetCount", 0)
        hg := SpecialEvent_ReadJsonFieldInt(objBody, "packHourglass", 0)
        if (tid != "" && hg > 0)
            tasks.Push({battleTryId: tid, targetCount: target, packHourglass: hg})
    }
    return tasks
}

BattleCatalog_ParseGroupEntries(ByRef body) {
    entries := []
    arrBody := BattleCatalog_ExtractArrayBody(body, "battles")
    if (arrBody = "")
        return entries
    for _, objBody in BattleCatalog_SplitTopLevelObjects(arrBody) {
        b := {}
        b.battleId := SpecialEvent_ReadJsonFieldStr(objBody, "battleId")
        if (b.battleId = "")
            continue
        b.kind := SpecialEvent_ReadJsonFieldStr(objBody, "kind")
        b.groupId := SpecialEvent_ReadJsonFieldStr(objBody, "groupId")
        b.expansionId := SpecialEvent_ReadJsonFieldStr(objBody, "expansionId")
        b.difficulty := SpecialEvent_ReadJsonFieldInt(objBody, "difficulty", 0)
        b.difficultyLabel := SpecialEvent_ReadJsonFieldStr(objBody, "difficultyLabel")
        b.sortOrder := SpecialEvent_ReadJsonFieldInt(objBody, "sortOrder", 0)
        b.titles := BattleCatalog_ParseStringMap(objBody, "titles")
        b.npcDeckId := SpecialEvent_ReadJsonFieldStr(objBody, "npcDeckId")
        b.requiredPower := SpecialEvent_ReadJsonFieldInt(objBody, "requiredPower", 0)
        b.openConditions := SpecialEvent_ReadJsonStringArray(objBody, "openConditions")
        b.battleTryCount := SpecialEvent_ReadJsonFieldInt(objBody, "battleTryCount", 0)
        b.hourglassTasks := BattleCatalog_ParseHourglassTasksArray(objBody, "hourglassTasks")
        b.clearRewards := BattleCatalog_ParseRewardsArray(objBody, "clearRewards")
        b.dropRewards := BattleCatalog_ParseRewardsArray(objBody, "dropRewards")
        entries.Push(b)
    }
    return entries
}

BattleCatalog_StripNestedFields(ByRef objBody) {
    hdr := objBody
    Loop {
        bPos := RegExMatch(hdr, """battles""\s*:\s*\[", bm)
        if (!bPos)
            break
        bs := bPos + StrLen(bm) - 1
        be := BattleCatalog_FindMatchingBracket(hdr, bs, "[", "]")
        if (!be)
            break
        hdr := SubStr(hdr, 1, bPos - 1) . SubStr(hdr, be + 1)
    }
    Loop {
        cPos := RegExMatch(hdr, """campaign""\s*:\s*\{", cm)
        if (!cPos)
            break
        cs := cPos + StrLen(cm) - 1
        ce := SpecialEvent_FindMatchingBrace(hdr, cs)
        if (!ce)
            break
        hdr := SubStr(hdr, 1, cPos - 1) . SubStr(hdr, ce + 1)
    }
    return hdr
}

BattleCatalog_ParseGroupsSection(ByRef jsonText, sectionName) {
    groups := []
    arrBody := BattleCatalog_ExtractArrayBody(jsonText, sectionName)
    if (arrBody = "")
        return groups
    for _, objBody in BattleCatalog_SplitTopLevelObjects(arrBody) {
        hdrBody := BattleCatalog_StripNestedFields(objBody)
        g := {}
        g.groupId := SpecialEvent_ReadJsonFieldStr(hdrBody, "groupId")
        g.kind := SpecialEvent_ReadJsonFieldStr(hdrBody, "kind")
        g.expansionId := SpecialEvent_ReadJsonFieldStr(hdrBody, "expansionId")
        g.titles := BattleCatalog_ParseStringMap(hdrBody, "titles")
        g.openAt := SpecialEvent_ReadJsonFieldStr(hdrBody, "openAt")
        g.closeAt := SpecialEvent_ReadJsonFieldStr(hdrBody, "closeAt")
        g.expiryDate := SpecialEvent_ReadJsonFieldStr(hdrBody, "expiryDate")
        g.expiryTime := SpecialEvent_ReadJsonFieldStr(hdrBody, "expiryTime")
        g.eventPowerLimit := SpecialEvent_ReadJsonFieldInt(hdrBody, "eventPowerLimit", 0)
        g.eventHealSeconds := SpecialEvent_ReadJsonFieldInt(hdrBody, "eventHealSeconds", 0)
        g.campaign := ""
        cPos := RegExMatch(objBody, """campaign""\s*:\s*\{", cm)
        if (cPos) {
            cs := cPos + StrLen(cm) - 1
            ce := SpecialEvent_FindMatchingBrace(objBody, cs)
            if (ce) {
                cBody := SubStr(objBody, cs + 1, ce - cs - 1)
                g.campaign := {}
                g.campaign.campaignId := SpecialEvent_ReadJsonFieldStr(cBody, "campaignId")
                g.campaign.openAt := SpecialEvent_ReadJsonFieldStr(cBody, "openAt")
                g.campaign.closeAt := SpecialEvent_ReadJsonFieldStr(cBody, "closeAt")
                g.campaign.active := BattleCatalog_ReadJsonFieldBool(cBody, "active", false)
            }
        }
        g.battles := BattleCatalog_ParseGroupEntries(objBody)
        groups.Push(g)
    }
    return groups
}

BattleCatalog_ParseRentalDecks(ByRef jsonText) {
    decks := []
    arrBody := BattleCatalog_ExtractArrayBody(jsonText, "rentalDecks")
    if (arrBody = "")
        return decks
    for _, objBody in BattleCatalog_SplitTopLevelObjects(arrBody) {
        d := {}
        d.rentalDeckId := SpecialEvent_ReadJsonFieldStr(objBody, "rentalDeckId")
        if (d.rentalDeckId = "")
            continue
        d.expansionId := SpecialEvent_ReadJsonFieldStr(objBody, "expansionId")
        d.sortOrder := SpecialEvent_ReadJsonFieldInt(objBody, "sortOrder", 0)
        d.titles := BattleCatalog_ParseStringMap(objBody, "titles")
        d.openAt := SpecialEvent_ReadJsonFieldStr(objBody, "openAt")
        d.closeAt := SpecialEvent_ReadJsonFieldStr(objBody, "closeAt")
        d.active := BattleCatalog_ReadJsonFieldBool(objBody, "active", true)
        decks.Push(d)
    }
    return decks
}

BattleCatalog_ParseUILabels(ByRef jsonText) {
    res := {recommended: {}, difficulties: {}}
    p := RegExMatch(jsonText, """uiLabels""\s*:\s*\{", m)
    if (!p)
        return res
    sPos := p + StrLen(m) - 1
    ePos := SpecialEvent_FindMatchingBrace(jsonText, sPos)
    if (!ePos)
        return res
    uiBody := SubStr(jsonText, sPos, ePos - sPos + 1)
    res.recommended := BattleCatalog_ParseStringMap(uiBody, "recommended")
    dp := RegExMatch(uiBody, """difficulties""\s*:\s*\{", dm)
    if (dp) {
        ds := dp + StrLen(dm) - 1
        de := SpecialEvent_FindMatchingBrace(uiBody, ds)
        if (de) {
            dBody := SubStr(uiBody, ds, de - ds + 1)
            for _, tier in [1, 2, 3, 4]
                res.difficulties[tier] := BattleCatalog_ParseStringMap(dBody, tier . "")
        }
    }
    return res
}

BattleCatalog_ExpectedVersion() {
    return 4
}

BattleCatalog_ParseFileInfo(path) {
    empty := {ok: false, version: 0, extractedAt: "", rewardChangesAt: [], missingTables: [], battleCount: 0}
    if (path = "" || !FileExist(path))
        return empty
    FileRead, jsonText, *P65001 %path%
    if (Trim(jsonText) = "")
        return empty
    version := SpecialEvent_ReadJsonFieldInt(jsonText, "version", 0)
    extractedAt := SpecialEvent_ReadJsonFieldStr(jsonText, "extractedAt")
    rewardChangesAt := SpecialEvent_ReadJsonStringArray(jsonText, "rewardChangesAt")
    missingTables := SpecialEvent_ReadJsonStringArray(jsonText, "missingTables")
    stepUpGroups := BattleCatalog_ParseGroupsSection(jsonText, "stepUpGroups")
    randomGroups := BattleCatalog_ParseGroupsSection(jsonText, "randomGroups")
    eventGroups := BattleCatalog_ParseGroupsSection(jsonText, "eventGroups")
    battleCount := 0
    for _, grpList in [stepUpGroups, randomGroups, eventGroups] {
        for _, g in grpList {
            if (IsObject(g.battles))
                battleCount += g.battles.Length()
        }
    }
    return {ok: true, version: version, extractedAt: extractedAt, rewardChangesAt: rewardChangesAt, missingTables: missingTables, battleCount: battleCount}
}

BattleCatalog_HasMissingCoreTable(missingTables) {
    static core := {"SoloStepupBattleGroup": true
        , "SoloStepupBattle": true
        , "SoloRandomBattleEventGroup": true
        , "SoloRandomBattle": true
        , "SoloRandomBattleCampaignDetail": true
        , "SoloEventBattleGroup": true
        , "SoloEventBattle": true
        , "SoloBattleTry": true}
    if (!IsObject(missingTables))
        return false
    for _, tbl in missingTables {
        if (core.HasKey(Trim(tbl)))
            return true
    }
    return false
}

BattleCatalog_ShouldReplaceExisting(existingPath, candidatePath) {
    if (!FileExist(existingPath))
        return true
    cand := BattleCatalog_ParseFileInfo(candidatePath)
    if (!cand.ok)
        return false
    exist := BattleCatalog_ParseFileInfo(existingPath)
    if (!exist.ok || exist.battleCount <= 0)
        return true
    existHasMissing := BattleCatalog_HasMissingCoreTable(exist.missingTables)
    candHasMissing := BattleCatalog_HasMissingCoreTable(cand.missingTables)
    if (!existHasMissing && (cand.battleCount <= 0 || candHasMissing))
        return false
    return true
}

BattleCatalog_Load(forceReload := false) {
    static cached := "", cachedMtime := "", cachedSize := -1, cachedPath := ""

    path := BattleCatalog_Path()
    curMtime := "", curSize := 0
    if (FileExist(path)) {
        FileGetTime, curMtime, %path%, M
        FileGetSize, curSize, %path%
    }
    if (!forceReload && IsObject(cached) && path = cachedPath && curMtime = cachedMtime && curSize = cachedSize)
        return cached

    empty := {ok: false, version: 0, path: path, extractedAt: "", rewardChangesAt: [], missingTables: [], uiLabels: {recommended: {}, difficulties: {}}, stepUpGroups: [], randomGroups: [], eventGroups: [], rentalDecks: [], allBattles: [], byId: {}, rentalById: {}}
    if (!FileExist(path)) {
        cached := empty
        cachedMtime := curMtime
        cachedSize := curSize
        cachedPath := path
        return cached
    }

    FileRead, jsonText, *P65001 %path%
    if (Trim(jsonText) = "") {
        cached := empty
        cachedMtime := curMtime
        cachedSize := curSize
        cachedPath := path
        return cached
    }

    version := SpecialEvent_ReadJsonFieldInt(jsonText, "version", 0)
    extractedAt := SpecialEvent_ReadJsonFieldStr(jsonText, "extractedAt")
    rewardChangesAt := SpecialEvent_ReadJsonStringArray(jsonText, "rewardChangesAt")
    missingTables := SpecialEvent_ReadJsonStringArray(jsonText, "missingTables")
    uiLabels := BattleCatalog_ParseUILabels(jsonText)
    stepUpGroups := BattleCatalog_ParseGroupsSection(jsonText, "stepUpGroups")
    randomGroups := BattleCatalog_ParseGroupsSection(jsonText, "randomGroups")
    eventGroups := BattleCatalog_ParseGroupsSection(jsonText, "eventGroups")
    rentalDecks := BattleCatalog_ParseRentalDecks(jsonText)

    allBattles := []
    byId := {}
    for _, grpList in [stepUpGroups, randomGroups, eventGroups] {
        for _, g in grpList {
            if (!IsObject(g.battles))
                continue
            for _, b in g.battles {
                allBattles.Push(b)
                byId[b.battleId] := b
            }
        }
    }

    rentalById := {}
    for _, d in rentalDecks
        rentalById[d.rentalDeckId] := d

    res := {ok: true
        , version: version
        , path: path
        , extractedAt: extractedAt
        , rewardChangesAt: rewardChangesAt
        , missingTables: missingTables
        , uiLabels: uiLabels
        , stepUpGroups: stepUpGroups
        , randomGroups: randomGroups
        , eventGroups: eventGroups
        , rentalDecks: rentalDecks
        , allBattles: allBattles
        , byId: byId
        , rentalById: rentalById}
    cached := res
    cachedMtime := curMtime
    cachedSize := curSize
    cachedPath := path
    return cached
}

BattleCatalog_MapLangToLocale(lang) {
    return SpecialEvent_MapLangToLocale(lang)
}

BattleCatalog_GetClientLocaleKey() {
    global session, botConfig
    lang := ""
    if (IsObject(session))
        lang := Trim(session.get("language"))
    if (lang = "" && IsObject(session)) {
        metaFn := Func("AccountMetadata_Get")
        if (metaFn) {
            accountMeta := metaFn.Call(session.get("scriptName"), session.get("accountFileName"), session.get("loadedAccount"))
            if (IsObject(accountMeta))
                lang := Trim(accountMeta["language"])
        }
    }
    if (lang = "" && IsObject(botConfig))
        lang := Trim(botConfig.get("clientLanguage"))
    loc := BattleCatalog_MapLangToLocale(lang)
    return (loc != "") ? loc : "en_US"
}

BattleCatalog_GetLocalizedTitle(titlesObj, fallback := "", localeOverride := "") {
    global botConfig

    if (!IsObject(titlesObj))
        return fallback
    langKey := "en_US"
    if (Trim(localeOverride) != "") {
        mapped := BattleCatalog_MapLangToLocale(localeOverride)
        langKey := (mapped != "") ? mapped : Trim(localeOverride)
    } else if (IsObject(botConfig)) {
        mapped := BattleCatalog_MapLangToLocale(botConfig.get("BotLanguage"))
        if (mapped != "")
            langKey := mapped
    }
    if (titlesObj.HasKey(langKey) && Trim(titlesObj[langKey]) != "")
        return titlesObj[langKey]
    if (titlesObj.HasKey("en_US") && Trim(titlesObj["en_US"]) != "")
        return titlesObj["en_US"]
    for _, v in titlesObj {
        if (Trim(v) != "")
            return v
    }
    return fallback
}

BattleCatalog_FormatDateEU(yyyymmdd) {
    return SpecialEvent_FormatDateEu(yyyymmdd)
}

BattleCatalog_FormatDateTimeEU(isoOrCompact) {
    s := Trim(isoOrCompact)
    if (RegExMatch(s, "^(\d{4})-(\d{2})-(\d{2})\s+(\d{2}):(\d{2})", m))
        return m3 . "/" . m2 . "/" . m1 . " " . m4 . ":" . m5 . " UTC"
    if (RegExMatch(s, "^(\d{4})(\d{2})(\d{2})(\d{2})(\d{2})", m))
        return m3 . "/" . m2 . "/" . m1 . " " . m4 . ":" . m5 . " UTC"
    return s
}

BattleCatalog_GetUtcTimestampCompact() {
    VarSetCapacity(st, 16, 0)
    DllCall("kernel32\GetSystemTime", "Ptr", &st)
    yr := NumGet(st, 0, "UShort")
    mo := NumGet(st, 2, "UShort")
    dy := NumGet(st, 6, "UShort")
    hr := NumGet(st, 8, "UShort")
    mn := NumGet(st, 10, "UShort")
    sc := NumGet(st, 12, "UShort")
    return Format("{:04d}{:02d}{:02d}{:02d}{:02d}{:02d}", yr, mo, dy, hr, mn, sc)
}

BattleCatalog_IsGroupExpired(grp, nowUtc := "") {
    if (!IsObject(grp))
        return false
    closeTs := Trim(grp.closeAt)
    if (StrLen(closeTs) < 14 && StrLen(Trim(grp.expiryDate)) >= 8) {
        expTime := Trim(grp.expiryTime)
        closeTs := SubStr(Trim(grp.expiryDate), 1, 8) . (StrLen(expTime) >= 6 ? SubStr(expTime, 1, 6) : "235959")
    }
    if (closeTs = "")
        return false
    if (nowUtc = "")
        nowUtc := BattleCatalog_GetUtcTimestampCompact()
    return (nowUtc >= closeTs)
}

BattleCatalog_IsGroupNotYetOpen(grp, nowUtc := "") {
    if (!IsObject(grp))
        return false
    openTs := RegExReplace(Trim(grp.openAt), "\D", "")
    if (StrLen(openTs) < 14)
        return false
    openTs := SubStr(openTs, 1, 14)
    if (nowUtc = "")
        nowUtc := BattleCatalog_GetUtcTimestampCompact()
    return (nowUtc < openTs)
}

BattleCatalog_GetFreshness(cat, nowUtc := "") {
    res := {hasAnyGroups: false, activeGroups: 0, upcomingGroups: 0, expiredGroups: 0, allExpired: false, latestCloseAt: "", latestExpiryDate: ""}
    if (!IsObject(cat) || !cat.ok)
        return res
    if (nowUtc = "")
        nowUtc := BattleCatalog_GetUtcTimestampCompact()
    for _, grpList in [cat.stepUpGroups, cat.randomGroups, cat.eventGroups] {
        for _, g in grpList {
            if (!IsObject(g) || !IsObject(g.battles) || g.battles.Length() = 0)
                continue
            res.hasAnyGroups := true
            if (BattleCatalog_IsGroupExpired(g, nowUtc))
                res.expiredGroups += 1
            else if (BattleCatalog_IsGroupNotYetOpen(g, nowUtc))
                res.upcomingGroups += 1
            else
                res.activeGroups += 1
            if (Trim(g.closeAt) != "" && (res.latestCloseAt = "" || Trim(g.closeAt) > res.latestCloseAt))
                res.latestCloseAt := Trim(g.closeAt)
            if (Trim(g.expiryDate) != "" && (res.latestExpiryDate = "" || Trim(g.expiryDate) > res.latestExpiryDate))
                res.latestExpiryDate := Trim(g.expiryDate)
        }
    }
    if (res.hasAnyGroups && res.activeGroups = 0 && res.upcomingGroups = 0)
        res.allExpired := true
    return res
}

BattleCatalog_IsAllExpired(cat, nowUtc := "") {
    if (!IsObject(cat) || !cat.ok)
        return false
    fresh := BattleCatalog_GetFreshness(cat, nowUtc)
    return fresh.allExpired ? true : false
}

BattleCatalog_HasDueRewardChange(cat, nowUtc := "") {
    if (!IsObject(cat) || !cat.ok || !IsObject(cat.rewardChangesAt) || cat.rewardChangesAt.Length() = 0)
        return false
    nowCompact := (nowUtc != "") ? RegExReplace(nowUtc, "\D", "") : BattleCatalog_GetUtcTimestampCompact()
    if (StrLen(nowCompact) < 14)
        nowCompact := BattleCatalog_GetUtcTimestampCompact()
    nowCompact := SubStr(nowCompact, 1, 14)
    for _, ts in cat.rewardChangesAt {
        tsCompact := RegExReplace(Trim(ts), "\D", "")
        if (StrLen(tsCompact) >= 14 && SubStr(tsCompact, 1, 14) <= nowCompact)
            return true
    }
    return false
}

BattleCatalog_NeedsUpgrade(cat) {
    return (IsObject(cat) && cat.ok && (cat.version + 0) < BattleCatalog_ExpectedVersion())
}

BattleCatalog_NeedsRefresh(cat, nowUtc := "") {
    return (!IsObject(cat) || !cat.ok || BattleCatalog_IsAllExpired(cat, nowUtc) || BattleCatalog_NeedsUpgrade(cat) || BattleCatalog_HasDueRewardChange(cat, nowUtc))
}

BattleConfig_Default() {
    strategy := {"StepUp_1": "auto"
        , "StepUp_2": "auto"
        , "StepUp_3": "fast"
        , "StepUp_4": "fast"
        , "Random_1": "auto"
        , "Random_2": "auto"
        , "Random_3": "fast"
        , "Random_4": "fast"
        , "Event_1": "auto"
        , "Event_2": "auto"
        , "Event_3": "fast"
        , "Event_4": "fast"}
    return {enableStepUp: 1
        , enableRandom: 1
        , enableEvent: 0
        , farmRandomTasks: 0
        , rentalDeckMode: "recommended"
        , rentalDeckId: ""
        , requireBT: 1
        , strategy: strategy
        , overrides: {}}
}

BattleConfig_NormalizeMethod(val, defaultVal := "skip") {
    v := Trim(val)
    StringLower, v, v
    if (v = "auto" || v = "fast" || v = "skip" || v = "inherit")
        return v
    return defaultVal
}

BattleConfig_NormalizeDeckMode(val) {
    v := Trim(val)
    StringLower, v, v
    if (v = "recommended" || v = "specific" || v = "current")
        return v
    return "recommended"
}

BattleConfig_Load() {
    cfg := BattleConfig_Default()
    iniPath := BattleConfig_Path()
    if (!FileExist(iniPath))
        return cfg

    IniRead, v, %iniPath%, General, EnableStepUp, 1
    cfg.enableStepUp := (v + 0) ? 1 : 0
    IniRead, v, %iniPath%, General, EnableRandom, 1
    cfg.enableRandom := (v + 0) ? 1 : 0
    IniRead, v, %iniPath%, General, EnableEvent, 0
    cfg.enableEvent := (v + 0) ? 1 : 0
    IniRead, v, %iniPath%, General, FarmRandomTasks, 0
    cfg.farmRandomTasks := (v + 0) ? 1 : 0
    IniRead, v, %iniPath%, General, RentalDeckMode, recommended
    cfg.rentalDeckMode := BattleConfig_NormalizeDeckMode(v)
    IniRead, v, %iniPath%, General, RentalDeckId, %A_Space%
    cfg.rentalDeckId := Trim(v)
    cfg.requireBT := 1

    for k, defMethod in cfg.strategy {
        IniRead, sv, %iniPath%, DifficultyStrategy, %k%, %defMethod%
        cfg.strategy[k] := BattleConfig_NormalizeMethod(sv, defMethod)
    }

    IniRead, ovSec, %iniPath%, BattleOverrides
    if (ovSec != "" && ovSec != "ERROR") {
        Loop, Parse, ovSec, `n, `r
        {
            line := Trim(A_LoopField)
            if (line = "")
                continue
            eqPos := InStr(line, "=")
            if (eqPos <= 1)
                continue
            bid := Trim(SubStr(line, 1, eqPos - 1))
            mVal := BattleConfig_NormalizeMethod(SubStr(line, eqPos + 1), "")
            if (bid != "" && (mVal = "auto" || mVal = "fast" || mVal = "skip"))
                cfg.overrides[bid] := mVal
        }
    }
    return cfg
}

BattleConfig_Save(cfg) {
    if (!IsObject(cfg))
        return false
    iniPath := BattleConfig_Path()

    IniWrite, % (cfg.enableStepUp ? 1 : 0), %iniPath%, General, EnableStepUp
    IniWrite, % (cfg.enableRandom ? 1 : 0), %iniPath%, General, EnableRandom
    IniWrite, % (cfg.enableEvent ? 1 : 0), %iniPath%, General, EnableEvent
    IniWrite, % (cfg.farmRandomTasks ? 1 : 0), %iniPath%, General, FarmRandomTasks
    IniWrite, % BattleConfig_NormalizeDeckMode(cfg.rentalDeckMode), %iniPath%, General, RentalDeckMode
    IniWrite, % Trim(cfg.rentalDeckId), %iniPath%, General, RentalDeckId
    IniWrite, 1, %iniPath%, General, RequireBT
    IniDelete, %iniPath%, General, MaxRetries
    IniDelete, %iniPath%, General, AutoSpeed

    for k, val in cfg.strategy
        IniWrite, % BattleConfig_NormalizeMethod(val, "skip"), %iniPath%, DifficultyStrategy, %k%

    IniDelete, %iniPath%, BattleOverrides
    if (IsObject(cfg.overrides)) {
        for bid, mVal in cfg.overrides {
            nm := BattleConfig_NormalizeMethod(mVal, "")
            if (bid != "" && (nm = "auto" || nm = "fast" || nm = "skip"))
                IniWrite, %nm%, %iniPath%, BattleOverrides, %bid%
        }
    }
    return true
}

BattleConfig_CategoryEnabled(cfg, kind) {
    if (!IsObject(cfg))
        return false
    if (kind = "stepup")
        return cfg.enableStepUp ? true : false
    if (kind = "random")
        return cfg.enableRandom ? true : false
    if (kind = "event")
        return cfg.enableEvent ? true : false
    return false
}

BattleConfig_KindPrefix(kind) {
    if (kind = "stepup")
        return "StepUp"
    if (kind = "random")
        return "Random"
    if (kind = "event")
        return "Event"
    return "StepUp"
}

BattleConfig_DefaultMethodForBattle(cfg, battleObj) {
    if (!IsObject(cfg) || !IsObject(battleObj))
        return "skip"
    prefix := BattleConfig_KindPrefix(battleObj.kind)
    diff := (battleObj.difficulty + 0) >= 1 ? (battleObj.difficulty + 0) : 1
    if (diff > 4)
        diff := 4
    key := prefix . "_" . diff
    return cfg.strategy.HasKey(key) ? cfg.strategy[key] : "skip"
}

BattleConfig_EffectiveMethod(cfg, battleObj) {
    if (!IsObject(cfg) || !IsObject(battleObj))
        return "skip"
    if (!BattleConfig_CategoryEnabled(cfg, battleObj.kind))
        return "skip"
    if (IsObject(cfg.overrides) && cfg.overrides.HasKey(battleObj.battleId)) {
        ov := BattleConfig_NormalizeMethod(cfg.overrides[battleObj.battleId], "inherit")
        if (ov != "inherit")
            return ov
    }
    return BattleConfig_DefaultMethodForBattle(cfg, battleObj)
}

BattleConfig_GetTargetBattles(cfg := "", cat := "", nowUtc := "") {
    if (!IsObject(cfg))
        cfg := BattleConfig_Load()
    if (!IsObject(cat))
        cat := BattleCatalog_Load()
    targets := []
    if (!IsObject(cat) || !cat.ok)
        return targets
    if (nowUtc = "")
        nowUtc := BattleCatalog_GetUtcTimestampCompact()

    for _, grpList in [cat.stepUpGroups, cat.randomGroups, cat.eventGroups] {
        for _, g in grpList {
            if (!IsObject(g.battles) || BattleCatalog_IsGroupExpired(g, nowUtc) || BattleCatalog_IsGroupNotYetOpen(g, nowUtc))
                continue
            for _, b in g.battles {
                eff := BattleConfig_EffectiveMethod(cfg, b)
                if (eff = "skip")
                    continue
                isOvr := (IsObject(cfg.overrides) && cfg.overrides.HasKey(b.battleId) && cfg.overrides[b.battleId] != "inherit" && cfg.overrides[b.battleId] != "")
                targets.Push({battle: b, method: eff, overridden: isOvr ? true : false})
            }
        }
    }
    return targets
}

BattleConfig_GetExpiredBattleMap(cat, nowUtc := "") {
    expired := {}
    if (!IsObject(cat) || !cat.ok)
        return expired
    if (nowUtc = "")
        nowUtc := BattleCatalog_GetUtcTimestampCompact()
    for _, grpList in [cat.stepUpGroups, cat.randomGroups, cat.eventGroups] {
        for _, g in grpList {
            if (!IsObject(g.battles) || !BattleCatalog_IsGroupExpired(g, nowUtc))
                continue
            for _, b in g.battles {
                if (b.battleId != "")
                    expired[b.battleId] := true
            }
        }
    }
    return expired
}

BattleConfig_GetBlockedMap(cfg := "", cat := "", nowUtc := "") {
    if (!IsObject(cfg))
        cfg := BattleConfig_Load()
    if (!IsObject(cat))
        cat := BattleCatalog_Load()
    blocked := {}
    if (!IsObject(cat) || !cat.ok || !IsObject(cat.allBattles))
        return blocked
    if (nowUtc = "")
        nowUtc := BattleCatalog_GetUtcTimestampCompact()
    expiredIds := BattleConfig_GetExpiredBattleMap(cat, nowUtc)

    changed := true
    while (changed) {
        changed := false
        for _, b in cat.allBattles {
            bid := b.battleId
            if (blocked.HasKey(bid) || expiredIds.HasKey(bid))
                continue
            if (BattleConfig_EffectiveMethod(cfg, b) = "skip")
                continue
            if (!IsObject(b.openConditions))
                continue
            for _, reqId in b.openConditions {
                if (!cat.byId.HasKey(reqId) || expiredIds.HasKey(reqId))
                    continue
                if (blocked.HasKey(reqId)) {
                    blocked[bid] := blocked[reqId]
                    changed := true
                    break
                }
                reqB := cat.byId[reqId]
                if (BattleConfig_EffectiveMethod(cfg, reqB) = "skip") {
                    blocked[bid] := reqB
                    changed := true
                    break
                }
            }
        }
    }
    return blocked
}

BattleConfig_FindMissingPrereqs(cfg := "", cat := "", nowUtc := "") {
    if (!IsObject(cfg))
        cfg := BattleConfig_Load()
    if (!IsObject(cat))
        cat := BattleCatalog_Load()
    missing := []
    if (!IsObject(cat) || !cat.ok)
        return missing
    if (nowUtc = "")
        nowUtc := BattleCatalog_GetUtcTimestampCompact()

    blockedMap := BattleConfig_GetBlockedMap(cfg, cat, nowUtc)
    for _, b in cat.allBattles {
        if (blockedMap.HasKey(b.battleId)) {
            reqB := blockedMap[b.battleId]
            missing.Push({battle: b, missing: reqB, battleId: b.battleId, missingId: reqB.battleId})
        }
    }
    return missing
}

BattleConfig_RandomTasksEnabled(cfg, battleObj) {
    if (!IsObject(cfg) || !cfg.farmRandomTasks || !IsObject(battleObj))
        return false
    if (battleObj.kind != "random")
        return false
    return (IsObject(battleObj.hourglassTasks) && battleObj.hourglassTasks.Length() > 0)
}

BattleConfig_BattleHourglassTaskSum(battleObj) {
    total := 0
    if (!IsObject(battleObj) || !IsObject(battleObj.hourglassTasks))
        return 0
    for _, tk in battleObj.hourglassTasks
        total += (tk.packHourglass + 0)
    return total
}

BattleConfig_ComputeRewardSummary(cfg := "", cat := "", filterKind := "", nowUtc := "") {
    if (!IsObject(cfg))
        cfg := BattleConfig_Load()
    if (!IsObject(cat))
        cat := BattleCatalog_Load()
    sum := {packHg: 0, taskPackHg: 0, wonderHg: 0, tradeHg: 0, shinedust: 0, shopTickets: 0, exp: 0, promoCount: 0, enabledCount: 0, autoCount: 0, fastCount: 0, blockedCount: 0}
    if (!IsObject(cat) || !cat.ok)
        return sum
    if (nowUtc = "")
        nowUtc := BattleCatalog_GetUtcTimestampCompact()

    expiredIds := BattleConfig_GetExpiredBattleMap(cat, nowUtc)
    blockedMap := BattleConfig_GetBlockedMap(cfg, cat, nowUtc)
    for _, b in cat.allBattles {
        if (filterKind != "" && b.kind != filterKind)
            continue
        if (expiredIds.HasKey(b.battleId))
            continue
        eff := BattleConfig_EffectiveMethod(cfg, b)
        if (eff = "skip")
            continue
        if (blockedMap.HasKey(b.battleId)) {
            sum.blockedCount += 1
            continue
        }
        sum.enabledCount += 1
        if (eff = "auto")
            sum.autoCount += 1
        else if (eff = "fast")
            sum.fastCount += 1
        if (BattleConfig_RandomTasksEnabled(cfg, b)) {
            thg := BattleConfig_BattleHourglassTaskSum(b)
            sum.taskPackHg += thg
            sum.packHg += thg
        }
        if (!IsObject(b.clearRewards))
            continue
        for _, rw in b.clearRewards {
            if (rw.HasKey("scheduleActive") && !rw.scheduleActive)
                continue
            amt := rw.amount + 0
            StringUpper, iid, % rw.itemId
            it := rw.itemType + 0
            if (it = 4 || InStr(iid, "PACK_CHARGER") = 1)
                sum.packHg += amt
            else if (it = 5 || InStr(iid, "CHALLENGE_CHARGER") = 1)
                sum.wonderHg += amt
            else if (it = 16 || InStr(iid, "TRADE_CHA"))
                sum.tradeHg += amt
            else if (it = 7 && iid = "SHINEDUST")
                sum.shinedust += amt
            else if (it = 7 && iid = "SHOPTICKET")
                sum.shopTickets += amt
            else if (it = 11)
                sum.exp += amt
            else if (it = 8)
                sum.promoCount += amt
        }
    }
    return sum
}

BattleConfig_GetSummaryLabel(cfg := "", cat := "") {
    if (!IsObject(cfg))
        cfg := BattleConfig_Load()
    sum := BattleConfig_ComputeRewardSummary(cfg, cat)
    if (sum.enabledCount <= 0)
        return "0 enabled (Configure)"
    lbl := sum.enabledCount . " battles (" . sum.autoCount . "A/" . sum.fastCount . "F)"
    if (IsObject(cfg) && cfg.farmRandomTasks && cfg.enableRandom)
        lbl .= " +HG tasks"
    return lbl
}

BattleBalance_CarddbSupportsSoloBattles(helperPath) {
    static cachedPath := "", cachedSupported := false
    if (helperPath = "" || !FileExist(helperPath))
        return false
    if (helperPath = cachedPath)
        return cachedSupported

    tmpOut := A_Temp . "\carddb_help_sb_" . DllCall("GetCurrentProcessId") . "_" . A_TickCount . ".txt"
    FileDelete, %tmpOut%
    cmd := """" . helperPath . """ balance-xmls --help > """ . tmpOut . """ 2>&1"
    RunWait, %A_ComSpec% /c "%cmd%",, Hide UseErrorLevel
    outText := ""
    if (FileExist(tmpOut)) {
        FileRead, outText, *P65001 %tmpOut%
        FileDelete, %tmpOut%
    }
    cachedPath := helperPath
    cachedSupported := (InStr(outText, "--solo-battles-config") > 0)
    return cachedSupported
}

BattleBalance_WriteTextAtomic(path, text) {
    static seq := 0
    seq += 1
    pid := DllCall("GetCurrentProcessId", "UInt")
    tempPath := path . "." . pid . "." . A_TickCount . "." . seq . ".tmp"
    f := FileOpen(tempPath, "w", "UTF-8-RAW")
    if (!IsObject(f))
        return false
    f.Write(text)
    f.Close()
    Loop, 5 {
        FileMove, %tempPath%, %path%, 1
        if (!ErrorLevel)
            return true
        Sleep, % (20 * A_Index)
    }
    FileDelete, %tempPath%
    return false
}

BattleConfig_IsAccountEligibleWithContext(accountMeta, cfg, cat, targets) {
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

BattleBalance_ComputeTargets(totalElig, totalComp, instances) {
    instances := instances + 0
    if (instances <= 0)
        return {elig: [], comp: []}

    totalElig := totalElig + 0
    totalComp := totalComp + 0
    baseElig := Floor(totalElig / instances)
    remElig := Mod(totalElig, instances)
    baseComp := Floor(totalComp / instances)
    remComp := Mod(totalComp, instances)

    targetElig := []
    targetComp := []
    Loop, % instances {
        i := A_Index
        targetElig[i] := baseElig + (i <= remElig ? 1 : 0)
        targetComp[i] := baseComp
    }

    Loop, % remComp {
        idx := Mod(remElig + A_Index - 1, instances) + 1
        targetComp[idx] := targetComp[idx] + 1
    }

    return {elig: targetElig, comp: targetComp}
}

BattleBalance_PlanMoves(eligByInst, compByInst, instances) {
    instances := instances + 0
    moves := []
    if (instances <= 0)
        return {moves: moves, totalEligible: 0, totalCompleted: 0, targetElig: [], targetComp: []}

    totalElig := 0
    totalComp := 0
    Loop, % instances {
        i := A_Index
        if (IsObject(eligByInst[i]))
            totalElig += eligByInst[i].Length()
        if (IsObject(compByInst[i]))
            totalComp += compByInst[i].Length()
    }

    targets := BattleBalance_ComputeTargets(totalElig, totalComp, instances)
    buckets := [{byInst: eligByInst, target: targets.elig}, {byInst: compByInst, target: targets.comp}]
    for _, bucket in buckets {
        surplus := []
        Loop, % instances {
            i := A_Index
            arr := bucket.byInst[i]
            len := IsObject(arr) ? arr.Length() : 0
            want := bucket.target[i]
            if (len > want) {
                idx := len
                while (idx > want) {
                    surplus.Push({item: arr[idx], srcInst: i})
                    idx--
                }
            }
        }
        sIdx := 1
        Loop, % instances {
            i := A_Index
            arr := bucket.byInst[i]
            len := IsObject(arr) ? arr.Length() : 0
            need := bucket.target[i] - len
            while (need > 0 && sIdx <= surplus.Length()) {
                s := surplus[sIdx]
                moves.Push({srcInst: s.srcInst, dstInst: i, fileName: s.item.fileName, srcPath: s.item.path, deviceAccount: s.item.deviceAccount})
                sIdx++
                need--
            }
        }
    }

    return {moves: moves, totalEligible: totalElig, totalCompleted: totalComp, targetElig: targets.elig, targetComp: targets.comp}
}

BattleBalance_RebalanceSoloBattles(instances, saveDir := "", showProgress := false, cfg := "", cat := "", targets := "", metaLookup := "", updateMetadata := true) {
    instances := instances + 0
    if (instances <= 0)
        return 0

    if (saveDir = "")
        saveDir := getScriptBaseFolder() . "\Accounts\Saved"
    saveDir := RTrim(saveDir, "\/")

    if (!IsObject(cfg))
        cfg := BattleConfig_Load()
    if (!IsObject(cat))
        cat := BattleCatalog_Load()
    if (!IsObject(targets))
        targets := (IsObject(cat) && cat.ok) ? BattleConfig_GetTargetBattles(cfg, cat) : ""

    totalFiles := 0
    Loop, % instances {
        instDir := saveDir . "\" . A_Index
        Loop, Files, %instDir%\*.xml, F
            totalFiles++
    }

    if (showProgress)
        Progress, M B1 FS10 ZH0 FM10 WM700 W480, Balancing Solo Battles eligibility..., XML Balance, XML Balance

    eligByInst := []
    compByInst := []
    Loop, % instances {
        eligByInst[A_Index] := []
        compByInst[A_Index] := []
    }

    scanned := 0
    Loop, % instances {
        i := A_Index
        instDir := saveDir . "\" . i
        Loop, Files, %instDir%\*.xml, F
        {
            scanned++
            if (IsObject(metaLookup) && metaLookup.HasKey(A_LoopFileName))
                meta := metaLookup[A_LoopFileName]
            else
                meta := AccountMetadata_Get(i, A_LoopFileName, A_LoopFileFullPath)

            dev := (IsObject(meta) && meta["deviceAccount"] != "") ? meta["deviceAccount"] : AccountMetadata_GetDeviceAccountFromFile(A_LoopFileFullPath)
            isElig := BattleConfig_IsAccountEligibleWithContext(meta, cfg, cat, targets) ? true : false
            item := {fileName: A_LoopFileName, path: A_LoopFileFullPath, deviceAccount: dev}
            if (isElig)
                eligByInst[i].Push(item)
            else
                compByInst[i].Push(item)

            if (showProgress && totalFiles > 0 && (Mod(scanned, 100) = 0 || scanned = totalFiles)) {
                pct := Round((scanned * 80) / totalFiles)
                Progress, %pct%, % "Checking Solo Battles eligibility (" . scanned . "/" . totalFiles . ")...", XML Balance, XML Balance
            }
        }
    }

    plan := BattleBalance_PlanMoves(eligByInst, compByInst, instances)
    metadataMoves := []
    touchedInst := {}

    if (showProgress && plan.moves.Length() > 0)
        Progress, 85, % "Rebalancing " . plan.moves.Length() . " Solo Battles XMLs...", XML Balance, XML Balance

    for _, m in plan.moves {
        destDir := saveDir . "\" . m.dstInst
        if (!FileExist(destDir))
            FileCreateDir, %destDir%
        destPath := destDir . "\" . m.fileName
        FileMove, % m.srcPath, %destPath%, 1
        if (!ErrorLevel) {
            moveData := {"fileName": m.fileName, "instance": "" . m.dstInst}
            if (m.deviceAccount != "")
                moveData["deviceAccount"] := m.deviceAccount
            metadataMoves.Push(moveData)
            touchedInst[m.srcInst] := true
            touchedInst[m.dstInst] := true
        }
    }

    if (updateMetadata && metadataMoves.Length() > 0) {
        if (showProgress)
            Progress, 95, Updating account metadata..., XML Balance, XML Balance
        AccountMetadata_BulkMoveToInstances(metadataMoves)
    }

    for instNum in touchedInst {
        FileDelete, % saveDir . "\" . instNum . "\list.txt"
        FileDelete, % saveDir . "\" . instNum . "\list_current.txt"
    }

    if (showProgress)
        Progress, Off

    return plan.totalEligible
}
