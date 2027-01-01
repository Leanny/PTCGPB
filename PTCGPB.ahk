#Requires AutoHotkey v1.1
#NoEnv
#MaxHotkeysPerInterval 99000000
#HotkeyInterval 99000000
#KeyHistory 0
#SingleInstance, force
SetWorkingDir, %A_ScriptDir%
CoordMode, Mouse, Screen
CoordMode, ToolTip, Screen
SetTitleMatchMode, 3
ListLines Off
Process, Priority, , A
SetBatchLines, -1
SetKeyDelay, -1, -1
SetMouseDelay, -1
SetDefaultMouseSpeed, 0
SetWinDelay, -1
SetControlDelay, -1
SendMode Input

#Include %A_ScriptDir%\Scripts\Include\
#Include Config.ahk
#Include Session.ahk
#Include Data.ahk
#Include ExtraConfig.ahk
#Include Profiler.ahk
#Include Gdip_All.ahk
#Include Gdip_Imagesearch.ahk
#Include ADB.ahk
#Include Logging.ahk
#Include ChooseColors.ahk
#Include DropDownColor.ahk
#Include SpecialEvent.ahk
#Include MumuHelper.ahk
#Include Utils.ahk
#Include AccountMetadata.ahk
#Include GitManager.ahk
#Include RapidOcrSetup.ahk
#Include UiTheme.ahk
#Include %A_ScriptDir%\Accounts\ShareSettings.ahk

version = Arturos PTCGP Bot

OnError("ErrorHandler")

repoUser := "Leanny"
    ,repoName := "PTCGPB"
    ,localVersion := "v10.5.0-beta.2"
    ,scriptFolder := A_ScriptDir
    ,g_UpdateReleases := []

global GUI_WIDTH := 780
global GUI_HEIGHT := 476
global MainGuiName

global ProcessedIDs := {}
global botMetadata := {}

OnMessage(0x4A, "ReceiveData")
OnMessage(0x0112, "PTCGPB_OnWmSysCommand")

global botConfig := new BotConfig()
global session := new Session()
global isController := true
global dict := ""
global g_botStarted := false

PTCGPB_ResetCockpitLaunchMarker()
PTCGPB_RebuildTrayMenu()

lastPackID := parsePackData()
if(botConfig.packSettings.Count() = 0 || botConfig.packSettings.Count() = "")
    botConfig.set(lastPackID, 1, "Pack")

pokemonList := getKeyList(session.get("pokemonPackObj"))
parseDictionaryData("en")
parseDictionaryData("de")
parseDictionaryData("jp")
parseDictionaryData("cn")

botConfig.loadSettingsToConfig("ALL")
botConfig.setValidPackIDs(session.get("pokemonPackOrder"))
if (RegExMatch(localVersion, "i)^v?\d+\.\d+\.\d+-") && botConfig.get("updateChannel") != "beta") {
    ; Prerelease builds always follow the beta feed. Stable builds keep the
    ; user's saved channel so beta subscribers remain subscribed after promotion.
    botConfig.set("updateChannel", "beta", "ToolsAndSystem")
    botConfig.saveConfigToSettings("ToolsAndSystem")
}
global g_runMainPref := (botConfig.get("runMain") ? 1 : 0)
global g_mainsPref := botConfig.get("Mains")
if (g_mainsPref = "" || (g_mainsPref + 0) <= 0)
    g_mainsPref := 1
global g_prevDeleteMethod := Trim(botConfig.get("deleteMethod"))

; Swipe-speed focus tooltip replaced by the generic hover help system (HelpTT_Init).

PTCGPB_EnsureUserEnvironmentVariable("QT_ENABLE_HIGHDPI_SCALING", "0")

PTCGPB_EnsureUserEnvironmentVariable(name, value) {
    RegRead, persistedValue, HKEY_CURRENT_USER\Environment, %name%
    if (!ErrorLevel && persistedValue = value) {
        EnvSet, %name%, %value%
        return false
    }

    RegWrite, REG_SZ, HKEY_CURRENT_USER\Environment, %name%, %value%
    if (ErrorLevel) {
        MsgBox, 48, Environment Variable Update Failed, Failed to update %name%.`n`nPlease set %name%=%value% in your user environment variables.
        return false
    }

    EnvSet, %name%, %value%
    result := 0
    DllCall("SendMessageTimeout"
        , "Ptr", 0xFFFF
        , "UInt", 0x1A
        , "Ptr", 0
        , "Str", "Environment"
        , "UInt", 0x2
        , "UInt", 5000
        , "Ptr*", result)
    MsgBox, 64, Scale Configuration, Updated scale configuration. Mumu Player will now be closed to ensure it is applied correctly.
    PTCGPB_KillProcessByName("MuMuPlayer.exe")
    PTCGPB_KillProcessByName("MuMuNxMain.exe")
    return true
}

PTCGPB_KillProcessByName(processName) {
    Loop {
        Process, Exist, %processName%
        if (!ErrorLevel)
            break
        Process, Close, %ErrorLevel%
        Sleep, 100
    }
}

PTCGPB_CheckHelperPrograms() {
    helperNames := ["carddb.exe", "cardimage.exe"]
    missingHelpers := ""
    failedHelpers := ""

    for _, helperName in helperNames {
        helperPath := A_ScriptDir . "\Helper\" . helperName
        if (!FileExist(helperPath)) {
            missingHelpers .= (missingHelpers = "" ? "" : "`n") . "- Helper\" . helperName
            continue
        }

        ; Remove Windows' downloaded-file marker, if present, before launching the helper.
        DllCall("DeleteFileW", "WStr", helperPath . ":Zone.Identifier")
        if (!PTCGPB_TestHelperProgram(helperPath, helperName)) {
            PTCGPB_UnblockHelperWithPowerShell(helperPath)
            if (PTCGPB_TestHelperProgram(helperPath, helperName))
                continue
            failedHelpers .= (failedHelpers = "" ? "" : "`n") . "- Helper\" . helperName
        }
    }

    if (missingHelpers != "") {
        message := "Helper programs were not found:`n`n" . missingHelpers
        message .= "`n`nPlease ask for help in Discord."
        MsgBox, 48, Helper Programs Missing, %message%
    }

    if (failedHelpers != "") {
        message := "These helper programs could not be started, even after attempting to unblock them:`n`n" . failedHelpers
        message .= "`n`nPlease ask for help in Discord."
        MsgBox, 48, Helper Program Startup Failed, %message%
    }

    return (missingHelpers = "" && failedHelpers = "")
}

PTCGPB_UnblockHelperWithPowerShell(helperPath) {
    powerShellPath := A_WinDir . "\System32\WindowsPowerShell\v1.0\powershell.exe"
    if (!FileExist(powerShellPath))
        return false

    escapedPath := StrReplace(helperPath, "'", "''")
    command := """" . powerShellPath . """ -NoProfile -NonInteractive -Command ""Unblock-File -LiteralPath '" . escapedPath . "'"""
    RunWait, %command%,, Hide UseErrorLevel
    return (ErrorLevel = 0)
}

PTCGPB_TestHelperProgram(helperPath, helperName) {
    testDir := A_Temp . "\PTCGPB_HelperTest_" . DllCall("GetCurrentProcessId") . "_" . A_TickCount
    FileCreateDir, %testDir%
    if (ErrorLevel)
        return false

    command := """" . helperPath . """"
    if (helperName = "carddb.exe")
        command .= " --root """ . testDir . """"
    command .= " --help"

    RunWait, %command%, %testDir%, Hide UseErrorLevel
    helperExitCode := ErrorLevel
    FileRemoveDir, %testDir%, 1
    return (helperExitCode = 0)
}

UpdateBotSettingsLayout(deleteMethod) {
    global g_frameHourglassCount

    botY_pack := 296
    botY_open := botY_pack + 22
    botY_spend := botY_open + 22
    botY_tenPack := -100
    botY_hourglassCount := -100
    botY_sort := 434

    if (deleteMethod = "Inject 13P+") {
        botY_open := 268
        botY_spend := botY_open + 22
        botY_tenPack := botY_spend + 22
        botY_hourglassCount := botY_tenPack + 22
    } else if (deleteMethod = "Inject Wonderpick 96P+") {
        botY_hourglassCount := botY_spend + 22
    }

    GuiControl, MoveDraw, ui_packMethod, % "y" . botY_pack
    GuiControl, MoveDraw, ui_openExtraPack, % "y" . botY_open
    GuiControl, MoveDraw, ui_spendHourGlass, % "y" . botY_spend
    GuiControl, MoveDraw, ui_hourglassTenPackOpening, % "y" . botY_tenPack
    GuiControl, MoveDraw, ui_spendHourglassPackCountText, % "y" . (botY_hourglassCount + 3)
    GuiControl, MoveDraw, ui_spendHourglassPackCount, % "y" . botY_hourglassCount
    Ui_MoveInputFrame("1", g_frameHourglassCount, 204, botY_hourglassCount, 50, 22)
    GuiControl, MoveDraw, ui_SortByText, % "y" . (botY_sort + 3)
    GuiControl, MoveDraw, ui_SortByDropdown, % "y" . botY_sort
}

UpdateHourglassPackCountVisibility(deleteMethod := "") {
    global g_frameHourglassCount

    if (deleteMethod = "") {
        GuiControlGet, deleteMethod, , ui_deleteMethod
        deleteMethod := Trim(deleteMethod)
    }

    GuiControlGet, spendHourGlassChecked, , ui_spendHourGlass
    packCountVisibleBool := (spendHourGlassChecked && deleteMethod != "Create Bots (13P)" && deleteMethod != "Inject Rewards" && deleteMethod != "Rename Account" && deleteMethod != "Claim Shop Packs" && deleteMethod != "Battle Tutorial")
    packCountVisible := packCountVisibleBool ? "Show" : "Hide"
    tenPackVisible := (spendHourGlassChecked && deleteMethod = "Inject 13P+") ? "Show" : "Hide"
    GuiControl, %tenPackVisible%, ui_hourglassTenPackOpening
    GuiControl, %packCountVisible%, ui_spendHourglassPackCountText
    GuiControl, %packCountVisible%, ui_spendHourglassPackCount
    Ui_SetHwndsVisible("1", g_frameHourglassCount, packCountVisibleBool)
}

; Remove WS_MAXIMIZEBOX so the window cannot be maximized / pseudo-fullscreen from the title bar.
PTCGPB_DisableMainWindowMaximize(hwnd) {
    if (!hwnd)
        return
    WinSet, Style, -0x10000, ahk_id %hwnd%
}

; Block SC_MAXIMIZE (Aero Snap to top, Win+Up, etc.). WinSet alone is not enough on modern Windows.
PTCGPB_OnWmSysCommand(wParam, lParam, msg, hwnd) {
    global MainGuiName
    if (!MainGuiName || hwnd != MainGuiName)
        return
    cmd := wParam & 0xFFF0
    if (cmd = 0xF030) { ; SC_MAXIMIZE
        return 0
    }
}

g_mainGuiBuilt := false
Ui_InitDarkMode()
BotLanguage := botConfig.get("BotLanguage")
if (!botConfig.get("IsLanguageSet")) {
    Gosub, OpenToolTip
    Gui, Color, 0B0C0E, 15171B
    Ui_AddSectionHeader("1", 16, 14, 220, "LANGUAGE SELECTION", "7AA2F7")
    BotLanguagelist := "English|中文|日本語|Deutsch"
    defaultChooseLang := 1
    if (botConfig.get("BotLanguage") != "") {
        Loop, Parse, BotLanguagelist, |
            if (A_LoopField = botConfig.get("BotLanguage")) {
                defaultChooseLang := A_Index
                break
            }
    }
    Gui, Add, DropDownList, vui_BotLanguage x16 y36 w220 choose%defaultChooseLang% Background15171B cWhite, %BotLanguagelist%
    Gui, Add, Progress, x16 y72 w220 h1 Background22262E c22262E, 100
    Gui, Font, s9 Bold cWhite, Segoe UI
    Gui, Add, Button, x152 y84 w84 h28 Default gNextStep BackgroundTrans, Next
    Gui, Font, s9 Norm cWhite, Segoe UI
    Ui_ApplyDarkTheme("1")
    Gui, Show, w252 h126, Language Selection
    Return
}

NextStep:
    Gui, Submit, NoHide
    GuiControlGet, BotLanguage, , ui_BotLanguage
    botConfig.set("BotLanguage", BotLanguage, "General")
    botConfig.set("IsLanguageSet", 1, "General")
    langMap := { "English": "en", "中文": "cn", "日本語": "jp", "Deutsch": "de" }
    botConfig.set("defaultBotLanguage", (langMap.HasKey(botConfig.get("BotLanguage")) ? langMap[botConfig.get("BotLanguage")] : 1), "General")
    botLang := botConfig.get("defaultBotLanguage")
    dict := dictionaryData[botLang]
    Gui, Destroy

    RegRead, proxyEnabled, HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Internet Settings, ProxyEnable
    if (!botConfig.get("debugMode") && !botConfig.get("shownLicense")) {
        MsgBox, 64, % dict["Title"], % dict["Content"]
        botConfig.set("shownLicense", 1, "General")
        if (proxyEnabled)
            MsgBox, 64,, % dict["Notice"]
    }

    CleanupLogs()
    LogInfo("PTCGPB started | version=" . localVersion . " | AHK=" . A_AhkVersion . " | OS=" . A_OSVersion . (A_Is64bitOS ? " x64" : " x86") . " | DPI=" . A_ScreenDPI . " | language=" . botConfig.get("BotLanguage") . " | dir=" . A_ScriptDir)
    if (botConfig.get("automaticUpdateChecks"))
        CheckForUpdate(false)
    PTCGPB_CheckHelperPrograms()
    RapidOcr_EnsureInstalled()

    scriptName := StrReplace(A_ScriptName, ".ahk")
    winTitle := scriptName

    ; Reset InjectionCycleCount in all Scripts/*.ini files on startup
    Loop, Files, %A_ScriptDir%\Scripts\*.ini
    {
        IniRead, cycleCount, %A_LoopFileFullPath%, Metrics, InjectionCycleCount, ERROR
        if (cycleCount != "ERROR" && cycleCount != 0)
            IniWrite, 0, %A_LoopFileFullPath%, Metrics, InjectionCycleCount
    }

    Gui,+HWNDSGUI -Resize
    Gui, Color, 0B0C0E, 15171B
    Gui, Font, s9 Norm cWhite, Segoe UI
    MainGuiName := SGUI

    ; === Column 1 (x16, w238): Friend ID, Instance Settings, Bot Settings ===
    Ui_AddSectionHeader("1", 16, 14, 238, "FRIEND ID", "E5E9F0")
    Gui, Add, Edit, vui_FriendID x16 y32 w238 h22 +Multi -VScroll -WantReturn -Wrap -E0x200 +HwndhMainFriendId cWhite, % ((botConfig.get("FriendID") || botConfig.get("FriendID") = "ERROR") ? botConfig.get("FriendID") : "")
    g_frameFriendID := Ui_AddInputFrame("1", 16, 32, 238, 22)
    SpecialEventMgr_PadEdit(hMainFriendId, 6, 3)

    if (botConfig.get("deleteMethod") != "Inject Wonderpick 96P+") {
        GuiControl, Hide, ui_FriendID
        Ui_SetHwndsVisible("1", g_frameFriendID, false)
    }

    ; =================== UI - Instance Settings ===================
    Ui_AddSectionHeader("1", 16, 74, 238, Format("{:U}", GuiLabel(dict["InstanceSettings"])), "E5E9F0")

    Gui, Add, Text, x16 y95 w180 cD0D0D0, % GuiLabel(dict["Txt_Instances"])
    Gui, Add, Edit, vui_Instances x204 y92 w50 h22 +Multi -VScroll -WantReturn -Wrap -E0x200 +HwndhMainInstances cWhite Center, % botConfig.get("Instances")
    Ui_AddInputFrame("1", 204, 92, 50, 22)
    SpecialEventMgr_PadEdit(hMainInstances, 2, 3)

    Gui, Add, Text, x16 y123 w120 cD0D0D0, % GuiLabel(dict["Txt_Columns"])
    Gui, Add, Button, x140 y120 w58 h22 gArrangeWindows BackgroundTrans, % dict["btn_arrange"]
    Gui, Add, Edit, vui_Columns x204 y120 w50 h22 +Multi -VScroll -WantReturn -Wrap -E0x200 +HwndhMainCols cWhite Center, % botConfig.get("Columns")
    Ui_AddInputFrame("1", 204, 120, 50, 22)
    SpecialEventMgr_PadEdit(hMainCols, 2, 3)

    Gui, Add, Text, x16 y151 w180 cD0D0D0, % GuiLabel(dict["Txt_InstanceStartDelay"])
    Gui, Add, Edit, vui_instanceStartDelay x204 y148 w50 h22 +Multi -VScroll -WantReturn -Wrap -E0x200 +HwndhMainDelay cWhite Center, % botConfig.get("instanceStartDelay")
    Ui_AddInputFrame("1", 204, 148, 50, 22)
    SpecialEventMgr_PadEdit(hMainDelay, 2, 3)

    startupMethod := Trim(botConfig.get("deleteMethod"))
    runMainVisible := (startupMethod = "Inject Wonderpick 96P+") ? "" : " Hidden"
    mainsVisibleBool := (startupMethod = "Inject Wonderpick 96P+" && botConfig.get("runMain"))
    mainsVisible := mainsVisibleBool ? "" : " Hidden"
    Gui, Add, Checkbox, % (botConfig.get("runMain") ? "Checked" : "") " vui_runMain gmainSettings x16 y178 w180 cD8DEE9" . runMainVisible, % GuiLabel(dict["Txt_runMain"])
    Gui, Add, Edit, % "vui_Mains x204 y176 w50 h22 +Multi -VScroll -WantReturn -Wrap -E0x200 +HwndhMainMains cWhite Center" . mainsVisible, % botConfig.get("Mains")
    g_frameMains := Ui_AddInputFrame("1", 204, 176, 50, 22)
    SpecialEventMgr_PadEdit(hMainMains, 2, 3)
    if (!mainsVisibleBool)
        Ui_SetHwndsVisible("1", g_frameMains, false)

    ; =================== UI - Bot Settings ===================
    botMethod := botConfig.get("deleteMethod")
    Ui_AddSectionHeader("1", 16, 216, 238, Format("{:U}", GuiLabel(dict["BotSettings"])), "4ADE80")

    defaultDelete := 1
    if (botMethod = "Create Bots (13P)")
        defaultDelete := 1
    else if (botMethod = "Inject 13P+")
        defaultDelete := 2
    else if (botMethod = "Inject Wonderpick 96P+")
        defaultDelete := 3
    else if (botMethod = "Inject Rewards")
        defaultDelete := 4
    else if (botMethod = "Rename Account")
        defaultDelete := 5
    else if (botMethod = "Battle Tutorial")
        defaultDelete := 6
    Gui, Add, DropDownList, vui_deleteMethod gdeleteSettings choose%defaultDelete% x16 y236 w238 Background15171B cWhite, Create Bots (13P)|Inject 13P+|Inject Wonderpick 96P+|Inject Rewards|Rename Account|Battle Tutorial

    botY_minPacks := 268
    botY_pack := 296
    botY_open := botY_pack + 22
    botY_spend := botY_open + 22
    botY_tenPack := -100
    botY_hourglassCount := -100
    if (botMethod = "Inject 13P+") {
        botY_open := 268
        botY_spend := botY_open + 22
        botY_tenPack := botY_spend + 22
        botY_hourglassCount := botY_tenPack + 22
    } else if (botMethod = "Inject Wonderpick 96P+") {
        botY_hourglassCount := botY_spend + 22
    }

    minPacksVisible := (botMethod = "Inject Wonderpick 96P+")
    Gui, Add, Text, % "vui_injectWonderpickMinPacksText x16 y" . (botY_minPacks + 3) . " w180 cD0D0D0" . (minPacksVisible ? "" : " Hidden"), Min Packs
    Gui, Add, Edit, % "vui_injectWonderpickMinPacks x204 y" . botY_minPacks . " w50 h22 +Multi -VScroll -WantReturn -Wrap -E0x200 +HwndhMainMinPacks cWhite Center" . (minPacksVisible ? "" : " Hidden"), % botConfig.get("injectWonderpickMinPacks")
    g_frameMinPacks := Ui_AddInputFrame("1", 204, botY_minPacks, 50, 22)
    SpecialEventMgr_PadEdit(hMainMinPacks, 2, 3)
    if (!minPacksVisible)
        Ui_SetHwndsVisible("1", g_frameMinPacks, false)

    Gui, Add, Checkbox, % (botConfig.get("packMethod") ? "Checked" : "") " vui_packMethod x16 y" . botY_pack . " w238 h20 cD8DEE9" . (minPacksVisible ? "" : " Hidden"), % dict["Txt_packMethod"]
    Gui, Add, Checkbox, % (botConfig.get("openExtraPack") ? "Checked" : "") " vui_openExtraPack gopenExtraPackSettings x16 y" . botY_open . " w238 h20 cD8DEE9" . ((botMethod = "Inject Wonderpick 96P+" || botMethod = "Inject 13P+") ? "" : " Hidden"), % dict["Txt_openExtraPack"]
    hourglassSpendUiHidden := (botMethod = "Create Bots (13P)" || botMethod = "Inject Rewards" || botMethod = "Rename Account" || botMethod = "Claim Shop Packs" || botMethod = "Battle Tutorial") ? " Hidden" : ""
    hourglassPackCountVisible := (hourglassSpendUiHidden = "" && botConfig.get("spendHourGlass"))
    hourglassPackCountUiHidden := hourglassPackCountVisible ? "" : " Hidden"
    hourglassTenPackUiHidden := (botMethod != "Inject 13P+" || !botConfig.get("spendHourGlass")) ? " Hidden" : ""
    Gui, Add, Checkbox, % (botConfig.get("spendHourGlass") ? "Checked" : "") " vui_spendHourGlass gspendHourGlassSettings x16 y" . botY_spend . " w238 h20 cD8DEE9" . hourglassSpendUiHidden, % dict["Txt_spendHourGlass"]
    Gui, Add, Checkbox, % (botConfig.get("hourglassTenPackOpening") ? "Checked" : "") " vui_hourglassTenPackOpening x16 y" . botY_tenPack . " w238 h20 cD8DEE9" . hourglassTenPackUiHidden, % dict["Txt_hourglassTenPackOpening"]
    Gui, Add, Text, % "vui_spendHourglassPackCountText x32 y" . (botY_hourglassCount + 3) . " w164 h20 cD0D0D0" . hourglassPackCountUiHidden, % dict["Txt_spendHourglassPackCount"]
    Gui, Add, Edit, % "vui_spendHourglassPackCount x204 y" . botY_hourglassCount . " w50 h22 +Multi -VScroll -WantReturn -Wrap -E0x200 +HwndhMainHgCount cWhite Center" . hourglassPackCountUiHidden, % botConfig.get("spendHourglassPackCount")
    g_frameHourglassCount := Ui_AddInputFrame("1", 204, botY_hourglassCount, 50, 22)
    SpecialEventMgr_PadEdit(hMainHgCount, 2, 3)
    if (!hourglassPackCountVisible)
        Ui_SetHwndsVisible("1", g_frameHourglassCount, false)

    botY_sort := 434
    Gui, Add, Progress, x16 y422 w238 h1 Background22262E c22262E vui_SortByDivider, 100
    Gui, Add, Text, x16 y437 w72 cD0D0D0 vui_SortByText, % GuiLabel(dict["SortByText"])
    sortOption := 1
    if (botConfig.get("injectSortMethod") = "ModifiedDesc")
        sortOption := 2
    else if (botConfig.get("injectSortMethod") = "PacksAsc")
        sortOption := 3
    else if (botConfig.get("injectSortMethod") = "PacksDesc")
        sortOption := 4
    else if (botConfig.get("injectSortMethod") = "LastLoginAsc")
        sortOption := 5
    Gui, Add, DropDownList, % "vui_SortByDropdown gSortByDropdownHandler choose" . sortOption . " x92 y" . botY_sort . " w162 Background15171B cWhite", Oldest First|Newest First|Fewest Packs First|Most Packs First|Oldest Last Login

    shopPackUiHidden := " Hidden"
    Gui, Add, Text, % "vui_ShopPackText x16 y271 w86 cD0D0D0" . shopPackUiHidden, Select Pack
    Gui, Add, Button, % "vui_ShopPackButton gShowShopPackSelection x106 y267 w148 h24 BackgroundTrans" . shopPackUiHidden, Loading...
    UpdateShopPackButtonText()

    Gui, Add, Text, x16 y271 w112 cD0D0D0 vui_AccountNameText, % GuiLabel(dict["Txt_AccountName"])
    Gui, Add, Edit, vui_AccountName x134 y268 w120 h22 +Multi -VScroll -WantReturn -Wrap -E0x200 +HwndhMainAccName cWhite Center, % botConfig.get("AccountName")
    g_frameAccountName := Ui_AddInputFrame("1", 134, 268, 120, 22)
    SpecialEventMgr_PadEdit(hMainAccName, 4, 3)

    GuiControlGet, curMethod, , ui_deleteMethod
    UpdateBotSettingsLayout(curMethod)
    UpdateHourglassPackCountVisibility(curMethod)
    if (curMethod = "Create Bots (13P)" || curMethod = "Rename Account") {
        GuiControl, Hide, ui_FriendID
        Ui_SetHwndsVisible("1", g_frameFriendID, false)
        if (curMethod = "Create Bots (13P)") {
            GuiControl, Hide, ui_SortByDivider
            GuiControl, Hide, ui_SortByText
            GuiControl, Hide, ui_SortByDropdown
        }
    } else {
        GuiControl, Hide, ui_AccountNameText
        GuiControl, Hide, ui_AccountName
        Ui_SetHwndsVisible("1", g_frameAccountName, false)
    }

    ; === Vertical Divider 1 ===
    Gui, Add, Progress, x266 y14 w1 h448 Background22262E c22262E, 100

    ; === Column 2 (x278, w236): Feature Buttons & Timing ===
    Ui_AddSectionHeader("1", 278, 14, 236, Format("{:U}", GuiLabel(dict["PackHeading"])), "FFD700")
    Gui, Add, Button, x278 y31 w236 h24 gShowPackSelection vui_PackSelectionButton BackgroundTrans, Loading...
    UpdatePackSelectionButtonText()

    Ui_AddSectionHeader("1", 278, 68, 236, Format("{:U}", GuiLabel(dict["CardDetection"])), "FF5522")
    Gui, Add, Button, x278 y85 w236 h24 gShowCardDetection vui_CardDetectionButton BackgroundTrans, Loading...
    UpdateCardDetectionButtonText()

    Ui_AddSectionHeader("1", 278, 122, 236, Format("{:U}", GuiLabel(dict["SaveForTrade"])), "5C85FF")
    Gui, Add, Button, x278 y139 w236 h24 gShowS4TSettings vui_S4TButton BackgroundTrans, Loading...
    Gui, Add, Button, x278 y167 w115 h22 gOpenCardDatabase vui_OpenCardDbButton BackgroundTrans, Card Database
    Gui, Add, Button, x399 y167 w115 h22 gShowShareSettings vui_ShareSettingsButton BackgroundTrans, Loading...
    UpdateS4TButtonText()
    UpdateShareSettingsButtonText()

    Ui_AddSectionHeader("1", 278, 202, 236, Format("{:U}", GuiLabel(dict["GroupSettings"])), "E5E9F0")
    Gui, Add, Button, x278 y219 w236 h24 gShowGroupRerollSettings vui_GroupRerollButton BackgroundTrans, Loading...
    UpdateGroupRerollButtonText()

    Ui_AddSectionHeader("1", 278, 256, 236, Format("{:U}", GuiLabel(dict["DiscordSettingsHeading"])), "38BDF8")
    Gui, Add, Button, x278 y273 w236 h24 gShowDiscordSettings vui_DiscordSettingsButton BackgroundTrans, Loading...
    UpdateDiscordSettingsButtonText()

    Ui_AddSectionHeader("1", 278, 310, 236, Format("{:U}", GuiLabel(dict["TimeSettings"])), "B088F9")

    Gui, Add, Text, x278 y331 w178 cD0D0D0, % GuiLabel(dict["Txt_Delay"])
    Gui, Add, Edit, vui_Delay x464 y329 w50 h20 +Multi -VScroll -WantReturn -Wrap -E0x200 +HwndhMainTDelay cWhite Center, % botConfig.get("Delay")
    Ui_AddInputFrame("1", 464, 329, 50, 20)
    SpecialEventMgr_PadEdit(hMainTDelay, 2, 2)

    Gui, Add, Text, x278 y358 w178 cD0D0D0, % GuiLabel(dict["Txt_SwipeSpeed"])
    Gui, Add, Edit, vui_swipeSpeed x464 y356 w50 h20 +Multi -VScroll -WantReturn -Wrap -E0x200 +HwndhMainTSwipe cWhite Center, % botConfig.get("swipeSpeed")
    Ui_AddInputFrame("1", 464, 356, 50, 20)
    SpecialEventMgr_PadEdit(hMainTSwipe, 2, 2)

    Gui, Add, Text, x278 y385 w178 cD0D0D0, % GuiLabel(dict["Txt_WaitTime"])
    Gui, Add, Edit, vui_waitTime x464 y383 w50 h20 +Multi -VScroll -WantReturn -Wrap -E0x200 +HwndhMainTWait cWhite Center, % botConfig.get("waitTime")
    g_frameWaitTime := Ui_AddInputFrame("1", 464, 383, 50, 20)
    SpecialEventMgr_PadEdit(hMainTWait, 2, 2)
    if (curMethod != "Inject Wonderpick 96P+") {
        GuiControl, Hide, ui_waitTime
        Ui_SetHwndsVisible("1", g_frameWaitTime, false)
    }

    Gui, Add, Text, x278 y412 w178 cD0D0D0, % GuiLabel(dict["Txt_ClickDelayMin"])
    Gui, Add, Edit, vui_clickDelayMin x464 y410 w50 h20 +Multi -VScroll -WantReturn -Wrap -E0x200 +HwndhMainTCMin cWhite Center, % botConfig.get("clickDelayMin")
    Ui_AddInputFrame("1", 464, 410, 50, 20)
    SpecialEventMgr_PadEdit(hMainTCMin, 2, 2)

    Gui, Add, Text, x278 y439 w178 cD0D0D0, % GuiLabel(dict["Txt_ClickDelayMax"])
    Gui, Add, Edit, vui_clickDelayMax x464 y437 w50 h20 +Multi -VScroll -WantReturn -Wrap -E0x200 +HwndhMainTCMax cWhite Center, % botConfig.get("clickDelayMax")
    Ui_AddInputFrame("1", 464, 437, 50, 20)
    SpecialEventMgr_PadEdit(hMainTCMax, 2, 2)

    ; === Vertical Divider 2 ===
    Gui, Add, Progress, x526 y14 w1 h448 Background22262E c22262E, 100

    ; === Column 3 (x538, w226): App Info, Actions, Controls ===
    Gui, Font, s13 Bold cWhite, Segoe UI
    Gui, Add, Text, x538 y18 w226 h24 Center BackgroundTrans, % dict["title_main"]
    Gui, Font, s9 Bold c7AA2F7, Segoe UI
    Gui, Add, Text, x538 y45 w226 h18 Center BackgroundTrans, % localVersion
    Gui, Font, s8 Norm c9AA0A6, Segoe UI
    Gui, Add, Text, x538 y67 w226 h16 Center BackgroundTrans, Release: %repoUser%/%repoName%
    Gui, Add, Text, x538 y85 w226 h16 Center BackgroundTrans, Developers: Lean && xedranort

    Gui, Add, Progress, x538 y110 w226 h1 Background22262E c22262E, 100

    forceInjectVisible := InStr(botMethod, "Inject") ? "" : " Hidden"
    Gui, Font, s9 Norm cWhite, Segoe UI
    Gui, Add, Checkbox, % (botConfig.get("forceInjectAccounts") ? "Checked" : "") " vui_forceInjectAccounts x538 y124 w226 cD8DEE9" . forceInjectVisible, Force inject accounts
    Gui, Add, Button, x538 y148 w226 h24 gClearForceInjectFlags BackgroundTrans, Clear force inject flags

    Gui, Add, Progress, x538 y182 w226 h1 Background22262E c22262E, 100

    Gui, Font, s9 Norm cWhite, Segoe UI
    Gui, Add, Picture, gOpenDiscord x578 y196 w32 h32, %A_ScriptDir%\GUI\Images\discord-icon.png
    Gui, Add, Picture, gOpenToolTip x635 y196 w32 h32, %A_ScriptDir%\GUI\Images\help-icon.png
    Gui, Add, Picture, gShowToolsAndSystemSettings vui_ToolsPicture x692 y197 w30 h30, %A_ScriptDir%\GUI\Images\tools-icon.png

    Gui, Add, Progress, x538 y240 w226 h1 Background22262E c22262E, 100

    Gui, Font, s10 Bold cWhite, Segoe UI
    Gui, Add, Button, x538 y254 w226 h34 gBalanceXMLs BackgroundTrans, % dict["btn_balance"]
    Gui, Add, Button, x538 y298 w226 h34 gLaunchAllMumu BackgroundTrans, % dict["btn_mumu"]
    Gui, Add, Button, gSave vui_StartBotButton x538 y342 w226 h36 Default, Start Bot

    Gui, Font, s8 Norm c80868E, Segoe UI
    Gui, Add, Text, x538 y444 w226 Center BackgroundTrans, CC BY-NC 4.0 international license
    Gui, Font, s9 Norm cWhite, Segoe UI

    HelpTT_Init()

    Ui_SetButtonAccent("1", "ui_OpenCardDbButton", 0x12485B, 0x185C74, 0x0D3645, 0x2C7D9B, 0x429BB8)
    Ui_ApplyDarkTheme("1")
    Gui, Show, w%GUI_WIDTH% h%GUI_HEIGHT%, Arturo's PTCGP BOT
    g_mainGuiBuilt := true
    WinRestore, Arturo's PTCGP BOT
    GuiControl, Focus, ui_StartBotButton
    PTCGPB_DisableMainWindowMaximize(MainGuiName)

    SetTimer, AccountMetadata_StartupSnapshot, -150
    SetTimer, AccountMetadata_PeriodicSnapshot, % (AccountMetadata_SnapshotIntervalHours * 3600000)

Return

mainSettings:
    global g_runMainPref, g_mainsPref, g_frameMains
    Gui, Submit, NoHide
    GuiControlGet, isMainChecked, , ui_runMain
    visible := isMainChecked ? "Show" : "Hide"
    GuiControl, %visible%, ui_Mains
    Ui_SetHwndsVisible("1", g_frameMains, isMainChecked ? true : false)
    GuiControlGet, curDeleteMethod, , ui_deleteMethod
    if (curDeleteMethod = "Inject Wonderpick 96P+") {
        g_runMainPref := isMainChecked ? 1 : 0
        GuiControlGet, curMains, , ui_Mains
        if (curMains != "")
            g_mainsPref := curMains
    }
return

deleteSettings:
    global g_runMainPref, g_mainsPref, g_prevDeleteMethod
    global g_frameFriendID, g_frameMains, g_frameMinPacks, g_frameAccountName, g_frameWaitTime
    Gui, Submit, NoHide

    GuiControlGet, curDeleteMethod, , ui_deleteMethod
    curDeleteMethod := Trim(curDeleteMethod)
    if (curDeleteMethod = "")
        curDeleteMethod := Trim(botConfig.get("deleteMethod"))
    if (g_prevDeleteMethod = "Inject Wonderpick 96P+" && curDeleteMethod != "Inject Wonderpick 96P+") {
        GuiControlGet, snapRunMain, , ui_runMain
        GuiControlGet, snapMains, , ui_Mains
        g_runMainPref := snapRunMain ? 1 : 0
        if (snapMains != "")
            g_mainsPref := snapMains
    }
    if (curDeleteMethod != "Inject Wonderpick 96P+") {
        ; Save-for-trade Wonderpick-inject knobs only matter in Inject Wonderpick mode.
        botConfig.set("s4tWP", 0, "SaveForTrade")
        botConfig.set("s4tWPMinCards", 1, "SaveForTrade")
    }
    UpdateBotSettingsLayout(curDeleteMethod)

    if (curDeleteMethod = "Create Bots (13P)") {
        GuiControl, Hide, ui_FriendID
        Ui_SetHwndsVisible("1", g_frameFriendID, false)
        GuiControl, Hide, ui_spendHourGlass
        GuiControl, Hide, ui_hourglassTenPackOpening
        GuiControl, Hide, ui_spendHourglassPackCountText
        GuiControl, Hide, ui_spendHourglassPackCount
        GuiControl, Hide, ui_packMethod
        GuiControl, Hide, ui_injectWonderpickMinPacksText
        GuiControl, Hide, ui_injectWonderpickMinPacks
        Ui_SetHwndsVisible("1", g_frameMinPacks, false)
        GuiControl, Hide, ui_openExtraPack
        GuiControl, Hide, ui_SortByDivider
        GuiControl, Hide, ui_SortByText
        GuiControl, Hide, ui_SortByDropdown
        GuiControl, Show, ui_AccountNameText
        GuiControl, Show, ui_AccountName
        Ui_SetHwndsVisible("1", g_frameAccountName, true)
        GuiControl, Hide, ui_WaitTime
        Ui_SetHwndsVisible("1", g_frameWaitTime, false)
        ; FriendID kept stored but only used when deleteMethod = "Inject Wonderpick 96P+"
    } else if (curDeleteMethod = "Inject Wonderpick 96P+") {
        GuiControl, Show, ui_FriendID
        Ui_SetHwndsVisible("1", g_frameFriendID, true)
        GuiControl, Show, ui_spendHourGlass
        GuiControl, Hide, ui_hourglassTenPackOpening
        GuiControl, Show, ui_spendHourglassPackCountText
        GuiControl, Show, ui_spendHourglassPackCount
        GuiControl, Show, ui_packMethod
        GuiControl, Show, ui_injectWonderpickMinPacksText
        GuiControl, Show, ui_injectWonderpickMinPacks
        Ui_SetHwndsVisible("1", g_frameMinPacks, true)
        GuiControl, Show, ui_openExtraPack
        GuiControl, Show, ui_SortByDivider
        GuiControl, Show, ui_SortByText
        GuiControl, Show, ui_SortByDropdown
        GuiControl, Hide, ui_AccountNameText
        GuiControl, Hide, ui_AccountName
        Ui_SetHwndsVisible("1", g_frameAccountName, false)
        GuiControl, Show, ui_WaitTime
        Ui_SetHwndsVisible("1", g_frameWaitTime, true)
        GuiControl, Show, ui_runMain
        GuiControl,, ui_runMain, %g_runMainPref%
        GuiControl,, ui_Mains, %g_mainsPref%
        visible := g_runMainPref ? "Show" : "Hide"
        GuiControl, %visible%, ui_Mains
        Ui_SetHwndsVisible("1", g_frameMains, g_runMainPref ? true : false)
    } else if (curDeleteMethod = "Inject 13P+") {
        GuiControl, Hide, ui_FriendID
        Ui_SetHwndsVisible("1", g_frameFriendID, false)
        GuiControl, Show, ui_spendHourGlass
        GuiControl, Show, ui_hourglassTenPackOpening
        GuiControl, Show, ui_spendHourglassPackCountText
        GuiControl, Show, ui_spendHourglassPackCount
        GuiControl, Hide, ui_packMethod
        GuiControl, Hide, ui_injectWonderpickMinPacksText
        GuiControl, Hide, ui_injectWonderpickMinPacks
        Ui_SetHwndsVisible("1", g_frameMinPacks, false)
        GuiControl, Show, ui_openExtraPack
        GuiControl, Show, ui_SortByDivider
        GuiControl, Show, ui_SortByText
        GuiControl, Show, ui_SortByDropdown
        GuiControl, Hide, ui_AccountNameText
        GuiControl, Hide, ui_AccountName
        Ui_SetHwndsVisible("1", g_frameAccountName, false)
        GuiControl, Hide, ui_WaitTime
        Ui_SetHwndsVisible("1", g_frameWaitTime, false)
        ; FriendID kept stored but only used when deleteMethod = "Inject Wonderpick 96P+"
    } else if (curDeleteMethod = "Inject Rewards") {
        GuiControl, Hide, ui_FriendID
        Ui_SetHwndsVisible("1", g_frameFriendID, false)
        GuiControl, Hide, ui_spendHourGlass
        GuiControl, Hide, ui_hourglassTenPackOpening
        GuiControl, Hide, ui_spendHourglassPackCountText
        GuiControl, Hide, ui_spendHourglassPackCount
        GuiControl, Hide, ui_packMethod
        GuiControl, Hide, ui_injectWonderpickMinPacksText
        GuiControl, Hide, ui_injectWonderpickMinPacks
        Ui_SetHwndsVisible("1", g_frameMinPacks, false)
        GuiControl, Hide, ui_openExtraPack
        GuiControl, Show, ui_SortByDivider
        GuiControl, Show, ui_SortByText
        GuiControl, Show, ui_SortByDropdown
        GuiControl, Hide, ui_AccountNameText
        GuiControl, Hide, ui_AccountName
        Ui_SetHwndsVisible("1", g_frameAccountName, false)
        GuiControl, Hide, ui_WaitTime
        Ui_SetHwndsVisible("1", g_frameWaitTime, false)
    } else if (curDeleteMethod = "Rename Account") {
        GuiControl, Hide, ui_FriendID
        Ui_SetHwndsVisible("1", g_frameFriendID, false)
        GuiControl, Hide, ui_spendHourGlass
        GuiControl, Hide, ui_hourglassTenPackOpening
        GuiControl, Hide, ui_spendHourglassPackCountText
        GuiControl, Hide, ui_spendHourglassPackCount
        GuiControl, Hide, ui_packMethod
        GuiControl, Hide, ui_injectWonderpickMinPacksText
        GuiControl, Hide, ui_injectWonderpickMinPacks
        Ui_SetHwndsVisible("1", g_frameMinPacks, false)
        GuiControl, Hide, ui_openExtraPack
        GuiControl, Show, ui_SortByDivider
        GuiControl, Show, ui_SortByText
        GuiControl, Show, ui_SortByDropdown
        GuiControl, Show, ui_AccountNameText
        GuiControl, Show, ui_AccountName
        Ui_SetHwndsVisible("1", g_frameAccountName, true)
        GuiControl, Hide, ui_WaitTime
        Ui_SetHwndsVisible("1", g_frameWaitTime, false)
    } else if (curDeleteMethod = "Claim Shop Packs") {
        GuiControl, Hide, ui_FriendID
        Ui_SetHwndsVisible("1", g_frameFriendID, false)
        GuiControl, Hide, ui_spendHourGlass
        GuiControl, Hide, ui_hourglassTenPackOpening
        GuiControl, Hide, ui_spendHourglassPackCountText
        GuiControl, Hide, ui_spendHourglassPackCount
        GuiControl, Hide, ui_packMethod
        GuiControl, Hide, ui_injectWonderpickMinPacksText
        GuiControl, Hide, ui_injectWonderpickMinPacks
        Ui_SetHwndsVisible("1", g_frameMinPacks, false)
        GuiControl, Hide, ui_openExtraPack
        GuiControl, Show, ui_SortByDivider
        GuiControl, Show, ui_SortByText
        GuiControl, Show, ui_SortByDropdown
        GuiControl, Hide, ui_AccountNameText
        GuiControl, Hide, ui_AccountName
        Ui_SetHwndsVisible("1", g_frameAccountName, false)
        GuiControl, Hide, ui_WaitTime
        Ui_SetHwndsVisible("1", g_frameWaitTime, false)
    } else if (curDeleteMethod = "Battle Tutorial") {
        GuiControl, Hide, ui_FriendID
        Ui_SetHwndsVisible("1", g_frameFriendID, false)
        GuiControl, Hide, ui_spendHourGlass
        GuiControl, Hide, ui_hourglassTenPackOpening
        GuiControl, Hide, ui_spendHourglassPackCountText
        GuiControl, Hide, ui_spendHourglassPackCount
        GuiControl, Hide, ui_packMethod
        GuiControl, Hide, ui_injectWonderpickMinPacksText
        GuiControl, Hide, ui_injectWonderpickMinPacks
        Ui_SetHwndsVisible("1", g_frameMinPacks, false)
        GuiControl, Hide, ui_openExtraPack
        GuiControl, Show, ui_SortByDivider
        GuiControl, Show, ui_SortByText
        GuiControl, Show, ui_SortByDropdown
        GuiControl, Hide, ui_AccountNameText
        GuiControl, Hide, ui_AccountName
        Ui_SetHwndsVisible("1", g_frameAccountName, false)
        GuiControl, Hide, ui_WaitTime
        Ui_SetHwndsVisible("1", g_frameWaitTime, false)
    }

    shopPackVisible := (curDeleteMethod = "Claim Shop Packs") ? "Show" : "Hide"
    GuiControl, %shopPackVisible%, ui_ShopPackText
    GuiControl, %shopPackVisible%, ui_ShopPackButton

    if (curDeleteMethod != "Inject Wonderpick 96P+") {
        GuiControl,, ui_runMain, 0
        GuiControl, Hide, ui_runMain
        GuiControl, Hide, ui_Mains
        Ui_SetHwndsVisible("1", g_frameMains, false)
    }
    GuiControl, % (InStr(curDeleteMethod, "Inject") ? "Show" : "Hide"), ui_forceInjectAccounts
    UpdateHourglassPackCountVisibility(curDeleteMethod)
    g_prevDeleteMethod := curDeleteMethod
    UpdateCardDetectionButtonText()
    UpdateShareSettingsButtonText()
return

openExtraPackSettings:
    Gui, Submit, NoHide
    GuiControlGet, openExtraPackChecked, , ui_openExtraPack
    if (openExtraPackChecked) {
        botConfig.set("openExtraPack", 1, "General")
        botConfig.set("spendHourGlass", 0, "General")
        GuiControl,, ui_spendHourGlass, 0
    } else {
        botConfig.set("openExtraPack", 0, "General")
    }
    UpdateHourglassPackCountVisibility()
Return

spendHourGlassSettings:
    Gui, Submit, NoHide
    GuiControlGet, spendHourGlassChecked, , ui_spendHourGlass
    if (spendHourGlassChecked) {
        botConfig.set("openExtraPack", 0, "General")
        botConfig.set("spendHourGlass", 1, "General")
        GuiControl,, ui_openExtraPack, 0
    } else {
        botConfig.set("spendHourGlass", 0, "General")
    }
    UpdateHourglassPackCountVisibility()
Return

SortByDropdownHandler:
    Gui, Submit, NoHide
    GoSub, saveSortOption
return

saveSortOption:
    GuiControlGet, selectedOption,, ui_SortByDropdown
    if (selectedOption = "Oldest First")
        botConfig.set("injectSortMethod", "ModifiedAsc", "General")
    else if (selectedOption = "Newest First")
        botConfig.set("injectSortMethod", "ModifiedDesc", "General")
    else if (selectedOption = "Fewest Packs First")
        botConfig.set("injectSortMethod", "PacksAsc", "General")
    else if (selectedOption = "Most Packs First")
        botConfig.set("injectSortMethod", "PacksDesc", "General")
    else if (selectedOption = "Oldest Last Login")
        botConfig.set("injectSortMethod", "LastLoginAsc", "General")
    else
        botConfig.set("injectSortMethod", "ModifiedAsc", "General")
return

UpdateDiscordSettingsButtonText() {
    global botConfig, dict

    activeProfile := botConfig.get("groupRerollEnabled") ? "Group" : "Solo"
    activeWebhook := botConfig.get("groupRerollEnabled") ? botConfig.get("groupRerollDiscordWebhookURL") : botConfig.get("discordWebhookURL")
    statusText := dict["btn_discord"]
    fontColor := "cWhite"

    if (activeWebhook = "") {
        statusText := activeProfile . " webhook missing"
        fontColor := "cE06C75"
        btnRgb := 0xE06C75
    } else {
        statusText := activeProfile . " Discord configured"
        fontColor := "cWhite"
        btnRgb := ""
    }

    Gui, Font, s9 Norm %fontColor%, Segoe UI
    GuiControl, Font, ui_DiscordSettingsButton
    GuiControl,, ui_DiscordSettingsButton, %statusText%
    Ui_SetButtonTextColor("ui_DiscordSettingsButton", btnRgb)
    Gui, Font, s9 Norm cWhite, Segoe UI
}

ShowDiscordSettings:
    HelpTT_DismissForClick()
    ShowDiscordSettingsPopup(A_GuiControl)
return

ShowDiscordSettingsPopup(anchorCtl := "") {
    global botConfig, dict, ui_TestDiscordWebhooksButton

    Gui, Submit, NoHide
    popupWidth := 560
    popupAnchor := Trim(anchorCtl)

    Gui, DiscordSettingsSelect:Destroy
    Gui, DiscordSettingsSelect:New, +ToolWindow -MaximizeBox -MinimizeBox +LastFound, Discord Settings
    Gui, DiscordSettingsSelect:Color, 0B0C0E, 15171B
    Gui, DiscordSettingsSelect:Font, s9 Norm cWhite, Segoe UI

    ; === Top 2-Column Split: Solo vs Group Reroll ===
    y1 := 14
    Ui_AddSectionHeader("DiscordSettingsSelect", 16, y1, 254, "SOLO REROLL INJECTWP", "E5E9F0")
    y1 += 18
    Gui, DiscordSettingsSelect:Add, Text, x16 y%y1% w254 cD0D0D0, Discord ID
    y1 += 18
    Gui, DiscordSettingsSelect:Add, Edit, vui_soloDiscordUserId_Popup x16 y%y1% w254 h22 +Multi -VScroll -WantReturn -Wrap -E0x200 +HwndhDsSoloId cWhite, % botConfig.get("discordUserId")
    Ui_AddInputFrame("DiscordSettingsSelect", 16, y1, 254, 22)
    SpecialEventMgr_PadEdit(hDsSoloId, 6, 3)
    y1 += 28
    Gui, DiscordSettingsSelect:Add, Text, x16 y%y1% w254 cD0D0D0, Webhook URL
    y1 += 18
    Gui, DiscordSettingsSelect:Add, Edit, vui_soloDiscordWebhookURL_Popup x16 y%y1% w254 h22 +Multi -VScroll -WantReturn -Wrap -E0x200 +HwndhDsSoloUrl cWhite, % botConfig.get("discordWebhookURL")
    Ui_AddInputFrame("DiscordSettingsSelect", 16, y1, 254, 22)
    SpecialEventMgr_PadEdit(hDsSoloUrl, 6, 3)
    y1 += 28
    Gui, DiscordSettingsSelect:Add, Checkbox, % (botConfig.get("sendAccountXml") ? "Checked" : "") " vui_soloSendAccountXml_Popup x16 y" . y1 . " w254 cD8DEE9", Send Account XML

    y2 := 14
    Ui_AddSectionHeader("DiscordSettingsSelect", 290, y2, 254, "GROUP REROLL INJECTWP", "FF5522")
    y2 += 18
    Gui, DiscordSettingsSelect:Add, Text, x290 y%y2% w254 cD0D0D0, Discord ID
    y2 += 18
    Gui, DiscordSettingsSelect:Add, Edit, vui_groupDiscordUserId_Popup x290 y%y2% w254 h22 +Multi -VScroll -WantReturn -Wrap -E0x200 +HwndhDsGrpId cWhite, % botConfig.get("groupRerollDiscordUserId")
    Ui_AddInputFrame("DiscordSettingsSelect", 290, y2, 254, 22)
    SpecialEventMgr_PadEdit(hDsGrpId, 6, 3)
    y2 += 28
    Gui, DiscordSettingsSelect:Add, Text, x290 y%y2% w254 cD0D0D0, Webhook URL
    y2 += 18
    Gui, DiscordSettingsSelect:Add, Edit, vui_groupDiscordWebhookURL_Popup x290 y%y2% w254 h22 +Multi -VScroll -WantReturn -Wrap -E0x200 +HwndhDsGrpUrl cWhite, % botConfig.get("groupRerollDiscordWebhookURL")
    Ui_AddInputFrame("DiscordSettingsSelect", 290, y2, 254, 22)
    SpecialEventMgr_PadEdit(hDsGrpUrl, 6, 3)
    y2 += 28
    Gui, DiscordSettingsSelect:Add, Checkbox, % (botConfig.get("groupRerollSendAccountXml") ? "Checked" : "") " vui_groupSendAccountXml_Popup x290 y" . y2 . " w254 cD8DEE9", Send Account XML

    topH := y1 + 10
    Gui, DiscordSettingsSelect:Add, Progress, x280 y14 w1 h%topH% Background22262E c22262E, 100

    yPos := y1 + 26
    yPos += 10

    ; === Save for Trade ===
    Ui_AddSectionHeader("DiscordSettingsSelect", 16, yPos, 528, "SAVE FOR TRADE", "5C85FF")
    yPos += 20

    lblW := 176
    editX := 198
    editW := 346
    Gui, DiscordSettingsSelect:Add, Text, x16 y%yPos% w%lblW% cD0D0D0, Discord ID
    Gui, DiscordSettingsSelect:Add, Edit, vui_s4tDiscordUserId_Popup x%editX% y%yPos% w%editW% h22 +Multi -VScroll -WantReturn -Wrap -E0x200 +HwndhDsS4tId cWhite, % botConfig.get("s4tDiscordUserId")
    Ui_AddInputFrame("DiscordSettingsSelect", editX, yPos, editW, 22)
    SpecialEventMgr_PadEdit(hDsS4tId, 6, 3)
    yPos += 28

    Gui, DiscordSettingsSelect:Add, Text, x16 y%yPos% w%lblW% cD0D0D0, Webhook URL
    Gui, DiscordSettingsSelect:Add, Edit, vui_s4tDiscordWebhookURL_Popup x%editX% y%yPos% w%editW% h22 +Multi -VScroll -WantReturn -Wrap -E0x200 +HwndhDsS4tUrl cWhite, % botConfig.get("s4tDiscordWebhookURL")
    Ui_AddInputFrame("DiscordSettingsSelect", editX, yPos, editW, 22)
    SpecialEventMgr_PadEdit(hDsS4tUrl, 6, 3)
    yPos += 28

    Gui, DiscordSettingsSelect:Add, Checkbox, % (botConfig.get("s4tSendAccountXml") ? "Checked" : "") " vui_s4tSendAccountXml_Popup x16 y" . yPos . " w250 cD8DEE9", Send Account XML
    yPos += 26
    yPos += 10

    ; === Heartbeat ===
    Ui_AddSectionHeader("DiscordSettingsSelect", 16, yPos, 528, "HEARTBEAT", "38BDF8")
    yPos += 18

    Gui, DiscordSettingsSelect:Add, Checkbox, % (botConfig.get("heartBeat") ? "Checked" : "") " vui_heartBeat_Popup x16 y" . yPos . " w528 cD8DEE9", % dict["Txt_heartBeat"]
    yPos += 24

    Gui, DiscordSettingsSelect:Add, Text, x16 y%yPos% w%lblW% cD0D0D0, Name
    Gui, DiscordSettingsSelect:Add, Edit, vui_heartBeatName_Popup x%editX% y%yPos% w%editW% h22 +Multi -VScroll -WantReturn -Wrap -E0x200 +HwndhDsHbName cWhite, % botConfig.get("heartBeatName")
    Ui_AddInputFrame("DiscordSettingsSelect", editX, yPos, editW, 22)
    SpecialEventMgr_PadEdit(hDsHbName, 6, 3)
    yPos += 28

    Gui, DiscordSettingsSelect:Add, Text, x16 y%yPos% w%lblW% cD0D0D0, Solo HB Webhook URL
    Gui, DiscordSettingsSelect:Add, Edit, vui_heartBeatWebhookURL_Popup x%editX% y%yPos% w%editW% h22 +Multi -VScroll -WantReturn -Wrap -E0x200 +HwndhDsHbUrl cWhite, % botConfig.get("heartBeatWebhookURL")
    Ui_AddInputFrame("DiscordSettingsSelect", editX, yPos, editW, 22)
    SpecialEventMgr_PadEdit(hDsHbUrl, 6, 3)
    yPos += 28

    Gui, DiscordSettingsSelect:Add, Text, x16 y%yPos% w%lblW% cD0D0D0, Solo Detailed HB Webhook URL
    Gui, DiscordSettingsSelect:Add, Edit, vui_heartBeatOwnerWebHookURL_Popup x%editX% y%yPos% w%editW% h22 +Multi -VScroll -WantReturn -Wrap -E0x200 +HwndhDsHbOwner cWhite, % botConfig.get("heartBeatOwnerWebHookURL")
    Ui_AddInputFrame("DiscordSettingsSelect", editX, yPos, editW, 22)
    SpecialEventMgr_PadEdit(hDsHbOwner, 6, 3)
    yPos += 28

    Gui, DiscordSettingsSelect:Add, Text, x16 y%yPos% w%lblW% cD0D0D0, Group HB Webhook URL
    Gui, DiscordSettingsSelect:Add, Edit, vui_groupHeartBeatWebhookURL_Popup x%editX% y%yPos% w%editW% h22 +Multi -VScroll -WantReturn -Wrap -E0x200 +HwndhDsGrpHb cWhite, % botConfig.get("groupRerollHeartBeatWebhookURL")
    Ui_AddInputFrame("DiscordSettingsSelect", editX, yPos, editW, 22)
    SpecialEventMgr_PadEdit(hDsGrpHb, 6, 3)
    yPos += 28

    Gui, DiscordSettingsSelect:Add, Text, x16 y%yPos% w%lblW% cD0D0D0, HB Delay (min)
    Gui, DiscordSettingsSelect:Add, Edit, vui_heartBeatDelay_Popup x%editX% y%yPos% w64 h22 +Multi -VScroll -WantReturn -Wrap -E0x200 +HwndhDsHbDelay cWhite Center, % botConfig.get("heartBeatDelay")
    Ui_AddInputFrame("DiscordSettingsSelect", editX, yPos, 64, 22)
    SpecialEventMgr_PadEdit(hDsHbDelay, 2, 3)
    yPos += 32

    Gui, DiscordSettingsSelect:Add, Progress, x16 y%yPos% w528 h1 Background22262E c22262E, 100
    yPos += 10

    Gui, DiscordSettingsSelect:Add, Button, x16 y%yPos% w128 h28 vui_TestDiscordWebhooksButton gTestDiscordWebhooks BackgroundTrans, Test Webhooks
    Gui, DiscordSettingsSelect:Font, s9 Bold cWhite, Segoe UI
    Gui, DiscordSettingsSelect:Add, Button, x368 y%yPos% w84 h28 Default gApplyDiscordSettings BackgroundTrans, Apply
    Gui, DiscordSettingsSelect:Font, s9 Norm cWhite, Segoe UI
    Gui, DiscordSettingsSelect:Add, Button, x460 y%yPos% w84 h28 gCancelDiscordSettings BackgroundTrans, Cancel
    yPos += 40
    PTCGPB_PopupRightOfCtl(popupAnchor, popupWidth, 12, popupX, popupY, yPos)
    Ui_ApplyDarkTheme("DiscordSettingsSelect")
    Gui, DiscordSettingsSelect:Show, x%popupX% y%popupY% w%popupWidth% h%yPos%
}
return

ApplyDiscordSettings:
    Gui, DiscordSettingsSelect:Submit, NoHide

    GoSub, saveDiscordSettings

    Gui, DiscordSettingsSelect:Destroy

    Gui, 1:Default

    UpdateDiscordSettingsButtonText()
return

saveDiscordSettings:
    botConfig.set("discordUserId", ui_soloDiscordUserId_Popup, "Wonderpick")
    botConfig.set("discordWebhookURL", ui_soloDiscordWebhookURL_Popup, "Wonderpick")
    botConfig.set("sendAccountXml", ui_soloSendAccountXml_Popup, "Wonderpick")

    botConfig.set("groupRerollDiscordUserId", ui_groupDiscordUserId_Popup, "GroupReroll")
    botConfig.set("groupRerollDiscordWebhookURL", ui_groupDiscordWebhookURL_Popup, "GroupReroll")
    botConfig.set("groupRerollSendAccountXml", ui_groupSendAccountXml_Popup, "GroupReroll")

    botConfig.set("s4tDiscordUserId", ui_s4tDiscordUserId_Popup, "SaveForTrade")
    botConfig.set("s4tDiscordWebhookURL", ui_s4tDiscordWebhookURL_Popup, "SaveForTrade")
    botConfig.set("s4tSendAccountXml", ui_s4tSendAccountXml_Popup, "SaveForTrade")

    botConfig.set("heartBeat", ui_heartBeat_Popup, "General")
    botConfig.set("heartBeatName", ui_heartBeatName_Popup, "General")
    botConfig.set("heartBeatWebhookURL", ui_heartBeatWebhookURL_Popup, "General")
    botConfig.set("groupRerollHeartBeatWebhookURL", ui_groupHeartBeatWebhookURL_Popup, "GroupReroll")
    botConfig.set("heartBeatOwnerWebHookURL", ui_heartBeatOwnerWebHookURL_Popup, "General")
    if (ui_heartBeatDelay_Popup = "" || (ui_heartBeatDelay_Popup + 0) <= 0)
        botConfig.set("heartBeatDelay", 30, "General")
    else
        botConfig.set("heartBeatDelay", ui_heartBeatDelay_Popup, "General")
return

DiscordSettingsSelectGuiEscape:
CancelDiscordSettings:
    Gui, DiscordSettingsSelect:Destroy
return

; Tests the URLs currently typed in the popup, so users can verify before pressing Apply.
TestDiscordWebhooks:
    Gui, DiscordSettingsSelect:Submit, NoHide

    webhookTests := [["Solo", ui_soloDiscordWebhookURL_Popup]
        , ["Group Reroll", ui_groupDiscordWebhookURL_Popup]
        , ["Save for Trade", ui_s4tDiscordWebhookURL_Popup]
        , ["Solo Heartbeat", ui_heartBeatWebhookURL_Popup]
        , ["Solo Detailed Heartbeat", ui_heartBeatOwnerWebHookURL_Popup]
        , ["Group Heartbeat", ui_groupHeartBeatWebhookURL_Popup]]

    GuiControl, DiscordSettingsSelect:Disable, ui_TestDiscordWebhooksButton
    GuiControl, DiscordSettingsSelect:, ui_TestDiscordWebhooksButton, Testing...

    testReport := ""
    testedCount := 0
    failedCount := 0
    for _, webhookTest in webhookTests {
        if (Trim(webhookTest[2]) = "")
            continue
        testedCount++
        testResult := TestDiscordWebhook(webhookTest[2], webhookTest[1])
        if (!testResult.ok)
            failedCount++
        testReport .= (testResult.ok ? "[OK]  " : "[FAILED]  ") . webhookTest[1] . ": " . testResult.message . "`n`n"
    }

    GuiControl, DiscordSettingsSelect:, ui_TestDiscordWebhooksButton, Test Webhooks
    GuiControl, DiscordSettingsSelect:Enable, ui_TestDiscordWebhooksButton

    if (testedCount = 0) {
        MsgBox, 48, Test Webhooks, No webhook URLs are filled in.
        return
    }

    testReport := RTrim(testReport, "`n")
    if (failedCount = 0)
        MsgBox, 64, Test Webhooks, % "All webhooks work. A test message was posted to each channel.`n`n" . testReport
    else
        MsgBox, 48, Test Webhooks, % failedCount . " of " . testedCount . " webhook(s) failed:`n`n" . testReport
return

GetActiveHeartbeatWebhookURL() {
    global botConfig

    if (botConfig.get("groupRerollEnabled"))
        return botConfig.get("groupRerollHeartBeatWebhookURL")

    return botConfig.get("heartBeatWebhookURL")
}

; Opens a popup to the right of a main-window control at the same baseline (top-aligned).
; If anchorCtl is empty, center horizontally from popupWidth in the active or main window client area.
PTCGPB_PopupRightOfCtl(anchorCtl, popupWidth, gapPx, ByRef outX, ByRef outY, popupHeight := 0) {
    global MainGuiName

    ctl := Trim(anchorCtl)
    mainWinTit := "ahk_id " . MainGuiName
    WinGetPos, mwX, mwY, mwW,, %mainWinTit%
    if !mwW
        WinGetPos, mwX, mwY, mwW,, A

    dpiScale := A_ScreenDPI / 96.0
    physW := Round(popupWidth * dpiScale)
    physH := (popupHeight > 0) ? Round(popupHeight * dpiScale) : 0

    outY := mwY + 30
    if (ctl = "") {
        outX := mwW ? (mwX + Floor((mwW - physW) / 2)) : (mwX + 40)
    } else {
        GuiControlGet, hCtl, 1:Hwnd, %ctl%
        if (!hCtl) {
            outX := mwW ? (mwX + Floor((mwW - physW) / 2)) : (mwX + 40)
        } else {
            VarSetCapacity(rcCtl, 16, 0)
            if (DllCall("GetWindowRect", "Ptr", hCtl, "Ptr", &rcCtl)) {
                outX := NumGet(rcCtl, 8, "Int") + gapPx
                outY := NumGet(rcCtl, 4, "Int")
            } else {
                outX := mwW ? (mwX + Floor((mwW - physW) / 2)) : (mwX + 40)
            }
        }
    }

    SysGet, monCount, MonitorCount
    foundMon := false
    Loop, %monCount% {
        SysGet, wa, MonitorWorkArea, %A_Index%
        if (mwX >= waLeft && mwX < waRight && mwY >= waTop && mwY < waBottom) {
            foundMon := true
            break
        }
    }
    if (!foundMon)
        SysGet, wa, MonitorWorkArea
    if (outX + physW > waRight)
        outX := waRight - physW - 8
    if (outX < waLeft)
        outX := waLeft + 8
    if (physH > 0 && outY + physH > waBottom)
        outY := waBottom - physH - 8
    if (outY < waTop)
        outY := waTop + 8
}

; Computes centered x/y on the monitor containing the main window (physical pixels).
PTCGPB_PopupCenterOnMainMonitor(popupWidth, popupHeight, ByRef outX, ByRef outY) {
    global MainGuiName

    WinGetPos, mwX, mwY, mwW, mwH, ahk_id %MainGuiName%
    if (!mwW)
        WinGetPos, mwX, mwY, mwW, mwH, A
    refX := mwW ? (mwX + mwW // 2) : 0
    refY := mwH ? (mwY + mwH // 2) : 0

    SysGet, monCount, MonitorCount
    foundMon := false
    if (mwW) {
        Loop, %monCount% {
            SysGet, wa, MonitorWorkArea, %A_Index%
            if (refX >= waLeft && refX < waRight && refY >= waTop && refY < waBottom) {
                foundMon := true
                break
            }
        }
    }
    if (!foundMon)
        SysGet, wa, MonitorWorkArea

    dpiScale := A_ScreenDPI / 96.0
    SysGet, capH, 4
    SysGet, frmX, 7
    SysGet, frmY, 8
    physW := Round(popupWidth * dpiScale) + (frmX * 2)
    physH := Round(popupHeight * dpiScale) + capH + (frmY * 2)

    outX := waLeft + ((waRight - waLeft - physW) // 2)
    outY := waTop + ((waBottom - waTop - physH) // 2)
    if (outX < waLeft)
        outX := waLeft
    if (outY < waTop)
        outY := waTop
}

; =================== UI - Pack Selection(New Window, Details) ===================

UpdatePackSelectionButtonText() {
    global botConfig, dict

    selectedPacks := []

    For idx, value in botConfig.packSettings {
        if(value)
            selectedPacks.Push(dict["Txt_" . idx])
    }

    packCount := selectedPacks.MaxIndex() ? selectedPacks.MaxIndex() : 0

    if (packCount = 0) {
        buttonText := "Select..."
    } else if (packCount = 1) {
        buttonText := selectedPacks[1]
        if (StrLen(buttonText) > 30)
            buttonText := SubStr(buttonText, 1, 27) . "..."
    } else if (packCount = 2 && StrLen(selectedPacks[1] . ", " . selectedPacks[2]) <= 30) {
        buttonText := selectedPacks[1] . ", " . selectedPacks[2]
    } else {
        first := (StrLen(selectedPacks[1]) > 23) ? SubStr(selectedPacks[1], 1, 20) . "..." : selectedPacks[1]
        buttonText := first . " (+" . (packCount - 1) . ")"
    }

    Gui, Font, s9 Norm cWhite, Segoe UI
    GuiControl,, ui_PackSelectionButton, %buttonText%
    GuiControl, Font, ui_PackSelectionButton
    Gui, Font, s9 Norm cWhite, Segoe UI
}

ShowPackSelection:
    HelpTT_DismissForClick()
    Gui, Submit, NoHide

    Gui, PackSelect:Destroy
    Gui, PackSelect:New, +ToolWindow -MaximizeBox -MinimizeBox +LastFound, Pack Selection
    Gui, PackSelect:Color, 0B0C0E, 15171B
    Gui, PackSelect:Font, s9 Norm cWhite, Segoe UI

    seriesColumnSize := 216
    yInitSeries := 34
    xInitSeries := 16
    maxHeight := yInitSeries
    lastSeriesXPos := xInitSeries

    pokemonPackOrder := session.get("pokemonPackOrder")
    pokemonPackObj := session.get("pokemonPackObj")

    seriesList := []
    seriesSeen := {}
    For orderIdx, packID in pokemonPackOrder {
        packSeriesValue := pokemonPackObj[packID]["Series"]
        if (!seriesSeen.HasKey(packSeriesValue)) {
            seriesSeen[packSeriesValue] := true
            seriesList.Push(packSeriesValue)
        }
    }

    seriesLoopIdx := 1
    For seriesIdx, seriesValue in seriesList {
        if (seriesValue == "U")
            Continue

        seriesXPos := xInitSeries + ((seriesLoopIdx - 1) * seriesColumnSize)
        packYPos := yInitSeries
        seriesTitle := (seriesValue = "Special") ? "SPECIAL" : Format("{:U}", seriesValue . "-SERIES")
        Ui_AddSectionHeader("PackSelect", seriesXPos, 14, 200, seriesTitle, "FFD700")

        For orderIdx, packID in pokemonPackOrder {
            packInfo := pokemonPackObj[packID]
            if (packInfo["Series"] != seriesValue)
                continue

            viewPackName := dict["Txt_" . packID] ? dict["Txt_" . packID] : packID
            isChecked := BotConfig.get(packID) ? "Checked" : ""

            Gui, PackSelect:Add, Checkbox, vui_Select_%packID% %isChecked% x%seriesXPos% y%packYPos% w200 h20 cD8DEE9, %viewPackName%
            packYPos += 23
        }

        if (maxHeight < packYPos)
            maxHeight := packYPos

        lastSeriesXPos := seriesXPos
        seriesLoopIdx += 1
    }
    windowWidth := lastSeriesXPos + seriesColumnSize

    ; Uncategorized (For future)
    uncategorizedList := []
    For orderIdx, packID in pokemonPackOrder {
        if (pokemonPackObj[packID]["Series"] != "U")
            continue
        uncategorizedList.Push(packID)
    }

    if (uncategorizedList.MaxIndex() > 0) {
        xUncategorized := lastSeriesXPos + seriesColumnSize
        yUncategorized := 48
        windowWidth := xUncategorized + seriesColumnSize
        Ui_AddSectionHeader("PackSelect", xUncategorized, 14, 200, "UNCATEGORIZED`n(UPDATE NEEDED)", "FF5522")

        For idx, packID in uncategorizedList {
            viewPackName := dict["Txt_" . packID] ? dict["Txt_" . packID] : packID
            isChecked := BotConfig.get(packID) ? "Checked" : ""

            Gui, PackSelect:Add, Checkbox, vui_Select_%packID% %isChecked% x%xUncategorized% y%yUncategorized% w200 h20 cD8DEE9, %viewPackName%
            yUncategorized += 23
        }
        if (maxHeight < yUncategorized)
            maxHeight := yUncategorized
    }

    totalCols := seriesLoopIdx - 1 + ((uncategorizedList.MaxIndex() > 0) ? 1 : 0)
    if (totalCols > 1) {
        divH := maxHeight - 14
        Loop, % (totalCols - 1) {
            divX := xInitSeries + (A_Index * seriesColumnSize) - 8
            Gui, PackSelect:Add, Progress, x%divX% y14 w1 h%divH% Background22262E c22262E, 100
        }
    }

    yPos := maxHeight + 10
    divW := windowWidth - 32
    Gui, PackSelect:Add, Progress, x16 y%yPos% w%divW% h1 Background22262E c22262E, 100
    yPos += 10
    packCancelButtonX := windowWidth - 16 - 80
    packButtonX := packCancelButtonX - 88
    Gui, PackSelect:Font, s9 Bold cWhite, Segoe UI
    Gui, PackSelect:Add, Button, x%packButtonX% y%yPos% w80 h28 Default gApplyPackSelection BackgroundTrans, Apply
    Gui, PackSelect:Font, s9 Norm cWhite, Segoe UI
    Gui, PackSelect:Add, Button, x%packCancelButtonX% y%yPos% w80 h28 gCancelPackSelection BackgroundTrans, Cancel
    yPos += 40

    PTCGPB_PopupRightOfCtl("ui_PackSelectionButton", windowWidth, 12, popupX, popupY, yPos)
    Ui_ApplyDarkTheme("PackSelect")
    Gui, PackSelect:Show, x%popupX% y%popupY% w%windowWidth% h%yPos%
return

ApplyPackSelection:
    Gui, PackSelect:Submit, NoHide
    GoSub, savePackSelection
    Gui, PackSelect:Destroy

    Gui, 1:Default

    UpdatePackSelectionButtonText()
return

savePackSelection:
    For idx, packObj in session.get("pokemonPackObj") {
        packID := packObj.PackID
        if (packObj.Series = "SP")
            continue

        GuiControlGet, state,, ui_Select_%packID%
        botConfig.set(packID, (state == "") ? botConfig.get(packID) : state, "Pack")
    }
return

PackSelectGuiEscape:
CancelPackSelection:
    Gui, PackSelect:Destroy
return

; =================== UI - Shop Pack Selection(Claim Shop Packs, New Window) ===================

UpdateShopPackButtonText() {
    global botConfig, dict, session

    selectedPacks := []
    selectedMap := GetSelectedShopPackIDs()
    For orderIdx, packID in session.get("shopPackOrder") {
        if (selectedMap.HasKey(packID))
            selectedPacks.Push(dict["Txt_ShopPack_" . packID] ? dict["Txt_ShopPack_" . packID] : packID)
    }

    packCount := selectedPacks.MaxIndex() ? selectedPacks.MaxIndex() : 0
    if (packCount = 0)
        buttonText := "Select..."
    else if (packCount = 1)
        buttonText := selectedPacks[1]
    else
        buttonText := selectedPacks[1] . " +" . (packCount - 1) . " more"
    if (StrLen(buttonText) > 20)
        buttonText := SubStr(buttonText, 1, 17) . "..."

    Gui, Font, s9 Norm cWhite, Segoe UI
    GuiControl,, ui_ShopPackButton, %buttonText%
    GuiControl, Font, ui_ShopPackButton
    Gui, Font, s9 Norm cWhite, Segoe UI
}

ShowShopPackSelection:
    HelpTT_DismissForClick()
    Gui, Submit, NoHide

    Gui, ShopPackSelect:Destroy
    Gui, ShopPackSelect:New, +ToolWindow -MaximizeBox -MinimizeBox +LastFound, Claim Shop Packs
    Gui, ShopPackSelect:Color, 0B0C0E, 15171B
    Gui, ShopPackSelect:Font, s9 Norm cWhite, Segoe UI

    shopColumnSize := 304
    shopYInit := 34
    shopMaxHeight := shopYInit
    shopSelectedMap := GetSelectedShopPackIDs()
    shopPackOrder := session.get("shopPackOrder")
    shopPackObj := session.get("shopPackObj")

    shopSeriesList := []
    shopSeriesSeen := {}
    For orderIdx, packID in shopPackOrder {
        seriesValue := shopPackObj[packID]["Series"]
        if (!shopSeriesSeen.HasKey(seriesValue)) {
            shopSeriesSeen[seriesValue] := true
            shopSeriesList.Push(seriesValue)
        }
    }

    shopSeriesIdx := 0
    For seriesIdx, seriesValue in shopSeriesList {
        shopSeriesX := 16 + (shopSeriesIdx * shopColumnSize)
        shopPackY := shopYInit
        Ui_AddSectionHeader("ShopPackSelect", shopSeriesX, 14, 280, Format("{:U}", seriesValue . "-SERIES"), "FFD700")

        For orderIdx, packID in shopPackOrder {
            if (shopPackObj[packID]["Series"] != seriesValue)
                continue

            viewPackName := dict["Txt_ShopPack_" . packID] ? dict["Txt_ShopPack_" . packID] : packID
            isChecked := shopSelectedMap.HasKey(packID) ? "Checked" : ""
            Gui, ShopPackSelect:Add, Checkbox, vui_ShopSelect_%packID% %isChecked% x%shopSeriesX% y%shopPackY% w280 cD8DEE9, %viewPackName%
            shopPackY += 22
        }

        if (shopMaxHeight < shopPackY)
            shopMaxHeight := shopPackY
        shopSeriesIdx += 1
    }
    shopWindowWidth := shopSeriesIdx * shopColumnSize + 16
    if (shopSeriesIdx > 1) {
        divH := shopMaxHeight - 14
        Loop, % (shopSeriesIdx - 1) {
            divX := 16 + (A_Index * shopColumnSize) - 10
            Gui, ShopPackSelect:Add, Progress, x%divX% y14 w1 h%divH% Background22262E c22262E, 100
        }
    }

    shopBtnY := shopMaxHeight + 10
    divW := shopWindowWidth - 32
    Gui, ShopPackSelect:Add, Progress, x16 y%shopBtnY% w%divW% h1 Background22262E c22262E, 100
    shopBtnY += 10
    shopCancelX := shopWindowWidth - 16 - 80
    shopApplyX := shopCancelX - 88
    Gui, ShopPackSelect:Font, s9 Bold cWhite, Segoe UI
    Gui, ShopPackSelect:Add, Button, x%shopApplyX% y%shopBtnY% w80 h28 Default gApplyShopPackSelection BackgroundTrans, Apply
    Gui, ShopPackSelect:Font, s9 Norm cWhite, Segoe UI
    Gui, ShopPackSelect:Add, Button, x%shopCancelX% y%shopBtnY% w80 h28 gCancelShopPackSelection BackgroundTrans, Cancel
    shopBtnY += 40

    PTCGPB_PopupRightOfCtl("ui_ShopPackButton", shopWindowWidth, 12, popupX, popupY, shopBtnY)
    Ui_ApplyDarkTheme("ShopPackSelect")
    Gui, ShopPackSelect:Show, x%popupX% y%popupY% w%shopWindowWidth% h%shopBtnY%
return

ApplyShopPackSelection:
    Gui, ShopPackSelect:Submit, NoHide

    shopSelectedIDs := ""
    For orderIdx, packID in session.get("shopPackOrder") {
        GuiControlGet, shopState, ShopPackSelect:, ui_ShopSelect_%packID%
        if (shopState = 1)
            shopSelectedIDs .= (shopSelectedIDs = "" ? "" : ",") . packID
    }
    botConfig.set("shopClaimPacks", shopSelectedIDs, "General")
    Gui, ShopPackSelect:Destroy

    Gui, 1:Default
    UpdateShopPackButtonText()
return

ShopPackSelectGuiEscape:
CancelShopPackSelection:
    Gui, ShopPackSelect:Destroy
return

; =================== UI - Inject WP Card Detection(New Window, Details) ===================
UpdateCardDetectionButtonText() {
    global botConfig

    curDm := ""
    GuiControlGet, curDm,, ui_deleteMethod
    if (ErrorLevel || curDm = "")
        curDm := botConfig.get("deleteMethod")

    if (curDm != "Inject Wonderpick 96P+") {
        Gui, Font, s9 Norm c9AA0A6, Segoe UI
        GuiControl, Font, ui_CardDetectionButton
        GuiControl,, ui_CardDetectionButton, Inject 96P+ only
        Ui_SetButtonTextColor("ui_CardDetectionButton", 0x9AA0A6)
        Gui, Font, s9 Norm cWhite, Segoe UI
        return
    }

    enabledOptions := []

    if (botConfig.get("FullArtCheck"))
        enabledOptions.Push("Full Art")
    if (botConfig.get("TrainerCheck"))
        enabledOptions.Push("Trainer")
    if (botConfig.get("RainbowCheck"))
        enabledOptions.Push("Rainbow")
    if (botConfig.get("PseudoGodPack"))
        enabledOptions.Push("Double 2★")
    if (botConfig.get("WishlistCheck"))
        enabledOptions.Push("Wishlist 2★")
    if (botConfig.get("InvalidCheck"))
        enabledOptions.Push("Ignore Invalid")

    statusText := ""
    if (botConfig.get("minStars") > 0)
        statusText := "Min GP 2★: " . botConfig.get("minStars")

    if (enabledOptions.Length() > 0) {
        if (statusText != "")
            statusText .= " | "
        statusText .= enabledOptions[1]
        if (enabledOptions.Length() > 1)
            statusText .= " +" . (enabledOptions.Length() - 1)
    } else if (statusText = "") {
        statusText := "Configure settings..."
    }

    Gui, Font, s9 Norm cWhite, Segoe UI
    GuiControl, Font, ui_CardDetectionButton
    GuiControl,, ui_CardDetectionButton, %statusText%
    Ui_SetButtonTextColor("ui_CardDetectionButton", "")
    Gui, Font, s9 Norm cWhite, Segoe UI
}

ShowCardDetection:
    HelpTT_DismissForClick()
    Gui, Submit, NoHide

    GuiControlGet, curMethod, , ui_deleteMethod
    if (curMethod != "Inject Wonderpick 96P+") {
        MsgBox, 64, InjectWP Card Detection, Wonderpick Card Detection is for 'Inject Wonderpick 96P+' mode.`n`nTo find cards to trade, use 'Save for Trade' settings instead.
        return
    }

    Gui, CardDetect:Destroy
    Gui, CardDetect:New, +ToolWindow -MaximizeBox -MinimizeBox +LastFound, Wonderpick Card Detection Settings
    Gui, CardDetect:Color, 0B0C0E, 15171B
    Gui, CardDetect:Font, s9 Norm cWhite, Segoe UI

    yPos := 14
    Ui_AddSectionHeader("CardDetect", 16, yPos, 238, "CARD DETECTION", "FF5522")
    yPos += 20

    lblY := yPos + 3
    Gui, CardDetect:Add, Text, x16 y%lblY% w174 cD0D0D0, Min GP 2★:
    Gui, CardDetect:Add, Edit, vui_minStars_Popup x200 y%yPos% w54 h22 +Multi -VScroll -WantReturn -Wrap -E0x200 +HwndhCdMinStars cWhite Center, % (botConfig.get("minStars") ? botConfig.get("minStars") : 0)
    Ui_AddInputFrame("CardDetect", 200, yPos, 54, 22)
    SpecialEventMgr_PadEdit(hCdMinStars, 2, 3)
    yPos += 30
    yPos += 10

    Ui_AddSectionHeader("CardDetect", 16, yPos, 238, "FILTERS", "FF5522")
    yPos += 18

    Gui, CardDetect:Add, Checkbox, % (botConfig.get("FullArtCheck") ? "Checked" : "") " vui_FullArtCheck_Popup x16 y" . yPos . " w238 cD8DEE9", Single Full Art 2★
    yPos += 22
    Gui, CardDetect:Add, Checkbox, % (botConfig.get("TrainerCheck") ? "Checked" : "") " vui_TrainerCheck_Popup x16 y" . yPos . " w238 cD8DEE9", Single Trainer 2★
    yPos += 22
    Gui, CardDetect:Add, Checkbox, % (botConfig.get("RainbowCheck") ? "Checked" : "") " vui_RainbowCheck_Popup x16 y" . yPos . " w238 cD8DEE9", Single Rainbow 2★
    yPos += 22
    Gui, CardDetect:Add, Checkbox, % (botConfig.get("PseudoGodPack") ? "Checked" : "") " vui_PseudoGodPack_Popup x16 y" . yPos . " w238 cD8DEE9", Double 2★
    yPos += 22
    Gui, CardDetect:Add, Checkbox, % (botConfig.get("WishlistCheck") ? "Checked" : "") " vui_WishlistCheck_Popup x16 y" . yPos . " w238 cD8DEE9", Wishlist 2★
    yPos += 22
    Gui, CardDetect:Add, Checkbox, % (botConfig.get("InvalidCheck") ? "Checked" : "") " vui_InvalidCheck_Popup x16 y" . yPos . " w238 cD8DEE9", Ignore Invalid Packs
    yPos += 28

    Gui, CardDetect:Add, Progress, x16 y%yPos% w238 h1 Background22262E c22262E, 100
    yPos += 10

    Gui, CardDetect:Font, s9 Bold cWhite, Segoe UI
    Gui, CardDetect:Add, Button, x86 y%yPos% w80 h28 Default gApplyCardDetection BackgroundTrans, Apply
    Gui, CardDetect:Font, s9 Norm cWhite, Segoe UI
    Gui, CardDetect:Add, Button, x174 y%yPos% w80 h28 gCancelCardDetection BackgroundTrans, Cancel
    yPos += 40

    PTCGPB_PopupRightOfCtl("ui_CardDetectionButton", 270, 12, popupX, popupY, yPos)
    Ui_ApplyDarkTheme("CardDetect")
    Gui, CardDetect:Show, x%popupX% y%popupY% w270 h%yPos%
return

ApplyCardDetection:
    Gui, CardDetect:Submit, NoHide

    GoSub, saveCardDetection

    Gui, CardDetect:Destroy

    Gui, 1:Default

    UpdateCardDetectionButtonText()
return

saveCardDetection:
    botConfig.set("minStars", ui_minStars_Popup, "Wonderpick")
    botConfig.set("FullArtCheck", ui_FullArtCheck_Popup, "Wonderpick")
    botConfig.set("TrainerCheck", ui_TrainerCheck_Popup, "Wonderpick")
    botConfig.set("RainbowCheck", ui_RainbowCheck_Popup, "Wonderpick")
    botConfig.set("PseudoGodPack", ui_PseudoGodPack_Popup, "Wonderpick")
    botConfig.set("WishlistCheck", ui_WishlistCheck_Popup, "Wonderpick")
    botConfig.set("InvalidCheck", ui_InvalidCheck_Popup, "Wonderpick")
return

CardDetectGuiEscape:
CancelCardDetection:
    Gui, CardDetect:Destroy
return

; =================== UI - Group Settings(New Window, Details) ===================
UpdateGroupRerollButtonText() {
    global botConfig, dict

    if (!botConfig.get("groupRerollEnabled")) {
        Gui, Font, s9 Norm cE06C75, Segoe UI
        GuiControl, Font, ui_GroupRerollButton
        GuiControl,, ui_GroupRerollButton, % dict["Txt_Disabled"]
        Ui_SetButtonTextColor("ui_GroupRerollButton", 0xE06C75)
        Gui, Font, s9 Norm cWhite, Segoe UI
        return
    }

    idsStatus := (botConfig.get("mainIdsURL") != "" && StrLen(botConfig.get("mainIdsURL")) > 5) ? "✓" : "✗"
    vipStatus := (botConfig.get("vipIdsURL") != "" && StrLen(botConfig.get("vipIdsURL")) > 5) ? "✓" : "✗"

    statusText := "Enabled"
    if (botConfig.get("autoUseGPTest"))
        statusText .= " + Auto"
    statusText .= " | IDs " . idsStatus . " VIP " . vipStatus

    Gui, Font, s9 Norm cWhite, Segoe UI
    GuiControl, Font, ui_GroupRerollButton
    GuiControl,, ui_GroupRerollButton, %statusText%
    Ui_SetButtonTextColor("ui_GroupRerollButton", "")
    Gui, Font, s9 Norm cWhite, Segoe UI
}

ShowGroupRerollSettings:
    HelpTT_DismissForClick()
    Gui, Submit, NoHide

    Gui, GroupRerollSelect:Destroy
    Gui, GroupRerollSelect:New, +ToolWindow -MaximizeBox -MinimizeBox +LastFound, Group Reroll Settings
    Gui, GroupRerollSelect:Color, 0B0C0E, 15171B
    Gui, GroupRerollSelect:Font, s9 Norm cWhite, Segoe UI

    if (botConfig.get("gpTestWaitTime") = "" || (botConfig.get("gpTestWaitTime") + 0) <= 0)
        botConfig.set("gpTestWaitTime", 150, "GroupReroll")

    yPos := 14
    Ui_AddSectionHeader("GroupRerollSelect", 16, yPos, 278, "GROUP REROLL", "E5E9F0")
    yPos += 18

    Gui, GroupRerollSelect:Add, Checkbox, % (botConfig.get("groupRerollEnabled") ? "Checked" : "") " vui_groupRerollEnabled_Popup x16 y" . yPos . " w278 cD8DEE9", Enable Group Reroll
    yPos += 26

    Gui, GroupRerollSelect:Add, Text, x16 y%yPos% w278 cD0D0D0, ids.txt API URL:
    yPos += 18
    Gui, GroupRerollSelect:Add, Edit, vui_mainIdsURL_Popup x16 y%yPos% w278 h22 +Multi -VScroll -WantReturn -Wrap -E0x200 +HwndhGrMainIds cWhite, % botConfig.get("mainIdsURL")
    Ui_AddInputFrame("GroupRerollSelect", 16, yPos, 278, 22)
    SpecialEventMgr_PadEdit(hGrMainIds, 6, 3)
    yPos += 28

    Gui, GroupRerollSelect:Add, Text, x16 y%yPos% w278 cD0D0D0, vip_ids.txt API URL:
    yPos += 18
    Gui, GroupRerollSelect:Add, Edit, vui_vipIdsURL_Popup x16 y%yPos% w278 h22 +Multi -VScroll -WantReturn -Wrap -E0x200 +HwndhGrVipIds cWhite, % botConfig.get("vipIdsURL")
    Ui_AddInputFrame("GroupRerollSelect", 16, yPos, 278, 22)
    SpecialEventMgr_PadEdit(hGrVipIds, 6, 3)
    yPos += 30
    yPos += 10

    Ui_AddSectionHeader("GroupRerollSelect", 16, yPos, 278, "GP TEST", "FFD700")
    yPos += 18

    Gui, GroupRerollSelect:Add, Checkbox, % (botConfig.get("autoUseGPTest") ? "Checked" : "") " vui_autoUseGPTest_Popup x16 y" . (yPos + 2) . " w210 cD8DEE9", Auto GPTest (s)
    Gui, GroupRerollSelect:Add, Edit, vui_TestTime_Popup x240 y%yPos% w54 h22 +Multi -VScroll -WantReturn -Wrap -E0x200 +HwndhGrTestTime cWhite Center, % botConfig.get("TestTime")
    Ui_AddInputFrame("GroupRerollSelect", 240, yPos, 54, 22)
    SpecialEventMgr_PadEdit(hGrTestTime, 2, 3)
    yPos += 28

    Gui, GroupRerollSelect:Add, Text, x16 y%yPos% w278 cD0D0D0, GP Test mode:
    yPos += 18
    gpTestModeChoose := botConfig.get("hasUnopenedPack") ? 2 : 1
    Gui, GroupRerollSelect:Add, DropDownList, vui_gpTestMode_Popup choose%gpTestModeChoose% gGroupRerollGpTestMode x16 y%yPos% w278 Background15171B cWhite, Standard|Unopened Pack
    yPos += 29

    lblY := yPos + 3
    Gui, GroupRerollSelect:Add, Text, vui_gpTestWaitLabel x16 y%lblY% w210 cD0D0D0, GP Test Wait (s):
    Gui, GroupRerollSelect:Add, Edit, vui_gpTestWaitTime_Popup x240 y%yPos% w54 h22 +Multi -VScroll -WantReturn -Wrap -E0x200 +HwndhGrWaitTime cWhite Center, % botConfig.get("gpTestWaitTime")
    g_grWaitFrame := Ui_AddInputFrame("GroupRerollSelect", 240, yPos, 54, 22)
    SpecialEventMgr_PadEdit(hGrWaitTime, 2, 3)
    yPos += 30

    GroupReroll_yDivExpanded := yPos
    GroupReroll_yDivCollapsed := yPos - 28
    GroupReroll_yBtnExpanded := yPos + 10
    GroupReroll_yBtnCollapsed := GroupReroll_yBtnExpanded - 28
    Gui, GroupRerollSelect:Add, Progress, vui_GroupRerollBotDiv x16 y%GroupReroll_yDivExpanded% w278 h1 Background22262E c22262E, 100
    Gui, GroupRerollSelect:Font, s9 Bold cWhite, Segoe UI
    Gui, GroupRerollSelect:Add, Button, vui_GroupRerollApplyBtn x126 y%GroupReroll_yBtnExpanded% w80 h28 Default gApplyGroupRerollSettings BackgroundTrans, Apply
    Gui, GroupRerollSelect:Font, s9 Norm cWhite, Segoe UI
    Gui, GroupRerollSelect:Add, Button, vui_GroupRerollCancelBtn x214 y%GroupReroll_yBtnExpanded% w80 h28 gCancelGroupRerollSettings BackgroundTrans, Cancel
    yPos := GroupReroll_yBtnExpanded + 40

    Gui, GroupRerollSelect:Default
    if (botConfig.get("hasUnopenedPack")) {
        GuiControl, Hide, ui_gpTestWaitLabel
        GuiControl, Hide, ui_gpTestWaitTime_Popup
        Ui_SetHwndsVisible("GroupRerollSelect", g_grWaitFrame, false)
        GuiControl, Move, ui_GroupRerollBotDiv, x16 y%GroupReroll_yDivCollapsed%
        GuiControl, Move, ui_GroupRerollApplyBtn, x126 y%GroupReroll_yBtnCollapsed%
        GuiControl, Move, ui_GroupRerollCancelBtn, x214 y%GroupReroll_yBtnCollapsed%
        groupRerollShowH := GroupReroll_yBtnCollapsed + 40
    } else
        groupRerollShowH := yPos
    PTCGPB_PopupRightOfCtl("ui_GroupRerollButton", 310, 12, popupX, popupY, groupRerollShowH)
    Ui_ApplyDarkTheme("GroupRerollSelect")
    Gui, GroupRerollSelect:Show, x%popupX% y%popupY% w310 h%groupRerollShowH%
return

GroupRerollGpTestMode:
    Gui, GroupRerollSelect:Default
    GuiControlGet, gpModeNow,, ui_gpTestMode_Popup
    isUnopened := (gpModeNow = "Unopened Pack")
    if (isUnopened) {
        GuiControl, Hide, ui_gpTestWaitLabel
        GuiControl, Hide, ui_gpTestWaitTime_Popup
        Ui_SetHwndsVisible("GroupRerollSelect", g_grWaitFrame, false)
        GuiControl, Move, ui_GroupRerollBotDiv, x16 y%GroupReroll_yDivCollapsed%
        GuiControl, Move, ui_GroupRerollApplyBtn, x126 y%GroupReroll_yBtnCollapsed%
        GuiControl, Move, ui_GroupRerollCancelBtn, x214 y%GroupReroll_yBtnCollapsed%
        hNow := GroupReroll_yBtnCollapsed + 40
    } else {
        GuiControl, Show, ui_gpTestWaitLabel
        GuiControl, Show, ui_gpTestWaitTime_Popup
        Ui_SetHwndsVisible("GroupRerollSelect", g_grWaitFrame, true)
        GuiControl, Move, ui_GroupRerollBotDiv, x16 y%GroupReroll_yDivExpanded%
        GuiControl, Move, ui_GroupRerollApplyBtn, x126 y%GroupReroll_yBtnExpanded%
        GuiControl, Move, ui_GroupRerollCancelBtn, x214 y%GroupReroll_yBtnExpanded%
        hNow := GroupReroll_yBtnExpanded + 40
    }
    Gui, GroupRerollSelect:Show, w310 h%hNow%
return

ApplyGroupRerollSettings:
    Gui, GroupRerollSelect:Submit, NoHide

    GoSub, saveGroupReroll

    Gui, GroupRerollSelect:Destroy

    Gui, 1:Default

    UpdateGroupRerollButtonText()
    UpdateDiscordSettingsButtonText()
return

saveGroupReroll:
    botConfig.set("groupRerollEnabled", ui_groupRerollEnabled_Popup, "GroupReroll")
    botConfig.set("mainIdsURL", ui_mainIdsURL_Popup, "GroupReroll")
    botConfig.set("vipIdsURL", ui_vipIdsURL_Popup, "GroupReroll")
    botConfig.set("autoUseGPTest", ui_autoUseGPTest_Popup, "GroupReroll")
    botConfig.set("TestTime", ui_TestTime_Popup, "GroupReroll")
    botConfig.set("gpTestWaitTime", ui_gpTestWaitTime_Popup, "GroupReroll")

    if (ui_gpTestWaitTime_Popup = "" || (ui_gpTestWaitTime_Popup + 0) <= 0)
        botConfig.set("gpTestWaitTime", 150, "GroupReroll")
    else
        botConfig.set("gpTestWaitTime", ui_gpTestWaitTime_Popup, "GroupReroll")

    newUnopened := (ui_gpTestMode_Popup = "Unopened Pack") ? 1 : 0
    priorHasUnopened := (botConfig.get("hasUnopenedPack") + 0)
    if (newUnopened && !priorHasUnopened) {
        confirmUP := dict["Msg_UnopenedPack_p1"] . "`n`n" . dict["Msg_UnopenedPack_p2"] . "`n`n" . dict["Msg_UnopenedPack_p3"] . "`n`n" . dict["Msg_UnopenedPack_p4"]
        MsgBox, 48, % dict["Msg_UnopenedPackTitle"], %confirmUP%
    }
    botConfig.set("hasUnopenedPack", newUnopened, "GroupReroll")
return

GroupRerollSelectGuiEscape:
CancelGroupRerollSettings:
    Gui, GroupRerollSelect:Destroy
return

; =================== UI - Save for Trade(New Window, Details) ===================
UpdateS4TButtonText() {
    global botConfig, dict

    if (!botConfig.get("s4tEnabled")) {
        Gui, Font, s9 Norm cE06C75, Segoe UI
        GuiControl, Font, ui_S4TButton
        GuiControl,, ui_S4TButton, % dict["Txt_S4TDisabled"]
        Ui_SetButtonTextColor("ui_S4TButton", 0xE06C75)
        Gui, Font, s9 Norm cWhite, Segoe UI
        return
    }

    enabledOptions := []
    if (botConfig.get("s4t1Star"))
        enabledOptions.Push("★")
    if (botConfig.get("s4t4Dmnd"))
        enabledOptions.Push("◆◆◆◆")
    if (botConfig.get("s4t3Dmnd"))
        enabledOptions.Push("◆◆◆")
    if (botConfig.get("s4tTrainer"))
        enabledOptions.Push("★★ Trainer")
    if (botConfig.get("s4tRainbow"))
        enabledOptions.Push("★★ Rainbow")
    if (botConfig.get("s4tFullArt"))
        enabledOptions.Push("★★ Full Art")
    if (botConfig.get("s4tCrown"))
        enabledOptions.Push("♚ Crown Rare")
    if (botConfig.get("s4tImmersive"))
        enabledOptions.Push("Immersive")
    if (botConfig.get("s4tShiny1Star"))
        enabledOptions.Push("★ Shiny")
    if (botConfig.get("s4tShiny2Star"))
        enabledOptions.Push("★★ Shiny")
    if (botConfig.get("s4tRGB"))
        enabledOptions.Push("RGB")
    if (botConfig.get("s4tWishlist"))
        enabledOptions.Push("Wishlist")

    statusText := dict["Txt_S4TEnabled"]
    if (enabledOptions.Length() > 0) {
        statusText .= " - " . enabledOptions[1]
        if (enabledOptions.Length() > 1)
            statusText .= " +" . (enabledOptions.Length() - 1)
    }

    Gui, Font, s9 Norm cWhite, Segoe UI
    GuiControl, Font, ui_S4TButton
    GuiControl,, ui_S4TButton, %statusText%
    Ui_SetButtonTextColor("ui_S4TButton", "")
    Gui, Font, s9 Norm cWhite, Segoe UI
}

ShowS4TSettings:
    HelpTT_DismissForClick()
    Gui, Submit, NoHide
    s4tPopupW := 320

    Gui, S4TSettingsSelect:Destroy
    Gui, S4TSettingsSelect:New, +ToolWindow -MaximizeBox -MinimizeBox +LastFound, Save for Trade Settings
    Gui, S4TSettingsSelect:Color, 0B0C0E, 15171B
    Gui, S4TSettingsSelect:Font, s9 Norm cWhite, Segoe UI

    yPos := 14
    Ui_AddSectionHeader("S4TSettingsSelect", 16, yPos, 288, "SAVE FOR TRADE", "5C85FF")
    yPos += 18
    Gui, S4TSettingsSelect:Add, Checkbox, % (botConfig.get("s4tEnabled") ? "Checked" : "") " vui_s4tEnabled_Popup x16 y" . yPos . " w288 cD8DEE9", Enable S4T
    yPos += 25
    yPos += 10

    Ui_AddSectionHeader("S4TSettingsSelect", 16, yPos, 288, "RARITIES TO SAVE", "5C85FF")
    yPos += 18

    ; 2-column grid for rarities
    rY := yPos
    Gui, S4TSettingsSelect:Add, Checkbox, % (botConfig.get("s4t3Dmnd") ? "Checked" : "") " vui_s4t3Dmnd_Popup x16 y" . rY . " w140 cD8DEE9", ◆◆◆
    Gui, S4TSettingsSelect:Add, Checkbox, % (botConfig.get("s4tFullArt") ? "Checked" : "") " vui_s4tFullArt_Popup x166 y" . rY . " w140 cD8DEE9", ★★ Full Art
    rY += 21
    Gui, S4TSettingsSelect:Add, Checkbox, % (botConfig.get("s4t4Dmnd") ? "Checked" : "") " vui_s4t4Dmnd_Popup x16 y" . rY . " w140 cD8DEE9", ◆◆◆◆
    Gui, S4TSettingsSelect:Add, Checkbox, % (botConfig.get("s4tShiny2Star") ? "Checked" : "") " vui_s4tShiny2Star_Popup x166 y" . rY . " w140 cD8DEE9", ★★ Shiny
    rY += 21
    Gui, S4TSettingsSelect:Add, Checkbox, % (botConfig.get("s4t1Star") ? "Checked" : "") " vui_s4t1Star_Popup x16 y" . rY . " w140 cD8DEE9", ★
    Gui, S4TSettingsSelect:Add, Checkbox, % (botConfig.get("s4tImmersive") ? "Checked" : "") " vui_s4tImmersive_Popup x166 y" . rY . " w140 cD8DEE9", Immersive
    rY += 21
    Gui, S4TSettingsSelect:Add, Checkbox, % (botConfig.get("s4tShiny1Star") ? "Checked" : "") " vui_s4tShiny1Star_Popup x16 y" . rY . " w140 cD8DEE9", ★ Shiny
    Gui, S4TSettingsSelect:Add, Checkbox, % (botConfig.get("s4tCrown") ? "Checked" : "") " vui_s4tCrown_Popup x166 y" . rY . " w140 cD8DEE9", ♚ Crown Rare
    rY += 21
    Gui, S4TSettingsSelect:Add, Checkbox, % (botConfig.get("s4tTrainer") ? "Checked" : "") " vui_s4tTrainer_Popup x16 y" . rY . " w140 cD8DEE9", ★★ Trainer
    Gui, S4TSettingsSelect:Add, Checkbox, % (botConfig.get("s4tRGB") ? "Checked" : "") " vui_s4tRGB_Popup x166 y" . rY . " w140 cD8DEE9", RGB
    rY += 21
    Gui, S4TSettingsSelect:Add, Checkbox, % (botConfig.get("s4tRainbow") ? "Checked" : "") " vui_s4tRainbow_Popup x16 y" . rY . " w140 cD8DEE9", ★★ Rainbow
    Gui, S4TSettingsSelect:Add, Checkbox, % (botConfig.get("s4tWishlist") ? "Checked" : "") " vui_s4tWishlist_Popup x166 y" . rY . " w140 cD8DEE9", Wishlist
    yPos := rY + 26
    yPos += 10

    GuiControlGet, curS4tMethod, 1:, ui_deleteMethod
    if (ErrorLevel || curS4tMethod = "")
        curS4tMethod := botConfig.get("deleteMethod")
    isWpMode := (curS4tMethod = "Inject Wonderpick 96P+")
    if (isWpMode) {
        Ui_AddSectionHeader("S4TSettingsSelect", 16, yPos, 288, "WONDERPICK", "5C85FF")
        yPos += 18
        Gui, S4TSettingsSelect:Add, Checkbox, % (botConfig.get("s4tWP") ? "Checked" : "") " vui_s4tWP_Popup x16 y" . yPos . " w288 cD8DEE9", % dict["Txt_s4tWP"]
        yPos += 23
        lblY := yPos + 3
        Gui, S4TSettingsSelect:Add, Text, vui_s4tWPMinCardsText_Popup x16 y%lblY% w220 cD0D0D0, % dict["Txt_s4tWPMinCards"]
        Gui, S4TSettingsSelect:Add, Edit, vui_s4tWPMinCards_Popup x250 y%yPos% w54 h22 +Multi -VScroll -WantReturn -Wrap -E0x200 +HwndhS4tWpMin cWhite Center, % botConfig.get("s4tWPMinCards")
        Ui_AddInputFrame("S4TSettingsSelect", 250, yPos, 54, 22)
        SpecialEventMgr_PadEdit(hS4tWpMin, 2, 3)
        yPos += 30
        yPos += 10
    } else {
        ; Keep control variables registered off-screen/hidden so saveS4T Submit preserves values.
        Gui, S4TSettingsSelect:Add, Checkbox, % (botConfig.get("s4tWP") ? "Checked" : "") " vui_s4tWP_Popup x16 y0 Hidden", % dict["Txt_s4tWP"]
        Gui, S4TSettingsSelect:Add, Edit, vui_s4tWPMinCards_Popup x16 y0 w40 h20 Hidden, % botConfig.get("s4tWPMinCards")
    }

    Ui_AddSectionHeader("S4TSettingsSelect", 16, yPos, 288, "OPTIONS", "5C85FF")
    yPos += 18

    Gui, S4TSettingsSelect:Add, Checkbox, % (botConfig.get("s4tKeepSyntheticScreenshots") ? "Checked" : "") " vui_s4tKeepSyntheticScreenshots_Popup x16 y" . yPos . " w288 cD8DEE9", Save Screenshots
    yPos += 22
    Gui, S4TSettingsSelect:Add, Checkbox, % (botConfig.get("s4tUseSyntheticScreenshots") ? "Checked" : "") " vui_s4tUseSyntheticScreenshots_Popup x16 y" . yPos . " w288 cD8DEE9", Use Synthetic Screenshots where possible
    yPos += 22
    Gui, S4TSettingsSelect:Add, Checkbox, % (botConfig.get("ocrShinedust") ? "Checked" : "") " vui_ocrShinedust_Popup x16 y" . yPos . " w288 cD8DEE9", Track Shinedust
    yPos += 28

    Gui, S4TSettingsSelect:Add, Progress, x16 y%yPos% w288 h1 Background22262E c22262E, 100
    yPos += 10

    Gui, S4TSettingsSelect:Font, s9 Bold cWhite, Segoe UI
    Gui, S4TSettingsSelect:Add, Button, x136 y%yPos% w80 h28 Default gApplyS4TSettings BackgroundTrans, Apply
    Gui, S4TSettingsSelect:Font, s9 Norm cWhite, Segoe UI
    Gui, S4TSettingsSelect:Add, Button, x224 y%yPos% w80 h28 gCancelS4TSettings BackgroundTrans, Cancel
    yPos += 40

    PTCGPB_PopupRightOfCtl("ui_S4TButton", s4tPopupW, 12, popupX, popupY, yPos)
    Ui_ApplyDarkTheme("S4TSettingsSelect")
    Gui, S4TSettingsSelect:Show, x%popupX% y%popupY% w%s4tPopupW% h%yPos%
return

ApplyS4TSettings:
    Gui, S4TSettingsSelect:Submit, NoHide

    GoSub, saveS4T

    Gui, S4TSettingsSelect:Destroy

    Gui, 1:Default

    UpdateS4TButtonText()
return

saveS4T:
    botConfig.set("s4tEnabled", ui_s4tEnabled_Popup, "SaveForTrade")
    botConfig.set("s4tSilent", 0, "SaveForTrade")
    botConfig.set("s4tGholdengo", 0, "SaveForTrade")
    botConfig.set("s4t1Star", ui_s4t1Star_Popup, "SaveForTrade")
    botConfig.set("s4t4Dmnd", ui_s4t4Dmnd_Popup, "SaveForTrade")
    botConfig.set("s4t3Dmnd", ui_s4t3Dmnd_Popup, "SaveForTrade")
    botConfig.set("s4tTrainer", ui_s4tTrainer_Popup, "SaveForTrade")
    botConfig.set("s4tRainbow", ui_s4tRainbow_Popup, "SaveForTrade")
    botConfig.set("s4tFullArt", ui_s4tFullArt_Popup, "SaveForTrade")
    botConfig.set("s4tCrown", ui_s4tCrown_Popup, "SaveForTrade")
    botConfig.set("s4tImmersive", ui_s4tImmersive_Popup, "SaveForTrade")
    botConfig.set("s4tShiny1Star", ui_s4tShiny1Star_Popup, "SaveForTrade")
    botConfig.set("s4tShiny2Star", ui_s4tShiny2Star_Popup, "SaveForTrade")
    botConfig.set("s4tRGB", ui_s4tRGB_Popup, "SaveForTrade")
    botConfig.set("s4tWishlist", ui_s4tWishlist_Popup, "SaveForTrade")
    botConfig.set("s4tWP", ui_s4tWP_Popup, "SaveForTrade")
    botConfig.set("s4tWPMinCards", ui_s4tWPMinCards_Popup, "SaveForTrade")
    botConfig.set("s4tKeepSyntheticScreenshots", ui_s4tKeepSyntheticScreenshots_Popup, "SaveForTrade")
    botConfig.set("s4tUseSyntheticScreenshots", ui_s4tUseSyntheticScreenshots_Popup, "SaveForTrade")
    botConfig.set("ocrShinedust", ui_ocrShinedust_Popup, "SaveForTrade")

    if (ui_s4tWPMinCards_Popup < 1)
        botConfig.set("s4tWPMinCards", 1, "SaveForTrade")
    if (ui_s4tWPMinCards_Popup > 2)
        botConfig.set("s4tWPMinCards", 2, "SaveForTrade")
return

S4TSettingsSelectGuiEscape:
CancelS4TSettings:
    Gui, S4TSettingsSelect:Destroy
return

; =================== UI - Collection Share Settings ===================
UpdateShareSettingsButtonText() {
    global botConfig

    curDm := ""
    GuiControlGet, curDm,, ui_deleteMethod
    if (ErrorLevel || curDm = "")
        curDm := botConfig.get("deleteMethod")

    if (curDm != "Inject Wonderpick 96P+") {
        Gui, Font, s9 Norm c9AA0A6, Segoe UI
        GuiControl, Font, ui_ShareSettingsButton
        GuiControl,, ui_ShareSettingsButton, Inject 96P+ only
        Ui_SetButtonTextColor("ui_ShareSettingsButton", 0x9AA0A6)
        Gui, Font, s9 Norm cWhite, Segoe UI
        return
    }

    if (ShareSettings_AnyEnabled()) {
        Gui, Font, s9 Norm cWhite, Segoe UI
        statusText := "Collection Share: On"
        shareBtnRgb := ""
    } else {
        Gui, Font, s9 Norm c9AA0A6, Segoe UI
        statusText := "Collection Share: Off"
        shareBtnRgb := 0x9AA0A6
    }
    GuiControl, Font, ui_ShareSettingsButton
    GuiControl,, ui_ShareSettingsButton, %statusText%
    Ui_SetButtonTextColor("ui_ShareSettingsButton", shareBtnRgb)
    Gui, Font, s9 Norm cWhite, Segoe UI
    return
}

; Tooltips for one Main row of the popup; rows are created on demand, so they
; are registered here instead of in HelpTT_Init.
ShareSettingsAddHelp(idx) {
    prefix := "ui_shareM" . idx
    HelpTT_Add(prefix . "Enabled_Popup", "shareEnabled", "When enabled, this Main requests one card per day.`nThe first account that owns it shares it at the end of its run.")
    HelpTT_Add(prefix . "Collection_Popup", "shareCollection", "Card Database collection of this Main, created with 'Import Collection' on the Main window.`nIt is updated from the Main's game history once a day to find the cards it is missing.`n'-' = not configured: nothing is shared to this Main.")
    HelpTT_Add(prefix . "FriendCode_Popup", "shareFriendCode", "This Main's Friend ID (16 digits; spaces and dashes are ignored).`nThe sharing account uses it to add the Main as a friend and favourite it before sharing.")
    HelpTT_Add(prefix . "Sort_Popup", "shareSort", "Which missing card is requested first:`n• Expansion: by collection number.`n• Rarity: 4-diamond cards first, then 3, 2 and 1 (by collection number within each rarity).")
    HelpTT_Add(prefix . "Expansion_Popup", "shareExpansion", "Which expansion the requested card comes from:`n• The newest expansion: shared straight from the card screen.`n• Any older entry: that expansion only - the sharing account opens 'View Other Booster Packs' and picks it by logo.")
}

ShowShareSettings:
    global g_sharePopupMains, g_shareExpansions
    HelpTT_DismissForClick()
    Gui, 1:Default
    Gui, Submit, NoHide

    GuiControlGet, curMethod, , ui_deleteMethod
    if (curMethod != "Inject Wonderpick 96P+") {
        MsgBox, 64, Collection Share, Daily collection share is for 'Inject Wonderpick 96P+' mode.`n`nSelect that method in Bot Settings first.
        return
    }
    mainsUi := ui_Mains + 0
    if (mainsUi < 1) {
        MsgBox, 64, Collection Share, Daily collection share requires at least 1 Main instance.`n`nSet 'Mains' to 1 or more first.
        return
    }
    g_sharePopupMains := mainsUi

    sharePopupW := 370
    PTCGPB_PopupRightOfCtl("ui_ShareSettingsButton", sharePopupW, 12, popupX, popupY)

    Gui, ShareSettingsSelect:Destroy
    Gui, ShareSettingsSelect:New, +ToolWindow -MaximizeBox -MinimizeBox +LastFound, Collection Share Settings
    Gui, ShareSettingsSelect:Color, 1E1E1E, 333333
    Gui, ShareSettingsSelect:Font, s10 cWhite, Segoe UI

    shareProfiles := ShareSettings_ListProfiles()
    g_shareExpansions := ShareSettings_ListExpansions()
    shareExpOptions := "", sep := ""
    for _, e in g_shareExpansions {
        shareExpOptions .= sep . e.name
        sep := "|"
    }
    if (shareExpOptions = "")
        shareExpOptions := "Latest" ; Helper file missing: keep one selectable entry

    Gui, ShareSettingsSelect:Font, s9 cGray, Segoe UI
    hintW := sharePopupW - 60
    Gui, ShareSettingsSelect:Add, Text, x15 y10 w%hintW%, One collection, friend code, sort order and expansion per Main.
    Gui, ShareSettingsSelect:Font, s10 cWhite, Segoe UI
    helpBtnX := sharePopupW - 37
    Gui, ShareSettingsSelect:Add, Button, x%helpBtnX% y5 w22 h22 vui_shareGuide_Popup, ?

    yPos := 48
    Loop, % g_sharePopupMains {
        idx := A_Index
        mainLabel := "Main" . (idx > 1 ? idx : "")
        shareCfg := ShareSettings_MainConfig(idx)

        foundIdx := 0
        Loop, % shareProfiles.Length() {
            if (shareProfiles[A_Index].key = shareCfg.collection)
                foundIdx := A_Index
        }
        hasPlaceholder := (shareCfg.collection = "" || foundIdx = 0)
        rowOptions := ""
        sep := ""
        if (hasPlaceholder) {
            rowOptions := "-"
            sep := "|"
        }
        Loop, % shareProfiles.Length() {
            rowOptions .= sep . shareProfiles[A_Index].displayName
            sep := "|"
        }
        shareSel := (hasPlaceholder ? 1 : foundIdx)
        sortChoice := (shareCfg.sort = "rarity" ? 2 : 1)
        expSel := g_shareExpansions.Length()
        if (expSel < 1)
            expSel := 1
        Loop, % g_shareExpansions.Length() {
            if (g_shareExpansions[A_Index].code = shareCfg.expansion) {
                expSel := A_Index
                break
            }
        }

        grpX := 15
        grpW := sharePopupW - 30
        grpH := 165
        Gui, ShareSettingsSelect:Add, GroupBox, x%grpX% y%yPos% w%grpW% h%grpH% cWhite, % mainLabel

        lblX := grpX + 15
        ctlX := grpX + 100
        ctlW := grpW - 115
        iy := yPos + 24

        Gui, ShareSettingsSelect:Add, Checkbox, % (shareCfg.enabled ? "Checked" : "") " vui_shareM" . idx . "Enabled_Popup x" . lblX . " y" . iy . " cWhite", Enabled
        iy += 27

        Gui, ShareSettingsSelect:Add, Text, x%lblX% y%iy% cWhite, Collection:
        Gui, ShareSettingsSelect:Add, DropDownList, % "vui_shareM" . idx . "Collection_Popup x" . ctlX . " y" . iy . " w" . ctlW . " Choose" . shareSel . " Background2A2A2A cWhite", %rowOptions%
        iy += 27

        Gui, ShareSettingsSelect:Add, Text, x%lblX% y%iy% cWhite, Friend code:
        Gui, ShareSettingsSelect:Add, Edit, % "vui_shareM" . idx . "FriendCode_Popup x" . ctlX . " y" . iy . " w" . ctlW . " h20 -E0x200 Background2A2A2A cWhite", % shareCfg.friendCode
        iy += 27

        Gui, ShareSettingsSelect:Add, Text, x%lblX% y%iy% cWhite, Sort order:
        Gui, ShareSettingsSelect:Add, DropDownList, % "vui_shareM" . idx . "Sort_Popup x" . ctlX . " y" . iy . " w" . ctlW . " Choose" . sortChoice . " Background2A2A2A cWhite", Expansion|Rarity
        iy += 27

        Gui, ShareSettingsSelect:Add, Text, x%lblX% y%iy% cWhite, Expansion:
        Gui, ShareSettingsSelect:Add, DropDownList, % "vui_shareM" . idx . "Expansion_Popup x" . ctlX . " y" . iy . " w" . ctlW . " Choose" . expSel . " Background2A2A2A cWhite", %shareExpOptions%

        ShareSettingsAddHelp(idx)
        yPos += grpH + 10
    }

    btnX := (sharePopupW - 150) / 2
    btn2X := btnX + 80
    Gui, ShareSettingsSelect:Add, Button, x%btnX% y%yPos% w70 h30 gApplyShareSettings, Apply
    Gui, ShareSettingsSelect:Add, Button, x%btn2X% y%yPos% w70 h30 gCancelShareSettings, Cancel
    yPos += 42

    Gui, ShareSettingsSelect:Show, x%popupX% y%popupY% w%sharePopupW% h%yPos%
return

ApplyShareSettings:
    Gui, ShareSettingsSelect:Submit, NoHide

    Loop, % g_sharePopupMains {
        GuiControlGet, shareFriendCode, ShareSettingsSelect:, ui_shareM%A_Index%FriendCode_Popup
        shareFriendCode := RegExReplace(shareFriendCode, "[\s-]")
        if (shareFriendCode != "" && !RegExMatch(shareFriendCode, "^\d{16}$")) {
            MsgBox, 64, Collection Share, % "Main" . (A_Index > 1 ? A_Index : "") . ": the friend code must be 16 digits.`n`nSpaces and dashes are ignored."
            return
        }
    }

    GoSub, saveShare

    Gui, ShareSettingsSelect:Destroy

    Gui, 1:Default

    UpdateShareSettingsButtonText()
return

saveShare:
    global g_sharePopupMains, g_shareExpansions
    Gui, ShareSettingsSelect:Default
    shareProfiles := ShareSettings_ListProfiles()
    Loop, % g_sharePopupMains {
        idx := A_Index
        GuiControlGet, shareCollectionSel,, ui_shareM%idx%Collection_Popup
        shareCollectionKey := ""
        Loop, % shareProfiles.Length() {
            if (shareProfiles[A_Index].displayName = shareCollectionSel) {
                shareCollectionKey := shareProfiles[A_Index].key
                break
            }
        }
        GuiControlGet, shareFriendCode,, ui_shareM%idx%FriendCode_Popup
        shareFriendCode := RegExReplace(shareFriendCode, "[\s-]")
        GuiControlGet, shareEnabled,, ui_shareM%idx%Enabled_Popup
        GuiControlGet, shareSort,, ui_shareM%idx%Sort_Popup
        shareSortKey := (shareSort = "Rarity" ? "rarity" : "expansion")
        GuiControlGet, shareExpSel,, ui_shareM%idx%Expansion_Popup
        shareExpCode := ""
        for _, e in g_shareExpansions {
            if (e.name = shareExpSel) {
                ; the newest set needs no picker: store "" so the choice keeps
                ; tracking future releases (old "Latest" semantics)
                shareExpCode := (e.code = ShareExpansionLatestCode()) ? "" : e.code
                break
            }
        }
        botConfig.set("shareMain" . idx . "Enabled", shareEnabled, "Extra")
        botConfig.set("shareMain" . idx . "Collection", shareCollectionKey, "Extra")
        botConfig.set("shareMain" . idx . "FriendCode", shareFriendCode, "Extra")
        botConfig.set("shareMain" . idx . "Sort", shareSortKey, "Extra")
        botConfig.set("shareMain" . idx . "Expansion", shareExpCode, "Extra")
    }
    botConfig.saveConfigToSettings("Extra")
return

ShareSettingsSelectGuiClose:
ShareSettingsSelectGuiEscape:
CancelShareSettings:
    Gui, ShareSettingsSelect:Destroy
return

; =================== UI - Tools and System Settings(New Window, Details) ===================
ShowToolsAndSystemSettings:
    HelpTT_DismissForClick()
    Gui, Submit, NoHide

    Gui, ToolsAndSystemSelect:Destroy
    Gui, ToolsAndSystemSelect:New, +ToolWindow -MaximizeBox -MinimizeBox +LastFound, Tools & System Settings
    Gui, ToolsAndSystemSelect:Color, 0B0C0E, 15171B
    Gui, ToolsAndSystemSelect:Font, s9 Norm cWhite, Segoe UI

    currentDeleteMethod := botConfig.get("deleteMethod")
    GuiControlGet, selectedDeleteMethod, 1:, ui_deleteMethod
    if (selectedDeleteMethod != "")
        currentDeleteMethod := selectedDeleteMethod

    col1X := 16
    col1W := 248
    yPos := 14

    ; === Left Column: Bot Actions, Special Event Missions, Account Resets, Backups ===
    Ui_AddSectionHeader("ToolsAndSystemSelect", col1X, yPos, col1W, "BOT ACTIONS", "4ADE80")
    yPos += 18

    Gui, ToolsAndSystemSelect:Add, Checkbox, % (botConfig.get("showcaseEnabled") ? "Checked" : "") " vui_showcaseEnabled_Popup x" . col1X . " y" . yPos . " w" . col1W . " cD8DEE9", 5x Showcase Likes
    yPos += 22
    Gui, ToolsAndSystemSelect:Add, Checkbox, % (botConfig.get("claimDailyMission") ? "Checked" : "") " vui_claimDailyMission_Popup x" . col1X . " y" . yPos . " w" . col1W . " cD8DEE9", Claim Daily 4 Hourglasses
    yPos += 22
    Gui, ToolsAndSystemSelect:Add, Checkbox, % (botConfig.get("receiveGift") ? "Checked" : "") " vui_receiveGift_Popup x" . col1X . " y" . yPos . " w" . col1W . " cD8DEE9", Receive Gift
    yPos += 22
    Gui, ToolsAndSystemSelect:Add, Checkbox, % (botConfig.get("claimSpecialPack") ? "Checked" : "") " vui_claimSpecialPack_Popup x" . col1X . " y" . yPos . " w" . col1W . " cD8DEE9", Claim Special Pack
    yPos += 22
    Gui, ToolsAndSystemSelect:Add, Checkbox, % (botConfig.get("slowMotion") ? "Checked" : "") " vui_slowMotion_Popup x" . col1X . " y" . yPos . " w" . col1W . " cD8DEE9", No Speedmod Menu Clicks
    yPos += 22
    Gui, ToolsAndSystemSelect:Add, Checkbox, % (botConfig.get("useSoloIdsFile") ? "Checked" : "") " vui_UseSoloIdsFile_Popup x" . col1X . " y" . yPos . " w" . col1W . " cD8DEE9", Use ids.txt in Solo Reroll
    yPos += 22
    if (currentDeleteMethod != "Create Bots (13P)") {
        Gui, ToolsAndSystemSelect:Add, Checkbox, % (botConfig.get("saveAccountFriendInfo") ? "Checked" : "") " vui_saveAccountFriendInfo_Popup x" . col1X . " y" . yPos . " w" . col1W . " cD8DEE9", Save Name + Friend Code
        yPos += 22
    }
    Gui, ToolsAndSystemSelect:Add, Checkbox, % (botConfig.get("inDepthHistoryImport") ? "Checked" : "") " vui_inDepthHistoryImport_Popup x" . col1X . " y" . yPos . " w" . col1W . " cD8DEE9", In-Depth History import
    yPos += 26
    yPos += 10

    Ui_AddSectionHeader("ToolsAndSystemSelect", col1X, yPos, col1W, "SPECIAL EVENT MISSIONS", "FFD700")
    yPos += 18

    Gui, ToolsAndSystemSelect:Add, Checkbox, % (botConfig.get("claimSpecialMissions") ? "Checked" : "") " vui_claimSpecialMissions_Popup x" . col1X . " y" . yPos . " w" . col1W . " cD8DEE9", Claim Rewards
    yPos += 21
    Gui, ToolsAndSystemSelect:Add, Checkbox, % (botConfig.get("wonderpickForEventMissions") ? "Checked" : "") " vui_wonderpickForEventMissions_Popup x" . col1X . " y" . yPos . " w" . col1W . " cD8DEE9", Wonderpick
    yPos += 25
    Gui, ToolsAndSystemSelect:Add, Button, x%col1X% y%yPos% w%col1W% h24 gOpenSpecialEventManager BackgroundTrans, Manage Special Events
    yPos += 31
    yPos += 10

    Ui_AddSectionHeader("ToolsAndSystemSelect", col1X, yPos, col1W, "ACCOUNT RESETS", "FF5522")
    yPos += 18

    Gui, ToolsAndSystemSelect:Add, Button, x%col1X% y%yPos% w%col1W% h23 gClearSpecialMissionHistory BackgroundTrans, Reset Claim Status
    yPos += 27
    Gui, ToolsAndSystemSelect:Add, Button, x%col1X% y%yPos% w%col1W% h23 gClearReceiveGiftHistory BackgroundTrans, Reset Receive Gift Status
    yPos += 27
    Gui, ToolsAndSystemSelect:Add, Button, x%col1X% y%yPos% w%col1W% h23 gClearPullHistory BackgroundTrans, Clear Pull History
    yPos += 30
    yPos += 10

    Ui_AddSectionHeader("ToolsAndSystemSelect", col1X, yPos, col1W, "BACKUPS", "38BDF8")
    yPos += 18

    Gui, ToolsAndSystemSelect:Add, Checkbox, % (botConfig.get("saveToGit") ? "Checked" : "") " vui_saveToGit_Popup gsaveToGit_Click x" . col1X . " y" . yPos . " w118 cD8DEE9", Backup to Git
    Gui, ToolsAndSystemSelect:Add, Checkbox, % (botConfig.get("saveToDisk") ? "Checked" : "") " vui_saveToDisk_Popup gsaveToDisk_Click x140 y" . yPos . " w124 cD8DEE9", Backup to Disk
    yPos += 24
    Gui, ToolsAndSystemSelect:Add, Button, x%col1X% y%yPos% w%col1W% h23 gShowBackupSettings BackgroundTrans, Backup settings...
    yPos += 28
    leftBottom := yPos

    ; === Right Column: MuMu & Display, System & Interface, Utilities ===
    col2X := 292
    col2W := 252
    yPos2 := 14

    Ui_AddSectionHeader("ToolsAndSystemSelect", col2X, yPos2, col2W, "MUMU && DISPLAY", "E5E9F0")
    yPos2 += 18

    Gui, ToolsAndSystemSelect:Add, Text, x%col2X% y%yPos2% w%col2W% cD0D0D0, % dict["Txt_Monitor"]
    yPos2 += 18
    SysGet, MonitorCount, MonitorCount
    MonitorOptions := ""
    Loop, %MonitorCount% {
        SysGet, MonitorName, MonitorName, %A_Index%
        SysGet, Monitor, Monitor, %A_Index%
        MonitorOptions .= (A_Index > 1 ? "|" : "") "" A_Index ": (" MonitorRight - MonitorLeft "x" MonitorBottom - MonitorTop ")"
    }
    SelectedMonitorIndex := RegExReplace(botConfig.get("SelectedMonitorIndex"), ":.*$")
    Gui, ToolsAndSystemSelect:Add, DropDownList, x%col2X% y%yPos2% w%col2W% vui_SelectedMonitorIndex_Popup Choose%SelectedMonitorIndex% Background15171B cWhite, %MonitorOptions%
    yPos2 += 29

    lblY := yPos2 + 3
    Gui, ToolsAndSystemSelect:Add, Text, x%col2X% y%lblY% w192 cD0D0D0, % dict["Txt_RowGap"]
    Gui, ToolsAndSystemSelect:Add, Edit, vui_RowGap_Popup x490 y%yPos2% w54 h22 +Multi -VScroll -WantReturn -Wrap -E0x200 +HwndhTsRowGap cWhite Center, % botConfig.get("RowGap")
    SpecialEventMgr_AddInputFrame("ToolsAndSystemSelect", 490, yPos2, 54, 22)
    SpecialEventMgr_PadEdit(hTsRowGap, 2, 3)
    yPos2 += 28

    lblY := yPos2 + 3
    Gui, ToolsAndSystemSelect:Add, Text, x%col2X% y%lblY% w192 cD0D0D0, % dict["Txt_StartOffset"]
    Gui, ToolsAndSystemSelect:Add, Edit, vui_StartOffset_Popup x490 y%yPos2% w54 h22 +Multi -VScroll -WantReturn -Wrap -E0x200 +HwndhTsStartOff cWhite Center, % botConfig.get("StartOffset")
    SpecialEventMgr_AddInputFrame("ToolsAndSystemSelect", 490, yPos2, 54, 22)
    SpecialEventMgr_PadEdit(hTsStartOff, 2, 3)
    yPos2 += 28

    Gui, ToolsAndSystemSelect:Add, Text, x%col2X% y%yPos2% w%col2W% cD0D0D0, % dict["Txt_FolderPath"]
    yPos2 += 18
    mumuFolderPath := botConfig.get("folderPath")
    if (mumuFolderPath = "" || mumuFolderPath = "C:\Program Files\Netease") {
        detectedMuMuFolder := getMuMuFolderInConfig()
        if (detectedMuMuFolder != "") {
            mumuFolderPath := detectedMuMuFolder
            botConfig.set("folderPath", mumuFolderPath, "ToolsAndSystem")
        }
    }
    Gui, ToolsAndSystemSelect:Add, Edit, vui_folderPath_Popup x%col2X% y%yPos2% w%col2W% h22 +Multi -VScroll -WantReturn -Wrap -E0x200 +HwndhTsFolderPath cWhite, % mumuFolderPath
    SpecialEventMgr_AddInputFrame("ToolsAndSystemSelect", col2X, yPos2, col2W, 22)
    SpecialEventMgr_PadEdit(hTsFolderPath, 6, 3)
    yPos2 += 30

    lblY := yPos2 + 3
    Gui, ToolsAndSystemSelect:Add, Text, x%col2X% y%lblY% w192 cD0D0D0, % dict["Txt_InstanceLaunchDelay"]
    Gui, ToolsAndSystemSelect:Add, Edit, vui_instanceLaunchDelay_Popup x490 y%yPos2% w54 h22 +Multi -VScroll -WantReturn -Wrap -E0x200 +HwndhTsDelay cWhite Center, % botConfig.get("instanceLaunchDelay")
    SpecialEventMgr_AddInputFrame("ToolsAndSystemSelect", 490, yPos2, 54, 22)
    SpecialEventMgr_PadEdit(hTsDelay, 2, 3)
    yPos2 += 28

    lblY := yPos2 + 3
    Gui, ToolsAndSystemSelect:Add, Text, x%col2X% y%lblY% w192 cD0D0D0, Stop Main before reset (min)
    Gui, ToolsAndSystemSelect:Add, Edit, vui_stopBeforeDailyResetMin_Popup x490 y%yPos2% w54 h22 +Multi -VScroll -WantReturn -Wrap -E0x200 +HwndhTsStopReset cWhite Center, % botConfig.get("stopBeforeDailyResetMin")
    SpecialEventMgr_AddInputFrame("ToolsAndSystemSelect", 490, yPos2, 54, 22)
    SpecialEventMgr_PadEdit(hTsStopReset, 2, 3)
    yPos2 += 30
    yPos2 += 10

    Ui_AddSectionHeader("ToolsAndSystemSelect", col2X, yPos2, col2W, "SYSTEM && INTERFACE", "B088F9")
    yPos2 += 18

    clientLanguageList := "en|es|fr|de|it|pt|jp|ko|cn"
    defaultClientLang := 1
    if (botConfig.get("clientLanguage") != "") {
        index := 0
        Loop, Parse, clientLanguageList, |
        {
            index++
            if (A_LoopField = botConfig.get("clientLanguage")) {
                defaultClientLang := index
                break
            }
        }
    }
    lblY := yPos2 + 3
    Gui, ToolsAndSystemSelect:Add, Text, x%col2X% y%lblY% w140 cD0D0D0, Client Language
    Gui, ToolsAndSystemSelect:Add, DropDownList, vui_clientLanguage_Popup choose%defaultClientLang% x438 y%yPos2% w106 Background15171B cWhite, %clientLanguageList%
    yPos2 += 27

    uiLanguageList := "English|中文|日本語|Deutsch"
    defaultUiLang := 1
    Loop, Parse, uiLanguageList, |
    {
        if (A_LoopField = botConfig.get("BotLanguage")) {
            defaultUiLang := A_Index
            break
        }
    }
    lblY := yPos2 + 3
    Gui, ToolsAndSystemSelect:Add, Text, x%col2X% y%lblY% w140 cD0D0D0, UI Language
    Gui, ToolsAndSystemSelect:Add, DropDownList, vui_BotLanguage_Popup choose%defaultUiLang% x438 y%yPos2% w106 Background15171B cWhite, %uiLanguageList%
    yPos2 += 27

    logLevel := botConfig.get("logLevel")
    StringLower, logLevel, logLevel
    logLevelChoose := 3
    if (logLevel = "error")
        logLevelChoose := 1
    else if (logLevel = "warn" || logLevel = "warning")
        logLevelChoose := 2
    else if (logLevel = "debug")
        logLevelChoose := 4
    else if (logLevel = "trace")
        logLevelChoose := 5
    lblY := yPos2 + 3
    Gui, ToolsAndSystemSelect:Add, Text, x%col2X% y%lblY% w140 cD0D0D0, Log Level
    Gui, ToolsAndSystemSelect:Add, DropDownList, vui_logLevel_Popup choose%logLevelChoose% x438 y%yPos2% w106 Background15171B cWhite, error|warn|info|debug|trace
    yPos2 += 29

    Gui, ToolsAndSystemSelect:Add, Checkbox, % (botConfig.get("autoLaunchMonitor") ? "Checked" : "") " vui_autoLaunchMonitor_Popup x" . col2X . " y" . yPos2 . " w" . col2W . " cD8DEE9", % dict["Txt_autoLaunchMonitor"]
    yPos2 += 22
    Gui, ToolsAndSystemSelect:Add, Checkbox, % (botConfig.get("useFastScreenCapture") ? "Checked" : "") " vui_useFastScreenCapture_Popup x" . col2X . " y" . yPos2 . " w" . col2W . " cD8DEE9", % dict["Txt_useFastScreenCapture"]
    yPos2 += 22
    if (currentDeleteMethod != "Create Bots (13P)") {
        Gui, ToolsAndSystemSelect:Add, Checkbox, % (botConfig.get("startCockpitWithBot") ? "Checked" : "") " vui_startCockpitWithBot_Popup x" . col2X . " y" . yPos2 . " w" . col2W . " cD8DEE9", Auto-open Cockpit
        yPos2 += 26
    } else {
        yPos2 += 4
    }
    yPos2 += 10

    Ui_AddSectionHeader("ToolsAndSystemSelect", col2X, yPos2, col2W, "UTILITIES", "5C85FF")
    yPos2 += 18

    Gui, ToolsAndSystemSelect:Add, Button, x%col2X% y%yPos2% w%col2W% h23 gRunXMLDuplicateTool BackgroundTrans, XML Duplicate Remover
    yPos2 += 27
    Gui, ToolsAndSystemSelect:Add, Button, x%col2X% y%yPos2% w%col2W% h23 gRunXMLManagerTool BackgroundTrans, XML Account Manager
    yPos2 += 27
    Gui, ToolsAndSystemSelect:Add, Button, x%col2X% y%yPos2% w%col2W% h23 gShowVersionManager BackgroundTrans, Version Manager
    yPos2 += 27
    Gui, ToolsAndSystemSelect:Add, Button, x%col2X% y%yPos2% w%col2W% h23 gRunInstanceManager BackgroundTrans, Instance Manager
    yPos2 += 28
    rightBottom := yPos2

    contentBottom := (leftBottom > rightBottom ? leftBottom : rightBottom)
    vDivH := contentBottom - 14
    Gui, ToolsAndSystemSelect:Add, Progress, x278 y14 w1 h%vDivH% Background22262E c22262E, 100

    hDivY := contentBottom + 6
    Gui, ToolsAndSystemSelect:Add, Progress, x16 y%hDivY% w528 h1 Background22262E c22262E, 100

    buttonY := contentBottom + 16
    Gui, ToolsAndSystemSelect:Font, s9 Bold cWhite, Segoe UI
    Gui, ToolsAndSystemSelect:Add, Button, x368 y%buttonY% w84 h28 Default gApplyToolsAndSystemSettings BackgroundTrans, Apply
    Gui, ToolsAndSystemSelect:Font, s9 Norm cWhite, Segoe UI
    Gui, ToolsAndSystemSelect:Add, Button, x460 y%buttonY% w84 h28 gCancelToolsAndSystemSettings BackgroundTrans, Cancel
    finalY := buttonY + 40

    PTCGPB_PopupCenterOnMainMonitor(560, finalY, popupX, popupY)
    Ui_ApplyDarkTheme("ToolsAndSystemSelect")
    Gui, ToolsAndSystemSelect:Show, x%popupX% y%popupY% w560 h%finalY%
return

ApplyToolsAndSystemSettings:
    Gui, ToolsAndSystemSelect:Submit, NoHide

    GoSub, saveToolsAndSystemSettings

    Gui, ToolsAndSystemSelect:Destroy

    Gui, 1:Default

    ; The main window is built once at startup, so a language change needs a reload to take effect.
    if (ui_BotLanguage_Popup != "" && ui_BotLanguage_Popup != botConfig.get("BotLanguage")) {
        langMap := { "English": "en", "中文": "cn", "日本語": "jp", "Deutsch": "de" }
        botConfig.set("BotLanguage", ui_BotLanguage_Popup, "General")
        botConfig.set("defaultBotLanguage", (langMap.HasKey(ui_BotLanguage_Popup) ? langMap[ui_BotLanguage_Popup] : "en"), "General")
        botConfig.saveConfigToSettings("ALL")
        Reload
    }
return

saveToolsAndSystemSettings:
    botConfig.set("showcaseEnabled", ui_showcaseEnabled_Popup, "ToolsAndSystem")
    botConfig.set("inDepthHistoryImport", ui_inDepthHistoryImport_Popup, "ToolsAndSystem")
    botConfig.set("claimSpecialPack", ui_claimSpecialPack_Popup, "ToolsAndSystem")
    botConfig.set("claimDailyMission", ui_claimDailyMission_Popup, "ToolsAndSystem")
    botConfig.set("slowMotion", ui_slowMotion_Popup, "ToolsAndSystem")
    botConfig.set("useSoloIdsFile", ui_UseSoloIdsFile_Popup, "ToolsAndSystem")
    if (currentDeleteMethod != "Create Bots (13P)")
        botConfig.set("saveAccountFriendInfo", ui_saveAccountFriendInfo_Popup, "ToolsAndSystem")
    botConfig.set("claimSpecialMissions", ui_claimSpecialMissions_Popup, "ToolsAndSystem")
    botConfig.set("wonderpickForEventMissions", ui_wonderpickForEventMissions_Popup, "ToolsAndSystem")

    botConfig.set("SelectedMonitorIndex", ui_SelectedMonitorIndex_Popup, "ToolsAndSystem")
    botConfig.set("RowGap", ui_RowGap_Popup, "ToolsAndSystem")
    botConfig.set("StartOffset", ui_StartOffset_Popup, "ToolsAndSystem")
    botConfig.set("folderPath", ui_folderPath_Popup, "ToolsAndSystem")
    botConfig.set("clientLanguage", ui_clientLanguage_Popup, "ToolsAndSystem")
    botConfig.set("instanceLaunchDelay", ui_instanceLaunchDelay_Popup, "ToolsAndSystem")
    botConfig.set("stopBeforeDailyResetMin", ui_stopBeforeDailyResetMin_Popup, "ToolsAndSystem")
    botConfig.set("autoLaunchMonitor", ui_autoLaunchMonitor_Popup, "ToolsAndSystem")
    botConfig.set("useFastScreenCapture", ui_useFastScreenCapture_Popup, "ToolsAndSystem")
    botConfig.set("logLevel", ui_logLevel_Popup, "ToolsAndSystem")
    currentDeleteMethod := botConfig.get("deleteMethod")
    GuiControlGet, selectedDeleteMethod, 1:, ui_deleteMethod
    if (selectedDeleteMethod != "")
        currentDeleteMethod := selectedDeleteMethod
    if (currentDeleteMethod != "Create Bots (13P)")
        botConfig.set("startCockpitWithBot", ui_startCockpitWithBot_Popup, "ToolsAndSystem")
    botConfig.set("saveToGit", ui_saveToGit_Popup, "ToolsAndSystem")
    botConfig.set("saveToDisk", ui_saveToDisk_Popup, "ToolsAndSystem")
    botConfig.set("receiveGift", ui_receiveGift_Popup, "ToolsAndSystem")

    if(botConfig.get("SelectedMonitorIndex") = "")
        botConfig.set("SelectedMonitorIndex", "1:", "ToolsAndSystem")
return

ToolsAndSystemSelectGuiEscape:
CancelToolsAndSystemSettings:
    Gui, ToolsAndSystemSelect:Destroy
return

OpenSpecialEventManager:
    LogUserAction("Open special event manager")
    PTCGPB_PopupCenterOnMainMonitor(980, 634, popupX, popupY)
    SpecialEventMgr_Open(popupX, popupY)
return


saveToGit_Click:
    GuiControlGet, ui_saveToGit_Popup, ToolsAndSystemSelect:, ui_saveToGit_Popup
    if (ui_saveToGit_Popup) {
        gitRoot := A_ScriptDir
        if (!IsGitRepo(gitRoot)) {
            GuiControl, ToolsAndSystemSelect:, ui_saveToGit_Popup, 0
            MsgBox, 48, Git Error, The script directory is not a git repository.`nBackup to Git cannot be enabled.`n`nTo fix this, run: git init`nIt is also recommended to connect it to a remote repository.
        } else if (!BackupCategoriesSelected(botConfig)) {
            GuiControl, ToolsAndSystemSelect:, ui_saveToGit_Popup, 0
            MsgBox, 48, Backup Error, Select at least one backup category in Backup settings before enabling Backup to Git.
        }
    }
return

saveToDisk_Click:
    GuiControlGet, ui_saveToDisk_Popup, ToolsAndSystemSelect:, ui_saveToDisk_Popup
    if (ui_saveToDisk_Popup) {
        folder := botConfig.get("diskBackupFolder")
        if (folder = "" || !InStr(FileExist(folder), "D")) {
            GuiControl, ToolsAndSystemSelect:, ui_saveToDisk_Popup, 0
            MsgBox, 48, Disk Backup, Choose a valid destination folder in Backup settings before enabling Backup to Disk.
        } else if (!BackupDestinationIsSafe(A_ScriptDir, folder)) {
            GuiControl, ToolsAndSystemSelect:, ui_saveToDisk_Popup, 0
            MsgBox, 48, Disk Backup, The backup folder cannot be the application folder or one of its subfolders.
        } else if (!BackupCategoriesSelected(botConfig)) {
            GuiControl, ToolsAndSystemSelect:, ui_saveToDisk_Popup, 0
            MsgBox, 48, Backup Error, Select at least one backup category in Backup settings before enabling Backup to Disk.
        }
    }
return

ShowBackupSettings:
    Gui, BackupSettings:Destroy
    Gui, BackupSettings:New, +ToolWindow -MaximizeBox -MinimizeBox +AlwaysOnTop +LastFound, Backup Settings
    Gui, BackupSettings:Color, 0B0C0E, 15171B
    Gui, BackupSettings:Font, s9 Norm cWhite, Segoe UI

    y := 14
    Ui_AddSectionHeader("BackupSettings", 16, y, 388, "SCHEDULE && DESTINATION", "38BDF8")
    y += 18

    lblY := y + 3
    Gui, BackupSettings:Add, Text, x16 y%lblY% w310 cD0D0D0, Interval (minutes, shared by Git and Disk)
    Gui, BackupSettings:Add, Edit, vui_backupIntervalMinutes x344 y%y% w60 h22 +Multi -VScroll -WantReturn -Wrap -E0x200 +HwndhBkInt cWhite Center, % botConfig.get("backupIntervalMinutes")
    Ui_AddInputFrame("BackupSettings", 344, y, 60, 22)
    SpecialEventMgr_PadEdit(hBkInt, 2, 3)
    y += 30

    Gui, BackupSettings:Add, Text, x16 y%y% w388 cD0D0D0, Disk backup folder
    y += 18
    Gui, BackupSettings:Add, Edit, vui_diskBackupFolder x16 y%y% w310 h22 +Multi -VScroll -WantReturn -Wrap -E0x200 +HwndhBkDir cWhite, % botConfig.get("diskBackupFolder")
    Ui_AddInputFrame("BackupSettings", 16, y, 310, 22)
    SpecialEventMgr_PadEdit(hBkDir, 6, 3)
    Gui, BackupSettings:Add, Button, x334 y%y% w70 h22 gBrowseDiskBackupFolder BackgroundTrans, Browse
    y += 32
    y += 10

    Ui_AddSectionHeader("BackupSettings", 16, y, 388, "INCLUDE IN BACKUP (GIT && DISK)", "38BDF8")
    y += 18

    Gui, BackupSettings:Add, Checkbox, % (GetBackupFlag(botConfig, "backupAccountsXml", 1) ? "Checked" : "") " vui_backupAccountsXml x16 y" . y . " w388 cD8DEE9", Accounts XML (Saved/*.xml)
    y += 22
    Gui, BackupSettings:Add, Checkbox, % (GetBackupFlag(botConfig, "backupAccountsJson", 1) ? "Checked" : "") " vui_backupAccountsJson x16 y" . y . " w388 cD8DEE9", Accounts JSON (Cards/accounts/*.json)
    y += 22
    Gui, BackupSettings:Add, Checkbox, % (GetBackupFlag(botConfig, "backupSettingsIni", 1) ? "Checked" : "") " vui_backupSettingsIni x16 y" . y . " w388 cD8DEE9", Settings.ini
    y += 22
    Gui, BackupSettings:Add, Checkbox, % (GetBackupFlag(botConfig, "backupShowcaseIds", 1) ? "Checked" : "") " vui_backupShowcaseIds x16 y" . y . " w388 cD8DEE9", showcase_ids.txt
    y += 22
    Gui, BackupSettings:Add, Checkbox, % (GetBackupFlag(botConfig, "backupManualVipIds", 1) ? "Checked" : "") " vui_backupManualVipIds x16 y" . y . " w388 cD8DEE9", manual_vip_ids.txt
    y += 22
    Gui, BackupSettings:Add, Checkbox, % (GetBackupFlag(botConfig, "backupFriendsGPTested", 1) ? "Checked" : "") " vui_backupFriendsGPTested x16 y" . y . " w388 cD8DEE9", FriendsGPTested_*.txt
    y += 22
    Gui, BackupSettings:Add, Checkbox, % (GetBackupFlag(botConfig, "backupSpecialEvents", 1) ? "Checked" : "") " vui_backupSpecialEvents x16 y" . y . " w388 cD8DEE9", SpecialEvents .sevt (Events + PastEvents)
    y += 28

    Gui, BackupSettings:Add, Progress, x16 y%y% w388 h1 Background22262E c22262E, 100
    y += 10

    Gui, BackupSettings:Add, Button, x16 y%y% w110 h28 gBackupNow BackgroundTrans, Backup Now
    Gui, BackupSettings:Font, s9 Bold cWhite, Segoe UI
    Gui, BackupSettings:Add, Button, x236 y%y% w80 h28 Default gApplyBackupSettings BackgroundTrans, Apply
    Gui, BackupSettings:Font, s9 Norm cWhite, Segoe UI
    Gui, BackupSettings:Add, Button, x324 y%y% w80 h28 gCancelBackupSettings BackgroundTrans, Cancel
    y += 40

    WinGetPos, toolsX, toolsY, toolsW, toolsH, A
    Ui_ApplyDarkTheme("BackupSettings")
    if (toolsX = "") {
        Gui, BackupSettings:Show, w420 h%y%
    } else {
        bx := toolsX + 30
        by := toolsY + 30
        dpiScale := A_ScreenDPI / 96.0
        physW := Round(420 * dpiScale)
        physH := Round(y * dpiScale)
        SysGet, monCount, MonitorCount
        foundMon := false
        Loop, %monCount% {
            SysGet, wa, MonitorWorkArea, %A_Index%
            if (toolsX >= waLeft && toolsX < waRight && toolsY >= waTop && toolsY < waBottom) {
                foundMon := true
                break
            }
        }
        if (!foundMon)
            SysGet, wa, MonitorWorkArea
        if (bx + physW > waRight)
            bx := waRight - physW - 8
        if (bx < waLeft)
            bx := waLeft + 8
        if (by + physH > waBottom)
            by := waBottom - physH - 8
        if (by < waTop)
            by := waTop + 8
        Gui, BackupSettings:Show, x%bx% y%by% w420 h%y%
    }
return

BrowseDiskBackupFolder:
    FileSelectFolder, selectedFolder, *%A_ScriptDir%, 3, Select disk backup folder
    if (selectedFolder != "")
        GuiControl, BackupSettings:, ui_diskBackupFolder, %selectedFolder%
return

ApplyBackupSettings:
    Gui, BackupSettings:Submit, NoHide
    if (!ValidateAndSaveBackupSettings())
        return
    botConfig.saveConfigToSettings("ToolsAndSystem")
    Gui, BackupSettings:Destroy
return

BackupSettingsGuiEscape:
CancelBackupSettings:
    Gui, BackupSettings:Destroy
return

BackupNow:
    LogUserAction("Backup now")
    Gui, BackupSettings:Submit, NoHide
    if (!ValidateAndSaveBackupSettings(true))
        return
    botConfig.saveConfigToSettings("ToolsAndSystem")

    paths := BuildBackupPaths(botConfig)
    srcRoot := A_ScriptDir
    destFolder := botConfig.get("diskBackupFolder")
    summary := ""
    doGit := botConfig.get("saveToGit")

    Progress, M B1 FS10 ZH12 FM10 WM700 W420 CW0B0C0E CTFFFFFF CB4AAE3A, Preparing backup..., Backup Now, Backup Now
    Progress, 15, Copying files to disk..., Backup Now, Backup Now

    if (!BackupToDisk(srcRoot, destFolder, paths, "BackupNow.txt"))
        summary .= "Disk backup failed.`n"
    else
        summary .= "Disk backup completed to:`n" . destFolder . "`n"

    if (doGit) {
        Progress, 55, Preparing Git backup..., Backup Now, Backup Now
        if (!IsGitRepo(srcRoot)) {
            summary .= "Git backup skipped: folder is not a git repository.`n"
        } else {
            Progress, 70, Committing and pushing to Git..., Backup Now, Backup Now
            if (!CommitAndPushGit(srcRoot, "BackupNow.txt", paths))
                summary .= "Git backup failed.`n"
            else
                summary .= "Git backup completed.`n"
        }
    }

    Progress, 100, Backup complete, Backup Now, Backup Now
    Sleep, 450
    Progress, Off

    MsgBox, 64, Backup Now, %summary%
return

; Saves Backup Settings popup values into botConfig.
; For Backup Now, requireDiskFolder can force a destination folder check.
ValidateAndSaveBackupSettings(requireDiskFolder := false) {
    global botConfig
    global ui_backupIntervalMinutes, ui_diskBackupFolder
    global ui_backupAccountsXml, ui_backupAccountsJson, ui_backupSettingsIni
    global ui_backupShowcaseIds, ui_backupManualVipIds, ui_backupFriendsGPTested, ui_backupSpecialEvents

    mins := ui_backupIntervalMinutes + 0
    if (mins < 5) {
        MsgBox, 48, Backup Settings, Interval must be at least 5 minutes.
        return false
    }

    botConfig.set("backupIntervalMinutes", mins, "ToolsAndSystem")
    botConfig.set("diskBackupFolder", ui_diskBackupFolder, "ToolsAndSystem")
    SetBackupFlag(botConfig, "backupAccountsXml", ui_backupAccountsXml)
    SetBackupFlag(botConfig, "backupAccountsJson", ui_backupAccountsJson)
    SetBackupFlag(botConfig, "backupSettingsIni", ui_backupSettingsIni)
    SetBackupFlag(botConfig, "backupShowcaseIds", ui_backupShowcaseIds)
    SetBackupFlag(botConfig, "backupManualVipIds", ui_backupManualVipIds)
    SetBackupFlag(botConfig, "backupFriendsGPTested", ui_backupFriendsGPTested)
    SetBackupFlag(botConfig, "backupSpecialEvents", ui_backupSpecialEvents)

    if (!BackupCategoriesSelected(botConfig)) {
        MsgBox, 48, Backup Settings, Select at least one backup category.
        return false
    }

    folder := botConfig.get("diskBackupFolder")
    if ((requireDiskFolder || botConfig.get("saveToDisk")) && (folder = "" || !InStr(FileExist(folder), "D"))) {
        MsgBox, 48, Backup Settings, Choose a valid disk backup folder.
        return false
    }
    if ((requireDiskFolder || botConfig.get("saveToDisk")) && !BackupDestinationIsSafe(A_ScriptDir, folder)) {
        MsgBox, 48, Backup Settings, The backup folder cannot be the application folder or one of its subfolders.
        return false
    }
    return true
}

ClearSpecialMissionHistory:
    MsgBox, 4, Clear Special Mission History, Reset Special Mission completion history for the current account metadata files? This will clear the X flag and specialEvents claim counts in Accounts\Cards\accounts so that PTCGPB will try collecting Special Missions again for those accounts.
    IfMsgBox, Yes
    {
        changed := AccountMetadata_ClearFlagEverywhere("X")
        changed := changed = "" ? 0 : changed + 0
        LogUserAction("Clear account flag", "flag=X | accounts changed=" . changed)

        MsgBox, 64, Clear Special Mission History Complete, % "Done`nAccounts changed: " . changed
    }
return

ClearReceiveGiftHistory:
    MsgBox, 4, Clear Receive Gift History, Reset Receive Gift history for the current account metadata files? This will clear the R flag in Accounts\Cards\accounts so that PTCGPB will try Receive Gift again for those accounts.
    IfMsgBox, Yes
    {
        changed := AccountMetadata_ClearFlagEverywhere("R")
        changed := changed = "" ? 0 : changed + 0
        LogUserAction("Clear account flag", "flag=R | accounts changed=" . changed)

        MsgBox, 64, Clear Receive Gift History Complete, % "Done`nAccounts changed: " . changed
    }
return

ClearPullHistory:
    HelpTT_DismissForClick()
    Gui, PullHistoryConfirm:Destroy
    Gui, ToolsAndSystemSelect:+Disabled
    Gui, PullHistoryConfirm:New, +ToolWindow -MaximizeBox -MinimizeBox +AlwaysOnTop +OwnerToolsAndSystemSelect, Clear Pull History
    Gui, PullHistoryConfirm:Color, 0B0C0E, 15171B
    Ui_AddSectionHeader("PullHistoryConfirm", 16, 14, 448, "CLEAR PULL HISTORY", "FF5522")
    Gui, PullHistoryConfirm:Font, s9 Norm cD8DEE9, Segoe UI
    warningText := "Clearing pull history removes all recorded pulls and resets the H flag. The history will be recovered on a new login.`n`nOnly use this when cards are missing from the card database. Traded cards and shared cards will be kept."
    Gui, PullHistoryConfirm:Add, Text, x16 y36 w448 h66 BackgroundTrans, %warningText%
    Gui, PullHistoryConfirm:Add, Progress, x16 y108 w448 h1 Background22262E c22262E, 100
    Gui, PullHistoryConfirm:Font, s9 Bold cWhite, Segoe UI
    Gui, PullHistoryConfirm:Add, Button, x16 y118 w148 h28 gPullHistoryConfirmClearAll vui_PullHistClearBtn BackgroundTrans, Clear pull history
    Gui, PullHistoryConfirm:Font, s9 Norm cWhite, Segoe UI
    Gui, PullHistoryConfirm:Add, Button, x172 y118 w196 h28 gPullHistoryConfirmFlagOnly BackgroundTrans, Only clear history flag
    Gui, PullHistoryConfirm:Font, s9 Bold cWhite, Segoe UI
    Gui, PullHistoryConfirm:Add, Button, x376 y118 w88 h28 gPullHistoryConfirmCancel Default BackgroundTrans, Cancel
    Gui, PullHistoryConfirm:Font, s9 Norm cWhite, Segoe UI
    Ui_SetButtonAccent("PullHistoryConfirm", "ui_PullHistClearBtn", 0x6E2A2A, 0x873434, 0x572020, 0xA84646, 0xC45858)
    Ui_ApplyDarkTheme("PullHistoryConfirm")
    Gui, PullHistoryConfirm:Show, w480 h158
return

PullHistoryConfirmClearAll:
    Gui, PullHistoryConfirm:Destroy
    Gui, ToolsAndSystemSelect:-Disabled
    changed := AccountMetadata_ClearPullHistoryEverywhere()
    changed := changed = "" ? 0 : changed + 0
    LogUserAction("Clear pull history", "accounts changed=" . changed)

    MsgBox, 64, Clear Pull History Complete, % "Done`nAccounts changed: " . changed
return

PullHistoryConfirmFlagOnly:
    Gui, PullHistoryConfirm:Destroy
    Gui, ToolsAndSystemSelect:-Disabled
    changed := AccountMetadata_ClearFlagEverywhere("H")
    changed := changed = "" ? 0 : changed + 0
    LogUserAction("Clear account flag", "flag=H | accounts changed=" . changed)

    MsgBox, 64, Clear History Flag Complete, % "Done`nAccounts changed: " . changed
return

PullHistoryConfirmCancel:
PullHistoryConfirmGuiClose:
PullHistoryConfirmGuiEscape:
    Gui, PullHistoryConfirm:Destroy
    Gui, ToolsAndSystemSelect:-Disabled
    Gui, ToolsAndSystemSelect:Show
return

ClearForceInjectFlags:
    MsgBox, 4, Clear Force Inject Flags, Clear the FI flag from all account metadata? Accounts can then be force-injected once again when Force inject accounts is enabled.
    IfMsgBox, Yes
    {
        changed := AccountMetadata_ClearFlagEverywhere("FI")
        changed := changed = "" ? 0 : changed + 0
        LogUserAction("Clear account flag", "flag=FI | accounts changed=" . changed)

        MsgBox, 64, Clear Force Inject Flags Complete, % "Done`nAccounts changed: " . changed
    }
return

; =================== Logic - Start Bot Button Action ===================
Save:
    HelpTT_Dismiss()
    Gui, Submit, NoHide

    ;Deluxe := 0 ; Turn off Deluxe for all users now that pack is removed

    if (!SaveAllSettings())
        return

    if(StrLen(A_ScriptDir) > 200 || InStr(A_ScriptDir, " ")) {
        MsgBox, 0x40000,, % dict["Error_BotPathTooLong"]
        return
    }

    ; Pack stats, shinedust, friend-name OCR, GP Test, Battle Tutorial, and
    ; Collection Share need RapidOCR. Prompt to download if missing.
    if (!RapidOcr_EnsureInstalled()) {
        LogWarn("Start blocked: RapidOCR is not installed")
        MsgBox, 0x40010, RapidOCR Required, The RapidOCR engine is not installed.`n`nClick Start again to download it.
        return
    }

    if (botConfig.get("deleteMethod") != "Inject Rewards") {
        if (!ShowStartBotConfirmDialog())
            return
    }
    if (botConfig.get("deleteMethod") = "Inject Rewards") {
        irDailyChecked := botConfig.get("claimDailyMission") ? "Checked" : ""
        irClaimChecked := botConfig.get("claimSpecialMissions") ? "Checked" : ""
        irGiftChecked := botConfig.get("receiveGift") ? "Checked" : ""
        irWPChecked := botConfig.get("wonderpickForEventMissions") ? "Checked" : ""
        irShinedustChecked := botConfig.get("ocrShinedust") ? "Checked" : ""
        irSaveFCChecked := botConfig.get("saveAccountFriendInfo") ? "Checked" : ""
        irSpecialPackChecked := botConfig.get("claimSpecialPack") ? "Checked" : ""

        g_irDialogResult := "cancel"
        Gui, InjectReqDlg:Destroy
        Gui, InjectReqDlg:New, +AlwaysOnTop +ToolWindow -MaximizeBox -MinimizeBox +LastFound, Inject Rewards Options
        Gui, InjectReqDlg:Color, 0B0C0E, 15171B
        Ui_AddSectionHeader("InjectReqDlg", 16, 14, 308, "INJECT REWARDS ACTIONS", "4ADE80")
        Gui, InjectReqDlg:Font, s8 Norm c9AA0A6, Segoe UI
        Gui, InjectReqDlg:Add, Text, x16 y33 w308, Confirm the actions for 'Inject Rewards' (leave all unchecked to only log in and out):
        Gui, InjectReqDlg:Font, s9 Norm cWhite, Segoe UI
        irY := 68
        Gui, InjectReqDlg:Add, Checkbox, x16 y%irY% w308 cD8DEE9 vui_irSaveFC %irSaveFCChecked%, Save Name + Friend Code
        irY += 22
        Gui, InjectReqDlg:Add, Checkbox, x16 y%irY% w308 cD8DEE9 vui_irWP %irWPChecked%, Wonderpick
        irY += 22
        Gui, InjectReqDlg:Add, Checkbox, x16 y%irY% w308 cD8DEE9 vui_irDaily %irDailyChecked%, Claim Daily 4 Hourglasses
        irY += 22
        Gui, InjectReqDlg:Add, Checkbox, x16 y%irY% w308 cD8DEE9 vui_irClaim %irClaimChecked%, Claim Special Missions
        irY += 22
        Gui, InjectReqDlg:Add, Checkbox, x16 y%irY% w308 cD8DEE9 vui_irGift %irGiftChecked%, Receive Gift
        irY += 22
        Gui, InjectReqDlg:Add, Checkbox, x16 y%irY% w308 cD8DEE9 vui_irShinedust %irShinedustChecked%, Track Shinedust
        irY += 22
        Gui, InjectReqDlg:Add, Checkbox, x16 y%irY% w308 cD8DEE9 vui_irSpecialPack %irSpecialPackChecked%, Claim Special Pack
        irY += 28
        Gui, InjectReqDlg:Add, Progress, x16 y%irY% w308 h1 Background22262E c22262E, 100
        irY += 10
        Gui, InjectReqDlg:Font, s9 Bold cWhite, Segoe UI
        Gui, InjectReqDlg:Add, Button, x156 y%irY% w80 h28 gInjectReqDlgOK Default BackgroundTrans, OK
        Gui, InjectReqDlg:Font, s9 Norm cWhite, Segoe UI
        Gui, InjectReqDlg:Add, Button, x244 y%irY% w80 h28 gInjectReqDlgCancel BackgroundTrans, Cancel
        irH := irY + 40
        PTCGPB_PopupRightOfCtl("ui_StartBotButton", 340, 12, dlgX, dlgY, irH)
        Ui_ApplyDarkTheme("InjectReqDlg")
        Gui, InjectReqDlg:Show, x%dlgX% y%dlgY% w340 h%irH%
        irDlgHwnd := WinExist()
        WinWaitClose, ahk_id %irDlgHwnd%
        if (g_irDialogResult = "cancel")
            return
    }

    if (PromptClaimSpecialMissionsSevtMismatch())
        botConfig.saveConfigToSettings("ALL")

    if (botConfig.get("deleteMethod") = "Inject Rewards" && !botConfig.get("claimDailyMission") && !botConfig.get("claimSpecialMissions") && !botConfig.get("receiveGift") && !botConfig.get("wonderpickForEventMissions") && !botConfig.get("ocrShinedust") && !botConfig.get("saveAccountFriendInfo") && !botConfig.get("claimSpecialPack")) {
        MsgBox, 48, Setting Warning, No actions are enabled for 'Inject Rewards'. The game will only log in and out for each account.
    }

    HelpTT_Dismiss()
    Gui, 1:Destroy

    AccountMetadata_RepairAccountsFromSnapshot()
    AccountMetadata_Ensure()
    StartBot()
return

ShowStartBotConfirmDialog() {
    global botConfig, dict, session, MainGuiName, g_startConfirmResult

    g_startConfirmResult := false
    method := botConfig.get("deleteMethod")

    isInjectWP := (method = "Inject Wonderpick 96P+")
    isInject13P := (method = "Inject 13P+")
    isCreateBots := (method = "Create Bots (13P)")
    isShopPacks := (method = "Claim Shop Packs")
    isBattleTut := (method = "Battle Tutorial")
    isRename := (method = "Rename Account")
    usesSavedAccounts := !isCreateBots
    opensPacks := (isInjectWP || isInject13P || isCreateBots)
    usesS4T := botConfig.get("s4tEnabled") && (isInjectWP || isInject13P || isCreateBots || (isShopPacks && botConfig.get("receiveGift")))

    instText := botConfig.get("Instances") . ((isInjectWP && botConfig.get("runMain")) ? ("  +  " . botConfig.get("Mains") . " Main") : "")

    actionText := ""
    if (isBattleTut)
        actionText := "Complete Battle Tutorial on accounts without BT flag"
    else if (isRename)
        actionText := "Rename eligible accounts (age & cooldown checked)"
    else if (isShopPacks)
        actionText := "Purchase selected shop pack(s) on eligible accounts"

    sortText := ""
    if (usesSavedAccounts) {
        sortMap := {"ModifiedAsc": "Oldest First", "ModifiedDesc": "Newest First", "PacksAsc": "Fewest Packs First", "PacksDesc": "Most Packs First", "LastLoginAsc": "Oldest Last Login"}
        sKey := botConfig.get("injectSortMethod")
        sortText := sortMap.HasKey(sKey) ? sortMap[sKey] : sKey
    }

    packChips := []
    packHeader := "SELECTED PACKS"
    if (isShopPacks) {
        packHeader := "SHOP PACKS"
        shopSelMap := GetSelectedShopPackIDs()
        for _, pId in session.get("shopPackOrder") {
            if (shopSelMap.HasKey(pId))
                packChips.Push({text: (dict["Txt_ShopPack_" . pId] ? dict["Txt_ShopPack_" . pId] : pId), bg: 0x2A2822, border: 0x5A5038, fg: 0xEDE6D6})
        }
    } else if (opensPacks) {
        for pId, val in botConfig.packSettings {
            if (val)
                packChips.Push({text: (dict["Txt_" . pId] ? dict["Txt_" . pId] : pId), bg: 0x2A2822, border: 0x5A5038, fg: 0xEDE6D6})
        }
    }

    optChips := []
    optItems := []
    if (isInjectWP && botConfig.get("packMethod"))
        optItems.Push("1 Pack Method")
    if ((isInjectWP || isInject13P) && botConfig.get("openExtraPack"))
        optItems.Push("Open Extra Pack")
    if ((isInjectWP || isInject13P) && botConfig.get("spendHourGlass")) {
        hgTxt := "Spend Hourglasses"
        if (isInject13P && botConfig.get("hourglassTenPackOpening"))
            hgTxt .= " (10-pack)"
        hgLimit := botConfig.get("spendHourglassPackCount") + 0
        if (hgLimit > 0)
            hgTxt .= " (limit: " . hgLimit . ")"
        optItems.Push(hgTxt)
    }
    if ((isInjectWP || isInject13P) && botConfig.get("claimSpecialPack"))
        optItems.Push("Claim Special Pack")
    if ((isInjectWP || isInject13P) && botConfig.get("claimDailyMission"))
        optItems.Push("Daily 4 Hourglasses")
    if ((isInjectWP || isInject13P) && botConfig.get("claimSpecialMissions"))
        optItems.Push("Special Missions")
    if ((isInjectWP || isInject13P) && botConfig.get("wonderpickForEventMissions"))
        optItems.Push("Event Wonder Pick")
    if ((isInjectWP || isInject13P || isShopPacks) && botConfig.get("receiveGift"))
        optItems.Push("Receive Gift")
    if ((isInjectWP || isInject13P) && botConfig.get("ocrShinedust"))
        optItems.Push("Track Shinedust")
    if ((isInjectWP || isInject13P || isCreateBots) && botConfig.get("showcaseEnabled"))
        optItems.Push("Showcase Likes")
    for _, lbl in optItems
        optChips.Push({text: lbl, bg: 0x242933, border: 0x3D495E, fg: 0xD8E2F0})

    cdChips := []
    if (isInjectWP) {
        if ((botConfig.get("minStars") + 0) > 0)
            cdChips.Push({text: "Min GP 2★: " . botConfig.get("minStars"), bg: 0x302420, border: 0x6E4234, fg: 0xF5CFC2})
        if (botConfig.get("InvalidCheck"))
            cdChips.Push({text: "Ignore Invalid", bg: 0x302420, border: 0x6E4234, fg: 0xF5CFC2})
        cdSingleDefs := [["FullArtCheck", "Full Art"], ["TrainerCheck", "Trainer"], ["RainbowCheck", "Rainbow"]
            , ["PseudoGodPack", "Double 2★"], ["WishlistCheck", "Wishlist 2★"], ["CrownCheck", "Crown"]
            , ["ShinyCheck", "Shiny"], ["ImmersiveCheck", "Immersive"]]
        for _, def in cdSingleDefs {
            if (botConfig.get(def[1]))
                cdChips.Push({text: def[2], bg: 0x2A2322, border: 0x523B38, fg: 0xE6D2CE})
        }
    }

    s4tChips := []
    if (usesS4T) {
        s4tDefs := [["s4t3Dmnd", "◆◆◆", 0x202A33, 0x3B5973, 0xB8DCFA]
            , ["s4t4Dmnd", "◆◆◆◆", 0x202A33, 0x3B5973, 0xB8DCFA]
            , ["s4t1Star", "★", 0x2E281C, 0x6B582C, 0xF2D68A]
            , ["s4tFullArt", "★★ Full Art", 0x2E281C, 0x6B582C, 0xF2D68A]
            , ["s4tTrainer", "★★ Trainer", 0x2E281C, 0x6B582C, 0xF2D68A]
            , ["s4tRainbow", "★★ Rainbow", 0x2E281C, 0x6B582C, 0xF2D68A]
            , ["s4tShiny1Star", "★ Shiny", 0x2B2233, 0x5E437A, 0xDFB8FF]
            , ["s4tShiny2Star", "★★ Shiny", 0x2B2233, 0x5E437A, 0xDFB8FF]
            , ["s4tImmersive", "Immersive", 0x30231D, 0x734935, 0xF7C2A3]
            , ["s4tCrown", "♚ Crown Rare", 0x30231D, 0x734935, 0xF7C2A3]
            , ["s4tRGB", "RGB", 0x1E2C29, 0x36665C, 0x9DE0D0]
            , ["s4tWishlist", "Wishlist", 0x1E2C29, 0x36665C, 0x9DE0D0]]
        for _, def in s4tDefs {
            if (botConfig.get(def[1]))
                s4tChips.Push({text: def[2], bg: def[3], border: def[4], fg: def[5]})
        }
        if (isInjectWP && botConfig.get("s4tWP"))
            s4tChips.Push({text: "WP ≥ " . botConfig.get("s4tWPMinCards"), bg: 0x1E2C29, border: 0x36665C, fg: 0x9DE0D0})
    }

    showXmlWarn := (usesS4T && botConfig.get("s4tSendAccountXml")) || (isInjectWP && DiscordShouldSendAccountXml())

    winW := 476
    x0 := 18
    innerW := 440
    valX := 112
    valW := 346

    Gui, StartConfirm:Destroy
    Gui, StartConfirm:New, +AlwaysOnTop +ToolWindow -MaximizeBox -MinimizeBox +Owner1 +LastFound, Confirm Bot Settings
    Gui, StartConfirm:Color, 0B0C0E, 15171B
    Gui, StartConfirm:Font, s9 Norm cWhite, Segoe UI

    y := 14
    Ui_AddSectionHeader("StartConfirm", x0, y, innerW, "RUN OVERVIEW", "4ADE80")
    y += 18

    StartConfirm_AddRow(x0, valX, valW, y, "Mode", method, "White", true)
    if (actionText != "")
        StartConfirm_AddRow(x0, valX, valW, y, "Action", actionText, "B8BFC9")
    StartConfirm_AddRow(x0, valX, valW, y, "Instances", instText)
    if (isCreateBots || isRename) {
        acctName := botConfig.get("AccountName")
        acctText := (acctName != "" && acctName != "ERROR") ? ("Prefix """ . acctName . """ (+ random 1-500)") : "Random (usernames.txt)"
        StartConfirm_AddRow(x0, valX, valW, y, "Account Name", acctText)
    }
    if (sortText != "")
        StartConfirm_AddRow(x0, valX, valW, y, "Sort Order", sortText)
    if (isInjectWP && (botConfig.get("injectWonderpickMinPacks") + 0) > 0)
        StartConfirm_AddRow(x0, valX, valW, y, "Min Packs", botConfig.get("injectWonderpickMinPacks"))
    if (isInjectWP) {
        groupText := botConfig.get("groupRerollEnabled") ? ("Enabled" . (botConfig.get("autoUseGPTest") ? " + Auto GP Test" : "")) : "Solo"
        StartConfirm_AddRow(x0, valX, valW, y, "Group Mode", groupText)
    }
    if (InStr(method, "Inject") && botConfig.get("forceInjectAccounts"))
        StartConfirm_AddRow(x0, valX, valW, y, "Force Inject", "Enabled (once per account)", "E5C07B", true)
    y += 5

    if (packChips.Length() > 0)
        StartConfirm_AddChipSection(x0, innerW, y, packHeader . " (" . packChips.Length() . ")", "FFD700", packChips)

    if (optChips.Length() > 0)
        StartConfirm_AddChipSection(x0, innerW, y, "ACTIVE OPTIONS", "7AA2F7", optChips)

    if (cdChips.Length() > 0)
        StartConfirm_AddChipSection(x0, innerW, y, "CARD DETECTION", "FF5522", cdChips)

    if (usesS4T) {
        if (s4tChips.Length() > 0) {
            StartConfirm_AddChipSection(x0, innerW, y, "SAVE FOR TRADE", "5C85FF", s4tChips)
        } else {
            y += 10
            Ui_AddSectionHeader("StartConfirm", x0, y, innerW, "SAVE FOR TRADE", "5C85FF")
            y += 18
            Gui, StartConfirm:Font, s9 Norm c9AA0A6, Segoe UI
            Gui, StartConfirm:Add, Text, x%x0% y%y% w%innerW% +0x80 BackgroundTrans, Enabled (no specific rarities selected)
            y += 22
        }
    }

    if (showXmlWarn) {
        Gui, StartConfirm:Add, Progress, x%x0% y%y% w%innerW% h1 Background22262E c22262E, 100
        y += 10
        Gui, StartConfirm:Font, s9 Bold cE5C07B, Segoe UI
        Gui, StartConfirm:Add, Text, x%x0% y%y% w%innerW% +0x80 BackgroundTrans, ⚠ Account XML files will be sent to Discord webhooks.
        y += 24
    }

    Gui, StartConfirm:Add, Progress, x%x0% y%y% w%innerW% h1 Background22262E c22262E, 100
    y += 10
    Gui, StartConfirm:Font, s9 Bold cWhite, Segoe UI
    Gui, StartConfirm:Add, Button, x256 y%y% w110 h30 Default gStartConfirmOK BackgroundTrans, Start Bot
    Gui, StartConfirm:Font, s9 Norm cWhite, Segoe UI
    Gui, StartConfirm:Add, Button, x374 y%y% w84 h30 gStartConfirmCancel BackgroundTrans, Cancel
    winH := y + 42

    WinGetPos, mwX, mwY, mwW, mwH, ahk_id %MainGuiName%
    dpiScale := A_ScreenDPI / 96.0
    physW := Round(winW * dpiScale)
    physH := Round(winH * dpiScale)
    dx := mwW ? (mwX + (mwW - physW) // 2) : 120
    dy := mwH ? (mwY + (mwH - physH) // 2) : 120
    SysGet, monCount, MonitorCount
    foundMon := false
    Loop, %monCount% {
        SysGet, wa, MonitorWorkArea, %A_Index%
        if (mwX >= waLeft && mwX < waRight && mwY >= waTop && mwY < waBottom) {
            foundMon := true
            break
        }
    }
    if (!foundMon)
        SysGet, wa, MonitorWorkArea
    if (dx + physW > waRight)
        dx := waRight - physW
    if (dx < waLeft)
        dx := waLeft
    if (dy + physH > waBottom)
        dy := waBottom - physH
    if (dy < waTop)
        dy := waTop

    Gui, 1:+Disabled
    Ui_ApplyDarkTheme("StartConfirm")
    Gui, StartConfirm:Show, x%dx% y%dy% w%winW% h%winH%
    confirmHwnd := WinExist()
    WinWaitClose, ahk_id %confirmHwnd%
    Gui, 1:-Disabled
    Gui, 1:Default
    return g_startConfirmResult
}

StartConfirm_AddChipSection(x0, innerW, ByRef y, title, titleColor, chips) {
    y += 10
    Ui_AddSectionHeader("StartConfirm", x0, y, innerW, title, titleColor)
    y += 19
    h := Ui_AddChipCloud("StartConfirm", x0, y, innerW, chips)
    y += h + 9
}

StartConfirm_AddRow(x0, valX, valW, ByRef y, label, value, valColor := "D8DEE9", valBold := false) {
    weight := valBold ? "Bold" : "Norm"
    h := Ui_MeasureWrappedTextHeight(value, valW, 9, valBold)
    if (h < 18)
        h := 18
    Gui, StartConfirm:Font, s9 Norm c9AA0A6, Segoe UI
    Gui, StartConfirm:Add, Text, x%x0% y%y% w90 BackgroundTrans, %label%
    Gui, StartConfirm:Font, s9 %weight% c%valColor%, Segoe UI
    Gui, StartConfirm:Add, Text, x%valX% y%y% w%valW% h%h% +0x80 BackgroundTrans, %value%
    y += h + 3
}

StartConfirmOK:
    g_startConfirmResult := true
    Gui, 1:-Disabled
    Gui, StartConfirm:Destroy
return

StartConfirmCancel:
StartConfirmGuiClose:
StartConfirmGuiEscape:
    g_startConfirmResult := false
    Gui, 1:-Disabled
    Gui, StartConfirm:Destroy
return

; =================== Logic - Balance XMLs Button Action ===================
BalanceXMLs:
    LogUserAction("Balance XMLs")
    Gui, Submit, NoHide
    if (!SaveAllSettings())
        return

    Progress, M B1 FS10 ZH0 FM10 WM700 W480, Scanning account JSON for corruption..., XML Balance, XML Balance
    AccountMetadata_RepairAccountsFromSnapshot()
    Progress, Off

    if(botConfig.get("Instances")>0) {
        helperPath := AccountMetadata_HelperPath()
        if (FileExist(helperPath)) {
            root := A_ScriptDir
            command := """" . helperPath . """ --root """ . root . """ balance-xmls"
            command .= " --instances """ . botConfig.get("Instances") . """"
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
            if (botConfig.get("claimSpecialPack"))
                command .= " --claim-special-pack"
            if (botConfig.get("spendHourGlass"))
                command .= " --spend-hourglass"
            if (botConfig.get("forceInjectAccounts") && InStr(botConfig.get("deleteMethod"), "Inject"))
                command .= " --force-inject"
            balanceOk := BalanceXMLs_RunWithProgress(command)
            resultPath := A_ScriptDir . "\Accounts\Saved\balance_result.txt"
            counter := 0
            if (FileExist(resultPath)) {
                FileRead, counter, %resultPath%
                counter := Trim(counter)
            }
            Tooltip
            errorPath := A_ScriptDir . "\Accounts\Saved\carddb_error.txt"
            if (!balanceOk || FileExist(errorPath)) {
                errorText := ""
                if (FileExist(errorPath))
                    FileRead, errorText, %errorPath%
                MsgBox, 0x40000, XML Balance, % "carddb balance-xmls failed.`n`n" . errorText
            } else {
                MsgBox, 0x40000, XML Balance, % XMLBalanceResultMessage(botConfig.get("Instances"), counter)
            }
            return
        }

        AccountMetadata_MergeAllTemp()
        AccountMetadata_Ensure()

        saveDir := A_ScriptDir "\Accounts\Saved\"
        if !FileExist(saveDir)
            FileCreateDir, %saveDir%

        tmpRoot := A_ScriptDir "\Accounts\Saved\tmp"
        if !FileExist(tmpRoot)
            FileCreateDir, %tmpRoot%

        FormatTime, balanceRunId,, yyyyMMddHHmmss
        tmpDir := tmpRoot . "\balance_" . balanceRunId . "_" . A_TickCount
        FileCreateDir, %tmpDir%

        Tooltip, Moving Files and Folders to tmp
        Loop, Files, %saveDir%*, D
        {
            if (A_LoopFilePath == tmpRoot)
                continue
            dest := tmpDir . "\" . A_LoopFileName

            FileMoveDir, %A_LoopFilePath%, %dest%, 1
        }
        Loop, Files, %saveDir%\*, F
        {
            if (A_LoopFileName = "metadata.json")
                continue
            dest := tmpDir . "\" . A_LoopFileName
            FileMove, %A_LoopFilePath%, %dest%, 1
        }
        Loop , % botConfig.get("Instances")
        {
            instanceDir := saveDir . "\" . A_Index
            if !FileExist(instanceDir)
                FileCreateDir, %instanceDir%
            listfile := instanceDir . "\list.txt"
            if FileExist(listfile)
                FileDelete, %listfile%
        }

        ToolTip, Checking for Duplicate names
        fileList := ""
        seenFiles := {}
        packCountMap := AccountMetadata_GetPackCountMap()
        Loop, Files, %tmpDir%\*.xml, R
        {
            fileName := A_LoopFileName
            fileTime := A_LoopFileTimeModified
            fileTime := A_LoopFileTimeCreated
            filePath := A_LoopFileFullPath

            if seenFiles.HasKey(fileName)
            {
                prevTime := seenFiles[fileName].Time
                prevPath := seenFiles[fileName].Path

                if (fileTime > prevTime)
                {
                    FileDelete, %prevPath%
                    seenFiles[fileName] := {Time: fileTime, Path: filePath}
                }
                else
                {
                    FileDelete, %filePath%
                }
                continue
            }

            ; Uncomment below version to sort by file last modified dates
            ; seenFiles[fileName] := {Time: fileTime, Path: filePath}
            ; fileList .= fileTime "`t" filePath "`n"

            ; Sort by metadata pack count instead of filename pack count.
            packCount := ""
            if (IsObject(packCountMap) && packCountMap.HasKey(fileName))
                packCount := packCountMap[fileName]
            if (packCount = "") {
                RegExMatch(fileName, "(\d+)P_", packMatch)
                packCount := packMatch1 ? packMatch1 : 0
            }

            seenFiles[fileName] := {Time: fileTime, Path: filePath}
            fileList .= packCount "`t" filePath "`n"
        }

        ToolTip, Sorting by pack count
        Sort, fileList, R

        ToolTip, Distributing XMLs between folders...please wait
        instance := 1
        metadataMoves := []
        Loop, Parse, fileList, `n
        {
            if (A_LoopField = "")
                continue

            StringSplit, parts, A_LoopField, %A_Tab%
            tmpFile := parts2
            toDir := saveDir . "\" . instance
            movedDeviceAccount := AccountMetadata_GetDeviceAccountFromFile(tmpFile)

            FileMove, %tmpFile%, %toDir%, 1
            SplitPath, tmpFile, movedFileName
            moveData := {"fileName": movedFileName, "instance": instance}
            if (movedDeviceAccount != "")
                moveData["deviceAccount"] := movedDeviceAccount
            metadataMoves.Push(moveData)

            instance++
            if (instance > botConfig.get("Instances"))
                instance := 1
        }

        ToolTip, Updating metadata indexes...please wait
        AccountMetadata_BulkMoveToInstances(metadataMoves)

        ToolTip, Restoring preserved files
        RestorePreservedSavedReadmes(tmpDir, saveDir)

        counter := 0
        ToolTip, Counting XMLs older than 24 hours...
        Loop, % botConfig.get("Instances")
        {
            instanceDir := saveDir . A_Index
            Loop, Files, %instanceDir%\*.xml
            {
                FileGetTime, fileModifiedTime, %A_LoopFileFullPath%, M
                if (fileModifiedTime = "")
                    continue
                fileModifiedTimeDiff := A_Now
                EnvSub, fileModifiedTimeDiff, %fileModifiedTime%, Hours
                if (fileModifiedTimeDiff >= 24)
                    counter++
            }
        }

        Tooltip
        MsgBox, 0x40000, XML Balance, % XMLBalanceResultMessage(botConfig.get("Instances"), counter)
    }
return

RestorePreservedSavedReadmes(tmpDir, saveDir) {
    Loop, Files, %tmpDir%\*, FR
    {
        if (A_LoopFileName != "readme.md")
            continue

        relativePath := SubStr(A_LoopFileFullPath, StrLen(tmpDir) + 2)
        if (!RegExMatch(relativePath, "i)^(\d+)\\readme\.md$", readmeMatch))
            continue

        restorePath := saveDir . readmeMatch1 . "\readme.md"
        SplitPath, restorePath,, restoreDir
        if !FileExist(restoreDir)
            FileCreateDir, %restoreDir%
        FileMove, %A_LoopFileFullPath%, %restorePath%, 1
    }
}

XMLBalanceResultMessage(instances, eligibleCount) {
    instances += 0
    eligibleCount += 0
    averagePerInstance := instances > 0 ? Round(eligibleCount / instances, 0) : 0
    return "Done balancing XMLs between " instances " instances.`nEligible for injection now: " eligibleCount "`nAverage per instance: " averagePerInstance
}

BalanceXMLs_RunWithProgress(command) {
    prof := Prof_Scope(A_ThisFunc)
    resultPath := A_ScriptDir . "\Accounts\Saved\balance_result.txt"
    errorPath := A_ScriptDir . "\Accounts\Saved\carddb_error.txt"
    progressPath := A_ScriptDir . "\Accounts\Saved\balance_progress.txt"
    logPath := A_ScriptDir . "\Accounts\Saved\carddb_balance.log"
    FileDelete, %resultPath%
    FileDelete, %errorPath%
    FileDelete, %progressPath%
    FormatTime, balanceStartTime,, yyyy-MM-dd HH:mm:ss
    FileAppend, [%balanceStartTime%] AHK BalanceXMLs starting command: %command%`n, %logPath%

    Progress, M B1 FS10 ZH0 FM10 WM700 W480, Starting XML balance..., XML Balance, XML Balance
    Run, %command%,, Hide, helperPid
    if (ErrorLevel) {
        FormatTime, balanceErrorTime,, yyyy-MM-dd HH:mm:ss
        errorText := "AHK failed to launch carddb balance-xmls. ErrorLevel=" . ErrorLevel . "`nCommand=" . command . "`n"
        FileAppend, %errorText%, %errorPath%
        FileAppend, [%balanceErrorTime%] %errorText%, %logPath%
        Progress, Off
        return false
    }
    FormatTime, balanceLaunchTime,, yyyy-MM-dd HH:mm:ss
    FileAppend, [%balanceLaunchTime%] AHK launched carddb pid=%helperPid%`n, %logPath%

    lastPercent := 0
    lastMessage := "Starting XML balance..."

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
                Progress, %lastPercent%, %lastMessage%, XML Balance, XML Balance
            }
        } else {
            if (lastPercent < 5)
                Progress, 5, Preparing XML balance..., XML Balance, XML Balance
        }

        Process, Exist, %helperPid%
        if (!ErrorLevel)
            break
        Sleep, 250
    }

    Progress, 100, XML balance complete, XML Balance, XML Balance
    Sleep, 300
    Progress, Off

    Process, WaitClose, %helperPid%, 1
    FormatTime, balanceEndTime,, yyyy-MM-dd HH:mm:ss
    FileAppend, [%balanceEndTime%] AHK observed carddb pid=%helperPid% closed. Last progress=%lastPercent% %lastMessage%`n, %logPath%
    if (FileExist(errorPath))
        return false
    if (!FileExist(resultPath)) {
        errorText := "carddb balance-xmls ended without writing balance_result.txt.`nLast progress: " . lastPercent . " " . lastMessage . "`nCommand=" . command . "`n"
        FileAppend, %errorText%, %errorPath%
        FileAppend, [%balanceEndTime%] %errorText%, %logPath%
        return false
    }
    return true
}

; =================== Logic - Launch All Mumu Button Action ===================
LaunchAllMumu:
    LogUserAction("Launch all MuMu")
    Gui, Submit, NoHide
    if (!SaveAllSettings())
        return

    if(StrLen(A_ScriptDir) > 200 || InStr(A_ScriptDir, " ")) {
        MsgBox, 0x40000,, ERROR: bot folder path is too long or contains blank spaces. Move to a shorter path without spaces such as C:\PTCGPB
        return
    }

    launchAllFile := A_ScriptDir . "\Scripts\Include\LaunchAllMumu.ahk"
    if(FileExist(launchAllFile)) {
        Run, "%A_AhkPath%" "%launchAllFile%"

        totalInstances := botConfig.get("Instances") + (botConfig.get("runMain") ? botConfig.get("Mains") : 0)
        estimatedLaunchTime := (botConfig.get("instanceLaunchDelay") * totalInstances * 1000) + 500

        Sleep, %estimatedLaunchTime%

        Gosub, ArrangeWindows
    }
return

; =================== Logic - Arrange Button Action ===================
ArrangeWindows:
    LogUserAction("Arrange windows")
    Gui, Submit, NoHide

    if (!SaveAllSettings())
        return

    scaleParam := 283
    windowsPositioned := 0
    titleHeight := 40 + MuMuBias()

    if(botConfig.get("SelectedMonitorIndex") = "")
        botConfig.set("SelectedMonitorIndex", "1:", "ToolsAndSystem")

    if (botConfig.get("runMain") && botConfig.get("Mains") > 0) {
        Loop % botConfig.get("Mains") {
            mainInstanceName := "Main" . (A_Index > 1 ? A_Index : "")  . " ahk_class Qt5156QWindowIcon"
            SetTitleMatchMode, 3
            if (WinExist(mainInstanceName)) {
                WinActivate, %mainInstanceName%
                WinGetPos, curX, curY, curW, curH, %mainInstanceName%

                SelectedMonitorIndex := RegExReplace(botConfig.get("SelectedMonitorIndex"), ":.*$")
                SysGet, Monitor, Monitor, %SelectedMonitorIndex%

                instanceIndex := A_Index
                borderWidth := 4 - 1
                rowHeight := titleHeight + 492
                currentRow := Floor((instanceIndex - 1) / botConfig.get("Columns"))
                y := MonitorTop + (currentRow * rowHeight) + (currentRow * botConfig.get("rowGap"))
                x := MonitorLeft + botConfig.get("StartOffset") + (Mod((instanceIndex - 1), botConfig.get("Columns")) * (scaleParam - borderWidth * 2))

                MoveMuMuWindow(mainInstanceName, x, y, scaleParam, rowHeight)
                WinSet, Redraw, , %mainInstanceName%

                windowsPositioned++
                sleep, 100
            }
        }
    }

    if (botConfig.get("Instances") > 0) {
        Loop % botConfig.get("Instances") {
            SetTitleMatchMode, 3
            windowTitle := A_Index . " ahk_class Qt5156QWindowIcon"

            if (WinExist(windowTitle)) {
                WinActivate, %windowTitle%
                WinGetPos, curX, curY, curW, curH, %windowTitle%

                SelectedMonitorIndex := RegExReplace(botConfig.get("SelectedMonitorIndex"), ":.*$")
                SysGet, Monitor, Monitor, %SelectedMonitorIndex%

                instanceIndex := A_Index
                if (botConfig.get("runMain"))
                    instanceIndex := (botConfig.get("Mains") - 1) + A_Index + 1

                borderWidth := 4 - 1
                rowHeight := titleHeight + 492
                currentRow := Floor((instanceIndex - 1) / botConfig.get("Columns"))
                y := MonitorTop + (currentRow * rowHeight) + (currentRow * botConfig.get("rowGap"))
                x := MonitorLeft + botConfig.get("StartOffset") + (Mod((instanceIndex - 1), botConfig.get("Columns")) * (scaleParam - borderWidth * 2))
                if(x < 0)
                    x := 0

                MoveMuMuWindow(windowTitle, x, y, scaleParam, rowHeight)
                WinSet, Redraw, , %windowTitle%

                windowsPositioned++
                sleep, 100
            }
        }
    }

    if (botConfig.get("debugMode") && windowsPositioned == 0)
        MsgBox, 0x40000,, No windows found to arrange

return

DiscordLink:
    Run, https://discord.com/invite/C9Nyf7P4sT
Return

OpenToolTip:
    docsPath := A_ScriptDir . "\docs\index.html"
    if (FileExist(docsPath))
        Run, %docsPath%
    else
        Run, https://mixman208.github.io/PTCGPB/
return

OpenDiscord:
    Run, https://discord.gg/C9Nyf7P4sT
return

PTCGPB_ResetCockpitLaunchMarker() {
    markerPath := A_ScriptDir . "\Scripts\Include\Cockpit\CockpitLaunch.ini"
    if (FileExist(markerPath))
        FileDelete, %markerPath%
}

PTCGPB_SetCockpitLaunchMarker(active := 0) {
    markerPath := A_ScriptDir . "\Scripts\Include\Cockpit\CockpitLaunch.ini"
    IniWrite, % (active ? 1 : 0), %markerPath%, Runtime, BotStarted
}

PTCGPB_RebuildTrayMenu() {
    global g_botStarted
    Menu, Tray, DeleteAll
    Menu, Tray, NoStandard
    if (g_botStarted) {
        Menu, Tray, Add, Open Cockpit, OpenCockpit
        Menu, Tray, Add
    }
    Menu, Tray, Standard
}

OpenCockpit:
    global g_botStarted
    LogUserAction("Open Cockpit")
    if (!g_botStarted) {
        MsgBox, 48,, Start the bot first, then open Cockpit from tray.
        return
    }
    cockpitFile := A_ScriptDir . "\Scripts\Include\Cockpit\Cockpit.ahk"
    if (FileExist(cockpitFile)) {
        Run, "%A_AhkPath%" "%cockpitFile%"
    } else {
        MsgBox, 48,, Cockpit.ahk not found at:`n%cockpitFile%
    }
return

OpenCardDatabase:
    LogUserAction("Open card database")
    cardDbVbs := A_ScriptDir . "\Accounts\Cards\start_card_dashboard.vbs"
    cardDbHtml := A_ScriptDir . "\Accounts\Cards\card_database.html"

    if (FileExist(cardDbVbs)) {
        Run, wscript.exe //nologo "%cardDbVbs%", , Hide
    } else if (FileExist(cardDbHtml)) {
        Run, %cardDbHtml%
    } else {
        MsgBox, 48, Card Database, Could not find Card Database launcher.`nChecked:`n%cardDbVbs%
    }
return

RunXMLDuplicateTool:
    LogUserAction("Open XML duplicate finder")
    Tool := A_ScriptDir . "\Accounts\xml_duplicate_finder.ahk"
    RunWait, "%A_AhkPath%" "%Tool%"
Return

RunXMLManagerTool:
    LogUserAction("Open XML manager")
    Tool := A_ScriptDir . "\Accounts\xmlManager.ahk"
    RunWait, "%A_AhkPath%" "%Tool%"
Return

InjectReqDlgOK:
    Gui, InjectReqDlg:Submit, NoHide
    botConfig.set("claimDailyMission", ui_irDaily, "ToolsAndSystem")
    botConfig.set("claimSpecialMissions", ui_irClaim, "ToolsAndSystem")
    botConfig.set("receiveGift", ui_irGift, "ToolsAndSystem")
    botConfig.set("wonderpickForEventMissions", ui_irWP, "ToolsAndSystem")
    botConfig.set("ocrShinedust", ui_irShinedust, "SaveForTrade")
    botConfig.set("saveAccountFriendInfo", ui_irSaveFC, "ToolsAndSystem")
    botConfig.set("claimSpecialPack", ui_irSpecialPack, "ToolsAndSystem")
    botConfig.saveConfigToSettings("ALL")
    g_irDialogResult := "ok"
    Gui, InjectReqDlg:Destroy
return

InjectReqDlgCancel:
InjectReqDlgGuiClose:
InjectReqDlgGuiEscape:
    g_irDialogResult := "cancel"
    Gui, InjectReqDlg:Destroy
return

GuiClose:
    LogUserAction("Close PTCGPB")
    if (g_mainGuiBuilt) {
        Gui, Submit, NoHide
        if (!SaveAllSettings())
            return
    }

    KillAllScripts()

    ExitApp
return

CheckForUpdates:
    LogUserAction("Check for updates")
    CheckForUpdate(true)
return

ShowVersionManager:
    LogUserAction("Open version manager")
    ShowVersionManager()
return

RunInstanceManager:
    LogUserAction("Open instance manager")
    instanceManagerFile := A_ScriptDir . "\Scripts\Include\UpdateInstance.ahk"
    if (FileExist(instanceManagerFile))
        Run, "%A_AhkPath%" "%instanceManagerFile%"
    else
        MsgBox, 48, Instance Manager, Could not find %instanceManagerFile%
return

UpdateManagerRefresh:
    Gui, UpdateManager:Submit, NoHide
    botConfig.set("updateChannel", ui_UpdateChannel, "ToolsAndSystem")
    botConfig.set("automaticUpdateChecks", ui_AutomaticUpdateChecks, "ToolsAndSystem")
    botConfig.saveConfigToSettings("ToolsAndSystem")
    PopulateVersionManager(ui_UpdateChannel)
return

UpdateManagerInstall:
    Gui, UpdateManager:Default
    selectedRow := LV_GetNext(0, "Focused")
    if (!selectedRow)
        selectedRow := LV_GetNext()
    if (!selectedRow) {
        MsgBox, 48, Version Manager, Select a release first.
        return
    }
    selectedRelease := g_UpdateReleases[selectedRow]
    InstallSelectedRelease(selectedRelease)
return

UpdateReleaseList:
    if (A_GuiEvent = "DoubleClick") {
        Gosub, UpdateManagerInstall
        return
    }
    if (A_GuiEvent != "Normal" && A_GuiEvent != "I" && A_GuiEvent != "K")
        return
    Gui, UpdateManager:Default
    notesRow := LV_GetNext(0, "F")
    if (notesRow && IsObject(g_UpdateReleases[notesRow]))
        GuiControl, UpdateManager:, ui_UpdateReleaseNotes, % g_UpdateReleases[notesRow].notes
return

UpdateManagerGuiClose:
UpdateManagerGuiEscape:
    Gui, UpdateManager:Destroy
return

; =================== Logic - Hover help tooltips ===================
; Generic hover-help system: register a help text per control (by its associated
; v-variable name, or by its text for controls without one) and show it as a
; ToolTip when the mouse rests on the control. Texts can be overridden per
; language by adding "Help_<key>" entries to Data\dictionary_<lang>.dat; the
; English fallback passed to HelpTT_Add is used otherwise.

HelpTT_Init() {
    global g_HelpTT := {}
    global g_HelpTT_Last := ""
    global g_HelpTT_Visible := 0
    global dict

    ; --- Main window: Friend ID / Instance Settings
    HelpTT_Add("ui_FriendID", "FriendID", "Your main account's Friend ID (16 digits, no dashes or spaces).`nReroll instances use it to send friend requests to your main for God Pack testing.")
    HelpTT_Add("ui_Instances", "Instances", "Number of MuMu instances the bot runs in parallel (Main excluded).`nIn the MuMu Multi-Instance Manager, name the instances exactly '1', '2', '3', ...:`nthe bot finds each window by its exact title.")
    HelpTT_Add("ui_Columns", "Columns", "Number of columns used when arranging instance windows on screen.")
    HelpTT_Add("ui_instanceStartDelay", "InstanceStartDelay", "Seconds to wait between starting one instance script and the next.`nIncrease this if instances overload your PC when starting together.")
    HelpTT_Add("ui_runMain", "runMain", "When enabled, the bot uses your Main account(s).`nThe Main's MuMu instance must be named exactly 'Main'.")
    HelpTT_Add("ui_Mains", "Mains", "Number of Main instances to run.`nName their MuMu instances exactly 'Main', 'Main2', 'Main3', ...")

    ; --- Main window: Bot Settings
    HelpTT_Add("ui_deleteMethod", "deleteMethod", "Bot mode:`n• Create Bots (13P): creates brand-new accounts, opens their packs and saves them as XML.`n• Inject 13P+: loads saved accounts, opens their available packs, then marks them as used.`n• Inject Wonderpick 96P+: loads accounts with at least 'Min Packs' packs, friends your Main(s) and opens packs for God Pack testing; unfriends at the end.`n• Inject Rewards: loads saved accounts only to run selected non-pack actions (missions, gifts, special pack, wonderpick, shinedust, friend info); accounts stay available for the other modes.`n• Rename Account: loads saved accounts, opens the profile and renames them using AccountName / usernames list; accounts stay available for the other modes.`n• Claim Shop Packs: loads saved accounts to claim the packs chosen under 'Select Pack' from the shop.`n• Battle Tutorial: loads saved accounts missing the BT flag, completes the Battle Tutorial, and marks them done; accounts stay available for the other modes.")
    HelpTT_Add("ui_forceInjectAccounts", "forceInjectAccounts", "Overrides all normal injection conditions for each account once.`nAfter an account is injected, its FI metadata flag prevents another forced injection until you clear the force inject flags.")
    HelpTT_Add("ui_injectWonderpickMinPacks", "injectWonderpickMinPacks", "Minimum number of packs a saved account must have to be injected in Wonderpick mode (70-999, default 96).")
    HelpTT_Add("ui_packMethod", "packMethod", "When enabled, the bot opens packs one at a time, removing and re-adding friends between each pack.")
    HelpTT_Add("ui_openExtraPack", "openExtraPack", "When enabled, the bot opens one extra pack after the two free ones.")
    HelpTT_Add("ui_spendHourGlass", "spendHourGlass", "When enabled, the bot spends the account's hourglasses to open additional packs.")
    HelpTT_Add("ui_hourglassTenPackOpening", "hourglassTenPackOpening", "When enabled, the bot uses the 10-pack opening mode while spending hourglasses.")
    HelpTT_Add("ui_spendHourglassPackCount", "spendHourglassPackCount", "Number of packs to open when spending hourglasses.`n0 = open as many as the hourglasses allow.")
    HelpTT_Add("ui_SortByDropdown", "SortBy", "Order in which saved accounts are queued for injection (based on account metadata):`n• Oldest/Newest First: by the date the account last pulled a pack.`n• Fewest/Most Packs First: by the account's pack count.`n• Oldest Last Login: accounts not logged into for the longest time first.")
    HelpTT_Add("ui_AccountName", "AccountName", "Name prefix used by Create Bots (13P) and Rename Account (adds a random 1-500 suffix; picks randomly from usernames.txt when empty).")

    ; --- Main window: Time Settings
    HelpTT_Add("ui_Delay", "Delay", "Global delay between bot actions, in milliseconds.`nHigher = slower but more reliable (suggested: 250ms).")
    HelpTT_Add("ui_clickDelayMin", "Click Delay Min", "Minimum time between consecutive ADB clicks, in milliseconds.")
    HelpTT_Add("ui_clickDelayMax", "Click Delay Max", "Maximum time between consecutive ADB clicks, in milliseconds.`nSet equal to the minimum for a fixed delay.")
    HelpTT_Add("ui_swipeSpeed", "swipeSpeed", "Duration of the card swipe gesture, in milliseconds.`n" . dict["RecommandSwipeSpeedNoModMenu"] . "`n" . dict["RecommandSwipeSpeedUseModMenu"])
    HelpTT_Add("ui_waitTime", "waitTime", "Seconds to wait after sending friend requests before continuing, giving time for them to be accepted.")

    ; --- Main window: section buttons & actions
    HelpTT_Add("ui_PackSelectionButton", "PackSelection", "Opens pack selection to choose which booster packs (expansions) the bot opens.")
    HelpTT_Add("ui_CardDetectionButton", "CardDetection", "Opens card detection settings to choose which pulls count as worth keeping in Inject Wonderpick mode.")
    HelpTT_Add("ui_S4TButton", "S4T", "Opens Save for Trade settings to get Discord notifications when an account pulls tradeable cards of the rarities you select.")
    HelpTT_Add("ui_ShareSettingsButton", "CollectionShare", "Opens daily collection share settings: once a day, an account that owns a card your Main is missing shares it with the Main automatically.`nInject Wonderpick 96P+ only.")
    HelpTT_Add("ui_shareGuide_Popup", "shareGuide", "How daily collection share works:`n• Step 0 - required: in game, remove every 1-4 diamond card from your favourites or the feature breaks.`n• First create the Main's collection with 'Import Collection' on the Main window.`n• Once a day the Main updates it and requests one missing card of the latest expansion (1-4 diamonds).`n• The first account that owns the card adds the Main as a friend and shares it at the end of its run.`n• One card per Main and one share per account each day.`n• Claim the card in game: until then it is not requested again.")
    HelpTT_Add("ui_GroupRerollButton", "GroupReroll", "Opens group reroll settings: shared ids.txt URLs and automatic God Pack testing.")
    HelpTT_Add("ui_DiscordSettingsButton", "DiscordSettings", "Opens Discord settings: webhooks, user IDs and heartbeat used for notifications.")
    HelpTT_Add("ui_ShopPackButton", "shopPackSelection", "Choose which shop booster pack(s) to buy in Claim Shop Packs mode.")
    HelpTT_Add("Clear force inject flags", "clearForceInject", "Clears the FI flag from all saved accounts so 'Force inject accounts' can force-inject them again.")
    HelpTT_Add("ui_StartBotButton", "btn_start", "Saves all settings and starts the instance scripts.")
    HelpTT_Add(dict["btn_balance"], "btn_balance", "Redistributes saved account XML files evenly across the instance folders,`nso every instance has accounts to work on.")
    HelpTT_Add(dict["btn_mumu"], "btn_mumu", "Starts all MuMu Player instances.")
    HelpTT_Add(dict["btn_arrange"], "btn_arrange", "Arranges MuMu instance windows on the selected monitor using the column count on the left.")
    HelpTT_Add("ui_OpenCardDbButton", "OpenCardDatabase", "Opens the local card database dashboard (collection overview of saved accounts).")

    ; --- Main window: icons (Picture controls are keyed by their image path)
    HelpTT_Add(A_ScriptDir . "\GUI\Images\discord-icon.png", "discordIcon", "Opens the PTCGPB Discord server.")
    HelpTT_Add(A_ScriptDir . "\GUI\Images\help-icon.png", "helpIcon", "Opens the bundled user guide in your browser.")
    HelpTT_Add("ui_ToolsPicture", "toolsIcon", "Opens Tools && System settings:`nBot Actions, Special Event Missions, Account Resets, Backups, Display, MuMu, Runtime and Tools.")

    ; --- Popup: InjectWP Card Detection
    HelpTT_Add("ui_minStars_Popup", "minStars", "Minimum number of 2-star cards a God Pack must contain to count as valid.")
    HelpTT_Add("ui_FullArtCheck_Popup", "FullArtCheck", "When enabled, saves the account and notifies on Discord when a pack contains a 2-star Full Art card.")
    HelpTT_Add("ui_TrainerCheck_Popup", "TrainerCheck", "When enabled, saves the account and notifies on Discord when a pack contains a 2-star Trainer card.")
    HelpTT_Add("ui_RainbowCheck_Popup", "RainbowCheck", "When enabled, saves the account and notifies on Discord when a pack contains a 2-star Rainbow card.")
    HelpTT_Add("ui_PseudoGodPack_Popup", "PseudoGodPack", "When enabled, saves the account and notifies on Discord when a pack contains two 2-star cards ('pseudo God Pack').")
    HelpTT_Add("ui_WishlistCheck_Popup", "WishlistCheck", "When enabled, saves the account and notifies on Discord when a pack contains a wishlisted 2-star card (Trainer, Full Art, or Rainbow) from your Card Database wishlist.")
    HelpTT_Add("ui_InvalidCheck_Popup", "InvalidCheck", "When enabled, suppresses Discord notifications for God Packs detected as invalid.`nThey are still logged and backed up.")

    ; --- Popup: Group Reroll
    HelpTT_Add("ui_groupRerollEnabled_Popup", "groupRerollEnabled", "When enabled, rerolls as part of a group: instances download the group's shared friend ID list (ids.txt)`nand your Main runs GP tests for the group's God Packs.")
    HelpTT_Add("ui_mainIdsURL_Popup", "mainIdsURL", "URL from which instances download ids.txt (the group's shared friend ID list).")
    HelpTT_Add("ui_vipIdsURL_Popup", "vipIdsURL", "URL from which the Main downloads vip_ids.txt.`nVIPs are accounts that found God Packs: the Main favorites them and never unfriends them during GP tests.")
    HelpTT_Add("ui_autoUseGPTest_Popup", "autoUseGPTest", "When enabled, automatically starts a GP test on the Main at a regular interval.")
    HelpTT_Add("ui_TestTime_Popup", "TestTime", "Seconds between automatic GP tests (default 3600 = 1 hour).")
    HelpTT_Add("ui_gpTestMode_Popup", "gpTestMode", "GP test mode:`n• Standard: normal GP test.`n• Unopened Pack: only if the account still has an unopened booster pack (see the warning shown when selecting it).")
    HelpTT_Add("ui_gpTestWaitTime_Popup", "gpTestWaitTime", "During a GP test, seconds the Main waits for instances to remove their friends`nbefore it removes non-VIP friends (default 150).")

    ; --- Popup: Save for Trade
    HelpTT_Add("ui_s4tEnabled_Popup", "s4tEnabled", "When enabled, saves the account and notifies on Discord when it pulls tradeable cards of the rarities selected below.")
    HelpTT_Add("ui_s4tWP_Popup", "s4tWP", "When enabled, only reports packs worth wonderpicking from your Main;`npacks with fewer than 'Min. Cards' tradeable cards are skipped.")
    HelpTT_Add("ui_s4tWPMinCards_Popup", "s4tWPMinCards", "Minimum tradeable cards a pack must contain to be reported when 'Wonder Pick' is enabled (1 or 2).")
    HelpTT_Add("ui_s4tKeepSyntheticScreenshots_Popup", "s4tKeepSyntheticScreenshots", "When enabled, keeps synthetic pack screenshots in the Screenshots folder after sending them to Discord`n(otherwise they are deleted right after sending).")
    HelpTT_Add("ui_s4tUseSyntheticScreenshots_Popup", "s4tUseSyntheticScreenshots", "When enabled, builds pack screenshots from card images instead of capturing the screen when possible (faster and more reliable).")
    HelpTT_Add("ui_ocrShinedust_Popup", "ocrShinedust", "When enabled, reads the account's shinedust balance and stores it in account metadata.")

    ; --- Popup: Discord Settings
    HelpTT_Add("ui_soloDiscordUserId_Popup", "discordUserId", "Your Discord user ID for solo reroll posts; the bot pings this ID when it posts a result.")
    HelpTT_Add("ui_soloDiscordWebhookURL_Popup", "discordWebhookURL", "Webhook URL of the Discord channel where solo reroll results are posted.")
    HelpTT_Add("ui_soloSendAccountXml_Popup", "sendAccountXml", "When enabled, attaches the account's XML file to solo reroll Discord posts.")
    HelpTT_Add("ui_groupDiscordUserId_Popup", "groupRerollDiscordUserId", "Your Discord user ID for group reroll posts.")
    HelpTT_Add("ui_groupDiscordWebhookURL_Popup", "groupRerollDiscordWebhookURL", "Webhook URL of your group's Discord channel for God Pack posts.")
    HelpTT_Add("ui_groupSendAccountXml_Popup", "groupRerollSendAccountXml", "When enabled, attaches the account's XML file to group reroll Discord posts.")
    HelpTT_Add("ui_s4tDiscordUserId_Popup", "s4tDiscordUserId", "Your Discord user ID for Save for Trade posts.")
    HelpTT_Add("ui_s4tDiscordWebhookURL_Popup", "s4tDiscordWebhookURL", "Webhook URL of the Discord channel where Save for Trade results are posted.")
    HelpTT_Add("ui_s4tSendAccountXml_Popup", "s4tSendAccountXml", "When enabled, attaches the account's XML file to Save for Trade Discord posts.")
    HelpTT_Add("ui_heartBeat_Popup", "heartBeat", "When enabled, posts a status report to Discord every 'HB Delay' minutes:`nwhich instances are online/offline, total packs opened and packs per minute.")
    HelpTT_Add("ui_heartBeatName_Popup", "heartBeatName", "Name shown at the top of heartbeat messages.")
    HelpTT_Add("ui_heartBeatWebhookURL_Popup", "heartBeatWebhookURL", "Webhook URL for your own (solo) heartbeat messages.")
    HelpTT_Add("ui_heartBeatOwnerWebHookURL_Popup", "heartBeatOwnerWebHookURL", "Webhook URL for the detailed heartbeat: adds per-instance pack counts and last-update times.`nAlso receives owner alerts (card recognition failures, instance restart warnings).")
    HelpTT_Add("ui_groupHeartBeatWebhookURL_Popup", "groupRerollHeartBeatWebhookURL", "Webhook URL for your group's shared heartbeat channel.")
    HelpTT_Add("ui_heartBeatDelay_Popup", "heartBeatDelay", "Minutes between heartbeat messages.")
    HelpTT_Add("ui_TestDiscordWebhooksButton", "testDiscordWebhooks", "Posts a test message to every webhook URL filled in above (no need to Apply first)`nand reports which ones work.")

    ; --- Popup: Tools & System
    HelpTT_Add("ui_showcaseEnabled_Popup", "showcaseEnabled", "When enabled, gives 5 showcase likes per day to players listed in showcase_ids.txt in the bot's folder`n(one Friend ID per line). The daily counter is shared across instances and resets at the server reset.")
    HelpTT_Add("ui_inDepthHistoryImport_Popup", "inDepthHistoryImport", "This will recover all entries and also check days that already have entries. It is a slightly more time consuming operation and will run independent of the History flag until disabled.")
    HelpTT_Add("ui_claimSpecialPack_Popup", "claimSpecialPack", "When enabled, accounts become eligible for the weekly special pack. The pack becomes available again every Saturday at 01:00 UTC.")
    HelpTT_Add("ui_claimDailyMission_Popup", "claimDailyMission", "When enabled, claims the daily mission reward of 4 hourglasses on each account.")
    HelpTT_Add("ui_receiveGift_Popup", "receiveGift", "When enabled, opens claimable gifts in the Gift Box once per account (until reset), restarting only if more batches remain.")
    HelpTT_Add("ui_slowMotion_Popup", "slowMotion", "When enabled, skips ModMenu speed buttons (1x/2x/3x). Use only if you run the game without speedModMenu.`nLeave off when the game is sped up with the ModMenu.")
    HelpTT_Add("ui_UseSoloIdsFile_Popup", "useSoloIdsFile", "When enabled, solo reroll instances add friends from ids.txt in the bot's folder`n(one 16-digit Friend ID per line) instead of only the Friend ID field.")
    HelpTT_Add("ui_saveAccountFriendInfo_Popup", "saveAccountFriendInfo", "When enabled, saves each account's in-game name and friend code into its metadata.")
    HelpTT_Add("ui_claimSpecialMissions_Popup", "claimSpecialMissions", "When enabled, claims special event mission rewards according to each active .sevt event's policy in Special Event Manager.")
    HelpTT_Add("ui_wonderpickForEventMissions_Popup", "wonderpickForEventMissions", "Global override: performs a Wonder Pick on every eligible account (once every 24h), even if no event mission needs one.`nFor smart per-event Wonder Picks only when incomplete WP missions exist, use 'Auto-do Wonder Pick' in Special Event Manager instead.")
    HelpTT_Add("ui_SelectedMonitorIndex_Popup", "SelectedMonitorIndex", "Monitor on which instance windows are arranged.")
    HelpTT_Add("ui_RowGap_Popup", "RowGap", "Vertical gap in pixels between rows of instance windows.")
    HelpTT_Add("ui_StartOffset_Popup", "StartOffset", "Horizontal offset in pixels applied to the start of every instance window (default 5).")
    HelpTT_Add("ui_folderPath_Popup", "folderPath", "MuMuPlayer installation folder. It is normally detected automatically from the current MuMuPlayer configuration.`nCommon location: C:\Program Files\Netease")
    HelpTT_Add("ui_clientLanguage_Popup", "clientLanguage", "Language your game client is set to. Selects the mission title locale and the RapidOCR model used for CJK account/friend names.")
    HelpTT_Add("ui_BotLanguage_Popup", "BotLanguage", "Language used for the bot's own UI labels and tooltips (restarts the GUI to apply).")
    HelpTT_Add("ui_instanceLaunchDelay_Popup", "instanceLaunchDelay", "Seconds to wait between launching one MuMu instance and the next.")
    HelpTT_Add("ui_stopBeforeDailyResetMin_Popup", "stopBeforeDailyResetMin", "Minutes before the daily reset (06:00 UTC) at which Main.ahk stops itself.`n0 or empty = disabled. Applies when Main is running; it checks continuously, no restart needed.")
    HelpTT_Add("ui_autoLaunchMonitor_Popup", "autoLaunchMonitor", "When enabled, opens the Monitor when the bot starts.`nThe Monitor watches all instances and restarts any that get stuck.")
    HelpTT_Add("ui_useFastScreenCapture_Popup", "useFastScreenCapture", "When enabled, image recognition reads only the needed part of the screen for optimized speed.")
    HelpTT_Add("ui_startCockpitWithBot_Popup", "startCockpitWithBot", "When enabled, opens the Cockpit when the bot starts.`nThe Cockpit is a live dashboard with the status and metrics of all running instances.")
    HelpTT_Add("ui_saveToGit_Popup", "saveToGit", "When enabled, commits the selected backup categories to git on the shared backup interval (configured in Backup settings).")
    HelpTT_Add("ui_saveToDisk_Popup", "saveToDisk", "When enabled, copies the selected backup categories to the disk backup folder on the shared backup interval (configured in Backup settings).")
    HelpTT_Add("ui_backupIntervalMinutes", "backupIntervalMinutes", "Shared interval in minutes for Backup to Git and Backup to Disk. Minimum 5 minutes.")
    HelpTT_Add("ui_diskBackupFolder", "diskBackupFolder", "Destination folder for on-disk backups. Relative paths (Accounts, SpecialEvents, etc.) are preserved under this folder.")
    HelpTT_Add("ui_logLevel_Popup", "logLevel", "Verbosity of the log files: error < warn < info < debug < trace.`nUse 'info' normally; 'debug'/'trace' only when investigating problems.")

    ; --- Popup: Tools & System buttons (no v-variable, keyed by their text)
    HelpTT_Add("Manage Special Events", "specialEventManager", "Opens the Special Event Manager to pick game events from the catalog,`nchoose when to claim them, and configure auto Wonder Pick and Thanks.")
    HelpTT_Add("Reset Claim Status", "resetClaimStatus", "Resets the special-mission claim history in account metadata,`nso the bot claims special missions again on every account.")
    HelpTT_Add("Reset Receive Gift Status", "resetReceiveGiftStatus", "Resets the Receive Gift history in account metadata,`nso the bot opens gifts again on every account.")
    HelpTT_Add("Clear Pull History", "clearPullHistory", "Opens reset options for pull history.`nYou can clear pulls and reset the history flag, or reset only the history flag while keeping existing pulls.`nOnly remove pulls when cards are missing in the card database; traded cards and shared cards are always kept.")
    HelpTT_Add("Backup settings...", "backupSettings", "Opens Backup Settings to configure the shared interval, disk folder, included categories, or run an immediate backup.")
    HelpTT_Add("XML Duplicate Remover", "xmlDuplicateRemover", "Scans Accounts\Saved for duplicate account XMLs and removes them`n(keeps the copy with more packs or the older one).")
    HelpTT_Add("XML Account Manager", "xmlAccountManager", "Analyze, batch-rename, and separate saved account XMLs using JSON metadata.`nRename templates use packCount, flags, friend code, and more.")
    HelpTT_Add("Version Manager", "versionManager", "Opens Version Manager to switch update channel (stable/beta), view release notes, and install a specific version.")
    HelpTT_Add("Instance Manager", "instanceManager", "Opens MuMu Instance Manager to view, create, update APK on, or manage your MuMu instances.")

    ; --- Popup: Backup Settings
    HelpTT_Add("Backup Now", "backupNow", "Runs an immediate backup to Git and/or Disk (whichever is enabled) using the selected categories.")
    HelpTT_Add("ui_backupAccountsXml", "backupAccountsXml", "Includes saved account XML files (Accounts\Saved\*.xml) in backups.")
    HelpTT_Add("ui_backupAccountsJson", "backupAccountsJson", "Includes per-account metadata and card JSON files (Accounts\Cards\accounts\*.json) in backups.")
    HelpTT_Add("ui_backupSettingsIni", "backupSettingsIni", "Includes Settings.ini (your bot configuration) in backups.")
    HelpTT_Add("ui_backupShowcaseIds", "backupShowcaseIds", "Includes showcase_ids.txt (targets for daily Showcase Likes) in backups.")
    HelpTT_Add("ui_backupManualVipIds", "backupManualVipIds", "Includes manual_vip_ids.txt (manual VIP friend IDs) in backups.")
    HelpTT_Add("ui_backupFriendsGPTested", "backupFriendsGPTested", "Includes FriendsGPTested_*.txt history files in backups.")
    HelpTT_Add("ui_backupSpecialEvents", "backupSpecialEvents", "Includes SpecialEvents .sevt files (Events and PastEvents) in backups.")

    ; --- Popup: Pull History Confirm
    HelpTT_Add("ui_PullHistClearBtn", "pullHistClearAll", "Deletes stored pulls (keeping traded and shared cards) and resets the History flag so accounts re-import pull history from scratch.")
    HelpTT_Add("Only clear history flag", "pullHistFlagOnly", "Resets only the History flag while keeping all existing pulls in the database, so accounts re-check recent history without losing stored cards.")

    ; --- Popup: Inject Rewards Options (reuses Tools && System tooltips)
    g_HelpTT["ui_irSaveFC"] := g_HelpTT["ui_saveAccountFriendInfo_Popup"]
    g_HelpTT["ui_irWP"] := g_HelpTT["ui_wonderpickForEventMissions_Popup"]
    g_HelpTT["ui_irDaily"] := g_HelpTT["ui_claimDailyMission_Popup"]
    g_HelpTT["ui_irClaim"] := g_HelpTT["ui_claimSpecialMissions_Popup"]
    g_HelpTT["ui_irGift"] := g_HelpTT["ui_receiveGift_Popup"]
    g_HelpTT["ui_irShinedust"] := g_HelpTT["ui_ocrShinedust_Popup"]
    g_HelpTT["ui_irSpecialPack"] := g_HelpTT["ui_claimSpecialPack_Popup"]

    ; --- Popup: Version Manager
    HelpTT_Add("ui_UpdateChannel", "updateChannel", "Release channel to check for updates: 'stable' for official releases, 'beta' for pre-release builds.")
    HelpTT_Add("ui_AutomaticUpdateChecks", "automaticUpdateChecks", "When enabled, automatically checks GitHub for new releases when PTCGPB starts.")

    ; --- Popup: Special Event Manager
    HelpTT_Add("se_ResetClaimsBtn", "seResetClaims", "Resets claim history ONLY for the selected saved event across all accounts (unlike the global Reset Claim Status button).")
    HelpTT_Add("se_DeleteBtn", "seDelete", "Deletes the selected .sevt event file from SpecialEvents\Events.")
    HelpTT_Add("se_UpdateBtn", "seUpdateCatalog", "Reads the latest event and mission catalog (titles, periods, rewards, missions) from a running MuMu instance.")
    HelpTT_Add("se_CatalogFilter", "seCatalogFilter", "Filter the game event catalog by event name or group ID.")
    HelpTT_Add("se_BattleCap", "seBattleCap", "Maximum auto-battle attempts per run for this event (All = no per-run cap).")
    HelpTT_Add("se_EventName", "seEventName", "Identifier and filename (.sevt) used to track this event in account metadata.")
    HelpTT_Add("se_ExpiryDate", "seExpiryDate", "UTC expiry date (DD/MM/YYYY). Leave empty for permanent events (no expiry).")
    HelpTT_Add("se_ExpiryTime", "seExpiryTime", "UTC expiry time (HH:MM:SS, normally 05:59:59 right before the 06:00 UTC daily reset).")
    HelpTT_Add("se_ClaimPolicy", "seClaimPolicy", "Controls when the bot opens the Missions tab to claim this event:`n• When all completable missions are ready: waits until every bot-completable mission finishes (automatically claims ready valuable rewards during the last 24 hours).`n• As soon as Pack, Hourglass or Shinedust is ready: claims as soon as any Pack, Hourglass, or Shinedust mission is claimable.`n• As soon as any reward is ready: claims whenever >= 1 mission is claimable.")
    HelpTT_Add("se_ResetBtn", "seResetAutoFill", "Restores the suggested name, expiry, policy, and automation flags (WP, Thanks, Battle, Wishlist, Deck accessories, Gift) from the game catalog.")
    HelpTT_Add("se_ClaimGiftBox", "seClaimGiftBox", "When enabled, automatically opens the Gift Box after claiming a gift-reward mission for this event (even if global Receive Gift is off).")
    HelpTT_Add("se_AutoWonderPick", "seAutoWonderPick", "Smart per-event Wonder Pick: automatically performs Wonder Picks (preferring 1-stamina slots while stamina allows) until this event's unfinished Wonder Pick missions finish.")
    HelpTT_Add("se_AutoSendThanks", "seAutoSendThanks", "Automatically sends the remaining number of Thanks via Community Showcases when this event has unfinished Thanks missions.")
    HelpTT_Add("se_AutoBattle", "seAutoBattle", "When enabled, accounts with Battle Tutorial completed (BT=1) automatically play Step-Up Battle #1 until this event's solo battle missions finish.")
    HelpTT_Add("se_AutoWishlist", "seAutoWishlist", "Automatically adds and removes a card on the profile wishlist once to complete profile wishlist event missions.")
    HelpTT_Add("se_AutoAccessories", "seAutoAccessories", "When enabled, accounts with Battle Tutorial completed (BT=1) apply deck sleeves or a playmat on Step-Up Battle #1 for accessory missions.")
    HelpTT_Add("se_SaveBtn", "seSaveEvent", "Saves this event configuration as a .sevt file in SpecialEvents\Events.")

    OnMessage(0x200, "HelpTT_OnMouseMove")
    OnMessage(0x201, "HelpTT_OnLButtonDown")
}

HelpTT_Add(ctrlId, helpKey, fallbackText) {
    global g_HelpTT, dict
    if (ctrlId = "")
        return
    helpText := ""
    if (IsObject(dict) && dict.HasKey("Help_" . helpKey))
        helpText := dict["Help_" . helpKey]
    if (helpText = "")
        helpText := fallbackText
    if (helpText != "")
        g_HelpTT[ctrlId] := helpText
}

#Include %A_ScriptDir%\Scripts\Include\HelpTooltip.ahk
#Include %A_ScriptDir%\Scripts\Include\SpecialEventManager.ahk

; =================== Logic - Save all settings - LEGACY ===================
SaveAllSettings() {
    global botConfig, dict

    For uiID, configName in botConfig.mainConfigUIMap {
        configValue := ""
        GuiControlGet, configValue, , %uiID%
        botConfig.set(configName, configValue, "General")
    }

    if (botConfig.get("injectWonderpickMinPacks") = "")
        botConfig.set("injectWonderpickMinPacks", 96, "General")
    else if (!RegExMatch(botConfig.get("injectWonderpickMinPacks"), "^\d+$") || botConfig.get("injectWonderpickMinPacks") < 70 || botConfig.get("injectWonderpickMinPacks") > 999) {
        MsgBox, 0x40000, Invalid Setting, Inject Wonderpick minimum packs must be between 70 and 999.
        GuiControl, Focus, ui_injectWonderpickMinPacks
        return false
    }

    GuiControlGet, clickDelayMinInput, , ui_clickDelayMin
    GuiControlGet, clickDelayMaxInput, , ui_clickDelayMax
    clickDelayMin := Trim(clickDelayMinInput)
    clickDelayMax := Trim(clickDelayMaxInput)
    if (clickDelayMin = "")
        clickDelayMin := 0
    if (clickDelayMax = "")
        clickDelayMax := clickDelayMin
    if (!RegExMatch(clickDelayMin, "^\d+$") || clickDelayMin > 60000) {
        MsgBox, 0x40000, Invalid Setting, Minimum click delay must be a whole number between 0 and 60000 ms.
        GuiControl, Focus, ui_clickDelayMin
        return false
    }
    if (!RegExMatch(clickDelayMax, "^\d+$") || clickDelayMax > 60000 || clickDelayMax < clickDelayMin) {
        MsgBox, 0x40000, Invalid Setting, Maximum click delay must be a whole number between the minimum delay and 60000 ms.
        GuiControl, Focus, ui_clickDelayMax
        return false
    }
    botConfig.set("clickDelayMin", clickDelayMin, "General")
    botConfig.set("clickDelayMax", clickDelayMax, "General")

    if (botConfig.get("spendHourglassPackCount") = "")
        botConfig.set("spendHourglassPackCount", 0, "General")
    else if (!RegExMatch(botConfig.get("spendHourglassPackCount"), "^\d+$") || botConfig.get("spendHourglassPackCount") > 999) {
        MsgBox, 0x40000, Invalid Setting, Hourglass pack count must be 0 (all available) or between 1 and 999.
        GuiControl, Focus, ui_spendHourglassPackCount
        return false
    }

    if(botConfig.get("debugMode") = 0)
        botConfig.set("debugMode", 0, "Extra")

    botConfig.set("showcaseLikes", 5, "Extra")
    botConfig.set("waitForEligibleAccounts", 1, "Extra")
    botConfig.loadIniSectionFromSettingsFile("Extra")
    botConfig.set("stopPreference", botConfig.get("stopPreference"), "Extra")
    botConfig.set("stopPreferenceSingle", botConfig.get("stopPreferenceSingle"), "Extra")
    botConfig.set("stopPreferenceMain", botConfig.get("stopPreferenceMain"), "Extra")

    botConfig.saveConfigToSettings("ALL")

    if (botConfig.get("debugMode")) {
        FileAppend, % A_Now . " - Settings saved. DeleteMethod: " . botConfig.get("deleteMethod") . "`n", %A_ScriptDir%\debug_settings.log
    }

    return true
}

; =================== Logic - Reset account lists ===================
ResetAccountLists() {
    resetListsPath := A_ScriptDir . "\Scripts\Include\ResetLists.ahk"

    if (FileExist(resetListsPath)) {
        Run, "%A_AhkPath%" "%resetListsPath%",, Hide UseErrorLevel
        Sleep, 50
        LogInfo("Account lists reset via ResetLists.ahk. New lists will be generated on next injection.")
        CreateStatusMessage("Account lists reset. New lists will use current method settings.",,,, false)
    } else {
        LogError("ResetLists.ahk not found at: " . resetListsPath)

        if (botConfig.get("debugMode")) {
            MsgBox, 0x40000, Reset list issue, ResetLists.ahk not found at:`n%resetListsPath%
        }
    }
}

; =================== Logic - Start bot function ===================
ConfirmDiagnosticLogLevelForRun() {
    global botConfig

    logLevel := botConfig.get("logLevel")
    StringLower, logLevel, logLevel
    if (logLevel != "debug" && logLevel != "trace")
        return true

    MsgBox, 0x34, Log Level Warning, % "Current Log Level is '" . logLevel . "'.`n`nDebug and trace logging should only be used for debugging because it can slow down the bot while enabled.`n`nClick Yes to switch Log Level back to 'info' before starting.`nClick No to keep '" . logLevel . "' for this run."
    IfMsgBox, Yes
    {
        botConfig.set("logLevel", "info", "ToolsAndSystem")
        botConfig.saveConfigToSettings("ToolsAndSystem")
    }

    return true
}

StartBot() {
    prof := Prof_Scope(A_ThisFunc)
    global botConfig, dict, localVersion, repoUser, rerollTime, PackGuiBuild, botMetadata, typeMsg
        , g_botStarted

    HelpTT_Dismiss()
    PackGuiBuild := 0
    rerollTime := A_TickCount

    if(StrLen(A_ScriptDir) > 200 || InStr(A_ScriptDir, " ")) {
        MsgBox, 0x40000,, ERROR: bot folder path is too long or contains blank spaces. Move to a shorter path without spaces such as C:\PTCGPB
        return
    }

    if (!ConfirmDiagnosticLogLevelForRun())
        return

    CleanupLogs()
    LogUserAction("Start Bot", "mode=" . botConfig.get("deleteMethod") . " | instances=" . botConfig.get("Instances") . " | mains=" . (botConfig.get("runMain") ? botConfig.get("Mains") : 0) . " | groupReroll=" . (botConfig.get("groupRerollEnabled") ? 1 : 0) . " | logLevel=" . LogConfiguredLevel())
    LogSettingsSnapshotForRun(botConfig.settingsFile)
    LogSettingsChangesSinceLastStart(botConfig.settingsFile)

    KillOrphanedAdbShells()
    ResetAccountLists()

    if (inStr(botConfig.get("FriendID"), "http")) {
        MsgBox,To provide a URL for friend IDs, please use the ids.txt API field and leave the Friend ID field empty.

        if (botConfig.get("mainIdsURL") = "") {
            botConfig.set("FriendID", "")
            botConfig.set("mainIdsURL", botConfig.get("FriendID"))
        }

        Reload
    }

    if (botConfig.get("showcaseEnabled")) {
        if (!FileExist("showcase_ids.txt")) {
            MsgBox, 48, Showcase Warning, Showcase is enabled but showcase_ids.txt does not exist.`nPlease create this file in the same directory as the script.
        }
        resetShowcaseLikesIfNewCycle()
    }

    if (botConfig.get("runMain")) {
        Loop, % botConfig.get("Mains")
        {
            if (A_Index != 1) {
                ; Main.ahk is a stub that includes Include\BotMainBase.ahk, so copies never go stale.
                SourceFile := "Scripts\Main.ahk"
                TargetFolder := "Scripts\"
                TargetFile := TargetFolder . "Main" . A_Index . ".ahk"
                FileDelete, %TargetFile%
                FileCopy, %SourceFile%, %TargetFile%, 1
                if (ErrorLevel)
                    MsgBox, Failed to create %TargetFile%. Ensure permissions and paths are correct.
            }

            mainInstanceName := "Main" . (A_Index > 1 ? A_Index : "")
            FileName := "Scripts\" . mainInstanceName . ".ahk"
            Command := FileName
            mainInstanceIni := A_ScriptDir . "\Scripts\" . mainInstanceName . ".ini"
            FileDelete, %mainInstanceIni%
            if (A_Index > 1 && botConfig.get("instanceStartDelay") > 0) {
                instanceStartDelayMS := botConfig.get("instanceStartDelay") * 1000
                Sleep, instanceStartDelayMS
            }

            Run, "%A_AhkPath%" "%A_ScriptDir%\%Command%"
        }
    }

    ; Anchor Cockpit session lifecycle to bot start (not Cockpit window lifetime).
    cockpitSessionEpoch := A_NowUTC
    EnvSub, cockpitSessionEpoch, 1970, Seconds
    cockpitSessionId := A_NowUTC
    cockpitSessionPath := A_ScriptDir . "\Scripts\Include\Cockpit\CockpitSession.ini"
    IniWrite, %cockpitSessionEpoch%, %cockpitSessionPath%, Session, StartEpoch
    IniWrite, %cockpitSessionId%, %cockpitSessionPath%, Session, SessionId
    PTCGPB_SetCockpitLaunchMarker(1)
    cockpitRuntimePath := A_ScriptDir . "\Scripts\Include\Cockpit\CockpitRuntime.ini"
    if (FileExist(cockpitRuntimePath))
        FileDelete, %cockpitRuntimePath%

    g_botStarted := true
    PTCGPB_RebuildTrayMenu()

    Loop, % botConfig.get("Instances")
    {
        if (A_Index != 1) {
            ; 1.ahk is a stub that includes Include\BotBase.ahk, so copies never go stale.
            SourceFile := "Scripts\1.ahk"
            TargetFolder := "Scripts\"
            TargetFile := TargetFolder . A_Index . ".ahk"
            if(botConfig.get("Instances") > 1) {
                FileDelete, %TargetFile%
                FileCopy, %SourceFile%, %TargetFile%, 1
            }
            if (ErrorLevel)
                MsgBox, Failed to create %TargetFile%. Ensure permissions and paths are correct.
        }

        FileName := "Scripts\" . A_Index . ".ahk"
        Command := FileName

        if ((botConfig.get("Mains") > 1 || A_Index > 1) && botConfig.get("instanceStartDelay") > 0) {
            instanceStartDelayMS := botConfig.get("instanceStartDelay") * 1000
            Sleep, instanceStartDelayMS
        }

        metricFile := A_ScriptDir . "\Scripts\" . A_Index . ".ini"
        FileDelete, %metricFile%
        IniWrite, 0, %metricFile%, Metrics, LastEndEpoch
        IniWrite, 0, %metricFile%, UserSettings, DeadCheck
        IniWrite, 0, %metricFile%, Metrics, rerolls
        now := A_TickCount
        IniWrite, %now%, %metricFile%, Metrics, rerollStartTime

        Run, "%A_AhkPath%" "%A_ScriptDir%\%Command%"
    }

    if(botConfig.get("autoLaunchMonitor")) {
        monitorFile := A_ScriptDir . "\Scripts\Include\Monitor.ahk"
        if(FileExist(monitorFile)) {
            Run, "%A_AhkPath%" "%monitorFile%"
        }
    }

    ; Cockpit autostarts only in modes where it is applicable.
    if (botConfig.get("startCockpitWithBot") && botConfig.get("deleteMethod") != "Create Bots (13P)") {
        cockpitFile := A_ScriptDir . "\Scripts\Include\Cockpit\Cockpit.ahk"
        if(FileExist(cockpitFile)) {
            Run, "%A_AhkPath%" "%cockpitFile%"
        }
    }

    SelectedMonitorIndex := RegExReplace(botConfig.get("SelectedMonitorIndex"), ":.*$")
    SysGet, Monitor, Monitor, %SelectedMonitorIndex%
    rerollTime := A_TickCount

    typeMsg := "\nType: " . botConfig.get("deleteMethod")
    injectMethod := false
    if(InStr(botConfig.get("deleteMethod"), "Inject"))
        injectMethod := true
    if(botConfig.get("packMethod") && botConfig.get("deleteMethod") == "Inject Wonderpick 96P+")
        typeMsg .= " (1P Method)"

    Selected := []
    selectMsg := "\nOpening: "

    For idx, value in botConfig.packSettings {
        if(value)
            Selected.Push(idx)
    }

    for index, value in Selected {
        if (value) {
            if (index > 1)
                selectMsg .= ", "
            selectMsg .= dict["Txt_" . value]
        }
    }

    Loop {
        Sleep, 30000

        total := getTotalOpenPacks()
        totalSeconds := Round((A_TickCount - rerollTime) / 1000)
        mminutes := Floor(totalSeconds / 60)

        packStatus := "Time: " . mminutes . "m | Packs: " . total
        packStatus .= " | Avg: " . Round(total / mminutes, 2) . " packs/min"

        if(botConfig.get("heartBeat")) {
            heartbeatIterations := botConfig.get("heartBeatDelay") * 2

            if (A_Index = 1 || Mod(A_Index, heartbeatIterations) = 0) {
                onlineAHK := ""
                offlineAHK := ""
                Online := []

                heartbeatIni := A_ScriptDir . "\HeartBeat.ini"
                Loop % botConfig.get("Instances") {
                    IniRead, value, %heartbeatIni%, HeartBeat, Instance%A_Index%
                    if(value)
                        Online.Push(1)
                    else
                        Online.Push(0)
                    IniWrite, 0, %heartbeatIni%, HeartBeat, Instance%A_Index%
                }

                for index, value in Online {
                    if(index = Online.MaxIndex())
                        commaSeparate := ""
                    else
                        commaSeparate := ", "
                    if(value)
                        onlineAHK .= A_Index . commaSeparate
                    else
                        offlineAHK .= A_Index . commaSeparate
                }

                if(botConfig.get("runMain")) {
                    IniRead, value, %heartbeatIni%, HeartBeat, Main
                    if(value) {
                        if (onlineAHK)
                            onlineAHK := "Main, " . onlineAHK
                        else
                            onlineAHK := "Main"
                    }
                    else {
                        if (offlineAHK)
                            offlineAHK := "Main, " . offlineAHK
                        else
                            offlineAHK := "Main"
                    }
                    IniWrite, 0, %heartbeatIni%, HeartBeat, Main
                }

                if(offlineAHK = "")
                    offlineAHK := "Offline: none"
                else
                    offlineAHK := "Offline: " . RTrim(offlineAHK, ", ")
                if(onlineAHK = "")
                    onlineAHK := "Online: none"
                else
                    onlineAHK := "Online: " . RTrim(onlineAHK, ", ")

                discMessage := botConfig.get("heartBeatName") ? "\n" . botConfig.get("heartBeatName") : ""

                discMessage .= "\n" . onlineAHK . "\n" . offlineAHK . "\n" . packStatus . "\n" . VersionStatusText()
                discMessage .= typeMsg
                discMessage .= selectMsg

                heartBeatWebhookURL := GetActiveHeartbeatWebhookURL()
                if((botConfig.get("groupRerollEnabled") || (!botConfig.get("groupRerollEnabled") && botConfig.get("heartBeatOwnerWebHookURL") = "")) && heartBeatWebhookURL)
                    LogToDiscord(discMessage,, false,,, heartBeatWebhookURL,, false)

                if(botConfig.get("heartBeatOwnerWebHookURL")){
                    FormatTime, currentTime, , yyyy-MM-dd HH:mm:ss
                    messageHeader := "\n\n[Instance status - " . currentTime . " (Elapsed time: " . mminutes . "m)]"

                    instanceStatusMessage := ""

                    for instanceNo, dataObject in botMetadata {
                        ; "[Number of packs opened per instance]"
                        ; 1.ahk: Time: 20m | Packs: 2345 | Avg: 4 packs/min
                        inRerollStartTime := dataObject.StartTime
                        inTotalOpenPacks := dataObject.TotalValue
                        inLastReceivedTime := dataObject.LastReceivedTime

                        elapsedMs := A_TickCount - inLastReceivedTime
                        timeAgo := FormatMsToAgo(elapsedMs)

                        inPackStatus := instanceNo . ".ahk: "
                        inPackStatus .= "Packs: " . inTotalOpenPacks
                        inPackStatus .= " | Avg: " . Round(inTotalOpenPacks / mminutes, 2) . " packs/min"
                        inPackStatus .= " | Last updated: " . timeAgo

                        instanceStatusMessage .= "\n" . inPackStatus
                    }
                    discMessage .= messageHeader
                    if(instanceStatusMessage = "")
                        discMessage .= "\n(No data has arrived from the instance.)"
                    else
                        discMessage .= instanceStatusMessage

                    discMessage .= "\n--------------------------------------------------"

                    LogToDiscord(discMessage,, false,,, botConfig.get("heartBeatOwnerWebHookURL"),, false)
                }

                if (botConfig.get("debugMode")) {
                    FileAppend, % A_Now . " - Heartbeat sent at iteration " . A_Index . "`n", %A_ScriptDir%\heartbeat_log.txt
                }
            }
        }
    }
}

SendAllInstancesOfflineStatus() {
    global localVersion, repoUser, typeMsg, selectMsg, rerollTime

    offlineInstances := ""
    if (botConfig.get("runMain")) {
        offlineInstances := "Main"
        if (botConfig.get("Mains") > 1) {
            Loop, % botConfig.get("Mains") - 1
                offlineInstances .= ", Main" . (A_Index + 1)
        }
        if (botConfig.get("Instances") > 0)
            offlineInstances .= ", "
    }

    Loop, % botConfig.get("Instances") {
        offlineInstances .= A_Index
        if (A_Index < botConfig.get("Instances"))
            offlineInstances .= ", "
    }

    discMessage := botConfig.get("heartBeatName") ? "\n" . botConfig.get("heartBeatName") : ""
    discMessage .= "\nOnline: none"
    discMessage .= "\nOffline: " . offlineInstances

    total := getTotalOpenPacks()
    totalSeconds := Round((A_TickCount - rerollTime) / 1000)
    mminutes := Floor(totalSeconds / 60)
    packStatus := "Time: " . mminutes . "m | Packs: " . total
    packStatus .= " | Avg: " . Round(total / mminutes, 2) . " packs/min"

    discMessage .= "\n" . packStatus . "\n" . VersionStatusText()
    discMessage .= typeMsg
    discMessage .= selectMsg
    discMessage .= "\n\n All instances marked as OFFLINE"

    heartBeatWebhookURL := GetActiveHeartbeatWebhookURL()
    if (heartBeatWebhookURL)
        LogToDiscord(discMessage,, false,,, heartBeatWebhookURL,, false)
}

ReceiveData(wParam, lParam) {
    prof := Prof_Scope(A_ThisFunc)
    global ProcessedIDs, botMetadata

    StringAddress := NumGet(lParam + 2*A_PtrSize)
    receivedString := StrGet(StringAddress)

    parts := StrSplit(receivedString, "|")
    if (parts.MaxIndex() != 3)
        return -1

    msgID := parts[1]
    subID := parts[2]
    receivedValue := parts[3]

    if (ProcessedIDs.HasKey(msgID))
        return 2

    if (!botMetadata.HasKey(subID)) {
        botMetadata[subID] := {}
        botMetadata[subID].TotalValue := 0
    }

    botMetadata[subID].StartTime := rerollStartTime
    botMetadata[subID].TotalValue += receivedValue
    botMetadata[subID].LastReceivedTime := A_TickCount

    ProcessedIDs[msgID] := true

    return 1
}

getTotalOpenPacks() {
    global botMetadata
    totalOpenPacks := 0
    for currentSubID, dataObject in botMetadata {
        totalOpenPacks += dataObject.TotalValue
    }
    return totalOpenPacks
}

CheckForUpdate(showStatus := false) {
    global botConfig, localVersion

    channel := NormalizeUpdateChannel(botConfig.get("updateChannel"))
    releases := FetchReleaseCatalog(channel, showStatus)
    if (!IsObject(releases) || releases.MaxIndex() = "")
        return false

    latestRelease := FindNewestRelease(releases)
    if (!IsObject(latestRelease))
        return false

    if (VersionCompare(latestRelease.version, localVersion) <= 0) {
        if (showStatus)
            MsgBox, 64, Check for Update, % "You are up to date (" . localVersion . ", " . channel . " channel)."
        return true
    }

    if (!showStatus && (botConfig.get("lastNotifiedVersion") = latestRelease.version
        || botConfig.get("skippedUpdateVersion") = latestRelease.version))
        return true

    botConfig.set("lastNotifiedVersion", latestRelease.version, "ToolsAndSystem")
    botConfig.saveConfigToSettings("ToolsAndSystem")

    message := "Version " . latestRelease.version . " is available on the " . channel . " channel."
    if (latestRelease.notes != "")
        message .= "`n`n" . latestRelease.notes
    message .= "`n`nDo you want to install it now?"
    MsgBox, 0x40004, % "Update Available - " . latestRelease.version, %message%
    IfMsgBox, Yes
        InstallSelectedRelease(latestRelease)
    return true
}

VersionStatusText() {
    global repoUser, localVersion
    return "Version: " . repoUser . "-" . localVersion
}

NormalizeUpdateChannel(channel) {
    StringLower, channel, channel
    return (channel = "beta" ? "beta" : "stable")
}

FetchReleaseCatalog(channel := "stable", showErrors := true) {
    global repoUser, repoName
    url := "https://api.github.com/repos/" . repoUser . "/" . repoName . "/releases?per_page=100"

    try {
        http := ComObjCreate("WinHttp.WinHttpRequest.5.1")
        http.Open("GET", url, false)
        http.SetRequestHeader("Accept", "application/vnd.github+json")
        http.SetRequestHeader("User-Agent", "PTCGPB-Updater")
        http.Send()
        status := http.Status
        response := http.ResponseText
    } catch exception {
        status := 0
        response := ""
    }

    if (status != 200 || response = "") {
        if (showErrors)
            MsgBox, 48, Version Manager, % "Could not retrieve releases from " . repoUser . "/" . repoName . ".`nHTTP status: " . status
        return ""
    }

    releases := []
    objects := SplitTopLevelJSONObjects(response)
    for _, releaseJSON in objects {
        if (ExtractJSONValue(releaseJSON, "draft") = "true")
            continue

        isPrerelease := (ExtractJSONValue(releaseJSON, "prerelease") = "true")
        if (channel = "stable" && isPrerelease)
            continue

        version := ExtractJSONValue(releaseJSON, "tag_name")
        zipballURL := ExtractJSONValue(releaseJSON, "zipball_url")
        bundleName := "PTCGPB-" . version . ".zip"
        hasBundle := GitHubReleaseHasAsset(releaseJSON, bundleName)
        if (hasBundle) {
            assetBaseURL := "https://github.com/" . repoUser . "/" . repoName . "/releases/download/" . version . "/"
            downloadURL := assetBaseURL . bundleName
            checksumURL := assetBaseURL . bundleName . ".sha256"
        } else {
            downloadURL := zipballURL
            checksumURL := ""
        }
        if (version = "" || downloadURL = "")
            continue

        published := ExtractJSONValue(releaseJSON, "published_at")
        releases.Push({version: version
            , channel: (isPrerelease ? "beta" : "stable")
            , published: SubStr(published, 1, 10)
            , notes: FixFormat(ExtractJSONValue(releaseJSON, "body"))
            , downloadURL: downloadURL
            , checksumURL: checksumURL
            , packageType: (hasBundle ? "verified bundle" : "legacy source")})
    }
    return releases
}

GitHubReleaseHasAsset(releaseJSON, assetName) {
    pattern := """name""\s*:\s*""\Q" . assetName . "\E"""
    return RegExMatch(releaseJSON, pattern)
}

SplitTopLevelJSONObjects(json) {
    objects := []
    depth := 0
    startPos := 0
    inString := false
    escaped := false

    Loop, Parse, json
    {
        char := A_LoopField
        if (inString) {
            if (escaped) {
                escaped := false
            } else if (char = "\") {
                escaped := true
            } else if (char = """") {
                inString := false
            }
            continue
        }
        if (char = """") {
            inString := true
        } else if (char = "{") {
            if (depth = 0)
                startPos := A_Index
            depth++
        } else if (char = "}") {
            depth--
            if (depth = 0 && startPos)
                objects.Push(SubStr(json, startPos, A_Index - startPos + 1))
        }
    }
    return objects
}

FindNewestRelease(releases) {
    newest := ""
    for _, release in releases {
        if (!IsObject(newest) || VersionCompare(release.version, newest.version) > 0)
            newest := release
    }
    return newest
}

ShowVersionManager() {
    global botConfig, localVersion, g_hUpdLV
        , ui_UpdateChannel, ui_AutomaticUpdateChecks
        , ui_UpdateReleaseList, ui_UpdateReleaseNotes
    channel := NormalizeUpdateChannel(botConfig.get("updateChannel"))
    channelChoice := (channel = "beta" ? 2 : 1)

    Gui, UpdateManager:Destroy
    Gui, UpdateManager:New, +ToolWindow -MaximizeBox -MinimizeBox, PTCGPB Version Manager
    Gui, UpdateManager:Color, 0B0C0E, 15171B
    Ui_AddSectionHeader("UpdateManager", 16, 14, 384, "VERSION && CHANNEL", "7AA2F7")
    Gui, UpdateManager:Font, s8 Bold c6CC644, Segoe UI
    Gui, UpdateManager:Add, Text, x406 y14 w158 Right BackgroundTrans, Installed: %localVersion%

    Gui, UpdateManager:Font, s9 Norm cWhite, Segoe UI
    Gui, UpdateManager:Add, Text, x16 y38 w96 cD0D0D0, Release channel:
    Gui, UpdateManager:Add, DropDownList, x116 y35 w100 Choose%channelChoice% vui_UpdateChannel Background15171B cWhite, stable|beta
    checkOptions := (botConfig.get("automaticUpdateChecks") ? "Checked " : "") . "vui_AutomaticUpdateChecks x232 y38 w190 cD8DEE9"
    Gui, UpdateManager:Add, Checkbox, %checkOptions%, Automatic notifications
    Gui, UpdateManager:Add, Button, x434 y34 w130 h24 gUpdateManagerRefresh BackgroundTrans, Save && Refresh

    Ui_AddSectionHeader("UpdateManager", 16, 78, 548, "AVAILABLE RELEASES", "FFD700")
    Gui, UpdateManager:Add, ListView, x16 y96 w548 h230 vui_UpdateReleaseList +Hwndg_hUpdLV gUpdateReleaseList AltSubmit -Multi -LV0x10 +0x8 +NoSortHdr -E0x200 +Border Background15171B cE8E8E8, Version|Channel|Package|Published

    Ui_AddSectionHeader("UpdateManager", 16, 338, 548, "RELEASE NOTES", "E5E9F0")
    Gui, UpdateManager:Add, Edit, x16 y356 w548 h96 vui_UpdateReleaseNotes ReadOnly -Wrap -E0x200 +HwndhUpdNotes cD8DEE9
    Ui_AddInputFrame("UpdateManager", 16, 356, 548, 96)
    SpecialEventMgr_PadEdit(hUpdNotes, 6, 4)

    Gui, UpdateManager:Add, Progress, x16 y464 w548 h1 Background22262E c22262E, 100
    Gui, UpdateManager:Font, s9 Bold cWhite, Segoe UI
    Gui, UpdateManager:Add, Button, x346 y474 w130 h28 Default gUpdateManagerInstall BackgroundTrans, Install selected
    Gui, UpdateManager:Font, s9 Norm cWhite, Segoe UI
    Gui, UpdateManager:Add, Button, x484 y474 w80 h28 gUpdateManagerGuiClose BackgroundTrans, Close
    Ui_ApplyDarkTheme("UpdateManager")
    Gui, UpdateManager:Show, w580 h514
    Ui_LockListViewHeader(g_hUpdLV)
    PopulateVersionManager(channel)
}

PopulateVersionManager(channel) {
    global g_UpdateReleases, g_hUpdLV
    Gui, UpdateManager:Default
    LV_Delete()
    g_UpdateReleases := FetchReleaseCatalog(NormalizeUpdateChannel(channel), true)
    if (!IsObject(g_UpdateReleases)) {
        g_UpdateReleases := []
        Ui_FitListViewCols(g_hUpdLV, [145, 75, 0, 130], 3)
        return
    }
    for _, release in g_UpdateReleases
        LV_Add("", release.version, release.channel, release.packageType, release.published)
    Ui_FitListViewCols(g_hUpdLV, [145, 75, 0, 130], 3)
    if (g_UpdateReleases.MaxIndex()) {
        LV_Modify(1, "Select Focus Vis")
        GuiControl, UpdateManager:, ui_UpdateReleaseNotes, % g_UpdateReleases[1].notes
    } else {
        GuiControl, UpdateManager:, ui_UpdateReleaseNotes,
    }
}

InstallSelectedRelease(release) {
    global localVersion
    LogInfo("Install version requested | installed=" . localVersion . " | selected=" . release.version)
    comparison := VersionCompare(release.version, localVersion)
    if (comparison < 0) {
        warning := "You selected " . release.version . ", which is older than the installed version " . localVersion . "."
        warning .= "`n`nA backup of overwritten files will be created, but older versions may not understand newer settings or account metadata. Continue?"
        MsgBox, 0x40034, Confirm Downgrade, %warning%
        IfMsgBox, No
            return false
    } else if (comparison = 0) {
        MsgBox, 0x40024, Reinstall Version, % "Version " . release.version . " is already installed. Reinstall it?"
        IfMsgBox, No
            return false
    }
    return DownloadAndInstallUpdate("Version", release.version, release.notes, release.downloadURL, false, release.checksumURL)
}

DownloadAndInstallUpdate(updateLabel, latestVersion, releaseNotes, zipDownloadURL, askConfirmation := true, checksumURL := "") {
    global scriptFolder, localVersion

    if (askConfirmation) {
        updateAvailable := updateLabel . " Update Available: "
        MsgBox, 262148, %updateAvailable% %latestVersion%, %releaseNotes%`n`nDo you want to download this version?
        IfMsgBox, No
            return false
    }

    processID := DllCall("GetCurrentProcessId")
    tempRoot := A_Temp . "\PTCGPB_Update_" . processID . "_" . A_TickCount
    zipPath := tempRoot . "\update.zip"
    tempExtractPath := tempRoot . "\extract"
    FileCreateDir, %tempExtractPath%
    if (!FileExist(tempExtractPath)) {
        MsgBox, 48, Version Manager, Could not create the update staging folder.
        return false
    }

    MsgBox, 262208, Downloading..., % "Downloading " . latestVersion . "..."
    URLDownloadToFile, %zipDownloadURL%, %zipPath%
    if (ErrorLevel) {
        FileRemoveDir, %tempRoot%, 1
        MsgBox, 0x40010, Version Manager, Download failed.
        return false
    }

    if (checksumURL != "" && !VerifyUpdateChecksum(zipPath, checksumURL, expectedHash, actualHash)) {
        FileRemoveDir, %tempRoot%, 1
        message := "The downloaded bundle failed SHA-256 verification and was not installed."
        if (expectedHash != "" || actualHash != "")
            message .= "`n`nExpected (" . StrLen(expectedHash) . "): " . expectedHash
                . "`nActual   (" . StrLen(actualHash) . "): " . actualHash
        MsgBox, 0x40010, Version Manager, %message%
        return false
    }

    powerShellPath := A_WinDir . "\System32\WindowsPowerShell\v1.0\powershell.exe"
    command := """" . powerShellPath . """ -NoProfile -NonInteractive -Command ""Expand-Archive -LiteralPath '" . StrReplace(zipPath, "'", "''") . "' -DestinationPath '" . StrReplace(tempExtractPath, "'", "''") . "' -Force"""
    RunWait, %command%,, Hide UseErrorLevel
    if (ErrorLevel) {
        FileRemoveDir, %tempRoot%, 1
        MsgBox, 0x40010, Version Manager, Extraction failed.
        return false
    }

    extractedFolder := ""
    Loop, Files, %tempExtractPath%\*, D
    {
        if (FileExist(A_LoopFileFullPath . "\PTCGPB.ahk")) {
            extractedFolder := A_LoopFileFullPath
            break
        }
    }
    if (extractedFolder = "") {
        FileRemoveDir, %tempRoot%, 1
        MsgBox, 0x40010, Version Manager, The downloaded release does not contain PTCGPB.ahk.
        return false
    }

    newManagedListPath := extractedFolder . "\.ptcgpb-managed-files.txt"
    oldManagedListPath := scriptFolder . "\.ptcgpb-managed-files.txt"
    isManagedBundle := FileExist(newManagedListPath)
    if (isManagedBundle && !ValidateManagedReleaseBundle(extractedFolder, latestVersion)) {
        FileRemoveDir, %tempRoot%, 1
        MsgBox, 0x40010, Version Manager, The release bundle manifest is invalid or does not match the selected version.
        return false
    }
    newManagedFiles := (isManagedBundle ? ReadManagedFileList(newManagedListPath) : {})
    oldManagedFiles := (FileExist(oldManagedListPath) ? ReadManagedFileList(oldManagedListPath) : {})
    if (isManagedBundle && !ValidateManagedFileSet(extractedFolder, newManagedListPath)) {
        FileRemoveDir, %tempRoot%, 1
        MsgBox, 0x40010, Version Manager, The release bundle contains an invalid or missing managed file.
        return false
    }

    if (!StopUpdateHelperPrograms()) {
        FileRemoveDir, %tempRoot%, 1
        MsgBox, 0x40010, Version Manager, Could not stop carddb.exe or cardimage.exe. Close the helper programs and try the update again.
        return false
    }

    FormatTime, backupStamp,, yyyyMMdd-HHmmss
    backupFolder := scriptFolder . "\Backups\before-" . localVersion . "-" . backupStamp
    if (!BackupFilesBeingReplaced(extractedFolder, scriptFolder, backupFolder)
        || !BackupObsoleteManagedFiles(oldManagedFiles, newManagedFiles, scriptFolder, backupFolder)) {
        FileRemoveDir, %tempRoot%, 1
        MsgBox, 0x40010, Version Manager, Could not create the pre-update backup. No files were installed.
        return false
    }

    if (isManagedBundle && !RemoveObsoleteManagedFiles(oldManagedFiles, newManagedFiles, scriptFolder)) {
        RollbackManagedUpdate(newManagedFiles, oldManagedFiles, scriptFolder, backupFolder)
        FileRemoveDir, %tempRoot%, 1
        MsgBox, 0x40010, Version Manager, % "Could not remove an obsolete application file. No new files were installed.`n`nBackup: " . backupFolder
        return false
    }

    installSucceeded := (isManagedBundle
        ? InstallManagedReleaseFiles(extractedFolder, scriptFolder, newManagedFiles)
        : MoveFilesRecursively(extractedFolder, scriptFolder))
    if (!installSucceeded) {
        if (isManagedBundle)
            RollbackManagedUpdate(newManagedFiles, oldManagedFiles, scriptFolder, backupFolder)
        MsgBox, 0x40010, Version Manager, % "Some update files could not be installed.`n`nBackup: " . backupFolder
        return false
    }

    FileRemoveDir, %tempRoot%, 1
    MsgBox, 0x40040, Version Manager, % "Version " . latestVersion . " installed successfully.`n`nBackup: " . backupFolder
    Reload
    return true
}

StopUpdateHelperPrograms() {
    helperNames := ["carddb.exe", "cardimage.exe"]
    for _, helperName in helperNames {
        deadline := A_TickCount + 5000
        Loop {
            Process, Exist, %helperName%
            helperPID := ErrorLevel
            if (!helperPID)
                break
            if (A_TickCount >= deadline)
                return false
            Process, Close, %helperPID%
            Sleep, 100
        }
    }
    return true
}

VerifyUpdateChecksum(filePath, checksumURL, ByRef expectedHash, ByRef actualHash) {
    expectedHash := ""
    actualHash := ""
    try {
        http := ComObjCreate("WinHttp.WinHttpRequest.5.1")
        http.Open("GET", checksumURL, false)
        http.SetRequestHeader("User-Agent", "PTCGPB-Updater")
        http.Send()
        if (http.Status != 200)
            return false
        checksumText := http.ResponseText
    } catch exception {
        return false
    }

    if (!RegExMatch(checksumText, "i)\b[0-9a-f]{64}\b", match))
        return false
    expectedHash := NormalizeSHA256Hash(match)

    hashOutputPath := filePath . ".actual.sha256"
    powerShellPath := A_WinDir . "\System32\WindowsPowerShell\v1.0\powershell.exe"
    escapedFilePath := StrReplace(filePath, "'", "''")
    escapedOutputPath := StrReplace(hashOutputPath, "'", "''")
    command := """" . powerShellPath . """ -NoProfile -NonInteractive -Command ""(Get-FileHash -LiteralPath '" . escapedFilePath . "' -Algorithm SHA256).Hash | Set-Content -LiteralPath '" . escapedOutputPath . "' -Encoding ASCII"""
    RunWait, %command%,, Hide UseErrorLevel
    if (ErrorLevel || !FileExist(hashOutputPath))
        return false

    FileRead, actualHash, %hashOutputPath%
    FileDelete, %hashOutputPath%
    actualHash := NormalizeSHA256Hash(actualHash)
    return (StrLen(expectedHash) = 64 && StrLen(actualHash) = 64 && expectedHash == actualHash)
}

NormalizeSHA256Hash(hashText) {
    ; Remove BOMs, line endings, zero-width characters, and any other formatting
    ; that can be introduced by HTTP or PowerShell text encodings.
    normalizedHash := RegExReplace(hashText, "i)[^0-9a-f]", "")
    StringLower, normalizedHash, normalizedHash
    return normalizedHash
}

MoveFilesRecursively(srcFolder, destFolder) {
    succeeded := true
    Loop, Files, % srcFolder . "\*", R
    {
        relativePath := SubStr(A_LoopFileFullPath, StrLen(srcFolder) + 2)

        destPath := destFolder . "\" . relativePath

        if (A_LoopIsDir)
            FileCreateDir, % destPath
        else {
            if ((relativePath = "ids.txt" && FileExist(destPath))
                || (relativePath = "usernames.txt" && FileExist(destPath))
                || (relativePath = "discord.txt" && FileExist(destPath))
                || (relativePath = "vip_ids.txt" && FileExist(destPath))) {
                continue
            }
            FileCreateDir, % SubStr(destPath, 1, InStr(destPath, "\", 0, 0) - 1)
            FileMove, % A_LoopFileFullPath, % destPath, 1
            if (ErrorLevel)
                succeeded := false
        }
    }
    return succeeded
}

BackupFilesBeingReplaced(srcFolder, destFolder, backupFolder) {
    copiedAny := false
    Loop, Files, % srcFolder . "\*", R
    {
        if (A_LoopIsDir)
            continue
        relativePath := SubStr(A_LoopFileFullPath, StrLen(srcFolder) + 2)
        existingPath := destFolder . "\" . relativePath
        if (!FileExist(existingPath))
            continue
        backupPath := backupFolder . "\" . relativePath
        FileCreateDir, % SubStr(backupPath, 1, InStr(backupPath, "\", 0, 0) - 1)
        FileCopy, %existingPath%, %backupPath%, 1
        if (ErrorLevel)
            return false
        copiedAny := true
    }
    if (!copiedAny)
        FileCreateDir, %backupFolder%
    return FileExist(backupFolder)
}

ValidateManagedReleaseBundle(bundleFolder, expectedVersion) {
    manifestPath := bundleFolder . "\update-manifest.json"
    managedListPath := bundleFolder . "\.ptcgpb-managed-files.txt"
    if (!FileExist(manifestPath) || !FileExist(managedListPath))
        return false
    FileRead, manifestJSON, %manifestPath%
    if (ErrorLevel)
        return false
    return (ExtractJSONValue(manifestJSON, "product") = "PTCGPB"
        && ExtractJSONValue(manifestJSON, "version") = expectedVersion
        && ExtractJSONValue(manifestJSON, "managedFileList") = ".ptcgpb-managed-files.txt")
}

ReadManagedFileList(listPath) {
    managedFiles := {}
    FileRead, listText, %listPath%
    if (ErrorLevel)
        return managedFiles
    Loop, Parse, listText, `n, `r
    {
        relativePath := StrReplace(Trim(A_LoopField), "\", "/")
        if (relativePath != "" && IsSafeManagedRelativePath(relativePath))
            managedFiles[relativePath] := true
    }
    return managedFiles
}

ValidateManagedFileSet(bundleFolder, listPath) {
    FileRead, listText, %listPath%
    if (ErrorLevel)
        return false
    fileCount := 0
    Loop, Parse, listText, `n, `r
    {
        relativePath := StrReplace(Trim(A_LoopField), "\", "/")
        if (relativePath = "")
            continue
        if (!IsSafeManagedRelativePath(relativePath))
            return false
        packagedPath := bundleFolder . "\" . StrReplace(relativePath, "/", "\")
        if (!FileExist(packagedPath))
            return false
        fileCount++
    }
    return (fileCount > 0)
}

InstallManagedReleaseFiles(srcFolder, destFolder, managedFiles) {
    if (!IsObject(managedFiles))
        return false
    succeeded := true
    for relativePath, _ in managedFiles {
        if (!IsSafeManagedRelativePath(relativePath)) {
            succeeded := false
            continue
        }
        normalizedPath := StrReplace(relativePath, "/", "\")
        srcPath := srcFolder . "\" . normalizedPath
        destPath := destFolder . "\" . normalizedPath
        FileCreateDir, % SubStr(destPath, 1, InStr(destPath, "\", 0, 0) - 1)
        FileCopy, %srcPath%, %destPath%, 1
        if (ErrorLevel)
            succeeded := false
    }
    return succeeded
}

IsSafeManagedRelativePath(relativePath) {
    normalized := StrReplace(Trim(relativePath), "/", "\")
    if (normalized = "" || SubStr(normalized, 1, 1) = "\" || InStr(normalized, ":")
        || RegExMatch(normalized, "(^|\\)\.\.(\\|$)"))
        return false

    StringLower, lowered, normalized
    if (lowered = "settings.ini" || lowered = "ids.txt" || lowered = "discord.txt"
        || lowered = "vip_ids.txt" || lowered = "manual_vip_ids.txt" || lowered = "showcase_ids.txt")
        return false

    if (lowered = "accounts\saved\1\readme.md" || lowered = "specialevents\events\.gitkeep")
        return true

    protectedPrefixes := ["backups\", "logs\", "screenshots\", "accounts\saved\"
        , "accounts\godpacks\", "accounts\trades\", "accounts\specificcards\"
        , "accounts\cards\accounts\", "accounts\cards\collections\"
        , "specialevents\events\", "specialevents\pastevents\"]
    for _, prefix in protectedPrefixes {
        if (SubStr(lowered, 1, StrLen(prefix)) = prefix)
            return false
    }
    return true
}

BackupObsoleteManagedFiles(oldFiles, newFiles, installFolder, backupFolder) {
    if (!IsObject(oldFiles) || !IsObject(newFiles))
        return true
    for relativePath, _ in oldFiles {
        if (newFiles.HasKey(relativePath) || !IsSafeManagedRelativePath(relativePath))
            continue
        existingPath := installFolder . "\" . StrReplace(relativePath, "/", "\")
        if (!FileExist(existingPath))
            continue
        backupPath := backupFolder . "\" . StrReplace(relativePath, "/", "\")
        FileCreateDir, % SubStr(backupPath, 1, InStr(backupPath, "\", 0, 0) - 1)
        FileCopy, %existingPath%, %backupPath%, 1
        if (ErrorLevel)
            return false
    }
    return true
}

RemoveObsoleteManagedFiles(oldFiles, newFiles, installFolder) {
    if (!IsObject(oldFiles) || !IsObject(newFiles))
        return true
    for relativePath, _ in oldFiles {
        if (newFiles.HasKey(relativePath) || !IsSafeManagedRelativePath(relativePath))
            continue
        obsoletePath := installFolder . "\" . StrReplace(relativePath, "/", "\")
        if (!FileExist(obsoletePath))
            continue
        FileDelete, %obsoletePath%
        if (ErrorLevel)
            return false
    }
    return true
}

RollbackManagedUpdate(newFiles, oldFiles, installFolder, backupFolder) {
    succeeded := true
    if (IsObject(newFiles) && IsObject(oldFiles)) {
        for relativePath, _ in newFiles {
            if (oldFiles.HasKey(relativePath) || !IsSafeManagedRelativePath(relativePath))
                continue
            newPath := installFolder . "\" . StrReplace(relativePath, "/", "\")
            if (!FileExist(newPath))
                continue
            FileDelete, %newPath%
            if (ErrorLevel)
                succeeded := false
        }
    }

    Loop, Files, % backupFolder . "\*", R
    {
        if (A_LoopIsDir)
            continue
        relativePath := SubStr(A_LoopFileFullPath, StrLen(backupFolder) + 2)
        restorePath := installFolder . "\" . relativePath
        FileCreateDir, % SubStr(restorePath, 1, InStr(restorePath, "\", 0, 0) - 1)
        FileCopy, % A_LoopFileFullPath, %restorePath%, 1
        if (ErrorLevel)
            succeeded := false
    }
    return succeeded
}

FixFormat(text) {
    text := StrReplace(text, "\r\n", "`n")
    text := StrReplace(text, "\n", "`n")

    text := StrReplace(text, "\player", "player")
    text := StrReplace(text, "\None", "None")
    text := StrReplace(text, "\Welcome", "Welcome")

    ; text := StrReplace(text, ",", "")

    return text
}

ErrorHandler(exception) {
    errorMessage := "Error in PTCGPB.ahk`n`n"
        . "Message: " exception.Message "`n"
        . "What: " exception.What "`n"
        . "Line: " exception.Line "`n`n"
        . "Click OK to close all related scripts and exit."

    MsgBox, 262160, PTCGPB Error, %errorMessage%

    KillAllScripts()

    ExitApp, 1
    return true
}

AccountMetadata_StartupSnapshot:
AccountMetadata_PeriodicSnapshot:
    AccountMetadata_SnapshotAccounts()
return

~+F7::
    SendAllInstancesOfflineStatus()
    ExitApp
return

~+F12::
    ListVars
    Pause ; 변수 목록을 확인하기 위해 스크립트를 잠시 멈춥니다.
return
