# How OlliBot builds and releases

GitHub Actions checks a pull request (PR) by building the proposed merge. After a merge, a push to `dev` updates the development version. A push to `main` builds the installer people can download.

When you change the CI pipeline, update this guide in the same change. Check the affected steps against the workflows and the scripts they call.

## Which checks run?

| Event | What GitHub does |
| --- | --- |
| PR into any branch, including a feature branch | Calculates a version, runs tests and compiles the installer. |
| Push to `dev` | Calculates the development version, checks whether tests are already covered by a release PR and publishes a missing checkpoint if needed. |
| Push to `main` | Runs the checks again on the actual commit, uploads the installer, tags the commit and publishes the release. |
| Completed CI run on `main` | Checks whether the installer uploaded successfully and cleans up older Actions downloads. |

Opening, reopening, editing or pushing new commits to a PR starts [OlliBot CI](../.github/workflows/ci.yml). Check that **Resolve SemVer**, **Unit tests** and **Build installer** pass before merging. A skipped **Publish version tags** job is expected on a PR. [Repository rules](https://github.com/Immortal127/OlliBot/rules/30473384)

## 1. Check the proposed merge

The first two jobs start in parallel on separate Windows runners. The installer waits for both to pass.

**Resolve SemVer** checks out full Git history and tags. [Resolve-CiVersion.ps1](../installer/Resolve-CiVersion.ps1) selects the versioning rule from the PR branches. [Get-Version.ps1](../installer/Get-Version.ps1) calculates the version. Look for the proposed version in the Actions run summary.

| PR | Example version | Meaning |
| --- | --- | --- |
| Feature branch into another feature branch | `0.0.0-pr.29.g123456789abc` | Preview for PR #29, identified by the first 12 characters of the proposed merge commit. |
| Feature branch into `dev` | `1.2.0-dev.3` | The next development build if `dev` is at `1.2.0-dev.2`. |
| This repository’s `dev` into `main` | `1.2.0-rc.33.g123456789abc` | Release candidate for `1.2.0`. |
| Any other source into `main` | `1.1.1-rc.34.g123456789abc` | Hotfix candidate when the latest stable version is `1.1.0`. |

**Unit tests** first runs [Test-Versioning.ps1](../installer/Test-Versioning.ps1) in a temporary Git repository. It exercises releases, hotfixes, accidental squashes, missing tags, retries and multi-commit pushes. The job then builds the solution in Release mode with .NET 9 and runs the bot tests against that build. If version resolution fails, the tests can still report their own result.

**Build installer** publishes a self-contained Windows x64 bot and compiles [OlliBot.iss](../installer/OlliBot.iss) with Inno Setup 6. The bot and installer use the version from **Resolve SemVer**. The bot’s Windows file version uses four numbers, so `1.2.0-dev.3` becomes `1.2.0.3`. A release candidate for `1.2.0` uses `1.2.0.0`. Only pushes to `main` upload the installer.

The bot, installer and uninstaller share `installer/OlliBot.ico`. The dark purple wizard centers `Wizard.png` below the text on the welcome and completion pages. Other pages use `Mascot.png` in the header.

## 2. Merge into dev

Squash ordinary feature PRs into `dev`. For a stack of PRs, check all three required jobs on each PR before merging the stack. Use **Create a merge commit** when bringing `main` back into `dev` so Git remembers the shared history.

The [development workflow](../.github/workflows/dev-version.yml) counts commits along `dev`’s own history. A squash or merge counts once, even if the feature branch contained several commits. A rebase that lands three individual commits counts three times.

The first commit after a release starts the next minor version at `dev.0`. The tag on that commit is called a **checkpoint**. The following commits increase the counter without needing their own tags.

| Commit on `dev` after 1.1.0 | Version |
| --- | --- |
| `775150b` from PR #28 | `1.2.0-dev.0` |
| `ffae255` from PR #29 | `1.2.0-dev.1` |
| `1896cb7` from PR #32 | `1.2.0-dev.2` |
| `47c54f3` from PR #38 | `1.2.0-dev.6` |

If the first two commits arrive in one push, GitHub runs the workflow once. **Development push** calculates `1.2.0-dev.1` for the latest commit. After it succeeds, **Publish development checkpoint** tags the first commit `v1.2.0-dev.0` if the tag is missing. Only that second job can write tags. When the checkpoint exists, GitHub skips it, as in the [PR #32 push run](https://github.com/Immortal127/OlliBot/actions/runs/52183479910).

An open `dev` → `main` PR can show both a push and a PR run. If the PR head matches the exact pushed commit, **Development push** skips its build and tests. The release PR tests the proposed merge once. Otherwise the push runs its own build and tests.

## 3. Choose the release and merge into main

Review the changes since the last stable tag. The workflow uses the branch and tags to choose a version. You decide whether the changes are compatible.

| Change | What to do |
| --- | --- |
| Compatible feature, such as a new slash command | Open `dev` → `main` and choose **Create a merge commit**. |
| Breaking change, such as removing a documented command | Start a new cycle by tagging a fresh `dev` commit with the next major version, such as `v2.0.0-dev.0`. Recheck the candidate before merging. |
| Compatible production fix | Branch from `main`, squash the hotfix PR into `main`, then merge `main` back into `dev` with a merge commit. |

For a release, the merge commit links the old `main` commit and the exact `dev` commit being shipped. The script reads that second parent and drops the `-dev.N` suffix. Squashing the release PR loses that link. For a hotfix, the script increments the patch number, such as `1.1.0` to `1.1.1`.

## 4. Publish the installer

After the merge, OlliBot CI runs on `main`. It asks GitHub which PR produced the commit and requires exactly one match. It builds and tests the actual release commit, then compiles the installer again. The first two steps below run in **Build installer**. The last two run in **Publish version tags**.

1. **Calculate installer checksum** uses the release version in both filenames. For version 1.2.0, `OlliBot-Setup-1.2.0.exe.sha256` contains the SHA-256 hash followed by two spaces and `OlliBot-Setup-1.2.0.exe`.
2. **Upload installer** saves both files as the `OlliBot-win-x64` artifact on the Actions run.
3. **Publish missing tags** uses [Set-VersionTags.ps1](../installer/Set-VersionTags.ps1) to tag the built commit, for example `v1.2.0`. It accepts an existing tag on the same commit and stops if the tag points elsewhere.
4. **Publish GitHub Release** downloads that same artifact. [Publish-Release.ps1](../installer/Publish-Release.ps1) checks the remote tag and checksum, uploads the files to a draft and publishes it. A retry can resume a draft or reuse matching files. A mismatch stops publication.

Wait for the stable tag before starting another cycle on `dev`. If publication fails after upload, rerun **Publish version tags** on the same Actions run so it uses the original artifact. Wait for publication to succeed before merging another PR into `main`.

## 5. Find and verify the download

The [Releases page](https://github.com/Immortal127/OlliBot/releases) holds published installers. The [Actions page](https://github.com/Immortal127/OlliBot/actions) holds build downloads. [Installer cleanup](../.github/workflows/cleanup-installers.yml) keeps the five newest unexpired `OlliBot-win-x64` artifacts after a successful upload or manual run. It leaves release downloads alone.

To verify a release, put both downloaded files in the same folder and run this in PowerShell. A result of `True` means the installer matches the checksum.

```powershell
$version = '1.2.0'
$installer = "./OlliBot-Setup-$version.exe"
$expected = (Get-Content "$installer.sha256").Split(' ')[0]
(Get-FileHash $installer -Algorithm SHA256).Hash -eq $expected
```

## Check a version locally

From the repository root in PowerShell 7, fetch the latest history and tags, then inspect the remote development branch. The final command exercises the versioning rules in a temporary repository.

```powershell
git fetch origin main dev --tags
./installer/Get-Version.ps1 -Commit origin/dev -DevelopmentInfo
./installer/Test-Versioning.ps1
```

Empty checkpoint fields mean the current cycle already has its tag. If a checkpoint is missing, the script shows the version and commit that need tagging. If version resolution fails, check for a shallow clone, a missing previous release tag or a release merged with the wrong method.
