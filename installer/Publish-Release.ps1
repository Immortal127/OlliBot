[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidatePattern('^\d+\.\d+\.\d+$')]
    [string]$Version,
    [Parameter(Mandatory)]
    [string]$Directory
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$tag = "v$Version"
$commit = git rev-parse HEAD
$remote = git ls-remote --refs origin "refs/tags/$tag"
if ($remote -ne "$commit`trefs/tags/$tag") {
    throw "$tag does not point to the built commit $commit."
}

$installerName = "OlliBot-Setup-$Version.exe"
$installer = Join-Path $Directory $installerName
$checksum = "$installer.sha256"
$hash = (Get-FileHash $installer -Algorithm SHA256).Hash.ToLowerInvariant()
if ((Get-Content $checksum -Raw).TrimEnd() -cne "$hash  $installerName") {
    throw 'The installer checksum does not match the downloaded artifact.'
}

# The releases list includes drafts, allowing a retry to resume a partial upload.
$pages = gh api --paginate --slurp "repos/$env:GITHUB_REPOSITORY/releases?per_page=100" | ConvertFrom-Json -NoEnumerate
$matches = @(
    foreach ($page in $pages) {
        $page | Where-Object tag_name -eq $tag
    }
)
if ($matches.Count -gt 1) { throw "Multiple releases found for $tag." }
$release = $matches[0]
if (!$release) {
    gh release create $tag --verify-tag --draft --title "OlliBot $Version" --notes "Windows installer for OlliBot $Version."
}

foreach ($file in @($installer, $checksum)) {
    $name = Split-Path $file -Leaf
    $asset = $release.assets | Where-Object name -eq $name
    if ($asset) {
        $digest = (Get-FileHash $file -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($asset.state -ne 'uploaded' -or $asset.digest -ne "sha256:$digest") {
            throw "Existing release asset $name differs from this build."
        }
    }
    elseif ($release -and !$release.draft) {
        throw "Published release $tag is missing $name."
    }
    else {
        gh release upload $tag $file
    }
}
if (!$release -or $release.draft) {
    gh release edit $tag --draft=false
}
