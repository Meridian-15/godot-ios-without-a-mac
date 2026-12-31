# How do I export a Godot game for iPhone without a Mac?

Keep your Godot 4 game as plain text files (GDScript, `.tscn`, `project.godot`, `export_presets.cfg`, and `icon.svg`) and let GitHub Actions' `xcode-27` runner build it for free in a public repository with no Apple account. Every push to `main` and every pull request downloads Godot 4.8 and its iOS export template (verifying both SHA-512 checksums), smoke-checks the game on macOS, exports the Xcode project headless, and compiles an unsigned `arm64` `.ipa` for real iPhones.

**Why there is no iOS Simulator build here:** Godot 4.8's stock iOS export templates cannot link for the iOS Simulator on Apple silicon Macs. Godot's [iOS build script](https://github.com/godotengine/godot-build-scripts/blob/main/build-ios/build.sh) disables `arm64` simulator archives and ships `x86_64`-only `.a` libraries inside an `arm64`-labeled slice ([issue #118161](https://github.com/godotengine/godot/issues/118161), [issue #122379](https://github.com/godotengine/godot/issues/122379)). Instead of failing on the simulator, this workflow runs the game directly on the macOS runner for two seconds, verifies the main scene loop advances, and saves `game.png` with Godot's `get_viewport().get_texture().get_image()` when a display is available (or falls back to a headless GDScript smoke check).

<img src="docs/game.png" width="230" alt="This template's Godot game, running on GitHub's Mac and captured by Godot itself">

That's this repository's game on December 30, 2026, from [its first run](https://github.com/Meridian-15/godot-ios-without-a-mac/actions/runs/52659266744): 2 minutes 8 seconds on GitHub's Mac with nothing cached. Godot and its iOS template took 29 seconds of them, the check with this picture 33, the export 11 and the iPhone file 31. [The next one](https://github.com/Meridian-15/godot-ios-without-a-mac/actions/runs/52703124099), with both cached, took 1 minute 42.

Getting that Mac took longer. GitHub gave up four times after 15 minutes in its queue ("The job was not acquired by Runner"), and the fifth try got one after 5 minutes. If yours ends like that, nothing is wrong with your game: press **Re-run failed jobs**. [Is GitHub's queue long right now?](https://roomier.dev/mac/github-macos-runners)

On a Mac mini M6 of ours, a minimal Godot 4.8 project exported in 8 seconds, and Xcode 27.3 compiled the unsigned iPhone app in 7.

We're [Roomier](https://roomier.dev), and we rent out Macs. If your repository is private, or you want to open the exported project in Xcode yourself, you can do both on a rented Mac mini M6, with its desktop in your browser. Xcode 27.3 and the iPhone simulator are on it, and nobody asks for your ID. It's [US$15 a day](https://roomier.dev/mac/order?for=day&from=github), US$59 a week or US$139 a month. [What it's good for](#when-you-want-xcode-on-a-mac-from-windows)

## Free ways from Windows or Linux

### 1. GitHub Actions (free in public repositories, no Mac or Apple account)

1. **Create your repository from this template.** Click **Use this template** on GitHub, choose **Public** so GitHub's standard macOS runners are free, and clone it on Windows or Linux.
2. **Edit the game in Godot 4.8.** Open `project.godot` locally, change `main.tscn`, `main.gd`, and `icon.svg`, and keep `textures/vram_compression/import_etc2_astc=true` enabled. Never commit `.xcodeproj` or `.godot/`; CI generates both on macOS.
3. **Push to `main` (or open a pull request) and download the artifacts:**

```sh
git add -A
git commit -m "Update Godot game"
git push
```

Open the **Actions** tab on GitHub to inspect the smoke-check log, `godot-game-screenshot` (`game.png`, when captured on the runner), and `ios-unsigned-ipa` (`OrbitTap-unsigned.ipa`).

**Adding this workflow to an existing Godot 4 GDScript project:** copy `.github/workflows/ios.yml` and `ci/` into your repository root, add an iOS preset in `export_presets.cfg` with `application/export_project_only=true`, `application/short_version`, `application/version`, `application/bundle_identifier`, a 10-character `application/app_store_team_id`, and `icons/icon_1024x1024="res://icon.svg"`, enable `textures/vram_compression/import_etc2_astc=true` in `project.godot`, and mark the scripts executable from Windows before committing:

```sh
git add --chmod=+x ci/*.sh
```

Note on **C# (.NET)**: Godot 4.8's [Apple Embedded exporter](https://github.com/godotengine/godot/blob/4.8-stable/editor/export/editor_export_platform_apple_embedded.cpp#L2320-L2323) blocks C#/.NET iOS exports outside macOS. This template uses GDScript and standard (non-mono) Godot 4.8 templates.

### 2. Other free options

- **[`mak448a/build-ios`](https://github.com/mak448a/build-ios):** Uses GitHub Actions (`macos-latest`) and Dropbox to compile an unsigned `.ipa` for sideloading and swap `.pck` updates without TestFlight signing.
- **Exporting the Xcode project on Windows, then compiling on a borrowed Mac:** With **Export Project Only** enabled, Godot on Windows can write the `.xcodeproj`, `.pck`, and libraries for GDScript games, though you still need Xcode on macOS to compile and sign the `.ipa`.

## What comes out

`build` runs on every push to `main` and every pull request with no Apple account. Manual runs with **Sign** checked and `v*` tags also run `secrets` and `ship`. `build` is green ([first run](https://github.com/Meridian-15/godot-ios-without-a-mac/actions/runs/52659266744)). `ship` needs an Apple account and hasn't been tried.

| Job | Runner | Needs Apple account? | Artifact | What it proves |
| --- | --- | --- | --- | --- |
| `build` | `xcode-27` | No | `godot-game-screenshot` (`game.png`, when runner display is active) | Godot 4.8 imported the project, ran `main.tscn` for 2+ seconds with moving state, and captured a rendered frame (or passed the headless GDScript smoke check). |
| `build` | `xcode-27` | No | `ios-unsigned-ipa` (`OrbitTap-unsigned.ipa`) | Godot 4.8 exported a valid `.xcodeproj`, `.pck`, all 16 iOS AppIcon sizes, and `UIApplicationSceneManifest`, and Xcode 27 compiled an unsigned `arm64` device `.ipa`. Cannot be installed on a standard iPhone until signed. |
| `secrets` | `ubuntu-slim` | Checks secrets first | None | Fails in seconds with exact missing secret names before booking a macOS runner. |
| `ship` | `xcode-27` | Yes (US$99/year) | `ios-signed-ipa` (`App.ipa`, `dSYMs.zip`) + optional TestFlight upload | Signed Release `.ipa` archived with Xcode 27 and ready for TestFlight. |

## Signing and TestFlight from Windows (no Mac required)

To install on a real iPhone through [TestFlight](https://developer.apple.com/testflight/) (up to 100 internal and 10,000 external testers), you need an [Apple Developer Program](https://developer.apple.com/programs/) membership (US$99 a year). Before creating secrets, change `application/bundle_identifier` in `export_presets.cfg` from `com.example.orbittap` to a reverse-domain ID you own.

Run these commands in Git Bash (included with [Git for Windows](https://gitforwindows.org/)) or WSL on Windows. The `gh secret set` lines use the [GitHub CLI](https://cli.github.com/); otherwise paste each value in **Settings -> Secrets and variables -> Actions**.

### 1. Distribution certificate (`CERTIFICATE_P12`, `CERTIFICATE_PASSWORD`)

Create a private key and Certificate Signing Request (`MSYS_NO_PATHCONV=1` stops Git Bash on Windows from rewriting `-subj`):

```sh
MSYS_NO_PATHCONV=1 openssl req -new -newkey rsa:2048 -nodes \
  -keyout app.key -out app.csr \
  -subj "/emailAddress=you@example.com/CN=Your Name/C=US"
```

Upload `app.csr` at [Apple Certificates](https://developer.apple.com/account/resources/certificates/add), choose **Apple Distribution**, download `distribution.cer`, and export a `.p12`:

```sh
openssl x509 -inform der -in distribution.cer -out distribution.pem
openssl pkcs12 -export -legacy -inkey app.key -in distribution.pem -out certificate.p12
base64 < certificate.p12 | gh secret set CERTIFICATE_P12
gh secret set CERTIFICATE_PASSWORD
```

Keep `-legacy` on OpenSSL 3 so macOS `security import` can open the `.p12` (omit `-legacy` on OpenSSL 1.1). Keep `app.key` out of git; Apple never stores a copy.

### 2. Provisioning profile (`PROVISIONING_PROFILE`)

Register your exact `application/bundle_identifier` under [Identifiers](https://developer.apple.com/account/resources/identifiers/add/bundleId), create an **App Store Connect** profile under [Profiles](https://developer.apple.com/account/resources/profiles/add) using that ID and certificate, download `profile.mobileprovision`, and save it:

```sh
base64 < profile.mobileprovision | gh secret set PROVISIONING_PROFILE
```

### 3. App Store Connect API key (`APP_STORE_KEY`, `APP_STORE_KEY_ID`, `APP_STORE_ISSUER_ID`)

Create the app record in [App Store Connect](https://appstoreconnect.apple.com/apps), then create a key under **Users and Access ->** [Integrations -> App Store Connect API](https://appstoreconnect.apple.com/access/integrations/api) with the **App Manager** role. Download the `.p8` file (Apple lets you download it once) and pass the raw `.p8` text (not base64):

```sh
gh secret set APP_STORE_KEY < AuthKey_XXXXXXXXXX.p8
gh secret set APP_STORE_KEY_ID
gh secret set APP_STORE_ISSUER_ID
```

Open **Actions -> iOS -> Run workflow**, check **Sign** (and **Upload** for TestFlight), or push a tag like `v0.1.0`. `ci/archive.sh` automatically patches your Team ID, bundle ID, certificate, and provisioning profile into the exported `project.pbxproj` for the Release archive.

## What goes wrong and why

| What fails | Why it happens and how this template handles it | Reference |
| --- | --- | --- |
| iOS Simulator build fails with `Undefined symbols for architecture arm64` | Godot 4.8's official iOS template disables `arm64` simulator builds and packs `x86_64`-only `.a` files in an `arm64`-labeled slice. This template compiles for real `arm64` devices (`generic/platform=iOS`) and smoke-checks the game directly on macOS instead. | [godot-build-scripts](https://github.com/godotengine/godot-build-scripts/blob/main/build-ios/build.sh), [godot#118161](https://github.com/godotengine/godot/issues/118161), [godot#122379](https://github.com/godotengine/godot/issues/122379) |
| Xcode cannot open the exported `project.pbxproj` | Godot writes unquoted `MARKETING_VERSION = $short_version;`, `CURRENT_PROJECT_VERSION = $version;`, and `DEVELOPMENT_TEAM = $team_id;`. Leaving version or team fields empty produces broken `project.pbxproj` syntax, and missing an icon fails iOS icon export. This template sets all of them, provides a 1024x1024 `icon.svg` that Godot renders into all 16 iOS icon sizes, and runs `plutil -lint` in `ci/export.sh`. | [Godot 4.8 `project.pbxproj`](https://github.com/godotengine/godot/blob/4.8-stable/misc/dist/apple_embedded_xcode/godot_apple_embedded.xcodeproj/project.pbxproj), [Godot 4.8 exporter](https://github.com/godotengine/godot/blob/4.8-stable/editor/export/editor_export_platform_apple_embedded.cpp#L2409-L2462) |
| Pictures or build files end up inside your game | Godot imports every picture in the project folder and packs it into the `.pck`, screenshots of a CI run too. `ci-out/` and `docs/` hold an empty `.gdignore`, which makes Godot skip the folder, and `ci/export.sh` stops if one of them slips in. | [Godot's project organization](https://docs.godotengine.org/en/stable/tutorials/best_practices/project_organization.html) |
| Headless iOS export refuses to run | Godot's `has_valid_project_configuration()` fails command-line iOS export unless `textures/vram_compression/import_etc2_astc=true` is enabled in `project.godot`. `ci/export.sh` checks this before calling Godot. | [Godot 4.8 exporter](https://github.com/godotengine/godot/blob/4.8-stable/editor/export/editor_export_platform_apple_embedded.cpp#L2566-L2571) |
| App closes on iOS 27 / rejected by Xcode 27 requirements | From April 2027, App Store uploads require Xcode 27 and UIKit scene support (`UIApplicationSceneManifest`). Godot 4.6.2 added it; 4.6.1 and older omit it. This template pins Godot 4.8 and verifies `UIApplicationSceneManifest` in `Info.plist`. | [Godot PR #116395](https://github.com/godotengine/godot/pull/116395), [Apple TN3187](https://developer.apple.com/documentation/technotes/tn3187-migrating-to-the-uikit-scene-based-life-cycle), [Xcode 27 deadline](https://roomier.dev/mac/itms-90725-sdk-version-issue) |
| `Apple Distribution` clashes with automatic signing in Xcode | Godot defaults `application/code_sign_identity_release` to `Apple Distribution`. This preset sets `Apple Development` for local/unsigned exports, and `ci/archive.sh` switches `Release` cleanly to manual signing when secrets are present. | [Godot 4.8 exporter](https://github.com/godotengine/godot/blob/4.8-stable/editor/export/editor_export_platform_apple_embedded.cpp#L885) |
| `Xcode_27.3_Release_Candidate.app` on `xcode-27` | As of December 30, 2026, GitHub's `xcode-27` image ships finished Xcode 27.2 alongside a 27.3 Release Candidate. `ci/xcode.sh 27` skips betas and RCs automatically. | [GitHub `xcode-27` image](https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md) |
| `Permission denied` on `ci/*.sh` after editing on Windows | Windows NTFS does not track POSIX executable bits. Stage scripts with `git add --chmod=+x ci/*.sh`. | [Git `git-add --chmod`](https://git-scm.com/docs/git-add#Documentation/git-add.txt---chmod43-x) |
| `security import` rejects `.p12` with a wrong-password error | OpenSSL 3 defaults to AES-256-CBC encryption that macOS Keychain rejects. Export with `openssl pkcs12 -export -legacy`. | [OpenSSL `pkcs12` docs](https://docs.openssl.org/master/man1/openssl-pkcs12/) |
| Keychain locks mid-build during CI signing | New macOS keychains default to a 300-second timeout. `ci/sign-in.sh` creates an isolated 6-hour keychain (`-t 21600`) and installs profiles in Xcode 16+'s `~/Library/Developer/Xcode/UserData/Provisioning Profiles`. | [GitHub signing docs](https://docs.github.com/en/actions/how-tos/deploy/deploy-to-third-party-platforms/sign-xcode-applications), [Xcode 16 release notes](https://developer.apple.com/documentation/xcode-release-notes/xcode-16-release-notes) |

## What costs what

- **GitHub Actions (this template):** Free on standard macOS runners (`xcode-27`) and `ubuntu-slim` in **public repositories** ([GitHub Actions billing](https://docs.github.com/en/billing/concepts/product-billing/github-actions)). In **private repositories**, standard macOS runners cost **US$0.062 per minute** (`ubuntu-slim` is US$0.002 per minute), drawing first from your monthly included allowance (US$12 on Free, about 193 macOS minutes; [runner pricing](https://docs.github.com/en/billing/reference/actions-runner-pricing)).
- **TestFlight and App Store distribution:** Requires the [Apple Developer Program](https://developer.apple.com/programs/) at **US$99 a year**. Not needed for the macOS smoke check or unsigned `.ipa` builds.
- **Other CI services:** [Apple Xcode Cloud](https://developer.apple.com/xcode-cloud/) includes 25 compute hours a month with the Apple Developer Program membership (initial workflow setup requires Xcode once). [Codemagic](https://codemagic.io/pricing/) includes 250 free macOS M2 minutes a month for individuals (US$0.095/min M2 or US$0.114/min M4 after that).

## Pinned versions and what was tried

Checked December 30, 2026: **Godot `4.8-stable`** ([release](https://github.com/godotengine/godot/releases/tag/4.8-stable), [SHA512-SUMS.txt](https://github.com/godotengine/godot/releases/download/4.8-stable/SHA512-SUMS.txt)), **`xcode-27` runner** (macOS 27.0.1, finished Xcode 27.2 alongside `Xcode_27.3_Release_Candidate.app`; [image README](https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md)), `actions/checkout@v7.0.1`, `actions/cache@v6.1.0`, and `actions/upload-artifact@v7.0.2`.

- **Checked offline (`ci/selftest.sh`):** syntax and permissions on all 12 scripts, Godot 4.8 project and `export_presets.cfg` fields, `godot_meta` parsing and overrides, `verify_sha512`, `check_png_rendered`, `ci/secrets.sh`, `ci/upload.sh`, `ci/xcode.sh 27` RC skipping, mocked `ci/export.sh`, mocked `ci/build-unsigned.sh`, mocked `ci/archive.sh` against a Godot-shaped `project.pbxproj`, and workflow permissions.
- **Verified on our Mac mini M6 (December 30, 2026, minimal test project):** downloading Godot 4.8 macOS arm64 and `ios.zip` template without `sudo`, headless iOS Xcode project export (8 seconds), unsigned Xcode 27.3 `arm64` device build (7 seconds), and confirming via `lipo -info` that the stock 4.8 simulator library ships `x86_64` only.
- **Green on GitHub Actions (December 30, 2026):** the `build` job of `.github/workflows/ios.yml` on `xcode-27` with Xcode 27.2 ([run](https://github.com/Meridian-15/godot-ios-without-a-mac/actions/runs/52659266744)): the game ran for 2 seconds and drew its picture, Godot exported 16 icons and the scene manifest, and Xcode built the unsigned `arm64` `.ipa`.
- **Not tried:** real Apple signing and TestFlight upload (`ship` job, requires a paid Apple Developer account) and C# (.NET) Godot exports.

## When you want Xcode on a Mac from Windows

We're [Roomier](https://roomier.dev), and we rent out Macs. When your Godot repo is private, you want to open the exported `.xcodeproj` in Xcode's Organizer for TestFlight signing, or you want to test a C# (.NET) build without waiting on CI queues, you can rent a whole Mac mini M6 in Calgary (12 cores, 16 GB of memory, 245 GB of disk with 130 GB free, macOS 27, nobody else on it). Xcode 27.3 and the iPhone simulator are already on it, there is no ID check, and the macOS desktop opens straight in your browser on Windows.

It costs US$139 a month and you can [leave any day and pay only for the days you had it](https://roomier.dev/mac/order?for=month&from=github) (10 days cost US$104; from day 16 the month costs its full price), or US$59 a week or [US$15 a day](https://roomier.dev/mac/order?for=day&from=github) (a day or a week ends by itself). Godot for macOS and its iOS export template unpack into your home folder without `sudo` (see our [Godot on Windows guide](https://roomier.dev/mac/godot-ios-export-windows); note that `npx -y roomier up` targets the iOS Simulator, so it isn't for Godot). You are a standard user by default, and administrator rights are available if you say so when you order, same price, with less memory.

---

Made by [Roomier](https://roomier.dev), Meridian 15 Ltd., Calgary, Canada. Questions or corrections: hello@roomier.dev.

[MIT License](LICENSE). Not affiliated with the Godot Engine, Apple, or GitHub. Apple, Xcode, TestFlight, iPhone, and macOS are trademarks of Apple Inc. GitHub is a trademark of GitHub, Inc.
