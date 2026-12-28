#!/bin/bash
set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

echo -e "${BLUE}========================================${NC}"
echo -e "${BLUE}wheelcmd Release Builder${NC}"
echo -e "${BLUE}========================================${NC}"

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "${SCRIPT_DIR}")"

# Check if we're in the right directory
if [ ! -f "${PROJECT_DIR}/wheelcmd.xcodeproj/project.pbxproj" ]; then
    echo -e "${RED}Error: Must run from wheelcmd project root${NC}"
    exit 1
fi

cd "${PROJECT_DIR}"

# Parse command line arguments
SKIP_NOTARIZATION=false
SKIP_DMG=false
TEST_DMG=false

while [[ $# -gt 0 ]]; do
    case $1 in
        --skip-notarization)
            SKIP_NOTARIZATION=true
            shift
            ;;
        --skip-dmg)
            SKIP_DMG=true
            shift
            ;;
        --test-dmg)
            # Local packaging check: no app notarization, unsigned DMG.
            TEST_DMG=true
            SKIP_NOTARIZATION=true
            shift
            ;;
        --help)
            echo "Usage: $0 [OPTIONS]"
            echo ""
            echo "Options:"
            echo "  --test-dmg            Local check: build + unsigned DMG, no notarization"
            echo "  --skip-notarization    Skip Apple notarization (app + DMG)"
            echo "  --skip-dmg            Skip DMG creation"
            echo "  --help                Show this help message"
            echo ""
            echo "Notary credentials (needed unless --test-dmg / --skip-notarization):"
            echo "  Preferred: store a keychain profile once —"
            echo "    xcrun notarytool store-credentials wheelcmd-notary \\"
            echo "      --apple-id you@example.com --team-id FAW27YD6TQ --password <app-specific-pw>"
            echo "  Or export APPLE_ID / APPLE_APP_PASSWORD / TEAM_ID."
            exit 0
            ;;
        *)
            echo -e "${RED}Unknown option: $1${NC}"
            echo "Use --help for usage information"
            exit 1
            ;;
    esac
done

# Step 0: Every release needs its "What's New" notes. They live in wheelcmd/Changelog.md
# and are shown in-app after the update and in the Sparkle dialog (via generate-appcast.sh).
MARKETING_VERSION=$(grep -m1 'MARKETING_VERSION = ' wheelcmd.xcodeproj/project.pbxproj | sed -E 's/.*= *([^;]+);/\1/' | tr -d ' "')
if [ -n "${MARKETING_VERSION}" ] && [ "$TEST_DMG" = false ]; then
    if ! bash "${SCRIPT_DIR}/changelog-notes.sh" "${MARKETING_VERSION}" --check; then
        echo -e "${RED}Error: wheelcmd/Changelog.md has no '## ${MARKETING_VERSION} — <date>' section.${NC}"
        echo -e "${YELLOW}Write the release notes for ${MARKETING_VERSION} first (move the '## Unreleased' notes under it).${NC}"
        exit 1
    fi
    echo -e "${GREEN}Release notes found for ${MARKETING_VERSION} in wheelcmd/Changelog.md${NC}"
fi

# Step 1: Build and export
echo -e "\n${BLUE}[1/3] Building release...${NC}"
bash "${SCRIPT_DIR}/build-release.sh"

# Step 2: Notarize the app (optional; credentials resolved inside notarize.sh)
if [ "$SKIP_NOTARIZATION" = false ]; then
    echo -e "\n${BLUE}[2/3] Notarizing app with Apple...${NC}"
    bash "${SCRIPT_DIR}/notarize.sh"
else
    echo -e "\n${YELLOW}[2/3] Skipping app notarization...${NC}"
fi

# Step 3: Create DMG (optional). create-dmg.sh signs + notarizes + staples the
# DMG itself unless told otherwise.
if [ "$SKIP_DMG" = false ]; then
    echo -e "\n${BLUE}[3/3] Creating DMG...${NC}"
    if [ "$TEST_DMG" = true ]; then
        bash "${SCRIPT_DIR}/create-dmg.sh" --no-sign
    elif [ "$SKIP_NOTARIZATION" = true ]; then
        bash "${SCRIPT_DIR}/create-dmg.sh" --no-notarize
    else
        bash "${SCRIPT_DIR}/create-dmg.sh"
    fi
else
    echo -e "\n${YELLOW}[3/3] Skipping DMG creation...${NC}"
fi

# Summary
echo -e "\n${GREEN}========================================${NC}"
echo -e "${GREEN}Release Complete!${NC}"
echo -e "${GREEN}========================================${NC}"

BUILD_DIR="${PROJECT_DIR}/build"
echo -e "${GREEN}Build artifacts:${NC}"
echo -e "  App: ${BUILD_DIR}/export/wheelcmd.app"

if [ "$SKIP_DMG" = false ]; then
    DMG_FILE=$(ls -t ${BUILD_DIR}/*.dmg 2>/dev/null | head -1)
    if [ -n "$DMG_FILE" ]; then
        echo -e "  DMG: ${DMG_FILE}"
        if [ -f "${DMG_FILE}.sha256" ]; then
            echo -e "  SHA256: ${DMG_FILE}.sha256"
        fi
    fi
fi

if [ "$SKIP_NOTARIZATION" = true ]; then
    echo -e "\n${YELLOW}Warning: App was NOT notarized!${NC}"
    echo -e "${YELLOW}Users will see Gatekeeper warnings when downloading.${NC}"
    echo -e "${YELLOW}For distribution, run without --test-dmg/--skip-notarization.${NC}"
fi

echo -e "\n${GREEN}Next steps:${NC}"
echo -e "  1. Test the DMG on a clean Mac"
echo -e "  2. Upload to your hosting provider"
echo -e "  3. Update download links on your website"
