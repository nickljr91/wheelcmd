#!/bin/bash
set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

echo -e "${GREEN}========================================${NC}"
echo -e "${GREEN}Building wheelcmd Release${NC}"
echo -e "${GREEN}========================================${NC}"

# Configuration
PROJECT_NAME="wheelcmd"
SCHEME="wheelcmd"
WORKSPACE="wheelcmd.xcodeproj"
BUILD_DIR="$(pwd)/build"
ARCHIVE_PATH="${BUILD_DIR}/wheelcmd.xcarchive"
EXPORT_PATH="${BUILD_DIR}/export"
EXPORT_OPTIONS_PLIST="$(pwd)/ExportOptions.plist"

# Clean previous builds
echo -e "${YELLOW}Cleaning previous builds...${NC}"
rm -rf "${BUILD_DIR}"
mkdir -p "${BUILD_DIR}"

# Check if xcpretty is available
if command -v xcpretty &> /dev/null; then
    XCPRETTY_CMD="| xcpretty"
else
    echo -e "${YELLOW}Note: xcpretty not found, showing raw output${NC}"
    XCPRETTY_CMD=""
fi

# Build archive
echo -e "${YELLOW}Building archive...${NC}"
if [ -n "$XCPRETTY_CMD" ]; then
    xcodebuild archive \
        -project "${WORKSPACE}" \
        -scheme "${SCHEME}" \
        -configuration Release \
        -archivePath "${ARCHIVE_PATH}" \
        -destination 'generic/platform=macOS' \
        CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO \
        | xcpretty || exit 1
else
    xcodebuild archive \
        -project "${WORKSPACE}" \
        -scheme "${SCHEME}" \
        -configuration Release \
        -archivePath "${ARCHIVE_PATH}" \
        -destination 'generic/platform=macOS' \
        CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO || exit 1
fi

# Export archive
echo -e "${YELLOW}Exporting archive...${NC}"
if [ -n "$XCPRETTY_CMD" ]; then
    xcodebuild -exportArchive \
        -archivePath "${ARCHIVE_PATH}" \
        -exportPath "${EXPORT_PATH}" \
        -exportOptionsPlist "${EXPORT_OPTIONS_PLIST}" \
        | xcpretty || exit 1
else
    xcodebuild -exportArchive \
        -archivePath "${ARCHIVE_PATH}" \
        -exportPath "${EXPORT_PATH}" \
        -exportOptionsPlist "${EXPORT_OPTIONS_PLIST}" || exit 1
fi

# Verify export
APP_PATH="${EXPORT_PATH}/${PROJECT_NAME}.app"
if [ ! -d "${APP_PATH}" ]; then
    echo -e "${RED}Error: ${APP_PATH} not found after export${NC}"
    exit 1
fi

# Check code signing
echo -e "${YELLOW}Verifying code signature...${NC}"
codesign --verify --deep --strict --verbose=2 "${APP_PATH}"

# Display signature details
echo -e "${YELLOW}Signature details:${NC}"
codesign -dv "${APP_PATH}" 2>&1

echo -e "${GREEN}========================================${NC}"
echo -e "${GREEN}Build Complete!${NC}"
echo -e "${GREEN}App location: ${APP_PATH}${NC}"
echo -e "${GREEN}========================================${NC}"
