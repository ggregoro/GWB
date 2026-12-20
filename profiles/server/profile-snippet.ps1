# GWB server profile snippet - same shared aliases as `default`.
# No server-specific shell activation needed (restic needs none).
# Keep this idempotent and side-effect-free beyond function/alias/
# prompt definitions.

# The MSIX-packaged PowerShell app (and elevated/"Run as administrator"
# launches in general) can start the shell in C:\Windows\System32
# regardless of any shortcut or Windows Terminal startingDirectory
# setting - confirmed directly (a taskbar pin resolving to
# Microsoft.PowerShell_8wekyb3d8bbwe!App, no Windows Terminal settings
# involved at all). Reset only when that's literally where we landed, so
# a deliberate "start here" shortcut elsewhere is never overridden.
if ($PWD.Path -eq (Join-Path $env:SystemRoot "System32")) {
    Set-Location $env:USERPROFILE
}

if (Get-Command eza -ErrorAction SilentlyContinue) {
    # PowerShell ships a built-in `ls` -> Get-ChildItem alias, and alias
    # resolution always wins over a same-named function - confirmed
    # directly (a function alone silently never gets invoked via bare
    # `ls`, even though `Get-Command ls -All` shows both registered).
    # `ll`/`la` don't collide with any built-in alias, so they're fine.
    # `--hyperlink` (OSC 8, Ctrl-click to open) is on `ll`/`la` only, not
    # plain `ls` - mirrors GLB's own default (added there 2026-08-18).
    Remove-Item -Path Alias:ls -Force -ErrorAction SilentlyContinue
    function ls  { eza --icons --group-directories-first @args }
    function ll  { eza --icons --group-directories-first --hyperlink -lah @args }
    function la  { eza --icons --group-directories-first --hyperlink -a @args }
}

if (Get-Command bat -ErrorAction SilentlyContinue) {
    Set-Alias -Name cat -Value bat -Option AllScope -Force
}

if (Get-Command fzf -ErrorAction SilentlyContinue) {
    $env:FZF_DEFAULT_OPTS = "--height 40% --layout=reverse --border"
}

if (Get-Module -ListAvailable -Name PSFzf) {
    # An Application Control policy (Windows Defender Application Control,
    # Smart App Control, or a similar third-party policy) can block
    # PSFzf.dll from loading (Import-Module fails with 0x800711C7) even
    # though the module installed fine - a machine security policy GWB
    # can't and shouldn't work around (same "not GWB's to fix" stance as
    # IPBan in the server profile). Fail quietly so a blocked policy
    # doesn't throw errors on every shell startup.
    $GwbPsFzfLoaded = $false
    try {
        Import-Module PSFzf -ErrorAction Stop
        Set-PsFzfOption -PSReadlineChordProvider 'Ctrl+f' -PSReadlineChordReverseHistory 'Ctrl+r'
        $GwbPsFzfLoaded = $true
    } catch {
        # Blocked by policy (or some other load failure) - fall through to
        # the plain fzf.exe fallback below instead of losing Ctrl+f/Ctrl+r
        # entirely.
    }

    # Confirmed directly: when Application Control blocks PSFzf.dll, the
    # signed fzf.exe binary itself still runs fine - only the PowerShell
    # module assembly fails the policy's code-integrity check. So when the
    # module didn't load, wire up the same two keybindings by hand,
    # shelling out to fzf.exe directly instead of going through PSFzf's
    # own DLL. Deliberately simpler than PSFzf's real behavior (current
    # directory only for Ctrl+f, not a full recursive/provider-aware
    # search) - a fallback, not a reimplementation.
    if (-not $GwbPsFzfLoaded -and (Get-Command fzf -ErrorAction SilentlyContinue)) {
        Set-PSReadLineKeyHandler -Key Ctrl+r -ScriptBlock {
            $GwbHistoryPath = (Get-PSReadLineOption).HistorySavePath
            if (-not (Test-Path $GwbHistoryPath)) { return }
            $GwbSelection = Get-Content $GwbHistoryPath | Where-Object { $_.Trim() } |
                Select-Object -Unique | fzf --height 40% --layout=reverse --border --tac
            if ($GwbSelection) {
                [Microsoft.PowerShell.PSConsoleReadLine]::RevertLine()
                [Microsoft.PowerShell.PSConsoleReadLine]::Insert($GwbSelection)
            }
        }
        Set-PSReadLineKeyHandler -Key Ctrl+f -ScriptBlock {
            $GwbSelection = Get-ChildItem -Name -ErrorAction SilentlyContinue |
                fzf --height 40% --layout=reverse --border
            if ($GwbSelection) {
                [Microsoft.PowerShell.PSConsoleReadLine]::Insert($GwbSelection)
            }
        }
    }
    Remove-Variable -Name GwbPsFzfLoaded -ErrorAction SilentlyContinue
}

if (Get-Module -ListAvailable -Name Terminal-Icons) {
    Import-Module Terminal-Icons
}

# PSReadLine ships with PowerShell 7 - nothing to install, just
# configure it. Predictive text needs a console with virtual-terminal
# support, which not every context has (e.g. output redirected/piped).
# Confirmed directly: -ErrorAction SilentlyContinue alone does NOT
# suppress the resulting message there (PSReadLine writes it in a way
# that bypasses the normal error-record pipeline) - only promoting it
# to a terminating error via -ErrorAction Stop and catching it does.
if (Get-Module -ListAvailable -Name PSReadLine) {
    try {
        Set-PSReadLineOption -PredictionSource History -PredictionViewStyle ListView -ErrorAction Stop
    } catch {
        # No VT-capable console here - leave PSReadLine at its defaults.
    }
}

# winget installs Far Manager as a registered GUI app, not a PATH entry
# (unlike its CLI tools, which winget shims onto PATH automatically) -
# confirmed via its registry Uninstall key's InstallLocation.
$GwbFarExe = Join-Path $env:ProgramFiles "Far Manager\Far.exe"
if (Test-Path $GwbFarExe) {
    function far { & $GwbFarExe @args }
}
Remove-Variable -Name GwbFarExe -ErrorAction SilentlyContinue

# winget installs the `file` MIME-type-detection tool (needed by
# yazi's previewer - without it, every preview fails with "Cannot find
# 'file' to detect the file's MIME type.") but does not add it to PATH -
# confirmed directly (it's an Inno Setup installer, not PATH-shimmed the
# way winget's CLI-tool installers are). Add its directory explicitly,
# same "winget doesn't PATH-shim this" pattern already handled for Far
# Manager - guarded so this is a no-op if it isn't installed or its
# directory is already on PATH.
$GwbFileBin = Join-Path ${env:ProgramFiles(x86)} "GnuWin32\bin"
if ((Test-Path (Join-Path $GwbFileBin "file.exe")) -and ($env:Path -notlike "*$GwbFileBin*")) {
    $env:Path = "$env:Path;$GwbFileBin"
}
Remove-Variable -Name GwbFileBin -ErrorAction SilentlyContinue

if (Get-Command git -ErrorAction SilentlyContinue) {
    # Git shortcuts - the same names and commands as GLB's shell aliases.
    # PowerShell aliases can't carry arguments, so each one is a small
    # function; @args passes along whatever is typed after it
    # (`gc "message"`, `ga .`, `gcheck main`).
    # `gc` (Get-Content) and `gp` (Get-ItemProperty) are built-in
    # aliases, and an alias always wins over a same-named function (see
    # `ls` above), so those two are removed first. Get-Content and
    # Get-ItemProperty themselves still work by their full names.
    # GLB's `gcredential` (credential.helper store) is left out on
    # purpose: Git for Windows already uses Git Credential Manager, and
    # `store` would replace it with a plain-text password file.
    Remove-Item -Path Alias:gc -Force -ErrorAction SilentlyContinue
    Remove-Item -Path Alias:gp -Force -ErrorAction SilentlyContinue
    function gs     { git status @args }
    function ga     { git add @args }
    function gc     { git commit -m @args }
    function gp     { git push @args }
    function gpl    { git pull @args }
    function gst    { git stash @args }
    function gsp    { git stash; git pull @args }
    function gfo    { git fetch origin @args }
    function gcheck { git checkout @args }
}

if (Get-Command starship -ErrorAction SilentlyContinue) {
    Invoke-Expression ((&starship init powershell) -join "`n")
}
