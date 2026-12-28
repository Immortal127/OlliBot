$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true

function Assert-Version([string]$Expected, [string]$Source = 'dev') {
    $parameters = @{
        EventName = 'pull_request'
        Base = 'main'
        Source = $Source
        SourceRepository = 'test/bot'
        Repository = 'test/bot'
        PullRequest = 0
    }
    $result = & "$PSScriptRoot/Resolve-CiVersion.ps1" @parameters
    if ($result.Version -ne $Expected) { throw "Expected $Expected, got $($result.Version)." }
}

function Assert-MainPush([string]$Branch, [string]$Expected) {
    $commit = git rev-parse HEAD
    function gh {
        @(
            @{
                merged_at = '2026-01-01'
                base = @{ ref = 'main' }
                merge_commit_sha = $commit
                head = @{ ref = $Branch; repo = @{ full_name = 'test/bot' } }
            }
        ) | ConvertTo-Json -Depth 4 -AsArray
    }
    $result = & "$PSScriptRoot/Resolve-CiVersion.ps1" -EventName push -Repository 'test/bot' -PullRequest 0
    if ($result.Version -ne $Expected) { throw "Expected $Expected, got $($result.Version)." }
}

function Assert-Rejected([string]$Reason) {
    try { Assert-Version 'invalid' }
    catch {
        if ($_.Exception.Message -like "*$Reason*") { return }
        throw
    }
    throw "Expected rejection: $Reason"
}

$directory = New-Item -ItemType Directory -Path (Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid()))
Push-Location $directory.FullName
try {
    git init -q -b main
    git config user.name Test
    git config user.email test@example.org
    git config commit.gpgsign false
    git config tag.gpgsign false
    git commit -q --allow-empty -m baseline
    git tag v1.0.0
    git switch -q -c dev
    git commit -q --allow-empty -m development
    git tag v1.1.0-dev.0
    git commit -q --allow-empty -m feature
    git branch origin/dev
    git switch -q main
    git commit -q --allow-empty -m squash
    Assert-Rejected 'Use a merge commit'
    Assert-MainPush 'fix' '1.0.1'
    git tag v1.0.1
    git merge -q --no-ff dev -m release
    Assert-MainPush 'dev' '1.1.0'
    git tag v1.1.0
    Assert-MainPush 'dev' '1.1.0'
    git branch origin/main
    git commit -q --allow-empty -m untagged
    git commit -q --allow-empty -m next
    Assert-Rejected 'previous main commit'
    $preview = & "$PSScriptRoot/Resolve-CiVersion.ps1" -EventName pull_request -Base 'feature/base' -PullRequest 29
    $revision = git rev-parse --short=12 HEAD
    if ($preview.Version -ne "0.0.0-pr.29.g$revision" -or $preview.FileVersion -ne '0.0.0.0') {
        throw 'A stacked PR must use the preview version for its proposed merge revision.'
    }
    git switch -q dev
    git commit -q --allow-empty -m next-cycle
    $result = & "$PSScriptRoot/Resolve-CiVersion.ps1" -EventName pull_request -Base dev -PullRequest 1
    if ($result.Version -ne '1.2.0-dev.0' -or $result.FileVersion -ne '1.2.0.0') {
        throw 'The next development cycle must start at 1.2.0-dev.0.'
    }
    $first = git rev-parse HEAD
    git commit -q --allow-empty -m second
    $development = & "$PSScriptRoot/Get-Version.ps1" -DevelopmentInfo
    if ($development.Version -ne '1.2.0-dev.1' -or $development.CheckpointVersion -ne '1.2.0-dev.0' -or
        $development.CheckpointCommit -ne $first) {
        throw 'A multi-commit push must tag the first commit and build the latest version.'
    }
    git tag v1.2.0-dev.0 $first
    $retry = & "$PSScriptRoot/Get-Version.ps1" -DevelopmentInfo
    if ($retry.CheckpointCommit -or $retry.Version -ne $development.Version) {
        throw 'A retry must preserve the version and skip an existing checkpoint.'
    }
    Write-Host 'Versioning checks passed.'
}
finally {
    Pop-Location
    Remove-Item -LiteralPath $directory.FullName -Recurse -Force
}
