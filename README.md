<p align="center">
  <img src="App/Assets.xcassets/AppIcon.appiconset/icon_128x128@2x.png" width="128" alt="Meet Float icon">
</p>

<h1 align="center">Meet Float</h1>

<p align="center">
  <b>An always-on-top floating window for Google Meet in Safari.</b><br>
  The picture-in-picture window Chrome has, for Safari, with working mic, camera, hand and leave buttons.
</p>

<p align="center">
  <a href="https://github.com/chdominguez/meet-float/releases/latest"><img alt="Download" src="https://img.shields.io/github/v/release/chdominguez/meet-float?label=download&color=1e8e3e"></a>
  <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-black">
  <img alt="Safari 17+" src="https://img.shields.io/badge/Safari-17%2B-blue">
  <a href="LICENSE"><img alt="MIT" src="https://img.shields.io/github/license/chdominguez/meet-float"></a>
</p>

<p align="center"><img src="docs/floating-window.png" width="560" alt="Meet Float floating window with a 2x2 call grid and controls"></p>

In Chrome, Google Meet can open a floating window when you switch tabs, so you can see the call while you work in other apps. Safari doesn't support the [Document Picture-in-Picture API](https://developer.mozilla.org/docs/Web/API/Document_Picture-in-Picture_API) that feature is built on, so Meet doesn't offer it there. **Meet Float adds it to Safari.**

- **Always on top.** The window floats above every app and Space, including full-screen apps, and clicking it doesn't take focus from the app you're working in.
- **Live video.** Shows up to 4 participants with their names.
- **Real controls.** Mic, camera, raise hand, captions, hide self, back to the tab, leave.
- **Automatic.** It appears when you leave the Meet tab or switch apps during a call, and hides when you come back. You can also toggle it with **⌥⌘P** in Safari or from the menu-bar icon.
- **Private.** Video goes straight from Safari to the app on your Mac over loopback (`127.0.0.1`). No servers, no analytics, nothing leaves your computer.
- Free and open source (MIT). Works with Meet in English and Spanish.

## Install

### Homebrew
```sh
brew install --cask chdominguez/tap/meet-float
```

### Download
Get **[MeetFloat.dmg from the latest release](https://github.com/chdominguez/meet-float/releases/latest)**, open it, and drag **Meet Float** to **Applications**.

### First launch (the app isn't notarized)
Meet Float is free and isn't signed with a paid Apple Developer ID, so macOS will warn you the first time you open it. Either:
- Open **System Settings → Privacy & Security**, scroll down, click **Open Anyway** next to Meet Float, and confirm; **or**
- run this once in Terminal:
  ```sh
  xattr -dr com.apple.quarantine "/Applications/Meet Float.app"
  ```

### Turn it on in Safari
A setup window walks you through these steps when the app first opens. You can reopen it from the menu-bar icon → **Setup…**.

<p align="center"><img src="docs/setup-window.png" width="420" alt="Meet Float setup window"></p>

1. Safari → Settings → **Advanced** → turn on **Show features for web developers**.
2. Safari → Settings → **Developer** → turn on **Allow unsigned extensions**. It asks for your password. Safari turns this off every time it quits, so you'll need to turn it on again after restarting Safari.
3. Safari → Settings → **Extensions** → tick **Meet Float**, then allow it on `meet.google.com`.
4. Join a call and switch to another tab or app.

Turn on **Open at login** in the setup window so the app is always ready. It has to be running for the floating window to work.

## How it works
Every Safari extension ships inside a native Mac app, and that app can open a window that floats above everything. Meet Float connects the two:

```
Meet tab (content.js) ──port──► background.js ──ws://127.0.0.1:47823──► Meet Float.app
   video:     WebRTC over loopback (each participant's track) → floating NSPanel (WKWebView UI)
   fallback:  JPEG composite frames over the WebSocket
   controls:  panel buttons → content.js presses Meet's own buttons
```

The app's WebSocket listens only on `127.0.0.1`. It accepts a handshake only when its `Origin` is a `safari-web-extension://` origin, so ordinary web pages can't connect to it, drive your call, or receive its video.

## Build from source
```sh
brew install xcodegen
./scripts/build-dmg.sh        # → dist/MeetFloat-<version>.dmg (universal: Apple silicon + Intel)
./scripts/reinstall.sh        # dev: build + install to /Applications
```
- `build-dmg.sh` signs ad-hoc by default. If a **Developer ID Application** certificate is in your keychain (or `DEVELOPER_ID` is set), it signs with that instead. If `NOTARY_PROFILE` names an `xcrun notarytool store-credentials` profile, it also notarizes and staples the DMG. That build installs with no warnings and Safari loads it without "Allow unsigned extensions".
- Pushing a `v*` tag runs `.github/workflows/build.yml`, which builds the DMG and attaches it to the GitHub release.

| Path | What |
|---|---|
| `App/BridgeServer.swift` | Loopback WebSocket server (Network.framework) with the Origin check |
| `App/FloatingPanel.swift`, `PanelController.swift` | Non-activating floating `NSPanel` + `WKWebView` bridge |
| `App/AppDelegate.swift`, `SetupWindow.swift` | Menu-bar item, auto show/hide, onboarding, open at login |
| `App/Panel/` | Panel UI (HTML/CSS/JS): WebRTC receiver, grid, controls |
| `Extension/Resources/content.js` | Reads call state, sends video (WebRTC/JPEG), runs commands |
| `Extension/Resources/selectors.js` | **Every Google Meet DOM dependency.** Fix this file when Meet changes its UI |
| `Extension/Resources/background.js` | Routes messages between Meet tabs and the app |
| `scripts/fake_extension.swift` | Tests the app and panel without Safari (demo meeting): `swift scripts/fake_extension.swift 15` |

### Debugging
- Hover over the floating window: a badge shows the video path (WebRTC/JPEG) and lists any Meet controls that weren't found.
- Optional diagnostics log, off by default because it records participant names:
  ```sh
  defaults write ~/Library/Containers/com.chdominguez.MeetFloat/Data/Library/Preferences/com.chdominguez.MeetFloat debugLog -bool true
  tail -f ~/Library/Containers/com.chdominguez.MeetFloat/Data/tmp/meetfloat.log
  ```

## Known limitations
- Meet's captions control is now a "Captions & translation" menu, so the CC button may be disabled.
- Participants with their camera off aren't shown.
- No chat yet.
- Audio stays in the Meet tab. Safari keeps playing background-tab audio, so this doesn't matter in practice.
- If the window stays empty after you update or restart the app, reload the Meet tab.
- The free build needs Safari's "Allow unsigned extensions" (see above). A notarized build would remove that step.

Contributions are welcome, especially selector fixes for other Meet languages in `selectors.js` (English) and `selectors.es.js` (Spanish).

## Disclaimer
Not affiliated with or endorsed by Google. "Google Meet" is a trademark of Google LLC.

## License
[MIT](LICENSE) © Christian Domínguez
