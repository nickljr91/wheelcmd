# wheelcmd Distribution Guide

This guide explains how to build, notarize, and distribute wheelcmd.

## Quick Release Workflow (For Subsequent Releases)

### Step 1: Update Version Number

Open Xcode and update version:

1. Open `wheelcmd.xcodeproj` in Xcode
2. Select the **wheelcmd** target
3. Go to **General** tab
4. Update **Version** (Marketing Version): e.g., `1.0` → `1.1` or `1.0.1`
5. Update **Build** number: `1` → `2` (always increment)

### Step 2: Build, Notarize, and Create DMG

```bash
# One-time: store notary credentials in the keychain (see "Notary credentials" below)
#   xcrun notarytool store-credentials wheelcmd-notary \
#     --apple-id you@example.com --team-id FAW27YD6TQ --password <app-specific-pw>

# Run full release with notarization
./scripts/release.sh

# Output will be in:
# - build/export/wheelcmd.app
# - build/wheelcmd-vX.X.X.dmg
# - build/wheelcmd-vX.X.X.dmg.sha256
```

**Note:** The `release.sh` script automatically:

- Builds and archives the app
- Signs the app with Developer ID (Hardened Runtime)
- Notarizes the app and staples its ticket
- Creates the DMG, then **signs, notarizes, and staples the DMG itself**
- Generates SHA256 checksum

For a quick local packaging check without a Developer ID cert or notarization:

```bash
./scripts/release.sh --test-dmg   # builds an UNSIGNED DMG for local testing only
```

### Step 3: Test the DMG

```bash
# Open and test installation
open build/wheelcmd-v1.0.1.dmg

# Test on a clean Mac without Xcode (recommended)
# Verify no Gatekeeper warnings appear
```

### Step 4: Upload to Hosting (Optional)

If you're using cloud hosting:

```bash
# Amazon S3
./scripts/upload-release.sh --provider s3 --bucket wheelcmd-releases --region us-east-1

# DigitalOcean Spaces
./scripts/upload-release.sh --provider spaces --bucket wheelcmd-releases --region nyc3

# Backblaze B2
./scripts/upload-release.sh --provider b2 --bucket wheelcmd-releases
```

### Step 5: Commit and Tag Release

```bash
# Commit version bump
git add wheelcmd.xcodeproj/project.pbxproj
git commit -m "Bump version to 1.0.1"

# Tag the release
git tag v1.0.1
git push origin main --tags
```

### Step 6: Update Website/Announce

- Update download links on your website
- Update version number in documentation
- Create release announcement

---

## Quick Start (First Time Setup)

To create a release DMG (without notarization for testing):

```bash
./scripts/release.sh --skip-notarization
```

For full production release with notarization (store credentials once, then just run):

```bash
xcrun notarytool store-credentials wheelcmd-notary \
  --apple-id "your@email.com" --team-id FAW27YD6TQ --password "xxxx-xxxx-xxxx-xxxx"
./scripts/release.sh
```

(Env vars `APPLE_ID` / `APPLE_APP_PASSWORD` / `TEAM_ID` also work as a fallback if you
don't want to store a keychain profile.)

## Prerequisites

### Required

1. **Xcode** (latest version recommended)
2. **Active Apple Developer Account** ($99/year)
   - Membership: https://developer.apple.com/programs/
3. **Developer ID Application Certificate**
   - Create at: https://developer.apple.com/account/resources/certificates
   - Download and install in Keychain

### Optional (but recommended)

4. **Homebrew** - Package manager for installing tools

   ```bash
   /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
   ```

5. **create-dmg** - For creating installer DMGs

   ```bash
   brew install create-dmg
   ```

6. **xcpretty** - For prettier build output
   ```bash
   gem install xcpretty
   ```

## Setup Instructions

### 1. Apple Developer Account Setup

#### Create Developer ID Certificate

1. Go to https://developer.apple.com/account/resources/certificates
2. Click the "+" button to create a new certificate
3. Select "Developer ID Application"
4. Follow the prompts to generate a Certificate Signing Request (CSR)
5. Download and double-click to install in Keychain

#### Create App-Specific Password for Notarization

1. Go to https://appleid.apple.com/account/manage
2. Navigate to "Security" section
3. Under "App-Specific Passwords", click "Generate Password"
4. Label it "wheelcmd Notarization"
5. Copy the generated password (format: xxxx-xxxx-xxxx-xxxx)
6. Save it securely (you'll need it for notarization)

### 2. Project Configuration

The project is already configured with:

- **Bundle Identifier**: `com.shineyup.app.wheelcmd`
- **Team ID**: `FAW27YD6TQ`
- **Marketing Version**: `1.0`
- **Build Number**: `1`
- **Hardened Runtime**: Enabled
- **Minimum macOS Version**: 13.0 (Ventura)

To update version numbers before release:

1. Open `wheelcmd.xcodeproj` in Xcode
2. Select the wheelcmd target
3. In General tab, update:
   - **Version**: Marketing version (e.g., 1.0.1)
   - **Build**: Build number (e.g., 2)

## Build Scripts

### `release.sh` - Master Release Script

Creates a complete release build with all steps.

```bash
# Full release with notarization
./scripts/release.sh

# Options:
./scripts/release.sh --skip-notarization  # Skip Apple notarization
./scripts/release.sh --skip-dmg           # Only build app, skip DMG
./scripts/release.sh --help               # Show help
```

**Output:**

- `build/export/wheelcmd.app` - Signed application
- `build/wheelcmd-vX.X.X.dmg` - Installer DMG
- `build/wheelcmd-vX.X.X.dmg.sha256` - Checksum file

### `build-release.sh` - Build and Sign

Builds the app in Release configuration and signs it.

```bash
./scripts/build-release.sh
```

**What it does:**

1. Cleans previous builds
2. Archives the app
3. Exports with Developer ID signing
4. Verifies code signature

### `notarize.sh` - Apple Notarization

Submits the app to Apple for notarization (removes Gatekeeper warnings).

**Credentials** are resolved automatically: it prefers the stored keychain profile
`wheelcmd-notary`, falling back to `APPLE_ID` / `APPLE_APP_PASSWORD` / `TEAM_ID` env vars.

```bash
./scripts/notarize.sh
```

**What it does:**

1. Creates ZIP of app
2. Submits to Apple notarization service (once, `--wait`)
3. Waits for approval (usually 2-5 minutes)
4. Staples notarization ticket to the app

### `create-dmg.sh` - Create Installer DMG

Creates a user-friendly DMG installer, then signs, notarizes, and staples it.

```bash
./scripts/create-dmg.sh                 # sign + notarize + staple the DMG
./scripts/create-dmg.sh --no-notarize   # sign only (no notarization)
./scripts/create-dmg.sh --no-sign       # unsigned local test DMG
```

**What it does:**

1. Creates DMG with app and Applications symlink
2. Sets custom window size and icon positions
3. Signs the DMG with the Developer ID Application cert
4. Notarizes the DMG and staples the ticket (unless `--no-notarize`/`--no-sign`)
5. Generates SHA256 checksum

### `upload-release.sh` - Upload to Hosting

Uploads the release DMG to your hosting provider.

**Supported providers:**

- Amazon S3
- DigitalOcean Spaces
- Backblaze B2

```bash
# Amazon S3
./scripts/upload-release.sh --provider s3 --bucket wheelcmd-releases --region us-east-1

# DigitalOcean Spaces
./scripts/upload-release.sh --provider spaces --bucket wheelcmd-releases --region nyc3

# Backblaze B2
./scripts/upload-release.sh --provider b2 --bucket wheelcmd-releases
```

**Setup hosting CLI tools:**

For S3:

```bash
brew install awscli
aws configure  # Enter AWS credentials
```

For DigitalOcean Spaces:

```bash
brew install s3cmd
s3cmd --configure  # Enter Spaces credentials
```

For Backblaze B2:

```bash
brew install b2-cli
b2 authorize-account  # Enter B2 credentials
```

## Release Workflow

### Development/Testing Release

For internal testing without notarization:

```bash
# 1. Update version in Xcode (e.g., 1.0.1-beta)

# 2. Build without notarization
./scripts/release.sh --skip-notarization

# 3. Test the DMG
open build/wheelcmd-v1.0.1-beta.dmg
```

### Production Release

For public distribution with full notarization:

```bash
# 1. Update version in Xcode (e.g., 1.0.1)

# 2. Ensure notary credentials are stored (one-time; see "Notary credentials")
#    xcrun notarytool store-credentials wheelcmd-notary \
#      --apple-id you@example.com --team-id FAW27YD6TQ --password <app-specific-pw>

# 3. Create full release
./scripts/release.sh

# 4. Test DMG on clean Mac (no dev tools)

# 5. Upload to hosting
./scripts/upload-release.sh --provider s3 --bucket your-bucket --region us-east-1

# 6. Update website download links

# 7. Create release announcement
```

## Hosting Setup

### Option 1: Amazon S3 + CloudFront

**Pros:** Reliable, fast CDN, scalable
**Cons:** More complex setup, additional cost for CloudFront

1. Create S3 bucket: `wheelcmd-releases`
2. Enable public read access for `releases/` and `latest/` folders
3. Optional: Set up CloudFront distribution for custom domain
4. Folder structure:
   ```
   wheelcmd-releases/
   ├── latest/
   │   └── wheelcmd.dmg
   └── releases/
       ├── v1.0.0/
       │   ├── wheelcmd-v1.0.0.dmg
       │   └── wheelcmd-v1.0.0.dmg.sha256
       └── v1.0.1/
   ```

### Option 2: DigitalOcean Spaces

**Pros:** Simple, includes CDN, predictable pricing
**Cons:** Less features than AWS

1. Create Space: `wheelcmd-releases`
2. Set files to public
3. Enable CDN
4. Custom domain: `downloads.wheelcmd.com`

### Option 3: Backblaze B2

**Pros:** Very cheap, pay-as-you-go
**Cons:** Manual CDN setup, fewer integrations

1. Create bucket: `wheelcmd-releases`
2. Configure public access
3. Set up friendly URLs in bucket settings

## Download Page

Create a download page on your website:

```html
<!-- Example download page section -->
<div class="download-section">
  <h2>Download wheelcmd</h2>
  <p>Version 1.0 - macOS 13.0 or later</p>

  <a
    href="https://downloads.wheelcmd.com/latest/wheelcmd.dmg"
    class="download-button"
  >
    Download wheelcmd.dmg
  </a>

  <p class="download-info">
    File size: ~5 MB<br />
    Requires macOS Ventura (13.0) or later
  </p>

  <h3>Installation</h3>
  <ol>
    <li>Download wheelcmd.dmg</li>
    <li>Open the DMG file</li>
    <li>Drag wheelcmd to Applications folder</li>
    <li>Launch from Applications</li>
  </ol>

</div>
```

## Troubleshooting

### Code Signing Issues

**Problem:** "No signing certificate found"
**Solution:**

1. Open Xcode → Settings → Accounts
2. Select your Apple ID
3. Click "Manage Certificates"
4. Download certificates if needed
5. Ensure "Developer ID Application" certificate is installed

### Notarization Fails

**Problem:** Notarization rejected
**Solution:**

1. Check notarization log:
   ```bash
   xcrun notarytool log <submission-id> --apple-id your@email.com --password xxxx-xxxx-xxxx-xxxx
   ```
2. Common issues:
   - Missing Hardened Runtime (already enabled in project)
   - Invalid entitlements
   - Code signing issues

### Gatekeeper Warnings

**Problem:** "Cannot open because it is from an unidentified developer"
**Solution:**

- Run full notarization process (don't skip with --skip-notarization)
- Verify notarization: `spctl -a -v build/export/wheelcmd.app`
- Ensure ticket is stapled: `stapler validate build/export/wheelcmd.app`

### DMG Creation Fails

**Problem:** create-dmg command not found
**Solution:**

```bash
brew install create-dmg
```

## Build Artifacts

After running `./scripts/release.sh`, you'll find:

```
build/
├── export/
│   └── wheelcmd.app              # Signed and notarized app
├── wheelcmd.xcarchive            # Xcode archive
├── wheelcmd-v1.0.0.dmg           # Installer DMG
├── wheelcmd-v1.0.0.dmg.sha256    # Checksum
└── wheelcmd.zip                  # Notarization submission ZIP
```

## Version Incrementing

Before each release:

1. **Bug Fixes:** Increment patch version (1.0.0 → 1.0.1)
2. **New Features:** Increment minor version (1.0.1 → 1.1.0)
3. **Breaking Changes:** Increment major version (1.1.0 → 2.0.0)
4. **Build Number:** Always increment (1 → 2 → 3...)

Update in Xcode:

- Target → General → Version (Marketing Version)
- Target → General → Build (Current Project Version)

## Security Best Practices

1. **Never commit credentials**
   - Keep APPLE_APP_PASSWORD secure
   - Use environment variables, not hardcoded values

2. **Verify signatures**

   ```bash
   codesign -dv --verbose=4 build/export/wheelcmd.app
   spctl -a -v build/export/wheelcmd.app
   ```

3. **Test on clean Mac**
   - Always test final DMG on a Mac without Xcode
   - Verify Gatekeeper doesn't block the app

4. **Keep certificates secure**
   - Developer ID certificates are precious
   - Backup and protect your Keychain

## Next Steps

Now that distribution is set up, consider:

1. **Auto-Updates** - Implement Sparkle framework (Phase 5 in checklist)
2. **Analytics** - Track downloads and usage
3. **Crash Reporting** - Integrate crash reporting service
4. **Beta Testing** - Set up TestFlight or manual beta program
5. **Marketing** - Prepare launch announcement and press kit

## Support

If you encounter issues:

1. Check build logs in `build/` directory
2. Review Xcode console for errors
3. Verify Apple Developer account status
4. Test on multiple macOS versions
