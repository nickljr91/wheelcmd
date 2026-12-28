# Sparkle auto-update — setup & release runbook

wheelcmd uses [Sparkle](https://sparkle-project.org) for auto-updates (direct
download, no App Store). Updates are **EdDSA-signed** so a compromised download
host can't push a malicious build.

## Hosting model

- **Source and releases** both live in the public repo `nickljr91/wheelcmd`. The DMG
  and appcast are GitHub Release assets.
- The app's feed URL uses GitHub's stable "latest" redirect:
  `https://github.com/nickljr91/wheelcmd/releases/latest/download/appcast.xml`
  (always resolves to the newest release's `appcast.xml`).
- Each appcast entry's DMG enclosure points at that release's specific asset:
  `https://github.com/nickljr91/wheelcmd/releases/download/v<version>/wheelcmd-v<version>.dmg`

Config lives in [wheelcmd/Info.plist](wheelcmd/Info.plist): `SUFeedURL`,
`SUPublicEDKey`, `SUEnableAutomaticChecks`, `SUScheduledCheckInterval`.
The updater is wired in [UpdaterController.swift](wheelcmd/Models/UpdaterController.swift)
with a "Check for Updates…" item in the menu-bar menu
([WheelcmdApp.swift](wheelcmd/WheelcmdApp.swift)).

## One-time setup

1. **Add the Sparkle package** (Xcode UI — safer than hand-editing the project):
   File → Add Package Dependencies → `https://github.com/sparkle-project/Sparkle`
   → "Up to Next Major Version" → add the **Sparkle** product to the **wheelcmd** target.

2. **Generate the EdDSA signing keypair** (once). After the package resolves, its
   tools are in DerivedData. Run `generate_keys`:
   ```bash
   BIN=$(find ~/Library/Developer/Xcode/DerivedData -type f -name generate_keys -path '*Sparkle*' | head -1)
   "$BIN"
   ```
   - It stores the **private** key in your login Keychain (item "Private key for
     signing Sparkle updates") and prints the **public** key.
   - Paste that public key into `SUPublicEDKey` in `Info.plist`, replacing
     `REPLACE_WITH_SPARKLE_PUBLIC_ED_KEY`.
   - **Back up the private key** (`generate_keys -x sparkle_private_key.txt` exports
     it; store it somewhere safe and delete the file). Losing it means you can never
     sign an update your installed users will accept.

## Cutting a release

1. **Bump the version** in Xcode (wheelcmd target → General):
   - **Version** (Marketing Version) e.g. `1.0` → `1.1`
   - **Build** (`CFBundleVersion`) — **always increment**; Sparkle compares this
     number to decide whether an update is available.

   **Write the release notes** in [wheelcmd/Changelog.md](wheelcmd/Changelog.md): move
   the `## Unreleased` bullets under a new `## <version> — <YYYY-MM-DD>` heading. The
   app shows this section in its "What's New" window after the update, and the steps
   below reuse it for the GitHub release body and the Sparkle dialog. `release.sh`
   refuses to build without it. Keep it user-facing — no internals or sensitive detail.

2. **Build the signed, notarized DMG:**
   ```bash
   ./scripts/release.sh
   ```

3. **Generate + sign the appcast:**
   ```bash
   ./scripts/generate-appcast.sh
   # → build/appcast/appcast.xml (EdDSA-signed, release notes embedded from Changelog.md)
   # → build/release-notes-v<version>.md (for the GitHub release body)
   # + tells you the exact gh command
   ```

4. **Publish the GitHub release** (upload all three — versioned DMG, the constant
   `wheelcmd.dmg` copy, and appcast.xml):
   ```bash
   gh release create v1.1 \
     build/wheelcmd-v1.1.dmg build/wheelcmd.dmg build/appcast/appcast.xml \
     --repo nickljr91/wheelcmd --title "wheelcmd 1.1" --notes-file build/release-notes-v1.1.md
   ```

That's it — installed apps hit the "latest" appcast, see the newer `CFBundleVersion`,
verify the EdDSA signature against the embedded public key, and offer the update.

### Download links

- **Permanent "always latest" direct download** (use on the website):
  `https://github.com/nickljr91/wheelcmd/releases/latest/download/wheelcmd.dmg`
  — works forever because every release attaches a constant-named `wheelcmd.dmg`
  (produced by `generate-appcast.sh`).
- Versioned direct link (specific release): `…/releases/download/vX.Y/wheelcmd-vX.Y.dmg`
- Latest release page: `https://github.com/nickljr91/wheelcmd/releases/latest`

## Notes / gotchas

- The DMG filename must match what the appcast enclosure expects
  (`wheelcmd-v<version>.dmg`) — the release script already names it that way.
- If you host under a different owner/repo, set `REPO_OWNER` / `REPO_NAME` when
  running `generate-appcast.sh` **and** update `SUFeedURL` in Info.plist.
- The Sparkle EdDSA key is **separate** from your Apple Developer ID cert. Apple
  signing/notarization proves the app is from you; EdDSA proves the *update* is.
- Release notes come from `wheelcmd/Changelog.md` via `scripts/changelog-notes.sh`:
  `generate-appcast.sh` drops a `wheelcmd-v<version>.html` next to the DMG, which
  `generate_appcast` embeds as that item's `<description>` (the update dialog's notes).
