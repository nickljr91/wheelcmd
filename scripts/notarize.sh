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
echo -e "${GREEN}Notarizing wheelcmd.app${NC}"
echo -e "${GREEN}========================================${NC}"

# Configuration
PROJECT_NAME="wheelcmd"
BUILD_DIR="$(pwd)/build"
EXPORT_PATH="${BUILD_DIR}/export"
APP_PATH="${EXPORT_PATH}/${PROJECT_NAME}.app"
ZIP_PATH="${BUILD_DIR}/${PROJECT_NAME}.zip"

# Verify app exists
if [ ! -d "${APP_PATH}" ]; then
    echo -e "${RED}Error: ${APP_PATH} not found${NC}"
    echo -e "${YELLOW}Run ./scripts/build-release.sh first${NC}"
    exit 1
fi

# Resolve notary credentials (keychain profile or env vars)
echo -e "${YELLOW}Resolving notary credentials...${NC}"
resolve_notary_creds || exit 1

# Create ZIP for notarization (notarytool needs an archive, not a bare .app)
echo -e "${YELLOW}Creating ZIP for notarization...${NC}"
/usr/bin/ditto -c -k --keepParent "${APP_PATH}" "${ZIP_PATH}"

# Submit once, wait, then staple the ticket to the .app itself
echo -e "${YELLOW}Notarizing...${NC}"
notarize_artifact "${ZIP_PATH}" "${APP_PATH}"

echo -e "${GREEN}========================================${NC}"
echo -e "${GREEN}App notarized and stapled${NC}"
echo -e "${GREEN}========================================${NC}"
