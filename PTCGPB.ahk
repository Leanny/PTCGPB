#NoEnv
#MaxHotkeysPerInterval 99000000
#HotkeyInterval 99000000
#KeyHistory 0
#SingleInstance, force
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
DllCall("ntdll\ZwSetTimerResolution","Int",5000,"Int",1,"Int*",MyCurrentTimerResolution)

DllCall("Sleep","UInt",1)
DllCall("ntdll\ZwDelayExecution","Int",0,"Int64*",-5000)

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
#Include FontListHelper.ahk
#Include ChooseColors.ahk
#Include DropDownColor.ahk
#Include SpecialEvent.ahk
#Include MumuHelper.ahk
#Include Utils.ahk
#Include AccountMetadata.ahk
#Include GitManager.ahk
#Include RapidOcrSetup.ahk
#Include %A_ScriptDir%\Accounts\ShareSettings.ahk

version = Arturos PTCGP Bot

OnError("ErrorHandler")

repoUser := "Leanny"
    ,repoName := "PTCGPB"
    ,localVersion := "v10.4.0-beta.4"
    ,scriptFolder := A_ScriptDir
    ,g_UpdateReleases := []

global GUI_WIDTH := 750
global GUI_HEIGHT := 470
global MainGuiName

global ProcessedIDs := {}
global botMetadata := {}

OnMessage(0x4A, "ReceiveData")
OnMessage(0x0112, "PTCGPB_OnWmSysCommand")

global botConfig := new BotConfig()
global session := new Session()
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

GuiLabel(labelText) {
    return RegExReplace(labelText, "[:：]\s*$", "")
}

UpdateBotSettingsLayout(deleteMethod) {
    botSettings_grpY := 185
    botSettings_grpH := 275
    botSettings_titleBand := 22
    botSettings_origY1 := 207
    botSettings_topPad := 6
    botSettings_innerTop := botSettings_grpY + botSettings_titleBand
    botSettings_yShift := (botSettings_innerTop + botSettings_topPad) - botSettings_origY1
    botSettings_chkStride := 20
    botY277 := 277 + botSettings_yShift
    botY_pack := botY277 + 6
    botY_open := botY_pack + botSettings_chkStride
    botY_spend := botY_open + botSettings_chkStride
    botY_tenPack := -100
    botY_hourglassCount := -100
    botY_sort := botSettings_grpY + botSettings_grpH - 31

    if (deleteMethod = "Inject 13P+") {
        botY_open := botY_pack
        botY_spend := botY_open + botSettings_chkStride
        botY_tenPack := botY_spend + botSettings_chkStride
        botY_hourglassCount := botY_tenPack + botSettings_chkStride
    } else if (deleteMethod = "Inject Wonderpick 96P+") {
        botY_hourglassCount := botY_spend + botSettings_chkStride
    }

    GuiControl, MoveDraw, ui_BotSettingsGroup, % "h" . botSettings_grpH
    GuiControl, MoveDraw, ui_packMethod, % "y" . botY_pack
    GuiControl, MoveDraw, ui_openExtraPack, % "y" . botY_open
    GuiControl, MoveDraw, ui_spendHourGlass, % "y" . botY_spend
    GuiControl, MoveDraw, ui_hourglassTenPackOpening, % "y" . botY_tenPack
    GuiControl, MoveDraw, ui_spendHourglassPackCountText, % "y" . botY_hourglassCount
    GuiControl, MoveDraw, ui_spendHourglassPackCount, % "y" . botY_hourglassCount
    GuiControl, MoveDraw, ui_SortByText, % "y" . botY_sort
    GuiControl, MoveDraw, ui_SortByDropdown, % "y" . botY_sort
}

UpdateHourglassPackCountVisibility(deleteMethod := "") {
    if (deleteMethod = "") {
        GuiControlGet, deleteMethod, , ui_deleteMethod
        deleteMethod := Trim(deleteMethod)
    }

    GuiControlGet, spendHourGlassChecked, , ui_spendHourGlass
    packCountVisible := (spendHourGlassChecked && deleteMethod != "Create Bots (13P)" && deleteMethod != "Inject Rewards" && deleteMethod != "Rename Account" && deleteMethod != "Claim Shop Packs" && deleteMethod != "Battle Tutorial") ? "Show" : "Hide"
    tenPackVisible := (spendHourGlassChecked && deleteMethod = "Inject 13P+") ? "Show" : "Hide"
    GuiControl, %tenPackVisible%, ui_hourglassTenPackOpening
    GuiControl, %packCountVisible%, ui_spendHourglassPackCountText
    GuiControl, %packCountVisible%, ui_spendHourglassPackCount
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

BotLanguage := botConfig.get("BotLanguage")
if (!botConfig.get("IsLanguageSet")) {
    Gosub, OpenToolTip
    Gui, Add, Text,, Select Language
    BotLanguagelist := "English|中文|日本語|Deutsch"
    defaultChooseLang := 1
    if (botConfig.get("BotLanguage") != "") {
        Loop, Parse, BotLanguagelist, |
            if (A_LoopField = botConfig.get("BotLanguage")) {
                defaultChooseLang := A_Index
                break
            }
    }
    Gui, Add, DropDownList, vui_BotLanguage w200 choose%defaultChooseLang%, %BotLanguagelist%
    Gui, Add, Button, Default gNextStep, Next
    Gui, Show,, Language Selection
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
    Gui, Color, 1E1E1E, 333333
    Gui, Font, s10 cWhite, Segoe UI
    MainGuiName := SGUI

    sectionColor := "cWhite"
    Gui, Add, GroupBox, x5 y0 w240 h50 %sectionColor%, Friend ID
    Gui, Add, Edit, vui_FriendID w210 x20 y20 h20 -E0x200 Background2A2A2A cWhite, % ((botConfig.get("FriendID") || botConfig.get("FriendID") = "ERROR") ? botConfig.get("FriendID") : "")

    if (botConfig.get("deleteMethod") != "Inject Wonderpick 96P+") {
        GuiControl, Hide, ui_FriendID
    }

    ; =================== UI - Instance Settings ===================
    sectionColor := "cWhite"
    Gui, Add, GroupBox, x5 y50 w240 h130 %sectionColor%, % dict["InstanceSettings"]
    Gui, Add, Text, x20 y75 %sectionColor%, % GuiLabel(dict["Txt_Instances"])
    Gui, Add, Edit, vui_Instances w50 x125 y75 h20 -E0x200 Background2A2A2A cWhite Center, % botConfig.get("Instances")
    Gui, Add, Text, x20 y100 %sectionColor%, % GuiLabel(dict["Txt_Columns"])
    Gui, Add, Edit, vui_Columns w50 x125 y100 h20 -E0x200 Background2A2A2A cWhite Center, % botConfig.get("Columns")
    Gui, Font, s8 cWhite, Segoe UI
    Gui, Add, Button, x185 y100 w50 h20 gArrangeWindows BackgroundTrans, % dict["btn_arrange"]
    Gui, Font, s10 cWhite, Segoe UI
    Gui, Add, Text, x20 y125 %sectionColor%, % GuiLabel(dict["Txt_InstanceStartDelay"])
    Gui, Add, Edit, vui_instanceStartDelay w50 x125 y125 h20 -E0x200 Background2A2A2A cWhite Center, % botConfig.get("instanceStartDelay")

    startupMethod := Trim(botConfig.get("deleteMethod"))
    runMainVisible := (startupMethod = "Inject Wonderpick 96P+") ? "" : " Hidden"
    mainsVisible := (startupMethod = "Inject Wonderpick 96P+" && botConfig.get("runMain")) ? "" : " Hidden"
    Gui, Add, Checkbox, % (botConfig.get("runMain") ? "Checked" : "") " vui_runMain gmainSettings x20 y150 " . sectionColor . runMainVisible, % GuiLabel(dict["Txt_runMain"])
    Gui, Add, Edit, % "vui_Mains w50 x125 y150 h20 -E0x200 Background2A2A2A " . sectionColor . " Center" . mainsVisible, % botConfig.get("Mains")

    ; =================== UI - Bot Settings ===================
    sectionColor := "c39FF14"
    botSettings_grpY := 185
    botSettings_titleBand := 22
    botSettings_grpH := 238
    botSettings_origY1 := 207
    botSettings_topPad := 6
    botSettings_innerTop := botSettings_grpY + botSettings_titleBand
    botSettings_yShift := (botSettings_innerTop + botSettings_topPad) - botSettings_origY1
    botSettings_modeLift := 4
    botY207 := botSettings_origY1 + botSettings_yShift - botSettings_modeLift
    botY227 := 227 + botSettings_yShift - botSettings_modeLift
    botY257 := 257 + botSettings_yShift
    botY277 := 277 + botSettings_yShift
    botSettings_chkNudge := 6
    botSettings_chkStride := 20
    botY_chkPack := botY277 + botSettings_chkNudge
    botY_chkOpen := botY_chkPack + botSettings_chkStride
    botY_chkSpend := botY_chkOpen + botSettings_chkStride
    botY_sortRow := botSettings_grpY + botSettings_grpH - 31
    botY_accountRow := 260 + botSettings_yShift

    botMethod := botConfig.get("deleteMethod")
    if (botMethod = "Inject 13P+") {
        botY_chkOpen := botY_chkPack
        botY_chkSpend := botY_chkOpen + botSettings_chkStride
        botY_chkTenPack := botY_chkSpend + botSettings_chkStride
        botY_hourglassCountRow := botY_chkTenPack + botSettings_chkStride
    } else if (botMethod = "Inject Wonderpick 96P+") {
        botY_chkTenPack := -100
        botY_hourglassCountRow := botY_chkSpend + botSettings_chkStride
    } else if (botMethod = "Inject Rewards") {
        botY_chkTenPack := -100
        botY_hourglassCountRow := -100
    } else if (botMethod = "Rename Account" || botMethod = "Claim Shop Packs" || botMethod = "Battle Tutorial") {
        botY_chkTenPack := -100
        botY_hourglassCountRow := -100
    } else {
        botY_chkTenPack := -100
        botY_hourglassCountRow := -100
    }
    Gui, Add, GroupBox, x5 y%botSettings_grpY% w240 h%botSettings_grpH% vui_BotSettingsGroup %sectionColor%, % dict["BotSettings"]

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
    else if (botMethod = "Claim Shop Packs")
        defaultDelete := 6
    else if (botMethod = "Battle Tutorial")
        defaultDelete := 7
    Gui, Add, Text, x20 y%botY207% %sectionColor%, Bot Mode
    Gui, Add, DropDownList, vui_deleteMethod gdeleteSettings choose%defaultDelete% x20 y%botY227% w210 Background2A2A2A cWhite, Create Bots (13P)|Inject 13P+|Inject Wonderpick 96P+|Inject Rewards|Rename Account|Claim Shop Packs|Battle Tutorial

    Gui, Add, Text, % "vui_injectWonderpickMinPacksText x20 y" . botY257 . " " . sectionColor . ((botMethod = "Inject Wonderpick 96P+") ? "" : " Hidden"), Min Packs:
    Gui, Add, Edit, % "vui_injectWonderpickMinPacks w40 x190 y" . botY257 . " h20 -E0x200 Background2A2A2A cWhite Center" . ((botMethod = "Inject Wonderpick 96P+") ? "" : " Hidden"), % botConfig.get("injectWonderpickMinPacks")
    Gui, Add, Checkbox, % (botConfig.get("packMethod") ? "Checked" : "") " vui_packMethod x20 y" . botY_chkPack . " w190 h20 " . sectionColor . ((botMethod = "Inject Wonderpick 96P+") ? "" : " Hidden"), % dict["Txt_packMethod"]
    Gui, Add, Checkbox, % (botConfig.get("openExtraPack") ? "Checked" : "") " vui_openExtraPack gopenExtraPackSettings x20 y" . botY_chkOpen . " w190 h20 " . sectionColor . ((botMethod = "Inject Wonderpick 96P+" || botMethod = "Inject 13P+") ? "" : " Hidden"), % dict["Txt_openExtraPack"]
    Gui, Add, Checkbox, % (botConfig.get("spendHourGlass") ? "Checked" : "") " vui_spendHourGlass gspendHourGlassSettings x20 y" . botY_chkSpend . " w190 h20 " . sectionColor . ((botMethod = "Create Bots (13P)" || botMethod = "Inject Rewards" || botMethod = "Rename Account" || botMethod = "Claim Shop Packs" || botMethod = "Battle Tutorial")? " Hidden":""), % dict["Txt_spendHourGlass"]
    hourglassSpendUiHidden := (botMethod = "Create Bots (13P)" || botMethod = "Inject Rewards" || botMethod = "Rename Account" || botMethod = "Claim Shop Packs" || botMethod = "Battle Tutorial") ? " Hidden" : ""
    hourglassPackCountUiHidden := (botMethod = "Create Bots (13P)" || botMethod = "Inject Rewards" || botMethod = "Rename Account" || botMethod = "Claim Shop Packs" || botMethod = "Battle Tutorial" || !botConfig.get("spendHourGlass")) ? " Hidden" : ""
    hourglassTenPackUiHidden := (botMethod != "Inject 13P+" || !botConfig.get("spendHourGlass")) ? " Hidden" : ""
    Gui, Add, Checkbox, % (botConfig.get("hourglassTenPackOpening") ? "Checked" : "") " vui_hourglassTenPackOpening x20 y" . botY_chkTenPack . " w190 h20 " . sectionColor . hourglassTenPackUiHidden, % dict["Txt_hourglassTenPackOpening"]
    Gui, Add, Text, % "vui_spendHourglassPackCountText x38 y" . botY_hourglassCountRow . " w147 h20 " . sectionColor . hourglassPackCountUiHidden, % dict["Txt_spendHourglassPackCount"]
    Gui, Add, Edit, % "vui_spendHourglassPackCount w40 x190 y" . botY_hourglassCountRow . " h20 -E0x200 Background2A2A2A cWhite Center" . hourglassPackCountUiHidden, % botConfig.get("spendHourglassPackCount")

    Gui, Add, Text, % "x20 y" . botY_sortRow . " " . sectionColor . " vui_SortByText", % dict["SortByText"]
    sortOption := 1
    if (botConfig.get("injectSortMethod") = "ModifiedDesc")
        sortOption := 2
    else if (botConfig.get("injectSortMethod") = "PacksAsc")
        sortOption := 3
    else if (botConfig.get("injectSortMethod") = "PacksDesc")
        sortOption := 4
    else if (botConfig.get("injectSortMethod") = "LastLoginAsc")
        sortOption := 5
    Gui, Add, DropDownList, % "vui_SortByDropdown gSortByDropdownHandler choose" . sortOption . " x90 y" . botY_sortRow . " w140 Background2A2A2A cWhite", Oldest First|Newest First|Fewest Packs First|Most Packs First|Oldest Last Login

    shopPackUiHidden := (botMethod = "Claim Shop Packs") ? "" : " Hidden"
    Gui, Add, Text, % "vui_ShopPackText x20 y" . (botY257 + 3) . " " . sectionColor . shopPackUiHidden, Select Pack
    Gui, Add, Button, % "vui_ShopPackButton gShowShopPackSelection x100 y" . (botY257 - 3) . " w130 h25 BackgroundTrans" . shopPackUiHidden, Loading...
    UpdateShopPackButtonText()

    Gui, Add, Text, % "x20 y" . botY_accountRow . " " . sectionColor . " vui_AccountNameText", % GuiLabel(dict["Txt_AccountName"])
    Gui, Add, Edit, % "vui_AccountName w100 x130 y" . botY_accountRow . " h20 -E0x200 Background2A2A2A cWhite Center", % botConfig.get("AccountName")

    GuiControlGet, curMethod, , ui_deleteMethod
    UpdateBotSettingsLayout(curMethod)
    UpdateHourglassPackCountVisibility(curMethod)
    if (curMethod = "Create Bots (13P)" || curMethod = "Rename Account") {
        GuiControl, Hide, ui_FriendID
        if (curMethod = "Create Bots (13P)") {
            GuiControl, Hide, ui_SortByText
            GuiControl, Hide, ui_SortByDropdown
        }
    } else {
        GuiControl, Hide, ui_AccountNameText
        GuiControl, Hide, ui_AccountName
    }
    ; =================== UI - Pack Selection ===================
    sectionColor := "cFFD700"
    Gui, Font, s10 cWhite, Segoe UI
    Gui, Add, GroupBox, x255 y0 w240 h52 %sectionColor%, % dict["PackHeading"]

    Gui, Add, Button, x270 y19 w210 h25 gShowPackSelection vui_PackSelectionButton BackgroundTrans, Loading...
    UpdatePackSelectionButtonText()

    ; =================== UI - Inject WP Card Detection ===================
    sectionColor := "cFF4500"
    Gui, Font, s10 cWhite, Segoe UI
    Gui, Add, GroupBox, x255 y57 w240 h52 %sectionColor%, % dict["CardDetection"]

    Gui, Add, Button, x270 y76 w210 h25 gShowCardDetection vui_CardDetectionButton BackgroundTrans, Loading...

    UpdateCardDetectionButtonText()

    ; =================== UI - Save for Trade ===================
    sectionColor := "c4169E1"
    Gui, Font, s10 cWhite, Segoe UI
    Gui, Add, GroupBox, x255 y114 w240 h78 %sectionColor%, % dict["SaveForTrade"]

    Gui, Add, Button, x270 y133 w210 h25 gShowS4TSettings vui_S4TButton BackgroundTrans, Loading...

    Gui, Font, s7 cWhite, Segoe UI
    Gui, Add, Button, x272 y163 w102 h20 gOpenCardDatabase BackgroundTrans, Open Card Database
    Gui, Add, Button, x380 y163 w100 h20 gShowShareSettings vui_ShareSettingsButton BackgroundTrans, Loading...

    UpdateS4TButtonText()
    UpdateShareSettingsButtonText()

    ; =================== UI - Group Settings ===================
    sectionColor := "cWhite"
    Gui, Font, s10 cWhite, Segoe UI
    Gui, Add, GroupBox, x255 y197 w240 h50 %sectionColor%, % dict["GroupSettings"]

    Gui, Add, Button, x270 y216 w210 h25 gShowGroupRerollSettings vui_GroupRerollButton BackgroundTrans, Loading...

    UpdateGroupRerollButtonText()

    ; =================== UI - Discord Settings ===================
    sectionColor := "c00FFFF"
    Gui, Font, s10 cWhite, Segoe UI
    Gui, Add, GroupBox, x255 y252 w240 h55 %sectionColor%, % dict["DiscordSettingsHeading"]
    Gui, Add, Button, x270 y271 w210 h25 gShowDiscordSettings vui_DiscordSettingsButton BackgroundTrans, Loading...
    UpdateDiscordSettingsButtonText()

    ; =================== UI - Time Settings ===================
    Gui, Font, s10 cWhite, Segoe UI
    sectionColor := "c9370DB"
    Gui, Add, GroupBox, x255 y312 w240 h148 %sectionColor%, % dict["TimeSettings"]
    Gui, Add, Text, x270 y332 w170 %sectionColor%, % GuiLabel(dict["Txt_Delay"])
    Gui, Add, Edit, vui_Delay w34 x446 y330 h19 -E0x200 Background2A2A2A cWhite Center, % botConfig.get("Delay")
    Gui, Add, Text, x270 y360 w170 %sectionColor%, % GuiLabel(dict["Txt_SwipeSpeed"])
    Gui, Add, Edit, vui_swipeSpeed w34 x446 y358 h19 -E0x200 Background2A2A2A cWhite Center, % botConfig.get("swipeSpeed")
    Gui, Add, Text, x270 y388 w170 %sectionColor%, % GuiLabel(dict["Txt_WaitTime"])
    Gui, Add, Edit, vui_waitTime w34 x446 y386 h19 -E0x200 Background2A2A2A cWhite Center, % botConfig.get("waitTime")
    Gui, Add, Text, x270 y414 w170 h19 %sectionColor%, % GuiLabel(dict["Txt_ClickDelayMin"])
    Gui, Add, Edit, vui_clickDelayMin w34 x446 y412 h19 -E0x200 Background2A2A2A cWhite Center, % botConfig.get("clickDelayMin")
    Gui, Add, Text, x270 y436 w170 h19 %sectionColor%, % GuiLabel(dict["Txt_ClickDelayMax"])
    Gui, Add, Edit, vui_clickDelayMax w34 x446 y434 h19 -E0x200 Background2A2A2A cWhite Center, % botConfig.get("clickDelayMax")

    ; =================== UI - Description & Button ===================
    sectionColor := "cWhite"
    Gui, Add, GroupBox, x505 y0 w240 h460 %sectionColor%

    Gui, Font, s12 cWhite Bold
    Gui, Add, Text, x535 y20 w180 h50 Center BackgroundTrans cWhite, % dict["title_main"]
    Gui, Font, s10 cWhite Bold
    Gui, Add, Text, x535 y43 w180 h20 Center BackgroundTrans cWhite, % localVersion
    Gui, Font, s8 cWhite Bold
    Gui, Add, Text, x528 y68 w195 h18 Center BackgroundTrans cWhite, Release source: %repoUser%/%repoName%
    Gui, Add, Text, x528 y91 w195 h18 Center BackgroundTrans cWhite, Main Developers: Lean && xedranort

    forceInjectVisible := InStr(botMethod, "Inject") ? "" : " Hidden"
    Gui, Font, s9 cWhite
    Gui, Add, Checkbox, % (botConfig.get("forceInjectAccounts") ? "Checked" : "") " vui_forceInjectAccounts x520 y142 w210 " . sectionColor . forceInjectVisible, Force inject accounts
    Gui, Font, s8 cWhite
    Gui, Add, Button, x520 y166 w210 h20 gClearForceInjectFlags BackgroundTrans, Clear force inject flags

    ; =================== UI - Icon ===================
    Gui, Font, s10 cWhite
    Gui, Add, Picture, gOpenDiscord x560 y194 w32 h32, %A_ScriptDir%\GUI\Images\discord-icon.png
    Gui, Add, Picture, gOpenToolTip x610 y194 w32 h32, %A_ScriptDir%\GUI\Images\help-icon.png
    Gui, Add, Picture, gShowToolsAndSystemSettings vui_ToolsPicture x660 y195 w30 h30, %A_ScriptDir%\GUI\Images\tools-icon.png

    Gui, Font, s10 cWhite Bold
    Gui, Add, Button, x520 y252 w210 h34 gBalanceXMLs BackgroundTrans, % dict["btn_balance"]
    Gui, Add, Button, x520 y302 w210 h34 gLaunchAllMumu BackgroundTrans, % dict["btn_mumu"]
    Gui, Add, Button, gSave vui_StartBotButton x520 y352 w210 h34, Start Bot

    Gui, Font, s7 cGray
    Gui, Add, Text, x530 y398 w190 Center BackgroundTrans cGray, CC BY-NC 4.0 international license

    HelpTT_Init()

    Gui, Show, w%GUI_WIDTH% h%GUI_HEIGHT%, Arturo's PTCGP BOT
    WinRestore, Arturo's PTCGP BOT
    PTCGPB_DisableMainWindowMaximize(MainGuiName)

    AccountMetadata_SnapshotAccounts()
    SetTimer, AccountMetadata_PeriodicSnapshot, % (AccountMetadata_SnapshotIntervalHours * 3600000)

Return

mainSettings:
    global g_runMainPref, g_mainsPref
    Gui, Submit, NoHide
    GuiControlGet, isMainChecked, , ui_runMain
    visible := isMainChecked ? "Show" : "Hide"
    GuiControl, %visible%, ui_Mains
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
        GuiControl, Hide, ui_forceInjectAccounts
        GuiControl, Hide, ui_FriendID
        GuiControl, Hide, ui_spendHourGlass
        GuiControl, Hide, ui_hourglassTenPackOpening
        GuiControl, Hide, ui_spendHourglassPackCountText
        GuiControl, Hide, ui_spendHourglassPackCount
        GuiControl, Hide, ui_packMethod
        GuiControl, Hide, ui_injectWonderpickMinPacksText
        GuiControl, Hide, ui_injectWonderpickMinPacks
        GuiControl, Hide, ui_openExtraPack
        GuiControl, Hide, ui_SortByText
        GuiControl, Hide, ui_SortByDropdown
        GuiControl, Show, ui_AccountNameText
        GuiControl, Show, ui_AccountName
        GuiControl, Hide, ui_WaitTime
        ; FriendID kept stored but only used when deleteMethod = "Inject Wonderpick 96P+"
    } else if (curDeleteMethod = "Inject Wonderpick 96P+") {
        GuiControl, Show, ui_forceInjectAccounts
        GuiControl, Show, ui_FriendID
        GuiControl, Show, ui_spendHourGlass
        GuiControl, Hide, ui_hourglassTenPackOpening
        GuiControl, Show, ui_spendHourglassPackCountText
        GuiControl, Show, ui_spendHourglassPackCount
        GuiControl, Show, ui_packMethod
        GuiControl, Show, ui_injectWonderpickMinPacksText
        GuiControl, Show, ui_injectWonderpickMinPacks
        GuiControl, Show, ui_openExtraPack
        GuiControl, Show, ui_SortByText
        GuiControl, Show, ui_SortByDropdown
        GuiControl, Hide, ui_AccountNameText
        GuiControl, Hide, ui_AccountName
        GuiControl, Show, ui_WaitTime
        GuiControl, Show, ui_runMain
        GuiControl,, ui_runMain, %g_runMainPref%
        GuiControl,, ui_Mains, %g_mainsPref%
        visible := g_runMainPref ? "Show" : "Hide"
        GuiControl, %visible%, ui_Mains
    } else if (curDeleteMethod = "Inject 13P+") {
        GuiControl, Show, ui_forceInjectAccounts
        GuiControl, Hide, ui_FriendID
        GuiControl, Show, ui_spendHourGlass
        GuiControl, Show, ui_hourglassTenPackOpening
        GuiControl, Show, ui_spendHourglassPackCountText
        GuiControl, Show, ui_spendHourglassPackCount
        GuiControl, Hide, ui_packMethod
        GuiControl, Hide, ui_injectWonderpickMinPacksText
        GuiControl, Hide, ui_injectWonderpickMinPacks
        GuiControl, Show, ui_openExtraPack
        GuiControl, Show, ui_SortByText
        GuiControl, Show, ui_SortByDropdown
        GuiControl, Hide, ui_AccountNameText
        GuiControl, Hide, ui_AccountName
        GuiControl, Hide, ui_WaitTime
        ; FriendID kept stored but only used when deleteMethod = "Inject Wonderpick 96P+"
    } else if (curDeleteMethod = "Inject Rewards") {
        GuiControl, Show, ui_forceInjectAccounts
        GuiControl, Hide, ui_FriendID
        GuiControl, Hide, ui_spendHourGlass
        GuiControl, Hide, ui_hourglassTenPackOpening
        GuiControl, Hide, ui_spendHourglassPackCountText
        GuiControl, Hide, ui_spendHourglassPackCount
        GuiControl, Hide, ui_packMethod
        GuiControl, Hide, ui_injectWonderpickMinPacksText
        GuiControl, Hide, ui_injectWonderpickMinPacks
        GuiControl, Hide, ui_openExtraPack
        GuiControl, Show, ui_SortByText
        GuiControl, Show, ui_SortByDropdown
        GuiControl, Hide, ui_AccountNameText
        GuiControl, Hide, ui_AccountName
        GuiControl, Hide, ui_WaitTime
    } else if (curDeleteMethod = "Rename Account") {
        GuiControl, Hide, ui_FriendID
        GuiControl, Hide, ui_spendHourGlass
        GuiControl, Hide, ui_hourglassTenPackOpening
        GuiControl, Hide, ui_spendHourglassPackCountText
        GuiControl, Hide, ui_spendHourglassPackCount
        GuiControl, Hide, ui_packMethod
        GuiControl, Hide, ui_injectWonderpickMinPacksText
        GuiControl, Hide, ui_injectWonderpickMinPacks
        GuiControl, Hide, ui_openExtraPack
        GuiControl, Show, ui_SortByText
        GuiControl, Show, ui_SortByDropdown
        GuiControl, Show, ui_AccountNameText
        GuiControl, Show, ui_AccountName
        GuiControl, Hide, ui_WaitTime
    } else if (curDeleteMethod = "Claim Shop Packs") {
        GuiControl, Hide, ui_FriendID
        GuiControl, Hide, ui_spendHourGlass
        GuiControl, Hide, ui_hourglassTenPackOpening
        GuiControl, Hide, ui_spendHourglassPackCountText
        GuiControl, Hide, ui_spendHourglassPackCount
        GuiControl, Hide, ui_packMethod
        GuiControl, Hide, ui_injectWonderpickMinPacksText
        GuiControl, Hide, ui_injectWonderpickMinPacks
        GuiControl, Hide, ui_openExtraPack
        GuiControl, Show, ui_SortByText
        GuiControl, Show, ui_SortByDropdown
        GuiControl, Hide, ui_AccountNameText
        GuiControl, Hide, ui_AccountName
        GuiControl, Hide, ui_WaitTime
    } else if (curDeleteMethod = "Battle Tutorial") {
        GuiControl, Hide, ui_FriendID
        GuiControl, Hide, ui_spendHourGlass
        GuiControl, Hide, ui_hourglassTenPackOpening
        GuiControl, Hide, ui_spendHourglassPackCountText
        GuiControl, Hide, ui_spendHourglassPackCount
        GuiControl, Hide, ui_packMethod
        GuiControl, Hide, ui_injectWonderpickMinPacksText
        GuiControl, Hide, ui_injectWonderpickMinPacks
        GuiControl, Hide, ui_openExtraPack
        GuiControl, Show, ui_SortByText
        GuiControl, Show, ui_SortByDropdown
        GuiControl, Hide, ui_AccountNameText
        GuiControl, Hide, ui_AccountName
        GuiControl, Hide, ui_WaitTime
    }

    shopPackVisible := (curDeleteMethod = "Claim Shop Packs") ? "Show" : "Hide"
    GuiControl, %shopPackVisible%, ui_ShopPackText
    GuiControl, %shopPackVisible%, ui_ShopPackButton

    if (curDeleteMethod != "Inject Wonderpick 96P+") {
        GuiControl,, ui_runMain, 0
        GuiControl, Hide, ui_runMain
        GuiControl, Hide, ui_Mains
    }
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
        fontColor := "cRed"
    } else {
        statusText := activeProfile . " Discord configured"
        fontColor := "cGreen"
    }

    Gui, Font, s8 %fontColor%, Segoe UI
    GuiControl, Font, ui_DiscordSettingsButton
    GuiControl,, ui_DiscordSettingsButton, %statusText%
}

ShowDiscordSettings:
    HelpTT_DismissForClick()
    ShowDiscordSettingsPopup(A_GuiControl)
return

ShowDiscordSettingsPopup(anchorCtl := "") {
    global botConfig, dict, ui_TestDiscordWebhooksButton

    Gui, Submit, NoHide
    popupWidth := 540
    PTCGPB_PopupRightOfCtl(Trim(anchorCtl), popupWidth, 12, popupX, popupY)

    Gui, DiscordSettingsSelect:Destroy
    Gui, DiscordSettingsSelect:New, +ToolWindow -MaximizeBox -MinimizeBox +LastFound, Discord Settings
    Gui, DiscordSettingsSelect:Color, 1E1E1E, 333333
    Gui, DiscordSettingsSelect:Font, s10 cWhite, Segoe UI

    soloDiscordColor := "cWhite"
    groupDiscordColor := "cFF4500"
    s4tDiscordColor := "c4169E1"
    heartBeatDiscordColor := "c00FFFF"
    ; S4T + Heartbeat: right-aligned labels immediately left of edits (widest heartbeat label drives column).
    discordRightLblW := 226
    discordLblEditGap := 10
    discordEditLX := 15 + discordRightLblW + discordLblEditGap
    discordEditWide := 259
    discordS4tSendXmlWide := discordEditLX + discordEditWide - 15

    Gui, DiscordSettingsSelect:Add, GroupBox, x10 y10 w255 h150 %soloDiscordColor%, Solo Reroll InjectWP
    Gui, DiscordSettingsSelect:Add, Text, x20 y35 %soloDiscordColor%, Discord ID
    Gui, DiscordSettingsSelect:Add, Edit, vui_soloDiscordUserId_Popup w225 x20 y55 h20 -E0x200 Background2A2A2A cWhite, % botConfig.get("discordUserId")
    Gui, DiscordSettingsSelect:Add, Text, x20 y82 %soloDiscordColor%, Webhook URL
    Gui, DiscordSettingsSelect:Add, Edit, vui_soloDiscordWebhookURL_Popup w225 x20 y102 h20 -E0x200 Background2A2A2A cWhite, % botConfig.get("discordWebhookURL")
    Gui, DiscordSettingsSelect:Add, Checkbox, % (botConfig.get("sendAccountXml") ? "Checked" : "") " vui_soloSendAccountXml_Popup x20 y130 w225 Right " . soloDiscordColor, Send Account XML

    Gui, DiscordSettingsSelect:Add, GroupBox, x275 y10 w255 h150 %groupDiscordColor%, Group Reroll InjectWP
    Gui, DiscordSettingsSelect:Add, Text, x285 y35 %groupDiscordColor%, Discord ID
    Gui, DiscordSettingsSelect:Add, Edit, vui_groupDiscordUserId_Popup w225 x285 y55 h20 -E0x200 Background2A2A2A cWhite, % botConfig.get("groupRerollDiscordUserId")
    Gui, DiscordSettingsSelect:Add, Text, x285 y82 %groupDiscordColor%, Webhook URL
    Gui, DiscordSettingsSelect:Add, Edit, vui_groupDiscordWebhookURL_Popup w225 x285 y102 h20 -E0x200 Background2A2A2A cWhite, % botConfig.get("groupRerollDiscordWebhookURL")
    Gui, DiscordSettingsSelect:Add, Checkbox, % (botConfig.get("groupRerollSendAccountXml") ? "Checked" : "") " vui_groupSendAccountXml_Popup x285 y130 w225 Right " . groupDiscordColor, Send Account XML

    Gui, DiscordSettingsSelect:Add, GroupBox, x10 y170 w520 h120 %s4tDiscordColor%, Save for Trade
    Gui, DiscordSettingsSelect:Add, Text, x15 y195 w%discordRightLblW% Right %s4tDiscordColor%, Discord ID
    Gui, DiscordSettingsSelect:Add, Edit, vui_s4tDiscordUserId_Popup x%discordEditLX% y192 h20 w%discordEditWide% -E0x200 Background2A2A2A cWhite, % botConfig.get("s4tDiscordUserId")
    Gui, DiscordSettingsSelect:Add, Text, x15 y225 w%discordRightLblW% Right %s4tDiscordColor%, Webhook URL
    Gui, DiscordSettingsSelect:Add, Edit, vui_s4tDiscordWebhookURL_Popup x%discordEditLX% y222 h20 w%discordEditWide% -E0x200 Background2A2A2A cWhite, % botConfig.get("s4tDiscordWebhookURL")
    Gui, DiscordSettingsSelect:Add, Checkbox, % (botConfig.get("s4tSendAccountXml") ? "Checked" : "") " vui_s4tSendAccountXml_Popup x15 y255 w" . discordS4tSendXmlWide . " Right " . s4tDiscordColor, Send Account XML

    Gui, DiscordSettingsSelect:Add, GroupBox, x10 y300 w520 h205 %heartBeatDiscordColor%, Heartbeat
    Gui, DiscordSettingsSelect:Add, Checkbox, % (botConfig.get("heartBeat") ? "Checked" : "") " vui_heartBeat_Popup x20 y325 " . heartBeatDiscordColor, % dict["Txt_heartBeat"]
    Gui, DiscordSettingsSelect:Add, Text, x15 y355 w%discordRightLblW% Right %heartBeatDiscordColor%, Name
    Gui, DiscordSettingsSelect:Add, Edit, vui_heartBeatName_Popup x%discordEditLX% y352 h20 w%discordEditWide% -E0x200 Background2A2A2A cWhite, % botConfig.get("heartBeatName")
    Gui, DiscordSettingsSelect:Add, Text, x15 y385 w%discordRightLblW% Right %heartBeatDiscordColor%, Solo HB Webhook URL
    Gui, DiscordSettingsSelect:Add, Edit, vui_heartBeatWebhookURL_Popup x%discordEditLX% y382 h20 w%discordEditWide% -E0x200 Background2A2A2A cWhite, % botConfig.get("heartBeatWebhookURL")
    Gui, DiscordSettingsSelect:Add, Text, x15 y415 w%discordRightLblW% Right %heartBeatDiscordColor%, Solo Detailed HB Webhook URL
    Gui, DiscordSettingsSelect:Add, Edit, vui_heartBeatOwnerWebHookURL_Popup x%discordEditLX% y412 h20 w%discordEditWide% -E0x200 Background2A2A2A cWhite, % botConfig.get("heartBeatOwnerWebHookURL")
    Gui, DiscordSettingsSelect:Add, Text, x15 y445 w%discordRightLblW% Right %heartBeatDiscordColor%, Group HB Webhook URL
    Gui, DiscordSettingsSelect:Add, Edit, vui_groupHeartBeatWebhookURL_Popup x%discordEditLX% y442 h20 w%discordEditWide% -E0x200 Background2A2A2A cWhite, % botConfig.get("groupRerollHeartBeatWebhookURL")
    Gui, DiscordSettingsSelect:Add, Text, x15 y475 w%discordRightLblW% Right %heartBeatDiscordColor%, HB Delay (min)
    Gui, DiscordSettingsSelect:Add, Edit, vui_heartBeatDelay_Popup w60 x%discordEditLX% y472 h20 -E0x200 Background2A2A2A cWhite Center, % botConfig.get("heartBeatDelay")

    Gui, DiscordSettingsSelect:Add, Button, x20 y520 w120 h30 vui_TestDiscordWebhooksButton gTestDiscordWebhooks, Test Webhooks
    Gui, DiscordSettingsSelect:Add, Button, x185 y520 w80 h30 gApplyDiscordSettings, Apply
    Gui, DiscordSettingsSelect:Add, Button, x275 y520 w80 h30 gCancelDiscordSettings, Cancel
    Gui, DiscordSettingsSelect:Show, x%popupX% y%popupY% w540 h565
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

ValidateDiscordSettingsBeforeStart() {
    global botConfig

    missing := ""

    if (botConfig.get("groupRerollEnabled")) {
        if (botConfig.get("groupRerollDiscordWebhookURL") = "")
            missing .= "- Group Reroll webhook is empty. If your old webhook was used for Group Reroll, copy it into the Group Reroll profile.`n"
    } else {
        if (botConfig.get("discordWebhookURL") = "")
            missing .= "- Solo webhook is empty.`n"
    }

    if (botConfig.get("s4tEnabled") && !botConfig.get("s4tSilent") && botConfig.get("s4tDiscordWebhookURL") = "")
        missing .= "- Save for Trade webhook is empty.`n"

    heartbeatNeedsUserWebhook := botConfig.get("heartBeat") && (botConfig.get("groupRerollEnabled") || botConfig.get("heartBeatOwnerWebHookURL") = "")
    if (heartbeatNeedsUserWebhook && GetActiveHeartbeatWebhookURL() = "") {
        activeHeartbeatProfile := botConfig.get("groupRerollEnabled") ? "Group Reroll" : "Solo"
        missing .= "- " . activeHeartbeatProfile . " heartbeat webhook is empty.`n"
    }

    if (missing = "")
        return true

    msg := "Some Discord webhook settings are missing:`n`n" . missing
    msg .= "`nOpen Discord Settings now? Select No to continue without those Discord messages."
    MsgBox, 52, Missing Discord Webhooks, %msg%
    IfMsgBox, Yes
    {
        ShowDiscordSettingsPopup()
        return false
    }

    return true
}

; Opens a popup to the right of a main-window control at the same baseline (top-aligned).
; If anchorCtl is empty, center horizontally from popupWidth in the active or main window client area.
PTCGPB_PopupRightOfCtl(anchorCtl, popupWidth, gapPx, ByRef outX, ByRef outY) {
    global MainGuiName

    ctl := Trim(anchorCtl)
    mainWinTit := "ahk_id " . MainGuiName
    WinGetPos, mwX, mwY, mwW,, %mainWinTit%
    if !mwW
        WinGetPos, mwX, mwY, mwW,, A

    outY := mwY + 30
    if (ctl = "") {
        outX := mwW ? (mwX + Floor((mwW - popupWidth) / 2)) : (mwX + 40)
        return
    }
    GuiControlGet, tcx,, x, %ctl%, %mainWinTit%
    if ErrorLevel {
        outX := mwW ? (mwX + Floor((mwW - popupWidth) / 2)) : (mwX + 40)
        return
    }
    GuiControlGet, tcy,, y, %ctl%, %mainWinTit%
    GuiControlGet, tcw,, w, %ctl%, %mainWinTit%

    outX := mwX + tcx + tcw + gapPx
    outY := mwY + tcy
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
        fontSize := 8
    } else if (packCount = 1) {
        buttonText := selectedPacks[1]
        if (StrLen(buttonText) > 15)
            fontSize := 7
        else
            fontSize := 8
    } else if (packCount <= 2) {
        buttonText := ""
        Loop, % packCount {
            buttonText .= selectedPacks[A_Index]
            if (A_Index < packCount)
                buttonText .= ", "
        }
        fontSize := 7
    } else {
        buttonText := selectedPacks[1] . " +" . (packCount - 1) . " more"
        fontSize := 7
    }

    Gui, Font, s%fontSize% cWhite, Segoe UI
    GuiControl,, ui_PackSelectionButton, %buttonText%
    GuiControl, Font, ui_PackSelectionButton
    Gui, Font, s10 cWhite, Segoe UI
}

ShowPackSelection:
    HelpTT_DismissForClick()
    Gui, Submit, NoHide

    Gui, PackSelect:Destroy
    Gui, PackSelect:New, +ToolWindow -MaximizeBox -MinimizeBox +LastFound, Pack Selection
    Gui, PackSelect:Color, 1E1E1E, 333333
    Gui, PackSelect:Font, s10 cWhite, Segoe UI

    windowWidth := 10
    seriesColumnSize := 170
    yInitSeries := 35
    xInitSeries := 10
    xUncategorized := 360
    maxHeight := 35
    lastSeriesXPos := 10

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
        if(seriesValue == "U")
            Continue

        seriesXPos := xInitSeries + ((seriesLoopIdx - 1) * seriesColumnSize)
        packYPos := yInitSeries
        seriesTitle := (seriesValue = "Special") ? "Special" : seriesValue . "-Series"
        Gui, PackSelect:Add, Text, % "x" . seriesXPos . " y10 cWhite", %seriesTitle%

        For orderIdx, packID in pokemonPackOrder {
            packInfo := pokemonPackObj[packID]
            if(packInfo["Series"] != seriesValue)
                continue

            viewPackName := dict["Txt_" . packID] ? dict["Txt_" . packID] : packID
            isChecked := BotConfig.get(packID) ? "Checked" : ""

            Gui, PackSelect:Add, Checkbox, vui_Select_%packID% %isChecked% x%seriesXPos% y%packYPos% cWhite, %viewPackName%
            packYPos += 25
        }

        if (maxHeight < packYPos)
            maxHeight := packYPos

        lastSeriesXPos := seriesXPos
        seriesLoopIdx += 1
    }
    windowWidth := lastSeriesXPos + seriesColumnSize

    ; Uncategorized(For future)
    uncategorizedList := []
    For orderIdx, packID in pokemonPackOrder {
        if(pokemonPackObj[packID]["Series"] != "U")
            continue

        uncategorizedList.Push(packID)
    }

    if(uncategorizedList.MaxIndex() > 0){
        xUncategorized := lastSeriesXPos + seriesColumnSize
        yUncategorized := 53
        windowWidth := xUncategorized + seriesColumnSize
        Gui, PackSelect:Add, Text, % "x" . xUncategorized . " y10 cWhite", Uncategorized`n(Temporary, Update)

        For idx, packID in uncategorizedList {
            viewPackName := dict["Txt_" . packID] ? dict["Txt_" . packID] : packID
            isChecked := BotConfig.get(packID) ? "Checked" : ""

            Gui, PackSelect:Add, Checkbox, vui_Select_%packID% %isChecked% x%xUncategorized% y%yUncategorized% cWhite, %viewPackName%
            yUncategorized += 25
        }
    }

    yPos := maxHeight + 10
    packButtonX := (windowWidth - 170) / 2
    packCancelButtonX := packButtonX + 90
    Gui, PackSelect:Add, Button, x%packButtonX% y%yPos% w80 h30 gApplyPackSelection, Apply
    Gui, PackSelect:Add, Button, x%packCancelButtonX% y%yPos% w80 h30 gCancelPackSelection, Cancel
    yPos += 40

    PTCGPB_PopupRightOfCtl("ui_PackSelectionButton", windowWidth, 12, popupX, popupY)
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

    Gui, Font, s7 cWhite, Segoe UI
    GuiControl,, ui_ShopPackButton, %buttonText%
    GuiControl, Font, ui_ShopPackButton
    Gui, Font, s10 cWhite, Segoe UI
}

ShowShopPackSelection:
    HelpTT_DismissForClick()
    Gui, Submit, NoHide

    Gui, ShopPackSelect:Destroy
    Gui, ShopPackSelect:New, +ToolWindow -MaximizeBox -MinimizeBox +LastFound, Claim Shop Packs
    Gui, ShopPackSelect:Color, 1E1E1E, 333333
    Gui, ShopPackSelect:Font, s10 cWhite, Segoe UI

    shopColumnSize := 300
    shopYInit := 35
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
        shopSeriesX := 10 + (shopSeriesIdx * shopColumnSize)
        shopPackY := shopYInit
        Gui, ShopPackSelect:Add, Text, % "x" . shopSeriesX . " y10 cWhite", %seriesValue%-Series

        For orderIdx, packID in shopPackOrder {
            if (shopPackObj[packID]["Series"] != seriesValue)
                continue

            viewPackName := dict["Txt_ShopPack_" . packID] ? dict["Txt_ShopPack_" . packID] : packID
            isChecked := shopSelectedMap.HasKey(packID) ? "Checked" : ""
            Gui, ShopPackSelect:Add, Checkbox, vui_ShopSelect_%packID% %isChecked% x%shopSeriesX% y%shopPackY% w280 cWhite, %viewPackName%
            shopPackY += 25
        }

        if (shopMaxHeight < shopPackY)
            shopMaxHeight := shopPackY
        shopSeriesIdx += 1
    }
    shopWindowWidth := shopSeriesIdx * shopColumnSize + 10

    shopBtnY := shopMaxHeight + 10
    shopBtnX := (shopWindowWidth - 170) / 2
    Gui, ShopPackSelect:Add, Button, x%shopBtnX% y%shopBtnY% w80 h30 gApplyShopPackSelection, Apply
    shopBtnX += 90
    Gui, ShopPackSelect:Add, Button, x%shopBtnX% y%shopBtnY% w80 h30 gCancelShopPackSelection, Cancel
    shopBtnY += 40

    PTCGPB_PopupRightOfCtl("ui_ShopPackButton", shopWindowWidth, 12, popupX, popupY)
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
        Gui, Font, s8 cGray, Segoe UI
        GuiControl, Font, ui_CardDetectionButton
        GuiControl,, ui_CardDetectionButton, Inject 96P+ only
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

    Gui, Font, s8 cWhite, Segoe UI
    GuiControl, Font, ui_CardDetectionButton
    GuiControl,, ui_CardDetectionButton, %statusText%
}

ShowCardDetection:
    HelpTT_DismissForClick()
    Gui, Submit, NoHide

    GuiControlGet, curMethod, , ui_deleteMethod
    if (curMethod = "Create Bots (13P)" || curMethod = "Inject 13P+"  || curMethod = "Inject Rewards") {
        MsgBox, 64, InjectWP Card Detection, Wonderpick Card Detection is for 'Inject Wonderpick 96P+' mode.`n`nTo find cards to trade, use 'Save for Trade' settings instead.
        return
    }

    PTCGPB_PopupRightOfCtl("ui_CardDetectionButton", 230, 12, popupX, popupY)

    Gui, CardDetect:Destroy
    Gui, CardDetect:New, +ToolWindow -MaximizeBox -MinimizeBox +LastFound, Wonderpick Card Detection Settings
    Gui, CardDetect:Color, 1E1E1E, 333333
    Gui, CardDetect:Font, s10 cWhite, Segoe UI

    yPos := 15

    Gui, CardDetect:Add, Text, x15 y%yPos% cWhite, Min GP 2★:
    Gui, CardDetect:Add, Edit, vui_minStars_Popup w20 x140 y%yPos% h20 -E0x200 Background2A2A2A cWhite Center, % (botConfig.get("minStars") ? botConfig.get("minStars") : 0)
    yPos += 25

    Gui, CardDetect:Add, Checkbox, % (botConfig.get("FullArtCheck") ? "Checked" : "") " vui_FullArtCheck_Popup x15 y" . yPos . " cWhite", Single Full Art 2★
    yPos += 25
    Gui, CardDetect:Add, Checkbox, % (botConfig.get("TrainerCheck") ? "Checked" : "") " vui_TrainerCheck_Popup x15 y" . yPos . " cWhite", Single Trainer 2★
    yPos += 25
    Gui, CardDetect:Add, Checkbox, % (botConfig.get("RainbowCheck") ? "Checked" : "") " vui_RainbowCheck_Popup x15 y" . yPos . " cWhite", Single Rainbow 2★
    yPos += 25
    Gui, CardDetect:Add, Checkbox, % (botConfig.get("PseudoGodPack") ? "Checked" : "") " vui_PseudoGodPack_Popup x15 y" . yPos . " cWhite", Double 2★
    yPos += 25
    Gui, CardDetect:Add, Checkbox, % (botConfig.get("WishlistCheck") ? "Checked" : "") " vui_WishlistCheck_Popup x15 y" . yPos . " cWhite", Wishlist 2★
    yPos += 25
    Gui, CardDetect:Add, Checkbox, % (botConfig.get("InvalidCheck") ? "Checked" : "") " vui_InvalidCheck_Popup x15 y" . yPos . " cWhite", Ignore Invalid Packs
    yPos += 35

    Gui, CardDetect:Add, Button, x20 y%yPos% w90 h30 gApplyCardDetection, Apply
    Gui, CardDetect:Add, Button, x120 y%yPos% w90 h30 gCancelCardDetection, Cancel
    yPos += 40

    Gui, CardDetect:Show, x%popupX% y%popupY% w230 h%yPos%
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

CancelCardDetection:
    Gui, CardDetect:Destroy
return

; =================== UI - Group Settings(New Window, Details) ===================
UpdateGroupRerollButtonText() {
    global botConfig, dict

    if (!botConfig.get("groupRerollEnabled")) {
        Gui, Font, s8 cRed, Segoe UI
        GuiControl, Font, ui_GroupRerollButton
        GuiControl,, ui_GroupRerollButton, % dict["Txt_Disabled"]
        return
    }

    idsStatus := (botConfig.get("mainIdsURL") != "" && StrLen(botConfig.get("mainIdsURL")) > 5) ? "✓" : "✗"
    vipStatus := (botConfig.get("vipIdsURL") != "" && StrLen(botConfig.get("vipIdsURL")) > 5) ? "✓" : "✗"

    statusText := "Enabled"
    if (botConfig.get("autoUseGPTest"))
        statusText .= " + Auto"
    statusText .= " | IDs " . idsStatus . " VIP " . vipStatus

    Gui, Font, s7 cGreen, Segoe UI
    GuiControl, Font, ui_GroupRerollButton
    GuiControl,, ui_GroupRerollButton, %statusText%
}

ShowGroupRerollSettings:
    HelpTT_DismissForClick()
    Gui, Submit, NoHide
    PTCGPB_PopupRightOfCtl("ui_GroupRerollButton", 250, 12, popupX, popupY)

    Gui, GroupRerollSelect:Destroy
    Gui, GroupRerollSelect:New, +ToolWindow -MaximizeBox -MinimizeBox +LastFound, Group Reroll Settings
    Gui, GroupRerollSelect:Color, 1E1E1E, 333333
    Gui, GroupRerollSelect:Font, s10 cWhite, Segoe UI

    if (botConfig.get("gpTestWaitTime") = "" || (botConfig.get("gpTestWaitTime") + 0) <= 0)
        botConfig.set("gpTestWaitTime", 150, "GroupReroll")

    yPos := 15
    Gui, GroupRerollSelect:Add, Checkbox, % (botConfig.get("groupRerollEnabled") ? "Checked" : "") " vui_groupRerollEnabled_Popup x15 y" . yPos . " cWhite", Enable Group Reroll
    yPos += 35

    Gui, GroupRerollSelect:Add, Text, x15 y%yPos% cWhite, ids.txt API URL:
    yPos += 20
    Gui, GroupRerollSelect:Add, Edit, vui_mainIdsURL_Popup w220 x15 y%yPos% h20 -E0x200 Background2A2A2A cWhite, % botConfig.get("mainIdsURL")
    yPos += 35

    Gui, GroupRerollSelect:Add, Text, x15 y%yPos% cWhite, vip_ids.txt API URL:
    yPos += 20
    Gui, GroupRerollSelect:Add, Edit, vui_vipIdsURL_Popup w220 x15 y%yPos% h20 -E0x200 Background2A2A2A cWhite, % botConfig.get("vipIdsURL")
    yPos += 35

    Gui, GroupRerollSelect:Add, Checkbox, % (botConfig.get("autoUseGPTest") ? "Checked" : "") " vui_autoUseGPTest_Popup x15 y" . yPos . " cWhite", Auto GPTest (s)
    yPos += 20
    Gui, GroupRerollSelect:Add, Edit, vui_TestTime_Popup w50 x15 y%yPos% h20 -E0x200 Background2A2A2A cWhite Center, % botConfig.get("TestTime")
    yPos += 35
    Gui, GroupRerollSelect:Add, Text, x15 y%yPos% cWhite, GP Test mode:
    yPos += 20
    gpTestModeChoose := botConfig.get("hasUnopenedPack") ? 2 : 1
    Gui, GroupRerollSelect:Add, DropDownList, vui_gpTestMode_Popup choose%gpTestModeChoose% gGroupRerollGpTestMode x15 y%yPos% w210 Background2A2A2A cWhite, Standard|Unopened Pack
    yPos += 30
    Gui, GroupRerollSelect:Add, Text, vui_gpTestWaitLabel x15 y%yPos% cWhite, GP Test Wait (s):
    yPos += 20
    Gui, GroupRerollSelect:Add, Edit, vui_gpTestWaitTime_Popup w50 x15 y%yPos% h20 -E0x200 Background2A2A2A cWhite Center, % botConfig.get("gpTestWaitTime")
    yPos += 30
    yPos += 40
    Gui, GroupRerollSelect:Add, Button, vui_GroupRerollApplyBtn x30 y%yPos% w90 h30 gApplyGroupRerollSettings, Apply
    Gui, GroupRerollSelect:Add, Button, vui_GroupRerollCancelBtn x130 y%yPos% w90 h30 gCancelGroupRerollSettings, Cancel
    GroupReroll_yBtnExpanded := yPos
    GroupReroll_yBtnCollapsed := GroupReroll_yBtnExpanded - 50
    yPos += 40

    Gui, GroupRerollSelect:Default
    if (botConfig.get("hasUnopenedPack")) {
        GuiControl, Hide, ui_gpTestWaitLabel
        GuiControl, Hide, ui_gpTestWaitTime_Popup
        GuiControl, Move, ui_GroupRerollApplyBtn, x30 y%GroupReroll_yBtnCollapsed%
        GuiControl, Move, ui_GroupRerollCancelBtn, x130 y%GroupReroll_yBtnCollapsed%
        groupRerollShowH := GroupReroll_yBtnCollapsed + 40
    } else
        groupRerollShowH := yPos
    Gui, GroupRerollSelect:Show, x%popupX% y%popupY% w250 h%groupRerollShowH%
return

GroupRerollGpTestMode:
    Gui, GroupRerollSelect:Default
    GuiControlGet, gpModeNow,, ui_gpTestMode_Popup
    isUnopened := (gpModeNow = "Unopened Pack")
    if (isUnopened) {
        GuiControl, Hide, ui_gpTestWaitLabel
        GuiControl, Hide, ui_gpTestWaitTime_Popup
        GuiControl, Move, ui_GroupRerollApplyBtn, x30 y%GroupReroll_yBtnCollapsed%
        GuiControl, Move, ui_GroupRerollCancelBtn, x130 y%GroupReroll_yBtnCollapsed%
        hNow := GroupReroll_yBtnCollapsed + 40
    } else {
        GuiControl, Show, ui_gpTestWaitLabel
        GuiControl, Show, ui_gpTestWaitTime_Popup
        GuiControl, Move, ui_GroupRerollApplyBtn, x30 y%GroupReroll_yBtnExpanded%
        GuiControl, Move, ui_GroupRerollCancelBtn, x130 y%GroupReroll_yBtnExpanded%
        hNow := GroupReroll_yBtnExpanded + 40
    }
    Gui, GroupRerollSelect:Show, w250 h%hNow%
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

CancelGroupRerollSettings:
    Gui, GroupRerollSelect:Destroy
return

; =================== UI - Save for Trade(New Window, Details) ===================
UpdateS4TButtonText() {
    global botConfig, dict

    if (!botConfig.get("s4tEnabled")) {
        Gui, Font, s8 cRed, Segoe UI
        GuiControl, Font, ui_S4TButton
        GuiControl,, ui_S4TButton, % dict["Txt_S4TDisabled"]
        return
    }

    enabledOptions := []
    if (botConfig.get("s4t1Star"))
        enabledOptions.Push("1★")
    if (botConfig.get("s4t4Dmnd"))
        enabledOptions.Push("4◆")
    if (botConfig.get("s4t3Dmnd"))
        enabledOptions.Push("3◆")
    if (botConfig.get("s4tTrainer"))
        enabledOptions.Push("Trainer")
    if (botConfig.get("s4tRainbow"))
        enabledOptions.Push("Rainbow")
    if (botConfig.get("s4tFullArt"))
        enabledOptions.Push("Full Art")
    if (botConfig.get("s4tCrown"))
        enabledOptions.Push("Crown")
    if (botConfig.get("s4tImmersive"))
        enabledOptions.Push("Immersive")
    if (botConfig.get("s4tShiny1Star"))
        enabledOptions.Push("Shiny1★")
    if (botConfig.get("s4tShiny2Star"))
        enabledOptions.Push("Shiny2★")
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

    Gui, Font, s8 cGreen, Segoe UI
    GuiControl, Font, ui_S4TButton
    GuiControl,, ui_S4TButton, %statusText%
}

ShowS4TSettings:
    HelpTT_DismissForClick()
    Gui, Submit, NoHide
    s4tPopupW := 285
    PTCGPB_PopupRightOfCtl("ui_S4TButton", s4tPopupW, 12, popupX, popupY)

    Gui, S4TSettingsSelect:Destroy
    Gui, S4TSettingsSelect:New, +ToolWindow -MaximizeBox -MinimizeBox +LastFound, Save for Trade Settings
    Gui, S4TSettingsSelect:Color, 1E1E1E, 333333
    Gui, S4TSettingsSelect:Font, s10 cWhite, Segoe UI

    sectionColor := "c4169E1"

    yPos := 15
    Gui, S4TSettingsSelect:Add, Checkbox, % (botConfig.get("s4tEnabled") ? "Checked" : "") " vui_s4tEnabled_Popup x15 y" . yPos . " cWhite", Enable S4T
    yPos += 25

    Gui, S4TSettingsSelect:Add, Checkbox, % (botConfig.get("s4t3Dmnd") ? "Checked" : "") " vui_s4t3Dmnd_Popup x15 y" . yPos . " " . sectionColor, ◆◆◆
    yPos += 18
    Gui, S4TSettingsSelect:Add, Checkbox, % (botConfig.get("s4t4Dmnd") ? "Checked" : "") " vui_s4t4Dmnd_Popup x15 y" . yPos . " " . sectionColor, ◆◆◆◆
    yPos += 18
    Gui, S4TSettingsSelect:Add, Checkbox, % (botConfig.get("s4t1Star") ? "Checked" : "") " vui_s4t1Star_Popup x15 y" . yPos . " " . sectionColor, ★
    yPos += 18
    Gui, S4TSettingsSelect:Add, Checkbox, % (botConfig.get("s4tShiny1Star") ? "Checked" : "") " vui_s4tShiny1Star_Popup x15 y" . yPos . " " . sectionColor, ★ Shiny
    yPos += 18
    Gui, S4TSettingsSelect:Add, Checkbox, % (botConfig.get("s4tTrainer") ? "Checked" : "") " vui_s4tTrainer_Popup x15 y" . yPos . " " . sectionColor, ★★ Trainer
    yPos += 18
    Gui, S4TSettingsSelect:Add, Checkbox, % (botConfig.get("s4tRainbow") ? "Checked" : "") " vui_s4tRainbow_Popup x15 y" . yPos . " " . sectionColor, ★★ Rainbow
    yPos += 18
    Gui, S4TSettingsSelect:Add, Checkbox, % (botConfig.get("s4tFullArt") ? "Checked" : "") " vui_s4tFullArt_Popup x15 y" . yPos . " " . sectionColor, ★★ Full Art
    yPos += 18
    Gui, S4TSettingsSelect:Add, Checkbox, % (botConfig.get("s4tShiny2Star") ? "Checked" : "") " vui_s4tShiny2Star_Popup x15 y" . yPos . " " . sectionColor, ★★ Shiny
    yPos += 18
    Gui, S4TSettingsSelect:Add, Checkbox, % (botConfig.get("s4tImmersive") ? "Checked" : "") " vui_s4tImmersive_Popup x15 y" . yPos . " " . sectionColor, Immersive
    yPos += 18
    Gui, S4TSettingsSelect:Add, Checkbox, % (botConfig.get("s4tCrown") ? "Checked" : "") " vui_s4tCrown_Popup x15 y" . yPos . " " . sectionColor, ♚ Crown Rare
    yPos += 18
    Gui, S4TSettingsSelect:Add, Checkbox, % (botConfig.get("s4tRGB") ? "Checked" : "") " vui_s4tRGB_Popup x15 y" . yPos . " " . sectionColor, RGB
    yPos += 18
    Gui, S4TSettingsSelect:Add, Checkbox, % (botConfig.get("s4tWishlist") ? "Checked" : "") " vui_s4tWishlist_Popup x15 y" . yPos . " " . sectionColor, Wishlist
    yPos += 25

    ; Wonderpick section
    Gui, S4TSettingsSelect:Add, Checkbox, % (botConfig.get("s4tWP") ? "Checked" : "") " vui_s4tWP_Popup x15 y" . yPos . " cWhite", % dict["Txt_s4tWP"]
    yPos += 20
    Gui, S4TSettingsSelect:Add, Text, x15 y%yPos% %sectionColor%, % dict["Txt_s4tWPMinCards"]
    Gui, S4TSettingsSelect:Add, Edit, cWhite w40 x135 y%yPos% h20 vui_s4tWPMinCards_Popup -E0x200 Background2A2A2A Center, % botConfig.get("s4tWPMinCards")
    yPos += 30
    if (botConfig.get("deleteMethod") != "Inject Wonderpick 96P+") {
        GuiControl, S4TSettingsSelect:Hide, ui_s4tWP_Popup
        GuiControl, S4TSettingsSelect:Hide, ui_s4tWPMinCardsText_Popup
        GuiControl, S4TSettingsSelect:Hide, ui_s4tWPMinCards_Popup
        yPos -= 50  ; Adjust yPos since we're hiding these controls
    }

    Gui, S4TSettingsSelect:Add, Checkbox, % (botConfig.get("s4tKeepSyntheticScreenshots") ? "Checked" : "") " vui_s4tKeepSyntheticScreenshots_Popup x15 y" . yPos . " " . sectionColor, Save Screenshots
    yPos += 20

    Gui, S4TSettingsSelect:Add, Checkbox, % (botConfig.get("s4tUseSyntheticScreenshots") ? "Checked" : "") " vui_s4tUseSyntheticScreenshots_Popup x15 y" . yPos . " " . sectionColor, Use Synthetic Screenshots where possible
    yPos += 20

    Gui, S4TSettingsSelect:Add, Checkbox, % (botConfig.get("ocrShinedust") ? "Checked" : "") " vui_ocrShinedust_Popup x15 y" . yPos . " " . sectionColor, Track Shinedust
    yPos += 25

    Gui, S4TSettingsSelect:Add, Button, x68 y%yPos% w70 h30 gApplyS4TSettings, Apply
    Gui, S4TSettingsSelect:Add, Button, x148 y%yPos% w70 h30 gCancelS4TSettings, Cancel
    yPos += 40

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
        Gui, Font, s8 cGray, Segoe UI
        GuiControl, Font, ui_ShareSettingsButton
        GuiControl,, ui_ShareSettingsButton, Inject 96P+ only
        return
    }

    statusText := "Collection Share: Off"
    if (ShareSettings_AnyEnabled())
        statusText := "Collection Share: On"
    Gui, Font, s7 cWhite, Segoe UI
    GuiControl, Font, ui_ShareSettingsButton
    GuiControl,, ui_ShareSettingsButton, %statusText%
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
    sharePopupW := 370
    PTCGPB_PopupRightOfCtl("ui_ShareSettingsButton", sharePopupW, 12, popupX, popupY)

    Gui, ShareSettingsSelect:Destroy
    Gui, ShareSettingsSelect:New, +ToolWindow -MaximizeBox -MinimizeBox +LastFound, Collection Share Settings
    Gui, ShareSettingsSelect:Color, 1E1E1E, 333333
    Gui, ShareSettingsSelect:Font, s10 cWhite, Segoe UI

    mainsUi := ui_Mains + 0
    if (mainsUi < 1) {
        MsgBox, 64, Collection Share, Daily collection share requires at least 1 Main instance.`n`nSet 'Mains' to 1 or more first.
        return
    }
    g_sharePopupMains := mainsUi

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

CancelShareSettings:
    Gui, ShareSettingsSelect:Destroy
return

; =================== UI - Tools and System Settings(New Window, Details) ===================
ShowToolsAndSystemSettings:
    HelpTT_DismissForClick()
    Gui, Submit, NoHide
    PTCGPB_PopupRightOfCtl(A_GuiControl, 410, 12, popupX, popupY)

    Gui, ToolsAndSystemSelect:Destroy
    Gui, ToolsAndSystemSelect:New, +ToolWindow -MaximizeBox -MinimizeBox +LastFound, Tools & System Settings
    Gui, ToolsAndSystemSelect:Color, 1E1E1E, 333333
    Gui, ToolsAndSystemSelect:Font, s10 cWhite, Segoe UI

    currentDeleteMethod := botConfig.get("deleteMethod")
    GuiControlGet, selectedDeleteMethod, 1:, ui_deleteMethod
    if (selectedDeleteMethod != "")
        currentDeleteMethod := selectedDeleteMethod

    col1X := 15
    col1W := 190
    yPos := 15
    leftStep := 24

    Gui, ToolsAndSystemSelect:Add, Checkbox, % (botConfig.get("showcaseEnabled") ? "Checked" : "") " vui_showcaseEnabled_Popup x" . col1X . " y" . yPos . " cWhite", 5x Showcase Likes
    yPos += leftStep
    Gui, ToolsAndSystemSelect:Add, Checkbox, % (botConfig.get("claimDailyMission") ? "Checked" : "") " vui_claimDailyMission_Popup x" . col1X . " y" . yPos . " cWhite", Claim Daily 4 Hourglasses
    yPos += leftStep
    Gui, ToolsAndSystemSelect:Add, Checkbox, % (botConfig.get("receiveGift") ? "Checked" : "") " vui_receiveGift_Popup x" . col1X . " y" . yPos . " cWhite", Receive Gift
    yPos += leftStep
    Gui, ToolsAndSystemSelect:Add, Checkbox, % (botConfig.get("slowMotion") ? "Checked" : "") " vui_slowMotion_Popup x" . col1X . " y" . yPos . " cWhite", No Speedmod Menu Clicks
    yPos += leftStep
    Gui, ToolsAndSystemSelect:Add, Checkbox, % (botConfig.get("useSoloIdsFile") ? "Checked" : "") " vui_UseSoloIdsFile_Popup x" . col1X . " y" . yPos . " cWhite", Use ids.txt in Solo Reroll
    yPos += leftStep
    if (currentDeleteMethod != "Create Bots (13P)") {
        Gui, ToolsAndSystemSelect:Add, Checkbox, % (botConfig.get("saveAccountFriendInfo") ? "Checked" : "") " vui_saveAccountFriendInfo_Popup x" . col1X . " y" . yPos . " cWhite", Save Name + Friend Code
        yPos += leftStep
    }
    Gui, ToolsAndSystemSelect:Add, Checkbox, % (botConfig.get("inDepthHistoryImport") ? "Checked" : "") " vui_inDepthHistoryImport_Popup x" . col1X . " y" . yPos . " w190 cWhite", In-Depth History import
    yPos += leftStep
    Gui, ToolsAndSystemSelect:Add, Checkbox, % (botConfig.get("claimSpecialPack") ? "Checked" : "") " vui_claimSpecialPack_Popup x" . col1X . " y" . yPos . " w190 cWhite", Claim Special Pack
    yPos += leftStep
    yPos += 31

    sectionColor := "cWhite"
    eventMissionBoxH := 164
    eventMissionBoxBottom := yPos + eventMissionBoxH
    Gui, ToolsAndSystemSelect:Add, GroupBox, x%col1X% y%yPos% w%col1W% h%eventMissionBoxH% %sectionColor%, Special Event Missions
    yPos += 20
    Gui, ToolsAndSystemSelect:Add, Button, x25 y%yPos% w170 h20 gOpenSpecialEventExtractor BackgroundTrans, Special Event Extractor
    yPos += 24
    Gui, ToolsAndSystemSelect:Add, Button, x25 y%yPos% w170 h20 gClearSpecialMissionHistory BackgroundTrans, Reset Claim Status
    yPos += 24
    Gui, ToolsAndSystemSelect:Add, Button, x25 y%yPos% w170 h20 gClearReceiveGiftHistory BackgroundTrans, Reset Receive Gift Status
    yPos += 24
    Gui, ToolsAndSystemSelect:Add, Button, x25 y%yPos% w170 h20 gClearPullHistory BackgroundTrans, Clear Pull History
    yPos += 24
    Gui, ToolsAndSystemSelect:Add, Checkbox, % (botConfig.get("claimSpecialMissions") ? "Checked" : "") " vui_claimSpecialMissions_Popup x25 y" . yPos . " cWhite", Claim Rewards
    yPos += 22
    Gui, ToolsAndSystemSelect:Add, Checkbox, % (botConfig.get("wonderpickForEventMissions") ? "Checked" : "") " vui_wonderpickForEventMissions_Popup x40 y" . yPos . " cWhite", Wonderpick

    col2X := 220
    col2W := 190
    yPos2 := 15
    sectionColor := "cWhite"

    Gui, ToolsAndSystemSelect:Add, Text, x%col2X% y%yPos2% %sectionColor%, % dict["Txt_Monitor"]
    yPos2 += 20
    SysGet, MonitorCount, MonitorCount
    MonitorOptions := ""
    Loop, %MonitorCount% {
        SysGet, MonitorName, MonitorName, %A_Index%
        SysGet, Monitor, Monitor, %A_Index%
        MonitorOptions .= (A_Index > 1 ? "|" : "") "" A_Index ": (" MonitorRight - MonitorLeft "x" MonitorBottom - MonitorTop ")"
    }
    SelectedMonitorIndex := RegExReplace(botConfig.get("SelectedMonitorIndex"), ":.*$")
    Gui, ToolsAndSystemSelect:Add, DropDownList, x%col2X% y%yPos2% w170 vui_SelectedMonitorIndex_Popup Choose%SelectedMonitorIndex% Background2A2A2A cWhite, %MonitorOptions%
    yPos2 += 30

    rowGapY := yPos2 + 2
    Gui, ToolsAndSystemSelect:Add, Text, x%col2X% y%rowGapY% %sectionColor%, % dict["Txt_RowGap"]
    Gui, ToolsAndSystemSelect:Add, Edit, vui_RowGap_Popup w25 x300 y%rowGapY% h20 -E0x200 Background2A2A2A cWhite Center, % botConfig.get("RowGap")
    yPos2 += 30

    startOffsetY := yPos2 + 2
    Gui, ToolsAndSystemSelect:Add, Text, x%col2X% y%startOffsetY% %sectionColor%, % dict["Txt_StartOffset"]
    Gui, ToolsAndSystemSelect:Add, Edit, vui_StartOffset_Popup w25 x300 y%startOffsetY% h20 -E0x200 Background2A2A2A cWhite Center, % botConfig.get("StartOffset")
    yPos2 += 30

    Gui, ToolsAndSystemSelect:Add, Text, x%col2X% y%yPos2% %sectionColor%, % dict["Txt_FolderPath"]
    yPos2 += 20
    mumuFolderPath := botConfig.get("folderPath")
    if(mumuFolderPath = "" || mumuFolderPath = "C:\Program Files\Netease"){
        detectedMuMuFolder := getMuMuFolderInConfig()
        if (detectedMuMuFolder != "") {
            mumuFolderPath := detectedMuMuFolder
            botConfig.set("folderPath", mumuFolderPath, "ToolsAndSystem")
        }
    }
    Gui, ToolsAndSystemSelect:Add, Edit, vui_folderPath_Popup w170 x%col2X% y%yPos2% h20 -E0x200 Background2A2A2A cWhite, % mumuFolderPath
    yPos2 += 30

    ocrTextY := yPos2 + 2
    Gui, ToolsAndSystemSelect:Add, Text, x%col2X% y%ocrTextY% %sectionColor%, OCR:
    ocrLanguageList := "en|zh|es|de|fr|ja|ru|pt|ko|it|tr|pl|nl|sv|ar|uk|id|vi|th|he|cs|no|da|fi|hu|el|zh-TW"
    defaultOcrLang := 1
    if (botConfig.get("ocrLanguage") != "") {
        index := 0
        Loop, Parse, ocrLanguageList, |
        {
            index++
            if (A_LoopField = botConfig.get("ocrLanguage")) {
                defaultOcrLang := index
                break
            }
        }
    }
    Gui, ToolsAndSystemSelect:Add, DropDownList, vui_ocrLanguage_Popup choose%defaultOcrLang% x255 y%yPos2% w40 Background2A2A2A cWhite, %ocrLanguageList%

    clientTextY := yPos2 + 2
    Gui, ToolsAndSystemSelect:Add, Text, x305 y%clientTextY% %sectionColor%, Client:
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
    Gui, ToolsAndSystemSelect:Add, DropDownList, vui_clientLanguage_Popup choose%defaultClientLang% x345 y%yPos2% w40 Background2A2A2A cWhite, %clientLanguageList%
    yPos2 += 30

    Gui, ToolsAndSystemSelect:Add, Text, x%col2X% y%yPos2% %sectionColor%, % dict["Txt_InstanceLaunchDelay"]
    Gui, ToolsAndSystemSelect:Add, Edit, vui_instanceLaunchDelay_Popup w30 x355 y%yPos2% h20 -E0x200 Background2A2A2A cWhite Center, % botConfig.get("instanceLaunchDelay")
    yPos2 += 30

    Gui, ToolsAndSystemSelect:Add, Text, x%col2X% y%yPos2% %sectionColor%, Stop Main before reset
    Gui, ToolsAndSystemSelect:Add, Edit, vui_stopBeforeDailyResetMin_Popup w30 x365 y%yPos2% h20 -E0x200 Background2A2A2A cWhite Center, % botConfig.get("stopBeforeDailyResetMin")
    yPos2 += 30

    Gui, ToolsAndSystemSelect:Add, Checkbox, % (botConfig.get("autoLaunchMonitor") ? "Checked" : "") " vui_autoLaunchMonitor_Popup x" . col2X . " y" . yPos2 . " " . sectionColor, % dict["Txt_autoLaunchMonitor"]
    yPos2 += 26
    Gui, ToolsAndSystemSelect:Add, Checkbox, % (botConfig.get("useFastScreenCapture") ? "Checked" : "") " vui_useFastScreenCapture_Popup x" . col2X . " y" . yPos2 . " " . sectionColor, % dict["Txt_useFastScreenCapture"]
    yPos2 += 26
    if (currentDeleteMethod != "Create Bots (13P)") {
        Gui, ToolsAndSystemSelect:Add, Checkbox, % (botConfig.get("startCockpitWithBot") ? "Checked" : "") " vui_startCockpitWithBot_Popup x" . col2X . " y" . yPos2 . " " . sectionColor, Auto-open Cockpit
        yPos2 += 26
    }
    Gui, ToolsAndSystemSelect:Add, Checkbox, % (botConfig.get("saveToGit") ? "Checked" : "") " vui_saveToGit_Popup gsaveToGit_Click x" . col2X . " y" . yPos2 . " " . sectionColor, Backup to Git
    yPos2 += 26
    Gui, ToolsAndSystemSelect:Add, Checkbox, % (botConfig.get("saveToDisk") ? "Checked" : "") " vui_saveToDisk_Popup gsaveToDisk_Click x" . col2X . " y" . yPos2 . " " . sectionColor, Backup to Disk
    yPos2 += 26
    Gui, ToolsAndSystemSelect:Font, s8 cWhite, Segoe UI
    Gui, ToolsAndSystemSelect:Add, Button, x%col2X% y%yPos2% w170 h20 gShowBackupSettings BackgroundTrans, Backup settings...
    yPos2 += 30
    Gui, ToolsAndSystemSelect:Font, s10 cWhite, Segoe UI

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
    Gui, ToolsAndSystemSelect:Add, Text, x%col2X% y%yPos2% %sectionColor%, Log Level
    Gui, ToolsAndSystemSelect:Add, DropDownList, vui_logLevel_Popup choose%logLevelChoose% x300 y%yPos2% w85 Background2A2A2A cWhite, error|warn|info|debug|trace
    yPos2 += 30

    uiLanguageList := "English|中文|日本語|Deutsch"
    defaultUiLang := 1
    Loop, Parse, uiLanguageList, |
    {
        if (A_LoopField = botConfig.get("BotLanguage")) {
            defaultUiLang := A_Index
            break
        }
    }
    Gui, ToolsAndSystemSelect:Add, Text, x%col2X% y%yPos2% %sectionColor%, UI Language
    Gui, ToolsAndSystemSelect:Add, DropDownList, vui_BotLanguage_Popup choose%defaultUiLang% x290 y%yPos2% w95 Background2A2A2A cWhite, %uiLanguageList%
    yPos2 += 40

    Gui, ToolsAndSystemSelect:Font, s8 cWhite, Segoe UI
    xmlDupY := yPos2 - 5
    Gui, ToolsAndSystemSelect:Add, Button, x%col2X% y%xmlDupY% w170 h20 gRunXMLDuplicateTool BackgroundTrans, XML Duplicate Remover
    yPos2 += 25
    xmlMgrY := yPos2 - 5
    Gui, ToolsAndSystemSelect:Add, Button, x%col2X% y%xmlMgrY% w170 h20 gRunXMLManagerTool BackgroundTrans, XML Account Manager
    yPos2 += 30

    versionMgrY := yPos2 - 5
    Gui, ToolsAndSystemSelect:Add, Button, x%col2X% y%versionMgrY% w170 h20 gShowVersionManager BackgroundTrans, Version Manager
    yPos2 += 25
    instanceMgrY := yPos2 - 5
    Gui, ToolsAndSystemSelect:Add, Button, x%col2X% y%instanceMgrY% w170 h20 gRunInstanceManager BackgroundTrans, Instance Manager
    yPos2 += 30

    Gui, ToolsAndSystemSelect:Font, s10 cWhite, Segoe UI

    finalY := (yPos2 > eventMissionBoxBottom ? yPos2 : eventMissionBoxBottom)
    buttonY := finalY + 15
    Gui, ToolsAndSystemSelect:Add, Button, x130 y%buttonY% w70 h30 gApplyToolsAndSystemSettings, Apply
    Gui, ToolsAndSystemSelect:Add, Button, x210 y%buttonY% w70 h30 gCancelToolsAndSystemSettings, Cancel
    finalY := buttonY + 45

    Gui, ToolsAndSystemSelect:Show, x%popupX% y%popupY% w410 h%finalY%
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
    botConfig.set("ocrLanguage", ui_ocrLanguage_Popup, "ToolsAndSystem")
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

CancelToolsAndSystemSettings:
    Gui, ToolsAndSystemSelect:Destroy
return

OpenSpecialEventExtractor:
    LogUserAction("Open special event extractor")
    extractorPath := A_ScriptDir . "\SpecialEvents\SpecialEventExtractor.ahk"
    if (FileExist(extractorPath)) {
        Run, %extractorPath%
    } else {
        MsgBox, 48, Special Event Extractor, % "SpecialEventExtractor.ahk not found at:`n" extractorPath
    }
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
    Gui, BackupSettings:Color, 1E1E1E, 333333
    Gui, BackupSettings:Font, s10 cWhite, Segoe UI

    y := 15
    Gui, BackupSettings:Add, Text, x20 y%y% cAAAAAA, Interval (minutes, shared by Git and Disk)
    y += 22
    Gui, BackupSettings:Add, Edit, vui_backupIntervalMinutes w60 x20 y%y% h22 -E0x200 Background2A2A2A cWhite Center, % botConfig.get("backupIntervalMinutes")
    y += 35

    Gui, BackupSettings:Add, Text, x20 y%y% cAAAAAA, Disk backup folder
    y += 22
    Gui, BackupSettings:Add, Edit, vui_diskBackupFolder w250 x20 y%y% h22 -E0x200 Background2A2A2A cWhite, % botConfig.get("diskBackupFolder")
    Gui, BackupSettings:Add, Button, x280 y%y% w70 h22 gBrowseDiskBackupFolder BackgroundTrans, Browse
    y += 35

    Gui, BackupSettings:Add, Text, x20 y%y% cAAAAAA, Include in backup (Git and Disk)
    y += 24
    Gui, BackupSettings:Add, Checkbox, % (GetBackupFlag(botConfig, "backupAccountsXml", 1) ? "Checked" : "") " vui_backupAccountsXml x20 y" . y . " cWhite", Accounts XML (Saved/*.xml)
    y += 24
    Gui, BackupSettings:Add, Checkbox, % (GetBackupFlag(botConfig, "backupAccountsJson", 1) ? "Checked" : "") " vui_backupAccountsJson x20 y" . y . " cWhite", Accounts JSON (Cards/accounts/*.json)
    y += 24
    Gui, BackupSettings:Add, Checkbox, % (GetBackupFlag(botConfig, "backupSettingsIni", 1) ? "Checked" : "") " vui_backupSettingsIni x20 y" . y . " cWhite", Settings.ini
    y += 24
    Gui, BackupSettings:Add, Checkbox, % (GetBackupFlag(botConfig, "backupShowcaseIds", 1) ? "Checked" : "") " vui_backupShowcaseIds x20 y" . y . " cWhite", showcase_ids.txt
    y += 24
    Gui, BackupSettings:Add, Checkbox, % (GetBackupFlag(botConfig, "backupManualVipIds", 1) ? "Checked" : "") " vui_backupManualVipIds x20 y" . y . " cWhite", manual_vip_ids.txt
    y += 24
    Gui, BackupSettings:Add, Checkbox, % (GetBackupFlag(botConfig, "backupFriendsGPTested", 1) ? "Checked" : "") " vui_backupFriendsGPTested x20 y" . y . " cWhite", FriendsGPTested_*.txt
    y += 24
    Gui, BackupSettings:Add, Checkbox, % (GetBackupFlag(botConfig, "backupSpecialEvents", 1) ? "Checked" : "") " vui_backupSpecialEvents x20 y" . y . " cWhite", SpecialEvents .sevt (Events + PastEvents)
    y += 35

    Gui, BackupSettings:Add, Button, x20 y%y% w100 h30 gBackupNow, Backup Now
    Gui, BackupSettings:Add, Button, x140 y%y% w70 h30 gApplyBackupSettings, Apply
    Gui, BackupSettings:Add, Button, x220 y%y% w70 h30 gCancelBackupSettings, Cancel
    y += 45

    WinGetPos, toolsX, toolsY, toolsW, toolsH, A
    if (toolsX = "") {
        Gui, BackupSettings:Show, w370 h%y%
    } else {
        bx := toolsX + 30
        by := toolsY + 30
        Gui, BackupSettings:Show, x%bx% y%by% w370 h%y%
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

    Progress, M B1 FS10 ZH12 FM10 WM700 W420 CW1E1E1E CTFFFFFF CB4AAE3A, Preparing backup..., Backup Now, Backup Now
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
    Gui, PullHistoryConfirm:Color, 1E1E1E, 333333
    Gui, PullHistoryConfirm:Font, s10 cWhite, Segoe UI
    warningText := "Clearing pull history removes all recorded pulls and resets the H flag. The history will be recovered on a new login.`n`nOnly use this when cards are missing from the card database. Traded cards and shared cards will be kept."
    Gui, PullHistoryConfirm:Add, Text, x15 y15 w450 h72 BackgroundTrans, %warningText%
    Gui, PullHistoryConfirm:Font, s9 cWhite, Segoe UI
    Gui, PullHistoryConfirm:Add, Button, x15 y98 w145 h28 gPullHistoryConfirmClearAll, Clear pull history
    Gui, PullHistoryConfirm:Add, Button, x170 y98 w185 h28 gPullHistoryConfirmFlagOnly, Only clear history flag
    Gui, PullHistoryConfirm:Add, Button, x365 y98 w100 h28 gPullHistoryConfirmCancel Default, Cancel
    Gui, PullHistoryConfirm:Show, w480 h141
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

    ; Battle Tutorial reads the mission list with RapidOCR. Without the engine
    ; every account fails and is retried forever, so refuse to start instead.
    if (botConfig.get("deleteMethod") = "Battle Tutorial" && !RapidOcr_EnsureInstalled()) {
        LogWarn("Start blocked: Battle Tutorial needs RapidOCR, which is not installed")
        MsgBox, 0x40010, RapidOCR Required, Battle Tutorial mode needs the RapidOCR engine, which is not installed.`n`nClick Start again to download it, or choose a different mode.
        return
    }

    confirmMsg :=dict["Confirm_SelectedMethod"] . botConfig.get("deleteMethod") . "`n"

    confirmMsg .= "Instances: " . botConfig.get("Instances")
    if (botConfig.get("runMain")) {
        confirmMsg .= " + " . botConfig.get("Mains") . " Main"
    }
    confirmMsg .= "`n"

    confirmMsg .= "`n" . dict["Confirm_SelectedPacks"] . "`n"

    For idx, value in botConfig.packSettings {
        packID := idx
        viewPackName := dict["Txt_" . packID] ? dict["Txt_" . packID] : packID
        if value
            confirmMsg .= "• " . viewPackName . "`n"
    }

    additionalSettings := ""
    if (botConfig.get("deleteMethod") == "Inject Wonderpick 96P+" && botConfig.get("packMethod"))
        additionalSettings .= dict["Confirm_1PackMethod"] . "`n"
    if (botConfig.get("openExtraPack"))
        additionalSettings .= dict["Confirm_openExtraPack"] . "`n"
    if (botConfig.get("spendHourGlass")) {
        additionalSettings .= dict["Confirm_SpendHourGlass"] . "`n"
        if (botConfig.get("deleteMethod") = "Inject 13P+" && botConfig.get("hourglassTenPackOpening"))
            additionalSettings .= "• " . dict["Txt_hourglassTenPackOpening"] . "`n"
        hgPackCount := botConfig.get("spendHourglassPackCount") + 0
        if (hgPackCount > 0)
            additionalSettings .= "• " . dict["Txt_spendHourglassPackCount"] . ": " . hgPackCount . "`n"
    }
    if (botConfig.get("claimSpecialMissions"))
        additionalSettings .= dict["Confirm_ClaimMissions"] . "`n"
    if (botConfig.get("showcaseEnabled"))
        additionalSettings .= "• Showcase Likes`n"
    if (botConfig.get("ocrShinedust") && botConfig.get("s4tEnabled"))
        additionalSettings .= "• Track Shinedust`n"
    if (InStr(botConfig.get("deleteMethod"), "Inject")) {
        if (botConfig.get("forceInjectAccounts"))
            additionalSettings .= "• Force inject accounts (once per account)`n"
        additionalSettings .= dict["Confirm_SortBy"] . " "
        if (botConfig.get("injectSortMethod") = "ModifiedAsc")
            additionalSettings .= "Oldest First`n"
        else if (botConfig.get("injectSortMethod") = "ModifiedDesc")
            additionalSettings .= "Newest First`n"
        else if (botConfig.get("injectSortMethod") = "PacksAsc")
            additionalSettings .= "Fewest Packs First`n"
        else if (botConfig.get("injectSortMethod") = "PacksDesc")
            additionalSettings .= "Most Packs First`n"
        else if (botConfig.get("injectSortMethod") = "LastLoginAsc")
            additionalSettings .= "Oldest Last Login`n"
    }

    if (additionalSettings != "") {
        confirmMsg .= "`n" . dict["Confirm_AdditionalSettings"] . "`n" . additionalSettings
    }

    cardDetection := ""
    if (botConfig.get("deleteMethod") = "Inject Wonderpick 96P+") {
        if (botConfig.get("FullArtCheck"))
            cardDetection .= dict["Confirm_SingleFullArt"] . "`n"
        if (botConfig.get("TrainerCheck"))
            cardDetection .= dict["Confirm_SingleTrainer"] . "`n"
        if (botConfig.get("RainbowCheck"))
            cardDetection .= dict["Confirm_SingleRainbow"] . "`n"
        if (botConfig.get("PseudoGodPack"))
            cardDetection .= dict["Confirm_Double2Star"] . "`n"
        if (botConfig.get("WishlistCheck"))
            cardDetection .= "• Wishlist 2★`n"
        if (botConfig.get("CrownCheck"))
            cardDetection .= dict["Confirm_SaveCrowns"] . "`n"
        if (botConfig.get("ShinyCheck"))
            cardDetection .= dict["Confirm_SaveShiny"] . "`n"
        if (botConfig.get("ImmersiveCheck"))
            cardDetection .= dict["Confirm_SaveImmersives"] . "`n"
        if (botConfig.get("InvalidCheck"))
            cardDetection .= dict["Confirm_IgnoreInvalid"] . "`n"

        if (cardDetection != "") {
            confirmMsg .= "`n" . dict["Confirm_CardDetection"] . "`n" . cardDetection
        }
    }

    if (botConfig.get("s4tEnabled")) {
        confirmMsg .= "`n" . dict["Confirm_SaveForTrade"] . ": " . dict["Confirm_Enabled"] . "`n"
        s4tSettings := ""
        if (botConfig.get("s4t1Star"))
            s4tSettings .= "• 1 Star`n"
        if (botConfig.get("s4t3Dmnd"))
            s4tSettings .= "• 3 Diamond`n"
        if (botConfig.get("s4t4Dmnd"))
            s4tSettings .= "• 4 Diamond`n"
        if (botConfig.get("s4tShiny1Star"))
            s4tSettings .= "• 1 Star Shiny`n"
        if (botConfig.get("s4tShiny2Star"))
            s4tSettings .= "• 2 Star Shiny`n"
        if (botConfig.get("s4tTrainer"))
            s4tSettings .= "• 2 Star Trainer`n"
        if (botConfig.get("s4tRainbow"))
            s4tSettings .= "• 2 Star Rainbow`n"
        if (botConfig.get("s4tFullArt"))
            s4tSettings .= "• 2 Star Full Art`n"
        if (botConfig.get("s4tImmersive"))
            s4tSettings .= "• Immersive`n"
        if (botConfig.get("s4tCrown"))
            s4tSettings .= "• Crown Rare`n"
        if (botConfig.get("s4tRGB"))
            s4tSettings .= "• RGB`n"
        if (botConfig.get("s4tWishlist"))
            s4tSettings .= "• Wishlist`n"
        if (botConfig.get("s4tWP"))
            s4tSettings .= "• " . dict["Confirm_WonderPick"] . " (" . botConfig.get("s4tWPMinCards") . " " . dict["Confirm_MinCards"] . ")`n"

        confirmMsg .= s4tSettings
    }

    if ((botConfig.get("s4tSendAccountXml") && botConfig.get("s4tEnabled")) || DiscordShouldSendAccountXml()) {
        confirmMsg .= "`n" . dict["Confirm_XMLWarning"] . "`n"
    }

    if (botConfig.get("deleteMethod") != "Inject Rewards") {
        confirmMsg .= "`n" . dict["Confirm_StartBot"]

        MsgBox, 4, Confirm Bot Settings, %confirmMsg%
        IfMsgBox, No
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
        Gui, InjectReqDlg:New, +AlwaysOnTop +ToolWindow -MaximizeBox -MinimizeBox +LastFound, Inject Rewards Options
        Gui, InjectReqDlg:Font, s9, Segoe UI
        Gui, InjectReqDlg:Add, Text, x12 y12 w285, Confirm the actions for 'Inject Rewards'. You can leave every option unchecked to only log in and out.
        Gui, InjectReqDlg:Add, Checkbox, x12 y60 vui_irSaveFC %irSaveFCChecked%, Save Name + Friend Code
        Gui, InjectReqDlg:Add, Checkbox, x12 y82 vui_irWP %irWPChecked%, Wonderpick
        Gui, InjectReqDlg:Add, Checkbox, x12 y104 vui_irDaily %irDailyChecked%, Claim Daily 4 Hourglasses
        Gui, InjectReqDlg:Add, Checkbox, x12 y126 vui_irClaim %irClaimChecked%, Claim Special Missions
        Gui, InjectReqDlg:Add, Checkbox, x12 y148 vui_irGift %irGiftChecked%, Receive Gift
        Gui, InjectReqDlg:Add, Checkbox, x12 y170 vui_irShinedust %irShinedustChecked%, Track Shinedust
        Gui, InjectReqDlg:Add, Checkbox, x12 y192 vui_irSpecialPack %irSpecialPackChecked%, Claim Special Pack
        Gui, InjectReqDlg:Add, Button, x12 y226 w80 h26 gInjectReqDlgOK Default, OK
        Gui, InjectReqDlg:Add, Button, x102 y226 w80 h26 gInjectReqDlgCancel, Cancel
        PTCGPB_PopupRightOfCtl("ui_StartBotButton", 310, 12, dlgX, dlgY)
        Gui, InjectReqDlg:Show, x%dlgX% y%dlgY% w310 h268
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
        Run, %launchAllFile%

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

                WinMove, %mainInstanceName%,, %x%, %y%, %scaleParam%, %rowHeight%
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

                WinMove, %windowTitle%,, %x%, %y%, %scaleParam%, %rowHeight%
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
    Menu, Tray, NoStandard
    if (g_botStarted)
        Menu, Tray, Add, Open Cockpit, OpenCockpit
    Menu, Tray, Add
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
        Run, %cockpitFile%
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
    RunWait, %Tool%
Return

RunXMLManagerTool:
    LogUserAction("Open XML manager")
    Tool := A_ScriptDir . "\Accounts\xmlManager.ahk"
    RunWait, %Tool%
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
    g_irDialogResult := "cancel"
    Gui, InjectReqDlg:Destroy
return

GuiClose:
    LogUserAction("Close PTCGPB")
    Gui, Submit, NoHide
    if (!SaveAllSettings())
        return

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
        Run, "%instanceManagerFile%"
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
    Gui, UpdateManager:Default
    notesRow := A_EventInfo
    if (!notesRow)
        notesRow := LV_GetNext()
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
    HelpTT_Add("ui_deleteMethod", "deleteMethod", "Bot mode:`n• Create Bots (13P): creates brand-new accounts, opens their packs and saves them as XML.`n• Inject 13P+: loads saved accounts, opens their available packs, then marks them as used.`n• Inject Wonderpick 96P+: loads accounts with at least 'Min Packs' packs, friends your Main(s) and opens packs for God Pack testing; unfriends at the end.`n• Inject Rewards: loads saved accounts only to claim rewards (event missions, gifts) without opening packs; accounts stay available for the other modes.`n• Rename Account: loads saved accounts, opens the profile and renames them using AccountName / usernames list; accounts stay available for the other modes.`n• Claim Shop Packs: loads saved accounts to claim the packs chosen under 'Select Pack' from the shop.")
    HelpTT_Add("ui_forceInjectAccounts", "forceInjectAccounts", "Overrides all normal injection conditions for each account once.`nAfter an account is injected, its FI metadata flag prevents another forced injection until you clear the force inject flags.")
    HelpTT_Add("ui_injectWonderpickMinPacks", "injectWonderpickMinPacks", "Minimum number of packs a saved account must have to be injected in Wonderpick mode (70-999, default 96).")
    HelpTT_Add("ui_packMethod", "packMethod", "When enabled, the bot opens packs one at a time, removing and re-adding friends between each pack.")
    HelpTT_Add("ui_openExtraPack", "openExtraPack", "When enabled, the bot opens one extra pack after the two free ones.")
    HelpTT_Add("ui_spendHourGlass", "spendHourGlass", "When enabled, the bot spends the account's hourglasses to open additional packs.")
    HelpTT_Add("ui_hourglassTenPackOpening", "hourglassTenPackOpening", "When enabled, the bot uses the 10-pack opening mode while spending hourglasses.")
    HelpTT_Add("ui_spendHourglassPackCount", "spendHourglassPackCount", "Number of packs to open when spending hourglasses.`n0 = open as many as the hourglasses allow.")
    HelpTT_Add("ui_SortByDropdown", "SortBy", "Order in which saved accounts are queued for injection (based on account metadata):`n• Oldest/Newest First: by the date the account last pulled a pack.`n• Fewest/Most Packs First: by the account's pack count.`n• Oldest Last Login: accounts not logged into for the longest time first.")
    HelpTT_Add("ui_AccountName", "AccountName", "Name prefix given to newly created bot accounts.")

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
    HelpTT_Add("ui_StartBotButton", "btn_start", "Saves all settings and starts the instance scripts.")
    HelpTT_Add(dict["btn_balance"], "btn_balance", "Redistributes saved account XML files evenly across the instance folders,`nso every instance has accounts to work on.")
    HelpTT_Add(dict["btn_mumu"], "btn_mumu", "Starts all MuMu Player instances.")
    HelpTT_Add(dict["btn_arrange"], "btn_arrange", "Arranges MuMu instance windows on the selected monitor using the column count on the left.")
    HelpTT_Add("Open Card Database", "OpenCardDatabase", "Opens the local card database dashboard (collection overview of saved accounts).")

    ; --- Main window: icons (Picture controls are keyed by their image path)
    HelpTT_Add(A_ScriptDir . "\GUI\Images\discord-icon.png", "discordIcon", "Opens the PTCGPB Discord server.")
    HelpTT_Add(A_ScriptDir . "\GUI\Images\help-icon.png", "helpIcon", "Opens the bundled user guide in your browser.")
    HelpTT_Add("ui_ToolsPicture", "toolsIcon", "Opens Tools && System settings:`nmonitor and MuMu options, OCR language, log level and extra tools.")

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
    HelpTT_Add("ui_ocrShinedust_Popup", "ocrShinedust", "When enabled, reads the account's shinedust amount via OCR and stores it in the account metadata.")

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
    HelpTT_Add("ui_receiveGift_Popup", "receiveGift", "When enabled, opens received gifts on each account.")
    HelpTT_Add("ui_slowMotion_Popup", "slowMotion", "When enabled, skips ModMenu speed buttons (1x/2x/3x). Use only if you run the game without speedModMenu.`nLeave off when the game is sped up with the ModMenu.")
    HelpTT_Add("ui_UseSoloIdsFile_Popup", "useSoloIdsFile", "When enabled, solo reroll instances add friends from ids.txt in the bot's folder`n(one 16-digit Friend ID per line) instead of only the Friend ID field.")
    HelpTT_Add("ui_saveAccountFriendInfo_Popup", "saveAccountFriendInfo", "When enabled, saves each account's in-game name and friend code into its metadata.")
    HelpTT_Add("ui_claimSpecialMissions_Popup", "claimSpecialMissions", "When enabled, claims the rewards of special event missions on each account.")
    HelpTT_Add("ui_wonderpickForEventMissions_Popup", "wonderpickForEventMissions", "When enabled, performs wonderpicks when an event mission requires them.")
    HelpTT_Add("ui_SelectedMonitorIndex_Popup", "SelectedMonitorIndex", "Monitor on which instance windows are arranged.")
    HelpTT_Add("ui_RowGap_Popup", "RowGap", "Vertical gap in pixels between rows of instance windows.")
    HelpTT_Add("ui_StartOffset_Popup", "StartOffset", "Horizontal offset in pixels applied to the start of every instance window (default 5).")
    HelpTT_Add("ui_folderPath_Popup", "folderPath", "MuMuPlayer installation folder. It is normally detected automatically from the current MuMuPlayer configuration.`nCommon location: C:\Program Files\Netease")
    HelpTT_Add("ui_ocrLanguage_Popup", "ocrLanguage", "Language used by OCR to read text in the game (set it as your Windows display language for best results).")
    HelpTT_Add("ui_clientLanguage_Popup", "clientLanguage", "Language your game client is set to.")
    HelpTT_Add("ui_instanceLaunchDelay_Popup", "instanceLaunchDelay", "Seconds to wait between launching one MuMu instance and the next.")
    HelpTT_Add("ui_stopBeforeDailyResetMin_Popup", "stopBeforeDailyResetMin", "Minutes before the daily reset (06:00 UTC) at which Main.ahk stops itself.`n0 or empty = disabled. Applies when Main is running; it checks continuously, no restart needed.")
    HelpTT_Add("ui_autoLaunchMonitor_Popup", "autoLaunchMonitor", "When enabled, opens the Monitor when the bot starts.`nThe Monitor watches all instances and restarts any that get stuck.")
    HelpTT_Add("ui_useFastScreenCapture_Popup", "useFastScreenCapture", "When enabled, image recognition reads only the needed part of the screen through RegionCap.dll.`nTurn it off if image recognition misbehaves; the bot then captures the whole window instead.`nIf RegionCap.dll is missing, the whole-window capture is used automatically.`nTakes effect when the bot is started.")
    HelpTT_Add("ui_startCockpitWithBot_Popup", "startCockpitWithBot", "When enabled, opens the Cockpit when the bot starts.`nThe Cockpit is a live dashboard with the status and metrics of all running instances.")
    HelpTT_Add("ui_saveToGit_Popup", "saveToGit", "When enabled, commits the selected backup categories to git on the shared backup interval (configured in Backup settings).")
    HelpTT_Add("ui_saveToDisk_Popup", "saveToDisk", "When enabled, copies the selected backup categories to the disk backup folder on the shared backup interval (configured in Backup settings).")
    HelpTT_Add("ui_backupIntervalMinutes", "backupIntervalMinutes", "Shared interval in minutes for Backup to Git and Backup to Disk. Minimum 5 minutes.")
    HelpTT_Add("ui_diskBackupFolder", "diskBackupFolder", "Destination folder for on-disk backups. Relative paths (Accounts, SpecialEvents, etc.) are preserved under this folder.")
    HelpTT_Add("ui_logLevel_Popup", "logLevel", "Verbosity of the log files: error < warn < info < debug < trace.`nUse 'info' normally; 'debug'/'trace' only when investigating problems.")

    ; --- Popup: Tools & System buttons (no v-variable, keyed by their text)
    HelpTT_Add("Special Event Extractor", "specialEventExtractor", "Opens a tool to capture a special event's missions from the game screen`nand save them as a .sevt file the bot uses to claim that event's rewards.")
    HelpTT_Add("Reset Claim Status", "resetClaimStatus", "Resets the special-mission claim history in account metadata,`nso the bot claims special missions again on every account.")
    HelpTT_Add("Reset Receive Gift Status", "resetReceiveGiftStatus", "Resets the Receive Gift history in account metadata,`nso the bot opens gifts again on every account.")
    HelpTT_Add("Clear Pull History", "clearPullHistory", "Opens reset options for pull history.`nYou can clear pulls and reset the history flag, or reset only the history flag while keeping existing pulls.`nOnly remove pulls when cards are missing in the card database; traded cards and shared cards are always kept.")
    HelpTT_Add("XML Duplicate Remover", "xmlDuplicateRemover", "Scans Accounts\Saved for duplicate account XMLs and removes them`n(keeps the copy with more packs or the older one).")
    HelpTT_Add("XML Account Manager", "xmlAccountManager", "Analyze, batch-rename, and separate saved account XMLs using JSON metadata.`nRename templates use packCount, flags, friend code, and more.")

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

HelpTT_OnMouseMove(wParam, lParam, msg, hwnd) {
    global g_HelpTT, g_HelpTT_Last, g_HelpTT_Visible
    ctrl := A_GuiControl
    if (ctrl = g_HelpTT_Last)
        return
    g_HelpTT_Last := ctrl
    if (g_HelpTT_Visible)
        HelpTT_HideWindow()
    SetTimer, HelpTT_Hide, Off
    if (ctrl != "" && g_HelpTT.HasKey(ctrl))
        SetTimer, HelpTT_Show, -500
    else
        SetTimer, HelpTT_Show, Off
}

HelpTT_OnLButtonDown(wParam, lParam, msg, hwnd) {
    HelpTT_DismissForClick()
}

HelpTT_Dismiss() {
    global g_HelpTT_Last
    SetTimer, HelpTT_Show, Off
    SetTimer, HelpTT_Hide, Off
    HelpTT_HideWindow()
    g_HelpTT_Last := ""
}

HelpTT_DismissForClick() {
    global g_HelpTT_Last
    clickedCtrl := A_GuiControl
    HelpTT_Dismiss()
    g_HelpTT_Last := clickedCtrl
}

HelpTT_Show:
    if (g_HelpTT_Last != "" && g_HelpTT.HasKey(g_HelpTT_Last)) {
        HelpTT_ShowWindow(g_HelpTT[g_HelpTT_Last])
        SetTimer, HelpTT_Hide, -15000
    }
return

HelpTT_Hide:
    HelpTT_HideWindow()
return

; Dark-themed tooltip window matching the app style: no focus stealing
; (WS_EX_NOACTIVATE) and click-through (WS_EX_TRANSPARENT).
HelpTT_ShowWindow(text) {
    global g_HelpTT_Visible

    hHelpTTWin := 0
    widthOpt := ""
    Loop, 2 {
        Gui, HelpTTWin:Destroy
        Gui, HelpTTWin:New, +AlwaysOnTop -Caption +ToolWindow +Border +HwndhHelpTTWin +E0x08000020
        Gui, HelpTTWin:Margin, 12, 9
        Gui, HelpTTWin:Color, 23272E
        Gui, HelpTTWin:Font, s9 cD8DEE9, Segoe UI
        Gui, HelpTTWin:Add, Text, BackgroundTrans %widthOpt%, %text%
        Gui, HelpTTWin:Show, Hide
        WinGetPos,,, ttW, ttH, ahk_id %hHelpTTWin%
        if (ttW <= 540 || widthOpt != "")
            break
        widthOpt := "w520" ; wrap overly wide tooltips on a second pass
    }

    ; Clamp to the work area of the monitor the mouse is on
    MouseGetPos, mx, my
    SysGet, monCount, MonitorCount
    waLeft := 0, waTop := 0, waRight := A_ScreenWidth, waBottom := A_ScreenHeight
    Loop, %monCount% {
        SysGet, wa, MonitorWorkArea, %A_Index%
        if (mx >= waLeft && mx <= waRight && my >= waTop && my <= waBottom)
            break
    }
    x := mx + 14
    y := my + 20
    if (x + ttW > waRight)
        x := waRight - ttW - 6
    if (y + ttH > waBottom)
        y := my - ttH - 12
    if (x < waLeft)
        x := waLeft + 6
    if (y < waTop)
        y := waTop + 6

    ; Rounded corners on Windows 11 (silently ignored on older systems)
    cornerPref := 3
    DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hHelpTTWin, "UInt", 33, "Int*", cornerPref, "UInt", 4)

    Gui, HelpTTWin:Show, x%x% y%y% NA
    WinSet, Transparent, 245, ahk_id %hHelpTTWin%
    g_HelpTT_Visible := 1
}

HelpTT_HideWindow() {
    global g_HelpTT_Visible
    Gui, HelpTTWin:Destroy
    g_HelpTT_Visible := 0
}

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
        Run, %resetListsPath%,, Hide UseErrorLevel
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

            Run, %Command%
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

        Run, %Command%
    }

    if(botConfig.get("autoLaunchMonitor")) {
        monitorFile := A_ScriptDir . "\Scripts\Include\Monitor.ahk"
        if(FileExist(monitorFile)) {
            Run, %monitorFile%
        }
    }

    ; Cockpit autostarts only in modes where it is applicable.
    if (botConfig.get("startCockpitWithBot") && botConfig.get("deleteMethod") != "Create Bots (13P)") {
        cockpitFile := A_ScriptDir . "\Scripts\Include\Cockpit\Cockpit.ahk"
        if(FileExist(cockpitFile)) {
            Run, %cockpitFile%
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

                Loop % botConfig.get("Instances") {
                    IniRead, value, HeartBeat.ini, HeartBeat, Instance%A_Index%
                    if(value)
                        Online.Push(1)
                    else
                        Online.Push(0)
                    IniWrite, 0, HeartBeat.ini, HeartBeat, Instance%A_Index%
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
                    IniRead, value, HeartBeat.ini, HeartBeat, Main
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
                    IniWrite, 0, HeartBeat.ini, HeartBeat, Main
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
    global botConfig, localVersion
        , ui_UpdateChannel, ui_AutomaticUpdateChecks
        , ui_UpdateReleaseList, ui_UpdateReleaseNotes
    channel := NormalizeUpdateChannel(botConfig.get("updateChannel"))
    channelChoice := (channel = "beta" ? 2 : 1)

    Gui, UpdateManager:Destroy
    Gui, UpdateManager:New, +ToolWindow -MaximizeBox -MinimizeBox, PTCGPB Version Manager
    Gui, UpdateManager:Color, 1E1E1E, 333333
    Gui, UpdateManager:Font, s10 cWhite, Segoe UI
    Gui, UpdateManager:Add, Text, x15 y15 w260, Installed version: %localVersion%
    Gui, UpdateManager:Add, Text, x15 y45, Release channel:
    Gui, UpdateManager:Add, DropDownList, x125 y42 w100 Choose%channelChoice% vui_UpdateChannel, stable|beta
    checkOptions := (botConfig.get("automaticUpdateChecks") ? "Checked " : "") . "vui_AutomaticUpdateChecks x245 y45 cWhite"
    Gui, UpdateManager:Add, Checkbox, %checkOptions%, Automatic notifications
    Gui, UpdateManager:Add, Button, x425 y40 w110 h25 gUpdateManagerRefresh, Save && Refresh
    Gui, UpdateManager:Add, ListView, x15 y80 w520 h250 vui_UpdateReleaseList gUpdateReleaseList AltSubmit -Multi, Version|Channel|Package|Published
    Gui, UpdateManager:Add, Text, x15 y340 w100, Release notes:
    Gui, UpdateManager:Add, Edit, x15 y360 w520 h90 vui_UpdateReleaseNotes ReadOnly -Wrap
    Gui, UpdateManager:Add, Button, x200 y465 w150 h30 gUpdateManagerInstall, Install selected
    Gui, UpdateManager:Show, w550 h510
    PopulateVersionManager(channel)
}

PopulateVersionManager(channel) {
    global g_UpdateReleases
    Gui, UpdateManager:Default
    LV_Delete()
    g_UpdateReleases := FetchReleaseCatalog(NormalizeUpdateChannel(channel), true)
    if (!IsObject(g_UpdateReleases)) {
        g_UpdateReleases := []
        return
    }
    for _, release in g_UpdateReleases
        LV_Add("", release.version, release.channel, release.packageType, release.published)
    LV_ModifyCol(1, 140)
    LV_ModifyCol(2, 70)
    LV_ModifyCol(3, 150)
    LV_ModifyCol(4, 120)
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
