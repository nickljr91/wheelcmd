#!/bin/bash
# Quick shortcuts for common wheelcmd operations

show_help() {
    echo "wheelcmd Quick Commands"
    echo "========================="
    echo ""
    echo "Usage: ./wheelcmd.sh [command]"
    echo ""
    echo "Commands:"
    echo "  check          Show current app data (non-destructive)"
    echo "  reset          Clean all app data (interactive)"
    echo "  config         Show menu configuration file location"
    echo "  defaults       Show app preferences"
    echo "  open-config    Open menu config in default editor"
    echo "  backup         Backup current configuration"
    echo "  restore        Restore from backup"
    echo ""
}

case "$1" in
    check)
        ./check_app_data.sh
        ;;
    reset)
        ./reset_app_data.sh
        ;;
    config)
        CONFIG_FILE="$HOME/Library/Application Support/SmartWheel/menu-config.json"
        if [ -f "$CONFIG_FILE" ]; then
            echo "Config file: $CONFIG_FILE"
            echo "Size: $(du -h "$CONFIG_FILE" | cut -f1)"
            echo ""
            echo "To view: cat \"$CONFIG_FILE\""
            echo "To edit: open \"$CONFIG_FILE\""
        else
            echo "No config file found at: $CONFIG_FILE"
        fi
        ;;
    defaults)
        defaults read com.thingdash.smartwheel 2>/dev/null || echo "No preferences found"
        ;;
    open-config)
        CONFIG_FILE="$HOME/Library/Application Support/SmartWheel/menu-config.json"
        if [ -f "$CONFIG_FILE" ]; then
            open "$CONFIG_FILE"
        else
            echo "Config file not found: $CONFIG_FILE"
        fi
        ;;
    backup)
        CONFIG_FILE="$HOME/Library/Application Support/SmartWheel/menu-config.json"
        if [ -f "$CONFIG_FILE" ]; then
            BACKUP_FILE="$HOME/Desktop/wheelcmd-backup-$(date +%Y%m%d-%H%M%S).json"
            cp "$CONFIG_FILE" "$BACKUP_FILE"
            echo "✓ Backup created: $BACKUP_FILE"
        else
            echo "✗ No config file to backup"
        fi
        ;;
    restore)
        echo "Select backup file to restore:"
        read -p "Path to backup: " BACKUP_PATH
        if [ -f "$BACKUP_PATH" ]; then
            CONFIG_FILE="$HOME/Library/Application Support/SmartWheel/menu-config.json"
            cp "$BACKUP_PATH" "$CONFIG_FILE"
            echo "✓ Configuration restored"
            echo "  Restart the app to apply changes"
        else
            echo "✗ Backup file not found"
        fi
        ;;
    help|--help|-h|"")
        show_help
        ;;
    *)
        echo "Unknown command: $1"
        echo ""
        show_help
        exit 1
        ;;
esac
