# powershell-auto-title

Auto-title every PowerShell window and tab to show the current folder and
machine name, and (optionally) restyle the prompt with a Matrix theme.

```
"<current folder>" - <machine>
```

The title updates automatically as you `cd` around, because it re-runs on
every prompt. Works in **Windows Terminal** and the classic console, in
**admin** and non-admin sessions, and in **every tab**.

There's also a local [control.html](control.html) that lists every toggle
and command in one page. Open it in any browser.

## Matrix mode

Matrix mode is on by default and gives the console a Matrix look:

- Black background
- Neon green text (the classic `#00FF41`)
- Faint white hints for the machine label
- A short "digital rain" animation when a tab opens
- A green prompt like `C:\Users\you\projects [MyPC] >`

The prompt stays fully legible: green path, faint white machine name,
green arrow. Nothing is obscured.

### Toggles

At the top of `profile.ps1`:

```powershell
$MatrixMode       = $true    # set $false for the stock "PS C:\...>" look
$MatrixRainBanner = $true    # set $false to skip the opening animation
$GitIndicator     = $true    # show git branch + * (uncommitted) in the prompt
$MatrixLister     = $true    # colorize `ls` / `dir`
$PathMaxFolders   = 4        # shorten long paths to the last N folders (0 = full)
```

You can also flip it live at the prompt:

```powershell
matrix          # toggle on/off
matrix on       # force on
matrix off      # force off
matrix help     # list every command (alias: mhelp)
```

### The cool stuff

Beyond the colors and title:

- **Git indicator** — when the current folder is inside a git repo, the
  prompt shows the branch in dim green and a faint-white `*` when there
  are uncommitted changes:

  ```
  C:\...\powershell-auto-title (main*) Riggs >
  ```

- **Colorized `ls` / `dir`** — directories in neon green with a trailing
  `/`, scripts and executables in dim green, other files in faint white.
  It still accepts the usual switches (`-Force`, `-Recurse`, `-Name`,
  `-Filter`, `-Path`). Set `$MatrixLister = $false` for stock output.

- **Typewriter echo** — `mecho "text"` (or `matrix-echo`) prints text one
  character at a time in green:

  ```powershell
  mecho "wake up, neo..."
  ```

- **`rain`** — replay the digital-rain animation any time.

- **Short paths** — long paths collapse to the last `$PathMaxFolders`
  folders (`C:\...\a\b\c`) so deep directories don't crowd the prompt.

### Customize the colors

The palette is an ANSI truecolor block at the top of `profile.ps1`:

```powershell
$Matrix = @{
    Reset    = "$ESC[0m"
    Green    = "$ESC[38;2;0;255;65m"      # classic Matrix green (#00FF41)
    GreenDim = "$ESC[38;2;0;160;40m"      # git branch, executables, rain trails
    White    = "$ESC[38;2;205;220;210m"   # dirty mark, highlights
    WhiteDim = "$ESC[38;2;130;150;140m"   # machine label, plain files
}
```

Edit any RGB value to taste.

### Fonts

The profile can't change the console font (that's a Windows Terminal
setting). For the best look use a monospace font. Cascadia Mono, the
Windows Terminal default, is great. For fancier prompt glyphs (like the
chevron arrow in PowerShell 7), install any Nerd Font and set it as the
profile's font face.

The default font size is 19 pt, set on the Windows PowerShell profile in
`settings.json` (the Windows Terminal config shipped with this repo). Change
`"font": { "size": N }` there and open a new tab to pick it up.

## Why

By default, Windows Terminal names every PowerShell tab "Windows
PowerShell" (or "PowerShell"). With several tabs open you can't tell them
apart. This sets each tab's title to the folder you're in plus the machine
name, so you always know where a tab is running from.

## Install

Save `profile.ps1` as your PowerShell profile:

| Shell                  | Profile path                                                          |
| ---------------------- | --------------------------------------------------------------------- |
| Windows PowerShell 5.1 | `C:\Users\<you>\Documents\WindowsPowerShell\Microsoft.PowerShell_profile.ps1` |
| PowerShell 7 (pwsh)    | `C:\Users\<you>\Documents\PowerShell\Microsoft.PowerShell_profile.ps1` |

If your profile already exists, **append** the contents of `profile.ps1`
instead of overwriting it. If not, create the file (and its folder).

Then restart PowerShell (or run `. $PROFILE`) and open a tab.

## Customize the machine label

The title uses your computer name by default. To use a different label,
say to pretty-case it, edit this line at the top of `profile.ps1`:

```powershell
$TitleMachine = "MyPC"
```

## Save & restore your window layout

The profile now remembers which folder every window is in, so you can
tear down all your windows (or reboot) and reopen them exactly where
they were.

Every window writes its current folder to `state\<pid>.txt` on each
`cd` (keyed by the PowerShell process id, so a closed window drops out
automatically). Three commands manage the layout:

```powershell
save-windows      # snapshot every open window's folder into windows.json
restore-windows   # reopen each folder as a Windows Terminal tab
windows           # show the current saved layout
```

`restore-windows` opens one `wt` tab per folder (falling back to classic
console windows when Windows Terminal is missing). If you don't want to
touch anything yet, run `restore-windows -DryRun` to see the exact
`wt` command it would issue.

There is also a standalone [restore-windows.ps1](restore-windows.ps1) that
needs no profile at all — handy right after a fresh reboot, before the
profile is installed:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File restore-windows.ps1
```

Layout files live next to this profile (point `$WindowLayoutDir`
elsewhere at the top of `profile.ps1` if you prefer):

- `windows.json` — the canonical layout (name + path per window)
- `state\` — transient per-window reports, gitignored

`windows.json` is seeded with the project folders under `C:\temp\vibin`;
edit it by hand or run `save-windows` once the profile is installed to
capture your real windows.

## How it works

PowerShell calls the `prompt` function after every command. This overrides
it to set the console window title (`$host.UI.RawUI.WindowTitle`) to the
current location plus the machine name, then returns the prompt string
(stock or Matrix, depending on `$MatrixMode`).

Windows Terminal reads that window title as the tab title (unless a profile
sets `suppressApplicationTitle` to `true`, which is off by default).

Matrix colors use ANSI 24-bit escape codes. The profile enables virtual
terminal processing on the classic console host via a small P/Invoke, so
the colors render there too, not just in Windows Terminal. If VT isn't
available, the prompt falls back to plain text and the stock colors.

The rain banner, screen repaint, and typewriter animation all guard on
`[Console]::IsOutputRedirected`, so the profile is safe to dot-source in
scripts and CI without throwing.

## FAQ

- **Does it work in admin windows?** Yes, as long as you run PowerShell as
  your own user account. Elevation doesn't change where your profile lives.
- **Every tab?** Yes, each tab is its own PowerShell process and loads the
  same profile.
- **PowerShell 5.1 and 7?** Both. Only the profile path differs (see the
  table above); the snippet itself is identical.
- **Wrong casing?** If the auto-detected name shows all-caps, set
  `$TitleMachine` to the exact label you want and it will be used as-is.
- **Don't want the animation?** Set `$MatrixRainBanner = $false`.
- **Want stock `ls` back?** Set `$MatrixLister = $false`.
- **Matrix colors not showing in the classic console?** Update Windows, or
  use Windows Terminal, which always supports them.
- **Prompt shows `>` instead of a chevron?** The fancy chevron appears in
  Windows Terminal and PowerShell 7. The classic console gets a plain `>`.

## License

MIT. See [LICENSE](LICENSE).
