# Tests for the git shortcuts (gs, ga, gc, ...) in every profile snippet.
# The git block removes the built-in `gc` / `gp` aliases, so it runs in a
# separate, clean pwsh process (never in the Pester session itself), against
# a throwaway repo under $env:TEMP. Mirrors GLB's git aliases.

BeforeDiscovery {
    $script:snippetProfiles = @("default", "developer", "server")
}

BeforeAll {
    . (Join-Path $PSScriptRoot "TestHelpers.ps1")

    # The snippet as a whole can't be run here (it starts the prompt,
    # loads modules, ...), so pull out just the git-shortcuts block: the
    # top-level `if` that defines `gs`.
    function Get-GitBlock {
        param([Parameter(Mandatory)][string]$ProfileName)
        $path = Join-Path $Script:GwbRoot "profiles\$ProfileName\profile-snippet.ps1"
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($path, [ref]$null, [ref]$null)
        $block = $ast.EndBlock.Statements | Where-Object {
            $_ -is [System.Management.Automation.Language.IfStatementAst] -and
            $_.Extent.Text -match 'function gs\s'
        }
        return $block.Extent.Text
    }

    # Run the block plus some test commands in a fresh pwsh, inside $Repo.
    function Invoke-InCleanShell {
        param([string]$Block, [string]$Repo, [string]$Commands)
        $script = Join-Path $script:root "run.ps1"
        Set-Content -Path $script -Value "Set-Location '$Repo'`n$Block`n$Commands"
        return (pwsh -NoProfile -NonInteractive -File $script 2>&1) -join "`n"
    }
}

Describe "git shortcuts (<_> profile)" -ForEach $snippetProfiles {
    BeforeAll {
        $script:block = Get-GitBlock -ProfileName $_
    }

    BeforeEach {
        $script:root = Join-Path $env:TEMP "gwb-pester-gitaliases-$([guid]::NewGuid())"
        $script:repo = Join-Path $script:root "repo"
        New-Item -ItemType Directory -Path $script:repo -Force | Out-Null

        # An empty git config, so the machine's own settings play no part.
        $emptyConfig = Join-Path $script:root "gitconfig"
        New-Item -ItemType File -Path $emptyConfig | Out-Null
        $script:savedEnv = @{}
        $testEnv = @{
            GIT_CONFIG_GLOBAL   = $emptyConfig
            GIT_CONFIG_SYSTEM   = $emptyConfig
            GIT_AUTHOR_NAME     = "t"
            GIT_AUTHOR_EMAIL    = "t@example.com"
            GIT_COMMITTER_NAME  = "t"
            GIT_COMMITTER_EMAIL = "t@example.com"
        }
        foreach ($name in $testEnv.Keys) {
            $script:savedEnv[$name] = [Environment]::GetEnvironmentVariable($name)
            [Environment]::SetEnvironmentVariable($name, $testEnv[$name])
        }
        git init -q $script:repo
    }

    AfterEach {
        foreach ($name in $script:savedEnv.Keys) {
            [Environment]::SetEnvironmentVariable($name, $script:savedEnv[$name])
        }
        Remove-Item $script:root -Recurse -Force -ErrorAction SilentlyContinue
    }

    It "exists in the snippet" {
        $script:block | Should -Not -BeNullOrEmpty
    }

    It "defines all nine shortcuts as functions" {
        $out = Invoke-InCleanShell -Block $script:block -Repo $script:repo -Commands @'
foreach ($n in "gs","ga","gc","gp","gpl","gst","gsp","gfo","gcheck") { "$n=$((Get-Command $n).CommandType)" }
'@
        foreach ($n in "gs", "ga", "gc", "gp", "gpl", "gst", "gsp", "gfo", "gcheck") {
            $out | Should -Match "(?m)^$n=Function$"
        }
    }

    It "replaces the built-in gc and gp aliases, leaving the cmdlets usable" {
        $out = Invoke-InCleanShell -Block $script:block -Repo $script:repo -Commands @'
"alias-gc=$([bool](Get-Alias gc -ErrorAction SilentlyContinue))"
"alias-gp=$([bool](Get-Alias gp -ErrorAction SilentlyContinue))"
"cmdlet=$((Get-Command Get-Content).CommandType)"
'@
        $out | Should -Match "alias-gc=False"
        $out | Should -Match "alias-gp=False"
        $out | Should -Match "cmdlet=Cmdlet"
    }

    It "leaves GLB's gcredential out on purpose" {
        $script:block | Should -Not -Match 'function gcredential'
    }

    It "ga + gc stage and commit with the given message, gs shows a clean tree" {
        $out = Invoke-InCleanShell -Block $script:block -Repo $script:repo -Commands @'
Set-Content -Path a.txt -Value hi
ga a.txt
gc "first commit"
git log --format=%s
gs --short
"done"
'@
        $out | Should -Match "first commit"
        $out | Should -Match "done"
        git -C $script:repo status --porcelain | Should -BeNullOrEmpty
    }

    It "gst stashes changes and gcheck switches branches" {
        $out = Invoke-InCleanShell -Block $script:block -Repo $script:repo -Commands @'
Set-Content -Path a.txt -Value hi
git add a.txt; git commit -q -m one
git branch other
Add-Content -Path a.txt -Value more
gst
"stashes=$((git stash list | Measure-Object).Count)"
gcheck -q other
"branch=$(git branch --show-current)"
'@
        $out | Should -Match "stashes=1"
        $out | Should -Match "branch=other"
    }
}
