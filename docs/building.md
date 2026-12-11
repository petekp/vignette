# Building Vignette

## Build and run

```
./scripts/run.sh          # regenerates the Xcode project, builds, relaunches
./scripts/build.sh --test # the same build plus the unit tests
./scripts/build.sh --test --derived-data .derived-data # the same, built into .derived-data
```

Requires Xcode 27 or later and `xcodegen` (`brew install xcodegen`). `scripts/build.sh --test`
also needs `deno` (`brew install deno`) for the site's JavaScript and `uv` (`brew install uv`) for
pyflakes, and fails without them. The build also needs Xcode's
Metal toolchain, for the `Sources/*.metal` files. Xcode downloads it separately:

```
xcodebuild -downloadComponent MetalToolchain
```

The app runs on macOS 14 or later. `Info.plist` is generated from `project.yml`, so edit that.

`run.sh` quits any running Vignette, including an installed copy. It then opens the new build from
`build/Build/Products/Debug/`, which uses your real settings file and screenshots folder.

Both scripts build into `build/` unless `--derived-data <path>` names another folder. A relative
path is read from the folder you run the script in. A build into a folder of its own leaves `build/`
alone, and so does not rewrite a copy running from it. Use it in a worktree.

To run one test class, regenerate the project and give `xcodebuild` an `-only-testing` filter, with
a derived data folder of its own:

```
xcodegen generate
xcodebuild -project Vignette.xcodeproj -scheme Vignette -destination 'platform=macOS' \
  -derivedDataPath .derived-data test -only-testing:VignetteTests/CardNoticesTests
```

Add `/<test name>` after the class to run one test. The checks that `build.sh --test` runs before
the build need no build. Run them from the repository's root:

```
for check in scripts/check-*.py; do python3 "$check" || echo "failed: $check"; done
```

## Where things live

`Sources/` is the whole app, in Swift: the menu bar item, the folder watcher, the panels, the
clipboard, the shortcut, and the drawing editor. [editor.md](editor.md) says how the editor behaves.

Drawings are files the app keeps on disk, one per screenshot, in
`~/Library/Application Support/com.petepetrash.vignette/drawings/`. The editor hands its drawing
over 0.3 seconds after each change and again when it closes or the app quits, so a drawing
survives a relaunch.

The app logs every action, command and error to `~/Library/Logs/Vignette.log`.

Three places hold what you are most likely to change:

- `~/.config/vignette/settings.json`: folder, counts, timing, shortcut, backdrop, the editor's
  sizes, and how marks look: their colours, stroke, edge, fonts and text sizes. No rebuild.
- `Sources/Config.swift`: the actions list.
- `Sources/EditorCore.swift`: the editor's tools (`EditorCore.Tool`).

See [docs/rules/driving-the-app.md](rules/driving-the-app.md) for the working loop.

## Signing

Without `scripts/signing.env` the build is ad-hoc signed. It launches, in Debug and in Release.

The catch is Accessibility. The double-tap shortcut needs the app trusted for Accessibility, and
macOS ties that grant to the app's code signature. An ad-hoc signature is a hash of the build, so
every rebuild is a new app to macOS and the grant is lost.

A certificate fixes that. The signature's designated requirement names the certificate, not the
build, so trust survives rebuilds. This was verified with a Developer ID certificate.

Put yours in the gitignored `scripts/signing.env`:

```
CODE_SIGN_IDENTITY="Developer ID Application"
DEVELOPMENT_TEAM=ABCDE12345
```

A self-signed code-signing certificate works the same way. Make one in Keychain Access, under
Certificate Assistant → Create a Certificate, type Code Signing. This was verified too: its
designated requirement names the certificate, and a build rebuilt from changed source kept its
Accessibility grant. Set `CODE_SIGN_IDENTITY` to the certificate's name and leave
`DEVELOPMENT_TEAM` empty.

Two things matter on that route.

`project.yml` turns off Xcode's debug dylib with `ENABLE_DEBUG_DYLIB`. The hardened runtime
refuses to load that dylib when the signer has no team ID, and the app dies at launch.

macOS keys the Accessibility list by bundle id. A second build of the same bundle id with a
different signer shows the existing row as enabled while staying untrusted. Give a fork its own
bundle id. See Forking below.

The hardened runtime is on, because notarization requires it.

A build with no `DEVELOPMENT_TEAM`, ad-hoc or self-signed, also carries the
`com.apple.security.cs.disable-library-validation` entitlement. Under the hardened runtime an app
loads only frameworks signed by Apple or by its own team, so without the entitlement an ad-hoc
Release build dies at launch loading Sparkle. A build with a team does not carry it.

The app is not sandboxed. It writes Apple's screencapture defaults, watches a folder you name, and
installs global event monitors.

## Releasing

[releasing.md](releasing.md) has the checks before a release, the steps to publish it, and how to
write its release notes. This section covers the script.

`scripts/release.sh <version>` builds a Release archive, exports it Developer ID signed, packages a
disk image with an Applications alias, notarizes it, and staples the ticket. Finder lays out the
disk image: a small window with the app on the left, Applications on the right, and a looping red
arrow between them, which `scripts/dmg-background.swift` draws at build time. So the first
run asks for your terminal to control Finder, and the script stops if a volume named Vignette is
already mounted, because the new image would then mount under another name.

```
./scripts/release.sh 0.1.0 --dry-run   # everything but notarization
./scripts/release.sh 0.1.0             # the real thing
```

It refuses to run without three things:

- **A Developer ID certificate** in `scripts/signing.env`, with `DEVELOPMENT_TEAM` set. An ad-hoc or
  self-signed build cannot be notarized.
- **Notarization credentials**, unless `--dry-run`. Store them once:

  ```
  xcrun notarytool store-credentials vignette \
    --apple-id <your Apple ID> --team-id <your team id> --password <app-specific password>
  ```

  The app-specific password comes from appleid.apple.com under Sign-In and Security. The profile
  name is `vignette`; `NOTARY_PROFILE` in the environment picks another.
- **The update signing key** in your login Keychain, under the account `vignette`.
  `SPARKLE_ACCOUNT` in the environment picks another. Before building the disk image, the script
  checks that the key's public half is the app's `SUPublicEDKey`. After stapling, Sparkle's
  `generate_appcast` signs the image and writes `build/dist/appcast.xml`. The Keychain may ask for
  your password the first time a Sparkle tool reads the key; choose Always Allow. Keep a backup of
  the key in a password manager: `generate_keys --account vignette -x <file>` exports it. Installs
  trust only this key, so without it no later version can reach them. Sparkle's tools,
  `generate_keys` among them, are in `build/release/SourcePackages/artifacts/sparkle/Sparkle/bin/`
  after the script has built an archive. A dry run gets that far without a key.

A real release also refuses a dirty working tree, so the artifact matches the tag it goes out
under. A dry run does not check.

The script archives and exports rather than running `xcodebuild build`. A plain build is signed for
development and carries the `get-task-allow` entitlement whatever the configuration says, and the
notary service rejects a binary that has it. The script checks for that entitlement, for the
hardened runtime, and for a strict signature before it packages anything.

A `.dmg` rather than a `.zip` on purpose. An app launched out of a downloaded zip is still
quarantined, and macOS runs it from a randomized read-only location. Vignette registers a URL
scheme, writes `~/.config/vignette/settings.json`, and needs an Accessibility grant, none of which
survive that. Dragging out of a disk image into Applications clears the quarantine. An app opened
straight from the disk image offers to move itself to Applications (`AppLocation.swift`).

Publishing is two commands, which the script prints when it finishes:

```
git tag v0.1.0 && git push origin v0.1.0
gh release create v0.1.0 build/dist/Vignette-0.1.0.dmg build/dist/appcast.xml --title "Vignette 0.1.0"
```

Upload `appcast.xml` with every release. The app reads
`https://github.com/petekp/vignette/releases/latest/download/appcast.xml`, which GitHub redirects to
the newest release's copy, so a release without it leaves every install on the version before.
Installs of 0.1.0 and 0.1.1 have no updater and never read it.

The README and the site link to `/releases/latest`, so both always point at the newest release.

## Forking

1. In `project.yml`, change `name`, the target and scheme keys that repeat it, both
   `PRODUCT_BUNDLE_IDENTIFIER` values, and the URL scheme, `VIGNETTE_URL_SCHEME`. These follow the
   bundle id at runtime (`Sources/Identity.swift`): the Application Support folder, which holds the
   drawings, the status item's saved position, and the hotkey registration. The log,
   `~/Library/Logs/<name>.log`, follows `name`. The agent plugin installs as
   `vignette@<URL scheme>` in Claude Code and Codex and as `<URL scheme>` in Antigravity, and the
   settings file is `~/.config/<URL scheme>/settings.json`.
2. Add `scripts/signing.env` with your certificate. Or accept ad-hoc and re-grant Accessibility
   after each rebuild if you use the double-tap shortcut.
3. Run `./scripts/build.sh --test`. A clone builds with no manual step.
4. Point `SUFeedURL` in `project.yml` at your own releases and make your own update key.
   `generate_keys --account <name>` prints the public key for `SUPublicEDKey`, and
   `SPARKLE_ACCOUNT=<name>` tells `scripts/release.sh` to sign with it. Keep `SUFeedURL` in the
   form `https://github.com/<owner>/<repo>/releases/latest/download/appcast.xml`. `release.sh`
   refuses any other.
5. Point `VignetteIssuesURL` in `project.yml` at your own repository's new-issue page, or remove it
   to leave Report a Problem… out of the menu. The form it opens is
   `.github/ISSUE_TEMPLATE/bug_report.yml`.
