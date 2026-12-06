param(
    [int]$Port = 8081,
    [string]$Root = (Get-Location).Path,
    [switch]$LaunchDashboard,
    [switch]$Splash,
    # 0 = auto-pick a free ephemeral port (LaunchDashboard default path).
    [int]$SplashPort = 0,
    [int]$PrimaryPort = 0,
    [int]$LegacyPort = 0,
    [string]$HtmlVersion = "0",
    [int]$SplashTimeoutSec = 60
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

function Stop-DashboardPidFile([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return }
    try {
        $oldPid = 0
        [void][int]::TryParse(([string](Get-Content -LiteralPath $Path -Raw)).Trim(), [ref]$oldPid)
        if ($oldPid -gt 4) {
            Stop-Process -Id $oldPid -Force -ErrorAction SilentlyContinue
        }
    } catch {}
    Remove-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
}

function Wait-LocalPortOpen([int]$Port, [int]$TimeoutMs = 1500) {
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while ($sw.ElapsedMilliseconds -lt $TimeoutMs) {
        $client = $null
        try {
            $client = New-Object System.Net.Sockets.TcpClient
            $iar = $client.BeginConnect("127.0.0.1", $Port, $null, $null)
            if ($iar.AsyncWaitHandle.WaitOne(40) -and $client.Connected) {
                return $true
            }
        } catch {
        } finally {
            if ($client) { try { $client.Close() } catch {} }
        }
        Start-Sleep -Milliseconds 20
    }
    return $false
}

function Test-LocalPortFree([int]$Port) {
    $listener = $null
    try {
        $listener = New-Object System.Net.Sockets.TcpListener ([System.Net.IPAddress]::Loopback, $Port)
        $listener.Start()
        return $true
    } catch {
        return $false
    } finally {
        if ($listener) {
            try { $listener.Stop() } catch {}
        }
    }
}

function Get-FreeLocalPorts {
    param(
        [int]$Count = 3,
        [int]$MinPort = 49152,
        [int]$MaxPort = 65535,
        [int]$MaxAttempts = 80
    )

    $rng = New-Object System.Random
    $picked = New-Object "System.Collections.Generic.List[int]"
    $attempts = 0
    while ($picked.Count -lt $Count -and $attempts -lt $MaxAttempts) {
        $attempts++
        $candidate = $rng.Next($MinPort, $MaxPort + 1)
        if ($picked.Contains($candidate)) { continue }
        if (Test-LocalPortFree $candidate) {
            [void]$picked.Add($candidate)
        }
    }
    if ($picked.Count -lt $Count) {
        throw "Could not find $Count free local ports in $MinPort-$MaxPort"
    }
    return [int[]]$picked.ToArray()
}

function Read-DashboardPortsFile([string]$Path) {
    $result = @{
        primary = 0
        legacy = 0
        splash = 0
    }
    if (-not (Test-Path -LiteralPath $Path)) { return $result }
    try {
        foreach ($line in Get-Content -LiteralPath $Path) {
            if ($line -match '^\s*primary\s*=\s*(\d+)\s*$') {
                $result.primary = [int]$Matches[1]
            } elseif ($line -match '^\s*legacy\s*=\s*(\d+)\s*$') {
                $result.legacy = [int]$Matches[1]
            } elseif ($line -match '^\s*splash\s*=\s*(\d+)\s*$') {
                $result.splash = [int]$Matches[1]
            }
        }
    } catch {}
    return $result
}

function Write-DashboardPortsFile {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][int]$Primary,
        [Parameter(Mandatory = $true)][int]$Legacy,
        [Parameter(Mandatory = $true)][int]$Splash
    )
    $text = "primary=$Primary`nlegacy=$Legacy`nsplash=$Splash`n"
    [System.IO.File]::WriteAllText($Path, $text)
}

function Test-DashboardPing([int]$Port) {
    if ($Port -le 0) { return $false }
    $request = $null
    $response = $null
    try {
        $request = [System.Net.HttpWebRequest]::Create("http://127.0.0.1:$Port/__dashboard/ping")
        $request.Method = "GET"
        $request.Timeout = 800
        $request.ReadWriteTimeout = 800
        $request.Proxy = $null
        $request.KeepAlive = $false
        $request.CachePolicy = New-Object System.Net.Cache.RequestCachePolicy ([System.Net.Cache.RequestCacheLevel]::NoCacheNoStore)
        $response = $request.GetResponse()
        $code = [int]$response.StatusCode
        return ($code -eq 204 -or ($code -ge 200 -and $code -lt 300))
    } catch {
        return $false
    } finally {
        if ($response) { try { $response.Close() } catch {} }
    }
}

function Get-DashboardPageUrl([int]$Port, [string]$HtmlVersion) {
    return ("http://127.0.0.1:{0}/Accounts/Cards/card_database.html?v={1}" -f $Port, $HtmlVersion)
}

if ($LaunchDashboard) {
    $resolvedRoot = [System.IO.Path]::GetFullPath($Root)
    $cardsDir = Join-Path $resolvedRoot "Accounts\Cards"
    $serverScript = $MyInvocation.MyCommand.Path
    $serverPidPath = Join-Path $cardsDir ".dashboard_server.pid"
    $splashPidPath = Join-Path $cardsDir ".dashboard_splash.pid"
    $portsPath = Join-Path $cardsDir ".dashboard_ports.txt"
    $cardDbExe = Join-Path $resolvedRoot "Helper\carddb.exe"

    # Reuse a live dashboard only when the full stack is healthy.
    # carddb primary can ping while legacy is dead; ui-prefs and other APIs then 500.
    $cached = Read-DashboardPortsFile $portsPath
    $primaryOk = Test-DashboardPing $cached.primary
    $legacyOk = Test-DashboardPing $cached.legacy
    $hasCardDb = Test-Path -LiteralPath $cardDbExe -PathType Leaf
    if ($hasCardDb) {
        if ($primaryOk -and $legacyOk) {
            Start-Process (Get-DashboardPageUrl $cached.primary $HtmlVersion) | Out-Null
            return
        }
    } else {
        if ($primaryOk) {
            Start-Process (Get-DashboardPageUrl $cached.primary $HtmlVersion) | Out-Null
            return
        }
        if ($legacyOk) {
            Start-Process (Get-DashboardPageUrl $cached.legacy $HtmlVersion) | Out-Null
            return
        }
    }

    # Cache miss / dead server: stop only our previous launcher PIDs (no fixed-port kills).
    Stop-DashboardPidFile $splashPidPath
    Stop-DashboardPidFile $serverPidPath
    Get-Process -Name carddb -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    if (Get-Process -Name carddb -ErrorAction SilentlyContinue) {
        # Some sessions deny Stop-Process; taskkill is best-effort so a new port bind can proceed.
        Start-Process -FilePath "taskkill.exe" -ArgumentList @("/F", "/IM", "carddb.exe") -WindowStyle Hidden -Wait -ErrorAction SilentlyContinue | Out-Null
    }

    if ($PrimaryPort -gt 0 -and $LegacyPort -gt 0 -and $SplashPort -gt 0) {
        # Explicit ports kept for debugging / manual override.
        if (-not (Test-LocalPortFree $PrimaryPort)) { throw "PrimaryPort $PrimaryPort is not free" }
        if (-not (Test-LocalPortFree $LegacyPort)) { throw "LegacyPort $LegacyPort is not free" }
        if (-not (Test-LocalPortFree $SplashPort)) { throw "SplashPort $SplashPort is not free" }
        $explicitPorts = @($PrimaryPort, $LegacyPort, $SplashPort)
        if (($explicitPorts | Select-Object -Unique).Count -lt 3) {
            throw "PrimaryPort, LegacyPort, and SplashPort must be distinct"
        }
    } else {
        $freePorts = @(Get-FreeLocalPorts -Count 3)
        $PrimaryPort = [int]$freePorts[0]
        $LegacyPort = [int]$freePorts[1]
        $SplashPort = [int]$freePorts[2]
    }

    Write-DashboardPortsFile -Path $portsPath -Primary $PrimaryPort -Legacy $LegacyPort -Splash $SplashPort

    Start-Process -FilePath "powershell.exe" -WorkingDirectory $cardsDir -WindowStyle Hidden -ArgumentList @(
        "-NoProfile",
        "-ExecutionPolicy", "Bypass",
        "-File", $serverScript,
        "-Splash",
        "-Root", $resolvedRoot,
        "-SplashPort", "$SplashPort",
        "-PrimaryPort", "$PrimaryPort",
        "-LegacyPort", "$LegacyPort",
        "-HtmlVersion", "$HtmlVersion"
    ) | Out-Null

    [void](Wait-LocalPortOpen -Port $SplashPort -TimeoutMs 1500)
    Start-Process ("http://127.0.0.1:{0}/?t={1}" -f $SplashPort, [Environment]::TickCount) | Out-Null

    Start-Process -FilePath "powershell.exe" -WorkingDirectory $resolvedRoot -WindowStyle Hidden -ArgumentList @(
        "-NoProfile",
        "-ExecutionPolicy", "Bypass",
        "-File", $serverScript,
        "-Port", "$LegacyPort",
        "-Root", $resolvedRoot
    ) | Out-Null

    if (Test-Path -LiteralPath $cardDbExe) {
        Start-Process -FilePath $cardDbExe -WorkingDirectory $resolvedRoot -WindowStyle Hidden -ArgumentList @(
            "--root", $resolvedRoot,
            "serve",
            "--port", "$PrimaryPort",
            "--legacy-port", "$LegacyPort"
        ) | Out-Null
    }
    return
}

if ($Splash) {
    $splashRoot = if ($PSBoundParameters.ContainsKey("Root")) {
        [System.IO.Path]::GetFullPath($Root)
    } else {
        [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot "..\.."))
    }
    $splashPidPath = Join-Path $splashRoot "Accounts\Cards\.dashboard_splash.pid"
    try {
        [System.IO.File]::WriteAllText($splashPidPath, [string]$PID)
    } catch {}

    $targetPath = "/Accounts/Cards/card_database.html?v=$HtmlVersion"
    $targetJson = ($targetPath | ConvertTo-Json)
    # Keep splash HTML ASCII-only so Windows PowerShell file encoding cannot mojibake it.
    $html = '<!doctype html><html lang="en"><head><meta charset="utf-8"/><meta name="viewport" content="width=device-width,initial-scale=1"/><title>Loading Card Database</title><style>'
    $html += 'body{margin:0;min-height:100vh;display:grid;place-items:center;font:600 15px/1.45 Segoe UI,sans-serif;color:#edf2ff;background:radial-gradient(1200px 600px at 20% -10%,rgba(142,180,255,.18),transparent),radial-gradient(900px 500px at 90% 10%,rgba(176,240,208,.12),transparent),#0b1020}'
    $html += '.panel{width:min(420px,92vw);padding:28px 26px;border:1px solid #2c385d;border-radius:18px;background:linear-gradient(180deg,rgba(255,255,255,.055),rgba(255,255,255,.02)),#121a2f;box-shadow:0 14px 40px rgba(0,0,0,.28)}'
    $html += 'h1{margin:0 0 8px;font-size:1.15rem}p{margin:0;color:#aeb9d4;font-weight:600}'
    $html += '.bar{margin-top:18px;height:6px;border-radius:999px;background:rgba(255,255,255,.08);overflow:hidden}'
    $html += '.fill{height:100%;width:30%;border-radius:inherit;background:linear-gradient(90deg,#8eb4ff,#b0f0d0);animation:slide 1.2s ease-in-out infinite}'
    $html += '@keyframes slide{0%{transform:translateX(-60%)}100%{transform:translateX(280%)}}</style></head><body>'
    $html += '<div class="panel"><h1>Loading Card Database</h1><p id="m">Starting dashboard server...</p>'
    $html += '<div class="bar" aria-hidden="true"><div class="fill"></div></div></div><script>'
    $html += 'const primary=' + $PrimaryPort + ';const legacy=' + $LegacyPort + ';const targetPath=' + $targetJson + ';'
    $html += 'const preferUntil=Date.now()+20000;const deadline=Date.now()+45000;const m=document.getElementById("m");'
    $html += 'async function probe(port){const bases=["http://127.0.0.1:"+port,"http://localhost:"+port];for(const base of bases){try{const ping=await fetch(base+"/__dashboard/ping",{cache:"no-store"});if(ping.status===204||ping.ok)return base+targetPath;}catch(_){}try{const page=await fetch(base+targetPath,{cache:"no-store"});if(page.ok)return page.url||(base+targetPath);}catch(_){}try{const root=await fetch(base+"/",{cache:"no-store"});if(root.ok)return base+targetPath;}catch(_){}}return null;}'
    $html += '(async()=>{let n=0;while(Date.now()<deadline){n+=1;m.textContent="Starting dashboard server... ("+n+")";let url=await probe(primary);if(!url&&Date.now()>=preferUntil)url=await probe(legacy);if(url){m.textContent="Server ready - opening dashboard...";location.replace(url);return;}await new Promise(r=>setTimeout(r,400));}m.textContent="Server did not start in time. Retry Open Card Database.";})();'
    $html += '</script></body></html>'

    $listener = New-Object System.Net.HttpListener
    $listener.Prefixes.Add("http://127.0.0.1:$SplashPort/")
    $listener.Start()
    $utf8 = New-Object System.Text.UTF8Encoding $false
    $bytes = $utf8.GetBytes($html)
    $deadline = (Get-Date).AddSeconds([Math]::Max(15, $SplashTimeoutSec))
    try {
        while ((Get-Date) -lt $deadline -and $listener.IsListening) {
            $task = $listener.GetContextAsync()
            while (-not $task.AsyncWaitHandle.WaitOne(500)) {
                if ((Get-Date) -ge $deadline) { break }
            }
            if (-not $task.IsCompleted) { break }
            $ctx = $task.Result
            $res = $ctx.Response
            $res.StatusCode = 200
            $res.ContentType = "text/html; charset=utf-8"
            $res.Headers["Cache-Control"] = "no-store, no-cache, must-revalidate"
            $res.Headers["Pragma"] = "no-cache"
            $res.ContentLength64 = $bytes.Length
            $res.OutputStream.Write($bytes, 0, $bytes.Length)
            $res.OutputStream.Close()
        }
    } finally {
        try { $listener.Stop() } catch {}
        try { $listener.Close() } catch {}
    }
    return
}
$script:AccountJsonSerializer = $null

$resolvedRoot = [System.IO.Path]::GetFullPath($Root)
if (-not (Test-Path -LiteralPath $resolvedRoot -PathType Container)) {
    throw "Root path not found: $resolvedRoot"
}
$serverPidPath = Join-Path $resolvedRoot "Accounts\Cards\.dashboard_server.pid"
[System.IO.File]::WriteAllText($serverPidPath, [string]$PID)

$defaultDocument = "Accounts/Cards/card_database.html"
$shutdownAt = $null

$mimeMap = @{
    ".html" = "text/html; charset=utf-8"
    ".htm" = "text/html; charset=utf-8"
    ".css" = "text/css; charset=utf-8"
    ".js" = "application/javascript; charset=utf-8"
    ".json" = "application/json; charset=utf-8"
    ".csv" = "text/csv; charset=utf-8"
    ".txt" = "text/plain; charset=utf-8"
    ".xml" = "application/xml; charset=utf-8"
    ".png" = "image/png"
    ".jpg" = "image/jpeg"
    ".jpeg" = "image/jpeg"
    ".gif" = "image/gif"
    ".webp" = "image/webp"
    ".svg" = "image/svg+xml"
    ".ico" = "image/x-icon"
    ".woff" = "font/woff"
    ".woff2" = "font/woff2"
}

function Write-TextResponse {
    param(
        [Parameter(Mandatory = $true)]$Context,
        [int]$StatusCode,
        [string]$Body,
        [string]$ContentType = "text/plain; charset=utf-8"
    )

    $bytes = [System.Text.Encoding]::UTF8.GetBytes($Body)
    $response = $Context.Response
    $response.StatusCode = $StatusCode
    $response.ContentType = $ContentType
    $response.ContentLength64 = $bytes.Length
    $response.OutputStream.Write($bytes, 0, $bytes.Length)
    $response.OutputStream.Close()
}

function Write-JsonResponse {
    param(
        [Parameter(Mandatory = $true)]$Context,
        [int]$StatusCode,
        $Payload,
        [int]$Depth = 6
    )
    $json = $Payload | ConvertTo-Json -Depth $Depth -Compress
    Write-TextResponse -Context $Context -StatusCode $StatusCode -Body $json -ContentType "application/json; charset=utf-8"
}

function Write-BytesResponse {
    param(
        [Parameter(Mandatory = $true)]$Context,
        [int]$StatusCode,
        [byte[]]$Bytes,
        [string]$ContentType = "application/octet-stream"
    )

    $response = $Context.Response
    $response.StatusCode = $StatusCode
    $response.ContentType = $ContentType
    $response.ContentLength64 = $Bytes.Length
    $response.OutputStream.Write($Bytes, 0, $Bytes.Length)
    $response.OutputStream.Close()
}

function Write-Utf8File {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Text
    )

    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $Text, $utf8NoBom)
}

function Read-RequestBody {
    param([Parameter(Mandatory = $true)]$Context)
    # Always decode as UTF-8: HttpListener.ContentEncoding falls back to Windows-1252
    # when the request's Content-Type has no charset, which mangles curly apostrophes
    # and other non-ASCII chars in JSON payloads.
    $reader = New-Object System.IO.StreamReader($Context.Request.InputStream, [System.Text.Encoding]::UTF8)
    try { return $reader.ReadToEnd() } finally { $reader.Dispose() }
}

function Get-JsonPayloadProperty {
    param(
        $Payload,
        [Parameter(Mandatory = $true)][string]$Name
    )
    if ($null -eq $Payload) { return $null }
    $prop = $Payload.PSObject.Properties[$Name]
    if ($prop) { return $prop.Value }
    return $null
}

function Get-XmlDeviceAccount {
    param([Parameter(Mandatory = $true)][string]$XmlPath)

    if (-not (Test-Path -LiteralPath $XmlPath -PathType Leaf)) { return "" }
    try {
        $content = [System.IO.File]::ReadAllText($XmlPath)
    } catch {
        return ""
    }
    $match = [regex]::Match($content, '<string\s+name=["'']deviceAccount["'']>([^<]+)</string>', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
    if (-not $match.Success) { return "" }
    return $match.Groups[1].Value.Trim()
}

function Find-AccountXml {
    param(
        [Parameter(Mandatory = $true)][string]$Account,
        [string]$FileName
    )
    $savedRoot = Join-Path $resolvedRoot "Accounts\Saved"
    if (-not (Test-Path -LiteralPath $savedRoot -PathType Container)) { return $null }

    if (-not [string]::IsNullOrWhiteSpace($FileName)) {
        # Reject anything that looks like a path traversal attempt before any IO.
        if ($FileName -match "[\\/:*?""<>|]" -or $FileName -match "\.\.") { return $null }

        # Strip a trailing .xml so we can build wildcard patterns either way.
        $stem = $FileName
        if ($stem -match "\.xml$") { $stem = $stem.Substring(0, $stem.Length - 4) }
        if (-not [string]::IsNullOrWhiteSpace($stem)) {
            $exactName = "$stem.xml"
            $wildcardName = "*$stem*.xml"

            # Helper: prefer exact match, otherwise the most recently modified wildcard hit.
            $resolveIn = {
                param($root)
                if (-not (Test-Path -LiteralPath $root -PathType Container)) { return $null }
                $exact = Get-ChildItem -LiteralPath $root -Recurse -Filter $exactName -File -ErrorAction SilentlyContinue | Select-Object -First 1
                if ($exact) { return $exact.FullName }
                $fuzzy = Get-ChildItem -LiteralPath $root -Recurse -Filter $wildcardName -File -ErrorAction SilentlyContinue |
                    Sort-Object LastWriteTime -Descending |
                    Select-Object -First 1
                if ($fuzzy) { return $fuzzy.FullName }
                return $null
            }

            # Prefer the device-specific subfolder when the account looks like a folder name.
            if ($Account -match "^[A-Za-z0-9_-]{1,32}$") {
                $preferredDir = Join-Path $savedRoot $Account
                $hit = & $resolveIn $preferredDir
                if ($hit) { return $hit }
            }

            # Fallback: search the entire Saved tree by filename.
            $hit = & $resolveIn $savedRoot
            if ($hit) { return $hit }
        }
    }

    if ([string]::IsNullOrWhiteSpace($Account)) { return $null }

    # Final fallback: inspect XML contents and match the embedded deviceAccount.
    $contentMatch = Get-ChildItem -LiteralPath $savedRoot -Recurse -Filter "*.xml" -File -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending |
        Where-Object { (Get-XmlDeviceAccount -XmlPath $_.FullName) -eq $Account } |
        Select-Object -First 1
    if ($contentMatch) { return $contentMatch.FullName }

    return $null
}

function Update-InjectIni {
    param(
        [Parameter(Mandatory = $true)][string]$IniPath,
        [Parameter(Mandatory = $true)][hashtable]$UserSettings
    )
    # The .ahk reads via IniRead which expects UTF-16 LE BOM (current format).
    $existing = @()
    if (Test-Path -LiteralPath $IniPath -PathType Leaf) {
        $existing = [System.IO.File]::ReadAllLines($IniPath, [System.Text.Encoding]::Unicode)
    }

    $output = New-Object System.Collections.Generic.List[string]
    $currentSection = ""
    $remaining = @{}
    foreach ($k in $UserSettings.Keys) { $remaining[$k] = $true }
    $userSettingsSeen = $false

    foreach ($line in $existing) {
        if ($line -match '^\s*\[(.+)\]\s*$') {
            # Before leaving [UserSettings], flush any keys we did not encounter.
            if ($currentSection -eq "UserSettings") {
                foreach ($k in @($remaining.Keys)) {
                    if ($remaining[$k]) {
                        $output.Add("$k=$($UserSettings[$k])")
                        $remaining[$k] = $false
                    }
                }
            }
            $currentSection = $matches[1]
            if ($currentSection -eq "UserSettings") { $userSettingsSeen = $true }
            $output.Add($line)
            continue
        }

        if ($currentSection -eq "UserSettings" -and $line -match '^\s*([^=;\s][^=]*?)\s*=') {
            $key = $matches[1]
            if ($UserSettings.ContainsKey($key)) {
                $output.Add("$key=$($UserSettings[$key])")
                $remaining[$key] = $false
                continue
            }
        }

        $output.Add($line)
    }

    # Flush any keys still missing.
    if (-not $userSettingsSeen) {
        $output.Add("[UserSettings]")
    }
    foreach ($k in @($remaining.Keys)) {
        if ($remaining[$k]) {
            $output.Add("$k=$($UserSettings[$k])")
        }
    }

    # Preserve UTF-16 LE with BOM (matches what AHK IniRead expects on the existing file).
    $encoding = New-Object System.Text.UnicodeEncoding($false, $true)
    [System.IO.File]::WriteAllLines($IniPath, $output, $encoding)
}

function Normalize-InjectExtraFriendIdsText {
    param([AllowNull()][AllowEmptyString()][string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return "" }
    $t = [string]$Text
    $t = $t -replace "[\r\n\t]+", ","
    $t = $t -replace "\|", ","
    $t = $t -replace ",+", ","
    $t = $t.Trim().Trim(",").Trim()
    $parts = @(
        $t.Split(",") |
            ForEach-Object { $_.Trim() } |
            Where-Object { $_ -ne "" } |
            ForEach-Object { $_ -replace "[=\[\]\r\n]", "" } |
            Where-Object { $_ -match '^\d{16}$' }
    )
    if ($parts.Count -eq 0) { return "" }
    return ($parts -join ",")
}


function Get-InjectFriendSettingsFromIni {
    param([Parameter(Mandatory = $true)][string]$IniPath)
    $settings = Read-IniSection -IniPath $IniPath -Section "UserSettings"
    $favoriteFriendIds = ""
    if ($settings.ContainsKey("favoriteFriendIDs")) {
        $favoriteFriendIds = Normalize-InjectExtraFriendIdsText -Text ([string]$settings["favoriteFriendIDs"])
    }
    $injectExtraFriendIds = ""
    if ($settings.ContainsKey("injectExtraFriendIDs")) {
        $injectExtraFriendIds = Normalize-InjectExtraFriendIdsText -Text ([string]$settings["injectExtraFriendIDs"])
    }
    if ([string]::IsNullOrWhiteSpace($favoriteFriendIds) -and -not [string]::IsNullOrWhiteSpace($injectExtraFriendIds)) {
        $favoriteFriendIds = $injectExtraFriendIds
    }
    $injectSelectedFriendIds = ""
    if ($settings.ContainsKey("injectSelectedFriendIDs")) {
        $injectSelectedFriendIds = Normalize-InjectExtraFriendIdsText -Text ([string]$settings["injectSelectedFriendIDs"])
    }
    if ([string]::IsNullOrWhiteSpace($injectSelectedFriendIds) -and -not [string]::IsNullOrWhiteSpace($injectExtraFriendIds)) {
        $injectSelectedFriendIds = $injectExtraFriendIds
    }
    $favoriteFriendLabels = ""
    if ($settings.ContainsKey("favoriteFriendLabels")) {
        $favoriteFriendLabels = [string]$settings["favoriteFriendLabels"]
    }
    return [pscustomobject]@{
        favoriteFriendIds = $favoriteFriendIds
        favoriteFriendLabels = $favoriteFriendLabels
        injectSelectedFriendIds = $injectSelectedFriendIds
        injectExtraFriendIds = $injectExtraFriendIds
    }
}

function Build-InjectFriendRequestIds {
    param(
        [AllowNull()][AllowEmptyString()][string]$SelectedFriendIds
    )
    return (Normalize-InjectExtraFriendIdsText -Text ([string]$SelectedFriendIds))
}

function Resolve-AutoHotkeyExe {
    $candidates = @(
        "$env:ProgramFiles\AutoHotkey\AutoHotkey.exe",
        "$env:ProgramFiles\AutoHotkey\v1.1\AutoHotkeyU64.exe",
        "$env:ProgramFiles\AutoHotkey\AutoHotkeyU64.exe",
        "${env:ProgramFiles(x86)}\AutoHotkey\AutoHotkey.exe"
    )
    foreach ($c in $candidates) {
        if ($c -and (Test-Path -LiteralPath $c -PathType Leaf)) { return $c }
    }
    return $null
}

function Read-IniSection {
    param(
        [Parameter(Mandatory = $true)][string]$IniPath,
        [Parameter(Mandatory = $true)][string]$Section
    )
    $result = @{}
    if (-not (Test-Path -LiteralPath $IniPath -PathType Leaf)) { return $result }
    $lines = [System.IO.File]::ReadAllLines($IniPath, [System.Text.Encoding]::Unicode)
    $current = ""
    foreach ($line in $lines) {
        if ($line -match '^\s*\[(.+)\]\s*$') { $current = $matches[1]; continue }
        if ($current -ne $Section) { continue }
        if ($line -match '^\s*([^=;\s][^=]*?)\s*=\s*(.*)\s*$') {
            $result[$matches[1]] = $matches[2]
        }
    }
    return $result
}

function Resolve-MumuBaseFolder {
    param(
        [Parameter(Mandatory = $true)][string]$InjectIniPath,
        [Parameter(Mandatory = $true)][string]$SettingsIniPath
    )

    $injectSettings = Read-IniSection -IniPath $InjectIniPath -Section "UserSettings"
    $settingsIniSettings = Read-IniSection -IniPath $SettingsIniPath -Section "ToolsAndSystem"
    $candidates = New-Object System.Collections.Generic.List[object]

    if ($injectSettings.ContainsKey("folderPath") -and -not [string]::IsNullOrWhiteSpace($injectSettings["folderPath"])) {
        $candidates.Add([pscustomobject]@{
            Path = [string]$injectSettings["folderPath"]
            Source = "Accounts\InjectAccount.ini"
        })
    }
    if ($settingsIniSettings.ContainsKey("folderPath") -and -not [string]::IsNullOrWhiteSpace($settingsIniSettings["folderPath"])) {
        $candidates.Add([pscustomobject]@{
            Path = [string]$settingsIniSettings["folderPath"]
            Source = "Settings.ini"
        })
    }
    $candidates.Add([pscustomobject]@{
        Path = "C:\Program Files\Netease"
        Source = "default"
    })

    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate.Path -PathType Container) {
            return [pscustomobject]@{
                Path = $candidate.Path
                Source = $candidate.Source
                InjectSettings = $injectSettings
            }
        }
    }

    return [pscustomobject]@{
        Path = $candidates[0].Path
        Source = $candidates[0].Source
        InjectSettings = $injectSettings
    }
}

function Resolve-MumuFolder {
    param([Parameter(Mandatory = $true)][string]$BaseFolder)
    if (Test-Path -LiteralPath (Join-Path $BaseFolder "vms") -PathType Container) {
        return $BaseFolder
    }
    $candidates = @(
        "MuMu",
        "MuMuPlayerGlobal-12.0",
        "MuMuPlayerGlobal",
        "MuMuPlayer-12.0",
        "MuMu Player 12",
        "MuMuPlayer",
        "MuMuPlayer-12",
        "MuMuPlayer12"
    )
    foreach ($c in $candidates) {
        $p = Join-Path $BaseFolder $c
        if (Test-Path -LiteralPath $p -PathType Container) { return $p }
    }
    return $null
}

function Get-MumuInstances {
    param([Parameter(Mandatory = $true)][string]$BaseFolder)
    $instances = @()
    $mumuFolder = Resolve-MumuFolder -BaseFolder $BaseFolder
    if (-not $mumuFolder) { return $instances }
    $vmsRoot = Join-Path $mumuFolder "vms"
    if (-not (Test-Path -LiteralPath $vmsRoot -PathType Container)) { return $instances }
    $vmDirs = Get-ChildItem -LiteralPath $vmsRoot -Directory -ErrorAction SilentlyContinue
    foreach ($vm in $vmDirs) {
        $extra = Join-Path $vm.FullName "configs\extra_config.json"
        if (-not (Test-Path -LiteralPath $extra -PathType Leaf)) { continue }
        try {
            $content = [System.IO.File]::ReadAllText($extra)
            $m = [regex]::Match($content, '"playerName"\s*:\s*"([^"]*)"')
            if (-not $m.Success) { continue }
            $name = $m.Groups[1].Value
            if ([string]::IsNullOrWhiteSpace($name)) { continue }
            # Also pull adb host port from vm_config.json (best-effort, optional metadata).
            $port = $null
            $vmCfg = Join-Path $vm.FullName "configs\vm_config.json"
            if (Test-Path -LiteralPath $vmCfg -PathType Leaf) {
                $vmContent = [System.IO.File]::ReadAllText($vmCfg)
                $pm = [regex]::Match($vmContent, '"host_port"\s*:\s*"(\d+)"')
                if ($pm.Success) { $port = [int]$pm.Groups[1].Value }
            }
            $instances += [pscustomobject]@{
                name = $name
                vm = $vm.Name
                adbPort = $port
            }
        } catch { continue }
    }
    return $instances
}

function Invoke-ListInstances {
    param([Parameter(Mandatory = $true)]$Context)
    $accountsDir = Join-Path $resolvedRoot "Accounts"
    $iniPath = Join-Path $accountsDir "InjectAccount.ini"
    $settingsPath = Join-Path $resolvedRoot "Settings.ini"
    $folderConfig = Resolve-MumuBaseFolder -InjectIniPath $iniPath -SettingsIniPath $settingsPath
    $settings = $folderConfig.InjectSettings
    $folderPath = $folderConfig.Path
    if (-not (Test-Path -LiteralPath $folderPath -PathType Container)) {
        Write-JsonResponse -Context $Context -StatusCode 404 -Payload @{
            ok = $false
            error = "MuMu base folder not found. Checked Accounts\InjectAccount.ini, Settings.ini [ToolsAndSystem] folderPath, and the default C:\Program Files\Netease."
        }
        return
    }
    $instances = Get-MumuInstances -BaseFolder $folderPath
    $friendSettings = Get-InjectFriendSettingsFromIni -IniPath $iniPath
    Write-JsonResponse -Context $Context -StatusCode 200 -Payload @{
        ok = $true
        folderPath = $folderPath
        folderPathSource = $folderConfig.Source
        defaultInstance = if ($settings.ContainsKey("winTitle")) { $settings["winTitle"] } else { "" }
        injectExtraFriendIds = $friendSettings.injectExtraFriendIds
        favoriteFriendIds = $friendSettings.favoriteFriendIds
        favoriteFriendLabels = $friendSettings.favoriteFriendLabels
        injectSelectedFriendIds = $friendSettings.injectSelectedFriendIds
        instances = $instances
    }
}

function Invoke-LaunchInstance {
    param([Parameter(Mandatory = $true)]$Context)

    $bodyText = Read-RequestBody -Context $Context
    if ([string]::IsNullOrWhiteSpace($bodyText)) {
        Write-JsonResponse -Context $Context -StatusCode 400 -Payload @{ ok = $false; error = "Empty request body." }
        return
    }
    try { $payload = $bodyText | ConvertFrom-Json } catch {
        Write-JsonResponse -Context $Context -StatusCode 400 -Payload @{ ok = $false; error = "Invalid JSON body." }
        return
    }

    $name = [string]$payload.name
    if ([string]::IsNullOrWhiteSpace($name)) {
        Write-JsonResponse -Context $Context -StatusCode 400 -Payload @{ ok = $false; error = "Missing 'name'." }
        return
    }
    if ($name -match '[\r\n=\[\]"]') {
        Write-JsonResponse -Context $Context -StatusCode 400 -Payload @{ ok = $false; error = "Invalid characters in instance name." }
        return
    }

    $accountsDir = Join-Path $resolvedRoot "Accounts"
    $iniPath = Join-Path $accountsDir "InjectAccount.ini"
    $settingsPath = Join-Path $resolvedRoot "Settings.ini"
    $folderConfig = Resolve-MumuBaseFolder -InjectIniPath $iniPath -SettingsIniPath $settingsPath
    $folderPath = $folderConfig.Path
    $mumuFolder = Resolve-MumuFolder -BaseFolder $folderPath
    if (-not $mumuFolder) {
        Write-JsonResponse -Context $Context -StatusCode 404 -Payload @{ ok = $false; error = "MuMu folder not found under $folderPath." }
        return
    }

    # Find vm folder whose extra_config.json playerName matches.
    $vmsRoot = Join-Path $mumuFolder "vms"
    $instanceNum = $null
    $vmFolderName = $null
    if (Test-Path -LiteralPath $vmsRoot -PathType Container) {
        foreach ($vm in Get-ChildItem -LiteralPath $vmsRoot -Directory -ErrorAction SilentlyContinue) {
            $extra = Join-Path $vm.FullName "configs\extra_config.json"
            if (-not (Test-Path -LiteralPath $extra -PathType Leaf)) { continue }
            try {
                $content = [System.IO.File]::ReadAllText($extra)
                $m = [regex]::Match($content, '"playerName"\s*:\s*"([^"]*)"')
                if ($m.Success -and $m.Groups[1].Value -eq $name) {
                    $vmFolderName = $vm.Name
                    $nm = [regex]::Match($vm.Name, '[^-]+$')
                    if ($nm.Success) { $instanceNum = $nm.Value }
                    break
                }
            } catch { continue }
        }
    }
    if (-not $instanceNum) {
        Write-JsonResponse -Context $Context -StatusCode 404 -Payload @{ ok = $false; error = "Could not resolve instance number for '$name'." }
        return
    }

    $mumuExe = Join-Path $mumuFolder "shell\MuMuPlayer.exe"
    if (-not (Test-Path -LiteralPath $mumuExe -PathType Leaf)) {
        $mumuExe = Join-Path $mumuFolder "nx_main\MuMuNxMain.exe"
    }
    if (-not (Test-Path -LiteralPath $mumuExe -PathType Leaf)) {
        Write-JsonResponse -Context $Context -StatusCode 404 -Payload @{ ok = $false; error = "MuMuPlayer.exe not found in $mumuFolder." }
        return
    }

    try {
        Start-Process -FilePath $mumuExe -ArgumentList @("-v", $instanceNum) -WorkingDirectory (Split-Path -Parent $mumuExe) | Out-Null
    } catch {
        Write-JsonResponse -Context $Context -StatusCode 500 -Payload @{ ok = $false; error = "Failed to launch: $($_.Exception.Message)" }
        return
    }

    Write-JsonResponse -Context $Context -StatusCode 200 -Payload @{
        ok = $true
        name = $name
        vm = $vmFolderName
        instance = $instanceNum
    }
}

function Invoke-InjectAccount {
    param([Parameter(Mandatory = $true)]$Context)

    $bodyText = Read-RequestBody -Context $Context
    if ([string]::IsNullOrWhiteSpace($bodyText)) {
        Write-JsonResponse -Context $Context -StatusCode 400 -Payload @{ ok = $false; error = "Empty request body." }
        return
    }

    try { $payload = $bodyText | ConvertFrom-Json } catch {
        Write-JsonResponse -Context $Context -StatusCode 400 -Payload @{ ok = $false; error = "Invalid JSON body." }
        return
    }

    $account = [string]$payload.account
    $fileName = [string]$payload.fileName
    $winTitle = [string]$payload.winTitle
    $sendFriendRequest = $false
    if ($null -ne $payload.sendFriendRequest) {
        try { $sendFriendRequest = [bool]$payload.sendFriendRequest } catch { $sendFriendRequest = $false }
    }
    $selectedFriendIds = ""
    $selectedProp = $payload.PSObject.Properties["selectedFriendIds"]
    if ($null -ne $selectedProp) {
        $selectedFriendIds = Normalize-InjectExtraFriendIdsText -Text ([string]$selectedProp.Value)
    }
    $favoriteFriendIds = ""
    $favoriteProp = $payload.PSObject.Properties["favoriteFriendIds"]
    if ($null -ne $favoriteProp) {
        $favoriteFriendIds = Normalize-InjectExtraFriendIdsText -Text ([string]$favoriteProp.Value)
    }
    $favoriteFriendLabels = ""
    $favoriteLabelsProp = $payload.PSObject.Properties["favoriteFriendLabels"]
    if ($null -ne $favoriteLabelsProp) {
        $favoriteFriendLabels = [string]$favoriteLabelsProp.Value
        $favoriteFriendLabels = ($favoriteFriendLabels -replace "[\r\n=]", " ").Trim()
    }
    if ([string]::IsNullOrWhiteSpace($selectedFriendIds)) {
        $injectExtraProp = $payload.PSObject.Properties["injectExtraFriendIds"]
        if ($null -ne $injectExtraProp) {
            $selectedFriendIds = Normalize-InjectExtraFriendIdsText -Text ([string]$injectExtraProp.Value)
        }
    }
    if ([string]::IsNullOrWhiteSpace($account)) {
        Write-JsonResponse -Context $Context -StatusCode 400 -Payload @{ ok = $false; error = "The 'account' field is required." }
        return
    }

    $xmlPath = Find-AccountXml -Account $account -FileName $fileName
    if (-not $xmlPath) {
        $searchHint = if ([string]::IsNullOrWhiteSpace($fileName)) {
            "deviceAccount '$account'"
        } else {
            "file '$fileName' or deviceAccount '$account'"
        }
        Write-JsonResponse -Context $Context -StatusCode 404 -Payload @{ ok = $false; error = "No XML matching $searchHint was found under Accounts\Saved." }
        return
    }

    $accountsDir = Join-Path $resolvedRoot "Accounts"
    $iniPath = Join-Path $accountsDir "InjectAccount.ini"
    $ahkPath = Join-Path $accountsDir "_InjectAccount.ahk"

    if (-not (Test-Path -LiteralPath $ahkPath -PathType Leaf)) {
        Write-JsonResponse -Context $Context -StatusCode 500 -Payload @{ ok = $false; error = "_InjectAccount.ahk not found." }
        return
    }

    # fileName must be without extension (the AHK script appends .xml at runtime).
    $fileNameNoExt = [System.IO.Path]::GetFileNameWithoutExtension($xmlPath)

    $resolvedFriendRequestIds = Build-InjectFriendRequestIds -SelectedFriendIds $selectedFriendIds

    $iniValues = @{
        fileName = $fileNameNoExt
        selectedFilePath = $xmlPath
        sendFriendRequestAfterInject = if ($sendFriendRequest) { 1 } else { 0 }
        injectSelectedFriendIDs = $selectedFriendIds
        injectExtraFriendIDs = $selectedFriendIds
        injectFriendRequestIds = $resolvedFriendRequestIds
    }
    if (-not [string]::IsNullOrWhiteSpace($favoriteFriendIds)) {
        $iniValues["favoriteFriendIDs"] = $favoriteFriendIds
    }
    if ($null -ne $favoriteLabelsProp) {
        $iniValues["favoriteFriendLabels"] = $favoriteFriendLabels
    }
    if (-not [string]::IsNullOrWhiteSpace($winTitle)) {
        # Reject anything weird so we don't write garbage that breaks the ini.
        if ($winTitle -match "[`r`n=\[\]]") {
            Write-JsonResponse -Context $Context -StatusCode 400 -Payload @{ ok = $false; error = "Invalid winTitle." }
            return
        }
        $iniValues["winTitle"] = $winTitle
    }

    try {
        Update-InjectIni -IniPath $iniPath -UserSettings $iniValues
    } catch {
        Write-JsonResponse -Context $Context -StatusCode 500 -Payload @{ ok = $false; error = "Failed to update InjectAccount.ini: $($_.Exception.Message)" }
        return
    }

    $headless = -not [string]::IsNullOrWhiteSpace($winTitle)
    $ahkExe = Resolve-AutoHotkeyExe
    try {
        $argList = @()
        if ($ahkExe) { $argList += "`"$ahkPath`"" }
        if ($headless) { $argList += "/headless" }
        if ($ahkExe) {
            Start-Process -FilePath $ahkExe -ArgumentList $argList -WorkingDirectory $accountsDir | Out-Null
        } elseif ($headless) {
            Start-Process -FilePath $ahkPath -ArgumentList @("/headless") -WorkingDirectory $accountsDir | Out-Null
        } else {
            Start-Process -FilePath $ahkPath -WorkingDirectory $accountsDir | Out-Null
        }
    } catch {
        Write-JsonResponse -Context $Context -StatusCode 500 -Payload @{ ok = $false; error = "Failed to launch AutoHotkey: $($_.Exception.Message)" }
        return
    }

    Write-JsonResponse -Context $Context -StatusCode 200 -Payload @{
        ok = $true
        file = $xmlPath
        fileName = $fileNameNoExt
        account = $account
        winTitle = $winTitle
        headless = $headless
        sendFriendRequest = $sendFriendRequest
        launcher = if ($ahkExe) { $ahkExe } else { "shell-association" }
    }
}

function ConvertTo-JsonStringLiteral {
    param([AllowNull()][string]$Value)
    return [string]($Value | ConvertTo-Json -Compress)
}

function Get-TextSha256 {
    param([Parameter(Mandatory = $true)][string]$Text)

    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($Text)
        $hash = $sha.ComputeHash($bytes)
        return ([System.BitConverter]::ToString($hash)).Replace("-", "").ToLowerInvariant()
    } finally {
        $sha.Dispose()
    }
}

function Get-DashboardAccountManifest {
    param(
        [Parameter(Mandatory = $true)][string]$AccountsDataDir,
        [string]$CollectionsDataDir = ""
    )

    $entries = New-Object System.Collections.Generic.List[object]
    $manifestBuilder = New-Object System.Text.StringBuilder
    $totalLength = [int64]0

    $dirs = @(
        @{ Bucket = "accounts"; Path = $AccountsDataDir }
    )
    if ($CollectionsDataDir -and (Test-Path -LiteralPath $CollectionsDataDir -PathType Container)) {
        $dirs += @{ Bucket = "collections"; Path = $CollectionsDataDir }
    }

    foreach ($dirInfo in $dirs) {
        $bucket = [string]$dirInfo.Bucket
        $dirPath = [string]$dirInfo.Path
        $files = @(Get-ChildItem -LiteralPath $dirPath -Filter "*.json" -File -ErrorAction SilentlyContinue | Sort-Object Name)
        foreach ($file in $files) {
            $sourceName = $bucket + "/" + $file.Name
            $totalLength += [int64]$file.Length
            [void]$manifestBuilder.Append($sourceName).Append("|").Append($file.Length).Append("|").Append($file.LastWriteTimeUtc.Ticks).Append("`n")
            $entries.Add([pscustomobject]@{
                File = $file
                SourceName = $sourceName
            })
        }
    }

    return [pscustomobject]@{
        Files = $entries
        Signature = Get-TextSha256 -Text $manifestBuilder.ToString()
        Count = $entries.Count
        TotalLength = $totalLength
    }
}

function Test-DashboardAccountsCache {
    param(
        [Parameter(Mandatory = $true)][string]$CachePath,
        [Parameter(Mandatory = $true)][string]$MetaPath,
        [Parameter(Mandatory = $true)]$Manifest
    )

    if (-not (Test-Path -LiteralPath $CachePath -PathType Leaf)) { return $false }
    if (-not (Test-Path -LiteralPath $MetaPath -PathType Leaf)) { return $false }

    try {
        $cacheFile = Get-Item -LiteralPath $CachePath -ErrorAction Stop
        if ($cacheFile.Length -le 0) { return $false }

        $metaText = [System.IO.File]::ReadAllText($MetaPath)
        $meta = $metaText | ConvertFrom-Json
        return [string]$meta.signature -eq [string]$Manifest.Signature
    } catch {
        return $false
    }
}

function Add-DashboardJsonDefaults {
    param(
        [Parameter(Mandatory = $true)][string]$JsonText,
        [Parameter(Mandatory = $true)][string]$FileName
    )

    $trimmed = $JsonText.Trim()
    if ($trimmed.Length -lt 2 -or -not $trimmed.StartsWith("{") -or -not $trimmed.EndsWith("}")) {
        throw "Account JSON is not an object."
    }

    $isCollection = $FileName -like "collections/*"
    $leafName = [System.IO.Path]::GetFileName($FileName)
    $stemName = [System.IO.Path]::GetFileNameWithoutExtension($leafName)

    $extraFields = New-Object System.Collections.Generic.List[string]
    if ($trimmed -notmatch '(?i)"deviceAccount"\s*:') {
        $deviceAccount = $stemName
        $extraFields.Add('"deviceAccount":' + (ConvertTo-JsonStringLiteral -Value $deviceAccount))
    }
    if ($trimmed -notmatch '(?i)"metadata"\s*:') {
        $extraFields.Add('"metadata":{}')
    }
    if ($trimmed -notmatch '(?i)"pulls"\s*:') {
        $extraFields.Add('"pulls":[]')
    }
    if ($trimmed -notmatch '(?i)"registeredCards"\s*:') {
        $extraFields.Add('"registeredCards":[]')
    }
    if ($trimmed -notmatch '(?i)"sourceFileName"\s*:') {
        $extraFields.Add('"sourceFileName":' + (ConvertTo-JsonStringLiteral -Value $FileName))
    }
    if ($isCollection) {
        if ($trimmed -notmatch '(?i)"sourceType"\s*:') {
            $extraFields.Add('"sourceType":"collection"')
        }
        if ($trimmed -notmatch '(?i)"collectionId"\s*:') {
            $extraFields.Add('"collectionId":' + (ConvertTo-JsonStringLiteral -Value $stemName))
        }
        if ($trimmed -notmatch '(?i)"displayName"\s*:') {
            $extraFields.Add('"displayName":' + (ConvertTo-JsonStringLiteral -Value $stemName))
        }
    }

    if ($extraFields.Count -eq 0) {
        return $trimmed
    }

    $prefix = $trimmed.Substring(0, $trimmed.Length - 1).TrimEnd()
    $extrasJson = [string]::Join(",", $extraFields)
    if ($prefix.EndsWith("{")) {
        return $prefix + $extrasJson + "}"
    }
    return $prefix + "," + $extrasJson + "}"
}

function Convert-SkippedFilesToJson {
    param([Parameter(Mandatory = $true)]$SkippedFiles)

    if ($SkippedFiles.Count -eq 0) { return "[]" }

    $items = New-Object System.Collections.Generic.List[string]
    foreach ($item in $SkippedFiles) {
        $items.Add(
            '{"file":' +
            (ConvertTo-JsonStringLiteral -Value ([string]$item.File)) +
            ',"error":' +
            (ConvertTo-JsonStringLiteral -Value ([string]$item.Error)) +
            '}'
        )
    }
    return "[" + [string]::Join(",", $items) + "]"
}

function New-DashboardAccountsPayload {
    param([Parameter(Mandatory = $true)]$Files)

    $accountsBuilder = New-Object System.Text.StringBuilder
    $skipped = New-Object System.Collections.Generic.List[object]
    $accountCount = 0

    foreach ($entry in $Files) {
        try {
            $file = $entry.File
            $sourceName = [string]$entry.SourceName
            $text = [System.IO.File]::ReadAllText($file.FullName)
            $documentJson = Add-DashboardJsonDefaults -JsonText $text -FileName $sourceName
            if ($accountCount -gt 0) {
                [void]$accountsBuilder.Append(",")
            }
            [void]$accountsBuilder.Append($documentJson)
            $accountCount++
        } catch {
            $skipped.Add([pscustomobject]@{
                File = $sourceName
                Error = $_.Exception.Message
            })
        }
    }

    $skippedJson = Convert-SkippedFilesToJson -SkippedFiles $skipped
    $payloadBuilder = New-Object System.Text.StringBuilder
    [void]$payloadBuilder.Append('{"ok":true,"source":"Accounts/Cards/accounts+collections","accountCount":')
    [void]$payloadBuilder.Append($accountCount)
    [void]$payloadBuilder.Append(',"skippedCount":')
    [void]$payloadBuilder.Append($skipped.Count)
    [void]$payloadBuilder.Append(',"skipped":')
    [void]$payloadBuilder.Append($skippedJson)
    [void]$payloadBuilder.Append(',"accounts":[')
    [void]$payloadBuilder.Append($accountsBuilder.ToString())
    [void]$payloadBuilder.Append("]}")

    return [pscustomobject]@{
        Json = $payloadBuilder.ToString()
        AccountCount = $accountCount
        SkippedCount = $skipped.Count
    }
}

function Invoke-DashboardIndexBuilder {
    $carddbPath = Join-Path $resolvedRoot "Helper\carddb.exe"
    if (-not (Test-Path -LiteralPath $carddbPath -PathType Leaf)) {
        return $false
    }

    try {
        & $carddbPath @("--root", $resolvedRoot, "ensure-dashboard-index") 2>&1 | Out-Null
        return ($LASTEXITCODE -eq 0)
    } catch {
        return $false
    }
}

function Test-DashboardIndexCache {
    param(
        [Parameter(Mandatory = $true)][string]$MetaPath,
        [Parameter(Mandatory = $true)]$Manifest
    )

    if (-not (Test-Path -LiteralPath $MetaPath -PathType Leaf)) { return $false }

    try {
        $metaText = [System.IO.File]::ReadAllText($MetaPath)
        $meta = $metaText | ConvertFrom-Json
        return [string]$meta.signature -eq [string]$Manifest.Signature
    } catch {
        return $false
    }
}

function Invoke-LoadAccountsSummary {
    param([Parameter(Mandatory = $true)]$Context)

    $cardsDir = Join-Path $resolvedRoot "Accounts\Cards"
    $cacheDir = Join-Path $cardsDir "database_cache"
    $summaryPath = Join-Path $cacheDir "accounts-summary.json"
    $indexMetaPath = Join-Path $cacheDir "dashboard-index.meta.json"
    New-Item -ItemType Directory -Path $cacheDir -Force | Out-Null

    $accountsDataDir = Join-Path $cardsDir "accounts"
    $collectionsDataDir = Join-Path $cardsDir "collections"
    $manifest = Get-DashboardAccountManifest -AccountsDataDir $accountsDataDir -CollectionsDataDir $collectionsDataDir

    if (-not (Test-DashboardIndexCache -MetaPath $indexMetaPath -Manifest $manifest)) {
        [void](Invoke-DashboardIndexBuilder)
    }

    if (Test-Path -LiteralPath $summaryPath -PathType Leaf) {
        try {
            $bytes = [System.IO.File]::ReadAllBytes($summaryPath)
            Write-BytesResponse -Context $Context -StatusCode 200 -Bytes $bytes -ContentType "application/json; charset=utf-8"
            return
        } catch {
            # Fall through and rebuild.
        }
    }

    if (Invoke-DashboardIndexBuilder) {
        try {
            $bytes = [System.IO.File]::ReadAllBytes($summaryPath)
            Write-BytesResponse -Context $Context -StatusCode 200 -Bytes $bytes -ContentType "application/json; charset=utf-8"
            return
        } catch {}
    }

    Write-JsonResponse -Context $Context -StatusCode 503 -Payload @{ ok = $false; error = "Dashboard index unavailable." }
}

function Invoke-LoadDashboardRows {
    param([Parameter(Mandatory = $true)]$Context)

    $cardsDir = Join-Path $resolvedRoot "Accounts\Cards"
    $cacheDir = Join-Path $cardsDir "database_cache"
    $rowsPath = Join-Path $cacheDir "dashboard-rows.jsonl"
    $indexMetaPath = Join-Path $cacheDir "dashboard-index.meta.json"
    New-Item -ItemType Directory -Path $cacheDir -Force | Out-Null

    $accountsDataDir = Join-Path $cardsDir "accounts"
    $collectionsDataDir = Join-Path $cardsDir "collections"
    $manifest = Get-DashboardAccountManifest -AccountsDataDir $accountsDataDir -CollectionsDataDir $collectionsDataDir

    if (-not (Test-DashboardIndexCache -MetaPath $indexMetaPath -Manifest $manifest)) {
        [void](Invoke-DashboardIndexBuilder)
    }

    if (Test-Path -LiteralPath $rowsPath -PathType Leaf) {
        try {
            $bytes = [System.IO.File]::ReadAllBytes($rowsPath)
            Write-BytesResponse -Context $Context -StatusCode 200 -Bytes $bytes -ContentType "application/x-ndjson; charset=utf-8"
            return
        } catch {
            # Fall through and rebuild.
        }
    }

    if (Invoke-DashboardIndexBuilder) {
        try {
            $bytes = [System.IO.File]::ReadAllBytes($rowsPath)
            Write-BytesResponse -Context $Context -StatusCode 200 -Bytes $bytes -ContentType "application/x-ndjson; charset=utf-8"
            return
        } catch {}
    }

    Write-JsonResponse -Context $Context -StatusCode 503 -Payload @{ ok = $false; error = "Dashboard rows unavailable." }
}

function Get-DashboardRepairArchivePaths {
    $cacheDir = Join-Path $resolvedRoot "Accounts\Cards\database_cache"
    $archiveDir = Join-Path $cacheDir "archive"
    return [pscustomobject]@{
        Data = Join-Path $archiveDir "accounts-repair.archive.json"
        Meta = Join-Path $archiveDir "accounts-repair.archive.meta.json"
    }
}

function Invoke-DashboardRepairArchiveBuilder {
    param(
        [Parameter(Mandatory = $true)]$Manifest
    )

    $carddbPath = Join-Path $resolvedRoot "Helper\carddb.exe"
    if (-not (Test-Path -LiteralPath $carddbPath -PathType Leaf)) {
        return $false
    }

    $archive = Get-DashboardRepairArchivePaths
    try {
        & $carddbPath @("--root", $resolvedRoot, "snapshot-accounts") 2>&1 | Out-Null
        if ($LASTEXITCODE -ne 0) {
            return $false
        }
        return (Test-DashboardAccountsCache -CachePath $archive.Data -MetaPath $archive.Meta -Manifest $Manifest)
    } catch {
        return $false
    }
}

function Invoke-DashboardCacheBuilder {
    param(
        [Parameter(Mandatory = $true)][string]$CachePath,
        [Parameter(Mandatory = $true)][string]$MetaPath,
        [Parameter(Mandatory = $true)]$Manifest
    )

    return (Invoke-DashboardRepairArchiveBuilder -Manifest $Manifest)
}

function Invoke-LoadAccountData {
    param([Parameter(Mandatory = $true)]$Context)

    $cardsDir = Join-Path $resolvedRoot "Accounts\Cards"
    $accountsDataDir = Join-Path $cardsDir "accounts"
    $collectionsDataDir = Join-Path $cardsDir "collections"
    if (-not (Test-Path -LiteralPath $accountsDataDir -PathType Container)) {
        New-Item -ItemType Directory -Path $accountsDataDir -Force | Out-Null
    }
    if (-not (Test-Path -LiteralPath $collectionsDataDir -PathType Container)) {
        New-Item -ItemType Directory -Path $collectionsDataDir -Force | Out-Null
    }

    $cacheDir = Join-Path $cardsDir "database_cache"
    $archive = Get-DashboardRepairArchivePaths
    New-Item -ItemType Directory -Path (Split-Path -Parent $archive.Data) -Force | Out-Null
    $manifest = Get-DashboardAccountManifest -AccountsDataDir $accountsDataDir -CollectionsDataDir $collectionsDataDir

    if (Test-DashboardAccountsCache -CachePath $archive.Data -MetaPath $archive.Meta -Manifest $manifest) {
        try {
            $bytes = [System.IO.File]::ReadAllBytes($archive.Data)
            Write-BytesResponse -Context $Context -StatusCode 200 -Bytes $bytes -ContentType "application/json; charset=utf-8"
            return
        } catch {
            # Fall through and rebuild the repair archive.
        }
    }

    if (Invoke-DashboardRepairArchiveBuilder -Manifest $manifest) {
        try {
            $bytes = [System.IO.File]::ReadAllBytes($archive.Data)
            Write-BytesResponse -Context $Context -StatusCode 200 -Bytes $bytes -ContentType "application/json; charset=utf-8"
            return
        } catch {
            # Fall through and rebuild using the PowerShell fallback.
        }
    }

    $payload = New-DashboardAccountsPayload -Files $manifest.Files

    try {
        $carddbPath = Join-Path $resolvedRoot "Helper\carddb.exe"
        if (Test-Path -LiteralPath $carddbPath -PathType Leaf) {
            Start-Process -FilePath $carddbPath -ArgumentList @("--root", $resolvedRoot, "snapshot-accounts") -WorkingDirectory $resolvedRoot -WindowStyle Hidden | Out-Null
        }
    } catch {
        # Archive refresh is best-effort after the direct fallback response.
    }

    Write-TextResponse -Context $Context -StatusCode 200 -Body $payload.Json -ContentType "application/json; charset=utf-8"
}

function Get-WishlistPath {
    return Join-Path $resolvedRoot "Accounts\Cards\wishlist.json"
}

function Invoke-GetWishlist {
    param([Parameter(Mandatory = $true)]$Context)

    $path = Get-WishlistPath
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        Write-JsonResponse -Context $Context -StatusCode 200 -Payload @{
            ok = $true
            version = 1
            updatedAt = ""
            cards = @()
        }
        return
    }

    try {
        $text = [System.IO.File]::ReadAllText($path)
        Write-TextResponse -Context $Context -StatusCode 200 -Body $text -ContentType "application/json; charset=utf-8"
    } catch {
        Write-JsonResponse -Context $Context -StatusCode 500 -Payload @{
            ok = $false
            error = "Failed to read wishlist.json: $($_.Exception.Message)"
        }
    }
}

function Invoke-SaveWishlist {
    param([Parameter(Mandatory = $true)]$Context)

    $bodyText = Read-RequestBody -Context $Context
    if ([string]::IsNullOrWhiteSpace($bodyText)) {
        Write-JsonResponse -Context $Context -StatusCode 400 -Payload @{ ok = $false; error = "Empty request body." }
        return
    }
    try { $payload = $bodyText | ConvertFrom-Json } catch {
        Write-JsonResponse -Context $Context -StatusCode 400 -Payload @{ ok = $false; error = "Invalid JSON body." }
        return
    }

    if ($null -eq $payload.cards) {
        Write-JsonResponse -Context $Context -StatusCode 400 -Payload @{ ok = $false; error = "Missing 'cards' field." }
        return
    }

    # Validate and normalise each card entry. Accept either bare cardId strings or {id, name} objects.
    $cardRegex = '^(PK|TR)_\d{2}_\d{6}(_\d{2})?$'
    $normalised = New-Object 'System.Collections.Generic.List[object]'
    $seen = New-Object 'System.Collections.Generic.HashSet[string]'
    foreach ($entry in $payload.cards) {
        $cardId = $null
        $cardName = ""
        if ($entry -is [string]) {
            $cardId = $entry
        } elseif ($null -ne $entry) {
            $cardId = [string]$entry.id
            if ($null -ne $entry.name) { $cardName = [string]$entry.name }
        }
        if ([string]::IsNullOrWhiteSpace($cardId)) { continue }
        $cardId = $cardId.Trim()
        if ($cardId -notmatch $cardRegex) { continue }
        if (-not $seen.Add($cardId)) { continue }
        $normalised.Add([pscustomobject]@{ id = $cardId; name = $cardName })
    }

    $payloadOut = [ordered]@{
        version = 1
        updatedAt = (Get-Date).ToString("o")
        cards = $normalised.ToArray()
    }
    $json = $payloadOut | ConvertTo-Json -Depth 4

    $path = Get-WishlistPath
    $tmp = "$path.tmp"
    try {
        Write-Utf8File -Path $tmp -Text $json
        Move-Item -LiteralPath $tmp -Destination $path -Force
    } catch {
        if (Test-Path -LiteralPath $tmp -PathType Leaf) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
        Write-JsonResponse -Context $Context -StatusCode 500 -Payload @{
            ok = $false
            error = "Failed to write wishlist.json: $($_.Exception.Message)"
        }
        return
    }

    Write-JsonResponse -Context $Context -StatusCode 200 -Payload @{
        ok = $true
        count = $normalised.Count
        path = $path
    }
}

function Get-DashboardUiPrefsPath {
    return Join-Path $resolvedRoot "Accounts\Cards\.dashboard_ui_prefs.json"
}

function Normalize-DashboardUiPrefs {
    param($Parsed)

    $language = "en_US"
    if ($null -ne $Parsed -and $null -ne $Parsed.language -and -not [string]::IsNullOrWhiteSpace([string]$Parsed.language)) {
        $language = [string]$Parsed.language
    }

    $theme = "dark"
    if ($null -ne $Parsed -and ($Parsed.theme -eq "light" -or $Parsed.theme -eq "dark")) {
        $theme = [string]$Parsed.theme
    }

    $cardSize = 120
    if ($null -ne $Parsed -and $null -ne $Parsed.cardSize) {
        $n = 0
        if ([int]::TryParse([string]$Parsed.cardSize, [ref]$n) -and @(96, 120, 150, 190) -contains $n) {
            $cardSize = $n
        }
    }

    $pageSize = 25
    if ($null -ne $Parsed -and $null -ne $Parsed.pageSize) {
        $n = 0
        if ([int]::TryParse([string]$Parsed.pageSize, [ref]$n) -and @(10, 25, 50, 100) -contains $n) {
            $pageSize = $n
        }
    }

    $useLocal = $false
    if ($null -ne $Parsed -and $null -ne $Parsed.useLocalCardImages) {
        $useLocal = [bool]$Parsed.useLocalCardImages
    }

    return [pscustomobject]@{
        language = $language
        theme = $theme
        cardSize = $cardSize
        pageSize = $pageSize
        useLocalCardImages = $useLocal
    }
}

function Read-DashboardUiPrefsObject {
    $path = Get-DashboardUiPrefsPath
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        return Normalize-DashboardUiPrefs $null
    }
    try {
        $raw = [System.IO.File]::ReadAllText($path)
        $parsed = $raw | ConvertFrom-Json
        return Normalize-DashboardUiPrefs $parsed
    } catch {
        return Normalize-DashboardUiPrefs $null
    }
}

function Invoke-GetDashboardUiPrefs {
    param([Parameter(Mandatory = $true)]$Context)

    $prefs = Read-DashboardUiPrefsObject
    Write-JsonResponse -Context $Context -StatusCode 200 -Payload @{
        ok = $true
        language = [string]$prefs.language
        theme = [string]$prefs.theme
        cardSize = [int]$prefs.cardSize
        pageSize = [int]$prefs.pageSize
        useLocalCardImages = [bool]$prefs.useLocalCardImages
    }
}

function Invoke-SaveDashboardUiPrefs {
    param([Parameter(Mandatory = $true)]$Context)

    $bodyText = Read-RequestBody -Context $Context
    if ([string]::IsNullOrWhiteSpace($bodyText)) {
        Write-JsonResponse -Context $Context -StatusCode 400 -Payload @{ ok = $false; error = "Empty request body." }
        return
    }
    try {
        $payload = $bodyText | ConvertFrom-Json
    } catch {
        Write-JsonResponse -Context $Context -StatusCode 400 -Payload @{ ok = $false; error = "Invalid JSON body." }
        return
    }

    $current = Read-DashboardUiPrefsObject
    $merged = [pscustomobject]@{
        language = $current.language
        theme = $current.theme
        cardSize = $current.cardSize
        pageSize = $current.pageSize
        useLocalCardImages = $current.useLocalCardImages
    }
    if ($null -ne $payload.PSObject.Properties["language"]) { $merged.language = $payload.language }
    if ($null -ne $payload.PSObject.Properties["theme"]) { $merged.theme = $payload.theme }
    if ($null -ne $payload.PSObject.Properties["cardSize"]) { $merged.cardSize = $payload.cardSize }
    if ($null -ne $payload.PSObject.Properties["pageSize"]) { $merged.pageSize = $payload.pageSize }
    if ($null -ne $payload.PSObject.Properties["useLocalCardImages"]) {
        $merged.useLocalCardImages = $payload.useLocalCardImages
    }

    $normalized = Normalize-DashboardUiPrefs $merged
    $payloadOut = [ordered]@{
        language = [string]$normalized.language
        theme = [string]$normalized.theme
        cardSize = [int]$normalized.cardSize
        pageSize = [int]$normalized.pageSize
        useLocalCardImages = [bool]$normalized.useLocalCardImages
    }
    $json = $payloadOut | ConvertTo-Json -Depth 3
    $path = Get-DashboardUiPrefsPath
    $tmp = "$path.tmp"
    try {
        Write-Utf8File -Path $tmp -Text $json
        Move-Item -LiteralPath $tmp -Destination $path -Force
    } catch {
        if (Test-Path -LiteralPath $tmp -PathType Leaf) {
            Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
        }
        Write-JsonResponse -Context $Context -StatusCode 500 -Payload @{
            ok = $false
            error = "Failed to write .dashboard_ui_prefs.json: $($_.Exception.Message)"
        }
        return
    }

    Write-JsonResponse -Context $Context -StatusCode 200 -Payload @{
        ok = $true
        language = [string]$normalized.language
        theme = [string]$normalized.theme
        cardSize = [int]$normalized.cardSize
        pageSize = [int]$normalized.pageSize
        useLocalCardImages = [bool]$normalized.useLocalCardImages
        path = $path
    }
}
function Test-DeviceAccountId {
    param([AllowNull()][string]$Value)
    return -not [string]::IsNullOrWhiteSpace($Value) -and ($Value -match '^[a-fA-F0-9]{8,64}$')
}

function Get-AccountJsonPath {
    param([Parameter(Mandatory = $true)][string]$DeviceAccount)

    if (-not (Test-DeviceAccountId -Value $DeviceAccount)) { return $null }
    $accountsDir = Join-Path $resolvedRoot "Accounts\Cards\accounts"
    $path = Join-Path $accountsDir ($DeviceAccount + ".json")
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return $null }
    return $path
}

function Test-TradeCardId {
    param([AllowNull()][string]$Value)
    return -not [string]::IsNullOrWhiteSpace($Value) -and ($Value -match '^(PK|TR)_\d{2}_\d{6}(_\d{2})?$')
}

function Get-AccountJsonSerializer {
    if (-not $script:AccountJsonSerializer) {
        Add-Type -AssemblyName System.Web.Extensions
        $serializer = New-Object System.Web.Script.Serialization.JavaScriptSerializer
        $serializer.MaxJsonLength = 268435456
        $serializer.RecursionLimit = 512
        $script:AccountJsonSerializer = $serializer
    }
    return $script:AccountJsonSerializer
}

function ConvertTo-JsonHashtable {
    param($Value)

    if ($null -eq $Value) { return $null }
    if ($Value -is [System.Collections.IDictionary]) {
        $table = @{}
        foreach ($entry in $Value.GetEnumerator()) {
            $table[[string]$entry.Key] = ConvertTo-JsonHashtable $entry.Value
        }
        return $table
    }
    if ($Value -is [pscustomobject]) {
        $table = @{}
        foreach ($prop in $Value.PSObject.Properties) {
            $table[[string]$prop.Name] = ConvertTo-JsonHashtable $prop.Value
        }
        return $table
    }
    if ($Value -is [System.Array]) {
        $list = New-Object System.Collections.Generic.List[object]
        foreach ($item in $Value) {
            $list.Add((ConvertTo-JsonHashtable $item))
        }
        return $list.ToArray()
    }
    if ($Value -is [System.Collections.IEnumerable] -and -not ($Value -is [string])) {
        $list = New-Object System.Collections.Generic.List[object]
        foreach ($item in $Value) {
            $list.Add((ConvertTo-JsonHashtable $item))
        }
        return $list.ToArray()
    }
    return $Value
}

function Read-AccountJsonDocument {
    param([Parameter(Mandatory = $true)][string]$Path)

    $text = [System.IO.File]::ReadAllText($Path)
    if ($text -notmatch '(?i)"deviceAccount"\s*:\s*"([^"]+)"') {
        throw "Account JSON is missing deviceAccount."
    }
    $deviceAccount = $Matches[1].Trim()
    $serializer = Get-AccountJsonSerializer
    $rawDoc = $serializer.DeserializeObject($text)
    if (-not ($rawDoc -is [System.Collections.IDictionary])) {
        throw "Account JSON root must be an object."
    }
    $doc = ConvertTo-JsonHashtable $rawDoc
    if (-not ($doc -is [hashtable])) {
        throw "Account JSON root must be an object."
    }
    Merge-AccountCardMarksFromMetadataToRoot -Doc $doc | Out-Null
    return [pscustomobject]@{
        Path = $Path
        Text = $text
        DeviceAccount = $deviceAccount
        Doc = $doc
    }
}

function Write-AccountJsonDocument {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)]$Doc
    )

    if ($Doc -isnot [hashtable]) {
        if ($Doc -is [System.Collections.IDictionary]) {
            $Doc = ConvertTo-JsonHashtable $Doc
        } else {
            throw "Account JSON document must be an object."
        }
    }

    $json = ConvertTo-Json -InputObject $Doc -Depth 100
    $tmp = "$Path.tmp"
    Write-Utf8File -Path $tmp -Text $json
    Move-Item -LiteralPath $tmp -Destination $Path -Force
}

function Find-JsonValueEndIndex {
    param(
        [Parameter(Mandatory = $true)][string]$Text,
        [Parameter(Mandatory = $true)][int]$ValueStartIndex
    )

    $i = $ValueStartIndex
    while ($i -lt $Text.Length -and [char]::IsWhiteSpace($Text, $i)) {
        $i++
    }
    if ($i -ge $Text.Length) {
        throw "Unexpected end of JSON while reading a value."
    }

    $c = $Text[$i]
    if ($c -eq '"') {
        $i++
        $escape = $false
        while ($i -lt $Text.Length) {
            $ch = $Text[$i]
            if ($escape) {
                $escape = $false
                $i++
                continue
            }
            if ($ch -eq '\') {
                $escape = $true
                $i++
                continue
            }
            if ($ch -eq '"') {
                return $i + 1
            }
            $i++
        }
        throw "Unterminated JSON string."
    }

    if ($c -eq '{' -or $c -eq '[') {
        $open = $c
        $close = if ($open -eq '{') { '}' } else { ']' }
        $depth = 0
        $inString = $false
        $escape = $false
        for ($pos = $i; $pos -lt $Text.Length; $pos++) {
            $ch = $Text[$pos]
            if ($inString) {
                if ($escape) {
                    $escape = $false
                    continue
                }
                if ($ch -eq '\') {
                    $escape = $true
                    continue
                }
                if ($ch -eq '"') {
                    $inString = $false
                }
                continue
            }
            if ($ch -eq '"') {
                $inString = $true
                continue
            }
            if ($ch -eq $open) {
                $depth++
                continue
            }
            if ($ch -eq $close) {
                $depth--
                if ($depth -eq 0) {
                    return $pos + 1
                }
            }
        }
        throw "Unterminated JSON object or array."
    }

    $primitiveMatch = [regex]::Match(
        $Text.Substring($i),
        '^(?:true|false|null|-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?)'
    )
    if ($primitiveMatch.Success) {
        return $i + $primitiveMatch.Length
    }

    throw "Unsupported JSON value near index $i."
}

function Get-JsonPropertyValueSubstring {
    param(
        [Parameter(Mandatory = $true)][string]$Text,
        [Parameter(Mandatory = $true)][string]$PropertyName,
        [int]$SearchFrom = 0
    )

    $pattern = '(?ms)"' + [regex]::Escape($PropertyName) + '"\s*:\s*'
    $slice = if ($SearchFrom -gt 0) { $Text.Substring($SearchFrom) } else { $Text }
    $match = [regex]::Match($slice, $pattern)
    if (-not $match.Success) {
        return $null
    }

    $valueStart = $SearchFrom + $match.Index + $match.Length
    $valueEnd = Find-JsonValueEndIndex -Text $Text -ValueStartIndex $valueStart
    return $Text.Substring($valueStart, $valueEnd - $valueStart).Trim()
}

function Remove-JsonObjectPropertyByName {
    param(
        [Parameter(Mandatory = $true)][string]$Text,
        [Parameter(Mandatory = $true)][string]$PropertyName
    )

    $pattern = '(?ms),\s*"' + [regex]::Escape($PropertyName) + '"\s*:\s*'
    $match = [regex]::Match($Text, $pattern)
    if ($match.Success) {
        $valueStart = $match.Index + $match.Length
        $valueEnd = Find-JsonValueEndIndex -Text $Text -ValueStartIndex ($valueStart - 1)
        while ($valueStart -lt $Text.Length -and [char]::IsWhiteSpace($Text, $valueStart)) {
            $valueStart++
        }
        if ($valueStart -lt $Text.Length -and $Text[$valueStart] -ne '{' -and $Text[$valueStart] -ne '[') {
            $valueEnd = Find-JsonValueEndIndex -Text $Text -ValueStartIndex $valueStart
        }
        return $Text.Remove($match.Index, $valueEnd - $match.Index)
    }

    $patternLead = '(?ms)"' + [regex]::Escape($PropertyName) + '"\s*:\s*'
    $match = [regex]::Match($Text, $patternLead)
    if (-not $match.Success) {
        return $Text
    }

    $valueStart = $match.Index + $match.Length
    while ($valueStart -lt $Text.Length -and [char]::IsWhiteSpace($Text, $valueStart)) {
        $valueStart++
    }
    $valueEnd = Find-JsonValueEndIndex -Text $Text -ValueStartIndex $valueStart
    $removeLength = $valueEnd - $match.Index
    $tail = $Text.Substring($valueEnd)
    if ($tail -match '^\s*,') {
        $removeLength += ($tail.Length - $tail.TrimStart(',').Length)
    }
    return $Text.Remove($match.Index, $removeLength)
}

function Add-MetadataJsonComma {
    param(
        [Parameter(Mandatory = $true)][System.Text.StringBuilder]$Builder,
        [ref]$FirstField
    )

    if (-not $FirstField.Value) {
        [void]$Builder.Append(",`r`n")
    }
    $FirstField.Value = $false
}

function Add-MetadataJsonStringField {
    param(
        [Parameter(Mandatory = $true)][System.Text.StringBuilder]$Builder,
        [ref]$FirstField,
        [Parameter(Mandatory = $true)][string]$Name,
        [AllowNull()][string]$Value,
        [string]$Indent = "    "
    )

    if ([string]::IsNullOrWhiteSpace($Value)) { return }
    Add-MetadataJsonComma -Builder $Builder -FirstField $FirstField
    [void]$Builder.Append($Indent)
    [void]$Builder.Append('"')
    [void]$Builder.Append($Name)
    [void]$Builder.Append('": ')
    [void]$Builder.Append((ConvertTo-JsonStringLiteral -Value $Value))
}

function Add-MetadataJsonNumberField {
    param(
        [Parameter(Mandatory = $true)][System.Text.StringBuilder]$Builder,
        [ref]$FirstField,
        [Parameter(Mandatory = $true)][string]$Name,
        $Value,
        [string]$Indent = "    "
    )

    if ($null -eq $Value) { return }
    try {
        $number = [int][Math]::Round([double]$Value)
    } catch {
        return
    }
    if ($Name -ne 'packCount' -and $number -eq 0) { return }
    Add-MetadataJsonComma -Builder $Builder -FirstField $FirstField
    [void]$Builder.Append($Indent)
    [void]$Builder.Append('"')
    [void]$Builder.Append($Name)
    [void]$Builder.Append('": ')
    [void]$Builder.Append([string]$number)
}

function Format-AccountMetadataShinedustJson {
    param($Shinedust)

    if ($null -eq $Shinedust) { return "" }
    $table = Get-CardMarkHashtable $Shinedust
    if (-not $table) { return "" }

    $value = -1
    if ($table.ContainsKey('value')) {
        try { $value = [int][Math]::Round([double]$table['value']) } catch { $value = -1 }
    }
    $lastUpdatedAt = ""
    if ($table.ContainsKey('lastUpdatedAt')) {
        $lastUpdatedAt = [string]$table['lastUpdatedAt']
    }
    if ($value -lt 0 -and ([string]::IsNullOrWhiteSpace($lastUpdatedAt) -or $lastUpdatedAt -eq '0')) {
        return ""
    }

    $builder = New-Object System.Text.StringBuilder
    $first = $true
    [void]$builder.Append("{")
    if ($value -ge 0) {
        if (-not $first) { [void]$builder.Append(",`r`n") }
        [void]$builder.Append("`r`n      ""value"": ")
        [void]$builder.Append([string]$value)
        $first = $false
    }
    if (-not [string]::IsNullOrWhiteSpace($lastUpdatedAt) -and $lastUpdatedAt -ne '0') {
        if (-not $first) { [void]$builder.Append(",`r`n") }
        [void]$builder.Append('      "lastUpdatedAt": ')
        [void]$builder.Append((ConvertTo-JsonStringLiteral -Value $lastUpdatedAt))
        $first = $false
    }
    [void]$builder.Append("`r`n    }")
    return $builder.ToString()
}

function Format-AccountMetadataFlagsJson {
    param($Flags)

    if ($null -eq $Flags) { return "" }
    $table = Get-CardMarkHashtable $Flags
    if (-not $table -or $table.Count -eq 0) { return "" }

    $flagOrder = @('B', 'X', 'T', 'R', 'W', 'H', 'SH')
    $builder = New-Object System.Text.StringBuilder
    [void]$builder.Append("{")
    $firstFlag = $true
    foreach ($flagName in $flagOrder) {
        if (-not $table.ContainsKey($flagName)) { continue }
        $flag = $table[$flagName]
        $flagTable = Get-CardMarkHashtable $flag
        if (-not $flagTable) { continue }

        $flagValue = 0
        if ($flagTable.ContainsKey('value')) {
            try { $flagValue = [int][Math]::Round([double]$flagTable['value']) } catch { $flagValue = 0 }
        }
        $setAt = if ($flagTable.ContainsKey('setAt')) { [string]$flagTable['setAt'] } else { "" }
        $validUntil = if ($flagTable.ContainsKey('validUntil')) { [string]$flagTable['validUntil'] } else { "" }
        if ($flagValue -le 0 -and [string]::IsNullOrWhiteSpace($setAt) -and [string]::IsNullOrWhiteSpace($validUntil)) {
            continue
        }

        if (-not $firstFlag) { [void]$builder.Append(",`r`n") }
        [void]$builder.Append("`r`n      """)
        [void]$builder.Append($flagName)
        [void]$builder.Append('": {')
        [void]$builder.Append("`r`n")
        $firstField = $true
        if ($flagValue -gt 0) {
            if (-not $firstField) { [void]$builder.Append(",`r`n") }
            [void]$builder.Append('        "value": ')
            [void]$builder.Append([string]$flagValue)
            $firstField = $false
        }
        if (-not [string]::IsNullOrWhiteSpace($setAt)) {
            if (-not $firstField) { [void]$builder.Append(",`r`n") }
            [void]$builder.Append('        "setAt": ')
            [void]$builder.Append((ConvertTo-JsonStringLiteral -Value $setAt))
            $firstField = $false
        }
        if (-not [string]::IsNullOrWhiteSpace($validUntil)) {
            if (-not $firstField) { [void]$builder.Append(",`r`n") }
            [void]$builder.Append('        "validUntil": ')
            [void]$builder.Append((ConvertTo-JsonStringLiteral -Value $validUntil))
            $firstField = $false
        }
        [void]$builder.Append("`r`n      }")
        $firstFlag = $false
    }
    [void]$builder.Append("`r`n    }")
    return $builder.ToString()
}

function Get-CardMarkHashtable {
    param($Value)

    if ($null -eq $Value) { return $null }
    $converted = ConvertTo-JsonHashtable $Value
    if ($converted -is [hashtable]) {
        return $converted
    }
    return $null
}

function Format-AccountMetadataCardMarkEntryJson {
    param(
        [Parameter(Mandatory = $true)][string]$CardId,
        $Mark,
        [int]$EntryIndentSpaces = 4
    )

    $markTable = Get-CardMarkHashtable $Mark
    if (-not $markTable) { return "" }

    $entryPad = (' ' * $EntryIndentSpaces)
    $fieldPad = (' ' * ($EntryIndentSpaces + 2))

    $builder = New-Object System.Text.StringBuilder
    [void]$builder.Append($entryPad)
    [void]$builder.Append('"')
    [void]$builder.Append($CardId)
    [void]$builder.Append('": {')
    [void]$builder.Append("`r`n")

    $pairings = @()
    if ($markTable.ContainsKey('pairings')) {
        $rawPairings = $markTable['pairings']
        if ($rawPairings -is [System.Array]) {
            $pairings = @($rawPairings)
        } elseif ($rawPairings -is [System.Collections.IEnumerable] -and -not ($rawPairings -is [string])) {
            $pairings = @($rawPairings)
        }
    }
    [void]$builder.Append($fieldPad)
    [void]$builder.Append('"pairings": [')
    $pairingLines = New-Object System.Collections.Generic.List[string]
    $pairingPad = (' ' * ($EntryIndentSpaces + 4))
    $pairingFieldPad = (' ' * ($EntryIndentSpaces + 6))
    foreach ($pairing in $pairings) {
        $pairTable = Get-CardMarkHashtable $pairing
        if (-not $pairTable) { continue }
        $receivedCardId = ""
        if ($pairTable.ContainsKey('receivedCardId')) {
            $receivedCardId = [string]$pairTable['receivedCardId']
        }
        if ([string]::IsNullOrWhiteSpace($receivedCardId)) { continue }
        $timestampMs = 0
        if ($pairTable.ContainsKey('timestampMs')) {
            try { $timestampMs = [int64][Math]::Round([double]$pairTable['timestampMs']) } catch { $timestampMs = 0 }
        }
        $pairingLines.Add(
            $pairingPad + "{`r`n" +
            $pairingFieldPad + """receivedCardId"": " + (ConvertTo-JsonStringLiteral -Value $receivedCardId) +
            ",`r`n" + $pairingFieldPad + """timestampMs"": " + [string]$timestampMs + "`r`n" +
            $pairingPad + "}"
        )
    }
    if ($pairingLines.Count -gt 0) {
        [void]$builder.Append("`r`n")
        [void]$builder.Append(($pairingLines -join ",`r`n"))
        [void]$builder.Append("`r`n")
        [void]$builder.Append($fieldPad)
    }
    [void]$builder.Append("],")

    $timestampMs = 0
    if ($markTable.ContainsKey('timestampMs')) {
        try { $timestampMs = [int64][Math]::Round([double]$markTable['timestampMs']) } catch { $timestampMs = 0 }
    }
    [void]$builder.Append("`r`n")
    [void]$builder.Append($fieldPad)
    [void]$builder.Append('"timestampMs": ')
    [void]$builder.Append([string]$timestampMs)

    $count = 0
    if ($markTable.ContainsKey('count')) {
        try { $count = [int][Math]::Round([double]$markTable['count']) } catch { $count = 0 }
    }
    if ($count -gt 0) {
        [void]$builder.Append(",`r`n")
        [void]$builder.Append($fieldPad)
        [void]$builder.Append('"count": ')
        [void]$builder.Append([string]$count)
    }

    [void]$builder.Append("`r`n")
    [void]$builder.Append($entryPad)
    [void]$builder.Append('}')
    return $builder.ToString()
}

function Format-AccountMetadataSharedCardEntryJson {
    param(
        [Parameter(Mandatory = $true)][string]$CardId,
        $Mark,
        [int]$EntryIndentSpaces = 4
    )

    $markTable = Get-CardMarkHashtable $Mark
    if (-not $markTable) { return "" }

    $entryPad = (' ' * $EntryIndentSpaces)
    $fieldPad = (' ' * ($EntryIndentSpaces + 2))

    $builder = New-Object System.Text.StringBuilder
    [void]$builder.Append($entryPad)
    [void]$builder.Append('"')
    [void]$builder.Append($CardId)
    [void]$builder.Append('": {')
    [void]$builder.Append("`r`n")

    $timestampMs = 0
    if ($markTable.ContainsKey('timestampMs')) {
        try { $timestampMs = [int64][Math]::Round([double]$markTable['timestampMs']) } catch { $timestampMs = 0 }
    }
    [void]$builder.Append($fieldPad)
    [void]$builder.Append('"timestampMs": ')
    [void]$builder.Append([string]$timestampMs)

    $count = 0
    if ($markTable.ContainsKey('count')) {
        try { $count = [int][Math]::Round([double]$markTable['count']) } catch { $count = 0 }
    }
    if ($count -gt 0) {
        [void]$builder.Append(",`r`n")
        [void]$builder.Append($fieldPad)
        [void]$builder.Append('"count": ')
        [void]$builder.Append([string]$count)
    }

    [void]$builder.Append("`r`n")
    [void]$builder.Append($entryPad)
    [void]$builder.Append('}')
    return $builder.ToString()
}

function Format-AccountMetadataCardMarksPropertyJson {
    param(
        [Parameter(Mandatory = $true)][string]$PropertyName,
        $Marks,
        [int]$PropertyIndentSpaces = 2
    )

    $marksTable = Get-CardMarkHashtable $Marks
    if (-not $marksTable -or $marksTable.Count -eq 0) {
        return ""
    }

    $cardIds = @($marksTable.Keys | ForEach-Object { [string]$_ } | Where-Object { Test-TradeCardId -Value $_ } | Sort-Object)
    if ($cardIds.Count -eq 0) {
        return ""
    }

    $propertyPad = (' ' * $PropertyIndentSpaces)
    $cardEntryIndent = $PropertyIndentSpaces + 2
    $isShared = ($PropertyName -eq 'sharedCards')
    $builder = New-Object System.Text.StringBuilder
    [void]$builder.Append($propertyPad)
    [void]$builder.Append('"')
    [void]$builder.Append($PropertyName)
    [void]$builder.Append('": {')
    [void]$builder.Append("`r`n")
    $firstCard = $true
    foreach ($cardId in $cardIds) {
        if (-not $firstCard) {
            [void]$builder.Append(",`r`n")
        }
        if ($isShared) {
            [void]$builder.Append((Format-AccountMetadataSharedCardEntryJson -CardId $cardId -Mark $marksTable[$cardId] -EntryIndentSpaces $cardEntryIndent))
        } else {
            [void]$builder.Append((Format-AccountMetadataCardMarkEntryJson -CardId $cardId -Mark $marksTable[$cardId] -EntryIndentSpaces $cardEntryIndent))
        }
        $firstCard = $false
    }
    [void]$builder.Append("`r`n")
    [void]$builder.Append($propertyPad)
    [void]$builder.Append('}')
    return $builder.ToString()
}

function Format-AccountMetadataBlock {
    param([Parameter(Mandatory = $true)][hashtable]$Metadata)

    $builder = New-Object System.Text.StringBuilder
    [void]$builder.Append("{`r`n")
    $firstField = $true

    Add-MetadataJsonStringField -Builder $builder -FirstField ([ref]$firstField) -Name 'instance' -Value ([string]$Metadata['instance'])
    Add-MetadataJsonStringField -Builder $builder -FirstField ([ref]$firstField) -Name 'fileName' -Value ([string]$Metadata['fileName'])
    Add-MetadataJsonStringField -Builder $builder -FirstField ([ref]$firstField) -Name 'accountName' -Value ([string]$Metadata['accountName'])
    Add-MetadataJsonStringField -Builder $builder -FirstField ([ref]$firstField) -Name 'friendCode' -Value ([string]$Metadata['friendCode'])
    Add-MetadataJsonStringField -Builder $builder -FirstField ([ref]$firstField) -Name 'language' -Value ([string]$Metadata['language'])
    Add-MetadataJsonNumberField -Builder $builder -FirstField ([ref]$firstField) -Name 'packCount' -Value $Metadata['packCount']
    Add-MetadataJsonStringField -Builder $builder -FirstField ([ref]$firstField) -Name 'createdAt' -Value ([string]$Metadata['createdAt'])
    Add-MetadataJsonStringField -Builder $builder -FirstField ([ref]$firstField) -Name 'lastPackPulled' -Value ([string]$Metadata['lastPackPulled'])
    Add-MetadataJsonStringField -Builder $builder -FirstField ([ref]$firstField) -Name 'lastLoggedIn' -Value ([string]$Metadata['lastLoggedIn'])

    $shinedustJson = Format-AccountMetadataShinedustJson -Shinedust $Metadata['shinedust']
    if (-not [string]::IsNullOrWhiteSpace($shinedustJson)) {
        Add-MetadataJsonComma -Builder $builder -FirstField ([ref]$firstField)
        [void]$builder.Append('    "shinedust": ')
        [void]$builder.Append($shinedustJson)
    }

    $flagsJson = Format-AccountMetadataFlagsJson -Flags $Metadata['flags']
    if (-not [string]::IsNullOrWhiteSpace($flagsJson)) {
        Add-MetadataJsonComma -Builder $builder -FirstField ([ref]$firstField)
        [void]$builder.Append('    "flags": ')
        [void]$builder.Append($flagsJson)
    }

    [void]$builder.Append("`r`n  }")
    return $builder.ToString()
}

function Merge-AccountCardMarksFromMetadataToRoot {
    param([Parameter(Mandatory = $true)][hashtable]$Doc)

    $metadata = Get-AccountMetadataHashtable -Doc $Doc
    foreach ($propertyName in @('tradedCards', 'sharedCards')) {
        $legacyMarks = $null
        if ($metadata.ContainsKey($propertyName)) {
            $legacyMarks = $metadata[$propertyName]
            $metadata.Remove($propertyName) | Out-Null
        }

        $rootMarks = $null
        if ($Doc.ContainsKey($propertyName)) {
            $rootMarks = $Doc[$propertyName]
        }

        $rootTable = Get-CardMarkHashtable $rootMarks
        $legacyTable = Get-CardMarkHashtable $legacyMarks
        if ($legacyTable -and $legacyTable.Count -gt 0) {
            if (-not $rootTable -or $rootTable.Count -eq 0) {
                $Doc[$propertyName] = ConvertTo-TradeMarksObject -InputObject $legacyTable
            }
        }

        if ($Doc.ContainsKey($propertyName)) {
            $normalised = Normalize-CardMarksInput -InputObject $Doc[$propertyName]
            if ($normalised.Count -eq 0) {
                $Doc.Remove($propertyName) | Out-Null
            } else {
                $Doc[$propertyName] = ConvertTo-TradeMarksObject -InputObject $normalised
            }
        }
    }
}

function Get-AccountCardMarksTable {
    param(
        [Parameter(Mandatory = $true)][hashtable]$Doc,
        [Parameter(Mandatory = $true)][string]$PropertyName
    )

    Merge-AccountCardMarksFromMetadataToRoot -Doc $Doc | Out-Null
    if (-not $Doc.ContainsKey($PropertyName)) {
        return $null
    }
    return Get-CardMarkHashtable $Doc[$PropertyName]
}

function Write-AccountJsonCardMarksPreserveFormat {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$OriginalText,
        [Parameter(Mandatory = $true)][hashtable]$Doc
    )

    if ($Doc -isnot [hashtable]) {
        throw "Account JSON document must be an object."
    }

    $deviceAccount = [string]$Doc['deviceAccount']
    if ([string]::IsNullOrWhiteSpace($deviceAccount)) {
        throw "Account JSON is missing deviceAccount."
    }

    Merge-AccountCardMarksFromMetadataToRoot -Doc $Doc | Out-Null
    $metadata = Get-AccountMetadataHashtable -Doc $Doc
    $metadataJson = Format-AccountMetadataBlock -Metadata $metadata

    $pullsJson = Get-JsonPropertyValueSubstring -Text $OriginalText -PropertyName 'pulls'
    if ([string]::IsNullOrWhiteSpace($pullsJson)) {
        $pullsJson = '[]'
    }

    $registeredCardsJson = Get-JsonPropertyValueSubstring -Text $OriginalText -PropertyName 'registeredCards'
    if ([string]::IsNullOrWhiteSpace($registeredCardsJson) -or $registeredCardsJson -eq '{}') {
        $registeredCardsJson = '[]'
    }

    $tradedJson = Format-AccountMetadataCardMarksPropertyJson `
        -PropertyName 'tradedCards' `
        -Marks (Get-AccountCardMarksTable -Doc $Doc -PropertyName 'tradedCards')
    $sharedJson = Format-AccountMetadataCardMarksPropertyJson `
        -PropertyName 'sharedCards' `
        -Marks (Get-AccountCardMarksTable -Doc $Doc -PropertyName 'sharedCards')

    $builder = New-Object System.Text.StringBuilder
    [void]$builder.Append("{`r`n")
    [void]$builder.Append('  "deviceAccount": ')
    [void]$builder.Append((ConvertTo-JsonStringLiteral -Value $deviceAccount))
    [void]$builder.Append(",`r`n")
    [void]$builder.Append('  "metadata": ')
    [void]$builder.Append($metadataJson)
    [void]$builder.Append(",`r`n")
    [void]$builder.Append('  "pulls": ')
    [void]$builder.Append($pullsJson)
    [void]$builder.Append(",`r`n")
    [void]$builder.Append('  "registeredCards": ')
    [void]$builder.Append($registeredCardsJson)
    if (-not [string]::IsNullOrWhiteSpace($tradedJson)) {
        [void]$builder.Append(",`r`n")
        [void]$builder.Append($tradedJson)
    }
    if (-not [string]::IsNullOrWhiteSpace($sharedJson)) {
        [void]$builder.Append(",`r`n")
        [void]$builder.Append($sharedJson)
    }
    [void]$builder.Append("`r`n}`r`n")

    $tmp = "$Path.tmp"
    Write-Utf8File -Path $tmp -Text $builder.ToString()
    Move-Item -LiteralPath $tmp -Destination $Path -Force
}

function Invoke-FormatAccountJson {
    param([Parameter(Mandatory = $true)][string]$DeviceAccount)

    if ([string]::IsNullOrWhiteSpace($DeviceAccount)) { return $false }
    $carddbPath = Join-Path $resolvedRoot "Helper\carddb.exe"
    if (-not (Test-Path -LiteralPath $carddbPath -PathType Leaf)) {
        return $false
    }

    try {
        & $carddbPath @('--root', $resolvedRoot, 'format-account', '--device-account', $DeviceAccount) 2>&1 | Out-Null
        return ($LASTEXITCODE -eq 0)
    } catch {
        return $false
    }
}

function ConvertTo-TradeMarksObject {
    param($InputObject)

    $normalised = Normalize-CardMarksInput -InputObject $InputObject
    if ($normalised.Count -eq 0) { return @{} }
    return ConvertTo-JsonHashtable $normalised
}

function Normalize-CardMarksInput {
    param($InputObject)

    $normalised = [ordered]@{}
    if ($null -eq $InputObject) { return $normalised }
    if ($InputObject -is [System.Collections.IDictionary]) {
        foreach ($entry in $InputObject.GetEnumerator()) {
            $cardId = [string]$entry.Key
            if (-not (Test-TradeCardId -Value $cardId)) { continue }
            $normalised[$cardId] = $entry.Value
        }
        return $normalised
    }
    foreach ($prop in $InputObject.PSObject.Properties) {
        $cardId = [string]$prop.Name
        if (-not (Test-TradeCardId -Value $cardId)) { continue }
        $normalised[$cardId] = $prop.Value
    }
    return $normalised
}

function Get-AccountMetadataHashtable {
    param([Parameter(Mandatory = $true)][hashtable]$Doc)

    if (-not $Doc.ContainsKey('metadata') -or $null -eq $Doc['metadata']) {
        $metadata = @{}
        $Doc['metadata'] = $metadata
        return $metadata
    }
    $metadata = $Doc['metadata']
    $converted = ConvertTo-JsonHashtable $metadata
    if (-not ($converted -is [hashtable])) { $converted = @{} }
    $Doc['metadata'] = $converted
    return $converted
}

function Set-AccountCardMarks {
    param(
        [Parameter(Mandatory = $true)][hashtable]$Doc,
        [Parameter(Mandatory = $true)][string]$PropertyName,
        $InputObject
    )

    Merge-AccountCardMarksFromMetadataToRoot -Doc $Doc | Out-Null
    $metadata = Get-AccountMetadataHashtable -Doc $Doc
    if ($metadata.ContainsKey($PropertyName)) {
        $metadata.Remove($PropertyName) | Out-Null
    }

    $normalised = Normalize-CardMarksInput -InputObject $InputObject
    if ($normalised.Count -eq 0) {
        if ($Doc.ContainsKey($PropertyName)) {
            $Doc.Remove($PropertyName) | Out-Null
        }
        return 0
    }
    $Doc[$PropertyName] = ConvertTo-TradeMarksObject -InputObject $normalised
    return $normalised.Count
}

function Invoke-SetAccountCardMarks {
    param([Parameter(Mandatory = $true)]$Context)

    $bodyText = Read-RequestBody -Context $Context
    if ([string]::IsNullOrWhiteSpace($bodyText)) {
        Write-JsonResponse -Context $Context -StatusCode 400 -Payload @{ ok = $false; error = "Empty request body." }
        return
    }
    $bodyText = $bodyText.TrimStart([char]0xFEFF)
    try {
        $payload = $bodyText | ConvertFrom-Json
    } catch {
        Write-JsonResponse -Context $Context -StatusCode 400 -Payload @{ ok = $false; error = "Invalid JSON body." }
        return
    }
    if ($null -eq $payload) {
        Write-JsonResponse -Context $Context -StatusCode 400 -Payload @{ ok = $false; error = "JSON body must be an object." }
        return
    }

    $deviceAccount = [string](Get-JsonPayloadProperty -Payload $payload -Name "deviceAccount")
    if ([string]::IsNullOrWhiteSpace($deviceAccount)) {
        Write-JsonResponse -Context $Context -StatusCode 400 -Payload @{ ok = $false; error = "Missing 'deviceAccount' field." }
        return
    }
    $deviceAccount = $deviceAccount.Trim()
    if (-not (Test-DeviceAccountId -Value $deviceAccount)) {
        Write-JsonResponse -Context $Context -StatusCode 400 -Payload @{ ok = $false; error = "Invalid deviceAccount." }
        return
    }

    $tradedPayload = Get-JsonPayloadProperty -Payload $payload -Name "tradedCards"
    $sharedPayload = Get-JsonPayloadProperty -Payload $payload -Name "sharedCards"
    $hasTraded = $null -ne $tradedPayload
    $hasShared = $null -ne $sharedPayload
    if (-not $hasTraded -and -not $hasShared) {
        Write-JsonResponse -Context $Context -StatusCode 400 -Payload @{
            ok = $false
            error = "Missing 'tradedCards' and/or 'sharedCards' field."
        }
        return
    }

    $path = Get-AccountJsonPath -DeviceAccount $deviceAccount
    if (-not $path) {
        Write-JsonResponse -Context $Context -StatusCode 404 -Payload @{
            ok = $false
            error = "Account JSON not found for deviceAccount '$deviceAccount'."
        }
        return
    }

    try {
        $loaded = Read-AccountJsonDocument -Path $path
    } catch {
        Write-JsonResponse -Context $Context -StatusCode 500 -Payload @{
            ok = $false
            error = "Failed to read account JSON: $($_.Exception.Message)"
        }
        return
    }

    if ($loaded.DeviceAccount -ne $deviceAccount) {
        Write-JsonResponse -Context $Context -StatusCode 400 -Payload @{
            ok = $false
            error = "deviceAccount mismatch in account JSON."
        }
        return
    }

    $doc = $loaded.Doc

    $tradedCount = 0
    $sharedCount = 0
    if ($hasTraded) {
        $tradedCount = Set-AccountCardMarks -Doc $doc -PropertyName "tradedCards" -InputObject $tradedPayload
    }
    if ($hasShared) {
        $sharedCount = Set-AccountCardMarks -Doc $doc -PropertyName "sharedCards" -InputObject $sharedPayload
    }

    try {
        Write-AccountJsonCardMarksPreserveFormat -Path $path -OriginalText $loaded.Text -Doc $doc
        Invoke-FormatAccountJson -DeviceAccount $deviceAccount | Out-Null
    } catch {
        Write-JsonResponse -Context $Context -StatusCode 500 -Payload @{
            ok = $false
            error = "Failed to write account JSON: $($_.Exception.Message)"
        }
        return
    }

    Invoke-InvalidateAccountCardMarksCache

    Write-JsonResponse -Context $Context -StatusCode 200 -Payload @{
        ok = $true
        deviceAccount = $deviceAccount
        tradedCount = $tradedCount
        sharedCount = $sharedCount
        path = $path
    }
}

function Get-ManifestFileVersionMap {
    param([Parameter(Mandatory = $true)]$Manifest)

    $map = @{}
    $files = $Manifest.Files
    if ($null -eq $files) { return $map }
    foreach ($entry in $files) {
        if ($null -eq $entry) { continue }
        $file = $entry.File
        if ($null -eq $file) { continue }
        $map[[string]$entry.SourceName] = "$($file.Length)|$($file.LastWriteTimeUtc.Ticks)"
    }
    return $map
}

$script:AccountCardMarksNonemptyPattern = '(?ms)"(?:tradedCards|sharedCards)"\s*:\s*\{\s*"'

function Read-AccountJsonMarkProbeText {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [int]$TailBytes = 16384
    )

    $fileInfo = Get-Item -LiteralPath $Path -ErrorAction Stop
    if ($fileInfo.Length -le $TailBytes) {
        return [System.IO.File]::ReadAllText($fileInfo.FullName)
    }

    $buffer = New-Object byte[] $TailBytes
    $fs = [System.IO.File]::Open(
        $fileInfo.FullName,
        [System.IO.FileMode]::Open,
        [System.IO.FileAccess]::Read,
        [System.IO.FileShare]::ReadWrite
    )
    try {
        [void]$fs.Seek(-$TailBytes, [System.IO.SeekOrigin]::End)
        $read = $fs.Read($buffer, 0, $TailBytes)
        if ($read -lt $TailBytes) {
            $buffer = $buffer[0..($read - 1)]
        }
    } finally {
        $fs.Dispose()
    }
    return [System.Text.Encoding]::UTF8.GetString($buffer)
}

function Test-AccountJsonTextHasNonemptyCardMarks {
    param([Parameter(Mandatory = $true)][string]$Text)

    if ($Text.IndexOf('"tradedCards"') -lt 0 -and $Text.IndexOf('"sharedCards"') -lt 0) {
        return $false
    }
    return [regex]::IsMatch($Text, $script:AccountCardMarksNonemptyPattern)
}

function Test-AccountJsonFileHasNonemptyCardMarks {
    param([Parameter(Mandatory = $true)][string]$Path)

    try {
        $fileInfo = Get-Item -LiteralPath $Path -ErrorAction Stop
        if ($fileInfo.Length -lt 48) { return $false }
        $probe = Read-AccountJsonMarkProbeText -Path $fileInfo.FullName
        return (Test-AccountJsonTextHasNonemptyCardMarks -Text $probe)
    } catch {
        return $false
    }
}

function Test-AccountJsonFileMayHaveCardMarks {
    param([Parameter(Mandatory = $true)][string]$Path)
    return (Test-AccountJsonFileHasNonemptyCardMarks -Path $Path)
}

function Get-AccountCardMarksMarkFileVersionMap {
    param([Parameter(Mandatory = $true)][string]$AccountsDir)

    $map = @{}
    if (-not (Test-Path -LiteralPath $AccountsDir -PathType Container)) {
        return $map
    }

    foreach ($file in Get-ChildItem -LiteralPath $AccountsDir -Filter "*.json" -File -ErrorAction SilentlyContinue) {
        try {
            if ($file.Length -lt 48) { continue }
            if (-not (Test-AccountJsonFileHasNonemptyCardMarks -Path $file.FullName)) {
                continue
            }
            $map["accounts/$($file.Name)"] = "$($file.Length)|$($file.LastWriteTimeUtc.Ticks)"
        } catch {
            continue
        }
    }
    return $map
}

function Test-AccountCardMarksCache {
    param(
        [Parameter(Mandatory = $true)][string]$CachePath,
        [Parameter(Mandatory = $true)][string]$MetaPath,
        [Parameter(Mandatory = $true)]$Manifest
    )

    if (-not (Test-Path -LiteralPath $CachePath -PathType Leaf)) { return $false }
    if (-not (Test-Path -LiteralPath $MetaPath -PathType Leaf)) { return $false }

    try {
        $cacheFile = Get-Item -LiteralPath $CachePath -ErrorAction Stop
        if ($cacheFile.Length -le 0) { return $false }

        $metaText = [System.IO.File]::ReadAllText($MetaPath)
        $meta = $metaText | ConvertFrom-Json
        if ([string]$meta.signature -eq [string]$Manifest.Signature) {
            return $true
        }

        if ($null -eq $meta.fileVersions) {
            return $false
        }

        $metaFileVersions = Import-AccountCardMarksMetaVersionMap -MetaObject $meta -PropertyName 'fileVersions'
        if ($metaFileVersions.Count -eq 0) {
            return $false
        }

        $metaMarkFileVersions = Import-AccountCardMarksMetaVersionMap -MetaObject $meta -PropertyName 'markFileVersions'

        $currentFileVersions = Get-ManifestFileVersionMap -Manifest $Manifest
        foreach ($sourceName in $currentFileVersions.Keys) {
            if (-not $metaFileVersions.ContainsKey($sourceName)) {
                return $false
            }
        }

        foreach ($sourceName in $metaFileVersions.Keys) {
            if (-not $currentFileVersions.ContainsKey($sourceName)) {
                return $false
            }
        }

        foreach ($sourceName in $currentFileVersions.Keys) {
            $currentVersion = [string]$currentFileVersions[$sourceName]
            $previousVersion = [string]$metaFileVersions[$sourceName]
            if ($currentVersion -eq $previousVersion) { continue }

            if ($metaMarkFileVersions.ContainsKey($sourceName)) {
                return $false
            }

            $manifestEntry = @(
                $Manifest.Files | Where-Object {
                    [string]$_.SourceName -eq [string]$sourceName
                }
            )[0]
            if ($manifestEntry -and (Test-AccountJsonFileMayHaveCardMarks -Path $manifestEntry.File.FullName)) {
                return $false
            }
        }

        return $true
    } catch {
        return $false
    }
}

function Invoke-SetAccountTradeMarks {
    param([Parameter(Mandatory = $true)]$Context)
    Invoke-SetAccountCardMarks -Context $Context
}

function Get-AccountCardMarksCachePaths {
    $cacheDir = Join-Path $resolvedRoot "Accounts\Cards\database_cache"
    return [pscustomobject]@{
        Cache = Join-Path $cacheDir "account-card-marks.v2.cache.json"
        Meta = Join-Path $cacheDir "account-card-marks.v2.cache.meta.json"
    }
}

function Invoke-InvalidateAccountCardMarksCache {
    $paths = Get-AccountCardMarksCachePaths
    foreach ($path in @($paths.Cache, $paths.Meta)) {
        if (Test-Path -LiteralPath $path -PathType Leaf) {
            Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
        }
    }
}

function Test-AccountJsonHasCardMarks {
    param([Parameter(Mandatory = $true)][hashtable]$Doc)

    Merge-AccountCardMarksFromMetadataToRoot -Doc $Doc | Out-Null
    $traded = Get-AccountCardMarksTable -Doc $Doc -PropertyName 'tradedCards'
    $shared = Get-AccountCardMarksTable -Doc $Doc -PropertyName 'sharedCards'
    return (
        ($traded -and $traded.Count -gt 0) -or
        ($shared -and $shared.Count -gt 0)
    )
}

function Export-AccountCardMarksEntryFromFile {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Text,
        [Parameter(Mandatory = $true)][hashtable]$Doc
    )

    $serializer = Get-AccountJsonSerializer
    $entry = @{
        deviceAccount = [string]$Doc['deviceAccount']
    }

    $tradedJson = Get-JsonPropertyValueSubstring -Text $Text -PropertyName 'tradedCards'
    if (-not [string]::IsNullOrWhiteSpace($tradedJson)) {
        $tradedTrim = $tradedJson.Trim()
        if ($tradedTrim -ne '{}' -and $tradedTrim -ne 'null') {
            $tradedObj = $serializer.DeserializeObject($tradedTrim)
            if ($null -ne $tradedObj) {
                $entry['tradedCards'] = $tradedObj
            }
        }
    }

    $sharedJson = Get-JsonPropertyValueSubstring -Text $Text -PropertyName 'sharedCards'
    if (-not [string]::IsNullOrWhiteSpace($sharedJson)) {
        $sharedTrim = $sharedJson.Trim()
        if ($sharedTrim -ne '{}' -and $sharedTrim -ne 'null') {
            $sharedObj = $serializer.DeserializeObject($sharedTrim)
            if ($null -ne $sharedObj) {
                $entry['sharedCards'] = $sharedObj
            }
        }
    }

    return $entry
}

function Export-AccountCardMarksEntry {
    param([Parameter(Mandatory = $true)][hashtable]$Doc)

    Merge-AccountCardMarksFromMetadataToRoot -Doc $Doc | Out-Null
    $entry = @{
        deviceAccount = [string]$Doc['deviceAccount']
    }
    $traded = Get-AccountCardMarksTable -Doc $Doc -PropertyName 'tradedCards'
    if ($traded -and $traded.Count -gt 0) {
        $tradedOut = @{}
        foreach ($markEntry in $traded.GetEnumerator()) {
            $tradedOut[[string]$markEntry.Key] = ConvertTo-JsonHashtable $markEntry.Value
        }
        $entry['tradedCards'] = $tradedOut
    }
    $shared = Get-AccountCardMarksTable -Doc $Doc -PropertyName 'sharedCards'
    if ($shared -and $shared.Count -gt 0) {
        $sharedOut = @{}
        foreach ($markEntry in $shared.GetEnumerator()) {
            $sharedOut[[string]$markEntry.Key] = ConvertTo-JsonHashtable $markEntry.Value
        }
        $entry['sharedCards'] = $sharedOut
    }
    return $entry
}

function Build-AccountCardMarksPayload {
    $accountsDir = Join-Path $resolvedRoot "Accounts\Cards\accounts"
    $accounts = @()
    $sourceFilesScanned = 0
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    if (-not (Test-Path -LiteralPath $accountsDir -PathType Container)) {
        $sw.Stop()
        return @{
            ok = $true
            accountCount = 0
            accounts = @()
            build = @{
                cacheHit = $false
                sourceFilesScanned = 0
                marksFound = 0
                rebuildMs = [int]$sw.ElapsedMilliseconds
            }
        }
    }

    foreach ($file in Get-ChildItem -LiteralPath $accountsDir -Filter "*.json" -File | Sort-Object Name) {
        $sourceFilesScanned++
        try {
            if ($file.Length -lt 48) { continue }
            $probe = Read-AccountJsonMarkProbeText -Path $file.FullName
            if (-not (Test-AccountJsonTextHasNonemptyCardMarks -Text $probe)) {
                continue
            }
            $text = [System.IO.File]::ReadAllText($file.FullName)
            $loaded = Read-AccountJsonDocument -Path $file.FullName
            if (-not (Test-AccountJsonHasCardMarks -Doc $loaded.Doc)) {
                continue
            }
            $accounts += Export-AccountCardMarksEntryFromFile -Path $file.FullName -Text $text -Doc $loaded.Doc
        } catch {
            continue
        }
    }

    $sw.Stop()
    return @{
        ok = $true
        accountCount = $accounts.Count
        accounts = $accounts
        build = @{
            cacheHit = $false
            incremental = $false
            sourceFilesScanned = $sourceFilesScanned
            marksFound = $accounts.Count
            rebuildMs = [int]$sw.ElapsedMilliseconds
        }
    }
}

function Import-AccountCardMarksMetaVersionMap {
    param(
        [Parameter(Mandatory = $true)]$MetaObject,
        [Parameter(Mandatory = $true)][string]$PropertyName
    )

    $map = @{}
    if ($null -eq $MetaObject) { return $map }
    $property = $MetaObject.PSObject.Properties[$PropertyName]
    if ($null -eq $property -or $null -eq $property.Value) { return $map }
    foreach ($prop in $property.Value.PSObject.Properties) {
        $map[[string]$prop.Name] = [string]$prop.Value
    }
    return $map
}

function Get-AccountCardMarksRebuildPlan {
    param(
        [Parameter(Mandatory = $true)][string]$CachePath,
        [Parameter(Mandatory = $true)][string]$MetaPath,
        [Parameter(Mandatory = $true)]$Manifest
    )

    $plan = [pscustomobject]@{
        CanIncremental = $false
        ScanEntries = @()
        RemoveDeviceAccounts = @()
    }

    if (-not (Test-Path -LiteralPath $CachePath -PathType Leaf)) { return $plan }
    if (-not (Test-Path -LiteralPath $MetaPath -PathType Leaf)) { return $plan }

    try {
        $meta = Get-Content -LiteralPath $MetaPath -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($null -eq $meta.fileVersions) { return $plan }

        $metaFileVersions = Import-AccountCardMarksMetaVersionMap -MetaObject $meta -PropertyName 'fileVersions'
        $metaMarkFileVersions = Import-AccountCardMarksMetaVersionMap -MetaObject $meta -PropertyName 'markFileVersions'
        if ($metaFileVersions.Count -eq 0) { return $plan }

        $currentFileVersions = Get-ManifestFileVersionMap -Manifest $Manifest
        $scanSourceNames = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
        $removeDeviceAccounts = New-Object System.Collections.Generic.List[string]

        foreach ($sourceName in $currentFileVersions.Keys) {
            if (-not $metaFileVersions.ContainsKey($sourceName)) {
                [void]$scanSourceNames.Add([string]$sourceName)
            }
        }

        foreach ($sourceName in $metaFileVersions.Keys) {
            if ($currentFileVersions.ContainsKey($sourceName)) { continue }
            $leaf = [System.IO.Path]::GetFileName($sourceName)
            if ($leaf.EndsWith('.json', [StringComparison]::OrdinalIgnoreCase)) {
                $removeDeviceAccounts.Add([System.IO.Path]::GetFileNameWithoutExtension($leaf))
            }
        }

        foreach ($sourceName in $currentFileVersions.Keys) {
            if (-not $metaFileVersions.ContainsKey($sourceName)) { continue }
            $currentVersion = [string]$currentFileVersions[$sourceName]
            $previousVersion = [string]$metaFileVersions[$sourceName]
            if ($currentVersion -eq $previousVersion) { continue }

            if ($metaMarkFileVersions.ContainsKey($sourceName)) {
                [void]$scanSourceNames.Add([string]$sourceName)
                continue
            }

            $manifestEntry = @(
                $Manifest.Files | Where-Object {
                    [string]$_.SourceName -eq [string]$sourceName
                }
            )[0]
            if ($manifestEntry -and (Test-AccountJsonFileHasNonemptyCardMarks -Path $manifestEntry.File.FullName)) {
                [void]$scanSourceNames.Add([string]$sourceName)
            }
        }

        $scanEntries = New-Object System.Collections.Generic.List[object]
        foreach ($entry in @($Manifest.Files)) {
            if ($scanSourceNames.Contains([string]$entry.SourceName)) {
                $scanEntries.Add($entry) | Out-Null
            }
        }

        $plan.CanIncremental = $true
        $plan.ScanEntries = $scanEntries.ToArray()
        $plan.RemoveDeviceAccounts = $removeDeviceAccounts.ToArray()
        return $plan
    } catch {
        return $plan
    }
}

function Build-AccountCardMarksPayloadIncremental {
    param(
        [Parameter(Mandatory = $true)]$Manifest,
        [Parameter(Mandatory = $true)][string]$CachePath,
        [Parameter(Mandatory = $true)]$Plan
    )

    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $serializer = Get-AccountJsonSerializer
    $cacheText = [System.IO.File]::ReadAllText($CachePath)
    $cached = $serializer.DeserializeObject($cacheText)

    $accountsByDevice = [ordered]@{}
    $accountsRaw = $cached['accounts']
    if ($accountsRaw -is [System.Collections.IEnumerable] -and -not ($accountsRaw -is [string])) {
        foreach ($entry in $accountsRaw) {
            if ($null -eq $entry) { continue }
            $deviceAccount = ""
            if ($entry -is [System.Collections.IDictionary]) {
                $deviceAccount = [string]$entry['deviceAccount']
            }
            if ([string]::IsNullOrWhiteSpace($deviceAccount)) { continue }
            $accountsByDevice[$deviceAccount] = $entry
        }
    }

    foreach ($deviceAccount in @($Plan.RemoveDeviceAccounts)) {
        if ($accountsByDevice.Contains($deviceAccount)) {
            $accountsByDevice.Remove($deviceAccount)
        }
    }

    $sourceFilesScanned = 0
    foreach ($entry in @($Plan.ScanEntries)) {
        $sourceFilesScanned++
        $file = $entry.File
        try {
            if ($null -eq $file -or $file.Length -lt 48) { continue }
            $probe = Read-AccountJsonMarkProbeText -Path $file.FullName
            if (-not (Test-AccountJsonTextHasNonemptyCardMarks -Text $probe)) {
                $leaf = [System.IO.Path]::GetFileNameWithoutExtension($file.Name)
                if ($accountsByDevice.Contains($leaf)) {
                    $accountsByDevice.Remove($leaf)
                }
                continue
            }
            $text = [System.IO.File]::ReadAllText($file.FullName)
            $loaded = Read-AccountJsonDocument -Path $file.FullName
            if (-not (Test-AccountJsonHasCardMarks -Doc $loaded.Doc)) {
                $leaf = [System.IO.Path]::GetFileNameWithoutExtension($file.Name)
                if ($accountsByDevice.Contains($leaf)) {
                    $accountsByDevice.Remove($leaf)
                }
                continue
            }
            $exported = Export-AccountCardMarksEntryFromFile -Path $file.FullName -Text $text -Doc $loaded.Doc
            $deviceAccount = [string]$exported['deviceAccount']
            if ($deviceAccount) {
                $accountsByDevice[$deviceAccount] = $exported
            }
        } catch {
            continue
        }
    }

    $accounts = @($accountsByDevice.Values)
    $sw.Stop()
    return @{
        ok = $true
        accountCount = $accounts.Count
        accounts = $accounts
        build = @{
            cacheHit = $false
            incremental = $true
            sourceFilesScanned = $sourceFilesScanned
            marksFound = $accounts.Count
            rebuildMs = [int]$sw.Elapsed.TotalMilliseconds
        }
    }
}

function Invoke-GetAccountCardMarks {
    param([Parameter(Mandatory = $true)]$Context)

    $cardsDir = Join-Path $resolvedRoot "Accounts\Cards"
    $accountsDataDir = Join-Path $cardsDir "accounts"
    $collectionsDataDir = Join-Path $cardsDir "collections"
    $manifest = Get-DashboardAccountManifest -AccountsDataDir $accountsDataDir -CollectionsDataDir $collectionsDataDir
    $paths = Get-AccountCardMarksCachePaths
    $cacheDir = Split-Path $paths.Cache -Parent
    if (-not (Test-Path -LiteralPath $cacheDir -PathType Container)) {
        New-Item -ItemType Directory -Path $cacheDir -Force | Out-Null
    }

    if (Test-AccountCardMarksCache -CachePath $paths.Cache -MetaPath $paths.Meta -Manifest $manifest) {
        try {
            $bytes = [System.IO.File]::ReadAllBytes($paths.Cache)
            $jsonText = [System.Text.Encoding]::UTF8.GetString($bytes)
            $serializer = Get-AccountJsonSerializer
            $payload = $serializer.DeserializeObject($jsonText)

            $metaSourceFilesScanned = $manifest.Count
            $metaMarksFound = 0
            $metaRebuildMs = 0
            if (Test-Path -LiteralPath $paths.Meta -PathType Leaf) {
                try {
                    $metaObj = Get-Content -LiteralPath $paths.Meta -Raw -Encoding UTF8 | ConvertFrom-Json
                    if ($null -ne $metaObj.sourceFilesScanned) {
                        $metaSourceFilesScanned = [int]$metaObj.sourceFilesScanned
                    }
                    if ($null -ne $metaObj.accountCount) {
                        $metaMarksFound = [int]$metaObj.accountCount
                    }
                    if ($null -ne $metaObj.rebuildMs) {
                        $metaRebuildMs = [int]$metaObj.rebuildMs
                    }
                } catch {
                    # Meta is optional; fall back to manifest counts.
                }
            }

            if ($payload -is [System.Collections.IDictionary]) {
                if (-not $metaMarksFound -and $null -ne $payload['accountCount']) {
                    $metaMarksFound = [int]$payload['accountCount']
                }
                $payload['build'] = @{
                    cacheHit = $true
                    sourceFilesScanned = $metaSourceFilesScanned
                    marksFound = $metaMarksFound
                    rebuildMs = $metaRebuildMs
                }
                $jsonText = $serializer.Serialize($payload)
            }

            Write-TextResponse -Context $Context -StatusCode 200 -Body $jsonText -ContentType "application/json; charset=utf-8"
            return
        } catch {
            # Fall through and rebuild the cache.
        }
    }

    $payload = $null
    $rebuildPlan = Get-AccountCardMarksRebuildPlan `
        -CachePath $paths.Cache `
        -MetaPath $paths.Meta `
        -Manifest $manifest
    if ($rebuildPlan.CanIncremental) {
        try {
            $payload = Build-AccountCardMarksPayloadIncremental `
                -Manifest $manifest `
                -CachePath $paths.Cache `
                -Plan $rebuildPlan
        } catch {
            $payload = $null
        }
    }
    if (-not $payload) {
        $payload = Build-AccountCardMarksPayload
    }
    $serializer = Get-AccountJsonSerializer
    $json = $serializer.Serialize($payload)
    try {
        Write-Utf8File -Path $paths.Cache -Text $json
        $meta = @{
            signature = $manifest.Signature
            accountCount = $payload.accountCount
            sourceFilesScanned = $payload.build.sourceFilesScanned
            rebuildMs = $payload.build.rebuildMs
            generatedAt = (Get-Date).ToUniversalTime().ToString("o")
            fileVersions = Get-ManifestFileVersionMap -Manifest $manifest
            markFileVersions = Get-AccountCardMarksMarkFileVersionMap -AccountsDir $accountsDataDir
        } | ConvertTo-Json -Depth 6 -Compress
        Write-Utf8File -Path $paths.Meta -Text $meta
    } catch {
        # Cache writes are an optimization; the response should still succeed.
    }

    Write-TextResponse -Context $Context -StatusCode 200 -Body $json -ContentType "application/json; charset=utf-8"
}

function Invoke-DeductAccountShinedust {
    param([Parameter(Mandatory = $true)]$Context)

    $bodyText = Read-RequestBody -Context $Context
    if ([string]::IsNullOrWhiteSpace($bodyText)) {
        Write-JsonResponse -Context $Context -StatusCode 400 -Payload @{ ok = $false; error = "Empty request body." }
        return
    }
    try { $payload = $bodyText | ConvertFrom-Json } catch {
        Write-JsonResponse -Context $Context -StatusCode 400 -Payload @{ ok = $false; error = "Invalid JSON body." }
        return
    }

    $deviceAccount = [string](Get-JsonPayloadProperty -Payload $payload -Name "deviceAccount")
    $deductRaw = Get-JsonPayloadProperty -Payload $payload -Name "deduct"
    $creditRaw = Get-JsonPayloadProperty -Payload $payload -Name "credit"
    if ([string]::IsNullOrWhiteSpace($deviceAccount)) {
        Write-JsonResponse -Context $Context -StatusCode 400 -Payload @{ ok = $false; error = "Missing 'deviceAccount' field." }
        return
    }
    $deviceAccount = $deviceAccount.Trim()
    if (-not (Test-DeviceAccountId -Value $deviceAccount)) {
        Write-JsonResponse -Context $Context -StatusCode 400 -Payload @{ ok = $false; error = "Invalid deviceAccount." }
        return
    }

    try { $deduct = [int][Math]::Round([double]$deductRaw) } catch { $deduct = 0 }
    try { $credit = [int][Math]::Round([double]$creditRaw) } catch { $credit = 0 }
    if ($deduct -gt 0 -and $credit -gt 0) {
        Write-JsonResponse -Context $Context -StatusCode 400 -Payload @{
            ok = $false
            error = "Specify either 'deduct' or 'credit', not both."
        }
        return
    }
    if ($deduct -le 0 -and $credit -le 0) {
        Write-JsonResponse -Context $Context -StatusCode 200 -Payload @{
            ok = $true
            skipped = $true
            deviceAccount = $deviceAccount
            deducted = 0
            credited = 0
        }
        return
    }

    $path = Get-AccountJsonPath -DeviceAccount $deviceAccount
    if (-not $path) {
        Write-JsonResponse -Context $Context -StatusCode 404 -Payload @{
            ok = $false
            error = "Account JSON not found for deviceAccount '$deviceAccount'."
        }
        return
    }

    try {
        $text = [System.IO.File]::ReadAllText($path)
    } catch {
        Write-JsonResponse -Context $Context -StatusCode 500 -Payload @{
            ok = $false
            error = "Failed to read account JSON: $($_.Exception.Message)"
        }
        return
    }

    if ($text -notmatch '(?i)"deviceAccount"\s*:\s*"([^"]+)"') {
        Write-JsonResponse -Context $Context -StatusCode 400 -Payload @{
            ok = $false
            error = "Account JSON is missing deviceAccount."
        }
        return
    }
    $embeddedAccount = $Matches[1].Trim()
    if ($embeddedAccount -ne $deviceAccount) {
        Write-JsonResponse -Context $Context -StatusCode 400 -Payload @{
            ok = $false
            error = "deviceAccount mismatch in account JSON."
        }
        return
    }

    $pattern = '(?ms)("shinedust"\s*:\s*\{\s*"value"\s*:\s*)(-?\d+)(\s*,\s*"lastUpdatedAt"\s*:\s*")([^"]*)(")'
    if ($text -notmatch $pattern) {
        Write-JsonResponse -Context $Context -StatusCode 400 -Payload @{
            ok = $false
            error = "Account JSON has no shinedust metadata to update."
        }
        return
    }

    $previous = [int]$Matches[2]

    if ($credit -gt 0) {
        $actualCredit = $credit
        $newValue = $previous + $actualCredit
        $stamp = (Get-Date).ToString("yyyyMMddHHmmss")
        $updatedText = [regex]::Replace($text, $pattern, {
            param($match)
            return $match.Groups[1].Value + $newValue + $match.Groups[3].Value + $stamp + $match.Groups[5].Value
        }, 1)
        if ($updatedText -eq $text) {
            Write-JsonResponse -Context $Context -StatusCode 500 -Payload @{
                ok = $false
                error = "Failed to update shinedust in account JSON."
            }
            return
        }

        $tmp = "$path.tmp"
        try {
            Write-Utf8File -Path $tmp -Text $updatedText
            Move-Item -LiteralPath $tmp -Destination $path -Force
        } catch {
            if (Test-Path -LiteralPath $tmp -PathType Leaf) {
                Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
            }
            Write-JsonResponse -Context $Context -StatusCode 500 -Payload @{
                ok = $false
                error = "Failed to write account JSON: $($_.Exception.Message)"
            }
            return
        }

        Write-JsonResponse -Context $Context -StatusCode 200 -Payload @{
            ok = $true
            deviceAccount = $deviceAccount
            previous = $previous
            value = $newValue
            credited = $actualCredit
            lastUpdatedAt = $stamp
            path = $path
        }
        return
    }

    if ($previous -lt 0) {
        Write-JsonResponse -Context $Context -StatusCode 200 -Payload @{
            ok = $true
            skipped = $true
            reason = "unknown_balance"
            deviceAccount = $deviceAccount
            deducted = 0
            previous = $previous
        }
        return
    }

    $actualDeduct = [Math]::Min($deduct, $previous)
    $newValue = $previous - $actualDeduct
    $stamp = (Get-Date).ToString("yyyyMMddHHmmss")
    $updatedText = [regex]::Replace($text, $pattern, {
        param($match)
        return $match.Groups[1].Value + $newValue + $match.Groups[3].Value + $stamp + $match.Groups[5].Value
    }, 1)
    if ($updatedText -eq $text) {
        Write-JsonResponse -Context $Context -StatusCode 500 -Payload @{
            ok = $false
            error = "Failed to update shinedust in account JSON."
        }
        return
    }

    $tmp = "$path.tmp"
    try {
        Write-Utf8File -Path $tmp -Text $updatedText
        Move-Item -LiteralPath $tmp -Destination $path -Force
    } catch {
        if (Test-Path -LiteralPath $tmp -PathType Leaf) {
            Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
        }
        Write-JsonResponse -Context $Context -StatusCode 500 -Payload @{
            ok = $false
            error = "Failed to write account JSON: $($_.Exception.Message)"
        }
        return
    }

    Write-JsonResponse -Context $Context -StatusCode 200 -Payload @{
        ok = $true
        deviceAccount = $deviceAccount
        previous = $previous
        value = $newValue
        deducted = $actualDeduct
        lastUpdatedAt = $stamp
        path = $path
    }
}

function Invoke-OpenAccountJson {
    param([Parameter(Mandatory = $true)]$Context)

    $bodyText = Read-RequestBody -Context $Context
    if ([string]::IsNullOrWhiteSpace($bodyText)) {
        Write-JsonResponse -Context $Context -StatusCode 400 -Payload @{ ok = $false; error = "Empty request body." }
        return
    }
    try { $payload = $bodyText | ConvertFrom-Json } catch {
        Write-JsonResponse -Context $Context -StatusCode 400 -Payload @{ ok = $false; error = "Invalid JSON body." }
        return
    }

    $deviceAccount = [string](Get-JsonPayloadProperty -Payload $payload -Name "deviceAccount")
    if ([string]::IsNullOrWhiteSpace($deviceAccount)) {
        Write-JsonResponse -Context $Context -StatusCode 400 -Payload @{ ok = $false; error = "Missing 'deviceAccount' field." }
        return
    }
    $deviceAccount = $deviceAccount.Trim()
    if (-not (Test-DeviceAccountId -Value $deviceAccount)) {
        Write-JsonResponse -Context $Context -StatusCode 400 -Payload @{ ok = $false; error = "Invalid deviceAccount." }
        return
    }

    $path = Get-AccountJsonPath -DeviceAccount $deviceAccount
    if (-not $path) {
        Write-JsonResponse -Context $Context -StatusCode 404 -Payload @{
            ok = $false
            error = "Account JSON not found for deviceAccount '$deviceAccount'."
        }
        return
    }

    try {
        Start-Process -FilePath $path | Out-Null
    } catch {
        Write-JsonResponse -Context $Context -StatusCode 500 -Payload @{
            ok = $false
            error = "Failed to open account JSON: $($_.Exception.Message)"
        }
        return
    }

    Write-JsonResponse -Context $Context -StatusCode 200 -Payload @{
        ok = $true
        deviceAccount = $deviceAccount
        path = $path
    }
}

function Test-LocalLoopbackOrigin {
    param([string]$Origin)
    if ([string]::IsNullOrWhiteSpace($Origin)) {
        return $false
    }
    return ($Origin.Trim() -match '^http://(127\.0\.0\.1|localhost):\d+$')
}

function Is-LocalRequest {
    param([Parameter(Mandatory = $true)]$Context)
    $remoteAddress = $Context.Request.RemoteEndPoint.Address.ToString()
    if ($remoteAddress -ne "127.0.0.1" -and $remoteAddress -ne "::1") {
        return $false
    }
    $method = $Context.Request.HttpMethod
    if ($method -in @("POST", "PUT", "PATCH", "DELETE")) {
        $secFetchSite = $Context.Request.Headers["Sec-Fetch-Site"]
        if (-not [string]::IsNullOrWhiteSpace($secFetchSite)) {
            $site = $secFetchSite.Trim().ToLowerInvariant()
            if ($site -ne "same-origin" -and $site -ne "none") {
                return $false
            }
        }
        $origin = $Context.Request.Headers["Origin"]
        if (-not [string]::IsNullOrWhiteSpace($origin)) {
            if (-not (Test-LocalLoopbackOrigin -Origin $origin)) {
                return $false
            }
        } else {
            $referer = $Context.Request.Headers["Referer"]
            if (-not [string]::IsNullOrWhiteSpace($referer) -and ($referer.Trim() -notmatch '^http://(127\.0\.0\.1|localhost):\d+/')) {
                return $false
            }
        }
    }
    return $true
}

function Resolve-RequestedPath {
    param([Parameter(Mandatory = $true)][string]$RawUrl)

    $requestPath = [Uri]::UnescapeDataString(($RawUrl -split "\?", 2)[0])
    if ([string]::IsNullOrWhiteSpace($requestPath) -or $requestPath -eq "/") {
        $requestPath = "/$defaultDocument"
    }

    $relativePath = $requestPath.TrimStart("/").Replace("/", [System.IO.Path]::DirectorySeparatorChar)
    $candidate = [System.IO.Path]::GetFullPath((Join-Path $resolvedRoot $relativePath))
    $rootPrefix = $resolvedRoot.TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar) + [System.IO.Path]::DirectorySeparatorChar
    if (-not $candidate.StartsWith($rootPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
        return $null
    }

    # Only serve dashboard frontend assets; never expose Settings.ini, Accounts/*.xml, logs, or scripts.
    $allowedHtml = [System.IO.Path]::GetFullPath((Join-Path $resolvedRoot "Accounts\Cards\card_database.html"))
    $allowedCardMap = [System.IO.Path]::GetFullPath((Join-Path $resolvedRoot "Helper\cardmap.json"))
    $allowedImageDir = [System.IO.Path]::GetFullPath((Join-Path $resolvedRoot "Helper\CardImageCache"))
    $allowedImagePrefix = $allowedImageDir.TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar) + [System.IO.Path]::DirectorySeparatorChar

    if (
        $candidate.Equals($allowedHtml, [System.StringComparison]::OrdinalIgnoreCase) -or
        $candidate.Equals($allowedCardMap, [System.StringComparison]::OrdinalIgnoreCase) -or
        $candidate.StartsWith($allowedImagePrefix, [System.StringComparison]::OrdinalIgnoreCase)
    ) {
        return $candidate
    }
    return $null
}

$script:CardImageBaseUrl = "https://leanny.github.io/pocket_tcg_resources/img/M/US"
$script:CardMapUrl = "https://leanny.github.io/pocket_tcg_resources/data/cardmap.json"
$script:CardImageCacheDir = Join-Path $resolvedRoot "Helper\CardImageCache"
$script:CardImagePrefetchPowerShell = $null
$script:CardImagePrefetchHandle = $null
$script:CardImagePrefetch = [hashtable]::Synchronized(@{
    Running = $false
    CancelRequested = $false
    Total = 0
    Done = 0
    Downloaded = 0
    Skipped = 0
    Failed = 0
    Current = ""
    StartedAt = $null
    FinishedAt = $null
    LastError = ""
})

function Get-SafeIllustrationFileName {
    param([Parameter(Mandatory = $true)][string]$IllustrationId)
    $bad = [char[]]@('\', '/', ':', '<', '>', '"', '*', '?', '|')
    $chars = $IllustrationId.ToCharArray() | ForEach-Object {
        if ($bad -contains $_) { '_' } else { $_ }
    }
    return -join $chars
}

function Test-ValidCachedCardImage {
    param([Parameter(Mandatory = $true)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
    try {
        return ([System.IO.FileInfo]$Path).Length -gt 1000
    } catch {
        return $false
    }
}

function Get-UniqueIllustrationIdsFromCardmap {
    $cardmapPath = Join-Path $resolvedRoot "Helper\cardmap.json"
    if (-not (Test-Path -LiteralPath $cardmapPath -PathType Leaf)) {
        $cardmapDirectory = Split-Path -Parent $cardmapPath
        $cardmapTemporaryPath = "$cardmapPath.download"
        try {
            if (-not (Test-Path -LiteralPath $cardmapDirectory -PathType Container)) {
                New-Item -ItemType Directory -Path $cardmapDirectory -Force | Out-Null
            }
            Invoke-WebRequest `
                -Uri $script:CardMapUrl `
                -OutFile $cardmapTemporaryPath `
                -UseBasicParsing `
                -ErrorAction Stop

            # Validate the response before replacing the local cache.
            $downloadedRaw = [System.IO.File]::ReadAllText($cardmapTemporaryPath)
            $null = $downloadedRaw | ConvertFrom-Json -ErrorAction Stop
            Move-Item -LiteralPath $cardmapTemporaryPath -Destination $cardmapPath -Force
        } catch {
            Remove-Item -LiteralPath $cardmapTemporaryPath -Force -ErrorAction SilentlyContinue
            throw "Could not download Helper\cardmap.json from $($script:CardMapUrl): $($_.Exception.Message)"
        }
    }
    try {
        $raw = [System.IO.File]::ReadAllText($cardmapPath)
        $map = $raw | ConvertFrom-Json
    } catch {
        throw "Could not parse Helper\cardmap.json: $($_.Exception.Message)"
    }

    $seen = New-Object 'System.Collections.Generic.HashSet[string]'
    foreach ($prop in $map.PSObject.Properties) {
        $ill = $prop.Value.IllustrationID
        if (-not [string]::IsNullOrWhiteSpace($ill)) {
            [void]$seen.Add([string]$ill)
        }
    }
    return @($seen)
}

function Get-CardImagePrefetchSnapshot {
    return @{
        ok = $true
        running = [bool]$script:CardImagePrefetch.Running
        cacheDir = "Helper/CardImageCache"
        total = [int]$script:CardImagePrefetch.Total
        done = [int]$script:CardImagePrefetch.Done
        downloaded = [int]$script:CardImagePrefetch.Downloaded
        skipped = [int]$script:CardImagePrefetch.Skipped
        failed = [int]$script:CardImagePrefetch.Failed
        current = [string]$script:CardImagePrefetch.Current
        startedAt = $script:CardImagePrefetch.StartedAt
        finishedAt = $script:CardImagePrefetch.FinishedAt
        lastError = [string]$script:CardImagePrefetch.LastError
    }
}

$script:CardImagePrefetchWorkerScript = {
    param(
        [string]$Root,
        [hashtable]$State,
        [string[]]$IllustrationIds,
        [int]$Concurrency,
        [bool]$Force,
        [string]$BaseUrl
    )

    function Get-SafeIllustrationFileNameLocal {
        param([string]$IllustrationId)
        $bad = [char[]]@('\', '/', ':', '<', '>', '"', '*', '?', '|')
        $chars = $IllustrationId.ToCharArray() | ForEach-Object {
            if ($bad -contains $_) { '_' } else { $_ }
        }
        return -join $chars
    }

    function Test-ValidCachedCardImageLocal {
        param([string]$Path)
        if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
        try { return ([System.IO.FileInfo]$Path).Length -gt 1000 } catch { return $false }
    }

    function Sync-CardImagePrefetchProgress {
        param(
            [hashtable]$ProgressState,
            [int]$Done,
            [int]$Downloaded,
            [int]$Skipped,
            [int]$Failed,
            [string]$Current = ""
        )
        $ProgressState.Done = $Done
        $ProgressState.Downloaded = $Downloaded
        $ProgressState.Skipped = $Skipped
        $ProgressState.Failed = $Failed
        if ($Current) { $ProgressState.Current = $Current }
    }

    if ($Concurrency -lt 1) { $Concurrency = 1 }
    if ($Concurrency -gt 32) { $Concurrency = 32 }

    $cacheDir = Join-Path $Root "Helper\CardImageCache"
    New-Item -ItemType Directory -Path $cacheDir -Force | Out-Null

    $toDownload = New-Object System.Collections.Generic.List[object]
    $skippedCount = 0
    $downloadedCount = 0
    $failedCount = 0

    try {
        foreach ($illId in $IllustrationIds) {
            if ([bool]$State.CancelRequested) { break }

            $safe = Get-SafeIllustrationFileNameLocal -IllustrationId $illId
            $dest = Join-Path $cacheDir "$safe.png"

            if (-not $Force -and (Test-ValidCachedCardImageLocal -Path $dest)) {
                $skippedCount++
                continue
            }

            $toDownload.Add([pscustomobject]@{
                IllustrationId = $illId
                Url = "$BaseUrl/$illId.png"
                Destination = $dest
            }) | Out-Null
        }

        $doneCount = $skippedCount
        $downloadedCount = 0
        $failedCount = 0
        Sync-CardImagePrefetchProgress -ProgressState $State -Done $doneCount -Downloaded 0 -Skipped $skippedCount -Failed 0

        if ($toDownload.Count -gt 0 -and -not [bool]$State.CancelRequested) {
            Add-Type -AssemblyName System.Net.Http
            [System.Net.ServicePointManager]::DefaultConnectionLimit = [Math]::Max(
                $Concurrency,
                [System.Net.ServicePointManager]::DefaultConnectionLimit
            )

            $handler = New-Object System.Net.Http.HttpClientHandler
            $handler.MaxConnectionsPerServer = $Concurrency
            $httpClient = New-Object System.Net.Http.HttpClient($handler)
            $httpClient.Timeout = [TimeSpan]::FromSeconds(120)
            $null = $httpClient.DefaultRequestHeaders.TryAddWithoutValidation("User-Agent", "PTCGPB-CardDashboard/1.0")

            try {
                for ($offset = 0; $offset -lt $toDownload.Count; $offset += $Concurrency) {
                    if ([bool]$State.CancelRequested) { break }

                    $batch = @(
                        for ($i = $offset; $i -lt [Math]::Min($offset + $Concurrency, $toDownload.Count); $i++) {
                            $toDownload[$i]
                        }
                    )

                    $tasks = New-Object System.Collections.Generic.List[System.Threading.Tasks.Task[byte[]]]
                    foreach ($item in $batch) {
                        $tasks.Add($httpClient.GetByteArrayAsync($item.Url)) | Out-Null
                    }

                    try {
                        [void][System.Threading.Tasks.Task]::WaitAll($tasks.ToArray())
                    } catch {
                        # Individual task failures are handled per item below.
                    }

                    for ($ti = 0; $ti -lt $batch.Count; $ti++) {
                        $item = $batch[$ti]
                        $task = $tasks[$ti]
                        $ok = $false
                        try {
                            if ($task.Status -eq [System.Threading.Tasks.TaskStatus]::RanToCompletion) {
                                $bytes = $task.Result
                                if ($bytes.Length -gt 1000) {
                                    [System.IO.File]::WriteAllBytes($item.Destination, $bytes)
                                    $ok = $true
                                }
                            }
                        } catch {
                            $ok = $false
                        }

                        $doneCount++
                        if ($ok) { $downloadedCount++ } else { $failedCount++ }

                        if (($doneCount % 25) -eq 0) {
                            Sync-CardImagePrefetchProgress `
                                -ProgressState $State `
                                -Done $doneCount `
                                -Downloaded $downloadedCount `
                                -Skipped $skippedCount `
                                -Failed $failedCount `
                                -Current $item.IllustrationId
                        }
                    }
                }
            } finally {
                $httpClient.Dispose()
                $handler.Dispose()
            }
        }

        Sync-CardImagePrefetchProgress `
            -ProgressState $State `
            -Done ($skippedCount + $downloadedCount + $failedCount) `
            -Downloaded $downloadedCount `
            -Skipped $skippedCount `
            -Failed $failedCount
    } catch {
        $State.LastError = $_.Exception.Message
        Sync-CardImagePrefetchProgress `
            -ProgressState $State `
            -Done ($skippedCount + $downloadedCount + $failedCount) `
            -Downloaded $downloadedCount `
            -Skipped $skippedCount `
            -Failed $failedCount
    } finally {
        $State.Running = $false
        $State.Current = ""
        $State.FinishedAt = (Get-Date).ToUniversalTime().ToString("o")
    }
}

function Start-CardImagePrefetchJob {
    param(
        [bool]$Force = $false,
        [int]$Concurrency = 20
    )

    if ([bool]$script:CardImagePrefetch.Running) {
        return $false
    }

    $script:CardImagePrefetch.Running = $true
    $script:CardImagePrefetch.CancelRequested = $false
    $script:CardImagePrefetch.Total = 0
    $script:CardImagePrefetch.Done = 0
    $script:CardImagePrefetch.Downloaded = 0
    $script:CardImagePrefetch.Skipped = 0
    $script:CardImagePrefetch.Failed = 0
    $script:CardImagePrefetch.Current = ""
    $script:CardImagePrefetch.StartedAt = (Get-Date).ToUniversalTime().ToString("o")
    $script:CardImagePrefetch.FinishedAt = $null
    $script:CardImagePrefetch.LastError = ""

    try {
        $ids = Get-UniqueIllustrationIdsFromCardmap
    } catch {
        $script:CardImagePrefetch.Running = $false
        $script:CardImagePrefetch.LastError = $_.Exception.Message
        $script:CardImagePrefetch.FinishedAt = (Get-Date).ToUniversalTime().ToString("o")
        throw
    }

    $script:CardImagePrefetch.Total = $ids.Count

    if ($script:CardImagePrefetchPowerShell) {
        try {
            if ($script:CardImagePrefetchHandle -and $script:CardImagePrefetchHandle.IsCompleted) {
                $script:CardImagePrefetchPowerShell.EndInvoke($script:CardImagePrefetchHandle) | Out-Null
                $script:CardImagePrefetchPowerShell.Dispose()
                $script:CardImagePrefetchPowerShell = $null
                $script:CardImagePrefetchHandle = $null
            }
        } catch {
            $script:CardImagePrefetchPowerShell = $null
            $script:CardImagePrefetchHandle = $null
        }
    }

    $script:CardImagePrefetchPowerShell = [powershell]::Create()
    [void]$script:CardImagePrefetchPowerShell.AddScript($script:CardImagePrefetchWorkerScript)
    [void]$script:CardImagePrefetchPowerShell.AddArgument($resolvedRoot)
    [void]$script:CardImagePrefetchPowerShell.AddArgument($script:CardImagePrefetch)
    [void]$script:CardImagePrefetchPowerShell.AddArgument($ids)
    [void]$script:CardImagePrefetchPowerShell.AddArgument($Concurrency)
    [void]$script:CardImagePrefetchPowerShell.AddArgument($Force)
    [void]$script:CardImagePrefetchPowerShell.AddArgument($script:CardImageBaseUrl)
    $script:CardImagePrefetchHandle = $script:CardImagePrefetchPowerShell.BeginInvoke()
    return $true
}

function Invoke-GetCardImagePrefetchStatus {
    param([Parameter(Mandatory = $true)]$Context)
    Write-JsonResponse -Context $Context -StatusCode 200 -Payload (Get-CardImagePrefetchSnapshot)
}

function Invoke-StartCardImagePrefetch {
    param([Parameter(Mandatory = $true)]$Context)

    $force = $false
    $concurrency = 20
    $bodyText = Read-RequestBody -Context $Context
    if (-not [string]::IsNullOrWhiteSpace($bodyText)) {
        try {
            $payload = $bodyText | ConvertFrom-Json
        } catch {
            Write-JsonResponse -Context $Context -StatusCode 400 -Payload @{ ok = $false; error = "Invalid JSON body." }
            return
        }
        $forceValue = Get-JsonPayloadProperty -Payload $payload -Name "force"
        if ($null -ne $forceValue) {
            try { $force = [bool]$forceValue } catch { $force = $false }
        }
        $concurrencyValue = Get-JsonPayloadProperty -Payload $payload -Name "concurrency"
        if ($null -ne $concurrencyValue) {
            try { $concurrency = [int]$concurrencyValue } catch { $concurrency = 20 }
        }
        $modeValue = Get-JsonPayloadProperty -Payload $payload -Name "mode"
        if ($null -ne $modeValue -and [string]$modeValue -eq "all") {
            $force = $true
        }
    }

    if ([bool]$script:CardImagePrefetch.Running) {
        Write-JsonResponse -Context $Context -StatusCode 409 -Payload @{
            ok = $false
            error = "Card image download is already running."
            status = (Get-CardImagePrefetchSnapshot)
        }
        return
    }

    try {
        if (-not (Start-CardImagePrefetchJob -Force:$force -Concurrency $concurrency)) {
            Write-JsonResponse -Context $Context -StatusCode 409 -Payload @{
                ok = $false
                error = "Card image download is already running."
            }
            return
        }
    } catch {
        Write-JsonResponse -Context $Context -StatusCode 500 -Payload @{
            ok = $false
            error = $_.Exception.Message
        }
        return
    }

    $snapshot = Get-CardImagePrefetchSnapshot
    $snapshot.ok = $true
    Write-JsonResponse -Context $Context -StatusCode 202 -Payload $snapshot
}

function Invoke-StopCardImagePrefetch {
    param([Parameter(Mandatory = $true)]$Context)
    $script:CardImagePrefetch.CancelRequested = $true
    $snapshot = Get-CardImagePrefetchSnapshot
    $snapshot.ok = $true
    Write-JsonResponse -Context $Context -StatusCode 200 -Payload $snapshot
}

if ($env:PTCGP_CARD_DASHBOARD_NO_LISTEN -eq '1') {
    return
}

$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add("http://localhost:$Port/")
$listener.Prefixes.Add("http://127.0.0.1:$Port/")
$listener.Start()

Write-Host "Serving $resolvedRoot at http://localhost:$Port"

try {
    $shouldStop = $false
    while (-not $shouldStop) {
        $iar = $listener.BeginGetContext($null, $null)
        while (-not $iar.AsyncWaitHandle.WaitOne(200)) {
            if ($shutdownAt -and (Get-Date) -ge $shutdownAt) {
                $shouldStop = $true
                break
            }
        }

        if ($shouldStop) {
            break
        }

        $context = $listener.EndGetContext($iar)
        $request = $context.Request

        if ($request.Url.AbsolutePath -eq "/__dashboard/ping" -and $request.HttpMethod -eq "GET") {
            if (-not (Is-LocalRequest -Context $context)) {
                Write-TextResponse -Context $context -StatusCode 403 -Body "Local requests only"
                continue
            }
            $origin = $request.Headers["Origin"]
            if (Test-LocalLoopbackOrigin -Origin $origin) {
                $context.Response.Headers["Access-Control-Allow-Origin"] = $origin.Trim()
                $context.Response.Headers["Vary"] = "Origin"
            }
            $shutdownAt = $null
            $context.Response.StatusCode = 204
            $context.Response.OutputStream.Close()
            continue
        }

        if ($request.Url.AbsolutePath -eq "/__dashboard/shutdown" -and $request.HttpMethod -eq "POST") {
            if (-not (Is-LocalRequest -Context $context)) {
                Write-TextResponse -Context $context -StatusCode 403 -Body "Local requests only"
                continue
            }
            $shutdownAt = (Get-Date).AddSeconds(3)
            Write-TextResponse -Context $context -StatusCode 202 -Body "shutdown scheduled"
            continue
        }

        if ($request.Url.AbsolutePath -eq "/__dashboard/settings-friend-id" -and $request.HttpMethod -eq "GET") {
            if (-not (Is-LocalRequest -Context $context)) {
                Write-JsonResponse -Context $context -StatusCode 403 -Payload @{ ok = $false; error = "Local requests only" }
                continue
            }
            $accountsDir = Join-Path $resolvedRoot "Accounts"
            $iniPath = Join-Path $accountsDir "InjectAccount.ini"
            $friendSettings = Get-InjectFriendSettingsFromIni -IniPath $iniPath
            Write-JsonResponse -Context $context -StatusCode 200 -Payload @{
                ok = $true
                favoriteFriendIds = $friendSettings.favoriteFriendIds
                favoriteFriendLabels = $friendSettings.favoriteFriendLabels
                injectSelectedFriendIds = $friendSettings.injectSelectedFriendIds
            }
            continue
        }

        if ($request.Url.AbsolutePath -eq "/__dashboard/inject" -and $request.HttpMethod -eq "POST") {
            if (-not (Is-LocalRequest -Context $context)) {
                Write-JsonResponse -Context $context -StatusCode 403 -Payload @{ ok = $false; error = "Local requests only" }
                continue
            }
            try {
                Invoke-InjectAccount -Context $context
            } catch {
                Write-JsonResponse -Context $context -StatusCode 500 -Payload @{ ok = $false; error = "Unexpected server error: $($_.Exception.Message)" }
            }
            continue
        }

        if ($request.Url.AbsolutePath -eq "/__dashboard/accounts-data" -and $request.HttpMethod -eq "GET") {
            if (-not (Is-LocalRequest -Context $context)) {
                Write-JsonResponse -Context $context -StatusCode 403 -Payload @{ ok = $false; error = "Local requests only" }
                continue
            }
            try {
                Invoke-LoadAccountData -Context $context
            } catch {
                Write-JsonResponse -Context $context -StatusCode 500 -Payload @{ ok = $false; error = "Unexpected server error: $($_.Exception.Message)" }
            }
            continue
        }

        if ($request.Url.AbsolutePath -eq "/__dashboard/accounts-summary" -and $request.HttpMethod -eq "GET") {
            if (-not (Is-LocalRequest -Context $context)) {
                Write-JsonResponse -Context $context -StatusCode 403 -Payload @{ ok = $false; error = "Local requests only" }
                continue
            }
            try {
                Invoke-LoadAccountsSummary -Context $context
            } catch {
                Write-JsonResponse -Context $context -StatusCode 500 -Payload @{ ok = $false; error = "Unexpected server error: $($_.Exception.Message)" }
            }
            continue
        }

        if ($request.Url.AbsolutePath -eq "/__dashboard/dashboard-rows" -and $request.HttpMethod -eq "GET") {
            if (-not (Is-LocalRequest -Context $context)) {
                Write-JsonResponse -Context $context -StatusCode 403 -Payload @{ ok = $false; error = "Local requests only" }
                continue
            }
            try {
                Invoke-LoadDashboardRows -Context $context
            } catch {
                Write-JsonResponse -Context $context -StatusCode 500 -Payload @{ ok = $false; error = "Unexpected server error: $($_.Exception.Message)" }
            }
            continue
        }

        if ($request.Url.AbsolutePath -eq "/__dashboard/wishlist" -and $request.HttpMethod -eq "GET") {
            if (-not (Is-LocalRequest -Context $context)) {
                Write-JsonResponse -Context $context -StatusCode 403 -Payload @{ ok = $false; error = "Local requests only" }
                continue
            }
            try {
                Invoke-GetWishlist -Context $context
            } catch {
                Write-JsonResponse -Context $context -StatusCode 500 -Payload @{ ok = $false; error = "Unexpected server error: $($_.Exception.Message)" }
            }
            continue
        }

        if ($request.Url.AbsolutePath -eq "/__dashboard/wishlist" -and $request.HttpMethod -eq "POST") {
            if (-not (Is-LocalRequest -Context $context)) {
                Write-JsonResponse -Context $context -StatusCode 403 -Payload @{ ok = $false; error = "Local requests only" }
                continue
            }
            try {
                Invoke-SaveWishlist -Context $context
            } catch {
                Write-JsonResponse -Context $context -StatusCode 500 -Payload @{ ok = $false; error = "Unexpected server error: $($_.Exception.Message)" }
            }
            continue
        }

        if ($request.Url.AbsolutePath -eq "/__dashboard/ui-prefs" -and $request.HttpMethod -eq "GET") {
            if (-not (Is-LocalRequest -Context $context)) {
                Write-JsonResponse -Context $context -StatusCode 403 -Payload @{ ok = $false; error = "Local requests only" }
                continue
            }
            try {
                Invoke-GetDashboardUiPrefs -Context $context
            } catch {
                Write-JsonResponse -Context $context -StatusCode 500 -Payload @{ ok = $false; error = "Unexpected server error: $($_.Exception.Message)" }
            }
            continue
        }

        if ($request.Url.AbsolutePath -eq "/__dashboard/ui-prefs" -and $request.HttpMethod -eq "POST") {
            if (-not (Is-LocalRequest -Context $context)) {
                Write-JsonResponse -Context $context -StatusCode 403 -Payload @{ ok = $false; error = "Local requests only" }
                continue
            }
            try {
                Invoke-SaveDashboardUiPrefs -Context $context
            } catch {
                Write-JsonResponse -Context $context -StatusCode 500 -Payload @{ ok = $false; error = "Unexpected server error: $($_.Exception.Message)" }
            }
            continue
        }

        if ($request.Url.AbsolutePath -eq "/__dashboard/account-shinedust/deduct" -and $request.HttpMethod -eq "POST") {
            if (-not (Is-LocalRequest -Context $context)) {
                Write-JsonResponse -Context $context -StatusCode 403 -Payload @{ ok = $false; error = "Local requests only" }
                continue
            }
            try {
                Invoke-DeductAccountShinedust -Context $context
            } catch {
                Write-JsonResponse -Context $context -StatusCode 500 -Payload @{ ok = $false; error = "Unexpected server error: $($_.Exception.Message)" }
            }
            continue
        }

        if ($request.Url.AbsolutePath -eq "/__dashboard/account-json/open" -and $request.HttpMethod -eq "POST") {
            if (-not (Is-LocalRequest -Context $context)) {
                Write-JsonResponse -Context $context -StatusCode 403 -Payload @{ ok = $false; error = "Local requests only" }
                continue
            }
            try {
                Invoke-OpenAccountJson -Context $context
            } catch {
                Write-JsonResponse -Context $context -StatusCode 500 -Payload @{ ok = $false; error = "Unexpected server error: $($_.Exception.Message)" }
            }
            continue
        }

        if (
            ($request.Url.AbsolutePath -eq "/__dashboard/account-trade-marks" -or $request.Url.AbsolutePath -eq "/__dashboard/account-card-marks") -and
            $request.HttpMethod -eq "GET"
        ) {
            if (-not (Is-LocalRequest -Context $context)) {
                Write-JsonResponse -Context $context -StatusCode 403 -Payload @{ ok = $false; error = "Local requests only" }
                continue
            }
            try {
                Invoke-GetAccountCardMarks -Context $context
            } catch {
                Write-JsonResponse -Context $context -StatusCode 500 -Payload @{ ok = $false; error = "Unexpected server error: $($_.Exception.Message)" }
            }
            continue
        }

        if (
            ($request.Url.AbsolutePath -eq "/__dashboard/account-trade-marks" -or $request.Url.AbsolutePath -eq "/__dashboard/account-card-marks") -and
            $request.HttpMethod -eq "POST"
        ) {
            if (-not (Is-LocalRequest -Context $context)) {
                Write-JsonResponse -Context $context -StatusCode 403 -Payload @{ ok = $false; error = "Local requests only" }
                continue
            }
            try {
                Invoke-SetAccountCardMarks -Context $context
            } catch {
                Write-JsonResponse -Context $context -StatusCode 500 -Payload @{ ok = $false; error = "Unexpected server error: $($_.Exception.Message)" }
            }
            continue
        }

        if ($request.Url.AbsolutePath -eq "/__dashboard/instances" -and $request.HttpMethod -eq "GET") {
            if (-not (Is-LocalRequest -Context $context)) {
                Write-JsonResponse -Context $context -StatusCode 403 -Payload @{ ok = $false; error = "Local requests only" }
                continue
            }
            try {
                Invoke-ListInstances -Context $context
            } catch {
                Write-JsonResponse -Context $context -StatusCode 500 -Payload @{ ok = $false; error = "Unexpected server error: $($_.Exception.Message)" }
            }
            continue
        }

        if ($request.Url.AbsolutePath -eq "/__dashboard/launch-instance" -and $request.HttpMethod -eq "POST") {
            if (-not (Is-LocalRequest -Context $context)) {
                Write-JsonResponse -Context $context -StatusCode 403 -Payload @{ ok = $false; error = "Local requests only" }
                continue
            }
            try {
                Invoke-LaunchInstance -Context $context
            } catch {
                Write-JsonResponse -Context $context -StatusCode 500 -Payload @{ ok = $false; error = "Unexpected server error: $($_.Exception.Message)" }
            }
            continue
        }

        if ($request.Url.AbsolutePath -eq "/__dashboard/card-images/status" -and $request.HttpMethod -eq "GET") {
            if (-not (Is-LocalRequest -Context $context)) {
                Write-JsonResponse -Context $context -StatusCode 403 -Payload @{ ok = $false; error = "Local requests only" }
                continue
            }
            try {
                Invoke-GetCardImagePrefetchStatus -Context $context
            } catch {
                Write-JsonResponse -Context $context -StatusCode 500 -Payload @{ ok = $false; error = "Unexpected server error: $($_.Exception.Message)" }
            }
            continue
        }

        if ($request.Url.AbsolutePath -eq "/__dashboard/card-images/prefetch" -and $request.HttpMethod -eq "POST") {
            if (-not (Is-LocalRequest -Context $context)) {
                Write-JsonResponse -Context $context -StatusCode 403 -Payload @{ ok = $false; error = "Local requests only" }
                continue
            }
            try {
                Invoke-StartCardImagePrefetch -Context $context
            } catch {
                Write-JsonResponse -Context $context -StatusCode 500 -Payload @{ ok = $false; error = "Unexpected server error: $($_.Exception.Message)" }
            }
            continue
        }

        if ($request.Url.AbsolutePath -eq "/__dashboard/card-images/prefetch/stop" -and $request.HttpMethod -eq "POST") {
            if (-not (Is-LocalRequest -Context $context)) {
                Write-JsonResponse -Context $context -StatusCode 403 -Payload @{ ok = $false; error = "Local requests only" }
                continue
            }
            try {
                Invoke-StopCardImagePrefetch -Context $context
            } catch {
                Write-JsonResponse -Context $context -StatusCode 500 -Payload @{ ok = $false; error = "Unexpected server error: $($_.Exception.Message)" }
            }
            continue
        }

        if ($request.HttpMethod -ne "GET") {
            Write-TextResponse -Context $context -StatusCode 405 -Body "Method not allowed"
            continue
        }

        $resolved = Resolve-RequestedPath -RawUrl $request.RawUrl
        if (-not $resolved -or -not (Test-Path -LiteralPath $resolved -PathType Leaf)) {
            Write-TextResponse -Context $context -StatusCode 404 -Body "Not found"
            continue
        }

        try {
            $bytes = [System.IO.File]::ReadAllBytes($resolved)
            $extension = [System.IO.Path]::GetExtension($resolved).ToLowerInvariant()
            $contentType = if ($mimeMap.ContainsKey($extension)) { $mimeMap[$extension] } else { "application/octet-stream" }

            $response = $context.Response
            $response.StatusCode = 200
            $response.ContentType = $contentType
            if ($extension -eq ".html" -or $extension -eq ".htm") {
                $response.Headers["Cache-Control"] = "no-cache, no-store, must-revalidate"
                $response.Headers["Pragma"] = "no-cache"
            }
            $response.ContentLength64 = $bytes.Length
            $response.OutputStream.Write($bytes, 0, $bytes.Length)
            $response.OutputStream.Close()
        }
        catch {
            Write-TextResponse -Context $context -StatusCode 500 -Body "Server error"
        }
    }
}
finally {
    $listener.Stop()
    $listener.Close()
    try {
        if (
            (Test-Path -LiteralPath $serverPidPath -PathType Leaf) -and
            ([System.IO.File]::ReadAllText($serverPidPath).Trim() -eq [string]$PID)
        ) {
            Remove-Item -LiteralPath $serverPidPath -Force
        }
    } catch {}
}
