; SpecialEventManager.ahk - Special Event Manager GUI

SpecialEventMgr_Open(popupX := "", popupY := "") {
    global se_SavedLV, se_ResetClaimsBtn, se_DeleteBtn, se_UpdateBtn, se_ResetBtn, se_CatalogFilter, se_CatalogLV, se_StatusText
    global se_TitleHeader, se_BadgeText, se_SubtitleText, se_PeriodText, se_MissionsLV, se_ModeText
    global se_EventName, se_ExpiryDate, se_ExpiryTime, se_ClaimPolicy
    global se_ClaimGiftBox, se_AutoWonderPick, se_AutoSendThanks, se_AutoBattle, se_BattleCapLbl, se_BattleCap, hSeBattleCap, se_AutoWishlist, se_AutoAccessories, se_MsProgressText, se_EndDateLabel, se_SaveBtn
    global g_seBattleCapOpts
    global g_seSavedLVHwnd, g_seCatalogLVHwnd, g_seMissionsLVHwnd, g_seMissionRowMeta, g_seCatalogRowMeta
    global g_seRewardsChipHwnd, g_seMilestonesChipHwnd, g_seMsHdr, g_seMissionsHdr, g_seMainHwnd

    Gui, SpecialEventMgr:Destroy
    Gui, SpecialEventMgr:New, +ToolWindow -MaximizeBox -MinimizeBox +LastFound +Hwndg_seMainHwnd, Special Event Manager
    Gui, SpecialEventMgr:Color, 0B0C0E, 15171B
    Gui, SpecialEventMgr:Font, s9 Norm cWhite, Segoe UI

    ; === Left Column (x16, w404): Saved Events + Game Event Catalog ===
    Ui_AddSectionHeader("SpecialEventMgr", 16, 14, 404, "SAVED EVENTS (.SEVT)", "7AA2F7")
    Gui, SpecialEventMgr:Add, ListView, x16 y32 w404 h96 -Multi +AltSubmit -LV0x10 +0x8 +NoSortHdr -E0x200 +Border Background15171B cE8E8E8 +Hwndg_seSavedLVHwnd gSpecialEventMgr_OnSavedLV vse_SavedLV, Event|Ends|Policy|Auto
    Gui, SpecialEventMgr:Add, Button, x16 y133 w198 h24 gSpecialEventMgr_OnResetClaims vse_ResetClaimsBtn Disabled BackgroundTrans, Reset Claims
    Gui, SpecialEventMgr:Add, Button, x222 y133 w198 h24 gSpecialEventMgr_OnDelete vse_DeleteBtn Disabled BackgroundTrans, Delete

    Ui_AddSectionHeader("SpecialEventMgr", 16, 173, 404, "GAME EVENT CATALOG", "7AA2F7")
    Gui, SpecialEventMgr:Font, s8 Norm c9AA0A6, Segoe UI
    Gui, SpecialEventMgr:Add, Text, x16 y191 w404 +0x80 vse_StatusText, Checking catalog...
    Gui, SpecialEventMgr:Font, s9 Bold cWhite, Segoe UI
    Gui, SpecialEventMgr:Add, Button, x16 y209 w404 h24 gSpecialEventMgr_UpdateCatalog vse_UpdateBtn BackgroundTrans, Update from Game

    Gui, SpecialEventMgr:Font, s9 Norm cWhite, Segoe UI
    Gui, SpecialEventMgr:Add, Text, x16 y242 w38 cD0D0D0, Filter:
    Gui, SpecialEventMgr:Add, Edit, x56 y238 w364 h24 +Multi -VScroll -WantReturn -Wrap -E0x200 +HwndhSeFilter gSpecialEventMgr_OnFilterChanged vse_CatalogFilter cWhite
    Gui, SpecialEventMgr:Add, ListView, x16 y270 w404 h304 -Multi +AltSubmit -LV0x10 +0x8 +NoSortHdr -E0x200 +Border Background15171B cE8E8E8 +Hwndg_seCatalogLVHwnd gSpecialEventMgr_OnCatalogLV vse_CatalogLV, Status|Event|Ends|Saved

    ; === Vertical Divider ===
    Gui, SpecialEventMgr:Add, Progress, x432 y16 w1 h558 Background22262E c22262E, 100

    ; === Right Column (x444, w520): Header, Rewards, Milestones, Missions, Bot Config ===
    Gui, SpecialEventMgr:Font, s12 Bold cWhite, Segoe UI
    Gui, SpecialEventMgr:Add, Text, x444 y14 w420 +0x4080 vse_TitleHeader, Select an Event
    Gui, SpecialEventMgr:Font, s8 Bold c6CC644, Segoe UI
    Gui, SpecialEventMgr:Add, Text, x870 y18 w94 Right +0x80 vse_BadgeText,
    Gui, SpecialEventMgr:Font, s9 Norm c9AA0A6, Segoe UI
    Gui, SpecialEventMgr:Add, Text, x444 y40 w520 +0x4080 vse_SubtitleText,
    Gui, SpecialEventMgr:Font, s8 Norm cB8C4D0, Segoe UI
    Gui, SpecialEventMgr:Add, Text, x444 y58 w520 +0x80 vse_PeriodText,
    Gui, SpecialEventMgr:Font, s9 Norm cWhite, Segoe UI

    Ui_AddSectionHeader("SpecialEventMgr", 444, 84, 520, "REWARDS", "E5C07B")
    g_seRewardsChipHwnd := Ui_CreateDynamicChipCloud("SpecialEventMgr", 444, 102, 520, 48, "0B0C0E", 8)

    g_seMsHdr := Ui_AddSectionHeader("SpecialEventMgr", 444, 156, 386, "MILESTONES", "4ADE80")
    Gui, SpecialEventMgr:Font, s8 Bold c4ADE80, Segoe UI
    Gui, SpecialEventMgr:Add, Text, x836 y155 w128 Right +0x80 Hidden vse_MsProgressText,
    Gui, SpecialEventMgr:Font, s9 Norm cWhite, Segoe UI
    g_seMilestonesChipHwnd := Ui_CreateDynamicChipCloud("SpecialEventMgr", 444, 174, 520, 50, "0B0C0E", 8)

    g_seMissionsHdr := Ui_AddSectionHeader("SpecialEventMgr", 444, 206, 520, "MISSIONS", "7AA2F7")
    Gui, SpecialEventMgr:Add, ListView, x444 y223 w520 h114 -Multi -LV0x10 +0x8 +NoSortHdr -E0x200 +Border Background15171B cE8E8E8 +Hwndg_seMissionsLVHwnd vse_MissionsLV, Phase|Mission|Reward|Bot

    Ui_AddSectionHeader("SpecialEventMgr", 444, 346, 520, "BOT CONFIGURATION", "7AA2F7")
    Gui, SpecialEventMgr:Font, s8 Bold c6CC644, Segoe UI
    Gui, SpecialEventMgr:Add, Text, x444 y365 w392 +0x4080 vse_ModeText, New event (unsaved)
    Gui, SpecialEventMgr:Font, s9 Norm cWhite, Segoe UI
    Gui, SpecialEventMgr:Add, Button, x844 y360 w120 h24 gSpecialEventMgr_ApplySuggested vse_ResetBtn BackgroundTrans, Reset Auto-Fill

    lblX := 444, ctlX := 550
    Gui, SpecialEventMgr:Add, Text, x%lblX% y397 w102 cD0D0D0, Event Name
    Gui, SpecialEventMgr:Add, Edit, x%ctlX% y392 w414 h24 +Multi -VScroll -WantReturn -Wrap -E0x200 +HwndhSeName vse_EventName cWhite

    Gui, SpecialEventMgr:Add, Text, x%lblX% y429 w102 cD0D0D0, Expiry (UTC)
    Gui, SpecialEventMgr:Add, Edit, x%ctlX% y424 w104 h24 +Multi -VScroll -WantReturn -Wrap Center -E0x200 +HwndhSeDate gSpecialEventMgr_UpdateEndDatePreview vse_ExpiryDate cWhite
    Gui, SpecialEventMgr:Add, Edit, x662 y424 w78 h24 +Multi -VScroll -WantReturn -Wrap Center -E0x200 +HwndhSeTime gSpecialEventMgr_UpdateEndDatePreview vse_ExpiryTime cWhite, 05:59:59
    Gui, SpecialEventMgr:Add, Text, x750 y429 w214 +0x80 c6CC644 vse_EndDateLabel,

    Gui, SpecialEventMgr:Add, Text, x%lblX% y460 w102 cD0D0D0, When to Claim
    Gui, SpecialEventMgr:Add, DropDownList, x%ctlX% y456 w414 AltSubmit +HwndhSePolicy gSpecialEventMgr_OnPolicyChanged vse_ClaimPolicy, When all completable missions are ready|As soon as Pack, Hourglass or Shinedust is ready|As soon as any reward is ready

    Gui, SpecialEventMgr:Add, Checkbox, x%ctlX% y488 w414 h18 cD8DEE9 Hidden vse_ClaimGiftBox, Open Gift Box after claiming gift rewards
    Gui, SpecialEventMgr:Add, Checkbox, x%ctlX% y510 w414 h18 cD8DEE9 Hidden gSpecialEventMgr_OnActionToggle vse_AutoWonderPick, Auto-do Wonder Pick until event WP missions finish
    Gui, SpecialEventMgr:Add, Checkbox, x%ctlX% y532 w414 h18 cD8DEE9 Hidden gSpecialEventMgr_OnActionToggle vse_AutoSendThanks, Auto-send Thanks via Community Showcases
    Gui, SpecialEventMgr:Add, Checkbox, x%ctlX% y543 w268 h18 cD8DEE9 Hidden gSpecialEventMgr_OnActionToggle vse_AutoBattle, Auto-battle Step-Up #1 (BT=1)
    Gui, SpecialEventMgr:Add, Text, x822 y545 w60 h16 Right c9AA0A6 Hidden vse_BattleCapLbl, Max/day
    Gui, SpecialEventMgr:Add, DropDownList, x888 y541 w76 AltSubmit +HwndhSeBattleCap Hidden vse_BattleCap, All
    Gui, SpecialEventMgr:Add, Checkbox, x%ctlX% y562 w414 h18 cD8DEE9 Hidden gSpecialEventMgr_OnActionToggle vse_AutoWishlist, Auto-wishlist a card on profile (adds && removes)
    Gui, SpecialEventMgr:Add, Checkbox, x%ctlX% y564 w414 h18 cD8DEE9 Hidden gSpecialEventMgr_OnActionToggle vse_AutoAccessories, Auto-apply deck sleeves/playmat (BT=1)

    ; === Bottom Action Bar ===
    Gui, SpecialEventMgr:Add, Progress, x16 y584 w948 h1 Background22262E c22262E, 100
    Gui, SpecialEventMgr:Font, s9 Bold cWhite, Segoe UI
    Gui, SpecialEventMgr:Add, Button, x744 y594 w126 h28 Default gSpecialEventMgr_Save vse_SaveBtn BackgroundTrans, Save Event
    Gui, SpecialEventMgr:Font, s9 Norm cWhite, Segoe UI
    Gui, SpecialEventMgr:Add, Button, x878 y594 w86 h28 gSpecialEventMgrGuiClose BackgroundTrans, Close

    SpecialEventMgr_AddInputFrame("SpecialEventMgr", 56, 238, 364, 24)
    SpecialEventMgr_AddInputFrame("SpecialEventMgr", ctlX, 392, 414, 24)
    SpecialEventMgr_AddInputFrame("SpecialEventMgr", ctlX, 424, 104, 24)
    SpecialEventMgr_AddInputFrame("SpecialEventMgr", 662, 424, 78, 24)

    SpecialEventMgr_PadEdit(hSeFilter, 7, 4)
    SpecialEventMgr_PadEdit(hSeName, 7, 4)
    SpecialEventMgr_PadEdit(hSeDate, 2, 4)
    SpecialEventMgr_PadEdit(hSeTime, 2, 4)
    dpiScale := A_ScreenDPI / 96.0
    for _, h in [hSePolicy, hSeBattleCap] {
        if (!h)
            continue
        itemH := (h = hSePolicy) ? 18 : 16
        dropH := (h = hSePolicy) ? 22 : 20
        dropW := (h = hSePolicy) ? 414 : 76
        DllCall("SendMessage", "Ptr", h, "UInt", 0x0153, "Ptr", -1, "Ptr", Round(itemH * dpiScale), "Ptr")
        DllCall("SendMessage", "Ptr", h, "UInt", 0x0153, "Ptr", 0, "Ptr", Round(dropH * dpiScale), "Ptr")
        DllCall("SendMessage", "Ptr", h, "UInt", 0x0160, "Ptr", Round(dropW * dpiScale), "Ptr", 0, "Ptr")
    }

    SpecialEventMgr_RefreshCatalogStatus()
    SpecialEventMgr_PopulateCatalogLV("", "")
    SpecialEventMgr_RefreshSavedLV()

    if (IsFunc("Ui_ApplyDarkTheme"))
        Ui_ApplyDarkTheme("SpecialEventMgr")
    if (IsFunc("Ui_SetButtonAccent"))
        Ui_SetButtonAccent("SpecialEventMgr", "se_UpdateBtn", 0x20509B, 0x2A63BC, 0x193E7A, 0x4680D9, 0x669BEB)

    if (popupX != "" && popupY != "")
        Gui, SpecialEventMgr:Show, x%popupX% y%popupY% w980 h634
    else
        Gui, SpecialEventMgr:Show, w980 h634

    SpecialEventMgr_FitSavedCols()
    SpecialEventMgr_FitCatalogCols()
    SpecialEventMgr_FitMissionsCols()
    SpecialEventMgr_ApplyCatalogCellColors(g_seCatalogRowMeta)
    SpecialEventMgr_LockListViewHeader(g_seSavedLVHwnd)
    SpecialEventMgr_LockListViewHeader(g_seCatalogLVHwnd)
    SpecialEventMgr_LockListViewHeader(g_seMissionsLVHwnd)
}

SpecialEventMgr_AddInputFrame(guiName, x, y, w, h, col := "282C34") {
    xL := x - 1, yT := y - 1, xR := x + w, yB := y + h, wH := w + 2
    Gui, %guiName%:Add, Progress, x%xL% y%yT% w%wH% h1 Background%col% c%col% +HwndhT, 100
    Gui, %guiName%:Add, Progress, x%xL% y%yB% w%wH% h1 Background%col% c%col% +HwndhB, 100
    Gui, %guiName%:Add, Progress, x%xL% y%y% w1 h%h% Background%col% c%col% +HwndhL, 100
    Gui, %guiName%:Add, Progress, x%xR% y%y% w1 h%h% Background%col% c%col% +HwndhR, 100
    return [hT, hB, hL, hR]
}

SpecialEventMgr_SetHwndsVisible(hwndArr, show) {
    if (!IsObject(hwndArr))
        return
    cmd := show ? "Show" : "Hide"
    for _, h in hwndArr
        GuiControl, SpecialEventMgr:%cmd%, %h%
}

SpecialEventMgr_PadEdit(hwnd, leftPad := 7, topPad := 4) {
    Ui_PadEdit(hwnd, leftPad, topPad)
}

SpecialEventMgr_LockListViewHeader(hwnd) {
    if (IsFunc("Ui_LockListViewHeader")) {
        Ui_LockListViewHeader(hwnd)
        return
    }
    if (!hwnd)
        return
    hHdr := DllCall("SendMessage", "Ptr", hwnd, "UInt", 0x101F, "Ptr", 0, "Ptr", 0, "Ptr") ; LVM_GETHEADER
    if (!hHdr)
        return
    fnGet := (A_PtrSize = 8) ? "GetWindowLongPtr" : "GetWindowLong"
    fnSet := (A_PtrSize = 8) ? "SetWindowLongPtr" : "SetWindowLong"
    style := DllCall(fnGet, "Ptr", hHdr, "Int", -16, "Ptr") ; GWL_STYLE
    DllCall(fnSet, "Ptr", hHdr, "Int", -16, "Ptr", style | 0x0800, "Ptr") ; HDS_NOSIZING
    DllCall("SetWindowPos", "Ptr", hHdr, "Ptr", 0, "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", 0x27) ; SWP_FRAMECHANGED
}

SpecialEventMgr_FitListViewCols(hwnd, colWidths, flexCol) {
    if (IsFunc("Ui_FitListViewCols")) {
        Ui_FitListViewCols(hwnd, colWidths, flexCol)
        return
    }
    if (!hwnd || !IsObject(colWidths) || colWidths.Length() = 0)
        return
    scale := A_ScreenDPI / 96.0
    w := []
    for _, cw in colWidths
        w.Push(Round(cw * scale))
    colCnt := w.Length()
    Loop, 2 {
        VarSetCapacity(rc, 16, 0)
        if (!DllCall("GetClientRect", "Ptr", hwnd, "Ptr", &rc))
            return
        clientW := NumGet(rc, 8, "Int")
        if (clientW <= 0)
            return
        other := 0
        Loop, %colCnt% {
            if (A_Index != flexCol)
                other += w[A_Index]
        }
        flexW := clientW - other
        minFlex := Round(40 * scale)
        w[flexCol] := (flexW >= minFlex) ? flexW : minFlex
        Loop, %colCnt% {
            colIdx := A_Index - 1
            DllCall("SendMessage", "Ptr", hwnd, "UInt", 0x101E, "Ptr", colIdx, "Ptr", w[A_Index], "Ptr")
        }
        VarSetCapacity(rc2, 16, 0)
        if (!DllCall("GetClientRect", "Ptr", hwnd, "Ptr", &rc2))
            return
        if (NumGet(rc2, 8, "Int") = clientW)
            break
    }
}

SpecialEventMgr_FitSavedCols() {
    global g_seSavedLVHwnd
    SpecialEventMgr_FitListViewCols(g_seSavedLVHwnd, [0, 78, 58, 86], 1)
}

SpecialEventMgr_FitCatalogCols() {
    global g_seCatalogLVHwnd
    SpecialEventMgr_FitListViewCols(g_seCatalogLVHwnd, [52, 0, 78, 44], 2)
    if (g_seCatalogLVHwnd) {
        Gui, SpecialEventMgr:Default
        Gui, SpecialEventMgr:ListView, se_CatalogLV
        LV_ModifyCol(4, "Center")
    }
}

SpecialEventMgr_FitMissionsCols() {
    global g_seMissionsLVHwnd
    SpecialEventMgr_FitListViewCols(g_seMissionsLVHwnd, [52, 0, 184, 88], 2)
}

SpecialEventMgr_ClientLocaleInfo() {
    global botConfig
    static map := {en: "en_US", it: "it_IT", de: "de_DE", fr: "fr_FR", es: "es_ES", pt: "pt_BR", jp: "ja_JP", ko: "ko_KR", cn: "zh_TW"}
    lang := IsObject(botConfig) ? Trim(botConfig.get("clientLanguage")) : ""
    StringLower, lang, lang
    if (lang = "" || !map.HasKey(lang))
        lang := "en"
    return {code: lang, locale: map[lang]}
}

SpecialEventMgr_FormatDateEu(ymd) {
    if (RegExMatch(ymd, "^\d{8}$"))
        return SpecialEvent_FormatDateEu(ymd)
    return ymd
}

SpecialEventMgr_FormatIsoDatesToEu(str) {
    return RegExReplace(str, "(\d{4})-(\d{2})-(\d{2})", "$3/$2/$1")
}

SpecialEventMgr_GetSavedGroupMaps() {
    global g_seActiveItems
    byGid := {}
    byMasterGid := {}
    if (IsObject(g_seActiveItems)) {
        for _, item in g_seActiveItems {
            if (IsObject(item)) {
                if (item.gid != "")
                    byGid[item.gid] := true
                if (item.masterGid != "")
                    byMasterGid[item.masterGid] := true
            }
        }
        return {byGid: byGid, byMasterGid: byMasterGid}
    }
    eventsDir := A_ScriptDir . "\SpecialEvents\Events"
    if (InStr(FileExist(eventsDir), "D")) {
        Loop, Files, %eventsDir%\*.sevt, F
        {
            fp := A_LoopFileFullPath
            IniRead, gid, %fp%, TargetInfo, MissionGroupId, % ""
            if (gid != "" && gid != "ERROR")
                byGid[gid] := true
            IniRead, mgid, %fp%, TargetInfo, MasterGroupId, % ""
            if (mgid != "" && mgid != "ERROR")
                byMasterGid[mgid] := true
        }
    }
    return {byGid: byGid, byMasterGid: byMasterGid}
}

SpecialEventMgr_IsCatalogGroupSaved(grp, savedMaps) {
    if (!IsObject(grp) || !IsObject(savedMaps))
        return false
    if (grp.id != "" && IsObject(savedMaps.byGid) && savedMaps.byGid.HasKey(grp.id))
        return true
    if (grp.masterGroupId != "" && IsObject(savedMaps.byMasterGid) && savedMaps.byMasterGid.HasKey(grp.masterGroupId))
        return true
    return false
}

SpecialEventMgr_ApplyCatalogCellColors(rowMetas) {
    global g_seCatalogLVHwnd
    if (!g_seCatalogLVHwnd || !IsFunc("Ui_SetListViewCellColors"))
        return
    if (!IsObject(rowMetas) || rowMetas.Length() = 0) {
        Ui_SetListViewCellColors(g_seCatalogLVHwnd, "")
        return
    }
    cellColors := {}
    for idx, meta in rowMetas {
        if (!IsObject(meta))
            continue
        if (meta.stCol = "ACTIVE")
            stRgb := 0x4ADE80
        else if (meta.stCol = "SOON")
            stRgb := 0xE5C07B
        else if (meta.stCol = "PERM")
            stRgb := 0x56B6C2
        else
            stRgb := 0x6B7280
        rowCols := {}
        rowCols[0] := Ui_RgbToBgr(stRgb)
        rowCols[1] := Ui_RgbToBgr(meta.saved ? 0xF2F4F8 : 0xC8D0DC)
        rowCols[2] := Ui_RgbToBgr(0x9AA0A6)
        rowCols[3] := Ui_RgbToBgr(meta.saved ? 0x4ADE80 : 0x6B7280)
        cellColors[idx] := rowCols
    }
    Ui_SetListViewCellColors(g_seCatalogLVHwnd, cellColors)
}

SpecialEventMgr_SyncCatalogSavedIndicators() {
    global g_seCatalogFiltered, g_seCatalogRowMeta, g_seCatalogLVHwnd
    if (!g_seCatalogLVHwnd || !IsObject(g_seCatalogFiltered))
        return
    savedMaps := SpecialEventMgr_GetSavedGroupMaps()
    if (!IsObject(g_seCatalogRowMeta))
        g_seCatalogRowMeta := []
    GuiControl, SpecialEventMgr:-Redraw, se_CatalogLV
    Gui, SpecialEventMgr:Default
    Gui, SpecialEventMgr:ListView, se_CatalogLV
    for idx, grp in g_seCatalogFiltered {
        isSaved := SpecialEventMgr_IsCatalogGroupSaved(grp, savedMaps)
        LV_Modify(idx, "Col4", isSaved ? Chr(0x2713) : "")
        if (idx <= g_seCatalogRowMeta.Length() && IsObject(g_seCatalogRowMeta[idx]))
            g_seCatalogRowMeta[idx].saved := isSaved
    }
    SpecialEventMgr_ApplyCatalogCellColors(g_seCatalogRowMeta)
    GuiControl, SpecialEventMgr:+Redraw, se_CatalogLV
    GuiControl, SpecialEventMgr:MoveDraw, se_CatalogLV
}

SpecialEventMgr_NormalizeExpiryDateInput(rawDate) {
    v := Trim(rawDate)
    ymd := ""
    if (RegExMatch(v, "^(\d{1,2})[/.\-](\d{1,2})[/.\-](\d{4})$", dm)) {
        ymd := dm3 . Format("{:02d}", dm2 + 0) . Format("{:02d}", dm1 + 0)
    } else if (RegExMatch(v, "^(\d{4})[/.\-](\d{1,2})[/.\-](\d{1,2})$", ym)) {
        ymd := ym1 . Format("{:02d}", ym2 + 0) . Format("{:02d}", ym3 + 0)
    } else {
        clean := RegExReplace(v, "[-/.\s]+", "")
        if (RegExMatch(clean, "^\d{8}$"))
            ymd := clean
    }
    if (!RegExMatch(ymd, "^\d{8}$"))
        return ""
    chk := ymd . "000000"
    chk += 0, Days
    if (chk = "")
        return ""
    return ymd
}

SpecialEventMgr_IsExcludedCatalogGroup(grp, hasMasterData := false) {
    ; Exclude non-special-event groups: Daily (0017, handled separately), Mission List (0079),
    ; Multiple Series (0086), Dex (0018), Deck (0001), Themed Collections (0019),
    ; Premium Missions (0022, paid pass), GPGS Wonder Pick Event (0040).
    static excludedIds := {"MISSION_DESC_GROUP_0017": 1, "MISSION_DESC_GROUP_0079": 1, "MISSION_DESC_GROUP_0086": 1, "MISSION_DESC_GROUP_0018": 1, "MISSION_DESC_GROUP_0001": 1, "MISSION_DESC_GROUP_0019": 1, "MISSION_DESC_GROUP_0022": 1, "MISSION_DESC_GROUP_0040": 1}
    if (!IsObject(grp))
        return true
    if (excludedIds.HasKey(grp.id))
        return true
    if (hasMasterData) {
        ; Game event catalog categories:
        ; 0=not in MissionGroups (stray UI strings), 10=Daily, 20=Dex, 30=Deck, 50=Premium Missions, 60=Themed Collections, 90=GPGS/Wonder Pick Event.
        c := grp.category + 0
        if (c = 0 || c = 10 || c = 20 || c = 30 || c = 50 || c = 60 || c = 90)
            return true
    }
    return false
}

SpecialEventMgr_RefreshCatalogStatus() {
    cat := SpecialEvent_LoadMissionsLocaleCatalog()
    cnt := 0
    activeCnt := 0
    utcNow := A_NowUTC
    if (IsObject(cat.sorted)) {
        for _, grp in cat.sorted {
            if (SpecialEventMgr_IsExcludedCatalogGroup(grp, cat.hasMasterData))
                continue
            status := cat.hasMasterData ? SpecialEvent_GetCatalogStatus(grp, utcNow) : ""
            if (cat.hasMasterData && status = "EXPIRED")
                continue
            cnt++
            ; Non-event categories are already filtered by IsExcludedCatalogGroup.
            if (cat.hasMasterData && status = "ACTIVE")
                activeCnt++
        }
    }
    if (cnt > 0) {
        ts := cat.extractedAt != "" ? (" | Updated " . SpecialEventMgr_FormatIsoDatesToEu(cat.extractedAt)) : ""
        isOutdated := false
        if (RegExMatch(cat.extractedAt, "^(\d{4})-(\d{2})-(\d{2})\s+(\d{2}):(\d{2}):(\d{2})", tm)) {
            extTs := tm1 . tm2 . tm3 . tm4 . tm5 . tm6
            ageSec := A_NowUTC
            EnvSub, ageSec, %extTs%, Seconds
            if (ageSec >= (14 * 86400))
                isOutdated := true
        }
        if (isOutdated) {
            GuiControl, SpecialEventMgr:+cE5C07B, se_StatusText
            ts .= " (outdated?)"
        } else {
            GuiControl, SpecialEventMgr:+c9AA0A6, se_StatusText
        }
        if (cat.hasMasterData)
            GuiControl, SpecialEventMgr:, se_StatusText, % activeCnt . " active / " . cnt . " total" . ts
        else
            GuiControl, SpecialEventMgr:, se_StatusText, % "Loaded " . cnt . " groups" . ts
        GuiControl, SpecialEventMgr:MoveDraw, se_StatusText
    } else {
        GuiControl, SpecialEventMgr:+c9AA0A6, se_StatusText
        GuiControl, SpecialEventMgr:, se_StatusText, Not extracted yet - click Update from Game
        GuiControl, SpecialEventMgr:MoveDraw, se_StatusText
    }
}

SpecialEventMgr_PopulateCatalogLV(filterText := "", selectGroupId := "") {
    global g_seCatalogFiltered, g_seSelectedCatalogIdx, g_seSuppressLvEvents, g_seCatalogRowMeta

    cat := SpecialEvent_LoadMissionsLocaleCatalog()
    savedMaps := SpecialEventMgr_GetSavedGroupMaps()
    g_seCatalogFiltered := []
    g_seCatalogRowMeta := []
    g_seSelectedCatalogIdx := 0
    filterTrim := Trim(filterText)
    utcNow := A_NowUTC
    entriesById := {}
    sortKeys := ""

    if (IsObject(cat.sorted)) {
        for _, grp in cat.sorted {
            if (SpecialEventMgr_IsExcludedCatalogGroup(grp, cat.hasMasterData))
                continue
            status := SpecialEvent_GetCatalogStatus(grp, utcNow)
            ; Anything that survives IsExcludedCatalogGroup is treated as an event
            ; category (no hard-coded 40/80 whitelist), so new DeNA categories appear automatically.
            isForcedSel := (selectGroupId != "" && grp.id = selectGroupId)
            if (cat.hasMasterData && !isForcedSel) {
                if (status != "ACTIVE" && status != "UPCOMING" && status != "PERMANENT")
                    continue
            }

            dispTitle := (grp.enTitle != "") ? grp.enTitle : grp.itTitle
            openKey := Format("{:014d}", (grp.openAt != "") ? (grp.openAt + 0) : 99999999999999)
            closeKey := Format("{:014d}", (grp.closeAt != "") ? (grp.closeAt + 0) : 99999999999999)
            if (status = "ACTIVE") {
                stCol := "ACTIVE"
                endCol := SpecialEventMgr_FormatDateEu(SubStr(grp.closeAt, 1, 8))
                bucket := 0
                sk := openKey . "|" . closeKey
            } else if (status = "UPCOMING") {
                stCol := "SOON"
                endCol := SpecialEventMgr_FormatDateEu(SubStr(grp.closeAt, 1, 8))
                bucket := 1
                sk := openKey . "|" . closeKey
            } else if (status = "PERMANENT") {
                stCol := "PERM"
                endCol := "-"
                bucket := 2
                sk := openKey . "|" . Format("{:014d}", grp.num)
            } else if (status = "EXPIRED") {
                stCol := "ENDED"
                endCol := SpecialEventMgr_FormatDateEu(SubStr(grp.closeAt, 1, 8))
                bucket := 3
                sk := openKey . "|" . closeKey
            } else {
                stCol := "TAB"
                endCol := (grp.closeAt != "" && !grp.isPermanent) ? SpecialEventMgr_FormatDateEu(SubStr(grp.closeAt, 1, 8)) : "-"
                bucket := 4
                sk := openKey . "|" . Format("{:014d}", grp.num)
            }

            isSaved := SpecialEventMgr_IsCatalogGroupSaved(grp, savedMaps)
            if (filterTrim != "") {
                StringLower, filterLow, filterTrim
                if (filterLow = "saved") {
                    if (!isSaved)
                        continue
                } else if (filterLow = "unsaved") {
                    if (isSaved)
                        continue
                } else if (!InStr(dispTitle, filterTrim) && !InStr(grp.itTitle, filterTrim) && !InStr(grp.id, filterTrim) && !InStr(grp.masterGroupId, filterTrim) && !InStr(stCol, filterTrim)) {
                    continue
                }
            }
            entriesById[grp.id] := {grp: grp, stCol: stCol, title: dispTitle, endCol: endCol, saved: isSaved}
            sortKeys .= bucket . "|" . sk . "|" . grp.id . "`n"
        }
    }

    GuiControl, SpecialEventMgr:-Redraw, se_CatalogLV
    Gui, SpecialEventMgr:Default
    Gui, SpecialEventMgr:ListView, se_CatalogLV
    LV_Delete()

    selRow := 0
    if (sortKeys != "") {
        Sort, sortKeys
        Loop, Parse, sortKeys, `n, `r
        {
            p := InStr(A_LoopField, "|", , 0)
            if (!p)
                continue
            gid := SubStr(A_LoopField, p + 1)
            if (!entriesById.HasKey(gid))
                continue
            entry := entriesById[gid]
            g_seCatalogFiltered.Push(entry.grp)
            g_seCatalogRowMeta.Push({stCol: entry.stCol, saved: entry.saved})
            rowNum := LV_Add("", entry.stCol, entry.title, entry.endCol, entry.saved ? Chr(0x2713) : "")
            if (selectGroupId != "" && gid = selectGroupId)
                selRow := rowNum
        }
    }
    if (selRow > 0) {
        LV_Modify(selRow, "Select Focus Vis")
        g_seSelectedCatalogIdx := selRow
    }
    SpecialEventMgr_ApplyCatalogCellColors(g_seCatalogRowMeta)
    GuiControl, SpecialEventMgr:+Redraw, se_CatalogLV
    SpecialEventMgr_FitCatalogCols()
}

SpecialEventMgr_RefreshSavedLV(selectFileName := "") {
    global g_seActiveItems, g_seSelectedSavedIdx
    g_seActiveItems := []
    g_seSelectedSavedIdx := 0
    eventsDir := A_ScriptDir . "\SpecialEvents\Events"

    GuiControl, SpecialEventMgr:-Redraw, se_SavedLV
    Gui, SpecialEventMgr:Default
    Gui, SpecialEventMgr:ListView, se_SavedLV
    LV_Delete()

    selRow := 0
    cat := ""
    if (InStr(FileExist(eventsDir), "D")) {
        cat := SpecialEvent_LoadMissionsLocaleCatalog()
        Loop, Files, %eventsDir%\*.sevt, F
        {
            fp := A_LoopFileFullPath
            evName := SpecialEvent_ReadSevtValue(fp, "TargetInfo", "EventName", "")
            IniRead, evDate, %fp%, TargetInfo, ExpiryDate, % ""
            if (evDate = "ERROR")
                evDate := ""
            IniRead, evTime, %fp%, TargetInfo, ExpiryTime, % "055959"
            if (evTime = "ERROR" || evTime = "")
                evTime := "055959"
            isPerm := SpecialEvent_ReadIsPermanent(fp)
            IniRead, gid, %fp%, TargetInfo, MissionGroupId, % ""
            if (gid = "ERROR")
                gid := ""
            IniRead, mgid, %fp%, TargetInfo, MasterGroupId, % ""
            if (mgid = "ERROR")
                mgid := ""
            if (!isPerm && evDate = "" && gid != "" && IsObject(cat) && IsObject(cat.byId) && cat.byId.HasKey(gid) && cat.byId[gid].isPermanent)
                isPerm := 1
            if (gid = "") {
                polStr := "Legacy"
                autoStr := "-"
            } else {
                evPolicy := SpecialEvent_ReadClaimPolicy(fp)
                polStr := SpecialEventMgr_FormatPolicyShort(evPolicy, false)
                autoParts := []
                if (SpecialEvent_ReadAutoWonderPick(fp))
                    autoParts.Push("WP")
                if (SpecialEvent_ReadAutoSendThanks(fp))
                    autoParts.Push("Thanks")
                if (SpecialEvent_ReadAutoBattle(fp)) {
                    bCap := SpecialEvent_ReadAutoBattleMaxPerRun(fp)
                    autoParts.Push(bCap > 0 ? ("Battle (≤" . bCap . ")") : "Battle")
                }
                if (SpecialEvent_ReadAutoWishlist(fp))
                    autoParts.Push("Wishlist")
                if (SpecialEvent_ReadAutoAccessories(fp))
                    autoParts.Push("Acc")
                hasGift := SpecialEvent_ReadHasGiftRewards(fp)
                if (hasGift = -1 && IsObject(cat) && IsObject(cat.byId) && cat.byId.HasKey(gid))
                    hasGift := cat.byId[gid].hasGiftRewards ? 1 : 0
                if (hasGift = 1 && SpecialEvent_ReadClaimGiftBox(fp))
                    autoParts.Push("Gift")
                autoStr := SpecialEventMgr_JoinInline(autoParts, "+")
                if (autoStr = "")
                    autoStr := "-"
            }
            dispDate := isPerm ? "Permanent" : (evDate != "" ? SpecialEventMgr_FormatDateEu(evDate) : "-")
            dispName := (evName != "") ? evName : A_LoopFileName
            item := {path: fp, fileName: A_LoopFileName, name: evName, date: evDate, time: evTime, isPerm: isPerm, gid: gid, masterGid: mgid}
            g_seActiveItems.Push(item)
            rowNum := LV_Add("", dispName, dispDate, polStr, autoStr)
            if (selectFileName != "" && A_LoopFileName = selectFileName)
                selRow := rowNum
        }
    }
    if (selRow > 0) {
        LV_Modify(selRow, "Select Focus Vis")
        g_seSelectedSavedIdx := selRow
    }
    GuiControl, SpecialEventMgr:+Redraw, se_SavedLV
    SpecialEventMgr_FitSavedCols()
    SpecialEventMgr_SyncCatalogSavedIndicators()

    if (selRow > 0)
        SpecialEventMgr_LoadSavedByIndex(selRow, true)
    else
        Gosub, SpecialEventMgr_OnNew
}

SpecialEventMgr_OnSavedLV:
    if (A_GuiEvent = "Normal") {
        row := A_EventInfo + 0
        if (row && IsObject(g_seActiveItems) && row >= 1 && row <= g_seActiveItems.Length())
            SpecialEventMgr_LoadSavedByIndex(row, true)
    } else if (A_GuiEvent = "K") {
        vk := A_EventInfo + 0
        if (vk = 33 || vk = 34 || vk = 35 || vk = 36 || vk = 38 || vk = 40)
            SetTimer, SpecialEventMgr_SyncSavedAfterKey, -15
    }
return

SpecialEventMgr_SyncSavedAfterKey:
    Gui, SpecialEventMgr:Default
    Gui, SpecialEventMgr:ListView, se_SavedLV
    row := LV_GetNext(0, "F")
    if (row > 0 && row != g_seSelectedSavedIdx && IsObject(g_seActiveItems) && row <= g_seActiveItems.Length())
        SpecialEventMgr_LoadSavedByIndex(row, true)
return

SpecialEventMgr_OnCatalogLV:
    if (A_GuiEvent = "Normal") {
        row := A_EventInfo + 0
        if (row && IsObject(g_seCatalogFiltered) && row >= 1 && row <= g_seCatalogFiltered.Length())
            SpecialEventMgr_SelectCatalogRow(row)
    } else if (A_GuiEvent = "K") {
        vk := A_EventInfo + 0
        if (vk = 33 || vk = 34 || vk = 35 || vk = 36 || vk = 38 || vk = 40)
            SetTimer, SpecialEventMgr_SyncCatalogAfterKey, -15
    }
return

SpecialEventMgr_SyncCatalogAfterKey:
    Gui, SpecialEventMgr:Default
    Gui, SpecialEventMgr:ListView, se_CatalogLV
    row := LV_GetNext(0, "F")
    if (row > 0 && row != g_seSelectedCatalogIdx && IsObject(g_seCatalogFiltered) && row <= g_seCatalogFiltered.Length())
        SpecialEventMgr_SelectCatalogRow(row)
return

SpecialEventMgr_SelectCatalogRow(row) {
    global g_seCatalogFiltered, g_seActiveItems, g_seSelectedCatalogIdx, g_seSelectedSavedIdx
    global g_seEditingOldPath, g_seCurrentGroupId, g_seCurrentIsPermanent

    if (!IsObject(g_seCatalogFiltered) || row < 1 || row > g_seCatalogFiltered.Length())
        return
    grp := g_seCatalogFiltered[row]
    g_seSelectedCatalogIdx := row

    ; If this MissionGroupId already has a saved .sevt, open it for editing instead of creating a duplicate
    if (IsObject(g_seActiveItems)) {
        for sIdx, item in g_seActiveItems {
            if (item.gid != "" && item.gid = grp.id) {
                Gui, SpecialEventMgr:Default
                Gui, SpecialEventMgr:ListView, se_SavedLV
                LV_Modify(0, "-Select -Focus")
                LV_Modify(sIdx, "Select Focus Vis")
                SpecialEventMgr_LoadSavedByIndex(sIdx, false)
                SpecialEventMgr_RenderEventDetail(grp)
                return
            }
        }
    }

    Gui, SpecialEventMgr:Default
    Gui, SpecialEventMgr:ListView, se_SavedLV
    LV_Modify(0, "-Select -Focus")

    g_seSelectedSavedIdx := 0
    g_seEditingOldPath := ""
    g_seCurrentGroupId := grp.id
    g_seCurrentIsPermanent := grp.isPermanent ? 1 : 0
    GuiControl, SpecialEventMgr:Disable, se_ResetClaimsBtn
    GuiControl, SpecialEventMgr:Disable, se_DeleteBtn
    GuiControl, SpecialEventMgr:+c6CC644, se_ModeText
    GuiControl, SpecialEventMgr:, se_ModeText, New event (unsaved)
    GuiControl, SpecialEventMgr:MoveDraw, se_ModeText
    GuiControl, SpecialEventMgr:, se_SaveBtn, Save Event

    SpecialEventMgr_ApplyCatalogDefaults(grp)
    SpecialEventMgr_RenderEventDetail(grp)
}

SpecialEventMgr_SetExpiryControls(dateFmt, timeFmt) {
    GuiControl, SpecialEventMgr:-g, se_ExpiryDate
    GuiControl, SpecialEventMgr:-g, se_ExpiryTime
    GuiControl, SpecialEventMgr:, se_ExpiryDate, % dateFmt
    GuiControl, SpecialEventMgr:, se_ExpiryTime, % timeFmt
    GuiControl, SpecialEventMgr:+gSpecialEventMgr_UpdateEndDatePreview, se_ExpiryDate
    GuiControl, SpecialEventMgr:+gSpecialEventMgr_UpdateEndDatePreview, se_ExpiryTime
}

SpecialEventMgr_GetCurrentGroupObj() {
    global g_seCatalogFiltered, g_seSelectedCatalogIdx, g_seCurrentGroupId
    if (IsObject(g_seCatalogFiltered) && g_seSelectedCatalogIdx >= 1 && g_seSelectedCatalogIdx <= g_seCatalogFiltered.Length()) {
        grp := g_seCatalogFiltered[g_seSelectedCatalogIdx]
        if (g_seCurrentGroupId = "" || grp.id = g_seCurrentGroupId)
            return grp
    }
    if (g_seCurrentGroupId != "") {
        cat := SpecialEvent_LoadMissionsLocaleCatalog()
        if (IsObject(cat.byId) && cat.byId.HasKey(g_seCurrentGroupId))
            return cat.byId[g_seCurrentGroupId]
    }
    return ""
}

SpecialEventMgr_PolicyIndex(policyKey) {
    v := SpecialEvent_NormalizeClaimPolicy(policyKey)
    if (v = "valuable")
        return 2
    if (v = "any")
        return 3
    return 1
}

SpecialEventMgr_PolicyKeyFromIndex(idx) {
    idx := idx + 0
    if (idx = 2)
        return "valuable"
    if (idx = 3)
        return "any"
    return "all_ready"
}

SpecialEventMgr_FormatPolicyShort(policyKey, isLegacy := false) {
    if (isLegacy)
        return "Legacy"
    v := SpecialEvent_NormalizeClaimPolicy(policyKey)
    if (v = "valuable")
        return "Valuable"
    if (v = "any")
        return "Any"
    return "All"
}

SpecialEventMgr_PolicyLabel(policyKey) {
    v := SpecialEvent_NormalizeClaimPolicy(policyKey)
    if (v = "valuable")
        return "As soon as Pack, Hourglass or Shinedust is ready"
    if (v = "any")
        return "As soon as any reward is ready"
    return "When all completable missions are ready"
}

SpecialEventMgr_GetBattleCapValue() {
    global se_BattleCap, g_seBattleCapOpts
    if (!IsObject(g_seBattleCapOpts) || g_seBattleCapOpts.Length() = 0)
        return 0
    GuiControlGet, idx, SpecialEventMgr:, se_BattleCap
    idx := idx + 0
    if (idx < 2 || idx > g_seBattleCapOpts.Length())
        return 0
    v := g_seBattleCapOpts[idx]
    return (v = "All" || (v + 0) <= 0) ? 0 : (v + 0)
}

SpecialEventMgr_SyncBattleCapControl(grp, isLegacy := false, battleY := -1, setCap := "") {
    global g_seBattleCapOpts, g_seBattleCapGroupId
    showBattle := (!isLegacy && IsObject(grp) && grp.hasBattleMissions)
    curGid := (IsObject(grp)) ? grp.id : ""
    if (setCap != "") {
        wantCap := (setCap + 0 > 0) ? (setCap + 0) : 0
    } else if (curGid != "" && curGid = g_seBattleCapGroupId) {
        wantCap := SpecialEventMgr_GetBattleCapValue()
    } else {
        wantCap := 0
    }
    opts := showBattle ? SpecialEvent_BuildBattleCapOptions(grp, wantCap) : []
    g_seBattleCapOpts := opts
    g_seBattleCapGroupId := curGid
    showCap := (showBattle && opts.Length() > 1)
    if (showCap) {
        listStr := ""
        chooseIdx := 1
        for i, v in opts {
            listStr .= (i > 1 ? "|" : "") . v
            if (wantCap > 0 && v != "All" && (v + 0) = wantCap)
                chooseIdx := i
        }
        GuiControl, SpecialEventMgr:, se_BattleCap, % "|" . listStr
        GuiControl, SpecialEventMgr:Choose, se_BattleCap, %chooseIdx%
    } else {
        GuiControl, SpecialEventMgr:, se_BattleCap, % "|All"
        GuiControl, SpecialEventMgr:Choose, se_BattleCap, 1
    }
    if (battleY >= 0) {
        lblY := battleY + 2
        ddlY := battleY - 2
        GuiControl, SpecialEventMgr:MoveDraw, se_BattleCapLbl, y%lblY%
        GuiControl, SpecialEventMgr:MoveDraw, se_BattleCap, y%ddlY%
    }
    capCmd := showCap ? "Show" : "Hide"
    GuiControlGet, btChk, SpecialEventMgr:, se_AutoBattle
    enCmd := (showCap && btChk) ? "Enable" : "Disable"
    lblCol := (showCap && btChk) ? "D0D0D0" : "5C6370"
    GuiControl, SpecialEventMgr:+c%lblCol%, se_BattleCapLbl
    GuiControl, SpecialEventMgr:MoveDraw, se_BattleCapLbl
    GuiControl, SpecialEventMgr:%capCmd%, se_BattleCapLbl
    GuiControl, SpecialEventMgr:%capCmd%, se_BattleCap
    GuiControl, SpecialEventMgr:%enCmd%, se_BattleCap
}

SpecialEventMgr_SetPolicy(policyKey, grp := "", isLegacy := false, autoWp := "", autoThanks := "", claimGiftBox := "", autoBattle := "", autoWishlist := "", autoAcc := "", autoBattleMax := "") {
    policy := SpecialEvent_NormalizeClaimPolicy(policyKey)
    idx := SpecialEventMgr_PolicyIndex(policy)

    GuiControl, SpecialEventMgr:-g, se_ClaimPolicy
    GuiControl, SpecialEventMgr:Choose, se_ClaimPolicy, %idx%
    GuiControl, SpecialEventMgr:+gSpecialEventMgr_OnPolicyChanged, se_ClaimPolicy

    showGift := (!isLegacy && IsObject(grp) && (grp.hasGiftRewards ? true : false))
    showWp := (!isLegacy && IsObject(grp) && grp.hasWpMissions)
    showThanks := (!isLegacy && IsObject(grp) && grp.hasThanksMissions)
    showBattle := (!isLegacy && IsObject(grp) && grp.hasBattleMissions)
    showWishlist := (!isLegacy && IsObject(grp) && grp.hasWishlistMissions)
    showAcc := (!isLegacy && IsObject(grp) && grp.hasAccessoriesMissions)

    polCmd := isLegacy ? "Disable" : "Enable"
    giftCmd := showGift ? "Show" : "Hide"
    wpCmd := showWp ? "Show" : "Hide"
    thanksCmd := showThanks ? "Show" : "Hide"
    battleCmd := showBattle ? "Show" : "Hide"
    wishlistCmd := showWishlist ? "Show" : "Hide"
    accCmd := showAcc ? "Show" : "Hide"
    visCnt := (showGift ? 1 : 0) + (showWp ? 1 : 0) + (showThanks ? 1 : 0) + (showBattle ? 1 : 0) + (showWishlist ? 1 : 0) + (showAcc ? 1 : 0)
    step := (visCnt >= 6) ? 16 : (visCnt >= 5 ? 19 : 22)
    cbH := (visCnt >= 6) ? 16 : 18
    optY := (visCnt >= 6) ? 484 : (visCnt >= 5 ? 486 : 488)
    giftY := optY
    if (showGift)
        optY += step
    wpY := optY
    if (showWp)
        optY += step
    thanksY := optY
    if (showThanks)
        optY += step
    battleY := optY
    if (showBattle)
        optY += step
    wishlistY := optY
    if (showWishlist)
        optY += step
    accY := optY

    GuiControl, SpecialEventMgr:%polCmd%, se_ClaimPolicy
    GuiControl, SpecialEventMgr:%polCmd%, se_ResetBtn

    GuiControl, SpecialEventMgr:MoveDraw, se_ClaimGiftBox, y%giftY% h%cbH%
    if (claimGiftBox != "")
        GuiControl, SpecialEventMgr:, se_ClaimGiftBox, % (showGift && (claimGiftBox + 0)) ? 1 : 0
    else if (!showGift)
        GuiControl, SpecialEventMgr:, se_ClaimGiftBox, 0
    GuiControl, SpecialEventMgr:%giftCmd%, se_ClaimGiftBox

    GuiControl, SpecialEventMgr:MoveDraw, se_AutoWonderPick, y%wpY% h%cbH%
    if (autoWp != "")
        GuiControl, SpecialEventMgr:, se_AutoWonderPick, % (showWp && (autoWp + 0)) ? 1 : 0
    else if (!showWp)
        GuiControl, SpecialEventMgr:, se_AutoWonderPick, 0
    GuiControl, SpecialEventMgr:%wpCmd%, se_AutoWonderPick

    GuiControl, SpecialEventMgr:MoveDraw, se_AutoSendThanks, y%thanksY% h%cbH%
    if (autoThanks != "")
        GuiControl, SpecialEventMgr:, se_AutoSendThanks, % (showThanks && (autoThanks + 0)) ? 1 : 0
    else if (!showThanks)
        GuiControl, SpecialEventMgr:, se_AutoSendThanks, 0
    GuiControl, SpecialEventMgr:%thanksCmd%, se_AutoSendThanks

    GuiControl, SpecialEventMgr:MoveDraw, se_AutoBattle, y%battleY% h%cbH%
    if (autoBattle != "")
        GuiControl, SpecialEventMgr:, se_AutoBattle, % (showBattle && (autoBattle + 0)) ? 1 : 0
    else if (!showBattle)
        GuiControl, SpecialEventMgr:, se_AutoBattle, 0
    GuiControl, SpecialEventMgr:%battleCmd%, se_AutoBattle
    SpecialEventMgr_SyncBattleCapControl(grp, isLegacy, battleY, autoBattleMax)

    GuiControl, SpecialEventMgr:MoveDraw, se_AutoWishlist, y%wishlistY% h%cbH%
    if (autoWishlist != "")
        GuiControl, SpecialEventMgr:, se_AutoWishlist, % (showWishlist && (autoWishlist + 0)) ? 1 : 0
    else if (!showWishlist)
        GuiControl, SpecialEventMgr:, se_AutoWishlist, 0
    GuiControl, SpecialEventMgr:%wishlistCmd%, se_AutoWishlist

    GuiControl, SpecialEventMgr:MoveDraw, se_AutoAccessories, y%accY% h%cbH%
    if (autoAcc != "")
        GuiControl, SpecialEventMgr:, se_AutoAccessories, % (showAcc && (autoAcc + 0)) ? 1 : 0
    else if (!showAcc)
        GuiControl, SpecialEventMgr:, se_AutoAccessories, 0
    GuiControl, SpecialEventMgr:%accCmd%, se_AutoAccessories

    SpecialEventMgr_RefreshReachability(grp, isLegacy, true)
}

SpecialEventMgr_LoadSavedByIndex(row, syncCatalog := true) {
    global g_seActiveItems, g_seCatalogFiltered, g_seSelectedSavedIdx, g_seSelectedCatalogIdx
    global g_seEditingOldPath, g_seCurrentGroupId, g_seCurrentIsPermanent

    if (!IsObject(g_seActiveItems) || row < 1 || row > g_seActiveItems.Length())
        return
    item := g_seActiveItems[row]
    g_seSelectedSavedIdx := row
    g_seEditingOldPath := item.path
    g_seCurrentGroupId := item.gid
    g_seCurrentIsPermanent := item.isPerm ? 1 : 0

    GuiControl, SpecialEventMgr:Enable, se_ResetClaimsBtn
    GuiControl, SpecialEventMgr:Enable, se_DeleteBtn
    GuiControl, SpecialEventMgr:+cE5C07B, se_ModeText
    GuiControl, SpecialEventMgr:, se_ModeText, % "Editing: " . item.fileName
    GuiControl, SpecialEventMgr:MoveDraw, se_ModeText
    GuiControl, SpecialEventMgr:, se_SaveBtn, Save Changes

    claimPolicy := SpecialEvent_ReadClaimPolicy(item.path)
    autoWp := SpecialEvent_ReadAutoWonderPick(item.path)
    autoThanks := SpecialEvent_ReadAutoSendThanks(item.path)
    autoBattle := SpecialEvent_ReadAutoBattle(item.path)
    autoBattleMax := autoBattle ? SpecialEvent_ReadAutoBattleMaxPerRun(item.path) : 0
    autoWishlist := SpecialEvent_ReadAutoWishlist(item.path)
    autoAcc := SpecialEvent_ReadAutoAccessories(item.path)
    claimGift := SpecialEvent_ReadClaimGiftBox(item.path)

    tRaw := item.time
    tFmt := (StrLen(tRaw) = 6) ? (SubStr(tRaw, 1, 2) . ":" . SubStr(tRaw, 3, 2) . ":" . SubStr(tRaw, 5, 2)) : "05:59:59"
    dFmt := (!item.isPerm && RegExMatch(item.date, "^\d{8}$")) ? SpecialEventMgr_FormatDateEu(item.date) : ""

    GuiControl, SpecialEventMgr:, se_EventName, % item.name
    SpecialEventMgr_SetExpiryControls(dFmt, tFmt)

    detailGrp := ""
    if (syncCatalog) {
        if (item.gid != "") {
            cIdx := SpecialEventMgr_FindCatalogIdxById(item.gid)
            if (cIdx = 0) {
                GuiControlGet, curFlt, SpecialEventMgr:, se_CatalogFilter
                if (curFlt != "") {
                    GuiControl, SpecialEventMgr:-g, se_CatalogFilter
                    GuiControl, SpecialEventMgr:, se_CatalogFilter,
                    GuiControl, SpecialEventMgr:+gSpecialEventMgr_OnFilterChanged, se_CatalogFilter
                }
                SpecialEventMgr_PopulateCatalogLV("", item.gid)
                cIdx := SpecialEventMgr_FindCatalogIdxById(item.gid)
            } else {
                Gui, SpecialEventMgr:Default
                Gui, SpecialEventMgr:ListView, se_CatalogLV
                LV_Modify(0, "-Select -Focus")
                LV_Modify(cIdx, "Select Focus Vis")
                g_seSelectedCatalogIdx := cIdx
            }
            if (cIdx > 0 && IsObject(g_seCatalogFiltered) && cIdx <= g_seCatalogFiltered.Length()) {
                detailGrp := g_seCatalogFiltered[cIdx]
                SpecialEventMgr_RenderEventDetail(detailGrp)
            } else {
                cat := SpecialEvent_LoadMissionsLocaleCatalog()
                if (IsObject(cat.byId) && cat.byId.HasKey(item.gid)) {
                    detailGrp := cat.byId[item.gid]
                    SpecialEventMgr_RenderEventDetail(detailGrp)
                } else {
                    SpecialEventMgr_RenderLegacyDetail(item)
                }
            }
        } else {
            Gui, SpecialEventMgr:Default
            Gui, SpecialEventMgr:ListView, se_CatalogLV
            LV_Modify(0, "-Select -Focus")
            g_seSelectedCatalogIdx := 0
            SpecialEventMgr_RenderLegacyDetail(item)
        }
    } else {
        detailGrp := SpecialEventMgr_GetCurrentGroupObj()
    }
    isLegacy := (item.gid = "")
    SpecialEventMgr_SetPolicy(claimPolicy, detailGrp, isLegacy, autoWp, autoThanks, claimGift, autoBattle, autoWishlist, autoAcc, autoBattleMax)
    SpecialEventMgr_UpdateEndDatePreview()
}

SpecialEventMgr_FindCatalogIdxById(gid) {
    global g_seCatalogFiltered
    if (gid = "" || !IsObject(g_seCatalogFiltered))
        return 0
    for idx, grp in g_seCatalogFiltered {
        if (grp.id = gid)
            return idx
    }
    return 0
}

SpecialEventMgr_JoinInline(arr, sep := "  ·  ") {
    out := ""
    if (!IsObject(arr))
        return ""
    for _, v in arr {
        if (v != "")
            out .= (out = "" ? "" : sep) . v
    }
    return out
}

SpecialEventMgr_CompactNumberRange(lbl) {
    if (RegExMatch(lbl, "^(.*?\()(\d+(?:\s*,\s*\d+){3,})(\))$", m)) {
        nums := []
        Loop, Parse, m2, `,
        {
            n := Trim(A_LoopField)
            if (n != "")
                nums.Push(n)
        }
        if (nums.Length() >= 4)
            return m1 . nums[1] . "–" . nums[nums.Length()] . ", " . nums.Length() . "x" . m3
    }
    return lbl
}

SpecialEventMgr_CleanMissionLabel(rawLine) {
    s := Trim(rawLine)
    if (SubStr(s, 1, 2) = "- ")
        s := SubStr(s, 3)
    s := Trim(s)
    s := RegExReplace(s, "\s*\(\d+\s+missions\)$", "")
    s := RegExReplace(s, "\s*\(\d+x\)$", "")
    s := StrReplace(s, "Open booster packs:", "Open packs:")
    s := StrReplace(s, "Open expansion packs:", "Open exp. packs:")
    s := StrReplace(s, "Participate in battles:", "Battles:")
    s := StrReplace(s, "Share wishlist/missing card:", "Share wishlist:")
    s := StrReplace(s, "different promo cards from this event", "event promo cards")
    s := StrReplace(s, " from this event", "")
    s := RegExReplace(s, "(\d)x$", "$1")
    if (RegExMatch(s, "^([^:]+):\s*(.+)$", pm))
        s := Trim(pm1) . " (" . Trim(pm2) . ")"
    return SpecialEventMgr_CompactNumberRange(s)
}

SpecialEventMgr_SplitMissionSummaryLine(rawLine, ByRef outMissionRaw, ByRef outRewardRaw) {
    pos := InStr(rawLine, " => ")
    if (pos > 0) {
        outMissionRaw := SubStr(rawLine, 1, pos - 1)
        outRewardRaw := Trim(SubStr(rawLine, pos + 4))
    } else {
        outMissionRaw := rawLine
        outRewardRaw := ""
    }
}

SpecialEventMgr_FormatMissionReward(rawRewards) {
    rw := Trim(rawRewards)
    if (rw = "")
        return "-"
    tokens := []
    Loop, Parse, rw, `,
    {
        rawTok := Trim(A_LoopField)
        if (rawTok = "")
            continue
        fmtTok := SpecialEventMgr_FormatRewardToken(rawTok)
        if (fmtTok != "")
            tokens.Push(fmtTok)
    }
    if (tokens.Length() = 0)
        return "-"
    isMulti := (tokens.Length() >= 2)
    out := ""
    for _, tok in tokens {
        tok := RegExReplace(tok, "\bShop Tickets?$", "Shop Tkt")
        tok := RegExReplace(tok, "\bPremium Tickets?$", "Prem. Tkt")
        tok := RegExReplace(tok, "\bEvent Tickets?$", "Event Tkt")
        if (isMulti) {
            tok := RegExReplace(tok, "\bShinedust$", "Dust")
            tok := RegExReplace(tok, "\bGift Packs?$", "Gift")
            tok := RegExReplace(tok, "\bAccessories$", "Acc.")
            tok := RegExReplace(tok, "\bAccessory$", "Acc.")
            tok := RegExReplace(tok, "\bPromo Cards?$", "Promo")
            tok := RegExReplace(tok, "\bTrainer Cards?$", "Trainer")
        }
        out .= (out = "" ? "" : ", ") . tok
    }
    return (out != "") ? out : "-"
}

SpecialEventMgr_IsValuableRewardText(rewardText) {
    return RegExMatch(rewardText, "i)(Pack HG|Gift|Shinedust|Dust|Promo|Wonder HG|Elite Deck|Trainer)") ? true : false
}

SpecialEventMgr_GetDeleteMethod(deleteMethod := "") {
    global botConfig
    if (deleteMethod != "")
        return deleteMethod
    return IsObject(botConfig) ? Trim(botConfig.get("deleteMethod")) : ""
}

SpecialEventMgr_MissionBotInfo(lbl, autoWp := -1, autoThanks := -1, autoBattle := -1, deleteMethod := "", autoWishlist := -1, autoAcc := -1) {
    method := SpecialEventMgr_GetDeleteMethod(deleteMethod)
    isCreateBots := (method = "Create Bots (13P)")
    if (RegExMatch(lbl, "i)^(Log in|Week \d+ log in)\b"))
        return {tag: "✓ Auto", state: "ok"}
    if (RegExMatch(lbl, "i)^Set wishlisted cards\b")) {
        if (isCreateBots)
            return {tag: "○ 13P off", state: "off"}
        return (autoWishlist = -1) ? {tag: "○ Wishlist off", state: "off"} : (autoWishlist ? {tag: "✓ Wishlist", state: "ok"} : {tag: "○ Wishlist off", state: "off"})
    }
    if (RegExMatch(lbl, "i)^(Apply card sleeves|Apply a playmat)\b")) {
        if (isCreateBots)
            return {tag: "○ 13P off", state: "off"}
        return (autoAcc = -1) ? {tag: "○ Deck acc off", state: "off"} : (autoAcc ? {tag: "✓ Deck acc", state: "ok"} : {tag: "○ Deck acc off", state: "off"})
    }
    if (RegExMatch(lbl, "i)^Wonder pick\b")) {
        if (isCreateBots)
            return {tag: "○ 13P off", state: "off"}
        return (autoWp = -1) ? {tag: "○ WP off", state: "off"} : (autoWp ? {tag: "✓ WP", state: "ok"} : {tag: "○ WP off", state: "off"})
    }
    if (RegExMatch(lbl, "i)^Send thanks\b")) {
        if (isCreateBots)
            return {tag: "○ 13P off", state: "off"}
        return (autoThanks = -1) ? {tag: "○ Thanks off", state: "off"} : (autoThanks ? {tag: "✓ Thanks", state: "ok"} : {tag: "○ Thanks off", state: "off"})
    }
    if (RegExMatch(lbl, "i)^(Battles|Participate in battles|Participate in solo|Win solo battles|Solo battle with rental deck|Solo battle points)\b")) {
        if (isCreateBots)
            return {tag: "○ 13P off", state: "off"}
        return (autoBattle = -1) ? {tag: "○ Battle off", state: "off"} : (autoBattle ? {tag: "✓ Battle", state: "ok"} : {tag: "○ Battle off", state: "off"})
    }
    if (RegExMatch(lbl, "i)^(Open |Collect |Card collection)\b"))
        return isCreateBots ? {tag: "○ Pack only", state: "off"} : {tag: "✓ Pack", state: "ok"}
    if (RegExMatch(lbl, "i)^Register friends\b"))
        return (method = "Inject Wonderpick 96P+") ? {tag: "✓ 96P+", state: "ok"} : {tag: "○ 96P+ only", state: "off"}
    if (RegExMatch(lbl, "i)^(Reach player level|Obtain flair|Edit a deck)\b"))
        return {tag: "✓ Passive", state: "passive"}
    return {tag: "✕ Manual", state: "no"}
}

SpecialEventMgr_MissionBotTag(lbl, autoWp := -1, autoThanks := -1, autoBattle := -1, deleteMethod := "", autoWishlist := -1, autoAcc := -1) {
    return SpecialEventMgr_MissionBotInfo(lbl, autoWp, autoThanks, autoBattle, deleteMethod, autoWishlist, autoAcc).tag
}

SpecialEventMgr_StateColorBgr(state) {
    if (state = "ok")
        return Ui_RgbToBgr(0x4ADE80)
    if (state = "passive")
        return Ui_RgbToBgr(0x56B6C2)
    if (state = "off")
        return Ui_RgbToBgr(0xE5C07B)
    if (state = "no")
        return Ui_RgbToBgr(0xE06C75)
    return Ui_RgbToBgr(0x9AA0A6)
}

SpecialEventMgr_ApplyMissionsCellColors(rowMetas, wpChk := 0, thChk := 0, btChk := 0, wlChk := 0, accChk := 0) {
    global g_seMissionsLVHwnd
    if (!g_seMissionsLVHwnd)
        return
    if (!IsObject(rowMetas) || rowMetas.Length() = 0) {
        Ui_SetListViewCellColors(g_seMissionsLVHwnd, "")
        return
    }
    cellColors := {}
    method := SpecialEventMgr_GetDeleteMethod("")
    for idx, meta in rowMetas {
        if (!IsObject(meta))
            continue
        phaseRgb := (meta.part = "Bonus") ? 0xE5C07B : 0x8FA3BF
        rowCols := {}
        rowCols[0] := Ui_RgbToBgr(phaseRgb)
        if (meta.type = "kind") {
            info := SpecialEventMgr_MissionBotInfo(meta.lbl, wpChk, thChk, btChk, method, wlChk, accChk)
            missionRgb := (info.state = "ok" || info.state = "passive") ? 0xF2F4F8 : 0x7C8492
            rowCols[1] := Ui_RgbToBgr(missionRgb)
            rwRgb := (meta.reward = "" || meta.reward = "-") ? 0x6B7280 : (meta.valuable ? 0xF5D07A : 0x9AA0A6)
            rowCols[2] := Ui_RgbToBgr(rwRgb)
            rowCols[3] := SpecialEventMgr_StateColorBgr(info.state)
        } else if (meta.state != "") {
            rowCols[1] := Ui_RgbToBgr(0x9AA0A6)
            rowCols[2] := Ui_RgbToBgr(0x6B7280)
            rowCols[3] := SpecialEventMgr_StateColorBgr(meta.state)
        }
        cellColors[idx] := rowCols
    }
    Ui_SetListViewCellColors(g_seMissionsLVHwnd, cellColors)
}

SpecialEventMgr_SetSectionHdrPos(hdr, yPos, show := true) {
    if (!IsObject(hdr))
        return
    cmd := show ? "Show" : "Hide"
    if (hdr.txt) {
        GuiControl, SpecialEventMgr:MoveDraw, % hdr.txt, y%yPos%
        GuiControl, SpecialEventMgr:%cmd%, % hdr.txt
    }
    if (hdr.rule) {
        ruleY := yPos + 7
        GuiControl, SpecialEventMgr:MoveDraw, % hdr.rule, y%ruleY%
        GuiControl, SpecialEventMgr:%cmd%, % hdr.rule
    }
}

SpecialEventMgr_LayoutDetailBlocks(msH := 0) {
    global g_seMsHdr, g_seMilestonesChipHwnd, g_seMissionsHdr
    if (msH <= 0) {
        SpecialEventMgr_SetSectionHdrPos(g_seMsHdr, 156, false)
        GuiControl, SpecialEventMgr:Hide, se_MsProgressText
        if (g_seMilestonesChipHwnd)
            GuiControl, SpecialEventMgr:Hide, %g_seMilestonesChipHwnd%
        SpecialEventMgr_SetSectionHdrPos(g_seMissionsHdr, 156, true)
        GuiControl, SpecialEventMgr:MoveDraw, se_MissionsLV, y173 h164
    } else {
        SpecialEventMgr_SetSectionHdrPos(g_seMsHdr, 156, true)
        msDispH := (msH <= 26) ? 26 : 50
        if (g_seMilestonesChipHwnd) {
            GuiControl, SpecialEventMgr:MoveDraw, %g_seMilestonesChipHwnd%, y174 h%msDispH%
            GuiControl, SpecialEventMgr:Show, %g_seMilestonesChipHwnd%
        }
        missHdrY := 174 + msDispH + 6
        missLvY := missHdrY + 17
        missLvH := 337 - missLvY
        SpecialEventMgr_SetSectionHdrPos(g_seMissionsHdr, missHdrY, true)
        GuiControl, SpecialEventMgr:MoveDraw, se_MissionsLV, y%missLvY% h%missLvH%
    }
    SpecialEventMgr_FitMissionsCols()
}

SpecialEventMgr_ExtractMilestonesRaw(grp) {
    if (!IsObject(grp) || !IsObject(grp.summaryLines))
        return ""
    for _, line in grp.summaryLines {
        if (SubStr(line, 1, 12) = "Milestones: ")
            return Trim(SubStr(line, 13))
    }
    return ""
}

SpecialEventMgr_ParseMilestoneData(rawMilestones) {
    steps := []
    msGroups := []
    msByRw := {}
    if (rawMilestones = "")
        return {steps: steps, groups: msGroups}
    Loop, Parse, rawMilestones, |
    {
        seg := Trim(A_LoopField)
        if (RegExMatch(seg, "^(\d+):\s*(.+)$", mm)) {
            cnt := mm1 + 0
            steps.Push(cnt)
            rwTxt := SpecialEventMgr_FormatRewardToken(mm2)
            if (!msByRw.HasKey(rwTxt)) {
                grpEntry := {reward: rwTxt, counts: []}
                msByRw[rwTxt] := grpEntry
                msGroups.Push(grpEntry)
            }
            msByRw[rwTxt].counts.Push(cnt)
        } else if (seg != "") {
            grpEntry := {reward: SpecialEventMgr_FormatRewardToken(seg), counts: []}
            msGroups.Push(grpEntry)
        }
    }
    return {steps: steps, groups: msGroups}
}

SpecialEventMgr_ComputeReachability(grp, autoWp := 0, autoThanks := 0, autoBattle := 0, deleteMethod := "", autoWishlist := 0, autoAcc := 0) {
    method := SpecialEventMgr_GetDeleteMethod(deleteMethod)
    isCreateBots := (method = "Create Bots (13P)")
    isPackMode := (method = "" || method = "Inject 13P+" || method = "Inject Wonderpick 96P+")
    isFriendMode := (method = "Inject Wonderpick 96P+")
    tot := 0
    reach := 0
    if (IsObject(grp) && IsObject(grp.missionsByKind)) {
        for kind, arr in grp.missionsByKind {
            if (!IsObject(arr))
                continue
            cnt := arr.Length()
            tot += cnt
            if (kind = "login" || kind = "passive")
                reach += cnt
            else if ((kind = "pack" || kind = "collect") && isPackMode)
                reach += cnt
            else if (kind = "friend" && isFriendMode)
                reach += cnt
            else if (kind = "wp" && !isCreateBots && autoWp)
                reach += cnt
            else if (kind = "thanks" && !isCreateBots && autoThanks)
                reach += cnt
            else if ((kind = "battle_play" || kind = "battle_win" || kind = "battle_rental" || kind = "battle_rental_win" || kind = "battle_points") && !isCreateBots && autoBattle)
                reach += cnt
            else if (kind = "wishlist" && !isCreateBots && autoWishlist)
                reach += cnt
            else if ((kind = "sleeves" || kind = "playmat") && !isCreateBots && autoAcc)
                reach += cnt
        }
    }
    rawMs := SpecialEventMgr_ExtractMilestonesRaw(grp)
    parsed := SpecialEventMgr_ParseMilestoneData(rawMs)
    msTot := parsed.steps.Length()
    msReach := 0
    if (tot > 0 && msTot > 0) {
        for _, stepCnt in parsed.steps {
            if (reach >= stepCnt)
                msReach++
        }
    }
    return {total: tot, reachable: reach, msTotal: msTot, msReach: msReach, rawMilestones: rawMs}
}

SpecialEventMgr_ReadActionCheckboxes(ByRef outWp, ByRef outThanks, ByRef outBattle, ByRef outWishlist := "", ByRef outAcc := "") {
    GuiControlGet, outWp, SpecialEventMgr:, se_AutoWonderPick
    GuiControlGet, outThanks, SpecialEventMgr:, se_AutoSendThanks
    GuiControlGet, outBattle, SpecialEventMgr:, se_AutoBattle
    GuiControlGet, outWishlist, SpecialEventMgr:, se_AutoWishlist
    GuiControlGet, outAcc, SpecialEventMgr:, se_AutoAccessories
    outWp := outWp ? 1 : 0
    outThanks := outThanks ? 1 : 0
    outBattle := outBattle ? 1 : 0
    outWishlist := outWishlist ? 1 : 0
    outAcc := outAcc ? 1 : 0
}

SpecialEventMgr_RefreshReachability(grp := "", isLegacy := false, updateRows := true) {
    global g_seMissionRowMeta, g_seMilestonesChipHwnd
    if (isLegacy || !IsObject(grp) || !updateRows)
        return
    SpecialEventMgr_ReadActionCheckboxes(wpChk, thChk, btChk, wlChk, accChk)
    info := SpecialEventMgr_ComputeReachability(grp, wpChk, thChk, btChk, "", wlChk, accChk)
    reachForMs := (info.total > 0) ? info.reachable : -1
    if (g_seMilestonesChipHwnd) {
        msSteps := SpecialEventMgr_BuildMilestoneSteps(info.rawMilestones)
        msH := Ui_UpdateMilestoneBar(g_seMilestonesChipHwnd, 520, msSteps, reachForMs, "0B0C0E")
        SpecialEventMgr_UpdateMsProgressLabel(msSteps, reachForMs)
        SpecialEventMgr_LayoutDetailBlocks(msH)
    }
    if (!IsObject(g_seMissionRowMeta) || g_seMissionRowMeta.Length() = 0)
        return
    Gui, SpecialEventMgr:Default
    Gui, SpecialEventMgr:ListView, se_MissionsLV
    if (LV_GetCount() != g_seMissionRowMeta.Length())
        return
    GuiControl, SpecialEventMgr:-Redraw, se_MissionsLV
    method := SpecialEventMgr_GetDeleteMethod("")
    for idx, meta in g_seMissionRowMeta {
        if (meta.type = "kind") {
            botInfo := SpecialEventMgr_MissionBotInfo(meta.lbl, wpChk, thChk, btChk, method, wlChk, accChk)
            LV_Modify(idx, "Col4", botInfo.tag)
        }
    }
    SpecialEventMgr_ApplyMissionsCellColors(g_seMissionRowMeta, wpChk, thChk, btChk, wlChk, accChk)
    GuiControl, SpecialEventMgr:+Redraw, se_MissionsLV
}

SpecialEventMgr_FormatRewardToken(raw) {
    rw := Trim(raw)
    if (rw = "")
        return ""
    if (RegExMatch(rw, "^(\d+)x\s+Booster Pack \(Gift\)$", m))
        return m1 . ((m1 + 0) = 1 ? " Gift Pack" : " Gift Packs")
    if (RegExMatch(rw, "^(\d+)x\s+Pack HG$", m))
        return m1 . " Pack HG"
    if (RegExMatch(rw, "^(\d+)x\s+Wonder HG$", m))
        return m1 . " Wonder HG"
    if (RegExMatch(rw, "^(\d+)x\s+Trade HG$", m))
        return m1 . " Trade HG"
    if (RegExMatch(rw, "^(\d+)x\s+Promo Card$", m))
        return m1 . ((m1 + 0) = 1 ? " Promo Card" : " Promo Cards")
    if (RegExMatch(rw, "^(\d+)x\s+Accessory$", m))
        return m1 . ((m1 + 0) = 1 ? " Accessory" : " Accessories")
    if (RegExMatch(rw, "^(\d+)x\s+Emblem$", m))
        return m1 . ((m1 + 0) = 1 ? " Emblem" : " Emblems")
    if (RegExMatch(rw, "^(\d+)x\s+Event Ticket$", m))
        return m1 . ((m1 + 0) = 1 ? " Event Ticket" : " Event Tickets")
    if (RegExMatch(rw, "^(\d+)x\s+Elite/Theme Deck$", m))
        return m1 . ((m1 + 0) = 1 ? " Elite Deck" : " Elite Decks")
    if (RegExMatch(rw, "^(\d+)\s+Shinedust$", m))
        return RegExReplace(m1, "(\d)(?=(\d{3})+$)", "$1,") . " Shinedust"
    if (RegExMatch(rw, "^(\d+)\s+Shop Ticket\(s\)$", m))
        return m1 . ((m1 + 0) = 1 ? " Shop Ticket" : " Shop Tickets")
    if (RegExMatch(rw, "^(\d+)\s+Premium Ticket\(s\)$", m))
        return m1 . ((m1 + 0) = 1 ? " Premium Ticket" : " Premium Tickets")
    return RegExReplace(rw, "^(\d+)x\s+", "$1 ")
}

SpecialEventMgr_BuildRewardChips(rewardsLine) {
    goldChips := []
    otherChips := []
    if (rewardsLine != "") {
        Loop, Parse, rewardsLine, `,
        {
            rawTok := Trim(A_LoopField)
            if (rawTok = "")
                continue
            fmtTok := SpecialEventMgr_FormatRewardToken(rawTok)
            if (fmtTok = "")
                continue
            if (InStr(rawTok, "Booster Pack (Gift)") || InStr(rawTok, "Pack HG") || InStr(rawTok, "Wonder HG") || InStr(rawTok, "Shinedust")) {
                goldChips.Push({text: "★ " . fmtTok, bg: 0x262011, border: 0x8F6F28, fg: 0xF5D07A, bold: true})
            } else {
                otherChips.Push({text: fmtTok, bg: 0x161920, border: 0x2D3340, fg: 0xB8C0CC, bold: false})
            }
        }
    }
    chips := []
    for _, c in goldChips
        chips.Push(c)
    for _, c in otherChips
        chips.Push(c)
    if (chips.Length() = 0)
        chips.Push({text: "No reward metadata available", bg: 0x161920, border: 0x2D3340, fg: 0x80868E, bold: false})
    return chips
}

SpecialEventMgr_BuildMilestoneSteps(rawMilestones) {
    rawSteps := []
    sortKeys := ""
    if (rawMilestones = "")
        return rawSteps
    Loop, Parse, rawMilestones, |
    {
        seg := Trim(A_LoopField)
        if (!RegExMatch(seg, "^(\d+):\s*(.+)$", mm))
            continue
        cnt := mm1 + 0
        rwTxt := SpecialEventMgr_FormatRewardToken(mm2)
        isVal := RegExMatch(rwTxt, "i)(Pack HG|Wonder HG|Gift Pack|Shinedust|Promo Card|Elite Deck)") ? true : false
        idx := rawSteps.Length() + 1
        rawSteps.Push({step: cnt, reward: rwTxt, valuable: isVal})
        sortKeys .= Format("{:06d}", cnt) . "|" . idx . "`n"
    }
    if (rawSteps.Length() <= 1)
        return rawSteps
    Sort, sortKeys
    out := []
    compact := (rawSteps.Length() >= 4)
    Loop, Parse, sortKeys, `n, `r
    {
        if (p := InStr(A_LoopField, "|")) {
            idx := SubStr(A_LoopField, p + 1) + 0
            if (idx >= 1 && idx <= rawSteps.Length()) {
                entry := rawSteps[idx]
                if (compact)
                    entry.reward := RegExReplace(entry.reward, "i)\s*Shinedust$", " Dust")
                out.Push(entry)
            }
        }
    }
    return out
}

SpecialEventMgr_UpdateMsProgressLabel(msSteps, reachCount := -1) {
    if (!IsObject(msSteps) || msSteps.Length() = 0 || reachCount < 0) {
        GuiControl, SpecialEventMgr:Hide, se_MsProgressText
        return
    }
    totMs := msSteps.Length()
    maxStep := msSteps[totMs].step + 0
    unlocked := 0
    for _, s in msSteps {
        if (reachCount >= (s.step + 0))
            unlocked++
    }
    if (unlocked >= totMs) {
        col := "4ADE80"
        txt := reachCount . " / " . maxStep . " missions ✓"
    } else if (unlocked > 0) {
        col := "E5C07B"
        txt := reachCount . " / " . maxStep . " missions"
    } else {
        col := "E06C75"
        txt := reachCount . " / " . maxStep . " missions"
    }
    GuiControl, SpecialEventMgr:+c%col%, se_MsProgressText
    GuiControl, SpecialEventMgr:, se_MsProgressText, % txt
    GuiControl, SpecialEventMgr:Show, se_MsProgressText
    GuiControl, SpecialEventMgr:MoveDraw, se_MsProgressText
}

SpecialEventMgr_SetMissionsRows(rows) {
    GuiControl, SpecialEventMgr:-Redraw, se_MissionsLV
    Gui, SpecialEventMgr:Default
    Gui, SpecialEventMgr:ListView, se_MissionsLV
    LV_Delete()
    if (IsObject(rows)) {
        for _, r in rows
            LV_Add("", r.part, r.mission, r.reward, r.bot)
    }
    GuiControl, SpecialEventMgr:+Redraw, se_MissionsLV
    SpecialEventMgr_FitMissionsCols()
}

SpecialEventMgr_RenderEventDetail(grp) {
    global g_seMissionRowMeta, g_seRewardsChipHwnd, g_seMilestonesChipHwnd
    if (!IsObject(grp))
        return
    enStr := (grp.enTitle != "") ? grp.enTitle : grp.itTitle
    status := SpecialEvent_GetCatalogStatus(grp)

    if (status = "ACTIVE") {
        badge := "ACTIVE", bCol := "6CC644"
    } else if (status = "UPCOMING") {
        badge := "UPCOMING", bCol := "E5C07B"
    } else if (status = "PERMANENT") {
        badge := "PERMANENT", bCol := "56B6C2"
    } else if (status = "EXPIRED") {
        badge := "EXPIRED", bCol := "E06C75"
    } else {
        badge := "CATALOG", bCol := "9AA0A6"
    }

    locInfo := SpecialEventMgr_ClientLocaleInfo()
    locLine := ""
    if (locInfo.locale != "en_US" && IsObject(grp.titles) && grp.titles.HasKey(locInfo.locale)) {
        locTitle := grp.titles[locInfo.locale]
        if (locTitle != "" && locTitle != enStr) {
            StringUpper, codeUpper, % locInfo.code
            locLine := codeUpper . ": " . locTitle
        }
    }

    periodLine := ""
    rawMilestones := ""
    rewardsLine := ""
    curPart := "Main"
    hasWaveHeaders := false
    SpecialEventMgr_ReadActionCheckboxes(wpChk, thChk, btChk, wlChk, accChk)
    reachInfo := SpecialEventMgr_ComputeReachability(grp, wpChk, thChk, btChk, "", wlChk, accChk)
    g_seMissionRowMeta := []
    missionRows := []

    method := SpecialEventMgr_GetDeleteMethod("")
    if (IsObject(grp.summaryLines)) {
        for _, line in grp.summaryLines {
            if (SubStr(line, 1, 8) = "Period: ") {
                periodLine := SpecialEventMgr_FormatIsoDatesToEu(StrReplace(SubStr(line, 9), "->", "→"))
            } else if (SubStr(line, 1, 12) = "Milestones: ") {
                rawMilestones := Trim(SubStr(line, 13))
            } else if (SubStr(line, 1, 9) = "Rewards: ") {
                rewardsLine := Trim(SubStr(line, 10))
            } else if (RegExMatch(line, "^(Week|Phase)\s+(\d+)\b", wm)) {
                hasWaveHeaders := true
                curPart := wm1 . " " . wm2
            } else if (Trim(line) != "") {
                SpecialEventMgr_SplitMissionSummaryLine(line, missionRaw, rewardRaw)
                lbl := SpecialEventMgr_CleanMissionLabel(missionRaw)
                if (lbl = "")
                    continue
                isTopLevel := (SubStr(line, 1, 2) = "- ")
                partLbl := (hasWaveHeaders && isTopLevel) ? "Bonus" : curPart
                rwDisp := SpecialEventMgr_FormatMissionReward(rewardRaw)
                rwVal := SpecialEventMgr_IsValuableRewardText(rwDisp)
                botInfo := SpecialEventMgr_MissionBotInfo(lbl, wpChk, thChk, btChk, method, wlChk, accChk)
                missionRows.Push({part: partLbl, mission: lbl, reward: rwDisp, bot: botInfo.tag})
                g_seMissionRowMeta.Push({type: "kind", lbl: lbl, part: partLbl, reward: rwDisp, valuable: rwVal})
            }
        }
    }
    if (periodLine = "") {
        if (grp.masterGroupId != "")
            periodLine := "Master ID: " . grp.masterGroupId
        else
            periodLine := "No schedule metadata (click Update from Game)"
    }

    reachForMs := (reachInfo.total > 0) ? reachInfo.reachable : -1
    if (missionRows.Length() = 0) {
        missionRows.Push({part: "-", mission: "No mission details available", reward: "-", bot: "-"})
        g_seMissionRowMeta := []
    }

    rewardChips := SpecialEventMgr_BuildRewardChips(rewardsLine)
    msSteps := SpecialEventMgr_BuildMilestoneSteps(rawMilestones)

    GuiControl, SpecialEventMgr:, se_TitleHeader, % enStr
    if (locLine != "") {
        GuiControl, SpecialEventMgr:+c9AA0A6, se_SubtitleText
        GuiControl, SpecialEventMgr:, se_SubtitleText, % locLine
        GuiControl, SpecialEventMgr:, se_PeriodText, % periodLine
    } else {
        GuiControl, SpecialEventMgr:+cB8C4D0, se_SubtitleText
        GuiControl, SpecialEventMgr:, se_SubtitleText, % periodLine
        GuiControl, SpecialEventMgr:, se_PeriodText,
    }
    GuiControl, SpecialEventMgr:MoveDraw, se_SubtitleText
    GuiControl, SpecialEventMgr:+c%bCol%, se_BadgeText
    GuiControl, SpecialEventMgr:, se_BadgeText, % badge
    GuiControl, SpecialEventMgr:MoveDraw, se_BadgeText

    Ui_UpdateChipCloud(g_seRewardsChipHwnd, 520, rewardChips, "0B0C0E", 8, 8, 20, 6, 5)
    msH := Ui_UpdateMilestoneBar(g_seMilestonesChipHwnd, 520, msSteps, reachForMs, "0B0C0E")
    SpecialEventMgr_UpdateMsProgressLabel(msSteps, reachForMs)
    SpecialEventMgr_LayoutDetailBlocks(msH)
    SpecialEventMgr_SetMissionsRows(missionRows)
    SpecialEventMgr_ApplyMissionsCellColors(g_seMissionRowMeta, wpChk, thChk, btChk, wlChk, accChk)
}

SpecialEventMgr_RenderLegacyDetail(item) {
    global g_seMissionRowMeta, g_seRewardsChipHwnd, g_seMilestonesChipHwnd
    g_seMissionRowMeta := []
    title := (item.name != "") ? item.name : item.fileName
    itemPath := item.path
    FileRead, fc, *P65001 %itemPath%
    titles := SpecialEvent_ParseIniSectionUtf8(fc, "Titles")

    GuiControl, SpecialEventMgr:, se_TitleHeader, % title
    GuiControl, SpecialEventMgr:+cE5C07B, se_BadgeText
    GuiControl, SpecialEventMgr:+c9AA0A6, se_SubtitleText
    if (g_seMilestonesChipHwnd)
        Ui_UpdateMilestoneBar(g_seMilestonesChipHwnd, 520, [], -1, "0B0C0E")
    SpecialEventMgr_UpdateMsProgressLabel([], -1)
    SpecialEventMgr_LayoutDetailBlocks(0)
    if (titles.HasKey("en_US")) {
        GuiControl, SpecialEventMgr:, se_BadgeText, CUSTOM OCR
        GuiControl, SpecialEventMgr:, se_SubtitleText, % titles["en_US"]
        GuiControl, SpecialEventMgr:, se_PeriodText, % "Source: " . item.fileName
        Ui_UpdateChipCloud(g_seRewardsChipHwnd, 520, [{text: "Custom OCR template - select catalog event to link", bg: 0x262011, border: 0x8F6F28, fg: 0xF5D07A, bold: false}], "0B0C0E", 8, 8, 20, 6, 5)
        SpecialEventMgr_SetMissionsRows([{part: "Source", mission: "Uses custom OCR titles from " . item.fileName, reward: "-", bot: "OCR"}])
    } else {
        GuiControl, SpecialEventMgr:, se_BadgeText, LEGACY BOX
        GuiControl, SpecialEventMgr:, se_SubtitleText, Legacy RedBox/BlueBox template
        GuiControl, SpecialEventMgr:, se_PeriodText, % "Source: " . item.fileName
        Ui_UpdateChipCloud(g_seRewardsChipHwnd, 520, [{text: "Legacy RedBox/BlueBox template - select catalog event to upgrade", bg: 0x262011, border: 0x8F6F28, fg: 0xF5D07A, bold: false}], "0B0C0E", 8, 8, 20, 6, 5)
        SpecialEventMgr_SetMissionsRows([{part: "Source", mission: "Uses RedBox/BlueBox needles from " . item.fileName, reward: "-", bot: "Legacy"}])
    }
    SpecialEventMgr_ApplyMissionsCellColors("")
    GuiControl, SpecialEventMgr:MoveDraw, se_SubtitleText
    GuiControl, SpecialEventMgr:MoveDraw, se_BadgeText
}

SpecialEventMgr_ApplyCatalogDefaults(grp) {
    if (!IsObject(grp))
        return
    titleForName := (grp.enTitle != "") ? grp.enTitle : grp.itTitle
    GuiControl, SpecialEventMgr:, se_EventName, % SpecialEvent_SanitizeEventName(titleForName)

    if (grp.isPermanent) {
        dFmt := ""
    } else if (RegExMatch(grp.expiryDate, "^\d{8}$")) {
        dFmt := SpecialEventMgr_FormatDateEu(grp.expiryDate)
    } else {
        defDate := A_NowUTC
        defDate += 365, Days
        dFmt := SpecialEventMgr_FormatDateEu(SubStr(defDate, 1, 8))
    }

    tRaw := RegExMatch(grp.expiryTime, "^\d{6}$") ? grp.expiryTime : "055959"
    tFmt := SubStr(tRaw, 1, 2) . ":" . SubStr(tRaw, 3, 2) . ":" . SubStr(tRaw, 5, 2)
    SpecialEventMgr_SetExpiryControls(dFmt, tFmt)

    hasValuable := (IsObject(grp.valuableMissionIds) && grp.valuableMissionIds.Length() > 0)
    defPolicy := hasValuable ? "all_ready" : "any"
    defGift := grp.hasGiftRewards ? 1 : 0
    defWp := grp.hasWpMissions ? 1 : 0
    defThanks := grp.hasThanksMissions ? 1 : 0
    defBattle := grp.hasBattleMissions ? 1 : 0
    defWishlist := grp.hasWishlistMissions ? 1 : 0
    defAcc := grp.hasAccessoriesMissions ? 1 : 0
    SpecialEventMgr_SetPolicy(defPolicy, grp, false, defWp, defThanks, defGift, defBattle, defWishlist, defAcc, 0)

    SpecialEventMgr_UpdateEndDatePreview()
}

SpecialEventMgr_OnNew:
    g_seEditingOldPath := ""
    g_seCurrentGroupId := ""
    g_seCurrentIsPermanent := 0
    g_seSelectedSavedIdx := 0
    Gui, SpecialEventMgr:Default
    Gui, SpecialEventMgr:ListView, se_SavedLV
    LV_Modify(0, "-Select -Focus")

    GuiControl, SpecialEventMgr:Disable, se_ResetClaimsBtn
    GuiControl, SpecialEventMgr:Disable, se_DeleteBtn
    GuiControl, SpecialEventMgr:+c6CC644, se_ModeText
    GuiControl, SpecialEventMgr:, se_ModeText, New event (unsaved)
    GuiControl, SpecialEventMgr:MoveDraw, se_ModeText
    GuiControl, SpecialEventMgr:, se_SaveBtn, Save Event

    defDate := A_NowUTC
    defDate += 7, Days
    SpecialEventMgr_SetExpiryControls(SpecialEventMgr_FormatDateEu(SubStr(defDate, 1, 8)), "05:59:59")
    SpecialEventMgr_SetPolicy("all_ready", "", false, 0, 0, 0, 0, 0, 0)

    if (IsObject(g_seCatalogFiltered) && g_seCatalogFiltered.Length() > 0) {
        pickIdx := 0
        for cIdx, grp in g_seCatalogFiltered {
            alreadySaved := false
            if (IsObject(g_seActiveItems)) {
                for _, sItem in g_seActiveItems {
                    if (sItem.gid != "" && sItem.gid = grp.id) {
                        alreadySaved := true
                        break
                    }
                }
            }
            if (!alreadySaved) {
                pickIdx := cIdx
                break
            }
        }
        if (pickIdx = 0) {
            SpecialEventMgr_SelectCatalogRow(1)
            return
        }

        Gui, SpecialEventMgr:Default
        Gui, SpecialEventMgr:ListView, se_CatalogLV
        LV_Modify(0, "-Select -Focus")
        LV_Modify(pickIdx, "Select Focus Vis")

        pickedGrp := g_seCatalogFiltered[pickIdx]
        g_seSelectedCatalogIdx := pickIdx
        g_seCurrentGroupId := pickedGrp.id
        SpecialEventMgr_ApplyCatalogDefaults(pickedGrp)
        SpecialEventMgr_RenderEventDetail(pickedGrp)
    } else {
        g_seSelectedCatalogIdx := 0
        GuiControl, SpecialEventMgr:, se_EventName,
        GuiControl, SpecialEventMgr:, se_TitleHeader, No Catalog Loaded
        GuiControl, SpecialEventMgr:, se_BadgeText,
        GuiControl, SpecialEventMgr:, se_SubtitleText, Ensure one MuMu instance is running
        GuiControl, SpecialEventMgr:, se_PeriodText,
        Ui_UpdateChipCloud(g_seRewardsChipHwnd, 520, [{text: "No catalog loaded - click Update from Game", bg: 0x161920, border: 0x2D3340, fg: 0x80868E, bold: false}], "0B0C0E", 8, 8, 20, 6, 5)
        if (g_seMilestonesChipHwnd)
            Ui_UpdateMilestoneBar(g_seMilestonesChipHwnd, 520, [], -1, "0B0C0E")
        SpecialEventMgr_UpdateMsProgressLabel([], -1)
        SpecialEventMgr_LayoutDetailBlocks(0)
        g_seMissionRowMeta := []
        SpecialEventMgr_ApplyMissionsCellColors("")
        SpecialEventMgr_SetMissionsRows([])
        SpecialEventMgr_RefreshReachability("", true, false)
    }
    SpecialEventMgr_UpdateEndDatePreview()
return

SpecialEventMgr_OnPolicyChanged:
    Gui, SpecialEventMgr:Submit, NoHide
    policyKey := SpecialEventMgr_PolicyKeyFromIndex(se_ClaimPolicy)
    SpecialEventMgr_SetPolicy(policyKey, SpecialEventMgr_GetCurrentGroupObj(), false)
return

SpecialEventMgr_OnActionToggle:
    Gui, SpecialEventMgr:Submit, NoHide
    SpecialEventMgr_SyncBattleCapControl(SpecialEventMgr_GetCurrentGroupObj(), false)
    SpecialEventMgr_RefreshReachability(SpecialEventMgr_GetCurrentGroupObj(), false, true)
return

SpecialEventMgr_OnFilterChanged:
    Gui, SpecialEventMgr:Submit, NoHide
    SpecialEventMgr_PopulateCatalogLV(se_CatalogFilter, g_seCurrentGroupId)
    if (g_seSelectedCatalogIdx > 0 && IsObject(g_seCatalogFiltered) && g_seSelectedCatalogIdx <= g_seCatalogFiltered.Length())
        SpecialEventMgr_RenderEventDetail(g_seCatalogFiltered[g_seSelectedCatalogIdx])
return

SpecialEventMgr_ApplySuggested:
    if (IsObject(g_seCatalogFiltered) && g_seSelectedCatalogIdx >= 1 && g_seSelectedCatalogIdx <= g_seCatalogFiltered.Length()) {
        SpecialEventMgr_ApplyCatalogDefaults(g_seCatalogFiltered[g_seSelectedCatalogIdx])
        return
    }
    if (g_seCurrentGroupId != "") {
        cat := SpecialEvent_LoadMissionsLocaleCatalog()
        if (IsObject(cat.byId) && cat.byId.HasKey(g_seCurrentGroupId))
            SpecialEventMgr_ApplyCatalogDefaults(cat.byId[g_seCurrentGroupId])
    }
return

SpecialEventMgr_UpdateCatalog:
    SpecialEventMgr_RunUpdateCatalog()
return

SpecialEventMgr_RunUpdateCatalog() {
    global botConfig, se_CatalogFilter, g_seCurrentGroupId, g_seEditingOldPath
    global g_seSelectedCatalogIdx, g_seCatalogFiltered, g_seMainHwnd

    adbPath := ""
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
        MsgBox, 48, Special Event Manager, Could not locate adb.exe from your MuMu folder settings.
        return
    }

    serial := MuMu_FindOnlineAdbSerial(adbPath, mumuFolder)
    if (serial = "") {
        MsgBox, 48, Update from Game Failed, No running MuMu instance found via ADB.`n`nMake sure at least one instance is running, then try again.
        return
    }

    GuiControl, SpecialEventMgr:Disable, se_UpdateBtn
    GuiControl, SpecialEventMgr:, se_StatusText, Extracting from game data...

    hMutex := DllCall("CreateMutexW", "Ptr", 0, "Int", 0, "Str", "Local\PTCGPB_MissionCatalogRefresh", "Ptr")
    acquiredMutex := false
    if (hMutex) {
        waitRes := DllCall("WaitForSingleObject", "Ptr", hMutex, "UInt", 35000, "UInt")
        acquiredMutex := (waitRes = 0 || waitRes = 0x80)
        if (!acquiredMutex) {
            DllCall("CloseHandle", "Ptr", hMutex)
            GuiControl, SpecialEventMgr:Enable, se_UpdateBtn
            SpecialEventMgr_RefreshCatalogStatus()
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
        MuMu_EnsurePtcgpbHelper(adbPath, serial)
        remoteJson := "/data/local/tmp/missions_locale.json"
        localJson := A_ScriptDir . "\Helper\missions_locale.json"
        localTmp := localJson . ".tmp"
        if (FileExist(localTmp))
            FileDelete, %localTmp%

        outTmp := A_Temp . "\mission_catalog_" . DllCall("GetCurrentProcessId") . "_" . A_TickCount . ".txt"
        cmd := """" . adbPath . """ -s " . serial . " shell ""/data/ptcgp/ptcgpb mission-catalog --out " . remoteJson . " --force"" > """ . outTmp . """ 2>&1"
        RunWait, %A_ComSpec% /c "%cmd%", , Hide UseErrorLevel
        exitCode := ErrorLevel
        if (FileExist(outTmp)) {
            FileRead, outText, *P65001 %outTmp%
            FileDelete, %outTmp%
        }

        isSuccess := (exitCode = 0 || RegExMatch(outText, """status""\s*:\s*""(updated|up_to_date)"""))
        if (isSuccess) {
            pullCmd := """" . adbPath . """ -s " . serial . " pull " . remoteJson . " """ . localTmp . """"
            RunWait, %pullCmd%, , Hide UseErrorLevel
            pullExit := ErrorLevel
            rmCmd := """" . adbPath . """ -s " . serial . " shell rm -f " . remoteJson
            RunWait, %rmCmd%, , Hide UseErrorLevel
            pulledSize := 0
            if (FileExist(localTmp))
                FileGetSize, pulledSize, %localTmp%
            if (pullExit != 0 || !FileExist(localTmp) || pulledSize <= 1000) {
                if (FileExist(localTmp))
                    FileDelete, %localTmp%
                isSuccess := false
                errMsg := "mission-catalog succeeded on " . serial . " but pulling " . remoteJson . " failed (exit=" . pullExit . ", size=" . pulledSize . ")."
            } else {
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
                }
            }
        } else {
            rmCmd := """" . adbPath . """ -s " . serial . " shell rm -f " . remoteJson
            RunWait, %rmCmd%, , Hide UseErrorLevel
        }
    } catch e {
        isSuccess := false
        errMsg := "Unexpected error during catalog refresh: " . (IsObject(e) ? e.Message : e)
    } finally {
        if (acquiredMutex)
            DllCall("ReleaseMutex", "Ptr", hMutex)
        if (hMutex)
            DllCall("CloseHandle", "Ptr", hMutex)
        if (g_seMainHwnd && WinExist("ahk_id " . g_seMainHwnd))
            GuiControl, SpecialEventMgr:Enable, se_UpdateBtn
    }

    uiAlive := (g_seMainHwnd && WinExist("ahk_id " . g_seMainHwnd))
    if (errMsg != "") {
        if (uiAlive)
            SpecialEventMgr_RefreshCatalogStatus()
        MsgBox, 48, Update from Game Failed, %errMsg%
        return
    }
    if (!isSuccess) {
        if (uiAlive)
            SpecialEventMgr_RefreshCatalogStatus()
        MsgBox, 48, Update from Game Failed, % "Failed to extract mission names from the running MuMu instance (" . serial . ").`n`nMake sure at least one instance is running, then try again.`n`nExit code: " . exitCode . "`nDetails:`n" . Trim(outText)
        return
    }

    SpecialEvent_LoadMissionsLocaleCatalog(true)
    if (!g_seMainHwnd || !WinExist("ahk_id " . g_seMainHwnd))
        return
    SpecialEventMgr_RefreshCatalogStatus()
    Gui, SpecialEventMgr:Submit, NoHide
    SpecialEventMgr_PopulateCatalogLV(se_CatalogFilter, g_seCurrentGroupId)
    if (g_seEditingOldPath = "" && g_seSelectedCatalogIdx > 0 && IsObject(g_seCatalogFiltered) && g_seSelectedCatalogIdx <= g_seCatalogFiltered.Length()) {
        SpecialEventMgr_SelectCatalogRow(g_seSelectedCatalogIdx)
    } else if (g_seSelectedCatalogIdx > 0 && IsObject(g_seCatalogFiltered) && g_seSelectedCatalogIdx <= g_seCatalogFiltered.Length()) {
        SpecialEventMgr_RenderEventDetail(g_seCatalogFiltered[g_seSelectedCatalogIdx])
    } else if (g_seEditingOldPath = "" && IsObject(g_seCatalogFiltered) && g_seCatalogFiltered.Length() > 0) {
        SpecialEventMgr_SelectCatalogRow(1)
    }
}

SpecialEventMgr_UpdateEndDatePreview:
    SpecialEventMgr_UpdateEndDatePreview()
return

SpecialEventMgr_IsValidTime6(tRaw) {
    return (RegExMatch(tRaw, "^(\d{2})(\d{2})(\d{2})$", tm) && (tm1 + 0) <= 23 && (tm2 + 0) <= 59 && (tm3 + 0) <= 59) ? true : false
}

SpecialEventMgr_UpdateEndDatePreview() {
    global se_ExpiryDate, se_ExpiryTime, g_seCurrentIsPermanent
    Gui, SpecialEventMgr:Submit, NoHide
    rawDateTrim := Trim(se_ExpiryDate)
    expDate := SpecialEventMgr_NormalizeExpiryDateInput(se_ExpiryDate)
    tRaw := StrReplace(Trim(se_ExpiryTime), ":")
    grp := SpecialEventMgr_GetCurrentGroupObj()
    isPerm := (IsObject(grp) && grp.isPermanent) || g_seCurrentIsPermanent
    if (rawDateTrim = "" && isPerm) {
        GuiControl, SpecialEventMgr:+c56B6C2, se_EndDateLabel
        GuiControl, SpecialEventMgr:, se_EndDateLabel, Permanent (no expiry)
        GuiControl, SpecialEventMgr:MoveDraw, se_EndDateLabel
        return
    }
    if (expDate = "") {
        GuiControl, SpecialEventMgr:+cE5C07B, se_EndDateLabel
        GuiControl, SpecialEventMgr:, se_EndDateLabel, Invalid DD/MM/YYYY
        GuiControl, SpecialEventMgr:MoveDraw, se_EndDateLabel
        return
    }
    if (!SpecialEventMgr_IsValidTime6(tRaw)) {
        GuiControl, SpecialEventMgr:+cE5C07B, se_EndDateLabel
        GuiControl, SpecialEventMgr:, se_EndDateLabel, Invalid HH:MM:SS
        GuiControl, SpecialEventMgr:MoveDraw, se_EndDateLabel
        return
    }
    targetUtc := expDate . tRaw
    nowUtc := A_NowUTC
    diffSec := targetUtc
    EnvSub, diffSec, %nowUtc%, Seconds
    if (diffSec <= 0) {
        GuiControl, SpecialEventMgr:+cE06C75, se_EndDateLabel
        GuiControl, SpecialEventMgr:, se_EndDateLabel, EXPIRED (UTC)
        GuiControl, SpecialEventMgr:MoveDraw, se_EndDateLabel
        return
    }
    days := diffSec // 86400
    hours := Mod(diffSec, 86400) // 3600
    GuiControl, SpecialEventMgr:+c6CC644, se_EndDateLabel
    GuiControl, SpecialEventMgr:, se_EndDateLabel, % "Ends in " . days . "d " . hours . "h"
    GuiControl, SpecialEventMgr:MoveDraw, se_EndDateLabel
}

SpecialEventMgr_Save:
    Gui, SpecialEventMgr:Submit, NoHide
    evName := Trim(se_EventName)
    rawDateTrim := Trim(se_ExpiryDate)
    expDate := SpecialEventMgr_NormalizeExpiryDateInput(se_ExpiryDate)
    tRaw := StrReplace(Trim(se_ExpiryTime), ":")

    policyKey := SpecialEventMgr_PolicyKeyFromIndex(se_ClaimPolicy)

    if (evName = "" || RegExMatch(evName, "[\\/:*?""<>|]")) {
        MsgBox, 48, Invalid Event Name, Event Name cannot be empty or contain filename-illegal characters (\ / : * ? " < > |).
        return
    }
    if (!SpecialEventMgr_IsValidTime6(tRaw)) {
        MsgBox, 48, Invalid Time, Expiry Time must be a valid UTC HH:MM:SS (00:00:00 to 23:59:59, e.g. 05:59:59).
        return
    }

    eventsDir := A_ScriptDir . "\SpecialEvents\Events"
    targetFile := eventsDir . "\" . evName . ".sevt"

    ; Resolve group translations: selected catalog row -> catalog lookup by MissionGroupId -> legacy .sevt preservation
    titlesMap := "", indexTitlesMap := "", gid := "", masterGid := "", grp := ""
    if (IsObject(g_seCatalogFiltered) && g_seSelectedCatalogIdx >= 1 && g_seSelectedCatalogIdx <= g_seCatalogFiltered.Length()) {
        candGrp := g_seCatalogFiltered[g_seSelectedCatalogIdx]
        if (g_seCurrentGroupId != "" && candGrp.id = g_seCurrentGroupId) {
            grp := candGrp
            gid := grp.id
            masterGid := grp.masterGroupId
            titlesMap := grp.titles
            indexTitlesMap := grp.indexTitles
        }
    }
    if (gid = "" && g_seCurrentGroupId != "") {
        cat := SpecialEvent_LoadMissionsLocaleCatalog()
        if (IsObject(cat.byId) && cat.byId.HasKey(g_seCurrentGroupId)) {
            grp := cat.byId[g_seCurrentGroupId]
            gid := grp.id
            masterGid := grp.masterGroupId
            titlesMap := grp.titles
            indexTitlesMap := grp.indexTitles
        }
    }

    isPerm := ((IsObject(grp) && grp.isPermanent) || (gid = "" && g_seCurrentIsPermanent)) ? 1 : 0
    if (isPerm && rawDateTrim = "") {
        expDate := ""
    } else if (expDate = "") {
        MsgBox, 48, Invalid Expiry Date, % isPerm ? "Expiry Date must be blank (Permanent) or a valid calendar date (DD/MM/YYYY)." : "Expiry Date must be a valid calendar date (DD/MM/YYYY, e.g. 15/12/2026)."
        return
    } else if (expDate != "") {
        isPerm := 0
    }

    if (gid = "" && g_seEditingOldPath != "" && FileExist(g_seEditingOldPath)) {
        ; Editing a legacy RedBox/BlueBox .sevt without picking a catalog entry: preserve boxes and legacy schedule, update [TargetInfo] in UTF-8
        SpecialEventMgr_UpdateSevtTargetInfo(g_seEditingOldPath, {EventName: evName, ExpiryDate: expDate, ExpiryTime: tRaw, IsPermanent: isPerm})
        if (g_seEditingOldPath != targetFile)
            FileMove, %g_seEditingOldPath%, %targetFile%, 1
        MsgBox, 64, Special Event Saved, % "Updated legacy event " . evName . ".sevt."
        SpecialEventMgr_RefreshSavedLV(evName . ".sevt")
        return
    }

    if (gid = "") {
        MsgBox, 48, Select Game Event, Please extract the Game Event Catalog ('Update from Game') and select an event on the left before saving.
        return
    }

    hasGiftFlag := IsObject(grp) ? (grp.hasGiftRewards ? 1 : 0) : -1
    claimGift := (hasGiftFlag = 1) ? (se_ClaimGiftBox ? 1 : 0) : 0
    isElite := (IsObject(grp) && grp.isEliteDeck) ? 1 : 0
    autoWp := (IsObject(grp) && grp.hasWpMissions && se_AutoWonderPick) ? 1 : 0
    autoThanks := (IsObject(grp) && grp.hasThanksMissions && se_AutoSendThanks) ? 1 : 0
    autoBattle := (IsObject(grp) && grp.hasBattleMissions && se_AutoBattle) ? 1 : 0
    autoBattleMax := autoBattle ? SpecialEventMgr_GetBattleCapValue() : 0
    autoWishlist := (IsObject(grp) && grp.hasWishlistMissions && se_AutoWishlist) ? 1 : 0
    autoAcc := (IsObject(grp) && grp.hasAccessoriesMissions && se_AutoAccessories) ? 1 : 0

    prevPath := (g_seEditingOldPath != "" && FileExist(g_seEditingOldPath)) ? g_seEditingOldPath : (FileExist(targetFile) ? targetFile : "")
    prevPolicy := "", prevAutoWp := "0", prevAutoThanks := "0", prevAutoBattle := "0", prevAutoWishlist := "0", prevAutoAcc := "0", prevClaimGift := "1"
    if (prevPath != "") {
        IniRead, prevPolicy, %prevPath%, TargetInfo, ClaimPolicy, % ""
        IniRead, prevAutoWp, %prevPath%, TargetInfo, AutoWonderPick, 0
        IniRead, prevAutoThanks, %prevPath%, TargetInfo, AutoSendThanks, 0
        IniRead, prevAutoBattle, %prevPath%, TargetInfo, AutoBattle, 0
        IniRead, prevAutoWishlist, %prevPath%, TargetInfo, AutoWishlist, 0
        IniRead, prevAutoAcc, %prevPath%, TargetInfo, AutoAccessories, 0
        IniRead, prevClaimGift, %prevPath%, TargetInfo, ClaimGiftBox, % ""
        if (prevPolicy = "ERROR")
            prevPolicy := ""
        if (prevAutoWp = "ERROR")
            prevAutoWp := "0"
        if (prevAutoThanks = "ERROR")
            prevAutoThanks := "0"
        if (prevAutoBattle = "ERROR")
            prevAutoBattle := "0"
        if (prevAutoWishlist = "ERROR")
            prevAutoWishlist := "0"
        if (prevAutoAcc = "ERROR")
            prevAutoAcc := "0"
        if (prevClaimGift = "ERROR" || prevClaimGift = "")
            prevClaimGift := "1"
    }

    if (!SpecialEvent_SaveOcrSevt(targetFile, evName, expDate, tRaw, "", "", "", isElite, gid, titlesMap, indexTitlesMap, masterGid, policyKey, 1, 1, hasGiftFlag, autoWp, autoThanks, claimGift, autoBattle, isPerm, autoWishlist, autoAcc, autoBattleMax)) {
        MsgBox, 48, Save Failed, % "Could not write " . targetFile
        return
    }
    if (g_seEditingOldPath != "" && g_seEditingOldPath != targetFile && FileExist(g_seEditingOldPath))
        FileDelete, %g_seEditingOldPath%

    prevPolicyNorm := (Trim(prevPolicy) != "") ? SpecialEvent_NormalizeClaimPolicy(prevPolicy) : ""
    policyChanged := (prevPath != "" && prevPolicyNorm != policyKey)
    autoWpEnabled := (prevPath != "" && (prevAutoWp + 0) = 0 && autoWp = 1)
    autoThanksEnabled := (prevPath != "" && (prevAutoThanks + 0) = 0 && autoThanks = 1)
    autoBattleEnabled := (prevPath != "" && (prevAutoBattle + 0) = 0 && autoBattle = 1)
    autoWishlistEnabled := (prevPath != "" && (prevAutoWishlist + 0) = 0 && autoWishlist = 1)
    autoAccEnabled := (prevPath != "" && (prevAutoAcc + 0) = 0 && autoAcc = 1)
    giftEnabledNote := (prevPath != "" && (prevClaimGift + 0) = 0 && claimGift = 1) ? "`nNote: accounts already marked DONE will not re-run unless you reset claim status." : ""
    capEnabled := (autoWpEnabled || autoThanksEnabled || autoBattleEnabled || autoWishlistEnabled || autoAccEnabled)
    if ((policyChanged || capEnabled) && IsFunc("AccountMetadata_InvalidateSpecialEventWait"))
        AccountMetadata_InvalidateSpecialEventWait(evName, capEnabled)

    endDisp := isPerm ? "Permanent" : (SpecialEventMgr_FormatDateEu(expDate) . " " . Trim(se_ExpiryTime))
    MsgBox, 64, Special Event Saved, % "Saved " . evName . ".sevt`nPolicy: " . SpecialEventMgr_PolicyLabel(policyKey) . "`nEnd (UTC): " . endDisp . giftEnabledNote
    SpecialEventMgr_RefreshSavedLV(evName . ".sevt")
return

SpecialEventMgr_UpdateSevtTargetInfo(filePath, updates) {
    if (!FileExist(filePath) || !IsObject(updates))
        return false
    FileRead, raw, *P65001 %filePath%
    pending := {}
    for k, v in updates
        pending[k] := v
    lines := []
    inTarget := false
    sawTarget := false
    Loop, Parse, raw, `n, `r
    {
        line := A_LoopField
        trimmed := Trim(line)
        if (SubStr(trimmed, 1, 1) = "[" && SubStr(trimmed, 0) = "]") {
            if (inTarget) {
                for k, v in pending
                    lines.Push(k . "=" . v)
                pending := {}
            }
            secName := Trim(SubStr(trimmed, 2, StrLen(trimmed) - 2))
            inTarget := (secName = "TargetInfo")
            if (inTarget)
                sawTarget := true
            lines.Push(line)
            continue
        }
        if (inTarget && trimmed != "" && SubStr(trimmed, 1, 1) != ";") {
            eqPos := InStr(line, "=")
            if (eqPos) {
                curKey := Trim(SubStr(line, 1, eqPos - 1))
                if (pending.HasKey(curKey)) {
                    lines.Push(curKey . "=" . pending[curKey])
                    pending.Delete(curKey)
                    continue
                }
            }
        }
        lines.Push(line)
    }
    if (inTarget) {
        for k, v in pending
            lines.Push(k . "=" . v)
        pending := {}
    }
    if (!sawTarget) {
        lines.Push("[TargetInfo]")
        for k, v in pending
            lines.Push(k . "=" . v)
    }
    out := ""
    for i, ln in lines
        out .= (i > 1 ? "`r`n" : "") . ln
    f := FileOpen(filePath, "w", "UTF-8")
    if (!IsObject(f))
        return false
    f.Write(out)
    f.Close()
    return true
}

SpecialEventMgr_OnResetClaims:
    if (g_seEditingOldPath = "" || !FileExist(g_seEditingOldPath))
        return
    evName := SpecialEvent_ReadSevtValue(g_seEditingOldPath, "TargetInfo", "EventName", "")
    evName := Trim(evName)
    if (evName = "")
        SplitPath, g_seEditingOldPath,,,, evName
    if (evName = "")
        return
    MsgBox, 4, Reset Event Claim Status, % "Reset claim status for '" . evName . "' across all accounts?`n`nOther events will not be affected."
    IfMsgBox, No
        return
    changed := AccountMetadata_ResetSpecialEventEverywhere(evName)
    changed := (changed = "") ? 0 : (changed + 0)
    if (IsFunc("LogUserAction"))
        LogUserAction("Reset special event claim status", "event=" . evName . " | accounts changed=" . changed)
    MsgBox, 64, Reset Event Claim Status Complete, % "Reset '" . evName . "' claim status.`nAccounts changed: " . changed
return

SpecialEventMgr_OnDelete:
    if (g_seEditingOldPath = "" || !FileExist(g_seEditingOldPath))
        return
    SplitPath, g_seEditingOldPath, delFileName
    MsgBox, 4, Delete Special Event, % "Delete " . delFileName . "?"
    IfMsgBox, No
        return
    FileDelete, % g_seEditingOldPath
    SpecialEventMgr_RefreshSavedLV()
return

SpecialEventMgrGuiClose:
SpecialEventMgrGuiEscape:
    SetTimer, SpecialEventMgr_SyncSavedAfterKey, Off
    SetTimer, SpecialEventMgr_SyncCatalogAfterKey, Off
    g_seMainHwnd := 0
    Gui, SpecialEventMgr:Destroy
return
