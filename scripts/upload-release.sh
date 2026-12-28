#!/bin/bash
set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

echo -e "${BLUE}========================================${NC}"
echo -e "${BLUE}wheelcmd Release Uploader${NC}"
echo -e "${BLUE}========================================${NC}"

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "${SCRIPT_DIR}")"
BUILD_DIR="${PROJECT_DIR}/build"

# Parse command line arguments
HOSTING_PROVIDER=""
BUCKET_NAME=""
REGION=""

while [[ $# -gt 0 ]]; do
    case $1 in
        --provider)
            HOSTING_PROVIDER="$2"
            shift 2
            ;;
        --bucket)
            BUCKET_NAME="$2"
            shift 2
            ;;
        --region)
            REGION="$2"
            shift 2
            ;;
        --help)
            echo "Usage: $0 --provider PROVIDER --bucket BUCKET [OPTIONS]"
            echo ""
            echo "Options:"
            echo "  --provider PROVIDER   Hosting provider (s3, spaces, b2)"
            echo "  --bucket BUCKET       Bucket/space name"
            echo "  --region REGION       Region (optional, default: us-east-1)"
            echo "  --help                Show this help message"
            echo ""
            echo "Supported providers:"
            echo "  s3       - Amazon S3 (requires aws-cli)"
            echo "  spaces   - DigitalOcean Spaces (requires s3cmd)"
            echo "  b2       - Backblaze B2 (requires b2-cli)"
            echo ""
            echo "Examples:"
            echo "  $0 --provider s3 --bucket wheelcmd-releases --region us-east-1"
            echo "  $0 --provider spaces --bucket wheelcmd-releases --region nyc3"
            exit 0
            ;;
        *)
            echo -e "${RED}Unknown option: $1${NC}"
            echo "Use --help for usage information"
            exit 1
            ;;
    esac
done

# Validate arguments
if [ -z "$HOSTING_PROVIDER" ] || [ -z "$BUCKET_NAME" ]; then
    echo -e "${RED}Error: Missing required arguments${NC}"
    echo "Use --help for usage information"
    exit 1
fi

# Set default region
if [ -z "$REGION" ]; then
    REGION="us-east-1"
fi

# Get version from DMG
DMG_FILE=$(ls -t ${BUILD_DIR}/*.dmg 2>/dev/null | head -1)
if [ -z "$DMG_FILE" ]; then
    echo -e "${RED}Error: No DMG file found in ${BUILD_DIR}${NC}"
    echo -e "${YELLOW}Run ./scripts/release.sh first${NC}"
    exit 1
fi

DMG_FILENAME=$(basename "${DMG_FILE}")
VERSION=$(echo "${DMG_FILENAME}" | sed -E 's/wheelcmd-v([0-9]+\.[0-9]+\.[0-9]+)\.dmg/\1/')

echo -e "${GREEN}Found DMG: ${DMG_FILENAME}${NC}"
echo -e "${GREEN}Version: ${VERSION}${NC}"

# Upload based on provider
case $HOSTING_PROVIDER in
    s3)
        echo -e "${YELLOW}Uploading to Amazon S3...${NC}"

        # Check if aws-cli is installed
        if ! command -v aws &> /dev/null; then
            echo -e "${RED}Error: aws-cli not found${NC}"
            echo -e "${YELLOW}Install with: brew install awscli${NC}"
            exit 1
        fi

        # Upload to versioned folder
        aws s3 cp "${DMG_FILE}" "s3://${BUCKET_NAME}/releases/v${VERSION}/${DMG_FILENAME}" --region "${REGION}"

        # Upload checksum
        if [ -f "${DMG_FILE}.sha256" ]; then
            aws s3 cp "${DMG_FILE}.sha256" "s3://${BUCKET_NAME}/releases/v${VERSION}/${DMG_FILENAME}.sha256" --region "${REGION}"
        fi

        # Update latest symlink by copying
        aws s3 cp "${DMG_FILE}" "s3://${BUCKET_NAME}/latest/wheelcmd.dmg" --region "${REGION}"

        echo -e "${GREEN}Upload complete!${NC}"
        echo -e "${GREEN}Download URL: https://${BUCKET_NAME}.s3.${REGION}.amazonaws.com/latest/wheelcmd.dmg${NC}"
        ;;

    spaces)
        echo -e "${YELLOW}Uploading to DigitalOcean Spaces...${NC}"

        # Check if s3cmd is installed
        if ! command -v s3cmd &> /dev/null; then
            echo -e "${RED}Error: s3cmd not found${NC}"
            echo -e "${YELLOW}Install with: brew install s3cmd${NC}"
            echo -e "${YELLOW}Configure with: s3cmd --configure${NC}"
            exit 1
        fi

        # Upload to versioned folder
        s3cmd put "${DMG_FILE}" "s3://${BUCKET_NAME}/releases/v${VERSION}/${DMG_FILENAME}"

        # Upload checksum
        if [ -f "${DMG_FILE}.sha256" ]; then
            s3cmd put "${DMG_FILE}.sha256" "s3://${BUCKET_NAME}/releases/v${VERSION}/${DMG_FILENAME}.sha256"
        fi

        # Update latest
        s3cmd put "${DMG_FILE}" "s3://${BUCKET_NAME}/latest/wheelcmd.dmg"

        echo -e "${GREEN}Upload complete!${NC}"
        echo -e "${GREEN}Download URL: https://${BUCKET_NAME}.${REGION}.digitaloceanspaces.com/latest/wheelcmd.dmg${NC}"
        ;;

    b2)
        echo -e "${YELLOW}Uploading to Backblaze B2...${NC}"

        # Check if b2 is installed
        if ! command -v b2 &> /dev/null; then
            echo -e "${RED}Error: b2-cli not found${NC}"
            echo -e "${YELLOW}Install with: brew install b2-cli${NC}"
            echo -e "${YELLOW}Authorize with: b2 authorize-account${NC}"
            exit 1
        fi

        # Upload to versioned folder
        b2 upload-file "${BUCKET_NAME}" "${DMG_FILE}" "releases/v${VERSION}/${DMG_FILENAME}"

        # Upload checksum
        if [ -f "${DMG_FILE}.sha256" ]; then
            b2 upload-file "${BUCKET_NAME}" "${DMG_FILE}.sha256" "releases/v${VERSION}/${DMG_FILENAME}.sha256"
        fi

        # Update latest
        b2 upload-file "${BUCKET_NAME}" "${DMG_FILE}" "latest/wheelcmd.dmg"

        echo -e "${GREEN}Upload complete!${NC}"
        echo -e "${GREEN}Configure friendly URL in B2 bucket settings${NC}"
        ;;

    *)
        echo -e "${RED}Error: Unsupported provider: ${HOSTING_PROVIDER}${NC}"
        echo "Supported providers: s3, spaces, b2"
        exit 1
        ;;
esac

echo -e "\n${GREEN}========================================${NC}"
echo -e "${GREEN}Next steps:${NC}"
echo -e "  1. Test download URL"
echo -e "  2. Update website download links"
echo -e "  3. Create release announcement"
echo -e "${GREEN}========================================${NC}"
