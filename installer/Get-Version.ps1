[CmdletBinding()]
param(
    [ValidateSet('Dev', 'Release', 'Hotfix', 'Preview')]
    [string]$Mode = 'Dev',
    [string]$Commit = 'HEAD',
    [string]$Main = 'origin/main',
    [string]$Dev = 'origin/dev',
    [int]$PullRequest = 0,
    [switch]$DevelopmentInfo
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$stablePattern = '^v(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$'
$developmentPattern = '^v(0|[1-9]\d*)\.(0|[1-9]\d*)\.0-dev\.0$'

function Get-History([string]$Revision) {
    git log --first-parent --format='%H %P' $Revision -- | ForEach-Object {
        $ids = $_.Split(' ')
        [pscustomobject]@{ Id = $ids[0]; Parents = @($ids | Select-Object -Skip 1) }
    }
}

function Get-DevelopmentVersion($History, $Releases) {
    # A release merge records the exact dev tip as its second parent.
    $promotions = @{}
    foreach ($release in $Releases) {
        if ($release.Parents.Count -eq 2) {
            $promotions[$release.Parents[1]] = $release.Version
        }
    }

    for ($index = 0; $index -lt $History.Count; $index++) {
        $id = $History[$index].Id
        if ($checkpoints.ContainsKey($id)) {
            return [pscustomobject]@{
                Version = "$($checkpoints[$id])-dev.$index"
                CheckpointVersion = $null
                CheckpointCommit = $null
            }
        }
        if ($index -gt 0 -and $promotions.ContainsKey($id)) {
            $previous = [version]$promotions[$id]
            $minor = $previous.Minor + 1
            $number = $index - 1
            $target = "$($previous.Major).$minor.0"
            return [pscustomobject]@{
                Version = "$target-dev.$number"
                CheckpointVersion = "$target-dev.0"
                CheckpointCommit = $History[$number].Id
            }
        }
    }
    throw 'No development checkpoint found. Fetch full history and tags.'
}

if ((git rev-parse --is-shallow-repository) -eq 'true') {
    throw 'Versioning requires full Git history.'
}
$stable = @{}
$checkpoints = @{}
foreach ($tag in git tag --list 'v*') {
    if ($tag -match $stablePattern) {
        $target = git rev-parse "$tag^{commit}"
        if ($stable.ContainsKey($target)) { throw "Multiple release tags on $target" }
        $stable[$target] = $tag.Substring(1)
    }
    elseif ($tag -match $developmentPattern) {
        $target = git rev-parse "$tag^{commit}"
        if ($checkpoints.ContainsKey($target)) { throw "Multiple development tags on $target" }
        $checkpoints[$target] = $tag.Split('-')[0].Substring(1)
    }
}

$history = @(Get-History $Commit)
if ($Mode -eq 'Preview') {
    if ($PullRequest -lt 1) { throw 'A preview requires a pull request number.' }
    return "0.0.0-pr.$PullRequest.g$($history[0].Id.Substring(0, 12))"
}

$mainHistory = if ($Mode -eq 'Dev') { Get-History $Main } else { $history }
$releases = @(
    foreach ($entry in $mainHistory) {
        if ($stable.ContainsKey($entry.Id)) {
            [pscustomobject]@{ Version = $stable[$entry.Id]; Parents = $entry.Parents }
        }
    }
)
if (!$releases.Count) { throw 'No stable release tag found on main.' }
if ($Mode -eq 'Dev') {
    $development = Get-DevelopmentVersion $history $releases
    if ($DevelopmentInfo) { return $development }
    return $development.Version
}

$head = $history[0]
if ($stable.ContainsKey($head.Id)) { return $stable[$head.Id] }
if (!$stable.ContainsKey($head.Parents[0])) {
    throw 'The previous main commit must have a release tag. Finish its release before proceeding.'
}
$last = [version]$releases[0].Version
if ($Mode -eq 'Hotfix') {
    if (!$PullRequest -and $head.Parents.Count -ne 1) { throw 'Squash hotfix PRs into main.' }
    $patch = $last.Build + 1
    $version = "$($last.Major).$($last.Minor).$patch"
}
else {
    if ($head.Parents.Count -ne 2) { throw 'Use a merge commit for dev into main.' }
    $source = $head.Parents[1]
    if ($source -notin (git rev-list --first-parent $Dev)) {
        throw 'The release must merge a dev revision.'
    }
    $development = Get-DevelopmentVersion @(Get-History $source) $releases
    $version = $development.Version.Split('-')[0]
    if ([version]$version -le $last) { throw "Release $version must exceed $last." }
}
if ($PullRequest) { return "$version-rc.$PullRequest.g$($head.Id.Substring(0, 12))" }
return $version
