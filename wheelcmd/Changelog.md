# What's new in wheelcmd

This file is shown inside the app (menu bar → "What's New…", and automatically
after an update). Write for users: what changed and why it matters, no internals,
no file names, no credentials or infrastructure details.

Format: `## <version> — <YYYY-MM-DD>` per release (newest first), optional
`### Section` headings, `- bullet` items. A `## Unreleased` section collects
notes for the next version and is never shown in the app.

## Unreleased

## 2.21 — 2026-12-28

### General
- wheelcmd is now free. Every feature is unlocked for everyone: unlimited items and
  sub-items, per-app wheels, import/export and dynamic script arguments.
- No license key, trial or account. The License tab is gone and wheelcmd no longer
  checks in with a license server. If you already had a license, there is nothing
  you need to do.
- wheelcmd is now open source. The code is at
  [github.com/nickljr91/wheelcmd](https://github.com/nickljr91/wheelcmd).

## 2.20 — 2026-10-21

### Ask AI
- Save answers to Apple Notes. Ask the AI to "save this to my notes" and it writes
  the note for you, or click the new note button on any answer. Pick the folder in
  Settings → Ask AI → Save to Notes. The first time, macOS asks you to allow
  wheelcmd to control Notes.

## 2.19 — 2026-10-21

### General
- New "What's New" window: after you update, wheelcmd shows you what changed in
  the versions you skipped. Reopen it any time from the menu bar → "What's New…".

### Capture
- wheelcmd now focuses on shortcuts and Ask AI, so the built-in screenshot and
  screen-recording tools are switched off. The wheel's Screenshot and Record
  buttons stay and hand off to the capture app you choose.
- Settings → Capture lets you pick that app: macOS Screenshot (the default),
  CleanShot X, Shottr, Snagit, Xnapper or any other app. Each one comes with its
  shortcuts pre-filled, and you can change them if your app uses different keys.
- CleanShot X and Shottr are triggered through their own commands rather than
  keystrokes, so they keep working however their shortcuts are set.
- The wheel shows the icon of the capture app you picked.

## 2.18 — 2026-10-21

### Ask AI
- Close the Ask AI bar and answer card from anywhere: press Esc, click the ✕, or
  click outside of them.
- Edit an existing automation in place: "Edit in Ask AI" from Settings →
  Automations opens it in a conversation, and your changes update that
  automation instead of creating a copy.

## 2.17 — 2026-10-21

### Ask AI
- The Ask AI bar is now purely for asking. File and app search was removed —
  Spotlight already does that well, and wheelcmd focuses on shortcuts and AI.
- More ways to ask: a sparkles button on the wheel, just start typing while the
  wheel is open, "Ask wheelcmd" from Spotlight, Shortcuts or Siri, and a
  `wheelcmd://ask` link for launchers like Raycast and Alfred.

### Automations (new)
- Describe a recurring task in plain language ("delete files in Downloads older
  than a week, every day at 9") and get back a complete, scheduled automation
  you can review, dry-run, save and enable. Nothing runs until you say so.
- Manage them in Settings → Automations: enable or disable, run now, see the
  run log, or revise in Ask AI.
- Run any automation from the wheel (new "Run Automation" action) or the menu bar.

## 2.16 — 2026-09-28

### Capture
- Use your preferred capture app. Settings → Capture can hand the wheel's
  Screenshot and Record buttons to macOS, CleanShot X or any other app via its
  hotkeys, and the wheel shows that app's icon. The built-in capture remains the
  default.

## 2.15 — 2026-09-05

- Fixed: adding a note to a sub-item no longer shifts its row in Menu & Shortcuts.

## 2.14 — 2026-09-05

- Fixed: the hidden menu-bar items list could show up empty.

## 2.13 — 2026-09-05

### Menu Bar
- Clicking the chevron while the menu bar is collapsed now drops down a list of
  the hidden items so you can open one directly — handy on notched MacBooks
  where expanding would push items behind the camera. Switch back to
  expand-on-click in Settings → Menu Bar.

## 2.12 — 2026-09-05

### Menu Bar (new)
- Tidy your menu bar: tuck third-party menu-bar items away behind a chevron and
  keep up to 5 favourites visible. Optional auto-collapse after a delay.
  Off by default; turn it on in Settings → Menu Bar.

## 2.11 — 2026-09-05

### Menu & Shortcuts
- Notes on items: add a short "what is this for?" reminder to any item or
  sub-item. It shows under the label in Menu & Shortcuts, with the full text on
  hover.

## 2.10 — 2026-08-14

### Screenshots
- Every capture is copied to the clipboard automatically, confirmed by a brief
  "Copied to clipboard" badge on the preview.

### Palette
- Search results appear instantly on every keystroke, with your apps and recent
  picks ranked first.

## 2.9 — 2026-07-13

- Palette file search: restored the original live search behaviour.

## 2.8 — 2026-07-13

- Palette file search: results now update on every keystroke.

## 2.7 — 2026-07-13

- Palette file search feels more responsive.

## 2.6 — 2026-07-13

- Fixed: palette file search now matches partial and lowercase file names.

## 2.5 — 2026-07-09

### Licensing
- Fixed: licenses no longer flip to "needs online validation" a week after
  activation. Validation now refreshes automatically in the background, and
  Settings → License has a "Validate now" button.

## 2.4 — 2026-07-09

### Palette
- Choose what the palette opens in by default (AI or file search), with a
  leading space switching to the other.
- File search ranks exact matches and apps first, so system apps aren't buried
  under recent files.
- Directions card: an "Open in Maps" hint when no route line can be drawn
  (for example transit).

## 2.3 — 2026-07-06

- AI answers prefer macOS-native scripts (zsh or AppleScript) by default.

## 2.2 — 2026-07-06

### Command palette (new)
- A Spotlight-style bar on a hotkey (default ⌥Space). Ask Claude or OpenAI with
  your own API key: streamed answers, follow-up questions, formatted replies,
  and one-click saving of code blocks as scripts.
- Optional web search for up-to-date answers.
- Type "directions to …" for an Apple Maps card with drive, walk or transit
  routes.
- Past conversations are saved and browsable in Settings.

## 2.1 — 2026-07-06

- The "Press Esc for another capture option" hint moved to the bottom-centre of
  the screen so it stays out of the way.

## 2.0 — 2026-07-06

### Screenshots
- The capture chooser no longer pre-highlights an option, and a hint during
  capture explains that Esc offers the other modes.

## 1.9 — 2026-07-06

### Screenshots
- The wheel's Screenshot button now jumps straight into your default capture
  mode. Press Esc to pick a different one.

## 1.8 — 2026-07-05

- The screenshot mode chooser pre-selects your saved default mode.

## 1.7 — 2026-07-04

- The Settings window opens centred on the active screen.

## 1.6 — 2026-07-03

### Recording
- Noticeably sharper recordings at native resolution.
- A subtler frame around the recorded region.

## 1.5 — 2026-07-03

### Recording
- Free-size region: drag inside the region to move it, and drag the corners or
  edges to resize.

## 1.4 — 2026-07-03

### Recording
- Simplified recording modes with the control bar centred on the region.
- Fixed a crash when opening the video editor.

## 1.3 — 2026-07-02

- Fixed: the wheel and capture overlays opened on the wrong desktop (Space)
  and could yank you back to it.

## 1.2 — 2026-07-02

- Fixed: the Screen Recording permission prompt could loop after you granted
  access. A "Relaunch wheelcmd" button now applies the permission.
- The Accessibility prompt no longer appears on every launch. If it's missing,
  the menu bar shows an "Enable Accessibility…" entry instead.

## 1.1 — 2026-07-02

- Automatic updates: wheelcmd checks for new versions and offers to install
  them. "Check for Updates…" lives in the menu bar.

## 1.0 — 2026-07-01

- First release: a radial menu on a hotkey for shortcuts, scripts, apps,
  folders and links.
- Screenshots with a mode chooser, instant preview, markup editor, scrolling
  capture and a history of recent captures.
- Screen recording with microphone, system audio, a webcam bubble, a trim and
  speed editor, and recent-recordings history.
- Licensing with a free trial.
