# wheelcmd Build Scripts

Quick reference for building and releasing wheelcmd.

## Quick Release (For Subsequent Versions)

```bash
# 1. Update version in Xcode (General tab)
#    - Marketing Version: 1.0 → 1.1 or 1.0.1
#    - Build Number: 1 → 2 (always increment)

# 2. Load credentials and build
source scripts/env-setup.sh
./scripts/release.sh

# 3. Test the DMG
open build/wheelcmd-v1.0.1.dmg
```

## Available Scripts

### `release.sh` - Master Release Script

Complete build, sign, notarize, and create DMG.

```bash
# Full release with notarization
./scripts/release.sh

# Skip notarization (for testing)
./scripts/release.sh --skip-notarization

# Build only, skip DMG creation
./scripts/release.sh --skip-dmg
```

### `build-release.sh` - Build & Sign Only

Build and sign the app without notarization or DMG.

```bash
./scripts/build-release.sh
```

Output: `build/export/wheelcmd.app`

### `notarize.sh` - Apple Notarization

Submit to Apple for notarization (requires app from `build-release.sh`).

**Required environment variables:**

```bash
export APPLE_ID="your@email.com"
export APPLE_APP_PASSWORD="xxxx-xxxx-xxxx-xxxx"
export TEAM_ID="YOUR_TEAM_ID"
```

```bash
./scripts/notarize.sh
```

### `create-dmg.sh` - Create Installer DMG

Create DMG installer from built app.

```bash
./scripts/create-dmg.sh
```

Output: `build/wheelcmd-vX.X.X.dmg`

### `upload-release.sh` - Upload to Cloud Hosting

Upload DMG to S3, Spaces, or B2.

```bash
# Amazon S3
./scripts/upload-release.sh --provider s3 --bucket wheelcmd-releases --region us-east-1

# DigitalOcean Spaces
./scripts/upload-release.sh --provider spaces --bucket wheelcmd-releases --region nyc3

# Backblaze B2
./scripts/upload-release.sh --provider b2 --bucket wheelcmd-releases
```

### `env-setup.sh` - Environment Variables

Store your Apple credentials (DO NOT commit to git).

```bash
#!/bin/bash
export APPLE_ID="you@example.com"
export APPLE_APP_PASSWORD="xxxx-xxxx-xxxx-xxxx"
export TEAM_ID="YOUR_TEAM_ID"
```

Load with:

```bash
source scripts/env-setup.sh
```

## Build Outputs

After running `./scripts/release.sh`, you'll find:

```
build/
├── wheelcmd.xcarchive           # Xcode archive
├── export/
│   └── wheelcmd.app              # Signed & notarized app
├── wheelcmd-v1.0.0.dmg          # Installer DMG
└── wheelcmd-v1.0.0.dmg.sha256   # Checksum file
```

## Troubleshooting

### "No signing certificate found"

1. Open Xcode → Settings → Accounts
2. Select your Apple ID
3. Click "Manage Certificates"
4. Ensure "Developer ID Application" certificate is installed

### "Notarization failed"

```bash
# Check notarization log
xcrun notarytool log <submission-id> --apple-id your@email.com --password xxxx-xxxx-xxxx-xxxx
```

### "App-specific password invalid"

Generate new password at: https://appleid.apple.com/account/manage

### Build hangs during export

Kill and retry:

```bash
killall xcodebuild
./scripts/release.sh
```

## Version Incrementing

**Bug fixes:** `1.0.0` → `1.0.1` (patch)
**New features:** `1.0.1` → `1.1.0` (minor)
**Breaking changes:** `1.1.0` → `2.0.0` (major)

Always increment build number: `1` → `2` → `3` → ...

## Security Notes

1. **Never commit `env-setup.sh` with real credentials** (already in .gitignore)
2. Keep Developer ID certificate secure (backup Keychain)
3. Test DMG on clean Mac before distribution
4. Always verify code signature: `codesign -dv build/export/wheelcmd.app`

## More Information

See [DISTRIBUTION.md](../DISTRIBUTION.md) for detailed documentation.
