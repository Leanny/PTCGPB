#Requires AutoHotkey v1.1
#NoEnv
#SingleInstance Force
SetBatchLines, -1
SetTitleMatchMode, 2
SendMode Input
SetWorkingDir %A_ScriptDir%

getScriptBaseFolder() {
    return A_ScriptDir . "\.."
}

#Include %A_ScriptDir%\..\Scripts\Include\AccountMetadata.ahk
#Include %A_ScriptDir%\..\Scripts\Include\UiTheme.ahk

global XM_Root := getScriptBaseFolder()
global XM_SavedDir := XM_Root . "\Accounts\Saved"
global XM_JsonDir := XM_Root . "\Accounts\Cards\accounts"
global XM_SortedDir := XM_Root . "\Accounts\Sorted"
global XM_LastPlan := ""
global XM_LastAction := ""
global XM_LastTemplate := ""
global XM_LastFilter := 0
global XM_LastMinPacks := 0
global XM_LastMaxPacks := 0
global XM_ShowPullReport := false
global XM_PullFilterOptions := "Last pull beyond 24 hours|Last pull within 24 hours|No last pull recorded"
global XM_ChipSeq := []

if (!FileExist(XM_JsonDir)) {
    MsgBox, 16, XML Account Manager, Metadata folder not found:`n%XM_JsonDir%
    ExitApp
}

XM_BuildGui()
XM_RefreshSummary()
return

XM_BuildGui() {
    global
    bg := "0B0C0E"
    bg2 := "15171B"
    inputBg := "15171B"
    text := "E7ECEF"
    muted := "95A1A8"
    accent := "38BDF8"
    border := "22262E"

    Gui, Destroy
    Gui, Color, %bg%, %bg2%
    Gui, Margin, 10, 8

    ; Main tab container x16..x844 (w828), inner content x30..x830 (w800).
    Gui, Font, s9 c%text%, Segoe UI
    Gui, Add, Tab3, x16 y12 w828 h348 vMainTab gMainTabChanged Background%bg%, Overview|Batch Rename|Separate/Copy

    ; --- Overview ---
    Gui, Tab, 1
    Gui, Font, s11 Bold cWhite, Segoe UI
    Gui, Add, Text, x30 y46 w280 h22 BackgroundTrans, Account Library
    Gui, Font, s8 Norm c%muted%, Segoe UI
    Gui, Add, Text, x30 y68 w420 h16 BackgroundTrans, JSON metadata and matching XML in Saved.
    Gui, Font, s9 Norm c%text%, Segoe UI
    Gui, Add, Button, x584 y50 w128 h26 gLastPullReport BackgroundTrans, Last pull report
    Gui, Font, s9 Bold cWhite, Segoe UI
    Gui, Add, Button, x720 y50 w110 h26 gScanNow BackgroundTrans, Refresh

    Gui, Add, Progress, x30 y92 w800 h1 c%border% Background%border% Disabled, 100

    Gui, Add, Progress, x163 y104 w1 h46 c%border% Background%border% Disabled, 100
    Gui, Add, Progress, x296 y104 w1 h46 c%border% Background%border% Disabled, 100
    Gui, Add, Progress, x430 y104 w1 h46 c%border% Background%border% Disabled, 100
    Gui, Add, Progress, x563 y104 w1 h46 c%border% Background%border% Disabled, 100
    Gui, Add, Progress, x696 y104 w1 h46 c%border% Background%border% Disabled, 100

    Gui, Font, s8 Bold c%muted%, Segoe UI
    Gui, Add, Text, x30  y104 w132 h16 Center BackgroundTrans, JSON ACCOUNTS
    Gui, Add, Text, x164 y104 w132 h16 Center BackgroundTrans, XML IN SAVED
    Gui, Add, Text, x297 y104 w132 h16 Center BackgroundTrans, MISSING XML
    Gui, Add, Text, x431 y104 w132 h16 Center BackgroundTrans, 96+ PACKS
    Gui, Add, Text, x564 y104 w132 h16 Center BackgroundTrans, 0-13 PACKS
    Gui, Add, Text, x697 y104 w133 h16 Center BackgroundTrans, 14-95 PACKS

    Gui, Font, s15 Bold cWhite, Segoe UI
    Gui, Add, Text, x30  y122 w132 h26 Center BackgroundTrans vMetricJson, -
    Gui, Font, s15 Bold c38BDF8, Segoe UI
    Gui, Add, Text, x164 y122 w132 h26 Center BackgroundTrans vMetricXml, -
    Gui, Font, s15 Bold c95A1A8, Segoe UI
    Gui, Add, Text, x297 y122 w132 h26 Center BackgroundTrans vMetricMissing, -
    Gui, Font, s15 Bold c4ADE80, Segoe UI
    Gui, Add, Text, x431 y122 w132 h26 Center BackgroundTrans vMetricReady, -
    Gui, Font, s15 Bold cB088F9, Segoe UI
    Gui, Add, Text, x564 y122 w132 h26 Center BackgroundTrans vMetricLow, -
    Gui, Font, s15 Bold cFFD700, Segoe UI
    Gui, Add, Text, x697 y122 w133 h26 Center BackgroundTrans vMetricMid, -

    Gui, Add, Progress, x30 y162 w800 h1 c%border% Background%border% Disabled, 100

    Gui, Add, Progress, x292 y174 w1 h168 c%border% Background%border% Disabled, 100
    Gui, Add, Progress, x568 y174 w1 h168 c%border% Background%border% Disabled, 100

    Ui_AddSectionHeader("1", 30, 174, 248, "PACK RANGES", "FFD700")
    Ui_AddSectionHeader("1", 306, 174, 248, "LANGUAGES", "38BDF8")
    Ui_AddSectionHeader("1", 582, 174, 248, "INSTANCES", "4ADE80")

    Gui, Font, s9 Norm cD8DEE9, Segoe UI
    Gui, Add, Text, x30  y198 w150 h144 BackgroundTrans vPackBreakdownLabels, -
    Gui, Add, Text, x306 y198 w180 h146 BackgroundTrans vLanguageBreakdownLabels, -
    Gui, Add, Text, x582 y198 w78  h146 BackgroundTrans vInstanceLeftLabels, -
    Gui, Add, Text, x712 y198 w78  h146 BackgroundTrans vInstanceRightLabels,

    Gui, Font, s9 Bold cWhite, Segoe UI
    Gui, Add, Text, x184 y198 w94 h144 Right BackgroundTrans vPackBreakdownValues,
    Gui, Add, Text, x490 y198 w64 h146 Right BackgroundTrans vLanguageBreakdownValues,
    Gui, Add, Text, x662 y198 w38 h146 Right BackgroundTrans vInstanceLeftValues,
    Gui, Add, Text, x792 y198 w38 h146 Right BackgroundTrans vInstanceRightValues,

    ; --- Batch Rename ---
    Gui, Tab, 2
    Ui_AddSectionHeader("1", 30, 48, 800, "ADD FIELD", "7AA2F7")

    Gui, Font, s9 Norm cWhite, Segoe UI
    Gui, Add, Button, x30  y68 w154 h25 gAddChip_packCount BackgroundTrans, Pack count
    Gui, Add, Button, x192 y68 w154 h25 gAddChip_createdAt BackgroundTrans, Created date
    Gui, Add, Button, x353 y68 w154 h25 gAddChip_instance BackgroundTrans, Instance
    Gui, Add, Button, x515 y68 w154 h25 gAddChip_language BackgroundTrans, Language
    Gui, Add, Button, x676 y68 w154 h25 gAddChip_accountName BackgroundTrans, Account name
    Gui, Add, Button, x30  y98 w154 h25 gAddChip_friendCode BackgroundTrans, Friend code
    Gui, Add, Button, x192 y98 w154 h25 gAddChip_deviceAccount BackgroundTrans, Device ID
    Gui, Add, Button, x353 y98 w154 h25 gAddChip_lastPackPulled BackgroundTrans, Last pack pull
    Gui, Add, Button, x515 y98 w154 h25 gAddChip_shinedust BackgroundTrans, Shinedust
    Gui, Add, Button, x676 y98 w154 h25 gAddChip_fileName BackgroundTrans, Current filename

    Ui_AddSectionHeader("1", 30, 134, 800, "SEPARATORS && CUSTOM TEXT", "E5E9F0")
    Gui, Font, s9 Norm cWhite, Segoe UI
    Gui, Add, Button, x30  y154 w34 h24 gAddChip_Underscore BackgroundTrans, _
    Gui, Add, Button, x70  y154 w34 h24 gAddChip_Dash BackgroundTrans, -
    Gui, Add, Button, x110 y154 w34 h24 gAddChip_OpenParen BackgroundTrans, (
    Gui, Add, Button, x150 y154 w34 h24 gAddChip_CloseParen BackgroundTrans, )
    Gui, Add, Edit, x198 y154 w180 h24 -E0x200 +HwndhXM_ChipLit vChipLiteral Background%inputBg% c%text%
    Ui_AddInputFrame("1", 198, 154, 180, 24)
    Ui_PadEdit(hXM_ChipLit, 6)
    cueChipLit := "Custom text..."
    DllCall("SendMessageW", "Ptr", hXM_ChipLit, "UInt", 0x1501, "Ptr", 0, "WStr", cueChipLit, "Ptr")
    Gui, Font, s9 Bold cWhite, Segoe UI
    Gui, Add, Button, x386 y154 w66 h24 gAddChip_Literal BackgroundTrans, Add
    Gui, Font, s8 Norm c%muted%, Segoe UI
    Gui, Add, Text, x466 y158 w364 h16 Right BackgroundTrans, Click fields or separators to build the filename sequence.

    Ui_AddSectionHeader("1", 30, 188, 800, "TEMPLATE SEQUENCE", "5C85FF")
    Gui, Font, s9 Norm c%text%, Segoe UI
    Gui, Add, ListBox, x30 y208 w800 h72 -E0x200 vChipSequence Background%inputBg% c%text%
    Ui_AddInputFrame("1", 30, 208, 800, 72)

    Gui, Font, s9 Norm c%muted%, Segoe UI
    Gui, Add, Text, x30 y292 w54 h20 BackgroundTrans, Preview
    Gui, Font, s9 Norm c%accent%, Consolas
    Gui, Add, Edit, x88 y290 w742 h22 -E0x200 +HwndhXM_TplPreview vRenameTemplatePreview ReadOnly -Wrap Background%inputBg% c%accent%, (empty)
    Ui_AddInputFrame("1", 88, 290, 742, 22)
    Ui_PadEdit(hXM_TplPreview, 6)

    Gui, Font, s9 Norm cWhite, Segoe UI
    Gui, Add, Button, x30  y322 w68 h26 gChipMoveUp BackgroundTrans, Up
    Gui, Add, Button, x104 y322 w68 h26 gChipMoveDown BackgroundTrans, Down
    Gui, Add, Button, x178 y322 w78 h26 gChipRemove BackgroundTrans, Remove
    Gui, Add, Button, x262 y322 w68 h26 gChipClear BackgroundTrans, Clear
    Gui, Font, s9 Bold cWhite, Segoe UI
    Gui, Add, Button, x644 y322 w88 h26 gPreviewRename BackgroundTrans, Preview
    Gui, Add, Button, x740 y322 w90 h26 vApplyRenameBtn gApplyRename BackgroundTrans, Apply

    ; --- Separate/Copy ---
    Gui, Tab, 3
    Ui_AddSectionHeader("1", 30, 48, 424, "SELECTION FILTER", "5C85FF")
    Gui, Font, s9 Norm cD8DEE9, Segoe UI
    Gui, Add, Text, x30 y74 w64 h20 BackgroundTrans, Filter
    Gui, Font, s9 Norm cWhite, Segoe UI
    Gui, Add, DropDownList, x98 y70 w356 vSortFilter AltSubmit Choose3 gSortFilterChanged Background%inputBg% cWhite, 0-13 packs|14-95 packs|96+ packs|Missing XML or JSON pair|Claim completed|Receive gift completed|Language Japanese|Language English|Language French|Language Italian|Language German|Language Spanish|Language Portuguese|Language Traditional Chinese|Language Korean|Custom pack range|%XM_PullFilterOptions%
    Gui, Font, s9 Norm cD8DEE9, Segoe UI
    Gui, Add, Text, x30 y106 w64 h20 BackgroundTrans vRangeLabel, Range
    Gui, Add, Edit, x98 y103 w64 h24 -E0x200 +HwndhXM_MinP Number vMinPacks Center Disabled Background%inputBg% cWhite, 96
    Ui_AddInputFrame("1", 98, 103, 64, 24)
    Ui_PadEdit(hXM_MinP, 4)
    Gui, Font, s9 Norm c%muted%, Segoe UI
    Gui, Add, Text, x170 y106 w20 h20 Center BackgroundTrans vRangeToLabel, to
    Gui, Font, s9 Norm cWhite, Segoe UI
    Gui, Add, Edit, x196 y103 w64 h24 -E0x200 +HwndhXM_MaxP Number vMaxPacks Center Disabled Background%inputBg% cWhite, 999
    Ui_AddInputFrame("1", 196, 103, 64, 24)
    Ui_PadEdit(hXM_MaxP, 4)
    Gui, Font, s9 Norm c%muted%, Segoe UI
    Gui, Add, Text, x98 y106 w200 h18 BackgroundTrans Hidden vRangeHint,

    Ui_AddSectionHeader("1", 30, 150, 424, "OUTPUT FOLDERS", "38BDF8")
    Gui, Font, s9 Norm c%muted%, Segoe UI
    Gui, Add, Text, x30 y174 w64 h18 BackgroundTrans, XML out
    Gui, Font, s9 Norm c%accent%, Consolas
    Gui, Add, Text, x98 y175 w356 h18 BackgroundTrans, Accounts\Sorted\{group}\XML
    Gui, Font, s9 Norm c%muted%, Segoe UI
    Gui, Add, Text, x30 y200 w64 h18 BackgroundTrans, JSON out
    Gui, Font, s9 Norm c%accent%, Consolas
    Gui, Add, Text, x98 y201 w356 h18 BackgroundTrans, Accounts\Sorted\{group}\JSON

    Gui, Add, Progress, x30 y236 w424 h1 c%border% Background%border% Disabled, 100
    Gui, Font, s8 Norm c%muted%, Segoe UI
    Gui, Add, Text, x30 y248 w424 h40 BackgroundTrans, Run Preview first if unsure. Copy keeps original files in Saved; Move permanently removes matched XML and JSON files from active folders.

    Gui, Add, Progress, x472 y48 w1 h292 c%border% Background%border% Disabled, 100

    Ui_AddSectionHeader("1", 490, 48, 340, "ACTIONS", "4ADE80")
    Gui, Font, s9 Bold cWhite, Segoe UI
    Gui, Add, Button, x540 y78 w240 h30 gPreviewSort BackgroundTrans, Preview
    Gui, Font, s8 Norm c%muted%, Segoe UI
    Gui, Add, Text, x500 y112 w320 h16 Center BackgroundTrans, Dry-run - checks matches without modifying files
    Gui, Font, s9 Bold cWhite, Segoe UI
    Gui, Add, Button, x540 y142 w240 h30 vApplySortBtn gApplySort BackgroundTrans, Copy
    Gui, Font, s8 Norm c%muted%, Segoe UI
    Gui, Add, Text, x500 y176 w320 h16 Center BackgroundTrans, Keeps originals in Accounts\Saved
    Gui, Font, s9 Bold cWhite, Segoe UI
    Gui, Add, Button, x540 y206 w240 h30 vMoveSortBtn gMoveSort BackgroundTrans, Move
    Gui, Font, s8 Norm cE5A0A0, Segoe UI
    Gui, Add, Text, x500 y240 w320 h16 Center BackgroundTrans, Permanently removes originals from Saved

    ; Shared bottom chrome
    Gui, Tab
    Ui_AddSectionHeader("1", 16, 372, 828, "RESULTS", "E5E9F0")
    Gui, Font, s8 Norm c%muted%, Segoe UI
    Gui, Add, Text, x580 y372 w264 h14 Right BackgroundTrans vPreviewHint,
    Gui, Font, s9 Norm c%text%, Consolas
    Gui, Add, Edit, x16 y392 w828 h100 -E0x200 vLogBox ReadOnly -Wrap +VScroll Background%inputBg% c%text%, Ready.
    Ui_AddInputFrame("1", 16, 392, 828, 100)

    Gui, Add, Progress, x16 y502 w828 h1 c%border% Background%border% Disabled, 100
    Gui, Font, s8 Norm c%muted%, Segoe UI
    Gui, Add, Text, x16 y512 w640 h16 BackgroundTrans vProgressText, Ready.
    Gui, Add, Progress, x16 y532 w640 h6 vActionProgress Range0-100 c%accent% Background%inputBg%, 0
    Gui, Font, s9 Norm cWhite, Segoe UI
    Gui, Add, Button, x672 y512 w80 h28 vClearLogBtn gClearLog BackgroundTrans, Clear
    Gui, Add, Button, x760 y512 w84 h28 vCloseGuiBtn gCloseGui BackgroundTrans, Close

    Gui, +HwndhXmlMain
    Ui_ApplyDarkTheme("1")
    Ui_SetButtonAccent("1", "ApplyRenameBtn", 0x20509B, 0x2A63BC, 0x193E7A, 0x4680D9, 0x669BEB)
    Ui_SetButtonAccent("1", "ApplySortBtn", 0x12485B, 0x185C74, 0x0D3645, 0x2C7D9B, 0x429BB8)
    Ui_SetButtonAccent("1", "MoveSortBtn", 0x6E2A2A, 0x873434, 0x572020, 0xA84646, 0xC45858)
    Gui, Show, w860 h554, XML Account Manager
    XM_ChipSeq := []
    XM_RefreshChipList()
    XM_UpdateSortRangeControls()
    XM_UpdatePreviewVisibility()
}
MainTabChanged:
    Gui, Submit, NoHide
    XM_ShowPullReport := false
    XM_UpdatePreviewVisibility()
return

ScanNow:
    XM_RefreshSummary()
return

LastPullReport:
    XM_ShowLastPullReport()
return

AddChip_packCount:
    XM_AddChip("{packCount}")
return
AddChip_createdAt:
    XM_AddChip("{createdAt}")
return
AddChip_instance:
    XM_AddChip("{instance}")
return
AddChip_language:
    XM_AddChip("{language}")
return
AddChip_accountName:
    XM_AddChip("{accountName}")
return
AddChip_friendCode:
    XM_AddChip("{friendCode}")
return
AddChip_deviceAccount:
    XM_AddChip("{deviceAccount}")
return
AddChip_lastPackPulled:
    XM_AddChip("{lastPackPulled}")
return
AddChip_shinedust:
    XM_AddChip("{shinedust}")
return
AddChip_fileName:
    XM_AddChip("{fileName}")
return
AddChip_Underscore:
    XM_AddChip("_")
return
AddChip_Dash:
    XM_AddChip("-")
return
AddChip_OpenParen:
    XM_AddChip("(")
return
AddChip_CloseParen:
    XM_AddChip(")")
return
AddChip_Literal:
    GuiControlGet, literal,, ChipLiteral
    literal := Trim(literal)
    if (literal = "")
        return
    XM_AddChip(literal)
    GuiControl,, ChipLiteral,
return

ChipMoveUp:
    XM_MoveSelectedChip(-1)
return

ChipMoveDown:
    XM_MoveSelectedChip(1)
return

ChipRemove:
    XM_RemoveSelectedChip()
return

ChipClear:
    global XM_ChipSeq
    XM_ChipSeq := []
    XM_RefreshChipList()
return

SortFilterChanged:
    Gui, Submit, NoHide
    XM_UpdateSortRangeControls()
return

PreviewRename:
    Gui, Submit, NoHide
    template := XM_ChipSeqToTemplate()
    if (template = "" || template = ".xml") {
        MsgBox, 48, XML Account Manager, Add at least one field to the template sequence first.
        return
    }
    XM_LastAction := "rename"
    XM_LastTemplate := template
    XM_LastPlan := XM_BuildRenamePlan(template)
    XM_SetLog(XM_LastPlan.Text)
return

ApplyRename:
    Gui, Submit, NoHide
    template := XM_ChipSeqToTemplate()
    if (template = "" || template = ".xml") {
        MsgBox, 48, XML Account Manager, Add at least one field to the template sequence first.
        return
    }
    plan := XM_BuildRenamePlan(template)
    if (plan.Count = 0) {
        XM_SetLog(plan.Text)
        MsgBox, 64, XML Account Manager, Nothing to rename.
        return
    }
    MsgBox, 4, Confirm Rename, % "Rename " . plan.Count . " XML file(s)?`n`nThe matching JSON metadata will be updated."
    IfMsgBox No
        return
    result := XM_ExecuteRenamePlan(plan)
    XM_RefreshSummary(false)
    XM_SetLog(result)
return

PreviewSort:
    Gui, Submit, NoHide
    if (!XM_ValidateSortInputs())
        return
    XM_LastAction := "sort"
    XM_LastFilter := SortFilter
    XM_LastMinPacks := MinPacks + 0
    XM_LastMaxPacks := MaxPacks + 0
    XM_LastPlan := XM_BuildCopyPlan(SortFilter, XM_LastMinPacks, XM_LastMaxPacks)
    XM_SetLog(XM_LastPlan.Text)
return

ApplySort:
    Gui, Submit, NoHide
    if (!XM_ValidateSortInputs())
        return
    plan := XM_BuildCopyPlan(SortFilter, MinPacks + 0, MaxPacks + 0)
    if (plan.Count = 0) {
        XM_SetLog(plan.Text)
        MsgBox, 64, XML Account Manager, Nothing to copy.
        return
    }
    MsgBox, 4, Confirm Copy, % "Copy " . plan.Count . " XML file(s) to Accounts\Sorted?`n`nOriginal files will remain in Saved."
    IfMsgBox No
        return
    result := XM_ExecuteCopyPlan(plan)
    XM_RefreshSummary(false)
    XM_SetLog(result)
return

MoveSort:
    Gui, Submit, NoHide
    if (!XM_ValidateSortInputs())
        return
    plan := XM_BuildCopyPlan(SortFilter, MinPacks + 0, MaxPacks + 0)
    if (plan.Count = 0) {
        XM_SetLog(plan.Text)
        MsgBox, 64, XML Account Manager, Nothing to move.
        return
    }
    MsgBox, 4, Confirm Move, % "Move " . plan.Count . " account(s) to Accounts\Sorted?`n`nThis removes XMLs from Saved and moves their JSON metadata out of Cards\accounts."
    IfMsgBox No
        return
    result := XM_ExecuteMovePlan(plan)
    XM_RefreshSummary(false)
    XM_SetLog(result)
return

ClearLog:
    GuiControlGet, tab,, MainTab
    XM_ShowPullReport := false
    if (tab = "Overview") {
        GuiControl,, PackBreakdownLabels, -
        GuiControl,, PackBreakdownValues,
        GuiControl,, LanguageBreakdownLabels, -
        GuiControl,, LanguageBreakdownValues,
        GuiControl,, InstanceLeftLabels, -
        GuiControl,, InstanceLeftValues,
        GuiControl,, InstanceRightLabels,
        GuiControl,, InstanceRightValues,
    }
    XM_SetLog("Ready.")
    XM_UpdatePreviewVisibility()
    XM_ProgressReset()
return

CloseGui:
GuiClose:
    ExitApp
return

XM_ChipSeqToTemplate() {
    global XM_ChipSeq
    name := ""
    count := XM_ChipSeq.MaxIndex()
    if (count = "")
        count := 0
    Loop, %count%
        name .= XM_ChipSeq[A_Index]
    name := Trim(name)
    if (name = "")
        return ""
    if (SubStr(name, -3) != ".xml")
        name .= ".xml"
    return name
}

XM_ChipDisplayLabel(chip) {
    if (chip = "{packCount}")
        return "Pack count"
    if (chip = "{createdAt}")
        return "Created date"
    if (chip = "{instance}")
        return "Instance"
    if (chip = "{language}")
        return "Language"
    if (chip = "{accountName}")
        return "Account name"
    if (chip = "{friendCode}")
        return "Friend code"
    if (chip = "{deviceAccount}")
        return "Device ID"
    if (chip = "{lastPackPulled}")
        return "Last pack pull"
    if (chip = "{shinedust}")
        return "Shinedust"
    if (chip = "{fileName}")
        return "Current filename"
    if (chip = " ")
        return "[space]"
    return chip
}

XM_RefreshChipList(selectIndex := 0) {
    global XM_ChipSeq
    list := ""
    count := XM_ChipSeq.MaxIndex()
    if (count = "")
        count := 0
    Loop, %count% {
        label := XM_ChipDisplayLabel(XM_ChipSeq[A_Index])
        list .= (A_Index = 1 ? "" : "|") . A_Index . ". " . label
    }
    GuiControl,, ChipSequence, |
    if (list != "")
        GuiControl,, ChipSequence, %list%
    template := XM_ChipSeqToTemplate()
    if (template = "")
        template := "(empty)"
    GuiControl,, RenameTemplatePreview, %template%
    if (selectIndex > 0 && selectIndex <= count)
        GuiControl, Choose, ChipSequence, %selectIndex%
    else if (count > 0)
        GuiControl, Choose, ChipSequence, %count%
}

XM_AddChip(chip) {
    global XM_ChipSeq
    if (chip = "")
        return
    XM_ChipSeq.Push(chip)
    XM_RefreshChipList(XM_ChipSeq.MaxIndex())
}

XM_GetSelectedChipIndex() {
    GuiControlGet, selected,, ChipSequence
    if (selected = "")
        return 0
    if (!RegExMatch(selected, "^(\d+)\.", m))
        return 0
    return m1 + 0
}

XM_RemoveSelectedChip() {
    global XM_ChipSeq
    idx := XM_GetSelectedChipIndex()
    if (idx < 1)
        return
    XM_ChipSeq.RemoveAt(idx)
    nextIdx := idx
    if (nextIdx > XM_ChipSeq.MaxIndex())
        nextIdx := XM_ChipSeq.MaxIndex()
    if (nextIdx = "")
        nextIdx := 0
    XM_RefreshChipList(nextIdx)
}

XM_MoveSelectedChip(direction) {
    global XM_ChipSeq
    idx := XM_GetSelectedChipIndex()
    if (idx < 1)
        return
    newIdx := idx + direction
    count := XM_ChipSeq.MaxIndex()
    if (count = "" || newIdx < 1 || newIdx > count)
        return
    temp := XM_ChipSeq[idx]
    XM_ChipSeq[idx] := XM_ChipSeq[newIdx]
    XM_ChipSeq[newIdx] := temp
    XM_RefreshChipList(newIdx)
}

XM_UpdateSortRangeControls() {
    GuiControlGet, filter,, SortFilter
    filter += 0
    packRange := (filter = 16)
    packOption := packRange ? "Enable" : "Disable"
    GuiControl, %packOption%, MinPacks
    GuiControl, %packOption%, MaxPacks
    GuiControl, Hide, RangeHint
}

XM_ValidateSortInputs() {
    global MinPacks, MaxPacks
    GuiControlGet, filter,, SortFilter
    filter += 0
    if (filter = 16)
        return XM_ValidateRange(MinPacks, MaxPacks)
    return true
}

XM_UpdatePreviewVisibility() {
    GuiControl,, PreviewHint,
}

XM_RefreshSummary(updateLog := true) {
    XM_ProgressStart("Scanning account library...")
    accounts := XM_LoadAccounts("Reading JSON metadata")
    xmlTotal := XM_CountXmlFiles("Counting XML files")
    missing := 0
    ready96 := 0
    p1_13 := 0
    p14_95 := 0
    totalAccounts := accounts.Length()

    for idx, account in accounts {
        XM_ProgressUpdate(idx, totalAccounts, "Matching XML files")
        if (XM_ResolveXml(account) = "")
            missing++
        packs := account.PackCount + 0
        if (packs >= 0 && packs <= 13)
            p1_13++
        else if (packs >= 14 && packs <= 95)
            p14_95++
        if (packs >= 96)
            ready96++
    }

    text := "JSON accounts: " . accounts.Length() . "    XML in Saved: " . xmlTotal . "`n"
    text .= "Missing XML: " . missing . "`n"
    text .= "0-13: " . p1_13 . "    14-95: " . p14_95 . "    96+: " . ready96
    GuiControl,, MetricJson, % accounts.Length()
    GuiControl,, MetricXml, %xmlTotal%
    GuiControl,, MetricMissing, %missing%
    missCol := (missing > 0) ? "FF5522" : "95A1A8"
    Gui, Font, s15 Bold c%missCol%, Segoe UI
    GuiControl, Font, MetricMissing
    Gui, Font, s9 Norm cE7ECEF, Segoe UI
    GuiControl,, MetricReady, %ready96%
    GuiControl,, MetricLow, %p1_13%
    GuiControl,, MetricMid, %p14_95%
    XM_SetOverviewBreakdown(accounts)
    summaryDetails := XM_BuildPackSummary(accounts, missing, xmlTotal)
    if (updateLog) {
        GuiControlGet, tab,, MainTab
        if (tab != "Overview")
            XM_SetLog(summaryDetails)
    }
    XM_ProgressDone("Scan complete.")
}

XM_SetLog(text) {
    GuiControl,, LogBox, %text%
}

XM_AssembleReportText(header, summary, listText := "") {
    text := header
    if (summary != "")
        text .= summary
    if (listText != "")
        text .= listText
    return text
}

XM_ProgressStart(label) {
    GuiControl,, ProgressText, %label%
    GuiControl,, ActionProgress, 0
}

XM_ProgressUpdate(current, total, label := "") {
    if (total <= 0)
        return
    if (current < total && Mod(current, 25) != 0)
        return

    percent := Round((current / total) * 100)
    if (percent > 100)
        percent := 100
    if (label != "")
        GuiControl,, ProgressText, % label . " (" . current . "/" . total . ")"
    GuiControl,, ActionProgress, %percent%
    Sleep, -1
}

XM_ProgressDone(label := "Ready.") {
    GuiControl,, ActionProgress, 100
    GuiControl,, ProgressText, %label%
    Sleep, -1
}

XM_ProgressReset(label := "Ready.") {
    GuiControl,, ActionProgress, 0
    GuiControl,, ProgressText, %label%
}

XM_ValidateRange(minPacks, maxPacks) {
    minPacks += 0
    maxPacks += 0
    if (minPacks > maxPacks) {
        MsgBox, 48, XML Account Manager, Minimum packs cannot be greater than maximum packs.
        return false
    }
    return true
}

XM_LoadAccounts(progressLabel := "") {
    global XM_JsonDir
    accounts := []
    totalFiles := 0

    if (progressLabel != "") {
        Loop, Files, %XM_JsonDir%\*.json, F
            totalFiles++
    }

    Loop, Files, %XM_JsonDir%\*.json, F
    {
        if (progressLabel != "")
            XM_ProgressUpdate(A_Index, totalFiles, progressLabel)

        SplitPath, A_LoopFileName,,, ext, deviceAccount
        if (deviceAccount = "")
            continue

        account := AccountMetadata_ReadAccountUnlocked(deviceAccount)
        fileName := account["fileName"]
        instance := account["instance"]
        if (fileName = "" || instance = "")
            continue

        accounts.Push({DeviceAccount: deviceAccount
            , Instance: instance
            , FileName: fileName
            , AccountName: account["accountName"]
            , FriendCode: account["friendCode"]
            , Language: account["language"]
            , PackCount: account["packCount"] + 0
            , CreatedAt: account["createdAt"]
            , LastPackPulled: account["lastPackPulled"]
            , Shinedust: XM_GetShinedustValue(account)
            , Raw: account})
    }

    return accounts
}

XM_GetShinedustValue(account) {
    if (!IsObject(account) || !account.HasKey("shinedust"))
        return -1
    shinedust := account["shinedust"]
    if (IsObject(shinedust)) {
        if (!shinedust.HasKey("value"))
            return -1
        return shinedust["value"] + 0
    }
    if (shinedust = "" || shinedust = "0")
        return -1
    return shinedust + 0
}

XM_CountXmlFiles(progressLabel := "") {
    global XM_SavedDir
    count := 0
    Loop, Files, %XM_SavedDir%\*.xml, R
    {
        count++
        if (progressLabel != "" && Mod(count, 100) = 0) {
            GuiControl,, ProgressText, % progressLabel . " (" . count . " found)"
        }
    }
    return count
}

XM_ResolveXml(ByRef account) {
    global XM_SavedDir
    saveDir := XM_SavedDir . "\" . account.Instance
    if (!FileExist(saveDir))
        return ""

    exact := saveDir . "\" . account.FileName
    if (FileExist(exact))
        return exact

    deviceName := account.DeviceAccount . ".xml"
    devicePath := saveDir . "\" . deviceName
    if (FileExist(devicePath)) {
        account.FileName := deviceName
        return devicePath
    }

    if (account.CreatedAt != "" && account.CreatedAt != "0") {
        pattern := "*" . account.CreatedAt . "*.xml"
        matches := 0
        found := ""
        foundName := ""
        Loop, Files, %saveDir%\%pattern%, F
        {
            dev := AccountMetadata_GetDeviceAccountFromFile(A_LoopFileFullPath)
            if (dev != "" && dev != account.DeviceAccount)
                continue
            matches++
            found := A_LoopFileFullPath
            foundName := A_LoopFileName
        }
        if (matches = 1) {
            account.FileName := foundName
            return found
        }
    }

    return ""
}

XM_BuildPackSummary(accounts, missing, xmlTotal) {
    lowPacks := 0
    midPacks := 0
    highPacks := 0
    languageCounts := {}
    instanceCounts := {}

    for idx, account in accounts {
        packs := account.PackCount + 0
        if (packs >= 0 && packs <= 13)
            lowPacks++
        else if (packs >= 14 && packs <= 95)
            midPacks++
        else if (packs >= 96)
            highPacks++

        language := XM_NormalizeLanguage(account.Language)
        if (language = "")
            language := "(blank)"
        if (!languageCounts.HasKey(language))
            languageCounts[language] := 0
        languageCounts[language]++

        instance := account.Instance
        if (instance = "")
            instance := "(blank)"
        if (!instanceCounts.HasKey(instance))
            instanceCounts[instance] := 0
        instanceCounts[instance]++
    }

    packLines := []
    packLines.Push(XM_FormatColumnLine("0-13 packs", lowPacks))
    packLines.Push(XM_FormatColumnLine("14-95 packs", midPacks))
    packLines.Push(XM_FormatColumnLine("96+ packs", highPacks))

    languageLines := []
    XM_AddLanguageCount(languageLines, languageCounts, "ja", "Japanese")
    XM_AddLanguageCount(languageLines, languageCounts, "en", "English")
    XM_AddLanguageCount(languageLines, languageCounts, "fr", "French")
    XM_AddLanguageCount(languageLines, languageCounts, "it", "Italian")
    XM_AddLanguageCount(languageLines, languageCounts, "de", "German")
    XM_AddLanguageCount(languageLines, languageCounts, "es", "Spanish")
    XM_AddLanguageCount(languageLines, languageCounts, "pt", "Portuguese")
    XM_AddLanguageCount(languageLines, languageCounts, "zh", "Traditional Chinese")
    XM_AddLanguageCount(languageLines, languageCounts, "ko", "Korean")
    for language, count in languageCounts {
        if !(language = "ja" || language = "en" || language = "fr" || language = "it" || language = "de" || language = "es" || language = "pt" || language = "zh" || language = "ko")
            languageLines.Push(XM_FormatColumnLine(language, count))
    }

    instanceLines := []
    Loop, 20 {
        instance := A_Index
        if (instanceCounts.HasKey(instance))
            instanceLines.Push(XM_FormatColumnLine("Instance " . instance, instanceCounts[instance]))
    }
    for instance, count in instanceCounts {
        if !(instance >= 1 && instance <= 20)
            instanceLines.Push(XM_FormatColumnLine("Instance " . instance, count))
    }

    text := XM_PadRight("PACK RANGES", 28) . XM_PadRight("LANGUAGES", 34) . "INSTANCES`n"
    text .= XM_PadRight("-----------", 28) . XM_PadRight("---------", 34) . "---------`n"

    maxRows := packLines.Length()
    if (languageLines.Length() > maxRows)
        maxRows := languageLines.Length()
    if (instanceLines.Length() > maxRows)
        maxRows := instanceLines.Length()

    Loop, %maxRows% {
        packLine := (A_Index <= packLines.Length()) ? packLines[A_Index] : ""
        languageLine := (A_Index <= languageLines.Length()) ? languageLines[A_Index] : ""
        instanceLine := (A_Index <= instanceLines.Length()) ? instanceLines[A_Index] : ""
        text .= XM_PadRight(packLine, 28) . XM_PadRight(languageLine, 34) . instanceLine . "`n"
    }
    return text
}

XM_SetOverviewBreakdown(accounts) {
    lowPacks := 0
    midPacks := 0
    highPacks := 0
    languageCounts := {}
    instanceCounts := {}

    for idx, account in accounts {
        packs := account.PackCount + 0
        if (packs >= 0 && packs <= 13)
            lowPacks++
        else if (packs >= 14 && packs <= 95)
            midPacks++
        else if (packs >= 96)
            highPacks++

        language := XM_NormalizeLanguage(account.Language)
        if (language = "")
            language := "(blank)"
        if (!languageCounts.HasKey(language))
            languageCounts[language] := 0
        languageCounts[language]++

        instance := account.Instance
        if (instance = "")
            instance := "(blank)"
        if (!instanceCounts.HasKey(instance))
            instanceCounts[instance] := 0
        instanceCounts[instance]++
    }

    packLabels := "0-13`n14-95`n96+"
    packValues := lowPacks . "`n" . midPacks . "`n" . highPacks

    languageLabels := ""
    languageValues := ""
    XM_AddOverviewLanguage(languageLabels, languageValues, languageCounts, "ja", "Japanese")
    XM_AddOverviewLanguage(languageLabels, languageValues, languageCounts, "en", "English")
    XM_AddOverviewLanguage(languageLabels, languageValues, languageCounts, "fr", "French")
    XM_AddOverviewLanguage(languageLabels, languageValues, languageCounts, "it", "Italian")
    XM_AddOverviewLanguage(languageLabels, languageValues, languageCounts, "de", "German")
    XM_AddOverviewLanguage(languageLabels, languageValues, languageCounts, "es", "Spanish")
    XM_AddOverviewLanguage(languageLabels, languageValues, languageCounts, "pt", "Portuguese")
    XM_AddOverviewLanguage(languageLabels, languageValues, languageCounts, "zh", "Traditional Chinese")
    XM_AddOverviewLanguage(languageLabels, languageValues, languageCounts, "ko", "Korean")
    for language, count in languageCounts {
        if !(language = "ja" || language = "en" || language = "fr" || language = "it" || language = "de" || language = "es" || language = "pt" || language = "zh" || language = "ko") {
            languageLabels .= language . "`n"
            languageValues .= count . "`n"
        }
    }
    languageLabels := RTrim(languageLabels, "`n")
    languageValues := RTrim(languageValues, "`n")

    instanceLeftLabels := ""
    instanceLeftValues := ""
    instanceRightLabels := ""
    instanceRightValues := ""
    instanceIndex := 0
    Loop, 20 {
        instance := A_Index
        if (!instanceCounts.HasKey(instance))
            continue
        instanceIndex++
        if (instanceIndex <= 5) {
            instanceLeftLabels .= "Instance " . instance . "`n"
            instanceLeftValues .= instanceCounts[instance] . "`n"
        } else {
            instanceRightLabels .= "Instance " . instance . "`n"
            instanceRightValues .= instanceCounts[instance] . "`n"
        }
    }
    for instance, count in instanceCounts {
        if (instance >= 1 && instance <= 20)
            continue
        instanceIndex++
        if (instanceIndex <= 5) {
            instanceLeftLabels .= "Instance " . instance . "`n"
            instanceLeftValues .= count . "`n"
        } else {
            instanceRightLabels .= "Instance " . instance . "`n"
            instanceRightValues .= count . "`n"
        }
    }

    GuiControl,, PackBreakdownLabels, %packLabels%
    GuiControl,, PackBreakdownValues, %packValues%
    GuiControl,, LanguageBreakdownLabels, %languageLabels%
    GuiControl,, LanguageBreakdownValues, %languageValues%
    GuiControl,, InstanceLeftLabels, % RTrim(instanceLeftLabels, "`n")
    GuiControl,, InstanceLeftValues, % RTrim(instanceLeftValues, "`n")
    GuiControl,, InstanceRightLabels, % RTrim(instanceRightLabels, "`n")
    GuiControl,, InstanceRightValues, % RTrim(instanceRightValues, "`n")
}

XM_AddOverviewLanguage(ByRef labels, ByRef values, ByRef languageCounts, code, label) {
    if (!languageCounts.HasKey(code))
        return
    labels .= label . "`n"
    values .= languageCounts[code] . "`n"
}

XM_AddLanguageCount(ByRef outLines, ByRef languageCounts, code, label) {
    if (!languageCounts.HasKey(code))
        return
    outLines.Push(XM_FormatColumnLine(label . " (" . code . ")", languageCounts[code]))
}

XM_FormatColumnLine(label, value) {
    return label . ": " . value
}

XM_PadRight(value, width) {
    value := "" . value
    len := StrLen(value)
    if (len >= width)
        return SubStr(value, 1, width)
    Loop, % width - len
        value .= " "
    return value
}

XM_BuildRenamePlan(template) {
    XM_ProgressStart("Preparing rename preview...")
    accounts := XM_LoadAccounts("Reading JSON metadata")
    plan := {Items: [], Count: 0, Missing: 0, Skipped: 0, Text: ""}
    usedTargets := {}
    header := "=== Rename preview ===`n"
    header .= "Template: " . template . "`n`n"
    listText := ""
    totalAccounts := accounts.Length()

    for idx, account in accounts {
        XM_ProgressUpdate(idx, totalAccounts, "Building rename preview")
        xmlPath := XM_ResolveXml(account)
        if (xmlPath = "") {
            plan.Missing++
            continue
        }

        newName := XM_TemplateName(template, account)
        if (newName = "") {
            plan.Skipped++
            listText .= "[Skip: missing data] " . account.FileName . "`n"
            continue
        }

        if (XM_Lower(newName) = XM_Lower(account.FileName)) {
            plan.Skipped++
            continue
        }

        SplitPath, xmlPath,, xmlDir
        newName := XM_UniqueName(xmlDir, newName, usedTargets, xmlPath)
        newPath := xmlDir . "\" . newName
        key := XM_Lower(newPath)
        usedTargets[key] := true

        plan.Items.Push({Account: account, OldPath: xmlPath, NewPath: newPath, OldName: account.FileName, NewName: newName})
        plan.Count++
        listText .= account.FileName . "  ->  " . newName . "`n"
    }

    summary := "To rename: " . plan.Count . "    Skipped: " . plan.Skipped . "    Missing XML: " . plan.Missing . "`n`n"
    plan.Text := XM_AssembleReportText(header, summary, listText)
    XM_ProgressDone("Rename preview ready.")
    return plan
}

XM_TemplateName(template, account) {
    if (InStr(template, "{accountName}") && account.AccountName = "")
        return ""
    if (InStr(template, "{friendCode}") && account.FriendCode = "")
        return ""
    if (InStr(template, "{language}") && XM_NormalizeLanguage(account.Language) = "")
        return ""
    if (InStr(template, "{shinedust}") && (account.Shinedust = "" || account.Shinedust = -1))
        return ""
    if (InStr(template, "{fileName}") && account.FileName = "")
        return ""

    createdAt := account.CreatedAt
    if (createdAt = "" || createdAt = "0")
        createdAt := "unknown"

    lastPackPulled := XM_GetLastPackPulled(account)
    if (lastPackPulled = "")
        lastPackPulled := "unknown"

    currentFileName := account.FileName
    SplitPath, currentFileName, , , , fileBase
    if (fileBase = "")
        fileBase := currentFileName

    name := template
    name := StrReplace(name, "{packCount}", account.PackCount)
    name := StrReplace(name, "{createdAt}", createdAt)
    name := StrReplace(name, "{lastPackPulled}", lastPackPulled)
    name := StrReplace(name, "{instance}", account.Instance)
    name := StrReplace(name, "{language}", XM_NormalizeLanguage(account.Language))
    name := StrReplace(name, "{accountName}", account.AccountName)
    name := StrReplace(name, "{friendCode}", account.FriendCode)
    name := StrReplace(name, "{deviceAccount}", account.DeviceAccount)
    name := StrReplace(name, "{shinedust}", account.Shinedust)
    name := StrReplace(name, "{fileName}", fileBase)
    name := RegExReplace(name, "[\\/:*?""<>|]", "_")
    name := RegExReplace(name, "\s+", " ")
    name := Trim(name)

    if (name = "" || name = ".xml")
        return ""
    if (SubStr(name, -3) != ".xml")
        name .= ".xml"
    return name
}

XM_UniqueName(dir, fileName, ByRef usedTargets, excludePath := "") {
    SplitPath, fileName,,, ext, baseName
    if (ext = "")
        ext := "xml"

    candidate := fileName
    i := 1
    while (true) {
        fullPath := dir . "\" . candidate
        key := XM_Lower(fullPath)
        exists := FileExist(fullPath)
        if (exists && excludePath != "" && XM_Lower(fullPath) = XM_Lower(excludePath))
            exists := false
        if (!exists && !usedTargets.HasKey(key))
            break
        candidate := baseName . "_" . i . "." . ext
        i++
    }
    return candidate
}

XM_ExecuteRenamePlan(plan) {
    changed := 0
    errors := 0
    header := "=== Rename results ===`n`n"
    listText := ""
    totalItems := plan.Items.Length()
    XM_ProgressStart("Renaming XML files...")

    for idx, item in plan.Items {
        XM_ProgressUpdate(idx, totalItems, "Renaming XML files")
        oldPath := item.OldPath
        newPath := item.NewPath
        FileMove, %oldPath%, %newPath%, 0
        if (ErrorLevel) {
            errors++
            listText .= "[Error] " . item.OldName . " -> " . item.NewName . "`n"
            continue
        }

        account := item.Account.Raw
        account["fileName"] := item.NewName
        account["instance"] := item.Account.Instance
        if (!AccountMetadata_WriteAccountUnlocked(item.Account.DeviceAccount, account)) {
            errors++
            listText .= "[Metadata error] " . item.NewName . "`n"
            continue
        }

        changed++
        listText .= "[OK] " . item.OldName . " -> " . item.NewName . "`n"
    }

    summary := "Renamed: " . changed . "    Errors: " . errors . "`n`n"
    XM_ProgressDone("Rename complete.")
    return XM_AssembleReportText(header, summary, listText)
}

XM_BuildCopyPlan(filter, minPacks, maxPacks) {
    global XM_SortedDir, XM_SavedDir
    XM_ProgressStart("Preparing copy preview...")
    accounts := XM_LoadAccounts("Reading JSON metadata")
    plan := {Items: [], Count: 0, Missing: 0, Skipped: 0, Text: ""}
    header := "=== Selection preview ===`n"
    header .= "Selection: " . XM_FilterName(filter, minPacks, maxPacks) . "`n`n"
    listText := ""
    totalAccounts := accounts.Length()

    if (filter = 4) {
        XM_AddIncompleteAccounts(plan, listText, accounts)
        summary := "Selected: " . plan.Count . "    Skipped: " . plan.Skipped . "    Missing XML: " . plan.Missing . "`n`n"
        plan.Text := XM_AssembleReportText(header, summary, listText)
        XM_ProgressDone("Copy preview ready.")
        return plan
    }

    for idx, account in accounts {
        XM_ProgressUpdate(idx, totalAccounts, "Building copy preview")
        group := XM_GroupForAccount(account, filter, minPacks, maxPacks)
        if (group = "") {
            plan.Skipped++
            continue
        }

        xmlPath := XM_ResolveXml(account)
        if (xmlPath = "") {
            plan.Missing++
            continue
        }

        destBaseDir := XM_SortedDir . "\" . group
        destXmlDir := destBaseDir . "\XML"
        destJsonDir := destBaseDir . "\JSON"

        destName := account.FileName
        destPath := destXmlDir . "\" . destName
        if (XM_Lower(xmlPath) = XM_Lower(destPath)) {
            plan.Skipped++
            continue
        }

        jsonSource := AccountMetadata_AccountPath(account.DeviceAccount)
        plan.Items.Push({Account: account, OldPath: xmlPath, JsonSource: jsonSource, HasXml: true, HasJson: FileExist(jsonSource) ? true : false, DestXmlDir: destXmlDir, DestJsonDir: destJsonDir, DestName: destName, DestPath: destPath, Group: group})
        plan.Count++
        listText .= account.FileName . "  ->  " . destXmlDir . "`n"
    }

    summary := "Selected: " . plan.Count . "    Skipped: " . plan.Skipped . "    Missing XML: " . plan.Missing . "`n"
    summary .= "JSON files will be included when present.`n`n"
    plan.Text := XM_AssembleReportText(header, summary, listText)
    XM_ProgressDone("Copy preview ready.")
    return plan
}

XM_AddIncompleteAccounts(ByRef plan, ByRef listText, accounts) {
    global XM_SavedDir, XM_SortedDir
    knownJson := {}

    for idx, account in accounts {
        if (account.DeviceAccount != "")
            knownJson[account.DeviceAccount] := true

        xmlPath := XM_ResolveXml(account)
        if (xmlPath != "")
            continue

        jsonSource := AccountMetadata_AccountPath(account.DeviceAccount)
        if (!FileExist(jsonSource))
            continue

        group := "incomplete_json_only"
        destBaseDir := XM_SortedDir . "\" . group
        item := {Account: account
            , OldPath: ""
            , JsonSource: jsonSource
            , HasXml: false
            , HasJson: true
            , DestXmlDir: destBaseDir . "\XML"
            , DestJsonDir: destBaseDir . "\JSON"
            , DestName: ""
            , DestPath: ""
            , Group: group}
        plan.Items.Push(item)
        plan.Count++
        listText .= account.DeviceAccount . ".json  ->  " . item.DestJsonDir . "`n"
    }

    Loop, Files, %XM_SavedDir%\*.xml, R
    {
        xmlPath := A_LoopFileFullPath
        SplitPath, xmlPath, fileName
        deviceAccount := AccountMetadata_GetDeviceAccountFromFile(xmlPath)
        if (deviceAccount != "" && knownJson.HasKey(deviceAccount))
            continue

        group := "incomplete_xml_only"
        destBaseDir := XM_SortedDir . "\" . group
        account := {DeviceAccount: deviceAccount, FileName: fileName}
        item := {Account: account
            , OldPath: xmlPath
            , JsonSource: ""
            , HasXml: true
            , HasJson: false
            , DestXmlDir: destBaseDir . "\XML"
            , DestJsonDir: destBaseDir . "\JSON"
            , DestName: fileName
            , DestPath: destBaseDir . "\XML\" . fileName
            , Group: group}
        plan.Items.Push(item)
        plan.Count++
        listText .= fileName . "  ->  " . item.DestXmlDir . "`n"
    }
}

XM_ExecuteCopyPlan(plan) {
    copied := 0
    errors := 0
    header := "=== Copy results ===`n`n"
    listText := ""
    totalItems := plan.Items.Length()
    XM_ProgressStart("Copying XML files...")

    for idx, item in plan.Items {
        XM_ProgressUpdate(idx, totalItems, "Copying XML files")

        if (item.HasXml) {
            destDir := item.DestXmlDir
            if (!FileExist(destDir))
                FileCreateDir, %destDir%

            usedTargets := {}
            destName := XM_UniqueName(destDir, item.DestName, usedTargets)
            destPath := destDir . "\" . destName
            oldPath := item.OldPath
            FileCopy, %oldPath%, %destPath%, 0
            if (ErrorLevel) {
                errors++
                listText .= "[Error] " . item.Account.FileName . "`n"
                continue
            }
        }

        if (item.HasJson) {
            jsonDir := item.DestJsonDir
            if (!FileExist(jsonDir))
                FileCreateDir, %jsonDir%
            jsonSource := item.JsonSource
            jsonDest := jsonDir . "\" . item.Account.DeviceAccount . ".json"
            if (FileExist(jsonSource))
                FileCopy, %jsonSource%, %jsonDest%, 1
        }

        copied++
        listText .= "[OK] " . item.Account.FileName . " -> " . item.Group . "`n"
    }

    summary := "Copied: " . copied . "    Errors: " . errors . "`n`n"
    XM_ProgressDone("Copy complete.")
    return XM_AssembleReportText(header, summary, listText)
}

XM_ExecuteMovePlan(plan) {
    moved := 0
    errors := 0
    header := "=== Move results ===`n`n"
    listText := ""
    totalItems := plan.Items.Length()
    XM_ProgressStart("Moving accounts...")

    for idx, item in plan.Items {
        XM_ProgressUpdate(idx, totalItems, "Moving accounts")

        xmlDir := item.DestXmlDir
        jsonDir := item.DestJsonDir
        if (item.HasXml) {
            if (!FileExist(xmlDir))
                FileCreateDir, %xmlDir%

            usedTargets := {}
            destName := XM_UniqueName(xmlDir, item.DestName, usedTargets)
            destPath := xmlDir . "\" . destName
            oldPath := item.OldPath
            FileMove, %oldPath%, %destPath%, 0
            if (ErrorLevel) {
                errors++
                listText .= "[XML Error] " . item.Account.FileName . "`n"
                continue
            }
        }

        if (item.HasJson) {
            if (!FileExist(jsonDir))
                FileCreateDir, %jsonDir%
            jsonSource := item.JsonSource
            jsonDest := jsonDir . "\" . item.Account.DeviceAccount . ".json"
            FileMove, %jsonSource%, %jsonDest%, 0
            if (ErrorLevel) {
                errors++
                listText .= "[JSON error] " . item.Account.FileName . " (XML already moved)`n"
                continue
            }
        }

        moved++
        listText .= "[OK] " . item.Account.FileName . " -> " . item.Group . "`n"
    }

    summary := "Moved: " . moved . "    Errors: " . errors . "`n`n"
    XM_ProgressDone("Move complete.")
    return XM_AssembleReportText(header, summary, listText)
}

XM_GroupForAccount(account, filter, minPacks, maxPacks) {
    packs := account.PackCount + 0
    if (filter = 1)
        return (packs >= 0 && packs <= 13) ? "packs_00-13" : ""
    if (filter = 2)
        return (packs >= 14 && packs <= 95) ? "packs_14-95" : ""
    if (filter = 3)
        return (packs >= 96) ? "packs_96plus" : ""
    if (filter = 4)
        return ""
    if (filter = 5)
        return (XM_FlagIsSet(account, "C") || XM_FlagIsSet(account, "X")) ? "flag_claim_completed" : ""
    if (filter = 6)
        return XM_FlagIsSet(account, "R") ? "flag_receive_gift_completed" : ""
    if (filter = 7)
        return (XM_NormalizeLanguage(account.Language) = "ja") ? "language_ja" : ""
    if (filter = 8)
        return (XM_NormalizeLanguage(account.Language) = "en") ? "language_en" : ""
    if (filter = 9)
        return (XM_NormalizeLanguage(account.Language) = "fr") ? "language_fr" : ""
    if (filter = 10)
        return (XM_NormalizeLanguage(account.Language) = "it") ? "language_it" : ""
    if (filter = 11)
        return (XM_NormalizeLanguage(account.Language) = "de") ? "language_de" : ""
    if (filter = 12)
        return (XM_NormalizeLanguage(account.Language) = "es") ? "language_es" : ""
    if (filter = 13)
        return (XM_NormalizeLanguage(account.Language) = "pt") ? "language_pt" : ""
    if (filter = 14)
        return (XM_NormalizeLanguage(account.Language) = "zh") ? "language_zh" : ""
    if (filter = 15)
        return (XM_NormalizeLanguage(account.Language) = "ko") ? "language_ko" : ""
    if (filter = 16)
        return (packs >= minPacks && packs <= maxPacks) ? "packs_" . minPacks . "-" . maxPacks : ""
    if (filter = 17)
        return XM_AccountMatchesPullFilter(account, 17) ? "last_pulled_24h_plus" : ""
    if (filter = 18)
        return XM_AccountMatchesPullFilter(account, 18) ? "last_pulled_24h_minus" : ""
    if (filter = 19)
        return XM_AccountMatchesPullFilter(account, 19) ? "last_pulled_never" : ""
    return ""
}

XM_FilterName(filter, minPacks, maxPacks) {
    if (filter >= 17 && filter <= 19)
        return XM_PullFilterLabel(filter)
    names := ["0-13 packs", "14-95 packs", "96+ packs", "Missing XML or JSON pair", "Claim completed", "Receive gift completed", "Language Japanese", "Language English", "Language French", "Language Italian", "Language German", "Language Spanish", "Language Portuguese", "Language Traditional Chinese", "Language Korean", "Custom " . minPacks . "-" . maxPacks . " packs"]
    return names[filter]
}

XM_PullFilterLabel(filter) {
    if (filter = 17)
        return "Last pull beyond 24 hours"
    if (filter = 18)
        return "Last pull within 24 hours"
    if (filter = 19)
        return "No last pull recorded"
    return ""
}

XM_GetLastPackPulled(account) {
    ts := account.Raw["lastPackPulled"]
    if (ts = "" || ts = "0")
        return ""
    return ts
}

XM_HoursSincePull(account) {
    ts := XM_GetLastPackPulled(account)
    if (ts = "")
        return -1
    hours := A_Now
    EnvSub, hours, %ts%, Hours
    if (hours < 0)
        hours := 0
    return hours
}

XM_AccountMatchesPullFilter(account, pullFilter) {
    if (pullFilter = 0)
        return true

    hours := XM_HoursSincePull(account)
    if (pullFilter = 17)
        return (hours >= 24)
    if (pullFilter = 18)
        return (hours >= 0 && hours < 24)
    if (pullFilter = 19)
        return (hours < 0)
    return false
}

XM_FormatPullTime(timestamp) {
    if (timestamp = "" || timestamp = "0")
        return "Never"
    return SubStr(timestamp, 1, 4) . "-" . SubStr(timestamp, 5, 2) . "-" . SubStr(timestamp, 7, 2) . " " . SubStr(timestamp, 9, 2) . ":" . SubStr(timestamp, 11, 2)
}

XM_PullSortKey(account) {
    ts := XM_GetLastPackPulled(account)
    if (ts = "")
        return 0
    return ts + 0
}

XM_SortAccountsByPull(ByRef accounts) {
    count := accounts.Length()
    if (count < 2)
        return

    Loop, % count - 1 {
        outer := A_Index
        Loop, % count - outer {
            inner := outer + A_Index
            if (XM_PullSortKey(accounts[inner]) > XM_PullSortKey(accounts[outer])) {
                temp := accounts[outer]
                accounts[outer] := accounts[inner]
                accounts[inner] := temp
            }
        }
    }
}

XM_ShowLastPullReport() {
    global XM_ShowPullReport
    XM_ProgressStart("Building last pull report...")
    accounts := XM_LoadAccounts("Reading JSON metadata")
    XM_SortAccountsByPull(accounts)

    neverCount := 0
    within24 := 0
    older24 := 0
    header := "=== Last pull report ===`n"
    header .= "Sorted by most recent pull first. Times come from JSON lastPackPulled.`n`n"
    listText := XM_PadRight("File name", 34) . XM_PadRight("Inst", 6) . XM_PadRight("Packs", 7) . "Last pulled`n"
    listText .= XM_PadRight("---------", 34) . XM_PadRight("----", 6) . XM_PadRight("-----", 7) . "-----------`n"

    totalAccounts := accounts.Length()
    for idx, account in accounts {
        XM_ProgressUpdate(idx, totalAccounts, "Building last pull report")
        ts := XM_GetLastPackPulled(account)
        hours := XM_HoursSincePull(account)
        if (hours < 0)
            neverCount++
        else if (hours < 24)
            within24++
        else
            older24++

        fileLabel := account.FileName
        if (StrLen(fileLabel) > 32)
            fileLabel := SubStr(fileLabel, 1, 29) . "..."
        listText .= XM_PadRight(fileLabel, 34) . XM_PadRight(account.Instance, 6) . XM_PadRight(account.PackCount, 7) . XM_FormatPullTime(ts) . "`n"
    }

    summary := "Total: " . accounts.Length() . "    Never pulled: " . neverCount . "    Within 24h: " . within24 . "    24h+ ago: " . older24 . "`n`n"
    XM_ShowPullReport := true
    XM_UpdatePreviewVisibility()
    XM_SetLog(XM_AssembleReportText(header, summary, listText))
    XM_ProgressDone("Last pull report ready.")
}

XM_FlagIsSet(account, flag) {
    flags := account.Raw["flags"]
    return IsObject(flags) && flags.HasKey(flag) && flags[flag]["value"]
}

XM_NormalizeLanguage(language) {
    language := Trim(language)
    StringLower, out, language
    return out
}

XM_Lower(value) {
    StringLower, out, value
    return out
}
