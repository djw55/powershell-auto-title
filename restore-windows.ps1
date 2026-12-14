# restore-windows.ps1 - reopen the saved window layout in Windows Terminal.
# Standalone: does not require the autoPS profile to be loaded. Reads
# windows.json (same folder as this script) and opens one tab per folder.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File restore-windows.ps1
#   powershell -NoProfile -ExecutionPolicy Bypass -File restore-windows.ps1 -DryRun
param(
    [string]$LayoutFile = (Join-Path $PSScriptRoot 'windows.json'),
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $LayoutFile)) {
    Write-Host "no windows.json at $LayoutFile - run save-windows (with the profile installed) first"
    exit 1
}

$windows = @((Get-Content -LiteralPath $LayoutFile -Raw | ConvertFrom-Json))
if ($windows.Count -eq 0) {
    Write-Host "windows.json is empty"
    exit 1
}

$wt = Get-Command wt.exe -ErrorAction SilentlyContinue
if (-not $wt) {
    Write-Host "Windows Terminal (wt) not found; opening classic console windows..."
    foreach ($w in $windows) {
        Write-Host ("  " + $w.path)
        if (-not $DryRun) {
            Start-Process powershell -ArgumentList '-NoExit', '-Command', ("Set-Location -LiteralPath '{0}'" -f ($w.path -replace "'", "''"))
        }
    }
    exit 0
}

# One wt.exe call builds the whole tab set atomically (no race).
$wtArgs = @()
foreach ($w in $windows) {
    $wtArgs += 'new-tab'
    $wtArgs += '--title'; $wtArgs += $w.name
    $wtArgs += '-d';      $wtArgs += $w.path
    $wtArgs += ';'
}
if ($wtArgs.Count -gt 0) { $wtArgs = $wtArgs[0..($wtArgs.Count - 2)] }   # drop trailing ';'

if ($DryRun) {
    Write-Host ("would run: wt " + ($wtArgs -join ' '))
    exit 0
}

& $wt.Source $wtArgs
Write-Host ("opened {0} window(s) in Windows Terminal" -f $windows.Count)
