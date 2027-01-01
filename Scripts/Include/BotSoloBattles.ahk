;===============================================================================
; BotSoloBattles.ahk - Automated Solo Battles runner (Auto-Battle + Fast mode)
;===============================================================================

SB_Log(msg) {
    LogInfo("Solo Battles: " . msg)
}

SB_Warn(msg) {
    LogWarn("Solo Battles: " . msg)
}

SB_Status(msg) {
    CreateStatusMessage("Solo Battles: " . msg,,,, false, true)
}

SB_DisplayName(battleObj) {
    if (!IsObject(battleObj))
        return ""
    title := Trim(BattleCatalog_GetLocalizedTitle(battleObj.titles, ""))
    if (title = "")
        return battleObj.battleId
    if (battleObj.difficultyLabel != "" && !InStr(title, battleObj.difficultyLabel))
        return battleObj.difficultyLabel . " - " . title
    return title
}

SB_FoldLatinDiacritics(s) {
    return SpecialEvent_FoldLatinDiacritics(s)
}

SB_NormOcrText(s) {
    s := SB_FoldLatinDiacritics(s)
    StringLower, s, s
    return RegExReplace(s, "[^\p{L}\p{N}]", "")
}

SB_IsCyanBlue(r, g, b) {
    return (b > 195 && g > 95 && r < 115)
}

SB_IsWhitePixel(r, g, b) {
    return (r > 220 && g > 225 && b > 230)
}

SB_IsInCategoryLobby(cap := "") {
    if (!IsObject(cap))
        cap := BTT_GrabWindowBitmap()
    if (!IsObject(cap))
        return false
    if (!BTT_Match("BattleActivated") || BTT_Match("StepUp"))
        return false
    if (BTT_PrepScreenOpen(cap))
        return false
    if (!BTT_DevRgb(cap, 270, 14, hr, hg, hb) || !SB_IsCyanBlue(hr, hg, hb))
        return false
    if (!BTT_DevRgb(cap, 480, 260, br, bg, bb) || !SB_IsCyanBlue(br, bg, bb))
        return false
    if (!BTT_DevRgb(cap, 270, 862, kr, kg, kb) || !SB_IsWhitePixel(kr, kg, kb))
        return false
    return true
}

SB_PersistCompletedRandomTasks(targets, cfg, ramTryCounts, clearedSet) {
    global session
    if (!IsObject(targets) || !IsObject(ramTryCounts) || !IsObject(clearedSet))
        return 0
    doneKeys := []
    for _, t in targets {
        b := t.battle
        if (!IsObject(b) || !BattleConfig_RandomTasksEnabled(cfg, b))
            continue
        bid := b.battleId
        if (!ramTryCounts.HasKey(bid))
            continue
        doneKey := SB_RandomTasksDoneKey(bid)
        if (clearedSet.HasKey(doneKey))
            continue
        tState := SB_GetPendingHourglassTasks(b, ramTryCounts, clearedSet)
        if (tState.pendingCount <= 0) {
            clearedSet[doneKey] := true
            doneKeys.Push(doneKey)
        }
    }
    if (doneKeys.Length() > 0)
        AccountMetadata_MarkSoloBattlesCleared(session.get("scriptName"), session.get("accountFileName"), doneKeys, session.get("loadedAccount"))
    return doneKeys.Length()
}

SB_ShouldAutoRefreshCatalog(rawTick, nowTick, intervalMs := 900000) {
    if (rawTick = "")
        return true
    lastTick := rawTick + 0
    if (lastTick <= 0)
        return true
    return ((nowTick - lastTick) >= intervalMs)
}

SB_SortOcrWordsReadingOrder(ByRef words) {
    if (!IsObject(words) || words.Length() <= 1)
        return
    ; Sort all words by y ascending first
    Loop, % words.Length() {
        i := A_Index
        if (i = 1)
            continue
        cur := words[i]
        j := i - 1
        while (j >= 1 && words[j].y > cur.y) {
            words[j + 1] := words[j]
            j--
        }
        words[j + 1] := cur
    }
    ; Cluster consecutive words within 10px of the line's top y, then sort each line by x
    lines := []
    for _, w in words {
        if (lines.Length() = 0 || Abs(w.y - lines[lines.Length()].topY) > 10) {
            lines.Push({topY: w.y, items: [w]})
        } else {
            lines[lines.Length()].items.Push(w)
        }
    }
    sorted := []
    for _, ln in lines {
        items := ln.items
        Loop, % items.Length() {
            i := A_Index
            if (i = 1)
                continue
            cur := items[i]
            j := i - 1
            while (j >= 1 && items[j].x > cur.x) {
                items[j + 1] := items[j]
                j--
            }
            items[j + 1] := cur
        }
        for _, w in items
            sorted.Push(w)
    }
    words := sorted
}

SB_ResumePopupOpen(cap := "") {
    if (!IsObject(cap))
        cap := BTT_GrabWindowBitmap()
    if (!IsObject(cap))
        return false
    if (BTT_Match("BattleActivated") || BTT_PrepScreenOpen(cap))
        return false
    ; Light-blue background around dialog top + white dialog body + No/Yes button interiors at y=638
    if (!BTT_DevRgb(cap, 270, 180, tr, tg, tb) || !(tr > 195 && tg > 210 && tb > 225 && tb >= tr))
        return false
    if (!BTT_DevRgb(cap, 270, 540, dr, dg, db) || !(dr > 230 && dg > 235 && db > 240))
        return false
    if (!BTT_DevRgb(cap, 105, 638, nr, ng, nb) || !(nr > 225 && ng > 230 && nb > 235))
        return false
    if (!BTT_DevRgb(cap, 320, 638, yr1, yg1, yb1) || !(yb1 > 200 && yg1 > 165 && yr1 < 165 && (yb1 - yr1) > 60))
        return false
    if (!BTT_DevRgb(cap, 450, 638, yr2, yg2, yb2) || !(yb2 > 200 && yg2 > 165 && yr2 < 165 && (yb2 - yr2) > 60))
        return false
    return true
}

SB_WaitForBootOrResume(timeoutSec := 45) {
    global session
    deadline := A_TickCount + (timeoutSec * 1000)
    nextTap := 0
    Loop {
        writeLastActivityEpoch(session.get("scriptName"), 4000)
        if (SB_ResumePopupOpen())
            return "resume"
        if (IsPopupXButtonVisible()) {
            procError_NewsPopup()
            if (!IsPopupXButtonVisible()) {
                Sleep, 200
                continue
            }
        }
        if (FindOrLoseImage("Common_ShopButtonInMain", 0, 0, , true)
            || FindOrLoseImage("Common_ActivatedHomeInMainMenu", 0, 0, , true)
            || BTT_Match("BattleActivated"))
            return "home"
        if (A_TickCount > deadline) {
            cap := BTT_GrabWindowBitmap()
            if (IsObject(cap)) {
                BTT_DevRgb(cap, 270, 180, r1, g1, b1)
                BTT_DevRgb(cap, 270, 540, r2, g2, b2)
                BTT_DevRgb(cap, 105, 638, r3, g3, b3)
                BTT_DevRgb(cap, 320, 638, r4, g4, b4)
                BTT_DevRgb(cap, 450, 638, r5, g5, b5)
                SB_Warn("WaitForBootOrResume timeout RGBs | (270,180)=" . r1 . "," . g1 . "," . b1
                    . " (270,540)=" . r2 . "," . g2 . "," . b2
                    . " (105,638)=" . r3 . "," . g3 . "," . b3
                    . " (320,638)=" . r4 . "," . g4 . "," . b4
                    . " (450,638)=" . r5 . "," . g5 . "," . b5)
            } else {
                SB_Warn("WaitForBootOrResume timeout (no bitmap)")
            }
            return "timeout"
        }
        if (IsTitleWelcomeScreen() && A_TickCount >= nextTap) {
            TapToStartFromWelcome()
            nextTap := A_TickCount + 2500
        }
        Sleep, 300
    }
}

SB_DismissTutorialModalsIfPresent() {
    global session
    if (BTT_Match("CommunityTut")) {
        if (!BTT_DismissCommunityTut())
            return false
    }
    ; Handle any 2-4 page tutorial modal (Community Decks / Ranked / Rental Decks)
    cap := BTT_GrabWindowBitmap()
    if (IsObject(cap) && !BTT_Match("BattleActivated") && !BTT_PrepScreenOpen(cap) && !SB_ResumePopupOpen(cap)) {
        if (BTT_DevRgb(cap, 270, 620, dr, dg, db) && dr > 235 && dg > 235 && db > 240
            && BTT_DevRgb(cap, 270, 800, br, bg, bb) && br > 230 && bg > 235 && bb > 240) {
            BTT_DevTap(270, 800)
            Sleep, 800
            Loop, 4 {
                writeLastActivityEpoch(session.get("scriptName"), 4000)
                if (BTT_Match("BattleActivated") || SB_IsInCategoryLobby())
                    break
                BTT_DevTap(380, 800)
                Sleep, 800
            }
        }
    }
    return true
}

SB_NavigateHomeToSoloHub() {
    global session

    ; Already in Solo Hub?
    if (BTT_Match("StepUp"))
        return true

    ; Already inside a Solo category lobby? Tap Back to Solo Hub.
    if (SB_IsInCategoryLobby()) {
        if (SB_ReturnToSoloHubFromLobby())
            return true
    }

    ; Ensure we are on the Battle bottom-nav tab
    deadline := A_TickCount + 30000
    nextTap := 0
    while (!BTT_Match("BattleActivated")) {
        writeLastActivityEpoch(session.get("scriptName"), 4000)
        if (A_TickCount > deadline) {
            SB_Warn("BattleActivated never appeared while navigating to Solo Hub")
            return false
        }
        if (!BTT_DismissCommunityTut())
            return false
        if (IsPopupXButtonVisible()) {
            procError_NewsPopup()
            if (!IsPopupXButtonVisible()) {
                nextTap := A_TickCount + 700
                Sleep, 200
                continue
            }
        }
        if (BTT_Match("StepUp"))
            return true
        if (SB_IsInCategoryLobby())
            return SB_ReturnToSoloHubFromLobby()
        if (A_TickCount >= nextTap) {
            if (BTT_PrepScreenOpen())
                BTT_DevTap(270, 912)
            else
                BTT_DevTap(370, 920)
            nextTap := A_TickCount + 1100
        }
        Sleep, 200
    }

    ; Short settle to catch delayed Community Decks tutorial hand
    Loop, 3 {
        if (!BTT_DismissCommunityTut())
            return false
        Sleep, 200
    }

    ; Battle tab -> Solo card at BTT_Tap(203, 400)
    deadline := A_TickCount + 30000
    nextTap := 0
    noGuideSince := 0
    Loop {
        writeLastActivityEpoch(session.get("scriptName"), 4000)
        if (BTT_Match("StepUp"))
            return true
        if (SB_IsInCategoryLobby())
            return SB_ReturnToSoloHubFromLobby()
        if (!BTT_DismissCommunityTut())
            return false
        if (BTT_Match("BattleTutorial")) {
            SB_Warn("Solo Battles locked by Battle Tutorial (account lacks BT=1)")
            return false
        }
        if (A_TickCount > deadline) {
            SB_Warn("Never reached Solo Hub from Battle tab")
            return false
        }
        hasGuide := BTT_Match("BattleGuide")
        if (hasGuide)
            noGuideSince := 0
        else if (!noGuideSince)
            noGuideSince := A_TickCount

        if (A_TickCount >= nextTap) {
            if (hasGuide) {
                BTT_Tap(203, 400)
                nextTap := A_TickCount + 900
            } else if (!BTT_Match("BattleActivated")) {
                SB_DismissTutorialModalsIfPresent()
                nextTap := A_TickCount + 900
            } else if (noGuideSince && (A_TickCount - noGuideSince) > 2500) {
                BTT_Tap(137, 466)
                nextTap := A_TickCount + 1000
            } else {
                BTT_Tap(203, 400)
                nextTap := A_TickCount + 900
            }
        }
        Sleep, 200
    }
}

SB_ReturnToSoloHubFromLobby() {
    global session
    if (BTT_Match("StepUp"))
        return true
    deadline := A_TickCount + 15000
    nextTap := 0
    Loop {
        writeLastActivityEpoch(session.get("scriptName"), 4000)
        if (BTT_Match("StepUp"))
            return true
        if (BTT_PrepScreenOpen()) {
            if (A_TickCount >= nextTap) {
                BTT_DevTap(270, 912)
                nextTap := A_TickCount + 1000
            }
        } else if (SB_IsInCategoryLobby()) {
            if (A_TickCount >= nextTap) {
                BTT_DevTap(270, 862)
                nextTap := A_TickCount + 1000
            }
        } else if (BTT_Match("BattleActivated")) {
            if (A_TickCount >= nextTap) {
                BTT_DevTap(395, 740)
                nextTap := A_TickCount + 1100
            }
        }
        if (A_TickCount > deadline) {
            SB_Warn("Timed out returning to Solo Hub")
            return false
        }
        Sleep, 200
    }
}

SB_EnterCategoryLobby(kind) {
    global session
    if (!SB_NavigateHomeToSoloHub())
        return false

    tapX := (kind = "random") ? 145 : 395
    tapY := 740
    ; Drop Events (if ever active) appear alongside Step-Up / Random; warn if unsupported
    if (kind = "event") {
        SB_Warn("Drop Event lobby coordinates not active in current catalog")
        return false
    }

    deadline := A_TickCount + 15000
    nextTap := 0
    Loop {
        writeLastActivityEpoch(session.get("scriptName"), 4000)
        if (SB_IsInCategoryLobby())
            return true
        if (A_TickCount > deadline) {
            SB_Warn("Timed out entering category lobby: " . kind)
            return false
        }
        if (A_TickCount >= nextTap) {
            BTT_DevTap(tapX, tapY)
            nextTap := A_TickCount + 1400
        }
        Sleep, 200
    }
}

SB_DefaultDiffLabel(diff, loc) {
    diff := (diff + 0) . ""
    if (diff = "1") {
        if (loc = "it_IT")
            return "Principiante"
        if (loc = "de_DE")
            return "Anf" . Chr(0x00E4) . "nger"
        if (loc = "fr_FR" || loc = "es_ES")
            return (loc = "es_ES") ? ("F" . Chr(0x00E1) . "cil") : "Facile"
        if (loc = "pt_BR")
            return "Iniciante"
        if (loc = "ja_JP" || loc = "zh_TW")
            return Chr(0x521D) . Chr(0x7D1A)
        if (loc = "ko_KR")
            return Chr(0xCD08) . Chr(0xAE09)
        return "Beginner"
    }
    if (diff = "2") {
        if (loc = "it_IT")
            return "Intermedio"
        if (loc = "de_DE")
            return "Fortgeschritten"
        if (loc = "fr_FR" || loc = "es_ES")
            return "Normal"
        if (loc = "pt_BR")
            return "Intermedi" . Chr(0x00E1) . "rio"
        if (loc = "ja_JP" || loc = "zh_TW")
            return Chr(0x4E2D) . Chr(0x7D1A)
        if (loc = "ko_KR")
            return Chr(0xC911) . Chr(0xAE09)
        return "Intermediate"
    }
    if (diff = "3") {
        if (loc = "it_IT")
            return "Avanzato"
        if (loc = "de_DE")
            return "Profi"
        if (loc = "fr_FR")
            return "Difficile"
        if (loc = "es_ES")
            return "Dif" . Chr(0x00ED) . "cil"
        if (loc = "pt_BR")
            return "Avan" . Chr(0x00E7) . "ado"
        if (loc = "ja_JP")
            return Chr(0x4E0A) . Chr(0x7D1A)
        if (loc = "ko_KR")
            return Chr(0xACE0) . Chr(0xAE09)
        if (loc = "zh_TW")
            return Chr(0x9AD8) . Chr(0x7D1A)
        return "Advanced"
    }
    if (diff = "4") {
        if (loc = "it_IT")
            return "Pro"
        if (loc = "de_DE")
            return "Meister"
        if (loc = "fr_FR" || loc = "pt_BR")
            return "Expert"
        if (loc = "es_ES")
            return "Avanzada"
        if (loc = "ja_JP")
            return Chr(0x30A8) . Chr(0x30AD) . Chr(0x30B9) . Chr(0x30D1) . Chr(0x30FC) . Chr(0x30C8)
        if (loc = "ko_KR")
            return Chr(0xC5D1) . Chr(0xC2A4) . Chr(0xD37C) . Chr(0xD2B8)
        if (loc = "zh_TW")
            return Chr(0x7CBE) . Chr(0x82F1)
        return "Expert"
    }
    return ""
}

SB_GetDiffLabelForLocale(diff, loc, cat := "") {
    tier := diff + 0
    if (IsObject(cat) && IsObject(cat.uiLabels) && IsObject(cat.uiLabels.difficulties)
        && IsObject(cat.uiLabels.difficulties[tier]) && cat.uiLabels.difficulties[tier].HasKey(loc)) {
        val := Trim(cat.uiLabels.difficulties[tier][loc])
        if (val != "")
            return val
    }
    return SB_DefaultDiffLabel(diff, loc)
}

SB_TextMatchesDiff(rawBandText, diff, cat := "", clientLocale := "") {
    if (Trim(rawBandText) = "")
        return false
    if (clientLocale = "")
        clientLocale := BattleCatalog_GetClientLocaleKey()

    locales := [clientLocale]
    if (clientLocale != "en_US")
        locales.Push("en_US")

    foldedBand := SB_FoldLatinDiacritics(rawBandText)
    StringLower, foldedBand, foldedBand
    normBand := RegExReplace(foldedBand, "[^\p{L}\p{N}]", "")
    if (normBand = "")
        return false

    for _, loc in locales {
        lbl := SB_GetDiffLabelForLocale(diff, loc, cat)
        normKw := SB_NormOcrText(lbl)
        if (normKw = "")
            continue
        if (StrLen(normKw) <= 3 && RegExMatch(normKw, "^[a-z0-9]+$")) {
            if (RegExMatch(foldedBand, "(^|[^\p{L}\p{N}])" . normKw . "([^\p{L}\p{N}]|$)"))
                return true
        } else if (InStr(normBand, normKw)) {
            return true
        }
    }
    return false
}

SB_MatchesOtherDiff(rawBandText, diff, cat := "", clientLocale := "") {
    myTier := diff + 0
    if (myTier < 1 || myTier > 4)
        return false
    Loop, 4 {
        if (A_Index != myTier && SB_TextMatchesDiff(rawBandText, A_Index, cat, clientLocale))
            return true
    }
    return false
}

SB_TakeCleanShot() {
    global session
    shot := BTT_DevShot()
    szNum := 0
    if (FileExist(shot)) {
        FileGetSize, sz, %shot%
        szNum := sz + 0
        if (szNum >= 1000)
            return shot
        FileDelete, %shot%
    }
    SB_Warn("BTT_DevShot failed or empty (size=" . szNum . "); falling back to sdcard pull")
    fallbackShot := A_Temp . "\sb_shot_" . session.get("scriptName") . ".png"
    FileDelete, %fallbackShot%
    adbWriteRaw("screencap -p /sdcard/sb_ocr.png")
    cmd := """" . session.get("adbPath") . """ -s " . AdbAddress() . " pull /sdcard/sb_ocr.png """ . fallbackShot . """"
    RunWait, %ComSpec% /c "%cmd%", , Hide UseErrorLevel
    adbWriteRaw("rm -f /sdcard/sb_ocr.png")
    return fallbackShot
}

SB_Levenshtein(a, b) {
    la := StrLen(a)
    lb := StrLen(b)
    if (la = 0)
        return lb
    if (lb = 0)
        return la
    prev := []
    Loop, % lb + 1
        prev[A_Index] := A_Index - 1
    Loop, % la {
        i := A_Index
        ca := SubStr(a, i, 1)
        cur := [i]
        Loop, % lb {
            j := A_Index
            cb := SubStr(b, j, 1)
            cost := (ca = cb) ? 0 : 1
            ins := cur[j] + 1
            del := prev[j + 1] + 1
            sub := prev[j] + cost
            m := ins
            if (del < m)
                m := del
            if (sub < m)
                m := sub
            cur[j + 1] := m
        }
        prev := cur
    }
    return prev[lb + 1]
}

SB_StripTitleCoreForFuzzy(s) {
    return RegExReplace(s, "(ex)?deck$", "")
}

SB_FuzzyMatchBattleTitle(normBand, battleObj, cat, clientLocale, wantDiff, wantLoc, wantEn) {
    cand := normBand
    if (wantDiff != "")
        cand := StrReplace(cand, wantDiff, "")
    if (StrLen(cand) < 6)
        return false

    targetTitles := []
    if (StrLen(wantLoc) >= 8)
        targetTitles.Push(wantLoc)
    if (StrLen(wantEn) >= 8 && wantEn != wantLoc)
        targetTitles.Push(wantEn)
    if (targetTitles.Length() = 0)
        return false

    targetDist := 9999
    bestLen := 0
    subMatch := false
    candCore := SB_StripTitleCoreForFuzzy(cand)
    for _, w in targetTitles {
        d := SB_Levenshtein(cand, w)
        if (d < targetDist) {
            targetDist := d
            bestLen := StrLen(w)
        }
        if (StrLen(cand) >= 8 && StrLen(candCore) >= 3 && InStr(w, cand)) {
            subMatch := true
            if (bestLen = 0)
                bestLen := StrLen(w)
        }
    }

    maxDist := Min(3, Floor(bestLen * 0.25))
    distMatch := (targetDist <= maxDist)
    if (!distMatch && !subMatch)
        return false

    ; Uniqueness guard against same-kind / same-difficulty siblings in cat.allBattles
    if (IsObject(cat) && IsObject(cat.allBattles)) {
        for _, sib in cat.allBattles {
            if (!IsObject(sib) || sib.battleId = battleObj.battleId)
                continue
            if (sib.kind != battleObj.kind || sib.difficulty != battleObj.difficulty)
                continue
            sibLoc := SB_NormOcrText(BattleCatalog_GetLocalizedTitle(sib.titles, "", clientLocale))
            sibEn := IsObject(sib.titles) && sib.titles.HasKey("en_US") ? SB_NormOcrText(sib.titles["en_US"]) : ""
            for _, sw in [sibLoc, sibEn] {
                if (sw = "")
                    continue
                if (subMatch && InStr(sw, cand))
                    return false
                if (distMatch) {
                    sibDist := SB_Levenshtein(cand, sw)
                    if (sibDist < (targetDist + 2))
                        return false
                }
            }
        }
    }
    return true
}

SB_FindVisibleBattleCardY(battleObj, ByRef lastBandsDbg := "", cat := "", allowLowEdge := false) {
    lastBandsDbg := ""
    shot := SB_TakeCleanShot()
    if (!FileExist(shot)) {
        lastBandsDbg := "no_shot"
        return 0
    }

    if (!IsObject(cat))
        cat := BattleCatalog_Load()
    clientLocale := BattleCatalog_GetClientLocaleKey()
    langTag := RapidOcr_TagFromClientLang()
    ; Crop x=200..510, y=370..820 so full titles (even bottom 4th card) fit while avoiding Back (y=830..898)
    words := RapidOcr_Run(shot, langTag, 200, 370, 310, 450)
    FileDelete, %shot%
    if (!IsObject(words) || words.Length() = 0) {
        lastBandsDbg := "no_ocr_words"
        return 0
    }

    filtered := []
    for _, w in words {
        tTrim := Trim(w.text)
        if (RegExMatch(tTrim, "^\d+/\d+$"))
            continue
        tNorm := SB_NormOcrText(tTrim)
        if (StrLen(tNorm) < 2 || tNorm = "exp")
            continue
        ; Ignore blue promo reward pill words that bridge adjacent Random Battle cards
        if (InStr(tNorm, "promo") || InStr(tNorm, "rewards") || InStr(tNorm, "added") || InStr(tNorm, "chance")
            || InStr(tNorm, "ricompens") || InStr(tNorm, "bustin") || InStr(tNorm, "bonus"))
            continue
        filtered.Push(w)
    }
    if (filtered.Length() = 0) {
        lastBandsDbg := "no_valid_words"
        return 0
    }

    SB_SortOcrWordsReadingOrder(filtered)
    wantLoc := SB_NormOcrText(BattleCatalog_GetLocalizedTitle(battleObj.titles, "", clientLocale))
    wantEn := IsObject(battleObj.titles) && battleObj.titles.HasKey("en_US") ? SB_NormOcrText(battleObj.titles["en_US"]) : ""
    wantDiff := SB_NormOcrText(SB_GetDiffLabelForLocale(battleObj.difficulty, clientLocale, cat))

    if (battleObj.kind = "random") {
        rows := []
        curRow := {minY: filtered[1].y, maxY: filtered[1].y + filtered[1].h, text: filtered[1].text}
        Loop, % filtered.Length() {
            if (A_Index = 1)
                continue
            w := filtered[A_Index]
            if (Abs(w.y - curRow.minY) > 22) {
                rows.Push(curRow)
                curRow := {minY: w.y, maxY: w.y + w.h, text: w.text}
            } else {
                curRow.text .= " " . w.text
                if ((w.y + w.h) > curRow.maxY)
                    curRow.maxY := w.y + w.h
            }
        }
        rows.Push(curRow)

        for idx, row in rows {
            lastBandsDbg .= (idx > 1 ? " | " : "") . "[" . row.minY . ":" . Trim(row.text) . "]"
            if (SB_TextMatchesDiff(row.text, battleObj.difficulty, cat, clientLocale)
                && !SB_MatchesOtherDiff(row.text, battleObj.difficulty, cat, clientLocale)) {
                cy := Round((row.minY + row.maxY) / 2)
                if (cy < 395)
                    continue
                if (cy > 725) {
                    if (allowLowEdge && cy <= 810)
                        return cy + 10
                    continue
                }
                return Max(425, Min(730, cy + 15))
            }
        }
        for _, row in rows {
            normRow := SB_NormOcrText(row.text)
            if (((wantLoc != "" && InStr(normRow, wantLoc)) || (wantEn != "" && InStr(normRow, wantEn)))
                && !SB_MatchesOtherDiff(row.text, battleObj.difficulty, cat, clientLocale)) {
                cy := Round((row.minY + row.maxY) / 2)
                if (cy < 395)
                    continue
                if (cy > 725) {
                    if (allowLowEdge && cy <= 810)
                        return cy + 10
                    continue
                }
                return Max(425, Min(730, cy + 15))
            }
        }
        LogDebug("Solo Battles OCR miss | target=" . battleObj.battleId . " loc=" . clientLocale . " want=" . wantLoc . "/" . wantDiff . " | rows=" . lastBandsDbg)
        return 0
    }

    bands := []
    curBand := {minY: filtered[1].y, maxY: filtered[1].y + filtered[1].h, lastY: filtered[1].y, text: filtered[1].text}
    Loop, % filtered.Length() {
        if (A_Index = 1)
            continue
        w := filtered[A_Index]
        if ((w.y - curBand.lastY) > 45 || (w.y - curBand.minY) > 75) {
            bands.Push(curBand)
            curBand := {minY: w.y, maxY: w.y + w.h, lastY: w.y, text: w.text}
        } else {
            curBand.text .= " " . w.text
            curBand.lastY := w.y
            if ((w.y + w.h) > curBand.maxY)
                curBand.maxY := w.y + w.h
        }
    }
    bands.Push(curBand)

    for idx, band in bands {
        lastBandsDbg .= (idx > 1 ? " | " : "") . "[" . band.minY . ":" . Trim(band.text) . "]"
        normBand := SB_NormOcrText(band.text)
        if (normBand = "")
            continue
        diffMatched := (wantDiff != "" && SB_TextMatchesDiff(band.text, battleObj.difficulty, cat, clientLocale))
        titleMatched := ((wantLoc != "" && InStr(normBand, wantLoc)) || (wantEn != "" && InStr(normBand, wantEn)))
        if (!titleMatched && diffMatched && SB_FuzzyMatchBattleTitle(normBand, battleObj, cat, clientLocale, wantDiff, wantLoc, wantEn)) {
            titleMatched := true
            SB_Log("OCR fuzzy matched " . battleObj.battleId . " from band [" . Trim(band.text) . "]")
        }
        if (!titleMatched)
            continue
        if (SB_MatchesOtherDiff(band.text, battleObj.difficulty, cat, clientLocale))
            continue
        ; Require difficulty match too whenever the card band includes a difficulty keyword,
        ; so duplicate deck titles across tiers (e.g. Mega Delphox ex Deck in Advanced vs Expert) never collide.
        hasAnyDiff := SB_TextMatchesDiff(band.text, 1, cat, clientLocale)
            || SB_TextMatchesDiff(band.text, 2, cat, clientLocale)
            || SB_TextMatchesDiff(band.text, 3, cat, clientLocale)
            || SB_TextMatchesDiff(band.text, 4, cat, clientLocale)
        if (hasAnyDiff && !diffMatched)
            continue
        cy := Round((band.minY + band.maxY) / 2)
        if (cy < 395)
            continue
        if (cy > 725) {
            if (allowLowEdge && cy <= 805)
                return cy + 10
            continue
        }
        return Max(425, Min(730, cy + 20))
    }
    LogDebug("Solo Battles OCR miss | target=" . battleObj.battleId . " loc=" . clientLocale . " want=" . wantLoc . "/" . wantDiff . " | bands=" . lastBandsDbg)
    return 0
}

SB_ClosePrepToLobby(timeoutMs := 6000) {
    global session
    deadline := A_TickCount + timeoutMs
    nextTap := 0
    while (A_TickCount <= deadline) {
        writeLastActivityEpoch(session.get("scriptName"), 4000)
        if (!BTT_PrepScreenOpen() && SB_IsInCategoryLobby())
            return true
        if (BTT_PrepScreenOpen() && A_TickCount >= nextTap) {
            BTT_DevTap(270, 912)
            nextTap := A_TickCount + 1000
        }
        Sleep, 150
    }
    return SB_IsInCategoryLobby()
}

SB_OpenTargetBattle(battleObj) {
    global session

    if (BTT_PrepScreenOpen())
        SB_ClosePrepToLobby(6000)

    lastBands := ""
    tapY := SB_FindVisibleBattleCardY(battleObj, lastBands)
    if (tapY <= 0) {
        Loop, 2 {
            Sleep, 1100
            if (BTT_PrepScreenOpen())
                SB_ClosePrepToLobby(6000)
            tapY := SB_FindVisibleBattleCardY(battleObj, lastBands)
            if (tapY > 0)
                break
        }
    }

    if (tapY <= 0 && BTT_PrepScreenOpen()) {
        SB_ClosePrepToLobby(6000)
        tapY := SB_FindVisibleBattleCardY(battleObj, lastBands)
    }

    ; Scan down to bottom along x=400 (clear of Decks and Back), then up only if needed
    downBands := ""
    if (tapY <= 0) {
        for passIdx, swipeCmd in ["400 700 400 470 700", "400 470 400 700 700"] {
            prevBands := lastBands
            staleSteps := 0
            Loop, 18 {
                adbSwipe(swipeCmd)
                Sleep, 550
                tapY := SB_FindVisibleBattleCardY(battleObj, lastBands)
                if (tapY > 0)
                    break
                if (lastBands != "" && lastBands = prevBands) {
                    staleSteps++
                    if (staleSteps >= 2)
                        break
                } else {
                    staleSteps := 0
                }
                prevBands := lastBands
            }
            if (passIdx = 1)
                downBands := lastBands
            if (tapY > 0)
                break
        }
    }

    if (tapY <= 0)
        tapY := SB_FindVisibleBattleCardY(battleObj, lastBands, "", true)

    if (tapY <= 0) {
        SB_Warn("Could not locate battle card on screen: " . battleObj.battleId . " | downBands=" . downBands . " | lastBands=" . lastBands)
        return false
    }

    SB_Log("Opening battle card " . battleObj.battleId . " at dev(370," . tapY . ")")
    SB_Status("Opening`n" . SB_DisplayName(battleObj))
    deadline := A_TickCount + 12000
    nextTap := 0
    Loop {
        writeLastActivityEpoch(session.get("scriptName"), 4000)
        if (BTT_PrepScreenOpen()) {
            Sleep, 350
            return true
        }
        if (A_TickCount > deadline) {
            SB_Warn("Timed out opening prep screen for " . battleObj.battleId)
            return false
        }
        if (A_TickCount >= nextTap) {
            BTT_DevTap(370, tapY)
            nextTap := A_TickCount + 1400
        }
        Sleep, 200
    }
}

SB_GetDeckTitleById(cat, deckId, localeOverride := "") {
    if (!IsObject(cat) || !IsObject(cat.rentalDecks))
        return ""
    if (localeOverride = "")
        localeOverride := BattleCatalog_GetClientLocaleKey()
    for _, d in cat.rentalDecks {
        if (d.rentalDeckId = deckId)
            return BattleCatalog_GetLocalizedTitle(d.titles, "", localeOverride)
    }
    return ""
}

SB_IsRecommendedBadgeText(rawText, cat := "") {
    t := Trim(rawText)
    if (t = "")
        return false
    norm := SB_NormOcrText(t)
    if (norm = "")
        return false
    if (IsObject(cat) && IsObject(cat.uiLabels) && IsObject(cat.uiLabels.recommended)) {
        for _, label in cat.uiLabels.recommended {
            kw := SB_NormOcrText(label)
            if (kw != "" && InStr(norm, kw))
                return true
        }
    }
    jp := Chr(0x304A) . Chr(0x3059) . Chr(0x3059) . Chr(0x3081)
    zhCn := Chr(0x63A8) . Chr(0x8350)
    zhTw := Chr(0x63A8) . Chr(0x85A6)
    ko := Chr(0xCD94) . Chr(0xCC9C)
    for _, kw in ["recommended", "consigliat", "empfohlen", "recommand", "recomendad", jp, zhCn, zhTw, ko] {
        if (InStr(norm, kw))
            return true
    }
    return false
}

SB_BattleSpeed() {
    global session
    spd := IsObject(session) ? (session.get("setSpeed") + 0) : 1
    return (spd >= 2) ? spd : 1
}

SB_OpenRentalDecksModal(cfg) {
    SetGameSpeed(1)
    Sleep, 300
    deadline := A_TickCount + 8000
    nextTap := 0
    modalOpen := false
    while (A_TickCount <= deadline) {
        if (!BTT_PrepScreenOpen() && BTT_DeckModalOpen()) {
            modalOpen := true
            break
        }
        if (BTT_DeckEditorOpen()) {
            BTT_DevTap(140, 910)
            Sleep, 1000
        }
        if (A_TickCount >= nextTap) {
            BTT_DevTap(270, 620)
            nextTap := A_TickCount + 1400
        }
        Sleep, 150
    }
    if (!modalOpen) {
        SetGameSpeed(SB_BattleSpeed())
        return false
    }

    ; Switch to Rental Decks tab at (395, 822)
    deadline := A_TickCount + 6000
    nextTap := 0
    rentalTab := false
    while (A_TickCount <= deadline) {
        if (BTT_RentalTabActive()) {
            rentalTab := true
            break
        }
        if (A_TickCount >= nextTap) {
            BTT_DevTap(395, 822)
            nextTap := A_TickCount + 1200
        }
        Sleep, 150
    }
    if (!rentalTab) {
        BTT_DevTap(140, 908)
        cancelDeadline := A_TickCount + 5000
        while (A_TickCount <= cancelDeadline && !BTT_PrepScreenOpen())
            Sleep, 150
        SetGameSpeed(SB_BattleSpeed())
        return false
    }
    Sleep, 400
    return true
}

SB_ConfirmDeckModal(cfg) {
    global session
    deadline := A_TickCount + 8000
    nextTap := 0
    confirmed := false
    while (A_TickCount <= deadline) {
        if (IsObject(session))
            writeLastActivityEpoch(session.get("scriptName"), 4000)
        if (BTT_PrepScreenOpen() && !BTT_DeckModalOpen()) {
            confirmed := true
            break
        }
        if (A_TickCount >= nextTap) {
            BTT_DevTap(395, 908)
            nextTap := A_TickCount + 1400
        }
        Sleep, 150
    }
    if (!confirmed) {
        BTT_DevTap(140, 908)
        cancelDeadline := A_TickCount + 5000
        while (A_TickCount <= cancelDeadline && !BTT_PrepScreenOpen()) {
            if (IsObject(session))
                writeLastActivityEpoch(session.get("scriptName"), 4000)
            Sleep, 150
        }
    }
    SetGameSpeed(SB_BattleSpeed())
    return confirmed
}

SB_SelectDeckForAuto(cfg, cat, battleObj := "") {
    mode := BattleConfig_NormalizeDeckMode(cfg.rentalDeckMode)
    if (mode = "current")
        return true

    langTag := RapidOcr_TagFromClientLang()
    clientLocale := BattleCatalog_GetClientLocaleKey()

    if (mode = "recommended") {
        if (!SB_OpenRentalDecksModal(cfg))
            return false

        if (IsObject(battleObj) && battleObj.kind = "random") {
            SB_Log("Random Battle: selecting first Rental Deck directly")
            BTT_DevTap(144, 520)
            Sleep, 500
            return SB_ConfirmDeckModal(cfg)
        }

        pickX := 0, pickY := 0
        scrolled := false
        Loop, 2 {
            shot := SB_TakeCleanShot()
            if (FileExist(shot)) {
                words := RapidOcr_Run(shot, langTag, 20, 315, 500, 470)
                FileDelete, %shot%
                if (IsObject(words)) {
                    for _, w in words {
                        if (SB_IsRecommendedBadgeText(w.text, cat)) {
                            pickX := (w.x < 270) ? 144 : 396
                            pickY := Max(420, Min(740, w.y + 150))
                            SB_Log("Selected Recommended Rental Deck at dev(" . pickX . "," . pickY . ")")
                            break
                        }
                    }
                }
            }
            if (pickX > 0)
                break
            if (A_Index = 1) {
                adbSwipe("270 700 270 380 450")
                Sleep, 650
                scrolled := true
            }
        }

        if (pickX <= 0) {
            if (scrolled) {
                adbSwipe("270 380 270 720 350")
                Sleep, 550
            }
            pickX := 144, pickY := 520
            SB_Log("No Recommended badge found; falling back to first Rental Deck")
        }

        BTT_DevTap(pickX, pickY)
        Sleep, 500
        return SB_ConfirmDeckModal(cfg)
    }

    ; Specific Rental Deck by ID/title (using RapidOCR inside Select a Deck -> Rental Decks)
    wantTitle := SB_NormOcrText(SB_GetDeckTitleById(cat, cfg.rentalDeckId, clientLocale))
    if (wantTitle = "" && clientLocale != "en_US")
        wantTitle := SB_NormOcrText(SB_GetDeckTitleById(cat, cfg.rentalDeckId, "en_US"))
    if (wantTitle = "") {
        ok := BTT_SelectFirstRentalDeck()
        SetGameSpeed(SB_BattleSpeed())
        return ok
    }

    if (!SB_OpenRentalDecksModal(cfg))
        return false

    ; Scan rental deck cards (2-column grid in y=360..790); scroll once if needed
    pickX := 0, pickY := 0
    scrolled := false
    Loop, 2 {
        shot := SB_TakeCleanShot()
        if (FileExist(shot)) {
            words := RapidOcr_Run(shot, langTag, 20, 360, 500, 440)
            FileDelete, %shot%
            if (IsObject(words)) {
                SB_SortOcrWordsReadingOrder(words)
                ; Check left column (x < 270) and right column (x >= 270) in top & bottom halves
                for _, rowBand in [{y1: 360, y2: 660, cy: 520}, {y1: 661, y2: 800, cy: 740}] {
                    for _, colBand in [{x1: 20, x2: 269, cx: 144}, {x1: 270, x2: 520, cx: 396}] {
                        txt := ""
                        for _, w in words {
                            if (w.x >= colBand.x1 && w.x <= colBand.x2 && w.y >= rowBand.y1 && w.y <= rowBand.y2)
                                txt .= w.text
                        }
                        if (InStr(SB_NormOcrText(txt), wantTitle)) {
                            pickX := colBand.cx
                            pickY := rowBand.cy
                            break
                        }
                    }
                    if (pickX > 0)
                        break
                }
            }
        }
        if (pickX > 0)
            break
        if (A_Index = 1) {
            adbSwipe("270 700 270 420 350")
            scrolled := true
            Sleep, 600
        }
    }

    if (pickX <= 0) {
        SB_Warn("Specific rental deck not found (" . cfg.rentalDeckId . "); falling back to first Rental Deck")
        if (scrolled) {
            adbSwipe("270 420 270 720 350")
            Sleep, 550
        }
        pickX := 144, pickY := 520
    }

    BTT_DevTap(pickX, pickY)
    Sleep, 500
    return SB_ConfirmDeckModal(cfg)
}

SB_RecoverAfterErrorPopup(timeoutSec := 45) {
    global session
    deadline := A_TickCount + (timeoutSec * 1000)
    nextNoTap := 0
    nextWelcomeTap := 0
    while (A_TickCount <= deadline) {
        writeLastActivityEpoch(session.get("scriptName"), 4000)
        if (SB_IsInCategoryLobby() || BTT_Match("StepUp") || BTT_Match("BattleActivated")
            || FindOrLoseImage("Friend_BottomDarkHomeIcon", 0, 0, , true)
            || FindOrLoseImage("Common_ShopButtonInMain", 0, 0, , true)
            || FindOrLoseImage("Common_ActivatedHomeInMainMenu", 0, 0, , true)
            || FindOrLoseImage("WonderPick_WonderPickButtonInHome", 0, 0, , true)
            || FindOrLoseImage("Common_InactiveSocialInMainMenu", 0, 0, , true)
            || FindOrLoseImage("Pack_BackButtonInSelectPackScreen", 0, 0, , true)
            || FindOrLoseImage("Pack_PackPointButton", 0, 0, , true)
            || FindOrLoseImage("Pack_NewHG", 0, 0, , true)) {
            Sleep, 500
            return true
        }
        if (SB_ResumePopupOpen()) {
            if (A_TickCount >= nextNoTap) {
                BTT_DevTap(152, 638)
                nextNoTap := A_TickCount + 1500
            }
        } else if (IsTitleWelcomeScreen() && A_TickCount >= nextWelcomeTap) {
            TapToStartFromWelcome()
            nextWelcomeTap := A_TickCount + 2500
        }
        Sleep, 300
    }
    return false
}

SB_AdvancePostVictoryToLobby(timeoutSec := 65, isRandom := false, errTickBefore := -1) {
    global session, g_lastErrorPopupTick, g_lastErrorPopupName

    if (errTickBefore = -1)
        errTickBefore := g_lastErrorPopupTick

    deadline := A_TickCount + (timeoutSec * 1000)
    cleanLobbyFrames := 0
    battleActTicks := 0
    nextTap := 0
    while (A_TickCount <= deadline) {
        writeLastActivityEpoch(session.get("scriptName"), 4000)
        if (g_lastErrorPopupTick != errTickBefore) {
            SB_Warn("Post-victory interrupted by error popup (" . g_lastErrorPopupName . "); recovering")
            SB_RecoverAfterErrorPopup(45)
            return false
        }

        ; Stop tapping BEFORE anything touches (270, 902) once back in Lobby or Battle hub!
        if (SB_IsInCategoryLobby() || BTT_Match("StepUp")) {
            cleanLobbyFrames++
            if (cleanLobbyFrames >= 2) {
                if (!isRandom) {
                    Sleep, 350
                    return true
                }
                ; Random Battles auto-reopen Prep over the lobby after winning (~0.5-1.5s)
                watchEnd := A_TickCount + 2000
                while (A_TickCount <= watchEnd) {
                    writeLastActivityEpoch(session.get("scriptName"), 4000)
                    if (g_lastErrorPopupTick != errTickBefore) {
                        SB_Warn("Post-victory interrupted by error popup (" . g_lastErrorPopupName . "); recovering")
                        SB_RecoverAfterErrorPopup(45)
                        return false
                    }
                    if (BTT_PrepScreenOpen())
                        return SB_ClosePrepToLobby(6000)
                    Sleep, 150
                }
                return SB_IsInCategoryLobby() || BTT_Match("StepUp")
            }
            Sleep, 250
            continue
        }
        cleanLobbyFrames := 0

        if (A_TickCount >= nextTap) {
            if (BTT_Match("BattleToast")) {
                battleActTicks := 0
                BTT_DevTap(270, 770)
                nextTap := A_TickCount + 950
            } else if (BTT_PrepScreenOpen()) {
                battleActTicks := 0
                BTT_DevTap(270, 912)
                nextTap := A_TickCount + 1400
            } else if (!BTT_Match("BattleActivated")) {
                battleActTicks := 0
                BTT_DevTap(355, 905)
                nextTap := A_TickCount + 950
            } else {
                battleActTicks++
                if (battleActTicks >= 3) {
                    BTT_DevTap(387, 708)
                    nextTap := A_TickCount + 1200
                    battleActTicks := 0
                }
            }
        }
        Sleep, 200
    }
    SB_Warn("Timed out waiting to return to lobby after victory")
    return false
}

SB_ExecuteAutoBattle(cfg, cat, battleObj, ByRef autoDeckState) {
    global session, g_lastErrorPopupTick, g_lastErrorPopupName

    deckMode := BattleConfig_NormalizeDeckMode(cfg.rentalDeckMode)
    isRandom := (IsObject(battleObj) && battleObj.kind = "random")
    needDeckSelect := false
    if (deckMode = "recommended") {
        needDeckSelect := isRandom ? (autoDeckState != "first_rental") : true
    } else {
        needDeckSelect := (autoDeckState = "")
    }

    if (needDeckSelect) {
        SB_Status("Selecting Auto-Battle deck...")
        deckOk := SB_SelectDeckForAuto(cfg, cat, battleObj)
        if (!deckOk && deckMode = "recommended") {
            SB_Warn("Recommended rental deck selection failed; continuing with active deck")
        }
        if (deckOk) {
            autoDeckState := (deckMode = "recommended") ? (isRandom ? "first_rental" : "recommended") : "fixed"
        } else if (deckMode = "current") {
            autoDeckState := "fixed"
        }
    }

    SetGameSpeed(SB_BattleSpeed())
    Sleep, 300

    navFailCount := 0
    maxAttempts := 6
    Loop, %maxAttempts% {
        attempt := A_Index
        ; Ensure we are on prep screen if retrying after a loss that returned to lobby or recovery
        if (!BTT_PrepScreenOpen()) {
            if (!SB_IsInCategoryLobby()) {
                if (!BTT_Match("StepUp") && !BTT_ReturnHomeFromBattle()) {
                    navFailCount++
                    if (navFailCount >= 3) {
                        SB_Warn("Failed to recover lobby before Auto-Battle attempt #" . attempt . " on " . battleObj.battleId)
                        return false
                    }
                    continue
                }
                if (!SB_EnterCategoryLobby(battleObj.kind)) {
                    navFailCount++
                    if (navFailCount >= 3) {
                        SB_Warn("Failed to re-enter lobby before Auto-Battle attempt #" . attempt . " on " . battleObj.battleId)
                        return false
                    }
                    continue
                }
            }
            if (!SB_OpenTargetBattle(battleObj)) {
                navFailCount++
                if (navFailCount >= 3) {
                    SB_Warn("Failed to open target battle on retry #" . attempt . " for " . battleObj.battleId)
                    return false
                }
                continue
            }
        }
        navFailCount := 0

        ; Ensure Auto is enabled
        autoDeadline := A_TickCount + 20000
        ready := false
        while (!ready) {
            writeLastActivityEpoch(session.get("scriptName"), 4000)
            if (BTT_Match("AutoOn")) {
                ready := true
            } else if (BTT_Match("AutoOff")) {
                BTT_Tap(254, 500)
                Sleep, 700
            } else if (A_TickCount > autoDeadline) {
                SB_Warn("Pre-battle Auto toggle never confirmed")
                return false
            } else {
                Sleep, 200
            }
        }

        SB_Log("Auto-Battle attempt #" . attempt . " on " . battleObj.battleId . " (speed " . SB_BattleSpeed() . "x)")
        SB_Status((attempt > 1 ? "Auto (retry #" . attempt . ")`n" : "Auto`n") . SB_DisplayName(battleObj))
        BTT_DevTap(270, 815)
        launchDeadline := A_TickCount + 8000
        nextLaunchTap := A_TickCount + 2000
        while (A_TickCount <= launchDeadline && BTT_PrepScreenOpen()) {
            writeLastActivityEpoch(session.get("scriptName"), 4000)
            if (A_TickCount >= nextLaunchTap) {
                BTT_DevTap(270, 815)
                nextLaunchTap := A_TickCount + 2000
            }
            Sleep, 250
        }

        battleDeadline := A_TickCount + 360000
        autoErrTick := g_lastErrorPopupTick
        nextPidCheck := A_TickCount + 4000
        result := ""
        while (result = "") {
            writeLastActivityEpoch(session.get("scriptName"), 4000)
            if (g_lastErrorPopupTick != autoErrTick) {
                SB_Warn("Auto-Battle interrupted by error popup (" . g_lastErrorPopupName . ") on " . battleObj.battleId)
                SB_RecoverAfterErrorPopup(45)
                return false
            }
            if (BTT_Match("BattleWon") && BTT_StableMatch("BattleWon", 1500))
                result := "win"
            else if (BTT_Match("BattleLost") && BTT_StableMatch("BattleLost", 1500))
                result := "loss"
            else if (BTT_Match("BattleTie") && BTT_StableMatch("BattleTie", 1500))
                result := "tie"
            else if (A_TickCount > battleDeadline) {
                SB_Warn("Auto-Battle timed out after 360s on " . battleObj.battleId)
                return false
            } else {
                if (A_TickCount >= nextPidCheck) {
                    if (getPTCGPAppPid() = "") {
                        SB_Warn("Game process exited during Auto-Battle on " . battleObj.battleId)
                        adbWriteRaw("rm -f /data/data/jp.pokemon.pokemontcgp/files/UserPreferences/v1/SoloBattleResumeUserPrefs")
                        startPTCGPApp()
                        waitForAppBootScreen()
                        SetConfiguredGameSpeed()
                        return false
                    }
                    nextPidCheck := A_TickCount + 4000
                }
                BTT_BlindTap(30, 360)
                Sleep, 300
            }
        }

        if (result = "win") {
            SB_Log("Auto-Battle won " . battleObj.battleId)
            return SB_AdvancePostVictoryToLobby(65, (battleObj.kind = "random"))
        }

        SB_Log("Auto-Battle " . result . " on " . battleObj.battleId . " (attempt #" . attempt . "), retrying...")
        ; Advance defeat screen & toast back to prep/lobby before retry
        cleanFrames := 0
        toastDeadline := A_TickCount + 25000
        while (A_TickCount < toastDeadline) {
            writeLastActivityEpoch(session.get("scriptName"), 4000)
            if (g_lastErrorPopupTick != autoErrTick) {
                SB_Warn("Post-defeat recovery interrupted by error popup (" . g_lastErrorPopupName . ") on " . battleObj.battleId)
                SB_RecoverAfterErrorPopup(45)
                return false
            }
            cap := BTT_GrabWindowBitmap()
            if (!IsObject(cap)) {
                Sleep, 150
                continue
            }
            if (BTT_PostDefeatToastOpen(cap) || BTT_Match("BattleToast")) {
                cleanFrames := 0
                BTT_DevTap(270, 770)
                Sleep, 250
            } else if (BTT_DefeatScreenOpen(cap) || BTT_Match("BattleLost") || BTT_Match("BattleTie")) {
                cleanFrames := 0
                BTT_DevTap(270, 902)
                Sleep, 250
            } else if (BTT_PrepScreenOpen(cap) || SB_IsInCategoryLobby(cap)) {
                cleanFrames++
                if (cleanFrames >= 2)
                    break
                Sleep, 200
            } else {
                cleanFrames := 0
                Sleep, 150
            }
        }
    }
    return false
}

SB_ExecuteFastBattle(cfg, battleObj) {
    global session, g_lastErrorPopupTick, g_lastErrorPopupName

    prefPath := "/data/data/jp.pokemon.pokemontcgp/files/UserPreferences/v1/SoloBattleResumeUserPrefs"

    ; Ensure Auto is OFF so battle cannot end prematurely before force-stop
    offDeadline := A_TickCount + 15000
    while (BTT_Match("AutoOn")) {
        writeLastActivityEpoch(session.get("scriptName"), 4000)
        if (A_TickCount > offDeadline) {
            SB_Warn("Could not turn Auto Off before Fast battle")
            return false
        }
        BTT_Tap(254, 500)
        Sleep, 500
    }

    adbWriteRaw("rm -f " . prefPath)
    SB_Log("Fast mode starting " . battleObj.battleId)
    SB_Status("Fast`n" . SB_DisplayName(battleObj))
    BTT_DevTap(270, 815)

    ; CRITICAL: Wait until SoloBattleResumeUserPrefs exceeds 1000 bytes AND is stable
    ; alongside the in-battle UI (or a 5s size-stability fallback) before stopping the app.
    startTick := A_TickCount
    prefDeadline := A_TickCount + 45000
    nextBattleTap := A_TickCount + 2500
    prefReady := false
    prefSize := 0
    prevPrefSize := 0
    stableCount := 0
    stableSince := 0
    readyReason := ""
    while (A_TickCount <= prefDeadline) {
        writeLastActivityEpoch(session.get("scriptName"), 4000)
        Sleep, 600
        szOut := Trim(StrReplace(adbWriteRaw("stat -c '%s' " . prefPath . " 2>/dev/null || echo 0", true, 5000), "`r"), "`n`t ")
        prefSize := RegExMatch(szOut, "^\d+$") ? (szOut + 0) : 0
        if (prefSize > 1000) {
            if (prefSize = prevPrefSize) {
                stableCount++
                if (!stableSince)
                    stableSince := A_TickCount
            } else {
                stableCount := 0
                stableSince := 0
            }
        } else {
            stableCount := 0
            stableSince := 0
        }
        prevPrefSize := prefSize

        menuVis := (prefSize > 1000) ? BTT_BattleMenuButtonVisible() : false
        if (prefSize > 1000 && stableCount >= 1 && menuVis) {
            readyReason := "battle menu visible"
            prefReady := true
            break
        }
        if (prefSize > 1000 && stableSince > 0 && (A_TickCount - stableSince) >= 5000) {
            readyReason := "prefs stable 5s fallback"
            prefReady := true
            break
        }
        if (prefSize = 0 && A_TickCount >= nextBattleTap && BTT_PrepScreenOpen()) {
            BTT_DevTap(270, 815)
            nextBattleTap := A_TickCount + 2500
        }
    }
    if (!prefReady) {
        SB_Warn("SoloBattleResumeUserPrefs did not reach >1000 bytes (last=" . prefSize . ") on " . battleObj.battleId)
        adbWriteRaw("rm -f " . prefPath)
        return false
    }

    SB_Log("Fast mode ready (" . prefSize . " bytes, " . readyReason . ", " . (A_TickCount - startTick) . "ms); stopping app and writing win replay")
    closePTCGPApp()
    Sleep, 800

    fastRes := RunPtcgpbBattleFast()
    if (!IsObject(fastRes) || !fastRes.ok) {
        SB_Warn("RunPtcgpbBattleFast failed on " . battleObj.battleId)
        adbWriteRaw("rm -f " . prefPath)
        startPTCGPApp()
        waitForAppBootScreen()
        SetConfiguredGameSpeed()
        return false
    }

    FixPTCGPAppUserPreferencesOwnership()
    startPTCGPApp()
    waitForAppBootScreen()

    bootState := SB_WaitForBootOrResume(45)
    if (bootState != "resume") {
        SB_Warn("Resume popup did not appear after Fast battle injection (state=" . bootState . ")")
        adbWriteRaw("rm -f " . prefPath)
        SetConfiguredGameSpeed()
        return false
    }

    ; Restore configured 3x speed immediately on Resume dialog (static top-left icon, safe margin)
    SetConfiguredGameSpeed()

    resumeErrTick := g_lastErrorPopupTick

    ; Confirm Resume -> Yes (388, 638)
    confirmDeadline := A_TickCount + 10000
    nextTap := 0
    while (A_TickCount <= confirmDeadline && SB_ResumePopupOpen()) {
        writeLastActivityEpoch(session.get("scriptName"), 4000)
        if (A_TickCount >= nextTap) {
            BTT_DevTap(388, 638)
            nextTap := A_TickCount + 1500
        }
        Sleep, 250
    }

    ; Wait up to 65s for Victory screen (checking error popups, BattleWon, pref truncation, and app PID)
    SB_Status("Fast`n" . SB_DisplayName(battleObj) . "`nWaiting for Victory...")
    winDeadline := A_TickCount + 65000
    nextPidCheck := A_TickCount + 4000
    nextPrefCheck := A_TickCount + 2000
    won := false
    winReason := ""
    while (A_TickCount <= winDeadline) {
        writeLastActivityEpoch(session.get("scriptName"), 4000)
        if (g_lastErrorPopupTick != resumeErrTick) {
            SB_Warn("Fast resume interrupted by error popup (" . g_lastErrorPopupName . ") on " . battleObj.battleId)
            adbWriteRaw("rm -f " . prefPath)
            SB_RecoverAfterErrorPopup(45)
            return false
        }
        if (BTT_Match("BattleWon") && BTT_StableMatch("BattleWon", 250)) {
            won := true
            winReason := "BattleWon"
            break
        }
        if (A_TickCount >= nextPrefCheck) {
            nextPrefCheck := A_TickCount + 500
            szOut := Trim(StrReplace(adbWriteRaw("if [ -f " . prefPath . " ]; then stat -c '%s' " . prefPath . " 2>/dev/null; else echo GONE; fi", true, 3000), "`r"), "`n`t ")
            if (szOut = "0" || szOut = "GONE") {
                Sleep, 350
                if (g_lastErrorPopupTick != resumeErrTick) {
                    SB_Warn("Fast resume interrupted by error popup (" . g_lastErrorPopupName . ") on " . battleObj.battleId)
                    adbWriteRaw("rm -f " . prefPath)
                    SB_RecoverAfterErrorPopup(45)
                    return false
                }
                if (getPTCGPAppPid() != "" && !SB_ResumePopupOpen()) {
                    won := true
                    winReason := "prefs cleared"
                    break
                }
            }
        }
        if (A_TickCount >= nextPidCheck) {
            if (getPTCGPAppPid() = "") {
                SB_Warn("Game process exited after Fast resume on " . battleObj.battleId)
                adbWriteRaw("rm -f " . prefPath)
                startPTCGPApp()
                waitForAppBootScreen()
                SetConfiguredGameSpeed()
                return false
            }
            nextPidCheck := A_TickCount + 2500
        }
        Sleep, 250
    }
    if (!won) {
        SB_Warn("Timed out waiting for Victory after Fast resume on " . battleObj.battleId)
        adbWriteRaw("rm -f " . prefPath)
        return false
    }

    SB_Log("Fast mode won " . battleObj.battleId . " (" . winReason . ")")
    SB_Status("Fast`n" . SB_DisplayName(battleObj) . "`nVictory!")
    return SB_AdvancePostVictoryToLobby(65, (battleObj.kind = "random"), resumeErrTick)
}

SB_GetClearedSetFromAccountMeta(instance, fileName, filePath := "") {
    clearedSet := {}
    accountMeta := AccountMetadata_Get(instance, fileName, filePath)
    if (IsObject(accountMeta) && IsObject(accountMeta["clearedSoloBattles"])) {
        for _, bid in accountMeta["clearedSoloBattles"] {
            bid := Trim(bid)
            if (bid != "")
                clearedSet[bid] := true
        }
    }
    return clearedSet
}

SB_RamClearedMap(ramStatus) {
    m := {}
    if (!IsObject(ramStatus) || !ramStatus.ok || !IsObject(ramStatus.clearedList))
        return m
    for _, cid in ramStatus.clearedList {
        if (cid != "")
            m[cid] := true
    }
    return m
}

SB_SelectSandslashDeck() {
    global session
    SetGameSpeed(1)
    Sleep, 400

    deadline := A_TickCount + 8000
    nextTap := 0
    modalOpen := false
    while (A_TickCount <= deadline) {
        writeLastActivityEpoch(session.get("scriptName"), 4000)
        if (!BTT_PrepScreenOpen() && BTT_DeckModalOpen()) {
            modalOpen := true
            break
        }
        if (BTT_DeckEditorOpen()) {
            BTT_DevTap(140, 910)
            Sleep, 1000
        }
        if (A_TickCount >= nextTap) {
            BTT_DevTap(270, 620)
            nextTap := A_TickCount + 1400
        }
        Sleep, 150
    }
    if (!modalOpen) {
        SB_Warn("Fast mode: deck modal did not open for 01 Sandslash Deck; keeping current deck")
        SetConfiguredGameSpeed()
        return false
    }
    Sleep, 400

    if (BTT_RentalTabActive()) {
        deadline := A_TickCount + 6000
        nextTap := 0
        myTab := false
        while (A_TickCount <= deadline) {
            writeLastActivityEpoch(session.get("scriptName"), 4000)
            if (!BTT_RentalTabActive()) {
                myTab := true
                break
            }
            if (A_TickCount >= nextTap) {
                BTT_DevTap(140, 822)
                nextTap := A_TickCount + 1200
            }
            Sleep, 150
        }
        if (!myTab) {
            SB_Warn("Fast mode: My Decks tab did not activate; cancelling deck modal")
            BTT_DevTap(140, 908)
            cancelDeadline := A_TickCount + 5000
            while (A_TickCount <= cancelDeadline && !BTT_PrepScreenOpen()) {
                writeLastActivityEpoch(session.get("scriptName"), 4000)
                Sleep, 200
            }
            SetConfiguredGameSpeed()
            return false
        }
        Sleep, 400
    }

    ; Select guaranteed starter slot 01 Sandslash Deck (top-right slot on My Decks)
    BTT_DevTap(398, 370)
    Sleep, 350

    deadline := A_TickCount + 10000
    nextTap := 0
    confirmed := false
    while (A_TickCount <= deadline) {
        writeLastActivityEpoch(session.get("scriptName"), 4000)
        if (BTT_PrepScreenOpen() && !BTT_DeckModalOpen()) {
            confirmed := true
            break
        }
        if (A_TickCount >= nextTap) {
            BTT_DevTap(395, 908)
            nextTap := A_TickCount + 1400
        }
        Sleep, 150
    }
    if (!confirmed) {
        BTT_DevTap(140, 908)
        cancelDeadline := A_TickCount + 5000
        while (A_TickCount <= cancelDeadline && !BTT_PrepScreenOpen()) {
            writeLastActivityEpoch(session.get("scriptName"), 4000)
            Sleep, 150
        }
    }
    SetConfiguredGameSpeed()
    if (confirmed)
        SB_Log("Fast mode: selected 01 Sandslash Deck")
    else
        SB_Warn("Fast mode: confirm OK timed out selecting 01 Sandslash Deck")
    return confirmed
}

SB_RandomTasksDoneKey(battleId) {
    return battleId . "#tasks"
}

SB_GetPendingHourglassTasks(battleObj, ramTryCounts := "", clearedSet := "") {
    res := {pendingCount: 0, remPoints: 0, maxTarget: 0}
    if (!IsObject(battleObj) || !IsObject(battleObj.hourglassTasks) || battleObj.hourglassTasks.Length() = 0)
        return res
    bid := battleObj.battleId
    hasRamForBattle := (IsObject(ramTryCounts) && ramTryCounts.HasKey(bid))
    if (!hasRamForBattle && IsObject(clearedSet) && clearedSet.HasKey(SB_RandomTasksDoneKey(bid)))
        return res
    for _, tk in battleObj.hourglassTasks {
        tid := tk.battleTryId
        target := tk.targetCount + 0
        if (target > res.maxTarget)
            res.maxTarget := target
        cur := (hasRamForBattle && ramTryCounts[bid].HasKey(tid)) ? (ramTryCounts[bid][tid] + 0) : 0
        if (cur < target) {
            res.pendingCount++
            diff := target - cur
            if (diff > res.remPoints)
                res.remPoints := diff
        }
    }
    return res
}

SB_SyncRamClearedStatus(ByRef clearedSet, maxAttempts := 2, ByRef ramTryCounts := "") {
    global session
    ramStatus := GetPtcgpbSoloBattleStatus(maxAttempts)
    if (!IsObject(ramStatus) || !ramStatus.ok)
        return false
    if (IsObject(ramStatus.clearedList) && ramStatus.clearedList.Length() > 0) {
        AccountMetadata_MarkSoloBattlesCleared(session.get("scriptName"), session.get("accountFileName"), ramStatus.clearedList, session.get("loadedAccount"))
        for _, bid in ramStatus.clearedList {
            if (bid != "")
                clearedSet[bid] := true
        }
    }
    if (IsObject(ramStatus.tryCounts))
        ramTryCounts := ramStatus.tryCounts
    return ramStatus
}

SB_PrereqsMet(battleObj, clearedSet, cat := "", expiredIds := "") {
    if (!IsObject(battleObj.openConditions) || battleObj.openConditions.Length() = 0)
        return true
    for _, reqId in battleObj.openConditions {
        if (IsObject(cat) && (!cat.byId.HasKey(reqId) || (IsObject(expiredIds) && expiredIds.HasKey(reqId))))
            continue
        if (!clearedSet.HasKey(reqId))
            return false
    }
    return true
}

BotSoloBattles_Run() {
    global session

    cfg := BattleConfig_Load()
    cat := BattleCatalog_Load()
    if (BattleCatalog_NeedsRefresh(cat)) {
        if (SB_ShouldAutoRefreshCatalog(session.get("lastBattleCatalogAutoRefreshTick"), A_TickCount, 900000)) {
            SB_Log("Helper\battles_locale.json missing, expired, or outdated (v<" . BattleCatalog_ExpectedVersion() . "); auto-refreshing from game data...")
            session.set("lastBattleCatalogAutoRefreshTick", A_TickCount)
            if (RefreshPtcgpbBattleCatalog(true))
                cat := BattleCatalog_Load(true)
        }
    }
    if (!IsObject(cat) || !cat.ok) {
        SB_Warn("Helper\battles_locale.json missing or empty; cannot resolve battle plan")
        return false
    }
    if (BattleCatalog_IsAllExpired(cat)) {
        SB_Log("Solo battle catalog is expired and game data has no active season yet; skipping")
        return true
    }

    rawTargets := BattleConfig_GetTargetBattles(cfg, cat)
    expiredIds := BattleConfig_GetExpiredBattleMap(cat)
    blockedMap := BattleConfig_GetBlockedMap(cfg, cat)
    targets := []
    if (IsObject(rawTargets)) {
        for _, t in rawTargets {
            b := IsObject(t) ? t.battle : ""
            if (!IsObject(b) || b.kind = "event" || blockedMap.HasKey(b.battleId))
                continue
            targets.Push(t)
        }
    }
    if (targets.Length() = 0) {
        SB_Log("0 reachable enabled battles configured in Config\BattleManager.ini; skipping")
        return true
    }

    clearedSet := SB_GetClearedSetFromAccountMeta(session.get("scriptName"), session.get("accountFileName"), session.get("loadedAccount"))
    ramTryCounts := {}
    ramInitial := SB_SyncRamClearedStatus(clearedSet, 2, ramTryCounts)

    SB_PersistCompletedRandomTasks(targets, cfg, ramTryCounts, clearedSet)
    pending := []
    autoCnt := 0
    fastCnt := 0
    for _, t in targets {
        b := t.battle
        bid := b.battleId
        needClear := !clearedSet.HasKey(bid)
        tasksEnabled := BattleConfig_RandomTasksEnabled(cfg, b)
        needTasks := false
        if (tasksEnabled) {
            tState := SB_GetPendingHourglassTasks(b, ramTryCounts, clearedSet)
            needTasks := (tState.pendingCount > 0)
        }
        if (!needClear && !needTasks)
            continue
        pending.Push(t)
        if (t.method = "auto")
            autoCnt++
        else if (t.method = "fast")
            fastCnt++
    }

    if (IsObject(ramInitial) && ramInitial.ok) {
        SB_Log("RAM sync: cleared=" . ramInitial.clearedCount . "/" . ramInitial.total . " | pendingTargets=" . pending.Length() . " (auto=" . autoCnt . ", fast=" . fastCnt . ")")
    } else {
        SB_Log("Initial RAM sync deferred until Solo Hub entry | pendingTargets=" . pending.Length() . " (auto=" . autoCnt . ", fast=" . fastCnt . ")")
    }

    if (pending.Length() = 0) {
        SB_Log("All configured battles already cleared on this account")
        return true
    }

    if (!SB_NavigateHomeToSoloHub()) {
        SetConfiguredGameSpeed()
        return false
    }

    ; Re-sync RAM after entering Solo Hub if initial probe ran before Solo state loaded
    if (!IsObject(ramInitial) || !ramInitial.ok) {
        ramHub := SB_SyncRamClearedStatus(clearedSet, 2, ramTryCounts)
        if (IsObject(ramHub) && ramHub.ok) {
            SB_Log("Solo Hub RAM sync: cleared=" . ramHub.clearedCount . "/" . ramHub.total)
            SB_PersistCompletedRandomTasks(targets, cfg, ramTryCounts, clearedSet)
        }
    }

    currentKind := ""
    autoDeckState := ""
    fastDeckSelected := false
    fastWonIds := []
    allOk := true

    for idx, t in targets {
        b := t.battle
        bid := b.battleId
        needClear := !clearedSet.HasKey(bid)
        tasksEnabled := BattleConfig_RandomTasksEnabled(cfg, b)
        needTasks := (tasksEnabled && SB_GetPendingHourglassTasks(b, ramTryCounts, clearedSet).pendingCount > 0)
        if (!needClear && !needTasks)
            continue

        if (needClear && !SB_PrereqsMet(b, clearedSet, cat, expiredIds)) {
            SB_Warn("Skipping " . bid . " because prerequisite battle is not cleared")
            allOk := false
            continue
        }

        won := !needClear
        if (needClear) {
            if (currentKind = b.kind && BTT_PrepScreenOpen())
                SB_ClosePrepToLobby(6000)

            if (currentKind != b.kind || !SB_IsInCategoryLobby()) {
                if (!SB_EnterCategoryLobby(b.kind)) {
                    allOk := false
                    currentKind := ""
                    continue
                }
                currentKind := b.kind
            }

            if (!SB_OpenTargetBattle(b)) {
                allOk := false
                currentKind := ""
                continue
            }

            if (t.method = "fast") {
                maxFastAttempts := 2
                Loop, %maxFastAttempts% {
                    fastAttempt := A_Index
                    if (fastAttempt > 1) {
                        SB_Log("Retrying Fast battle " . bid . " (attempt " . fastAttempt . "/" . maxFastAttempts . ")")
                        if (BTT_PrepScreenOpen())
                            SB_ClosePrepToLobby(6000)
                        if (!SB_IsInCategoryLobby()) {
                            if (!BTT_Match("StepUp"))
                                BTT_ReturnHomeFromBattle()
                            if (!SB_EnterCategoryLobby(b.kind)) {
                                currentKind := ""
                                break
                            }
                            currentKind := b.kind
                        }
                        if (!SB_OpenTargetBattle(b)) {
                            currentKind := ""
                            break
                        }
                    }
                    if (!fastDeckSelected) {
                        if (SB_SelectSandslashDeck()) {
                            fastDeckSelected := true
                            autoDeckState := ""
                        } else {
                            SB_Warn("Fast mode aborted attempt on " . bid . " because 01 Sandslash Deck selection failed")
                            won := false
                            currentKind := ""
                            continue
                        }
                    }
                    won := SB_ExecuteFastBattle(cfg, b)
                    if (BTT_PrepScreenOpen())
                        SB_ClosePrepToLobby(6000)
                    ; App was restarted by Fast mode and Victory returned straight to the same category lobby
                    currentKind := SB_IsInCategoryLobby() ? b.kind : ""
                    if (won)
                        break
                }
            } else {
                fastDeckSelected := false
                won := SB_ExecuteAutoBattle(cfg, cat, b, autoDeckState)
            }

            if (won) {
                clearedSet[bid] := true
                if (t.method = "fast") {
                    fastWonIds.Push(bid)
                    SB_Log("Completed " . bid . " via fast (pending final RAM sync)")
                } else {
                    AccountMetadata_MarkSoloBattlesCleared(session.get("scriptName"), session.get("accountFileName"), [bid], session.get("loadedAccount"))
                    SB_Log("Cleared " . bid . " via " . t.method)
                }
            } else {
                allOk := false
                currentKind := ""
                SB_Warn("Failed battle " . bid . " via " . t.method)
                if (idx < targets.Length() && !SB_IsInCategoryLobby() && !BTT_Match("StepUp"))
                    BTT_ReturnHomeFromBattle()
            }
        }

        if (won && tasksEnabled) {
            ramTaskInit := SB_SyncRamClearedStatus(clearedSet, 2, ramTryCounts)
            taskState := SB_GetPendingHourglassTasks(b, ramTryCounts, clearedSet)
            if (taskState.pendingCount <= 0 && (IsObject(ramTaskInit) && ramTaskInit.ok)) {
                doneKey := SB_RandomTasksDoneKey(bid)
                if (!clearedSet.HasKey(doneKey)) {
                    clearedSet[doneKey] := true
                    AccountMetadata_MarkSoloBattlesCleared(session.get("scriptName"), session.get("accountFileName"), [doneKey], session.get("loadedAccount"))
                }
                SB_Log("Random Hourglass tasks already complete for " . bid)
            } else if (!IsObject(ramTaskInit) || !ramTaskInit.ok) {
                SB_Warn("Random Hourglass task RAM sync unavailable on " . bid . "; skipping extra task loop for now")
                allOk := false
            } else {
                SB_Log("Farming Random Hourglass tasks for " . bid . " | pending=" . taskState.pendingCount . " remPts=" . taskState.remPoints . " method=" . t.method)
                prevRemPts := taskState.remPoints
                estPtsPerWin := 3
                estRem := taskState.remPoints
                winsSinceRam := 0
                maxExtraWins := Ceil(taskState.remPoints / 3.0) + 4
                extraWins := 0
                consecFails := 0
                while (extraWins < maxExtraWins && consecFails < 2) {
                    if (currentKind = b.kind && BTT_PrepScreenOpen())
                        SB_ClosePrepToLobby(6000)
                    if (currentKind != b.kind || !SB_IsInCategoryLobby()) {
                        if (!SB_EnterCategoryLobby(b.kind)) {
                            currentKind := ""
                            consecFails++
                            continue
                        }
                        currentKind := b.kind
                    }
                    if (!SB_OpenTargetBattle(b)) {
                        currentKind := ""
                        consecFails++
                        continue
                    }
                    if (t.method = "fast") {
                        if (!fastDeckSelected) {
                            if (SB_SelectSandslashDeck()) {
                                fastDeckSelected := true
                                autoDeckState := ""
                            } else {
                                SB_Warn("Random task Fast attempt aborted on " . bid . " because 01 Sandslash Deck selection failed")
                                consecFails++
                                currentKind := ""
                                continue
                            }
                        }
                        exWon := SB_ExecuteFastBattle(cfg, b)
                        if (BTT_PrepScreenOpen())
                            SB_ClosePrepToLobby(6000)
                        currentKind := SB_IsInCategoryLobby() ? b.kind : ""
                    } else {
                        fastDeckSelected := false
                        exWon := SB_ExecuteAutoBattle(cfg, cat, b, autoDeckState)
                    }
                    if (!exWon) {
                        consecFails++
                        SB_Warn("Random task run failed on " . bid . " (" . consecFails . "/2)")
                        if (!SB_IsInCategoryLobby() && !BTT_Match("StepUp"))
                            BTT_ReturnHomeFromBattle()
                        continue
                    }
                    consecFails := 0
                    extraWins++
                    winsSinceRam++
                    estRem -= estPtsPerWin
                    if (extraWins = 1 || estRem <= 0 || Mod(extraWins, 5) = 0) {
                        ramSync := SB_SyncRamClearedStatus(clearedSet, 2, ramTryCounts)
                        if (!IsObject(ramSync) || !ramSync.ok) {
                            SB_Warn("Random Hourglass task RAM sync failed transiently on " . bid . "; continuing")
                            continue
                        }
                        taskState := SB_GetPendingHourglassTasks(b, ramTryCounts, clearedSet)
                        if (taskState.pendingCount <= 0) {
                            doneKey := SB_RandomTasksDoneKey(bid)
                            clearedSet[doneKey] := true
                            AccountMetadata_MarkSoloBattlesCleared(session.get("scriptName"), session.get("accountFileName"), [doneKey], session.get("loadedAccount"))
                            SB_Log("Completed all Random Hourglass tasks for " . bid . " after " . extraWins . " extra win(s)")
                            break
                        }
                        gained := prevRemPts - taskState.remPoints
                        if (gained <= 0) {
                            SB_Warn("Random Hourglass tasks made no RAM progress on " . bid . " (remPts=" . taskState.remPoints . "); stopping extra runs")
                            break
                        }
                        estPtsPerWin := Max(1, gained / winsSinceRam)
                        prevRemPts := taskState.remPoints
                        winsSinceRam := 0
                        estRem := taskState.remPoints
                        maxExtraWins := extraWins + Ceil(taskState.remPoints / estPtsPerWin) + 4
                    }
                }
                if (taskState.pendingCount > 0) {
                    SB_Warn("Random Hourglass tasks still pending on " . bid . " | pending=" . taskState.pendingCount . " remPts=" . taskState.remPoints)
                    allOk := false
                }
            }
        }
    }

    ramFinal := SB_SyncRamClearedStatus(clearedSet, 2, ramTryCounts)
    ramConfirmed := SB_RamClearedMap(ramFinal)
    if (IsObject(ramFinal) && ramFinal.ok) {
        unconfirmedFast := []
        for _, t in targets {
            if (t.method = "fast" && clearedSet.HasKey(t.battle.battleId) && !ramConfirmed.HasKey(t.battle.battleId))
                unconfirmedFast.Push(t)
        }
        if (unconfirmedFast.Length() > 0) {
            SB_Warn("Final RAM check missing " . unconfirmedFast.Length() . " Fast battle(s); running targeted recovery")
            for _, t in unconfirmedFast {
                b := t.battle
                bid := b.battleId
                clearedSet.Delete(bid)
                if (currentKind = b.kind && BTT_PrepScreenOpen())
                    SB_ClosePrepToLobby(6000)
                if (currentKind != b.kind || !SB_IsInCategoryLobby()) {
                    if (!SB_EnterCategoryLobby(b.kind)) {
                        currentKind := ""
                        continue
                    }
                    currentKind := b.kind
                }
                if (!SB_OpenTargetBattle(b)) {
                    currentKind := ""
                    continue
                }
                if (!fastDeckSelected) {
                    if (SB_SelectSandslashDeck()) {
                        fastDeckSelected := true
                        autoDeckState := ""
                    } else {
                        SB_Warn("Targeted Fast recovery aborted on " . bid . " because 01 Sandslash Deck selection failed")
                        currentKind := ""
                        continue
                    }
                }
                recWon := SB_ExecuteFastBattle(cfg, b)
                if (BTT_PrepScreenOpen())
                    SB_ClosePrepToLobby(6000)
                currentKind := SB_IsInCategoryLobby() ? b.kind : ""
                if (recWon)
                    clearedSet[bid] := true
            }
            ramRetry := SB_SyncRamClearedStatus(clearedSet, 2, ramTryCounts)
            if (IsObject(ramRetry) && ramRetry.ok) {
                ramFinal := ramRetry
                ramConfirmed := SB_RamClearedMap(ramFinal)
            }
        }
    }

    SetConfiguredGameSpeed()

    finalOk := allOk
    if (IsObject(ramFinal) && ramFinal.ok) {
        for _, t in targets {
            if (!ramConfirmed.HasKey(t.battle.battleId)) {
                SB_Warn("Final RAM verification: target not cleared: " . t.battle.battleId)
                finalOk := false
            }
        }
    } else {
        if (fastWonIds.Length() > 0)
            AccountMetadata_MarkSoloBattlesCleared(session.get("scriptName"), session.get("accountFileName"), fastWonIds, session.get("loadedAccount"))
        for _, t in targets {
            if (!clearedSet.HasKey(t.battle.battleId)) {
                finalOk := false
                break
            }
        }
    }
    SB_Log("Run finished | ok=" . (finalOk ? 1 : 0))
    return finalOk
}
