[CmdletBinding()]
param(
    [string]$EventName = $env:GITHUB_EVENT_NAME,
    [string]$Base = $env:GITHUB_BASE_REF,
    [string]$Source = $env:GITHUB_HEAD_REF,
    [string]$SourceRepository = $env:HEAD_REPO,
    [string]$Repository = $env:GITHUB_REPOSITORY,
    [int]$PullRequest = $env:PR_NUMBER
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true

if ($EventName -eq 'push') {
    $commit = git rev-parse HEAD
    $pulls = gh api "repos/$Repository/commits/$commit/pulls" | ConvertFrom-Json
    $merged = @($pulls | Where-Object {
        $_.merged_at -and $_.base.ref -eq 'main' -and $_.merge_commit_sha -eq $commit
    })
    if ($merged.Count -ne 1) { throw 'Release main through a single PR.' }
    $Source = $merged[0].head.ref
    $SourceRepository = $merged[0].head.repo.full_name
    $Base = 'main'
}

$mode = 'Preview'
if ($Base -eq 'dev') {
    $mode = 'Dev'
}
elseif ($Base -eq 'main') {
    $mode = 'Hotfix'
    if ($Source -eq 'dev' -and $SourceRepository -eq $Repository) {
        $mode = 'Release'
    }
}

$version = & "$PSScriptRoot/Get-Version.ps1" -Mode $mode -PullRequest $PullRequest
$fileVersion = $version.Split('-')[0] + '.0'
if ($version -match '-dev\.(\d+)$') {
    $fileVersion = $version.Split('-')[0] + ".$($Matches[1])"
}
[pscustomobject]@{ Version = $version; FileVersion = $fileVersion }
