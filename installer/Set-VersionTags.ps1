[CmdletBinding()]
param(
    [string]$Version,
    [string]$Commit = 'HEAD',
    [switch]$Publish
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true

# Pin the original branch heads even when the first workflow runs much later.
$targets = [ordered]@{
    'v1.0.0' = 'c2c2070b3066ac7684d005e5440963d0243eb761'
    'v1.1.0-dev.0' = '5e1a08f4cbd77a4dae1dc0b1f34e6e454ab9cdf7'
}
if ($Version) {
    if ($Version -notmatch '^\d+\.\d+\.\d+(-dev\.0)?$') {
        throw 'Expected a release or development checkpoint.'
    }
    $targets["v$Version"] = git rev-parse --verify "$Commit^{commit}"
}

$missing = @(
    foreach ($tag in $targets.Keys) {
        $target = $targets[$tag]
        if (git tag --list $tag) {
            if ((git rev-parse "$tag^{commit}") -ne $target) {
                throw "$tag already points to a different commit."
            }
        }
        else {
            git tag $tag $target
            "refs/tags/$tag"
        }
    }
)
if ($Publish -and $missing.Count) {
    git push --atomic origin @missing
}
