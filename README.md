# wheelcmd - Customizable Menu Configuration

wheelcmd is a macOS menu bar app with a radial menu and customizable shortcuts.
It is free and open source.

## Download

Get the latest signed and notarized build from the
[Releases page](https://github.com/nickljr91/wheelcmd/releases/latest). Requires
macOS 14 (Sonoma) or later. Open the DMG and drag **wheelcmd** to Applications.

> Builds up to 2.20 still show the old trial and license screen. The source here has
> already removed it, and the next release (2.21) will too.

## Features

- **Radial Menu**: Press Shift+Z (customizable) anywhere to show a circular menu
- **Double Press Activation**: Optional feature to open the wheel by double pressing any configurable key
- **Customizable Menus**: Configure menu items, icons, shortcuts, and notes
- **Drag-and-Drop Sorting**: Easily reorder menu items by dragging and dropping rows in configuration tables
- **Shortcut Execution**: Menu items automatically trigger configured shortcuts when selected
- **App Context Detection**: Automatically detects the currently focused app
- **Per-App Configuration**: Configure different menus for different apps
- **Configuration Approaches**:
  1. **Table Editor**: Simple list-based configuration with drag-and-drop
  2. **Visual Builder**: Advanced tree-based visual editor
  3. **Per-App Config**: App-specific menu configuration
- **Import/Export**: Backup and share configurations as JSON
- **Live Reload**: Changes apply immediately without restart
- **Shortcut Validation**: Prevents duplicate shortcuts
- **Migration Support**: Automatically migrates legacy configurations to the new format
- **Hotkey Customization**: Customize the keyboard shortcut for opening the wheel (default: Shift+Z)
- **Toast Notifications**: Visual confirmation when saving configuration changes
- **Enhanced Visual Feedback**: Wheel slice highlighting on hover for better interactivity
- **Item Notes**: An optional "what is this for?" note on every item and sub-item, shown as a subtitle in the Menu & Shortcuts table (hover for the full text) so you remember why you created a shortcut

## Getting Started

### Accessing Configuration

1. Click the wheelcmd icon in the menu bar (⊕)
2. Select **"Menu & Shortcuts..."** or press Cmd+,
3. Choose between Configuration, Visual Builder, Preferences, or About tabs

### Default Shortcut

- **Shift + Z**: Show radial menu (works globally, customizable in Preferences)
- **Double Press**: Optionally enable double press activation of any key (e.g., double press Space) to open the wheel

## Configuration Approaches

### Approach 1: Table Editor

Perfect for users who want a straightforward interface with drag-and-drop sorting:

```
┌─────────────────────────────────────────────────┐
│ Item       | Icon  | Type    | Shortcut | Edit  │
├─────────────────────────────────────────────────┤
│ Yes        | ✓     | Command |          | ✎ 🗑  │
│ Going In   | →     | Menu    |          | ✎ 🗑  │
│   └─ Walk  | 🚶    | Command |          | ✎ 🗑  │
│   └─ Run   | 🏃    | Command |          | ✎ 🗑  │
│ No         | ✗     | Command |          | ✎ 🗑  │
└─────────────────────────────────────────────────┘
[Add Item] [Remove] [↑] [↓] [Save Changes]
```

**Features:**
- Drag and drop rows to reorder menu items
- Arrow buttons (↑ ↓) for keyboard-based reordering
- Edit and delete actions for each item
- Optional per-item **Notes** (Edit → Notes) shown under the label as a subtitle; hover the note for the full text

### Approach 2: Visual Builder

Perfect for users who want a visual, hierarchical interface:

```
┌─────────────────┬──────────────────────────┐
│ Menu Tree       │ Item Editor              │
├─────────────────┼──────────────────────────┤
│ ▸ Yes           │ Selected: "Yes"          │
│ ▾ Going In      │ Label:   [Yes        ]   │
│   • Walk        │ Icon:    [checkmark  ]   │
│   • Run         │ Shortcut: [          ]   │
│ ▸ No            │ [Preview: ✓]            │
│                 │ [Save Changes]           │
└─────────────────┴──────────────────────────┘
```

### Approach 3: Per-App Configuration

Configure different menus for specific apps:

```
┌─────────────────────────────────────────────────────────────┐
│ Apps                          │ Configuration                │
├───────────────────────────────┼──────────────────────────────┤
│ ○ Global (All Apps)      [8]  │ Safari                       │
│                               │ com.apple.Safari             │
│ App-Specific                  │                              │
│ ● Safari                 [3]  │ Custom Menu Items:           │
│   Xcode                  [6]  │                              │
│   Terminal               [4]  │ ┌──────────────────────────┐ │
│                               │ │ Back  ← ⌘[              │ │
│ Current Active App:           │ │ Reload ↻ ⌘R              │ │
│ 🅐 Safari                     │ │ Share  ↗ ⌘⇧S             │ │
│                               │ └──────────────────────────┘ │
└───────────────────────────────┴──────────────────────────────┘
```

**Features:**
- **Custom menus**: Each app gets its own fully independent menu configuration
- **Auto-detection**: Menu automatically switches based on active app

## Configuration File

Location: `~/Library/Application Support/SmartWheel/menu-config.json`

### Configuration Format (v2)

The new configuration format supports both global and per-app menus:

```json
{
  "version": 2,
  "lastModified": "2024-01-01T00:00:00Z",
  "globalMenuItems": [
    {
      "id": "uuid-here",
      "label": "Copy",
      "icon": "doc.on.doc",
      "actionType": { "custom": "copy_action" },
      "shortcut": { "key": "C", "modifiers": ["command"] },
      "order": 0
    }
  ],
  "appConfigurations": [
    {
      "bundleIdentifier": "com.apple.Safari",
      "appName": "Safari",
      "menuItems": []
    }
  ]
}
```

### Migration from Legacy Format

If you have an existing configuration in the legacy format (array of menu items), wheelcmd will automatically migrate it to the new format, preserving all your global menu items.

### Default Shortcuts (New Installation)

When you install wheelcmd for the first time, it comes with these popular shortcuts:

- **Copy** (⌘C): Copy selected text or items
- **Paste** (⌘V): Paste from clipboard
- **Edit** submenu:
  - Cut (⌘X): Cut selected content
  - Select All (⌘A): Select all content
  - Undo (⌘Z): Undo last action
- **Save** (⌘S): Save current document
- **Find** (⌘F): Open find dialog
- **Window** submenu:
  - New Tab (⌘T): Open new tab
  - Close Tab (⌘W): Close current tab
  - Refresh (⌘R): Refresh/reload
- **Print** (⌘P): Print current document
- **Navigation** submenu:
  - Back (⌘←): Go back
  - Forward (⌘→): Go forward

Example configuration:
```json
[
  {
    "id": "uuid-here",
    "label": "Copy",
    "icon": "doc.on.doc",
    "actionType": { "custom": "copy_action" },
    "shortcut": {
      "key": "C",
      "modifiers": ["command"]
    },
    "order": 0
  }
]
```

## Requirements

- macOS 14.0 or later
- Accessibility permissions (for global shortcuts)
- Screen Recording permissions (for screenshot functionality)

## Building

Open `wheelcmd.xcodeproj` in Xcode and build the project. To run it on your own Mac,
choose your own team under Signing & Capabilities. Release steps are in
[DISTRIBUTION.md](DISTRIBUTION.md) and [SPARKLE.md](SPARKLE.md).

## Project Structure

```
wheelcmd/
├── wheelcmdApp.swift              # Main app entry point with AppDelegate
├── ContentView.swift                 # Radial menu UI
├── Info.plist                        # App configuration
├── Assets.xcassets/                  # App icons and assets
│   ├── MenuBarIcon.imageset/
│   └── AppIcon.appiconset/
├── Models/                           # Business logic and data models
│   ├── MenuConfiguration.swift       # Configuration manager and models
│   ├── AppMenuConfiguration.swift    # Per-app menu configuration
│   ├── AppSettings.swift             # App-wide settings
│   ├── ActionExecutor.swift          # Menu action execution
│   ├── AppContextDetector.swift      # Active app detection
│   ├── ToastNotification.swift       # Toast notification manager
│   ├── VariableResolver.swift        # Dynamic variable resolution
│   └── ExecutionLogManager.swift     # Action execution logging
└── Views/                            # SwiftUI views
    ├── MenuTableEditorView.swift     # Global menu configuration
    ├── MenuVisualBuilderView.swift   # Visual tree-based editor
    ├── AppConfigurationView.swift    # Per-app menu configuration
    ├── MenuItemRowView.swift         # Reusable menu item row
    ├── RadialMenuPreview.swift       # Menu preview component
    ├── PreferencesView.swift         # App preferences
    ├── SettingsView.swift            # Main settings window
    ├── InputPromptView.swift         # User input dialogs
    ├── ExecutionLogView.swift        # Action execution logs
    └── Components/                   # Reusable UI components

wheelcmdUITests/                   # UI testing suite
├── wheelcmdUITests.swift          # Main test suite
├── TestFixtures.swift               # Type-safe test config builders
├── ExampleTestCases.swift           # Test templates
└── CloseButtonTests.swift           # UI component tests

wheelcmdTests/                     # Unit testing suite
└── MoveItemTests.swift             # Tests for moving items between menus
```

### Key Components

**Configuration System**:
- **ConfigurationManager**: JSON-based menu configuration with v2 format migration
- **MenuItemConfig**: Codable menu item models with hierarchy support
- **AppMenuConfiguration**: Per-app menu configuration and resolution
- **TestMode.swift**: Global `isTestMode` flag to prevent disk writes during unit testing

**UI System**:
- **RadialMenuOverlayView**: Main radial wheel menu rendering
- **MenuTableEditorView**: Table-based configuration editor with drag-and-drop

## Testing

### Unit Tests (wheelcmdTests)

Unit tests for business logic:

```bash
# Run all unit tests
xcodebuild test -scheme wheelcmd -destination 'platform=macOS' -only-testing wheelcmdTests
```

**Test Mode**: Unit tests use a global `isTestMode` variable to prevent disk writes. When `isTestMode = true`, all `saveConfiguration()` methods skip writing to disk, protecting your configuration during testing.

### UI Tests (wheelcmdUITests)

UI tests use environment variable injection for isolated testing. See `TestFixtures.swift` and `ExampleTestCases.swift`.

## License

[MIT](LICENSE)

## Contributing

Issues and pull requests are welcome. Please run the unit tests before opening a pull
request.

## Screenshots

### Radial Menu
The radial menu appears at your cursor when you press Shift+Z.

### Table Editor
Simple table-based configuration interface for quick edits.

### Visual Builder
Advanced tree-based interface with live preview and detailed editing.

## Double Press Activation

wheelcmd supports an optional double press activation feature that allows you to open the wheel by quickly pressing a key twice:

### How to Enable

1. Open **Preferences** tab in Settings (Cmd+,)
2. Enable **"Enable double press to open wheel"** toggle
3. Configure your preferred key (default: space)
4. Adjust the time threshold if needed (default: 300ms)

### Configuration Options

- **Double Press Key**: Choose any key (e.g., space, a, b, c)
- **Time Threshold**: Adjust how quickly you need to press the key twice (100ms - 1000ms)
- The double press feature works without requiring modifier keys

### Use Cases

- **Keyboard-Centric Workflows**: Quick access without using modifier keys
- **Accessibility**: Easier activation for users who prefer simple key presses
- **Flexibility**: Use both traditional hotkey (Shift+Z) and double press simultaneously

## Permissions

wheelcmd requires the following permissions:

### Accessibility Permissions (Required)
For global keyboard shortcuts:
1. Open **System Settings** > **Privacy & Security** > **Accessibility**
2. Enable wheelcmd in the list
3. Restart the app if needed

### Screen Recording Permissions (Optional)
For screenshot capture functionality:
1. Open **System Settings** > **Privacy & Security** > **Screen Recording**
2. Enable wheelcmd in the list when prompted
3. The app will request this permission the first time you use the screenshot feature

## Troubleshooting

**Menu doesn't appear**: 
- Check Accessibility permissions
- Verify the shortcut isn't conflicting with another app

**Screenshot shortcut doesn't work**:
- Check Screen Recording permissions in System Settings > Privacy & Security
- Restart the app after granting permissions
- Verify the save folder exists and is writable

**Settings won't open**:
- Try clicking the menu bar icon and selecting "Menu & Shortcuts..."
- Use Cmd+, when the menu bar is active

**Changes don't apply**:
- Click "Save Changes" in the settings
- The menu reloads configuration each time it's shown

## Support

For issues and feature requests, please open an issue on GitHub.
