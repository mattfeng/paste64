# Paste64

A native macOS menu-bar utility that automatically converts clipboard images into
Base64 when you press Command–V in selected applications. Ghostty and Terminal
are selected initially. Configure the list in the app's settings window.

## Install

Requirements: macOS 13 or later (including macOS 15); Apple silicon or Intel;
Apple's command-line developer tools. No Homebrew, packages, or third-party
dependencies are required.

1. Extract the archive and open Terminal in the extracted Paste64 directory.
2. If the Apple developer tools are absent, run:

   ```bash
   xcode-select --install
   ```

   Complete Apple's installation dialog before continuing.

3. Build, locally sign, install into your user Applications folder, and launch:

   ```bash
   bash install.sh
   ```

   Alternatively, `bash build.sh` creates `build/Paste64.app`. Move that app
   to your preferred Applications folder before opening it. Running an app
   from one stable path helps macOS remember its permissions.

4. Click the clipboard icon in the menu bar if the settings window is closed.
   In Settings, choose **Grant access…**. Allow Paste64 in System Settings →
   Privacy & Security → Accessibility. Return to Paste64; it checks the
   permission automatically. If the status still says Keyboard access needed,
   also allow it under Input Monitoring, then quit and reopen Paste64.
5. The status should say **Active**. Copy a screenshot and press Command–V in
   Ghostty or Terminal.

This is a local build with an ad-hoc signature, not an Apple-notarized
distribution. If macOS asks for confirmation when opening your own build,
review the source and use the normal macOS approval flow. The app does not
require administrator privileges or disabling Gatekeeper.

## How it works

- **Image:** Paste64 uses the foreground application's bundle identifier
  to check the allowlist. It snapshots the original clipboard, encodes each
  image into a single unwrapped Base64 string, briefly writes plain text to the
  clipboard, and replays the paste shortcut to the same process.
- **Text:** A clipboard that contains no actual image representation is left
  unchanged. Finder-copied file paths are also left unchanged.
- **Other apps:** Their paste shortcuts pass through unchanged.
- **Clipboard:** Paste64 restores all materialized original representations
  after the configured delay, normally one second. It skips restoration if
  another process has claimed the clipboard. It also attempts to restore on
  pause, app switch, or normal quit.
- **Formats:** PNG is preferred where offered. Existing JPEG, GIF, WebP,
  and other recognizable image representations can be encoded directly;
  single-frame TIFF is converted to PNG when safely possible. Choose
  **Data URL** to include a `data:image/...;base64,` prefix. Where an image
  format has no identified media type, the prefix uses
  `application/octet-stream`. The raw Base64 option is selected initially.
- **Multiple images:** One preferred image representation per clipboard item
  is encoded with a newline between items. Terminals may show their own
  multiline-paste confirmation.
- **Mixed text and image:** An actual image representation takes precedence
  within the allowlist. Normal text pastes, even if they contain URLs to
  images, do not trigger conversion.

## Settings

Use the menu-bar clipboard icon to pause conversion, open Settings, or quit.
In Settings, add any installed app using the app picker, remove selected apps,
choose raw Base64 or data URL, and adjust the clipboard restore delay (0.5,
1, or 2 seconds). The allowlist and preferences are stored in UserDefaults and
persist across relaunches. To have Paste64 launch at login, optionally add it
under System Settings → General → Login Items.

## Privacy and scope

Paste64 does not use the network, store clipboard content on disk, record
keystrokes, or run external utilities. Clipboard data is inspected only for
Command–V in allowlisted apps, apart from temporary clipboard ownership checks
and restoration. macOS requires broad Accessibility rights for a suppressing
keyboard event tap and posting an artificial paste event.

The clipboard is shared system-wide. Clipboard managers may observe the
temporary converted content; process crashes or forced termination during the
restore interval may leave Base64 on the clipboard. Restoration is best-effort:
macOS does not provide an atomic clipboard compare-and-swap operation.
If a format cannot be snapshotted or exceeds a 64 MB snapshot limit, or if
encoded output would exceed a 32 MB limit, the utility attempts the original
paste instead. If clipboard ownership or foreground application changes during
encoding, it cancels the pending paste rather than sending stale data.
Rapid repeated shortcuts during an in-flight conversion may be coalesced.

The utility intercepts the standard **Command–V** keyboard shortcut. It does
not intercept Edit → Paste menu clicks, custom paste shortcuts, dragging
files, or application-specific image-paste modes. Secure Keyboard Entry
and other keyboard security mechanisms can prevent interception. If an app
reads pasted clipboard data unusually slowly, choose a longer restoration
delay. A terminal may impose its own paste size or safety limits. This tool
inserts text; the receiving program must interpret Base64 itself if it needs
to reconstruct an image.

## Oh My Pi extension

`.omp/extensions/paste64.ts` automatically turns PNG, JPEG, GIF, and WebP
Base64 data URLs into image attachments when you submit a prompt. Surrounding
text and existing image attachments are preserved; multiple data URLs become
multiple images. Select **Data URL** in Paste64's settings, not raw Base64.

Oh My Pi discovers the extension when started in this project. To use it in
other projects, install it globally and restart Oh My Pi:

```bash
mkdir -p ~/.omp/agent/extensions
cp .omp/extensions/paste64.ts ~/.omp/agent/extensions/paste64.ts
```

Alternatively, load it for one session with
`omp --extension /path/to/Paste64/.omp/extensions/paste64.ts`.

## Build and test

```bash
bash test.sh
bash build.sh
```

The automated codec checks do not modify the clipboard. They verify raw
and data-URL encodings, preferred representation, multi-image encoding,
file-URL detection, text-only rejection, and output size limit.

For manual end-to-end testing on a Mac:

1. In TextEdit, copy the text `hello`. Paste it into Ghostty and Terminal.
   It should remain unchanged. Avoid pressing Return during this test.
2. Capture a small screenshot to the clipboard with
   Control–Shift–Command–4. Press Command–V in one enabled terminal.
   The result should be a long uninterrupted Base64 string. Clear the command
   line rather than executing it.
3. After the restoration delay, paste into Preview or Notes (or use Preview's
   New from Clipboard command). The original image should remain available.
4. In Settings, switch to **Data URL** and repeat. A PNG image should start
   with `data:image/png;base64,`.
5. Remove Terminal from the allowlist and repeat in Terminal; conversion
   should no longer occur. Re-add Terminal, then pause globally and repeat.
6. Copy a new text value during the restore window (try the two-second
   delay). The newer clipboard content should not be overwritten.
7. Switch to another app while a large image is encoding. No synthetic
   paste should be sent to the new app.

## Project files

- `Sources/Paste64App.swift`: application lifecycle and menu bar.
- `Sources/PreferencesView.swift`: native SwiftUI settings.
- `Sources/Settings.swift`: target selection and persistent preferences.
- `Sources/PasteEngine.swift`: application matching, paste interception,
  permissions, clipboard transaction, and restoration.
- `Sources/ClipboardCodec.swift`: image selection and Base64 conversion.
- `Tests/CodecTests.swift`: deterministic checks for the encoder.
- `Info.plist`: native app bundle metadata.
- `build.sh`, `install.sh`, `test.sh`: build and installation commands.

## Implementation references

- Apple Core Graphics event taps:
  https://developer.apple.com/documentation/coregraphics/cgevent/tapcreate(tap:place:options:eventsofinterest:callback:userinfo:)
- Apple AppKit clipboard API:
  https://developer.apple.com/documentation/appkit/nspasteboard
- Apple Image I/O:
  https://developer.apple.com/documentation/imageio

Validation note: this project was authored in a Linux environment. The shell
scripts and bundle metadata were checked there; the macOS compiler, app launch,
and clipboard interaction require validation on an actual Mac.
