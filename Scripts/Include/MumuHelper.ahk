;-------------------------------------------------------------------------------
; MumuHelper.ahk - MuMu Player helper functions
;-------------------------------------------------------------------------------

getMuMuFolderInConfig(){
    jsonPath := A_AppData . "\Netease\MuMuPlayerGlobal\install_config.json"

    if (!FileExist(jsonPath))
        return ""

    FileRead, jsonText, %jsonPath%

    if (RegExMatch(jsonText, "U)""install_dir""\s*:\s*""(.*)""", match)) {
        rawPath := match1
        fullPath := StrReplace(rawPath, "\\", "\")

        ;SplitPath, fullPath,, parentDir

        if (MuMuIsInstallFolder(fullPath)) {
            return fullPath
        }
    }

    return ""
}

MuMuIsInstallFolder(folderPath) {
    if (folderPath = "" || !InStr(FileExist(folderPath), "D"))
        return false

    return InStr(FileExist(folderPath . "\shell"), "D")
        || InStr(FileExist(folderPath . "\nx_main"), "D")
}

MuMuTryResolveFolder(baseFolder) {
    static subFolderList := ["", "MuMu", "MuMuPlayerGlobal-12.0", "MuMuPlayerGlobal", "MuMu Player 12", "MuMuPlayer-12.0", "MuMuPlayer", "MuMuPlayer-12", "MuMuPlayer12"]

    baseFolder := Trim(baseFolder, " `t`r`n""")
    baseFolder := RTrim(baseFolder, "\/")
    if (baseFolder = "")
        return ""

    For idx, value in subFolderList {
        mumuFolder := baseFolder . (value = "" ? "" : "\" . value)
        if (MuMuIsInstallFolder(mumuFolder))
            return mumuFolder
    }

    return ""
}

MuMuResolveFolder(baseFolder := "", useInstallConfig := true) {
    ; An explicitly configured path takes priority over auto-detection.
    mumuFolder := MuMuTryResolveFolder(baseFolder)
    if (mumuFolder != "")
        return mumuFolder

    if (useInstallConfig)
        return getMuMuFolderInConfig()

    return ""
}

getMuMuFolder() {
    global botConfig

    baseFolder := IsObject(botConfig) ? botConfig.get("folderPath") : ""
    mumuFolder := MuMuResolveFolder(baseFolder)
    if (mumuFolder != "")
        return mumuFolder

    MsgBox, 16, , Can't Find MuMu, try old MuMu installer in Discord #announcements, otherwise double check your folder path setting!`nDefault path is C:\Program Files\Netease
    return ""
}

MuMuFindAdbPath(targetDir, preferAndroid15 := false) {
    if (targetDir = "" || !InStr(FileExist(targetDir), "D"))
        return ""

    if (preferAndroid15) {
        android15Path := targetDir . "\nx_device\15.0\shell\adb.exe"
        if (FileExist(android15Path))
            return android15Path
    }

    rootPath := targetDir . "\adb.exe"
    if (FileExist(rootPath))
        return rootPath

    Loop, Files, %targetDir%\*, D
    {
        checkPath := A_LoopFileFullPath . "\adb.exe"
        if (FileExist(checkPath))
            return checkPath
    }

    return ""
}

MuMuIsV5() {
    mumuFolder := getMuMuFolder()
    return (mumuFolder != "" && InStr(FileExist(mumuFolder . "\nx_main"), "D"))
}

MuMuBias() {
    if(MuMuIsV5())
        return 0
    return -4
}

MuMuGetInstanceIndex(name) {
    static instanceIndexes := {}
    static instanceIndexesLoaded := false

    if (instanceIndexesLoaded)
        return instanceIndexes.HasKey(name) ? instanceIndexes[name] : ""

    output := MuMuManagerCommand("info -v all", true)
    if (output = "")
        return ""

    pos := 1
    while (foundPos := RegExMatch(output, "s)""([^""]+)""\s*:\s*\{(.*?)\}", match, pos)) {
        objectKey := match1
        objectBody := match2
        instanceName := MuMuJsonStringValue(objectBody, "name")
        if (instanceName != "" && !instanceIndexes.HasKey(instanceName))
            instanceIndexes[instanceName] := objectKey
        pos := foundPos + StrLen(match)
    }

    instanceIndexesLoaded := true
    return instanceIndexes.HasKey(name) ? instanceIndexes[name] : ""
}

MuMuSetSetting(instance, key, value) {
    name := getMuMuInstanceIndex(instance)
    return MuMuManagerCommand("setting -v " . MuMuQuoteArg(name) . " -k " . MuMuQuoteArg(key) . " -val " . MuMuQuoteArg(value))
}

MuMuFixRenderStrategy(instance) {
    MuMuSetSetting(instance, "renderer_strategy", "auto")
    Sleep, 100
}

MuMuDisableRoot(instance) {
    MuMuSetSetting(instance, "root_permission", "false")
    Sleep, 100
}

isAutoRender(instance) {
    name := getMuMuInstanceIndex(instance)
    if (name = "")
        return false

    output := MuMuCliCommand("setting -v " . MuMuQuoteArg(name) . " -k renderer_strategy", true)
    rendererStrategy := MuMuJsonStringValue(output, "renderer_strategy")
    if (rendererStrategy = "")
        return false
    if (rendererStrategy = "auto")
        return true

    MsgBox, 36, Graphics Setting, Current graphic settings might mess with image detection. Do you want to correct this setting?
    IfMsgBox, No
        return false

    MuMuFixRenderStrategy(instance)
    MsgBox, 64, Graphics Setting, The graphics setting was corrected. This instance needs to be restarted for the change to take effect.
    return true
}

getMuMuInstanceIndex(name) {
    return MuMuGetInstanceIndex(name)
}

MuMuManagerCommand(args, captureOutput := false) {
    mumuFolder := getMuMuFolder()
    if (mumuFolder = "")
        return ""

    managerPath := mumuFolder . "\shell\MuMuManager.exe"
    if (!FileExist(managerPath)) {
        managerPath := mumuFolder . "\nx_main\MuMuManager.exe"
        if (!FileExist(managerPath))
            return ""
    }

    command := """" . managerPath . """ " . args
    if (captureOutput && IsFunc("CmdRet"))
        return Func("CmdRet").Call(command)

    RunWait, %command%,, Hide
    return !ErrorLevel
}

MuMuCliCommand(args, captureOutput := false) {
    mumuFolder := getMuMuFolder()
    if (mumuFolder = "")
        return ""

    cliPath := mumuFolder . "\nx_main\mumu-cli.exe"
    if (!FileExist(cliPath)) {
        cliPath := mumuFolder . "\shell\mumu-cli.exe"
        if (!FileExist(cliPath))
            return ""
    }

    command := """" . cliPath . """ " . args
    if (captureOutput && IsFunc("CmdRet"))
        return Func("CmdRet").Call(command)

    RunWait, %command%,, Hide
    return !ErrorLevel
}

MuMuJsonStringValue(json, key) {
    needle := """" . key . """\s*:\s*""((?:[^""\\]|\\.)*)"""
    if (!RegExMatch(json, needle, match))
        return ""

    value := match1
    value := StrReplace(value, "\""", """")
    value := StrReplace(value, "\\", "\")
    value := StrReplace(value, "\/", "/")
    value := StrReplace(value, "\n", "`n")
    value := StrReplace(value, "\r", "`r")
    value := StrReplace(value, "\t", A_Tab)
    return value
}

MuMuQuoteArg(value) {
    return """" . value . """"
}

MuMu_ExecCapture(cmd) {
    if (IsFunc("CmdRet"))
        return Func("CmdRet").Call(cmd)
    outTmp := A_Temp . "\mumu_cmd_" . DllCall("GetCurrentProcessId") . "_" . A_TickCount . ".txt"
    if (FileExist(outTmp))
        FileDelete, %outTmp%
    fullCmd := cmd . " > """ . outTmp . """ 2>&1"
    RunWait, %A_ComSpec% /c "%fullCmd%", , Hide UseErrorLevel
    outText := ""
    if (FileExist(outTmp)) {
        FileRead, outText, *P65001 %outTmp%
        if (FileExist(outTmp))
            FileDelete, %outTmp%
    }
    return outText
}

MuMu_QueryOnlineAdbDevice(adbPath) {
    devOut := MuMu_ExecCapture("""" . adbPath . """ devices")
    Loop, Parse, devOut, `n, `r
    {
        line := Trim(A_LoopField)
        if (RegExMatch(line, "^(\S+)\s+device(\s|$)", m))
            return m1
    }
    return ""
}

MuMu_FindOnlineAdbSerial(adbPath, mumuFolder) {
    serial := MuMu_QueryOnlineAdbDevice(adbPath)
    if (serial != "")
        return serial

    runningEndpoints := []
    otherEndpoints := []
    seenEp := {}
    addEp := ""
    mgrOut := ""
    for _, sub in ["\nx_main\MuMuManager.exe", "\shell\MuMuManager.exe"] {
        candMgr := mumuFolder . sub
        if (FileExist(candMgr)) {
            mgrOut := MuMu_ExecCapture("""" . candMgr . """ info -v all")
            break
        }
    }

    if (mgrOut != "") {
        matchedBlocks := false
        pos := 1
        while (foundPos := RegExMatch(mgrOut, "s)""([^""]+)""\s*:\s*\{(.*?)\}", blk, pos)) {
            matchedBlocks := true
            objectBody := blk2
            if (RegExMatch(objectBody, """adb_port""\s*:\s*""?(\d+)""?", portMatch)) {
                port := portMatch1 + 0
                if (port > 0) {
                    host := RegExMatch(objectBody, """adb_host_ip""\s*:\s*""([^""]+)""", ipMatch) ? ipMatch1 : "127.0.0.1"
                    usePort := (host = "127.0.0.1" || host = "localhost") ? port : 5555
                    ep := host . ":" . usePort
                    if (!seenEp.HasKey(ep)) {
                        seenEp[ep] := true
                        isRunning := RegExMatch(objectBody, """is_(?:android|process)_started""\s*:\s*true")
                        if (isRunning)
                            runningEndpoints.Push(ep)
                        else
                            otherEndpoints.Push(ep)
                    }
                }
            }
            pos := foundPos + StrLen(blk)
        }
        if (!matchedBlocks && RegExMatch(mgrOut, """adb_port""\s*:\s*""?(\d+)""?", portMatch)) {
            port := portMatch1 + 0
            if (port > 0) {
                host := RegExMatch(mgrOut, """adb_host_ip""\s*:\s*""([^""]+)""", ipMatch) ? ipMatch1 : "127.0.0.1"
                usePort := (host = "127.0.0.1" || host = "localhost") ? port : 5555
                ep := host . ":" . usePort
                if (!seenEp.HasKey(ep)) {
                    seenEp[ep] := true
                    runningEndpoints.Push(ep)
                }
            }
        }
    }

    if (runningEndpoints.Length() = 0 && otherEndpoints.Length() = 0) {
        searchDirs := [mumuFolder . "\vms", mumuFolder . "\nx_device\15.0\vms"]
        for _, baseDir in searchDirs {
            if (!InStr(FileExist(baseDir), "D"))
                continue
            Loop, Files, %baseDir%\extra_config.json, FR
            {
                FileRead, cfgText, *P65001 %A_LoopFileFullPath%
                pos := 1
                while (p := RegExMatch(cfgText, """adb_(?:host_)?port""\s*:\s*""?(\d+)""?", pm, pos)) {
                    port := pm1 + 0
                    if (port > 0) {
                        ep := "127.0.0.1:" . port
                        if (!seenEp.HasKey(ep)) {
                            seenEp[ep] := true
                            otherEndpoints.Push(ep)
                        }
                    }
                    pos := p + StrLen(pm)
                }
            }
        }
    }

    for _, epList in [runningEndpoints, otherEndpoints] {
        for _, ep in epList {
            MuMu_ExecCapture("""" . adbPath . """ connect " . ep)
            serial := MuMu_QueryOnlineAdbDevice(adbPath)
            if (serial != "")
                return serial
        }
    }
    return MuMu_QueryOnlineAdbDevice(adbPath)
}

MuMu_EnsureAdbRoot(adbPath, serial) {
    if (serial = "")
        return false
    idOut := MuMu_ExecCapture("""" . adbPath . """ -s " . serial . " shell id")
    if (InStr(idOut, "uid=0("))
        return true

    MuMu_ExecCapture("""" . adbPath . """ -s " . serial . " root")
    Loop, 8 {
        Sleep, 350
        if (InStr(serial, ":"))
            MuMu_ExecCapture("""" . adbPath . """ connect " . serial)
        idOut := MuMu_ExecCapture("""" . adbPath . """ -s " . serial . " shell id")
        if (InStr(idOut, "uid=0("))
            return true
    }
    return false
}

MuMu_DownloadFileToPath(url, localPath) {
    proxyEnabled := 0
    proxyServer := ""
    try {
        RegRead, proxyEnabled, HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Internet Settings, ProxyEnable
        RegRead, proxyServer, HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Internet Settings, ProxyServer
    } catch {
        proxyEnabled := 0
        proxyServer := ""
    }

    try {
        whr := ComObjCreate("WinHttp.WinHttpRequest.5.1")
        if (proxyEnabled && proxyServer != "")
            whr.SetProxy(2, proxyServer)
        whr.SetTimeouts(10000, 10000, 30000, 120000)
        whr.Open("GET", url, false)
        whr.Send()
        if (whr.Status != 200)
            return false

        if (FileExist(localPath))
            FileDelete, %localPath%
        stream := ComObjCreate("ADODB.Stream")
        stream.Type := 1
        stream.Open()
        stream.Write(whr.ResponseBody)
        stream.SaveToFile(localPath, 2)
        stream.Close()
        return FileExist(localPath) ? true : false
    } catch {
        if (FileExist(localPath))
            FileDelete, %localPath%
        return false
    }
}

MuMu_ParseStandaloneInt(text) {
    Loop, Parse, text, `n, `r
    {
        line := Trim(A_LoopField)
        if (RegExMatch(line, "^\d+$"))
            return line + 0
    }
    return 0
}

; True when the given ptcgpb helper version is older than the minimum the bot
; needs. Raise the minimum here when a new helper release is required.
IsPtcgpbVersionOutdated(major, minor, patch) {
    minMajor := 0, minMinor := 15, minPatch := 0
    major += 0
    minor += 0
    patch += 0

    if (major != minMajor)
        return major < minMajor
    if (minor != minMinor)
        return minor < minMinor
    return patch < minPatch
}

; Ensures a current /data/ptcgp/ptcgpb exists on the target device, replacing
; outdated versions (used by manager GUIs before any bot worker has run).
MuMu_EnsurePtcgpbHelper(adbPath, serial) {
    if (adbPath = "" || serial = "")
        return false
    remotePath := "/data/ptcgp/ptcgpb"
    remoteTmp := "/data/ptcgp/ptcgpb.mgr.tmp"
    sdcardTmp := "/sdcard/ptcgpb-helper.mgr.tmp"
    minHelperSize := 2500000
    helperUrl := "https://leanny.github.io/ptcgpb-helper/ptcgpb-helper-android"

    MuMu_ExecCapture("""" . adbPath . """ -s " . serial . " shell mkdir -p /data/ptcgp")
    sizeOut := MuMu_ExecCapture("""" . adbPath . """ -s " . serial . " shell ""if [ -x " . remotePath . " ]; then wc -c < " . remotePath . "; else echo 0; fi""")
    remoteSize := MuMu_ParseStandaloneInt(sizeOut)
    if (remoteSize >= minHelperSize) {
        versionOut := MuMu_ExecCapture("""" . adbPath . """ -s " . serial . " shell " . remotePath . " --version")
        if (!RegExMatch(versionOut, "(\d+)\.(\d+)\.(\d+)", ver) || !IsPtcgpbVersionOutdated(ver1, ver2, ver3))
            return true
    }

    localTmp := A_Temp . "\ptcgpb-helper-android.mgr." . DllCall("GetCurrentProcessId") . "." . A_TickCount
    if (!MuMu_DownloadFileToPath(helperUrl, localTmp)) {
        if (FileExist(localTmp))
            FileDelete, %localTmp%
        return false
    }

    helperSize := 0
    if (FileExist(localTmp))
        FileGetSize, helperSize, %localTmp%
    if (helperSize < minHelperSize) {
        if (FileExist(localTmp))
            FileDelete, %localTmp%
        return false
    }

    pushCmd := """" . adbPath . """ -s " . serial . " push """ . localTmp . """ " . sdcardTmp
    RunWait, %pushCmd%, , Hide UseErrorLevel
    pushExit := ErrorLevel
    if (FileExist(localTmp))
        FileDelete, %localTmp%
    if (pushExit != 0)
        return false

    installShell := "cp " . sdcardTmp . " " . remoteTmp . " && chmod 755 " . remoteTmp . " && mv -f " . remoteTmp . " " . remotePath . " && rm -f " . sdcardTmp
    MuMu_ExecCapture("""" . adbPath . """ -s " . serial . " shell """ . installShell . """")
    verifyOut := MuMu_ExecCapture("""" . adbPath . """ -s " . serial . " shell ""if [ -x " . remotePath . " ]; then wc -c < " . remotePath . "; else echo 0; fi""")
    finalSize := MuMu_ParseStandaloneInt(verifyOut)
    return (finalSize >= minHelperSize)
}
