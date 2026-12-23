;===============================================================================
; BattleManager.ahk - Battle Manager GUI (Step-Up, Random Battles & Drop Events)
;===============================================================================

BattleMgr_HasDropEvents() {
    global g_bmCat
    if (!IsObject(g_bmCat) || !g_bmCat.ok || !IsObject(g_bmCat.eventGroups))
        return false
    for _, g in g_bmCat.eventGroups {
        if (IsObject(g.battles) && g.battles.Length() > 0)
            return true
    }
    return false
}

BattleMgr_Open(popupX := "", popupY := "", keepCfg := false) {
    global g_bmCfg, g_bmCat, g_bmSelKind, g_bmBattleRows, g_bmDeckChoiceIds
    global g_bmMainHwnd, g_bmCtxRow
    global bm_StatusText, bm_UpdateBtn, bm_EnableStepUp, bm_EnableRandom, bm_EnableEvent
    global bm_CatBtnStepUp, bm_CatBtnRandom, bm_CatBtnEvent
    global bm_RentalDeckDDL, bm_FarmRandomTasks, bm_RandomTasksHint
    global bm_TitleHeader, bm_BadgeText, bm_PeriodText
    global bm_QuickAllAutoBtn, bm_QuickAllFastBtn, bm_QuickResetBtn
    global bm_Diff1DDL, bm_Diff2DDL, bm_Diff3DDL, bm_Diff4DDL
    global bm_BattlesLV, bm_PrereqWarn, bm_TotalSummary, bm_SaveBtn
    global g_bmBattlesLVHwnd, g_bmRewardsChipHwnd
    global g_bmDiff1Hwnd, g_bmDiff2Hwnd, g_bmDiff3Hwnd, g_bmDiff4Hwnd, g_bmDeckDDLHwnd

    if (!keepCfg || !IsObject(g_bmCfg)) {
        g_bmCfg := BattleConfig_Load()
        g_bmCfg.requireBT := 1
    }
    g_bmCat := BattleCatalog_Load(true)
    hasEvents := BattleMgr_HasDropEvents()
    if (g_bmSelKind = "" || (!hasEvents && g_bmSelKind = "event"))
        g_bmSelKind := "stepup"
    g_bmBattleRows := []
    g_bmDeckChoiceIds := []
    g_bmCtxRow := 0

    Gui, BattleMgr:Destroy
    Gui, BattleMgr:New, +ToolWindow -MaximizeBox -MinimizeBox +LastFound +Hwndg_bmMainHwnd, Battle Manager
    Gui, BattleMgr:Color, 0B0C0E, 15171B
    Gui, BattleMgr:Font, s9 Norm cWhite, Segoe UI

    ; === Left Column (x16, w356): Catalog, Categories & Deck ===
    Ui_AddSectionHeader("BattleMgr", 16, 14, 356, "GAME BATTLE CATALOG", "7AA2F7")
    Gui, BattleMgr:Font, s8 Norm c9AA0A6, Segoe UI
    Gui, BattleMgr:Add, Text, x16 y32 w356 +0x80 vbm_StatusText, Checking catalog...
    Gui, BattleMgr:Font, s9 Bold cWhite, Segoe UI
    Gui, BattleMgr:Add, Button, x16 y52 w356 h26 gBattleMgr_UpdateCatalog vbm_UpdateBtn BackgroundTrans, Update from Game

    Ui_AddSectionHeader("BattleMgr", 16, 92, 356, "CATEGORIES", "7AA2F7")
    Gui, BattleMgr:Font, s8 Norm c9AA0A6, Segoe UI
    Gui, BattleMgr:Add, Text, x16 y109 w356 +0x80 c9AA0A6, Click a category to configure its battles
    Gui, BattleMgr:Font, s9 Norm cWhite, Segoe UI

    Gui, BattleMgr:Add, Checkbox, % (g_bmCfg.enableStepUp ? "Checked " : "") . "x16 y134 w20 h18 gBattleMgr_OnCatToggle vbm_EnableStepUp"
    Gui, BattleMgr:Add, Button, x40 y128 w332 h30 Left gBattleMgr_SelectStepUp vbm_CatBtnStepUp BackgroundTrans, Step-Up Battles

    Gui, BattleMgr:Add, Checkbox, % (g_bmCfg.enableRandom ? "Checked " : "") . "x16 y170 w20 h18 gBattleMgr_OnCatToggle vbm_EnableRandom"
    Gui, BattleMgr:Add, Button, x40 y164 w332 h30 Left gBattleMgr_SelectRandom vbm_CatBtnRandom BackgroundTrans, Random Battles

    if (hasEvents) {
        Gui, BattleMgr:Add, Checkbox, x16 y206 w20 h18 Disabled gBattleMgr_OnCatToggle vbm_EnableEvent
        Gui, BattleMgr:Add, Button, x40 y200 w332 h30 Left gBattleMgr_SelectEvent vbm_CatBtnEvent BackgroundTrans, Drop Events (Preview)
        nextY := 246
    } else {
        nextY := 210
    }

    Ui_AddSectionHeader("BattleMgr", 16, nextY, 356, "AUTO-BATTLE DECK", "4ADE80")
    Gui, BattleMgr:Font, s9 Norm cWhite, Segoe UI
    ddlY := nextY + 18
    Gui, BattleMgr:Add, DropDownList, x16 y%ddlY% w356 AltSubmit +Hwndg_bmDeckDDLHwnd gBattleMgr_OnDeckChanged vbm_RentalDeckDDL Background15171B cWhite, Recommended (Auto)

    extraY := ddlY + 38
    Ui_AddSectionHeader("BattleMgr", 16, extraY, 356, "EXTRA REWARDS", "E5C07B")
    chkY := extraY + 20
    hintY := extraY + 40
    Gui, BattleMgr:Font, s9 Norm cWhite, Segoe UI
    Gui, BattleMgr:Add, Checkbox, % (g_bmCfg.farmRandomTasks ? "Checked " : "") . "x16 y" . chkY . " w356 h18 gBattleMgr_OnRandomTasksToggle vbm_FarmRandomTasks", Farm Random Battle Hourglass tasks
    Gui, BattleMgr:Font, s8 Norm c9AA0A6, Segoe UI
    Gui, BattleMgr:Add, Text, x34 y%hintY% w338 +0x80 c9AA0A6 vbm_RandomTasksHint, Repeats enabled Random tiers until +HG point tasks complete
    Gui, BattleMgr:Font, s9 Norm cWhite, Segoe UI

    ; === Vertical Divider ===
    Gui, BattleMgr:Add, Progress, x384 y16 w1 h490 Background22262E c22262E, 100

    ; === Right Column (x396, w568): Header, Rewards, Tier Strategy, Battles ===
    Gui, BattleMgr:Font, s12 Bold cWhite, Segoe UI
    Gui, BattleMgr:Add, Text, x396 y14 w450 +0x4080 vbm_TitleHeader, Solo Battles
    Gui, BattleMgr:Font, s8 Bold c6CC644, Segoe UI
    Gui, BattleMgr:Add, Text, x850 y18 w114 Right +0x80 vbm_BadgeText,
    Gui, BattleMgr:Font, s8 Norm cB8C4D0, Segoe UI
    Gui, BattleMgr:Add, Text, x396 y38 w568 +0x80 vbm_PeriodText,
    Gui, BattleMgr:Font, s9 Norm cWhite, Segoe UI

    Ui_AddSectionHeader("BattleMgr", 396, 60, 568, "FIRST-CLEAR REWARDS (SELECTED CATEGORY)", "E5C07B")
    g_bmRewardsChipHwnd := Ui_CreateDynamicChipCloud("BattleMgr", 396, 78, 568, 42, "0B0C0E", 8)

    Ui_AddSectionHeader("BattleMgr", 396, 128, 344, "MODE BY DIFFICULTY", "7AA2F7")
    Gui, BattleMgr:Font, s8 Norm cWhite, Segoe UI
    Gui, BattleMgr:Add, Button, x746 y124 w68 h20 gBattleMgr_QuickAllAuto vbm_QuickAllAutoBtn BackgroundTrans, All Auto
    Gui, BattleMgr:Add, Button, x818 y124 w68 h20 gBattleMgr_QuickAllFast vbm_QuickAllFastBtn BackgroundTrans, All Fast
    Gui, BattleMgr:Add, Button, x890 y124 w74 h20 gBattleMgr_QuickResetCat vbm_QuickResetBtn BackgroundTrans, Reset
    ddlW := 134, gapX := 10
    d1X := 396
    d2X := d1X + ddlW + gapX
    d3X := d2X + ddlW + gapX
    d4X := d3X + ddlW + gapX
    Gui, BattleMgr:Font, s8 Norm c9AA0A6, Segoe UI
    Gui, BattleMgr:Add, Text, x%d1X% y148 w%ddlW% c9AA0A6, Beginner
    Gui, BattleMgr:Add, Text, x%d2X% y148 w%ddlW% c9AA0A6, Intermediate
    Gui, BattleMgr:Add, Text, x%d3X% y148 w%ddlW% c9AA0A6, Advanced
    Gui, BattleMgr:Add, Text, x%d4X% y148 w%ddlW% c9AA0A6, Expert
    Gui, BattleMgr:Font, s9 Norm cWhite, Segoe UI
    Gui, BattleMgr:Add, DropDownList, x%d1X% y164 w%ddlW% AltSubmit +Hwndg_bmDiff1Hwnd gBattleMgr_OnTierChanged vbm_Diff1DDL Background15171B cWhite, Auto|Fast|Skip
    Gui, BattleMgr:Add, DropDownList, x%d2X% y164 w%ddlW% AltSubmit +Hwndg_bmDiff2Hwnd gBattleMgr_OnTierChanged vbm_Diff2DDL Background15171B cWhite, Auto|Fast|Skip
    Gui, BattleMgr:Add, DropDownList, x%d3X% y164 w%ddlW% AltSubmit +Hwndg_bmDiff3Hwnd gBattleMgr_OnTierChanged vbm_Diff3DDL Background15171B cWhite, Auto|Fast|Skip
    Gui, BattleMgr:Add, DropDownList, x%d4X% y164 w%ddlW% AltSubmit +Hwndg_bmDiff4Hwnd gBattleMgr_OnTierChanged vbm_Diff4DDL Background15171B cWhite, Auto|Fast|Skip
    Gui, BattleMgr:Font, s8 Norm c9AA0A6, Segoe UI
    Gui, BattleMgr:Add, Text, x396 y192 w568 +0x80 c9AA0A6, Auto: plays battle with rental deck   |   Fast: instant clear (Sandslash deck)

    Ui_AddSectionHeader("BattleMgr", 396, 212, 568, "BATTLES", "7AA2F7")
    Gui, BattleMgr:Font, s8 Norm c9AA0A6, Segoe UI
    Gui, BattleMgr:Add, Text, x396 y229 w568 +0x80, Tip: double-click any battle to cycle Auto / Fast / Skip, or right-click for menu
    Gui, BattleMgr:Font, s9 Norm cWhite, Segoe UI
    Gui, BattleMgr:Add, ListView, x396 y247 w568 h238 -Multi +AltSubmit -LV0x10 +0x8 +NoSortHdr -E0x200 +Border Background15171B cE8E8E8 +Hwndg_bmBattlesLVHwnd gBattleMgr_OnBattlesLV vbm_BattlesLV, #|Diff|Battle / Opponent|First-Clear Rewards|Mode

    Gui, BattleMgr:Font, s8 Norm cE5C07B, Segoe UI
    Gui, BattleMgr:Add, Text, x396 y492 w568 +0x80 vbm_PrereqWarn,
    Gui, BattleMgr:Font, s9 Norm cWhite, Segoe UI

    ; === Bottom Action Bar ===
    Gui, BattleMgr:Add, Progress, x16 y516 w948 h1 Background22262E c22262E, 100
    Gui, BattleMgr:Font, s9 Bold c6CC644, Segoe UI
    Gui, BattleMgr:Add, Text, x16 y531 w718 +0x80 vbm_TotalSummary,
    Gui, BattleMgr:Font, s9 Bold cWhite, Segoe UI
    Gui, BattleMgr:Add, Button, x744 y526 w126 h28 Default gBattleMgr_Save vbm_SaveBtn BackgroundTrans, Save
    Gui, BattleMgr:Font, s9 Norm cWhite, Segoe UI
    Gui, BattleMgr:Add, Button, x878 y526 w86 h28 gBattleMgrGuiClose BackgroundTrans, Close

    BattleMgr_InitComboHeights()
    BattleMgr_RefreshAll()

    if (IsFunc("Ui_ApplyDarkTheme"))
        Ui_ApplyDarkTheme("BattleMgr")
    if (IsFunc("Ui_SetButtonAccent"))
        Ui_SetButtonAccent("BattleMgr", "bm_UpdateBtn", 0x20509B, 0x2A63BC, 0x193E7A, 0x4680D9, 0x669BEB)
    BattleMgr_RefreshCategoryButtons()

    if (popupX != "" && popupY != "")
        Gui, BattleMgr:Show, x%popupX% y%popupY% w980 h566
    else
        Gui, BattleMgr:Show, w980 h566

    BattleMgr_FitBattlesCols()
    if (IsFunc("Ui_LockListViewHeader"))
        Ui_LockListViewHeader(g_bmBattlesLVHwnd)
}

BattleMgr_InitComboHeights() {
    global g_bmDeckDDLHwnd, g_bmDiff1Hwnd, g_bmDiff2Hwnd, g_bmDiff3Hwnd, g_bmDiff4Hwnd
    dpiScale := A_ScreenDPI / 96.0
    for _, h in [g_bmDeckDDLHwnd, g_bmDiff1Hwnd, g_bmDiff2Hwnd, g_bmDiff3Hwnd, g_bmDiff4Hwnd] {
        if (!h)
            continue
        DllCall("SendMessage", "Ptr", h, "UInt", 0x0153, "Ptr", -1, "Ptr", Round(18 * dpiScale), "Ptr")
        DllCall("SendMessage", "Ptr", h, "UInt", 0x0153, "Ptr", 0, "Ptr", Round(22 * dpiScale), "Ptr")
    }
    if (g_bmDeckDDLHwnd)
        DllCall("SendMessage", "Ptr", g_bmDeckDDLHwnd, "UInt", 0x0160, "Ptr", Round(356 * dpiScale), "Ptr", 0, "Ptr")
}

BattleMgr_FitBattlesCols() {
    global g_bmBattlesLVHwnd
    if (IsFunc("Ui_FitListViewCols"))
        Ui_FitListViewCols(g_bmBattlesLVHwnd, [30, 82, 0, 176, 84], 3)
}

BattleMgr_FormatInt(n) {
    val := Round(n + 0)
    return RegExReplace(val, "\G\d+?(?=(\d{3})+(?:\D|$))", "$0,")
}

BattleMgr_RefreshAll() {
    BattleMgr_RefreshCatalogStatus()
    BattleMgr_PopulateDeckDropdown()
    BattleMgr_RefreshCategoryButtons()
    BattleMgr_RefreshCategoryDetail()
    BattleMgr_RefreshGlobalSummary()
}

BattleMgr_RefreshCatalogStatus() {
    global g_bmCat, g_bmCfg

    GuiControl, % "BattleMgr:Enable" . (IsObject(g_bmCfg) && g_bmCfg.enableRandom ? 1 : 0), bm_FarmRandomTasks

    if (!IsObject(g_bmCat) || !g_bmCat.ok) {
        GuiControl, BattleMgr:+cE5C07B, bm_StatusText
        GuiControl, BattleMgr:, bm_StatusText, Catalog not found - click Update from Game
        return
    }
    stepCnt := 0
    for _, g in g_bmCat.stepUpGroups
        stepCnt += IsObject(g.battles) ? g.battles.Length() : 0
    randCnt := 0
    for _, g in g_bmCat.randomGroups
        randCnt += IsObject(g.battles) ? g.battles.Length() : 0
    evCnt := 0
    for _, g in g_bmCat.eventGroups
        evCnt += IsObject(g.battles) ? g.battles.Length() : 0
    rdCnt := IsObject(g_bmCat.rentalDecks) ? g_bmCat.rentalDecks.Length() : 0

    ts := (g_bmCat.extractedAt != "") ? BattleCatalog_FormatDateTimeEU(g_bmCat.extractedAt) : "Unknown"
    fresh := BattleCatalog_GetFreshness(g_bmCat)
    if (fresh.allExpired) {
        expDate := BattleCatalog_FormatDateEU(fresh.latestExpiryDate)
        expMsg := (expDate != "") ? ("Catalog expired (" . expDate . ") - click Update from Game") : "Catalog expired - click Update from Game"
        GuiControl, BattleMgr:+cE5C07B, bm_StatusText
        GuiControl, BattleMgr:, bm_StatusText, %expMsg%
        return
    }
    statusStr := ts . " | " . stepCnt . " Step-Up, " . randCnt . " Random"
    if (evCnt > 0)
        statusStr .= ", " . evCnt . " Event"
    statusStr .= ", " . rdCnt . " Rental"
    needsWarn := false
    if (fresh.expiredGroups > 0) {
        statusStr .= " (" . fresh.expiredGroups . " expired)"
        needsWarn := true
    }
    if (BattleCatalog_NeedsUpgrade(g_bmCat)) {
        statusStr .= " (v" . (g_bmCat.version + 0) . " - update for HG tasks)"
        needsWarn := true
    }
    GuiControl, % "BattleMgr:+c" . (needsWarn ? "E5C07B" : "9AA0A6"), bm_StatusText
    GuiControl, BattleMgr:, bm_StatusText, %statusStr%
}

BattleMgr_PopulateDeckDropdown() {
    global g_bmCfg, g_bmCat, g_bmDeckChoiceIds

    g_bmDeckChoiceIds := []
    listStr := "Recommended (Auto)"
    g_bmDeckChoiceIds.Push("__recommended__")
    selIdx := 1

    foundSpecific := false
    if (IsObject(g_bmCat) && g_bmCat.ok && IsObject(g_bmCat.rentalDecks)) {
        for _, d in g_bmCat.rentalDecks {
            title := BattleCatalog_GetLocalizedTitle(d.titles, d.rentalDeckId)
            label := "Rental: " . title . " [" . d.expansionId . "]"
            listStr .= "|" . label
            g_bmDeckChoiceIds.Push(d.rentalDeckId)
            if (g_bmCfg.rentalDeckMode = "specific" && g_bmCfg.rentalDeckId = d.rentalDeckId) {
                selIdx := g_bmDeckChoiceIds.Length()
                foundSpecific := true
            }
        }
    }

    listStr .= "|Keep Current Deck"
    g_bmDeckChoiceIds.Push("__current__")
    if (g_bmCfg.rentalDeckMode = "current") {
        selIdx := g_bmDeckChoiceIds.Length()
    } else if (g_bmCfg.rentalDeckMode = "specific" && !foundSpecific) {
        g_bmCfg.rentalDeckMode := "recommended"
        g_bmCfg.rentalDeckId := ""
    }

    GuiControl, BattleMgr:, bm_RentalDeckDDL, |%listStr%
    GuiControl, BattleMgr:Choose, bm_RentalDeckDDL, %selIdx%
}

BattleMgr_FindPrimaryGroupForKind(kind) {
    global g_bmCat
    if (!IsObject(g_bmCat) || !g_bmCat.ok)
        return ""
    groups := ""
    if (kind = "stepup")
        groups := g_bmCat.stepUpGroups
    else if (kind = "random")
        groups := g_bmCat.randomGroups
    else if (kind = "event")
        groups := g_bmCat.eventGroups
    if (!IsObject(groups) || groups.Length() = 0)
        return ""
    nowUtc := BattleCatalog_GetUtcTimestampCompact()
    if (kind = "event") {
        for _, g in groups {
            if (!BattleCatalog_IsGroupExpired(g, nowUtc) && IsObject(g.campaign) && g.campaign.active)
                return g
        }
    }
    for _, g in groups {
        if (!BattleCatalog_IsGroupExpired(g, nowUtc) && IsObject(g.battles) && g.battles.Length() > 0)
            return g
    }
    for _, g in groups {
        if (!BattleCatalog_IsGroupExpired(g, nowUtc))
            return g
    }
    for _, g in groups {
        if (IsObject(g.battles) && g.battles.Length() > 0)
            return g
    }
    return groups[1]
}

BattleMgr_KindLabel(kind) {
    if (kind = "stepup")
        return "Step-Up Battles"
    if (kind = "random")
        return "Random Battles"
    if (kind = "event")
        return "Drop Events"
    return kind
}

BattleMgr_CatCtrlVar(kind) {
    if (kind = "stepup")
        return "bm_CatBtnStepUp"
    if (kind = "random")
        return "bm_CatBtnRandom"
    if (kind = "event")
        return "bm_CatBtnEvent"
    return ""
}

BattleMgr_RefreshCategoryButtons() {
    global g_bmCat, g_bmCfg, g_bmSelKind

    kinds := BattleMgr_HasDropEvents() ? ["stepup", "random", "event"] : ["stepup", "random"]
    for _, kind in kinds {
        ctrlVar := BattleMgr_CatCtrlVar(kind)
        if (ctrlVar = "")
            continue
        grp := BattleMgr_FindPrimaryGroupForKind(kind)
        cnt := (IsObject(grp) && IsObject(grp.battles)) ? grp.battles.Length() : 0
        endsStr := ""
        if (IsObject(grp) && StrLen(Trim(grp.expiryDate)) >= 8)
            endsStr := SubStr(Trim(grp.expiryDate), 7, 2) . "/" . SubStr(Trim(grp.expiryDate), 5, 2)
        enabled := BattleConfig_CategoryEnabled(g_bmCfg, kind)
        expired := (IsObject(grp) && BattleCatalog_IsGroupExpired(grp))
        catSum := BattleConfig_ComputeRewardSummary(g_bmCfg, g_bmCat, kind)

        statusTag := expired ? "Expired" : (kind = "event" ? "Preview" : (enabled ? (catSum.enabledCount . "/" . cnt) : "Off"))
        btnTxt := " " . BattleMgr_KindLabel(kind) . "  |  " . statusTag
        if (endsStr != "")
            btnTxt .= "  |  Ends " . endsStr
        if (kind = g_bmSelKind)
            btnTxt .= "   >"

        GuiControl, BattleMgr:, %ctrlVar%, %btnTxt%
        if (kind = g_bmSelKind) {
            if (IsFunc("Ui_SetButtonAccent"))
                Ui_SetButtonAccent("BattleMgr", ctrlVar, 0x1D3B6E, 0x254A8A, 0x162E57, 0x4680D9, 0x669BEB)
        } else {
            if (IsFunc("Ui_ClearButtonAccent"))
                Ui_ClearButtonAccent("BattleMgr", ctrlVar)
        }
    }
}

BattleMgr_MethodIdxFromStr(m) {
    nm := BattleConfig_NormalizeMethod(m, "skip")
    if (nm = "auto")
        return 1
    if (nm = "fast")
        return 2
    return 3
}

BattleMgr_MethodStrFromIdx(idx) {
    if ((idx + 0) = 1)
        return "auto"
    if ((idx + 0) = 2)
        return "fast"
    return "skip"
}

BattleMgr_FormatMethodDisplay(method, isOvr := false, catEnabled := true) {
    if (!catEnabled)
        return "(Cat Off)"
    if (method = "auto")
        lbl := "Auto"
    else if (method = "fast")
        lbl := "Fast"
    else
        lbl := "Skip"
    return isOvr ? (lbl . " *") : lbl
}

BattleMgr_FormatRewardListShort(rewards) {
    if (!IsObject(rewards) || rewards.Length() = 0)
        return "-"
    parts := []
    for _, rw in rewards {
        if (rw.HasKey("scheduleActive") && !rw.scheduleActive)
            continue
        lbl := Trim(rw.label)
        if (lbl = "")
            continue
        if (InStr(lbl, "Promo Item (") = 1)
            lbl := "Promo x" . (rw.amount + 0)
        parts.Push(lbl)
    }
    if (parts.Length() = 0)
        return "-"
    out := ""
    for i, p in parts
        out .= (i > 1 ? ", " : "") . p
    return out
}

BattleMgr_FormatBattleName(b) {
    if (!IsObject(b))
        return ""
    title := Trim(BattleCatalog_GetLocalizedTitle(b.titles, b.battleId))
    diffLbl := Trim(b.difficultyLabel)
    if (diffLbl != "" && title != "" && !InStr(title, diffLbl))
        return diffLbl . " - " . title
    return (title != "") ? title : b.battleId
}

BattleMgr_RefreshCategoryDetail() {
    global g_bmCfg, g_bmCat, g_bmSelKind, g_bmBattleRows, g_bmBattlesLVHwnd

    kind := g_bmSelKind
    grp := BattleMgr_FindPrimaryGroupForKind(kind)
    catEnabled := BattleConfig_CategoryEnabled(g_bmCfg, kind)

    titleTxt := BattleMgr_KindLabel(kind)
    periodTxt := "No active events in catalog"
    catExpired := (IsObject(grp) && BattleCatalog_IsGroupExpired(grp))
    badgeTxt := catExpired ? "EXPIRED" : (kind = "event" ? "PREVIEW ONLY" : (catEnabled ? "ENABLED" : "DISABLED"))
    badgeCol := catExpired ? "E5C07B" : (kind = "event" ? "E5C07B" : (catEnabled ? "6CC644" : "9AA0A6"))

    if (IsObject(grp)) {
        grpTitle := BattleCatalog_GetLocalizedTitle(grp.titles, "")
        if (grpTitle != "" && grpTitle != grp.expansionId)
            titleTxt := grpTitle
        else if (grp.expansionId != "")
            titleTxt := BattleMgr_KindLabel(kind) . " (" . grp.expansionId . ")"

        oStr := BattleCatalog_FormatDateEU(SubStr(grp.openAt, 1, 8))
        cStr := BattleCatalog_FormatDateEU(grp.expiryDate)
        if (oStr != "" && cStr != "")
            periodTxt := "Schedule: " . oStr . " - " . cStr . " (UTC)"
        if (IsObject(grp.campaign)) {
            co := BattleCatalog_FormatDateEU(SubStr(grp.campaign.openAt, 1, 8))
            cc := BattleCatalog_FormatDateEU(SubStr(grp.campaign.closeAt, 1, 8))
            if (co != "" && cc != "")
                periodTxt .= "  |  Drop Campaign: " . co . " - " . cc . (grp.campaign.active ? " (Active)" : " (Upcoming)")
        }
    }

    GuiControl, BattleMgr:, bm_TitleHeader, %titleTxt%
    GuiControl, BattleMgr:+c%badgeCol%, bm_BadgeText
    GuiControl, BattleMgr:, bm_BadgeText, %badgeTxt%
    GuiControl, BattleMgr:, bm_PeriodText, %periodTxt%

    prefix := BattleConfig_KindPrefix(kind)
    GuiControl, BattleMgr:Choose, bm_Diff1DDL, % BattleMgr_MethodIdxFromStr(g_bmCfg.strategy[prefix . "_1"])
    GuiControl, BattleMgr:Choose, bm_Diff2DDL, % BattleMgr_MethodIdxFromStr(g_bmCfg.strategy[prefix . "_2"])
    GuiControl, BattleMgr:Choose, bm_Diff3DDL, % BattleMgr_MethodIdxFromStr(g_bmCfg.strategy[prefix . "_3"])
    GuiControl, BattleMgr:Choose, bm_Diff4DDL, % BattleMgr_MethodIdxFromStr(g_bmCfg.strategy[prefix . "_4"])

    Gui, BattleMgr:Default
    Gui, BattleMgr:ListView, bm_BattlesLV
    prevSel := LV_GetNext(0, "F")
    LV_Delete()
    g_bmBattleRows := []

    rowColors := {}
    blockedMap := BattleConfig_GetBlockedMap(g_bmCfg, g_bmCat)
    if (IsObject(grp) && IsObject(grp.battles)) {
        for idx, b in grp.battles {
            defM := BattleConfig_DefaultMethodForBattle(g_bmCfg, b)
            isOvr := (IsObject(g_bmCfg.overrides) && g_bmCfg.overrides.HasKey(b.battleId) && g_bmCfg.overrides[b.battleId] != "inherit" && g_bmCfg.overrides[b.battleId] != "")
            effM := isOvr ? g_bmCfg.overrides[b.battleId] : defM
            isBlocked := (catEnabled && effM != "skip" && blockedMap.HasKey(b.battleId))
            modeText := isBlocked ? "Blocked" : BattleMgr_FormatMethodDisplay(effM, isOvr, catEnabled)
            bTitle := BattleCatalog_GetLocalizedTitle(b.titles, b.battleId)
            rwShort := BattleMgr_FormatRewardListShort(b.clearRewards)
            if (BattleConfig_RandomTasksEnabled(g_bmCfg, b)) {
                thg := BattleConfig_BattleHourglassTaskSum(b)
                if (thg > 0)
                    rwShort := (rwShort = "-" ? "" : rwShort . " ") . "(+" . thg . " HG tasks)"
            }
            diffLbl := (b.difficultyLabel != "") ? b.difficultyLabel : ("T" . b.difficulty)

            rowIdx := LV_Add("", idx, diffLbl, bTitle, rwShort, modeText)
            g_bmBattleRows.Push(b.battleId)

            ; Ui_HandleListViewCustomDraw uses 0-based subItem indices and BGR (0xBBGGRR) colors
            modeCol := 0xA6A09A
            if (!catEnabled)
                modeCol := 0x80726B
            else if (isBlocked)
                modeCol := 0x55B3F0
            else if (effM = "auto")
                modeCol := 0x44C66C
            else if (effM = "fast")
                modeCol := 0xE5C256
            else
                modeCol := 0x8E827A
            rowColors[rowIdx] := {0: 0xA6A09A, 1: 0xD0D0D0, 2: (isBlocked ? 0x8A8F99 : 0xE8E8E8), 3: (isBlocked ? 0x7A7E86 : 0x7BC0E5), 4: modeCol}
        }
        if (prevSel >= 1 && prevSel <= grp.battles.Length())
            LV_Modify(prevSel, "Select Focus Vis")
    }
    if (IsFunc("Ui_SetListViewCellColors"))
        Ui_SetListViewCellColors(g_bmBattlesLVHwnd, rowColors)
    BattleMgr_FitBattlesCols()
    BattleMgr_RefreshCategoryRewards()
}

BattleMgr_RefreshCategoryRewards() {
    global g_bmCfg, g_bmCat, g_bmSelKind, g_bmRewardsChipHwnd

    if (!g_bmRewardsChipHwnd)
        return

    catEnabled := BattleConfig_CategoryEnabled(g_bmCfg, g_bmSelKind)
    catSum := BattleConfig_ComputeRewardSummary(g_bmCfg, g_bmCat, g_bmSelKind)

    chips := []
    if (catSum.packHg > 0) {
        phgText := "Pack Hourglass x" . BattleMgr_FormatInt(catSum.packHg)
        if (catSum.taskPackHg > 0)
            phgText .= " (+" . BattleMgr_FormatInt(catSum.taskPackHg) . " tasks)"
        chips.Push({text: phgText, bg: 0x16263A, border: 0x2F5B8C, fg: 0x9CDCFE})
    }
    if (catSum.wonderHg > 0)
        chips.Push({text: "Wonder Hourglass x" . BattleMgr_FormatInt(catSum.wonderHg), bg: 0x1E2538, border: 0x42527A, fg: 0xC5D4F7})
    if (catSum.shinedust > 0)
        chips.Push({text: "Shinedust x" . BattleMgr_FormatInt(catSum.shinedust), bg: 0x241B30, border: 0x5A3F7A, fg: 0xE0B8FF})
    if (catSum.promoCount > 0)
        chips.Push({text: "Promo Cards x" . BattleMgr_FormatInt(catSum.promoCount), bg: 0x162B22, border: 0x2D6A4F, fg: 0x6CC644})
    if (catSum.shopTickets > 0)
        chips.Push({text: "Shop Ticket x" . BattleMgr_FormatInt(catSum.shopTickets), bg: 0x2B2416, border: 0x6E5625, fg: 0xE5C07B})
    if (catSum.exp > 0)
        chips.Push({text: "EXP x" . BattleMgr_FormatInt(catSum.exp), bg: 0x1B1F27, border: 0x353D4B, fg: 0xB8C4D0})

    if (chips.Length() = 0) {
        emptyLbl := catEnabled ? "No enabled battles" : "Category disabled"
        chips.Push({text: emptyLbl, bg: 0x1B1F27, border: 0x353D4B, fg: 0x9AA0A6})
    }
    Ui_UpdateChipCloud(g_bmRewardsChipHwnd, 568, chips, "0B0C0E", 8, 8, 20, 6, 5)
}

BattleMgr_RefreshGlobalSummary() {
    global g_bmCfg, g_bmCat, g_bmSelKind

    sum := BattleConfig_ComputeRewardSummary(g_bmCfg, g_bmCat)

    missing := BattleConfig_FindMissingPrereqs(g_bmCfg, g_bmCat)
    if (missing.Length() > 0) {
        first := missing[1]
        missName := BattleMgr_FormatBattleName(first.missing)
        if (missing.Length() = 1)
            warnStr := "Blocked: " . BattleMgr_FormatBattleName(first.battle) . " requires " . missName . " (skipped)."
        else
            warnStr := "Blocked: " . missing.Length() . " battles require " . missName . " (currently skipped)."
        GuiControl, BattleMgr:, bm_PrereqWarn, %warnStr%
    } else {
        tipStr := ""
        if (g_bmSelKind = "event") {
            tipStr := "Drop Events are shown for catalog preview; runtime automation is not enabled yet."
        } else if (g_bmCfg.farmRandomTasks && g_bmCfg.enableRandom && IsObject(g_bmCat) && g_bmCat.ok) {
            for _, rb in g_bmCat.allBattles {
                if (rb.kind = "random" && BattleConfig_RandomTasksEnabled(g_bmCfg, rb) && BattleConfig_EffectiveMethod(g_bmCfg, rb) = "auto") {
                    tipStr := "Tip: Fast mode recommended for Random Battle Hourglass tasks."
                    break
                }
            }
        }
        GuiControl, BattleMgr:, bm_PrereqWarn, %tipStr%
    }

    if (sum.enabledCount > 0) {
        rwParts := []
        if (sum.packHg > 0)
            rwParts.Push(BattleMgr_FormatInt(sum.packHg) . " Pack HG")
        if (sum.wonderHg > 0)
            rwParts.Push(BattleMgr_FormatInt(sum.wonderHg) . " Wonder HG")
        if (sum.shinedust > 0)
            rwParts.Push(BattleMgr_FormatInt(sum.shinedust) . " Dust")
        if (sum.promoCount > 0)
            rwParts.Push(BattleMgr_FormatInt(sum.promoCount) . " Promo")
        if (sum.shopTickets > 0)
            rwParts.Push(BattleMgr_FormatInt(sum.shopTickets) . " Tickets")

        rwStr := ""
        for i, part in rwParts
            rwStr .= (i > 1 ? ", " : "") . part

        bWord := (sum.enabledCount = 1) ? "battle" : "battles"
        sumTxt := "Active plan: " . sum.enabledCount . " " . bWord . " (" . sum.autoCount . "A / " . sum.fastCount . "F)"
        if (rwStr != "")
            sumTxt .= "  |  " . rwStr
        if (sum.blockedCount > 0)
            sumTxt .= "  |  " . sum.blockedCount . " blocked"
        GuiControl, BattleMgr:+c6CC644, bm_TotalSummary
    } else {
        sumTxt := "Active plan: 0 battles selected"
        if (sum.blockedCount > 0)
            sumTxt .= "  |  " . sum.blockedCount . " blocked"
        GuiControl, BattleMgr:+c9AA0A6, bm_TotalSummary
    }
    GuiControl, BattleMgr:, bm_TotalSummary, %sumTxt%
}

BattleMgr_SelectCategory(kind) {
    global g_bmSelKind
    if (kind = "" || kind = g_bmSelKind)
        return
    g_bmSelKind := kind
    BattleMgr_RefreshCategoryButtons()
    BattleMgr_RefreshCategoryDetail()
    BattleMgr_RefreshGlobalSummary()
}

BattleMgr_SelectStepUp:
    BattleMgr_SelectCategory("stepup")
return

BattleMgr_SelectRandom:
    BattleMgr_SelectCategory("random")
return

BattleMgr_SelectEvent:
    BattleMgr_SelectCategory("event")
return

BattleMgr_OnCatToggle:
    Gui, BattleMgr:Submit, NoHide
    g_bmCfg.enableStepUp := bm_EnableStepUp ? 1 : 0
    g_bmCfg.enableRandom := bm_EnableRandom ? 1 : 0
    g_bmCfg.enableEvent := 0
    GuiControl, % "BattleMgr:Enable" . (g_bmCfg.enableRandom ? 1 : 0), bm_FarmRandomTasks
    BattleMgr_RefreshCategoryButtons()
    BattleMgr_RefreshCategoryDetail()
    BattleMgr_RefreshGlobalSummary()
return

BattleMgr_OnRandomTasksToggle:
    Gui, BattleMgr:Submit, NoHide
    g_bmCfg.farmRandomTasks := bm_FarmRandomTasks ? 1 : 0
    BattleMgr_RefreshCategoryButtons()
    BattleMgr_RefreshCategoryDetail()
    BattleMgr_RefreshGlobalSummary()
return

BattleMgr_OnDeckChanged:
    Gui, BattleMgr:Submit, NoHide
    idx := bm_RentalDeckDDL + 0
    if (idx >= 1 && idx <= g_bmDeckChoiceIds.Length()) {
        choice := g_bmDeckChoiceIds[idx]
        if (choice = "__recommended__") {
            g_bmCfg.rentalDeckMode := "recommended"
            g_bmCfg.rentalDeckId := ""
        } else if (choice = "__current__") {
            g_bmCfg.rentalDeckMode := "current"
            g_bmCfg.rentalDeckId := ""
        } else {
            g_bmCfg.rentalDeckMode := "specific"
            g_bmCfg.rentalDeckId := choice
        }
    }
return

BattleMgr_QuickSetCategoryMode(modeVal, isDefaultReset := false) {
    global g_bmCfg, g_bmSelKind
    prefix := BattleConfig_KindPrefix(g_bmSelKind)
    if (isDefaultReset) {
        g_bmCfg.strategy[prefix . "_1"] := "auto"
        g_bmCfg.strategy[prefix . "_2"] := "auto"
        g_bmCfg.strategy[prefix . "_3"] := "fast"
        g_bmCfg.strategy[prefix . "_4"] := "fast"
    } else {
        normMode := BattleConfig_NormalizeMethod(modeVal, "auto")
        g_bmCfg.strategy[prefix . "_1"] := normMode
        g_bmCfg.strategy[prefix . "_2"] := normMode
        g_bmCfg.strategy[prefix . "_3"] := normMode
        g_bmCfg.strategy[prefix . "_4"] := normMode
    }
    grp := BattleMgr_FindPrimaryGroupForKind(g_bmSelKind)
    if (IsObject(grp) && IsObject(grp.battles)) {
        for _, b in grp.battles {
            if (g_bmCfg.overrides.HasKey(b.battleId))
                g_bmCfg.overrides.Delete(b.battleId)
        }
    }
    BattleMgr_RefreshCategoryButtons()
    BattleMgr_RefreshCategoryDetail()
    BattleMgr_RefreshGlobalSummary()
}

BattleMgr_QuickAllAuto:
    BattleMgr_QuickSetCategoryMode("auto", false)
return

BattleMgr_QuickAllFast:
    BattleMgr_QuickSetCategoryMode("fast", false)
return

BattleMgr_QuickResetCat:
    BattleMgr_QuickSetCategoryMode("", true)
return

BattleMgr_OnTierChanged:
    Gui, BattleMgr:Submit, NoHide
    prefix := BattleConfig_KindPrefix(g_bmSelKind)
    g_bmCfg.strategy[prefix . "_1"] := BattleMgr_MethodStrFromIdx(bm_Diff1DDL)
    g_bmCfg.strategy[prefix . "_2"] := BattleMgr_MethodStrFromIdx(bm_Diff2DDL)
    g_bmCfg.strategy[prefix . "_3"] := BattleMgr_MethodStrFromIdx(bm_Diff3DDL)
    g_bmCfg.strategy[prefix . "_4"] := BattleMgr_MethodStrFromIdx(bm_Diff4DDL)
    changedDiff := 0
    if (A_GuiControl = "bm_Diff1DDL")
        changedDiff := 1
    else if (A_GuiControl = "bm_Diff2DDL")
        changedDiff := 2
    else if (A_GuiControl = "bm_Diff3DDL")
        changedDiff := 3
    else if (A_GuiControl = "bm_Diff4DDL")
        changedDiff := 4
    grp := BattleMgr_FindPrimaryGroupForKind(g_bmSelKind)
    if (IsObject(grp) && IsObject(grp.battles)) {
        for _, b in grp.battles {
            if ((changedDiff = 0 || (b.difficulty + 0) = changedDiff) && g_bmCfg.overrides.HasKey(b.battleId))
                g_bmCfg.overrides.Delete(b.battleId)
        }
    }
    BattleMgr_RefreshCategoryButtons()
    BattleMgr_RefreshCategoryDetail()
    BattleMgr_RefreshGlobalSummary()
return

BattleMgr_SetRowOverride(row, modeVal) {
    global g_bmCfg, g_bmBattleRows, g_bmSelKind
    if (row < 1 || row > g_bmBattleRows.Length())
        return
    bid := g_bmBattleRows[row]
    grp := BattleMgr_FindPrimaryGroupForKind(g_bmSelKind)
    defM := ""
    if (IsObject(grp) && IsObject(grp.battles) && row <= grp.battles.Length())
        defM := BattleConfig_DefaultMethodForBattle(g_bmCfg, grp.battles[row])
    if (modeVal = "inherit" || modeVal = "" || (defM != "" && modeVal = defM)) {
        if (g_bmCfg.overrides.HasKey(bid))
            g_bmCfg.overrides.Delete(bid)
    } else {
        g_bmCfg.overrides[bid] := modeVal
    }
    BattleMgr_RefreshCategoryButtons()
    BattleMgr_RefreshCategoryDetail()
    BattleMgr_RefreshGlobalSummary()
}

BattleMgr_CtxAuto:
    BattleMgr_SetRowOverride(g_bmCtxRow, "auto")
return

BattleMgr_CtxFast:
    BattleMgr_SetRowOverride(g_bmCtxRow, "fast")
return

BattleMgr_CtxSkip:
    BattleMgr_SetRowOverride(g_bmCtxRow, "skip")
return

BattleMgr_CtxDefault:
    BattleMgr_SetRowOverride(g_bmCtxRow, "inherit")
return

BattleMgr_OnBattlesLV:
    if (A_GuiEvent = "DoubleClick") {
        Gui, BattleMgr:Default
        Gui, BattleMgr:ListView, bm_BattlesLV
        row := A_EventInfo + 0
        if (row < 1 || row > g_bmBattleRows.Length())
            return
        bid := g_bmBattleRows[row]
        grp := BattleMgr_FindPrimaryGroupForKind(g_bmSelKind)
        defM := (IsObject(grp) && IsObject(grp.battles) && row <= grp.battles.Length()) ? BattleConfig_DefaultMethodForBattle(g_bmCfg, grp.battles[row]) : "skip"
        effM := g_bmCfg.overrides.HasKey(bid) ? g_bmCfg.overrides[bid] : defM
        if (effM = "auto")
            nextMode := "fast"
        else if (effM = "fast")
            nextMode := "skip"
        else
            nextMode := "auto"
        BattleMgr_SetRowOverride(row, nextMode)
    } else if (A_GuiEvent = "RightClick") {
        Gui, BattleMgr:Default
        Gui, BattleMgr:ListView, bm_BattlesLV
        row := A_EventInfo
        if (row < 1 || row > g_bmBattleRows.Length())
            return
        LV_Modify(row, "Select Focus")
        g_bmCtxRow := row
        Menu, BattleMgrCtx, Add, Auto, BattleMgr_CtxAuto
        Menu, BattleMgrCtx, DeleteAll
        Menu, BattleMgrCtx, Add, Auto, BattleMgr_CtxAuto
        Menu, BattleMgrCtx, Add, Fast, BattleMgr_CtxFast
        Menu, BattleMgrCtx, Add, Skip, BattleMgr_CtxSkip
        Menu, BattleMgrCtx, Add
        Menu, BattleMgrCtx, Add, Use Tier Default, BattleMgr_CtxDefault
        Menu, BattleMgrCtx, Show
    }
return

BattleMgr_UpdateCatalog:
    BattleMgr_RunUpdateCatalog()
return

BattleMgr_RunUpdateCatalog() {
    global botConfig, g_bmCat, g_bmCfg, g_bmMainHwnd
    global bm_EnableStepUp, bm_EnableRandom, bm_EnableEvent, bm_FarmRandomTasks

    hadEvents := BattleMgr_HasDropEvents()

    mumuFolder := Trim(botConfig.get("folderPath"))
    if (mumuFolder = "")
        mumuFolder := getMuMuFolder()
    resolvedMuMu := MuMuResolveFolder(mumuFolder)
    if (resolvedMuMu != "")
        mumuFolder := resolvedMuMu
    adbPath := MuMuFindAdbPath(mumuFolder, true)
    if (adbPath = "")
        adbPath := MuMuFindAdbPath(mumuFolder, false)

    if (adbPath = "" || !FileExist(adbPath)) {
        MsgBox, 48, Battle Manager, Could not locate adb.exe from your MuMu folder settings.
        return
    }

    serial := MuMu_FindOnlineAdbSerial(adbPath, mumuFolder)
    if (serial = "") {
        MsgBox, 48, Update from Game Failed, No running MuMu instance found via ADB.`n`nMake sure at least one instance is running, then try again.
        return
    }

    GuiControl, BattleMgr:Disable, bm_UpdateBtn
    GuiControl, BattleMgr:+c9AA0A6, bm_StatusText
    GuiControl, BattleMgr:, bm_StatusText, Extracting from game data...

    hMutex := DllCall("CreateMutexW", "Ptr", 0, "Int", 0, "Str", "Local\PTCGPB_BattleCatalogRefresh", "Ptr")
    acquiredMutex := false
    if (hMutex) {
        waitRes := DllCall("WaitForSingleObject", "Ptr", hMutex, "UInt", 35000, "UInt")
        acquiredMutex := (waitRes = 0 || waitRes = 0x80)
        if (!acquiredMutex) {
            DllCall("CloseHandle", "Ptr", hMutex)
            GuiControl, BattleMgr:Enable, bm_UpdateBtn
            BattleMgr_RefreshCatalogStatus()
            MsgBox, 48, Update from Game Failed, Another catalog refresh is currently running. Please wait a moment and try again.
            return
        }
    }

    isSuccess := false
    exitCode := -1
    outText := ""
    errMsg := ""
    try {
        MuMu_EnsureAdbRoot(adbPath, serial)
        MuMu_EnsurePtcgpbHelper(adbPath, serial, false)

        remoteJson := "/data/local/tmp/battles_locale.json"
        localJson := BattleCatalog_Path()
        localTmp := localJson . ".tmp"
        outTmp := A_Temp . "\battle_catalog_" . DllCall("GetCurrentProcessId") . "_" . A_TickCount . ".txt"
        cmd := """" . adbPath . """ -s " . serial . " shell ""/data/ptcgp/ptcgpb battle-catalog --out " . remoteJson . " --force"" > """ . outTmp . """ 2>&1"

        upgradeTried := false
        Loop, 2 {
            if (FileExist(localTmp))
                FileDelete, %localTmp%
            if (FileExist(outTmp))
                FileDelete, %outTmp%
            RunWait, %A_ComSpec% /c "%cmd%", , Hide UseErrorLevel
            exitCode := ErrorLevel
            outText := ""
            if (FileExist(outTmp)) {
                FileRead, outText, *P65001 %outTmp%
                if (FileExist(outTmp))
                    FileDelete, %outTmp%
            }

            if (InStr(outText, "unknown mode") || InStr(outText, "No such file") || InStr(outText, "not found")) {
                if (A_Index = 1 && !upgradeTried) {
                    upgradeTried := true
                    if (MuMu_EnsurePtcgpbHelper(adbPath, serial, true))
                        continue
                }
                errMsg := "The on-device helper (/data/ptcgp/ptcgpb) on " . serial . " is missing or does not support 'battle-catalog'.`n`nDetails:`n" . Trim(outText)
                break
            }

            isSuccess := (exitCode = 0 || RegExMatch(outText, """status""\s*:\s*""(updated|up_to_date|kept_existing)"""))
            if (!isSuccess) {
                rmCmd := """" . adbPath . """ -s " . serial . " shell rm -f " . remoteJson
                RunWait, %rmCmd%, , Hide UseErrorLevel
                break
            }

            pullCmd := """" . adbPath . """ -s " . serial . " pull " . remoteJson . " """ . localTmp . """"
            RunWait, %pullCmd%, , Hide UseErrorLevel
            pullExit := ErrorLevel
            rmCmd := """" . adbPath . """ -s " . serial . " shell rm -f " . remoteJson
            RunWait, %rmCmd%, , Hide UseErrorLevel
            pulledSize := 0
            if (FileExist(localTmp))
                FileGetSize, pulledSize, %localTmp%
            if (pullExit != 0 || !FileExist(localTmp) || pulledSize <= 200) {
                if (FileExist(localTmp))
                    FileDelete, %localTmp%
                isSuccess := false
                errMsg := "battle-catalog succeeded on " . serial . " but pulling " . remoteJson . " failed (exit=" . pullExit . ", size=" . pulledSize . ")."
                break
            }
            if (!BattleCatalog_ShouldReplaceExisting(localJson, localTmp)) {
                if (FileExist(localTmp))
                    FileDelete, %localTmp%
                errMsg := "The extracted catalog from " . serial . " is missing core battle tables; kept the existing complete battles_locale.json."
                break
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
                isSuccess := false
                errMsg := "Failed to move pulled catalog file to " . localJson . "."
                break
            }
            pulledCat := BattleCatalog_Load(true)
            if (A_Index = 1 && !upgradeTried && BattleCatalog_NeedsUpgrade(pulledCat)) {
                upgradeTried := true
                if (MuMu_EnsurePtcgpbHelper(adbPath, serial, true))
                    continue
            }
            break
        }
    } catch e {
        isSuccess := false
        errMsg := "Unexpected error during catalog refresh: " . (IsObject(e) ? e.Message : e)
    } finally {
        if (acquiredMutex)
            DllCall("ReleaseMutex", "Ptr", hMutex)
        if (hMutex)
            DllCall("CloseHandle", "Ptr", hMutex)
        if (g_bmMainHwnd && WinExist("ahk_id " . g_bmMainHwnd))
            GuiControl, BattleMgr:Enable, bm_UpdateBtn
    }

    uiAlive := (g_bmMainHwnd && WinExist("ahk_id " . g_bmMainHwnd))
    if (errMsg != "") {
        if (uiAlive)
            BattleMgr_RefreshCatalogStatus()
        MsgBox, 48, Update from Game Failed, %errMsg%
        return
    }
    if (!isSuccess) {
        if (uiAlive)
            BattleMgr_RefreshCatalogStatus()
        MsgBox, 48, Update from Game Failed, % "Failed to extract solo battles from MuMu (" . serial . ").`n`nExit code: " . exitCode . "`nDetails:`n" . Trim(outText)
        return
    }

    g_bmCat := BattleCatalog_Load(true)
    if (!g_bmMainHwnd || !WinExist("ahk_id " . g_bmMainHwnd))
        return
    if (BattleMgr_HasDropEvents() != hadEvents) {
        Gui, BattleMgr:Submit, NoHide
        g_bmCfg.enableStepUp := bm_EnableStepUp ? 1 : 0
        g_bmCfg.enableRandom := bm_EnableRandom ? 1 : 0
        g_bmCfg.farmRandomTasks := bm_FarmRandomTasks ? 1 : 0
        g_bmCfg.enableEvent := 0
        WinGetPos, curX, curY,,, ahk_id %g_bmMainHwnd%
        BattleMgr_Open(curX, curY, true)
        return
    }
    BattleMgr_RefreshAll()
}

BattleMgr_Save:
    Gui, BattleMgr:Submit, NoHide
    g_bmCfg.enableStepUp := bm_EnableStepUp ? 1 : 0
    g_bmCfg.enableRandom := bm_EnableRandom ? 1 : 0
    g_bmCfg.farmRandomTasks := bm_FarmRandomTasks ? 1 : 0
    g_bmCfg.enableEvent := 0
    g_bmCfg.requireBT := 1
    BattleConfig_Save(g_bmCfg)
    if (IsFunc("UpdateBattleMgrButtonText"))
        Func("UpdateBattleMgrButtonText").Call()
    g_bmMainHwnd := 0
    Gui, BattleMgr:Destroy
    if (g_bmStandaloneExitOnClose)
        ExitApp
return

BattleMgrGuiEscape:
BattleMgrGuiClose:
    g_bmMainHwnd := 0
    Gui, BattleMgr:Destroy
    if (g_bmStandaloneExitOnClose)
        ExitApp
return
