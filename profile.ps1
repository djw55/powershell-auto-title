# ============================================================
#  powershell-auto-title  (+ Matrix mode)
#  Auto-title every PowerShell window/tab to:
#      "<current folder>" - <machine>
#  and restyle the prompt with a Matrix theme, a git indicator,
#  a colorized directory listing, and a typewriter echo.
# ============================================================
#
# Works in Windows Terminal and the classic console, in admin and
# non-admin sessions, and in every tab. The prompt re-runs after each
# command, so the title tracks your current folder as you cd around.
#
# Install: save as your profile (or append to it):
#   Windows PowerShell 5.1:
#     C:\Users\<you>\Documents\WindowsPowerShell\Microsoft.PowerShell_profile.ps1
#   PowerShell 7:
#     C:\Users\<you>\Documents\PowerShell\Microsoft.PowerShell_profile.ps1

# ------------------------------------------------------------------
# Toggles (edit these, or flip the theme live with:  matrix / matrix on / matrix off)
# ------------------------------------------------------------------
# Matrix mode: black background, neon-green text, faint white accents.
# Set $false for the stock "PS C:\...>" look.
$MatrixMode = $true

# Show a short "digital rain" animation when a tab opens.
$MatrixRainBanner = $true

# Show the git branch (and a * when there are uncommitted changes) in
# the prompt, when the current folder is inside a git repo.
$GitIndicator = $true

# Colorize `ls` and `dir` (green directories, faint-white files).
# Set $false to restore the stock, pipe-friendly Get-ChildItem output.
$MatrixLister = $true

# Shorten long paths in the prompt to the last N folders.
# Set 0 to always show the full path.
$PathMaxFolders = 4

# Machine label shown after the dash in the title. Defaults to your
# computer name; set to any custom label to override:
#   $TitleMachine = "MyPC"
$TitleMachine = [System.Net.Dns]::GetHostName()

# ------------------------------------------------------------------
# Window layout (save/restore). Every window writes its current folder
# to state\<pid>.txt on each prompt; `save-windows` folds every live
# window's folder into windows.json; `restore-windows` reopens them.
# ------------------------------------------------------------------
# Folder that holds windows.json and the state/ files. Point this at
# your autoPS project dir so the layout is versioned with the profile.
$WindowLayoutDir  = 'C:\temp\vibin\powershell-auto-title'
$WindowLayoutFile = Join-Path $WindowLayoutDir 'windows.json'
$WindowStateDir   = Join-Path $WindowLayoutDir 'state'

# ------------------------------------------------------------------
# Matrix palette (ANSI 24-bit truecolor). Tweak these to taste.
# ------------------------------------------------------------------
$ESC = [char]27
$Matrix = @{
    Reset    = "$ESC[0m"
    Green    = "$ESC[38;2;0;255;65m"      # classic Matrix green (#00FF41)
    GreenDim = "$ESC[38;2;0;160;40m"      # dimmer green (git branch, executables)
    White    = "$ESC[38;2;205;220;210m"   # faint off-white (highlights)
    WhiteDim = "$ESC[38;2;130;150;140m"   # fainter hint (labels, plain files)
}

# OSC color escapes: unlike RawUI.BackgroundColor, these repaint the
# terminal's actual viewport background/foreground/cursor, which is what
# kills the classic console's navy-blue default. ST terminator is ESC "\".
$OSCbg    = "$ESC]11;rgb:00/00/00$ESC\"    # background -> true black
$OSCfg    = "$ESC]10;rgb:cd/dc/d2$ESC\"    # foreground -> faint off-white
$OSCcur   = "$ESC]12;rgb:00/ff/41$ESC\"    # cursor    -> matrix green
$OSCreset = "$ESC]110$ESC\$ESC]111$ESC\$ESC]112$ESC\"  # restore defaults

function Write-TerminalSeq {
    param([string]$Seq)
    try { [Console]::Write($Seq) } catch { }
}

# Prompt arrow: a fancy chevron in modern terminals, plain '>' elsewhere.
$Arrow = if ($env:WT_SESSION -or $env:TERM_PROGRAM) { [char]0x276F } else { '>' }

# Is git available on PATH? (checked once, cheap)
$script:GitAvailable = [bool](Get-Command git -ErrorAction SilentlyContinue)

# Last folder this window reported, so the prompt only rewrites the
# state file when the folder actually changes.
$script:LastReportedPath = $null

# ------------------------------------------------------------------
# Enable ANSI/VT processing in the legacy console host.
# Windows Terminal does this on its own; this only matters for the
# classic console (conhost), where PowerShell 5.1 leaves VT off by default.
# ------------------------------------------------------------------
if ($Host.Name -eq 'ConsoleHost' -and -not ('Win32.Console' -as [type])) {
    try {
        Add-Type -Namespace Win32 -Name Console -MemberDefinition @'
[DllImport("kernel32.dll", SetLastError = true)]
public static extern IntPtr GetStdHandle(int nStdHandle);
[DllImport("kernel32.dll", SetLastError = true)]
public static extern bool GetConsoleMode(IntPtr hConsoleHandle, out uint lpMode);
[DllImport("kernel32.dll", SetLastError = true)]
public static extern bool SetConsoleMode(IntPtr hConsoleHandle, uint dwMode);
'@
        $h = [Win32.Console]::GetStdHandle(-11)          # STD_OUTPUT_HANDLE
        $mode = [uint32]0
        if ([Win32.Console]::GetConsoleMode($h, [ref]$mode)) {
            # ENABLE_VIRTUAL_TERMINAL_PROCESSING = 0x0004
            [void][Win32.Console]::SetConsoleMode($h, $mode -bor 0x0004)
        }
    } catch {
        # No VT support; ANSI codes simply won't render and colors fall back.
    }
}

# ------------------------------------------------------------------
# Helpers
# ------------------------------------------------------------------

# Clear the screen without throwing when output is redirected.
function Clear-MatrixScreen {
    if (-not [Console]::IsOutputRedirected) {
        try { [Console]::Clear() } catch { }
    }
}

# Shorten a path to its drive + last N folders:  C:\...\a\b\c
function Format-PathShort {
    param([string]$Path, [int]$MaxFolders = 3)
    if ($MaxFolders -le 0) { return $Path }
    $parts = @($Path -split '\\')
    if ($parts.Count -le $MaxFolders + 2) { return $Path }
    $keep = ($parts[-$MaxFolders..-1]) -join '\'
    return $parts[0] + '\...\' + $keep
}

# Current git branch (or 'detached'), or $null outside a repo.
# Sets $script:GitDirty so the prompt can mark uncommitted changes.
function Get-GitBranch {
    $script:GitDirty = $false
    if (-not $GitIndicator -or -not $script:GitAvailable) { return $null }
    $out = & git status --porcelain -b 2>$null
    if ($LASTEXITCODE -ne 0 -or -not $out) { return $null }
    $lines = @($out)
    $head = $lines[0]
    if (-not $head -or -not $head.StartsWith('##')) { return $null }
    $branch = $head.Substring(3)
    if ($branch.StartsWith('HEAD')) { $branch = 'detached' }
    else { $branch = ($branch -split '\.\.\.')[0] }
    $script:GitDirty = ($lines.Count -gt 1)
    return $branch
}

# ------------------------------------------------------------------
# The prompt. Re-runs after every command.
# ------------------------------------------------------------------
function prompt {
    $loc = $executionContext.SessionState.Path.CurrentLocation

    # Window/tab title (always applied, Matrix mode or not)
    $host.UI.RawUI.WindowTitle = '"{0}" - {1}' -f $loc, $TitleMachine

    # Report this window's folder for save-windows (filesystem only,
    # written once per change; live-PID cross-reference keeps it honest).
    try {
        if ($WindowStateDir -and $loc.Path -match '^[A-Za-z]:\\' -and $loc.Path -ne $script:LastReportedPath) {
            if (-not (Test-Path -LiteralPath $WindowStateDir)) {
                New-Item -ItemType Directory -Path $WindowStateDir -Force | Out-Null
            }
            Set-Content -LiteralPath (Join-Path $WindowStateDir ($PID.ToString() + '.txt')) -Value $loc.Path -ErrorAction Stop
            $script:LastReportedPath = $loc.Path
        }
    } catch { }

    if (-not $MatrixMode) {
        return "PS $loc$('>' * ($NestedPromptLevel + 1)) "
    }

    # Matrix prompt: neon-green path, dim-green git, faint-white machine.
    $path = $loc.Path
    if ([string]::IsNullOrEmpty($path)) { $path = $loc.ToString() }
    $path = Format-PathShort -Path $path -MaxFolders $PathMaxFolders
    if ($path.StartsWith($HOME, [System.StringComparison]::OrdinalIgnoreCase)) {
        $path = '~' + $path.Substring($HOME.Length)
    }

    $git = ''
    $branch = Get-GitBranch
    if ($branch) {
        $mark = if ($script:GitDirty) { "$($Matrix.White)*" } else { '' }
        $git = " $($Matrix.WhiteDim)($($Matrix.GreenDim)$branch$mark$($Matrix.WhiteDim))"
    }

    "$($Matrix.Green)$path$git $($Matrix.WhiteDim)$TitleMachine $($Matrix.Green)$Arrow$($Matrix.Reset) "
}

# ------------------------------------------------------------------
# Colorized directory listing (replaces `ls` and `dir`).
# ------------------------------------------------------------------
function Get-MatrixChildItem {
    [CmdletBinding()]
    param(
        [Parameter(Position = 0)]
        [string[]]$Path = '.',
        [switch]$Force,
        [switch]$Hidden,
        [switch]$Recurse,
        [switch]$Name,
        [string]$Filter
    )
    $gci = @{}
    if ($Force)   { $gci.Force   = $true }
    if ($Hidden)  { $gci.Hidden  = $true }
    if ($Recurse) { $gci.Recurse = $true }
    if ($Filter)  { $gci.Filter  = $Filter }

    $items = Get-ChildItem -Path $Path @gci -ErrorAction SilentlyContinue

    # Matrix off (or lister off): behave like the stock cmdlet.
    if (-not ($MatrixMode -and $MatrixLister)) {
        if ($Name) { $items | ForEach-Object { $_.Name } } else { $items }
        return
    }

    if ($Name) {
        foreach ($it in $items) { Write-Host $it.Name }
        return
    }

    $sorted = $items | Sort-Object @{Expression = {-not $_.PSIsContainer}}, Name
    foreach ($it in $sorted) {
        if ($it.PSIsContainer) {
            Write-Host ($Matrix.Green + $it.Name + '/' + $Matrix.Reset)
        } elseif ($it.Extension -in '.exe', '.dll', '.cmd', '.bat', '.ps1', '.psm1', '.sh', '.com') {
            Write-Host ($Matrix.GreenDim + $it.Name + $Matrix.Reset)
        } else {
            Write-Host ($Matrix.WhiteDim + $it.Name + $Matrix.Reset)
        }
    }
}

if ($MatrixLister) {
    Remove-Item Alias:\ls  -ErrorAction SilentlyContinue
    Remove-Item Alias:\dir -ErrorAction SilentlyContinue
    Set-Alias -Name ls  -Value Get-MatrixChildItem -Scope Global -Force
    Set-Alias -Name dir -Value Get-MatrixChildItem -Scope Global -Force
}

# ------------------------------------------------------------------
# Typewriter echo: prints text one character at a time in green.
# ------------------------------------------------------------------
function matrix-echo {
    param([Parameter(ValueFromPipeline = $true)][string]$Text)
    process {
        if ([Console]::IsOutputRedirected) {
            Write-Host ($Matrix.Green + $Text)
            return
        }
        foreach ($ch in $Text.ToCharArray()) {
            Write-Host -NoNewline ($Matrix.Green + $ch + $Matrix.Reset)
            Start-Sleep -Milliseconds (Get-Random -Minimum 8 -Maximum 35)
        }
        Write-Host ''
    }
}
Set-Alias mecho matrix-echo

# ------------------------------------------------------------------
# Live theme controls
# ------------------------------------------------------------------
function Set-MatrixColors {
    $Host.UI.RawUI.BackgroundColor = 'Black'
    $Host.UI.RawUI.ForegroundColor = 'Green'
    [Console]::BackgroundColor = 'Black'
    [Console]::ForegroundColor = 'Green'
    # OSC 10/11/12 actually repaint the terminal viewport (works in
    # Windows Terminal and in the classic console once VT is enabled).
    Write-TerminalSeq $OSCbg
    Write-TerminalSeq $OSCfg
    Write-TerminalSeq $OSCcur
}

function Enable-MatrixTheme {
    $script:MatrixMode = $true
    Set-MatrixColors
    Clear-MatrixScreen
    Write-Host "$($Matrix.Green)matrix mode on  (black background, green prompt)$($Matrix.Reset)"
}

function Disable-MatrixTheme {
    $script:MatrixMode = $false
    # Restore the terminal's own default colors (back to the classic
    # navy background or your Windows Terminal scheme), then repaint.
    Write-TerminalSeq $OSCreset
    try { [Console]::ResetColor() } catch { }
    try { $Host.UI.RawUI.ResetColor() } catch { }
    Clear-MatrixScreen
    Write-Host "matrix mode off  (default colors, stock prompt)"
}

# "matrix" toggles, "matrix on"/"matrix off" force, "matrix help" lists commands.
function matrix {
    param([string]$Action = '')
    # NOTE: the parameter must NOT be named $Switch. Inside a switch
    # statement PowerShell's automatic $switch variable shadows it, so
    # the switch silently matches nothing. We use if/elseif instead.
    if ($Action -eq 'on') {
        Enable-MatrixTheme
    } elseif ($Action -eq 'off') {
        Disable-MatrixTheme
    } elseif ($Action -eq 'help') {
        matrix-help
    } else {
        if ($script:MatrixMode) { Disable-MatrixTheme } else { Enable-MatrixTheme }
    }
}

function matrix-help {
    $m = $Matrix
    Write-Host "$($m.Green)matrix commands:$($m.Reset)"
    Write-Host "  $($m.WhiteDim)matrix$($m.Reset)               toggle matrix mode"
    Write-Host "  $($m.WhiteDim)matrix on | off$($m.Reset)      force on or off"
    Write-Host "  $($m.WhiteDim)matrix help$($m.Reset)          this list"
    Write-Host "  $($m.WhiteDim)mecho <text>$($m.Reset)         typewriter text (matrix-echo)"
    Write-Host "  $($m.WhiteDim)ls | dir$($m.Reset)             colorized listing"
    Write-Host "  $($m.WhiteDim)rain$($m.Reset)                 replay the digital rain"
    Write-Host "  $($m.WhiteDim)save-windows$($m.Reset)         snapshot open windows' folders"
    Write-Host "  $($m.WhiteDim)restore-windows$($m.Reset)      reopen them in Windows Terminal"
    Write-Host "  $($m.WhiteDim)windows$($m.Reset)              show the saved layout"
    Write-Host ''
    Write-Host "$($m.Green)toggles (edit the top of profile.ps1):$($m.Reset)"
    Write-Host "  $($m.WhiteDim)MatrixMode, MatrixRainBanner, GitIndicator, MatrixLister, PathMaxFolders$($m.Reset)"
}
Set-Alias mhelp matrix-help

# ------------------------------------------------------------------
# "Digital rain" banner, shown once when a tab opens (or run: rain).
# ------------------------------------------------------------------
function Show-MatrixRain {
    param([int]$DurationMs = 1200)

    if ([Console]::IsOutputRedirected) { return }

    $glyphs = [char[]](0x30A1..0x30F6)                 # katakana block
    $width  = [Console]::WindowWidth
    if ($width -le 0) { $width = 80 }
    $height = [Math]::Min(12, [Console]::WindowHeight - 2)

    $cols = @(foreach ($i in 1..$width) { Get-Random -Minimum 0 -Maximum $height })
    $sw   = [System.Diagnostics.Stopwatch]::StartNew()

    while ($sw.ElapsedMilliseconds -lt $DurationMs) {
        [Console]::SetCursorPosition(0, 0)
        $sb = New-Object System.Text.StringBuilder
        for ($y = 0; $y -lt $height; $y++) {
            for ($x = 0; $x -lt $width; $x++) {
                $d = ($y - $cols[$x] + $height) % $height
                if     ($d -eq 0) { [void]$sb.Append($Matrix.White    + $glyphs[(Get-Random -Maximum $glyphs.Length)]) }
                elseif ($d -le 4) { [void]$sb.Append($Matrix.Green    + $glyphs[(Get-Random -Maximum $glyphs.Length)]) }
                elseif ($d -le 6) { [void]$sb.Append($Matrix.GreenDim + $glyphs[(Get-Random -Maximum $glyphs.Length)]) }
                else              { [void]$sb.Append(' ') }
            }
            [void]$sb.Append("`n")
        }
        [Console]::Write($sb.ToString())
        for ($i = 0; $i -lt $width; $i++) {
            if ((Get-Random -Maximum 100) -lt 70) { $cols[$i] = ($cols[$i] + 1) % $height }
        }
        Start-Sleep -Milliseconds 40
    }
}

function rain {
    Show-MatrixRain -DurationMs 1200
    Clear-MatrixScreen
}

# ------------------------------------------------------------------
# Window layout: save / restore / show
# ------------------------------------------------------------------
function Get-AutoPSWindows {
    # Read windows.json (the canonical layout) if it exists.
    if (-not (Test-Path -LiteralPath $WindowLayoutFile)) { return @() }
    try {
        $raw = Get-Content -LiteralPath $WindowLayoutFile -Raw
        if ($raw.Trim()) {
            return @($raw | ConvertFrom-Json)
        }
    } catch { }
    return @()
}

function Save-AutoPSWindows {
    # Snapshot every LIVE window's current folder into windows.json.
    # Only folders of currently-running powershell/pwsh processes count,
    # so a closed window drops out automatically. Requires the profile
    # (which writes state\<pid>.txt) to be loaded in those windows.
    $liveIds = @(Get-Process powershell, pwsh -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
    if (-not (Test-Path -LiteralPath $WindowStateDir)) {
        Write-Host "no window state yet - is this profile installed in your windows?"
        return
    }
    $dirs = @()
    foreach ($f in Get-ChildItem -LiteralPath $WindowStateDir -Filter '*.txt') {
        $pidKey = [System.IO.Path]::GetFileNameWithoutExtension($f.Name)
        if ($pidKey -notin $liveIds) { continue }   # window closed: skip
        $p = (Get-Content -LiteralPath $f.FullName -Raw).Trim()
        if ($p -and $p -notin $dirs) { $dirs += $p }
    }
    if ($dirs.Count -eq 0) {
        Write-Host "no live windows reported a folder"
        return
    }
    $layout = @($dirs | Sort-Object | ForEach-Object {
        $name = Split-Path -Leaf $_
        if (-not $name) { $name = $_ }
        [pscustomobject]@{ name = $name; path = $_ }
    })
    $layout | ConvertTo-Json | Set-Content -LiteralPath $WindowLayoutFile -Encoding UTF8
    Write-Host ("saved {0} window(s) to {1}" -f $layout.Count, $WindowLayoutFile)
}

function Restore-AutoPSWindows {
    [CmdletBinding()]
    param([switch]$DryRun)
    # Reopen each folder in windows.json as a Windows Terminal tab.
    $windows = Get-AutoPSWindows
    if ($windows.Count -eq 0) {
        Write-Host "windows.json is empty or missing - run save-windows first"
        return
    }
    $wt = Get-Command wt.exe -ErrorAction SilentlyContinue
    if (-not $wt) {
        Write-Host "Windows Terminal (wt) not found; opening classic console windows..."
        foreach ($w in $windows) {
            if ($DryRun) { Write-Host ("would open: " + $w.path); continue }
            Start-Process powershell -ArgumentList '-NoExit', '-Command', ("Set-Location -LiteralPath '{0}'" -f ($w.path -replace "'", "''"))
        }
        return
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
        return
    }
    & $wt.Source $wtArgs
    Write-Host ("opened {0} window(s) in Windows Terminal" -f $windows.Count)
}

function Show-AutoPSWindows {
    $windows = Get-AutoPSWindows
    if ($windows.Count -eq 0) {
        Write-Host "windows.json is empty or missing - run save-windows first"
        return
    }
    $windows | ForEach-Object { "{0,-32} {1}" -f $_.name, $_.path }
}

Set-Alias save-windows    Save-AutoPSWindows
Set-Alias restore-windows Restore-AutoPSWindows
Set-Alias windows         Show-AutoPSWindows

# ------------------------------------------------------------------
# Apply on load (only in a real interactive console).
# ------------------------------------------------------------------
if ($MatrixMode -and $Host.Name -eq 'ConsoleHost' -and -not [Console]::IsOutputRedirected) {
    try {
        Set-MatrixColors
        [Console]::Clear()                              # repaint black/green
        if ($MatrixRainBanner) { Show-MatrixRain; [Console]::Clear() }
    } catch {
        # Headless or unusual host: skip the paint job, keep the prompt.
    }
}
