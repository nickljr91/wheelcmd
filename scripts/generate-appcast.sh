#!/bin/bash
set -e

# Generates a Sparkle appcast.xml for the built DMG and EdDSA-signs it using the
# private key stored in your login Keychain by Sparkle's `generate_keys`.
#
# The enclosure URL points at the specific GitHub release asset for this version:
#   https://github.com/<owner>/<repo>/releases/download/v<version>/wheelcmd-v<version>.dmg
# while the app fetches the feed from the stable "latest" redirect
#   https://github.com/<owner>/<repo>/releases/latest/download/appcast.xml
#
# Prereq: the Sparkle SPM package must be added to the project (so its command
# line tools are present in DerivedData), and `generate_keys` must have been run
# once. Override tool discovery with SPARKLE_BIN=/path/to/Sparkle/bin.

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; NC='\033[0m'

# --- Public repo (hosts the DMG + appcast as release assets) ---
REPO_OWNER="${REPO_OWNER:-nickljr91}"
REPO_NAME="${REPO_NAME:-wheelcmd}"

BUILD_DIR="$(pwd)/build"

# Locate the built DMG
DMG_PATH=$(ls -t "${BUILD_DIR}"/wheelcmd-v*.dmg 2>/dev/null | head -1)
if [ -z "${DMG_PATH}" ] || [ ! -f "${DMG_PATH}" ]; then
    echo -e "${RED}Error: no build/wheelcmd-v*.dmg found. Run ./scripts/release.sh first.${NC}"
    exit 1
fi
DMG_NAME="$(basename "${DMG_PATH}")"
# wheelcmd-v1.0.dmg -> 1.0
VERSION="${DMG_NAME#wheelcmd-v}"; VERSION="${VERSION%.dmg}"
TAG="v${VERSION}"

# Locate Sparkle's generate_appcast tool
if [ -z "${SPARKLE_BIN}" ]; then
    FOUND=$(find "${HOME}/Library/Developer/Xcode/DerivedData" -type f -name generate_appcast -path '*Sparkle*' 2>/dev/null | head -1)
    if [ -n "${FOUND}" ]; then SPARKLE_BIN="$(dirname "${FOUND}")"; fi
fi
if [ -z "${SPARKLE_BIN}" ] || [ ! -x "${SPARKLE_BIN}/generate_appcast" ]; then
    echo -e "${RED}Error: could not find Sparkle's generate_appcast.${NC}"
    echo -e "${YELLOW}Add the Sparkle SPM package in Xcode (so its tools land in DerivedData),${NC}"
    echo -e "${YELLOW}or set SPARKLE_BIN=/path/to/Sparkle/bin (e.g. from the Sparkle release tarball).${NC}"
    exit 1
fi

# generate_appcast operates on a directory of archives; isolate this DMG in one.
APPCAST_DIR="${BUILD_DIR}/appcast"
rm -rf "${APPCAST_DIR}"; mkdir -p "${APPCAST_DIR}"
cp "${DMG_PATH}" "${APPCAST_DIR}/"

# Release notes come from wheelcmd/Changelog.md (the in-app "What's New" source).
# generate_appcast embeds a sibling "<archive-name>.html" as the item's notes, so the
# Sparkle update dialog shows the same text the app shows after installing.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NOTES_MD="${BUILD_DIR}/release-notes-v${VERSION}.md"
if bash "${SCRIPT_DIR}/changelog-notes.sh" "${VERSION}" --check; then
    bash "${SCRIPT_DIR}/changelog-notes.sh" "${VERSION}" > "${NOTES_MD}"
    bash "${SCRIPT_DIR}/changelog-notes.sh" "${VERSION}" --html > "${APPCAST_DIR}/${DMG_NAME%.dmg}.html"
    echo -e "${GREEN}Release notes for ${VERSION} taken from wheelcmd/Changelog.md${NC}"
else
    NOTES_MD=""
    echo -e "${YELLOW}Warning: wheelcmd/Changelog.md has no '## ${VERSION}' section — the update dialog will have no notes.${NC}"
fi

echo -e "${GREEN}Generating appcast for ${DMG_NAME} (version ${VERSION})...${NC}"
echo -e "${YELLOW}Enclosure URL prefix: https://github.com/${REPO_OWNER}/${REPO_NAME}/releases/download/${TAG}/${NC}"

"${SPARKLE_BIN}/generate_appcast" \
    --download-url-prefix "https://github.com/${REPO_OWNER}/${REPO_NAME}/releases/download/${TAG}/" \
    "${APPCAST_DIR}"

APPCAST="${APPCAST_DIR}/appcast.xml"
if [ ! -f "${APPCAST}" ]; then
    echo -e "${RED}Error: generate_appcast did not produce ${APPCAST}${NC}"
    exit 1
fi

# Also produce a constant-named copy so the website can link a permanent URL:
#   https://github.com/<owner>/<repo>/releases/latest/download/wheelcmd.dmg
# (Sparkle uses the versioned enclosure above; this copy is just for the download button.)
STABLE_DMG="${BUILD_DIR}/wheelcmd.dmg"
cp "${DMG_PATH}" "${STABLE_DMG}"

echo -e "${GREEN}========================================${NC}"
echo -e "${GREEN}appcast.xml generated + EdDSA-signed${NC}"
echo -e "${GREEN}  ${APPCAST}${NC}"
echo -e "${GREEN}========================================${NC}"
echo -e "${YELLOW}Next: create GitHub release '${TAG}' in ${REPO_OWNER}/${REPO_NAME} and upload ALL THREE:${NC}"
echo -e "  ${DMG_PATH}      (versioned — Sparkle enclosure)"
echo -e "  ${STABLE_DMG}    (constant name — permanent website link)"
echo -e "  ${APPCAST}"
echo -e "${YELLOW}e.g.:${NC}"
echo -e "  gh release create ${TAG} \"${DMG_PATH}\" \"${STABLE_DMG}\" \"${APPCAST}\" \\"
if [ -n "${NOTES_MD}" ]; then
    echo -e "    --repo ${REPO_OWNER}/${REPO_NAME} --title \"wheelcmd ${VERSION}\" --notes-file \"${NOTES_MD}\""
else
    echo -e "    --repo ${REPO_OWNER}/${REPO_NAME} --title \"wheelcmd ${VERSION}\" --notes \"...\""
fi
