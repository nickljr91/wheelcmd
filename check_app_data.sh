#!/bin/bash
# Script to show current wheelcmd app data (read-only)

echo "🔍 wheelcmd - Current App Data"
echo "=================================="
echo ""

BUNDLE_ID="com.thingdash.smartwheel"
CONFIG_FILE="$HOME/Library/Application Support/SmartWheel/menu-config.json"
PREF_FILE="$HOME/Library/Preferences/${BUNDLE_ID}.plist"

# Colors
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

echo -e "${BLUE}1. Menu Configuration:${NC}"
if [ -f "$CONFIG_FILE" ]; then
    echo -e "   ${GREEN}✓${NC} File exists: $CONFIG_FILE"
    echo "   Size: $(du -h "$CONFIG_FILE" | cut -f1)"
    echo "   Last modified: $(stat -f "%Sm" -t "%Y-%m-%d %H:%M:%S" "$CONFIG_FILE")"
    echo ""
    echo "   Preview (first 20 lines):"
    echo "   ----------------------------------------"
    head -20 "$CONFIG_FILE" | sed 's/^/   /'
    echo "   ----------------------------------------"
    
    # Count menu items
    if command -v jq &> /dev/null; then
        GLOBAL_COUNT=$(jq '.globalMenuItems | length' "$CONFIG_FILE" 2>/dev/null)
        APP_COUNT=$(jq '.appConfigurations | length' "$CONFIG_FILE" 2>/dev/null)
        echo ""
        echo "   Global menu items: ${GLOBAL_COUNT:-N/A}"
        echo "   App configurations: ${APP_COUNT:-N/A}"
    fi
else
    echo "   ✗ No configuration file found"
fi

echo ""
echo -e "${BLUE}2. App Preferences (UserDefaults):${NC}"
if [ -f "$PREF_FILE" ]; then
    echo -e "   ${GREEN}✓${NC} Preferences file exists: $PREF_FILE"
    echo "   Size: $(du -h "$PREF_FILE" | cut -f1)"
    echo ""
    echo "   Settings:"
    defaults read "$BUNDLE_ID" 2>/dev/null | head -20 | sed 's/^/   /'
else
    echo "   ✗ No preferences file"
    echo ""
    echo "   Checking in-memory defaults:"
    defaults read "$BUNDLE_ID" 2>/dev/null | head -10 | sed 's/^/   /' || echo "   ✗ No defaults found"
fi

echo ""
echo -e "${BLUE}3. Application Support Folder:${NC}"
APP_SUPPORT="$HOME/Library/Application Support/SmartWheel"
if [ -d "$APP_SUPPORT" ]; then
    echo -e "   ${GREEN}✓${NC} Folder exists: $APP_SUPPORT"
    echo "   Contents:"
    ls -lh "$APP_SUPPORT" | sed 's/^/   /'
else
    echo "   ✗ No Application Support folder"
fi

echo ""
echo -e "${BLUE}4. Cache Folder:${NC}"
CACHE_DIR="$HOME/Library/Caches/$BUNDLE_ID"
if [ -d "$CACHE_DIR" ]; then
    echo -e "   ${GREEN}✓${NC} Cache exists: $CACHE_DIR"
    echo "   Size: $(du -sh "$CACHE_DIR" | cut -f1)"
else
    echo "   ✗ No cache folder"
fi

echo ""
echo -e "${YELLOW}To clear all data, run: ./reset_app_data.sh${NC}"
echo ""
