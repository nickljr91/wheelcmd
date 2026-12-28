#!/bin/bash
# Script to completely reset wheelcmd app data for fresh testing

echo "🧹 wheelcmd - Clean Reset Script"
echo "=================================="
echo ""

BUNDLE_ID="com.thingdash.smartwheel"
APP_NAME="wheelcmd"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

echo -e "${YELLOW}This will remove ALL app data including:${NC}"
echo "  • Leftover license data from older versions (Keychain)"
echo "  • App preferences (UserDefaults)"
echo "  • Menu configurations"
echo "  • All saved settings"
echo ""
read -p "Continue? (y/N) " -n 1 -r
echo ""

if [[ ! $REPLY =~ ^[Yy]$ ]]; then
    echo "Cancelled."
    exit 0
fi

echo ""
echo "Checking what exists..."
echo ""

# Check for menu config
CONFIG_FILE="$HOME/Library/Application Support/SmartWheel/menu-config.json"
if [ -f "$CONFIG_FILE" ]; then
    echo "  📄 Menu configuration: $CONFIG_FILE"
    # Show first few lines to verify
    echo "     (Config size: $(du -h "$CONFIG_FILE" | cut -f1))"
fi

# Check for keychain entries
if security find-generic-password -s "$BUNDLE_ID" -a "licenseKey" 2>/dev/null >/dev/null; then
    echo "  🔑 License key in Keychain"
fi

if security find-generic-password -s "$BUNDLE_ID" -a "trialStartDate" 2>/dev/null >/dev/null; then
    echo "  🔑 Trial date in Keychain"
fi

# Check for preferences
PREF_FILE="$HOME/Library/Preferences/${BUNDLE_ID}.plist"
if [ -f "$PREF_FILE" ]; then
    echo "  ⚙️  Preferences file: $PREF_FILE"
fi

echo ""
read -p "Proceed with deletion? (y/N) " -n 1 -r
echo ""

if [[ ! $REPLY =~ ^[Yy]$ ]]; then
    echo "Cancelled."
    exit 0
fi

echo ""
echo "Step 1: Killing running app instances..."
killall "$APP_NAME" 2>/dev/null && echo -e "${GREEN}✓${NC} App terminated" || echo "  (App not running)"

echo ""
echo "Step 2: Clearing Keychain entries..."
# Delete license key
security delete-generic-password -s "$BUNDLE_ID" -a "licenseKey" 2>/dev/null && \
    echo -e "${GREEN}✓${NC} License key removed" || echo "  (No license key found)"

# Delete activation date
security delete-generic-password -s "$BUNDLE_ID" -a "activationDate" 2>/dev/null && \
    echo -e "${GREEN}✓${NC} Activation date removed" || echo "  (No activation date found)"

# Delete trial start date
security delete-generic-password -s "$BUNDLE_ID" -a "trialStartDate" 2>/dev/null && \
    echo -e "${GREEN}✓${NC} Trial start date removed" || echo "  (No trial date found)"

echo ""
echo "Step 3: Clearing UserDefaults..."
defaults delete "$BUNDLE_ID" 2>/dev/null && \
    echo -e "${GREEN}✓${NC} UserDefaults cleared" || echo "  (No UserDefaults found)"

echo ""
echo "Step 4: Clearing app container data..."

# Remove menu configuration file
CONFIG_FILE="$HOME/Library/Application Support/SmartWheel/menu-config.json"
if [ -f "$CONFIG_FILE" ]; then
    rm "$CONFIG_FILE"
    echo -e "${GREEN}✓${NC} Menu configuration file removed (menu-config.json)"
else
    echo "  (No menu configuration file found)"
fi

# Remove Application Support folder
APP_SUPPORT="$HOME/Library/Application Support/SmartWheel"
if [ -d "$APP_SUPPORT" ]; then
    rm -rf "$APP_SUPPORT"
    echo -e "${GREEN}✓${NC} Application Support folder removed"
else
    echo "  (No Application Support folder found)"
fi

# Remove preference files
PREF_FILE="$HOME/Library/Preferences/${BUNDLE_ID}.plist"
if [ -f "$PREF_FILE" ]; then
    rm "$PREF_FILE"
    echo -e "${GREEN}✓${NC} Preference file removed"
else
    echo "  (No preference file found)"
fi

# Remove caches
CACHE_DIR="$HOME/Library/Caches/$BUNDLE_ID"
if [ -d "$CACHE_DIR" ]; then
    rm -rf "$CACHE_DIR"
    echo -e "${GREEN}✓${NC} Cache folder removed"
else
    echo "  (No cache folder found)"
fi

# Remove logs
LOG_DIR="$HOME/Library/Logs/$APP_NAME"
if [ -d "$LOG_DIR" ]; then
    rm -rf "$LOG_DIR"
    echo -e "${GREEN}✓${NC} Log folder removed"
else
    echo "  (No log folder found)"
fi

echo ""
echo -e "${GREEN}✅ Clean reset complete!${NC}"
echo ""
echo "Next steps:"
echo "  1. Build and run the app in Xcode"
echo "  2. App will start with the default menu"
echo ""
