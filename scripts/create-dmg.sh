#!/bin/bash
set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=_notary_lib.sh
source "${SCRIPT_DIR}/_notary_lib.sh"

echo -e "${GREEN}========================================${NC}"
echo -e "${GREEN}Creating wheelcmd DMG${NC}"
echo -e "${GREEN}========================================${NC}"

# Options
SIGN_DMG=true
NOTARIZE_DMG=true
for arg in "$@"; do
    case "$arg" in
        --no-sign) SIGN_DMG=false; NOTARIZE_DMG=false ;;   # local test DMG (unsigned)
        --no-notarize) NOTARIZE_DMG=false ;;
    esac
done

# Configuration
PROJECT_NAME="wheelcmd"
BUILD_DIR="$(pwd)/build"
EXPORT_PATH="${BUILD_DIR}/export"
APP_PATH="${EXPORT_PATH}/${PROJECT_NAME}.app"
VERSION=$(defaults read "${APP_PATH}/Contents/Info.plist" CFBundleShortVersionString)
DMG_NAME="${PROJECT_NAME}-v${VERSION}.dmg"
DMG_PATH="${BUILD_DIR}/${DMG_NAME}"

# Check if create-dmg is installed
if ! command -v create-dmg &> /dev/null; then
    echo -e "${YELLOW}create-dmg not found. Installing via Homebrew...${NC}"
    if ! command -v brew &> /dev/null; then
        echo -e "${RED}Error: Homebrew not installed. Please install from https://brew.sh${NC}"
        exit 1
    fi
    brew install create-dmg
fi

# Verify app exists
if [ ! -d "${APP_PATH}" ]; then
    echo -e "${RED}Error: ${APP_PATH} not found${NC}"
    echo -e "${YELLOW}Run ./scripts/build-release.sh first${NC}"
    exit 1
fi

# Remove old DMG if exists
if [ -f "${DMG_PATH}" ]; then
    echo -e "${YELLOW}Removing old DMG...${NC}"
    rm "${DMG_PATH}"
fi

# Create DMG
echo -e "${YELLOW}Creating DMG...${NC}"
create-dmg \
    --volname "${PROJECT_NAME}" \
    --volicon "${APP_PATH}/Contents/Resources/AppIcon.icns" \
    --window-pos 200 120 \
    --window-size 600 400 \
    --icon-size 100 \
    --icon "${PROJECT_NAME}.app" 175 190 \
    --hide-extension "${PROJECT_NAME}.app" \
    --app-drop-link 425 190 \
    --no-internet-enable \
    "${DMG_PATH}" \
    "${APP_PATH}"

# Verify DMG
if [ ! -f "${DMG_PATH}" ]; then
    echo -e "${RED}Error: DMG creation failed${NC}"
    exit 1
fi

# Sign the DMG with the Developer ID Application cert (Gatekeeper expects a
# signed, notarized disk image for a clean download experience).
if [ "$SIGN_DMG" = true ]; then
    DEV_ID_HASH=$(security find-identity -v -p codesigning \
        | awk '/Developer ID Application/ {print $2; exit}')
    if [ -z "${DEV_ID_HASH}" ]; then
        echo -e "${RED}Error: no 'Developer ID Application' certificate found in the keychain.${NC}"
        echo -e "${YELLOW}Create one in Xcode → Settings → Accounts → Manage Certificates → + → Developer ID Application,${NC}"
        echo -e "${YELLOW}or run with --no-sign to produce an unsigned local test DMG.${NC}"
        exit 1
    fi
    echo -e "${YELLOW}Signing DMG with ${DEV_ID_HASH}...${NC}"
    codesign --sign "${DEV_ID_HASH}" --timestamp "${DMG_PATH}"
    codesign --verify --verbose=2 "${DMG_PATH}"
else
    echo -e "${YELLOW}Skipping DMG signing (--no-sign): this DMG is for local testing only.${NC}"
fi

# Notarize + staple the DMG (Apple inspects the app inside; stapling lets it
# pass Gatekeeper even on first launch offline).
if [ "$NOTARIZE_DMG" = true ]; then
    echo -e "${YELLOW}Notarizing DMG...${NC}"
    resolve_notary_creds || exit 1
    notarize_artifact "${DMG_PATH}"
else
    echo -e "${YELLOW}Skipping DMG notarization.${NC}"
fi

# Calculate checksum
echo -e "${YELLOW}Generating SHA256 checksum...${NC}"
CHECKSUM=$(shasum -a 256 "${DMG_PATH}" | awk '{print $1}')
echo "${CHECKSUM}" > "${DMG_PATH}.sha256"

echo -e "${GREEN}========================================${NC}"
echo -e "${GREEN}DMG Created Successfully!${NC}"
echo -e "${GREEN}Location: ${DMG_PATH}${NC}"
echo -e "${GREEN}Checksum: ${CHECKSUM}${NC}"
echo -e "${GREEN}========================================${NC}"

# Display file size
FILE_SIZE=$(ls -lh "${DMG_PATH}" | awk '{print $5}')
echo -e "${YELLOW}File size: ${FILE_SIZE}${NC}"

if [ "$NOTARIZE_DMG" = true ] && [ "$SIGN_DMG" = true ]; then
    echo -e "${GREEN}This DMG is signed, notarized, and stapled — ready to distribute.${NC}"
fi
