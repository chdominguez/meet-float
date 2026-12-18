# Meet Float

An **always-on-top floating window for Google Meet in Safari**, with clickable call controls. It gives Safari the floating window Chrome has.

Chrome builds Meet's floating window on the [Document Picture-in-Picture API](https://developer.mozilla.org/docs/Web/API/Document_Picture-in-Picture_API). Safari doesn't support that API, and a web extension can't create a window that stays on top of other apps. Every Safari extension ships inside a native macOS app, though, so Meet Float uses that app to open the floating window and connects it to the Meet tab.

```
Meet tab (content.js) ──port──► background.js ──ws://127.0.0.1:47823──► MeetFloat.app
   video:     WebRTC over loopback (each participant's track) → floating NSPanel (WKWebView UI)
   fallback:  JPEG composite frames over the WebSocket
   controls:  panel buttons → content.js presses Meet's own buttons
```

## Features
- A floating window that stays above all apps and Spaces, including full-screen apps, and doesn't take focus from the app you're working in.
- Live participant video in a grid of up to 4 tiles, with names, sent by WebRTC over loopback with no server. If WebRTC can't connect, it falls back to JPEG frames.
- Controls: mic, camera, raise/lower hand, captions, show/hide your own video, back to the Meet tab, leave.
- Opens automatically when you're in a call and leave the Meet tab or Safari, and hides when you come back.
- Toggle it with **⌥⌘P** (in Safari), the toolbar button, or the menu-bar icon.
- Works with Meet in English and Spanish.

## Requirements
- macOS 14+ and Safari 17+ (tested on macOS 27 / Safari 27).
- Xcode, plus [XcodeGen](https://github.com/yonaskolb/XcodeGen) if you want to regenerate the project from `project.yml`.

## Build & run
```sh
xcodegen generate            # optional: regenerates MeetFloat.xcodeproj
xcodebuild -project MeetFloat.xcodeproj -scheme MeetFloat -derivedDataPath build build
open build/Build/Products/Debug/MeetFloat.app   # menu-bar app
```
Then in Safari:
1. Settings → Advanced → **Show features for web developers**.
2. Settings → Developer → **Allow unsigned extensions**. This asks for your password, and Safari turns it off again each time it relaunches.
3. Settings → Extensions → enable **Meet Float**, and allow it on `meet.google.com`.
4. Join a Meet call and switch to another tab or app.

The build is ad-hoc signed ("Sign to Run Locally"). To distribute it, set your own Team ID and bundle IDs (`com.local.*` in `project.yml`), then sign and notarize.

## Security
The app's WebSocket listens only on `127.0.0.1`. It accepts a handshake only when its `Origin` is a `safari-web-extension://` origin, so ordinary web pages can't connect to it, drive your call, or receive its video.

## Project layout
| Path | What |
|---|---|
| `App/BridgeServer.swift` | Loopback WebSocket server (Network.framework) with the Origin check |
| `App/FloatingPanel.swift`, `PanelController.swift` | Non-activating floating `NSPanel` + `WKWebView` bridge |
| `App/AppDelegate.swift` | Menu-bar item, auto show/hide logic |
| `App/Panel/` | Panel UI (HTML/CSS/JS): WebRTC receiver, grid, controls |
| `Extension/Resources/content.js` | Reads call state, sends video (WebRTC/JPEG), runs commands |
| `Extension/Resources/selectors.js` | **Every Google Meet DOM dependency.** Fix this file when Meet changes its UI |
| `Extension/Resources/background.js` | Routes messages between Meet tabs and the app |
| `scripts/fake_extension.swift` | Tests the app/panel without Safari: `swift scripts/fake_extension.swift 15` |

## Debugging
- Hover over the floating window: a badge shows the video path (WebRTC/JPEG) and lists any Meet controls that weren't found.
- Optional diagnostics log, off by default because it records participant names:
  ```sh
  defaults write ~/Library/Containers/com.local.MeetFloat/Data/Library/Preferences/com.local.MeetFloat debugLog -bool true
  tail -f ~/Library/Containers/com.local.MeetFloat/Data/tmp/meetfloat.log
  ```
- Safari Web Inspector works for the extension pages. The panel's WKWebView is inspectable too (Develop → your Mac → Meet Float).

## Known limitations
- Meet's captions control is now a "Captions & translation" menu, so the CC button may be disabled.
- Participants with their camera off aren't shown.
- No chat yet.
- Audio stays in the Meet tab. Safari keeps playing background-tab audio, so this doesn't matter in practice.
- After you rebuild or relaunch the app, reload the Meet tab if the window stays empty.

## Disclaimer
Not affiliated with or endorsed by Google. "Google Meet" is a trademark of Google LLC.

## License
[MIT](LICENSE)
