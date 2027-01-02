param(
    [int]$Port = 8081,
    [string]$Root = (Get-Location).Path,
    [switch]$LaunchDashboard,
    [int]$PrimaryPort = 0,
    [string]$HtmlVersion = "0",
    [int]$IdleTimeoutSec = 600
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$resolvedRoot = [System.IO.Path]::GetFullPath($Root)
$cardDbExe = Join-Path $resolvedRoot "Helper\carddb.exe"
if (-not (Test-Path -LiteralPath $cardDbExe -PathType Leaf)) {
    throw "Helper\carddb.exe not found at $cardDbExe"
}

if ($LaunchDashboard) {
    $launchArgs = @("--root", $resolvedRoot, "launch-dashboard", "--html-version", $HtmlVersion, "--idle-timeout-secs", "$IdleTimeoutSec")
    if ($PrimaryPort -gt 0) {
        $launchArgs += @("--port", "$PrimaryPort")
    }
    & $cardDbExe @launchArgs
    exit $LASTEXITCODE
}

& $cardDbExe --root $resolvedRoot serve --port $Port --legacy-port 0 --idle-timeout-secs $IdleTimeoutSec
exit $LASTEXITCODE
