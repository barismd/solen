# Updating the engine

A new version of Chromium should lose nothing and add nothing by accident. These steps are in the order in which mistakes are cheapest to find.

## 1. Prepare

1. Choose a tag of the stable channel, for example from `https://chromiumdash.appspot.com/releases?platform=iOS`, and write it into `engine/VERSION`.
2. Get the sources of the old and the new tag (`engine/gclient.py`, `source tools/env.sh` first).
3. Apply the patches to the new sources: `python3 engine/patches.py apply path/to/src`. It stops at the first one that does not fit.

## 2. Move the patches

Go through them in order. For each one that does not fit, read its section in [CHANGES.md](CHANGES.md) first:

- Is its **why** still true? If upstream solved it, delete the patch and its section.
- Otherwise move it by its sense, not by its lines. Look at what upstream changed in that place and why.
- Changes belong into the patch they are about, not into a new one at the end, unless they are something new.

A patch that applies can still be wrong. So for **every** file in [FILES.md](FILES.md) look at the difference between the two tags, also where the patch fits.

### Answers that only Chrome gives
Chromium asks its product many questions through classes whose methods have a harmless answer by default. The compiler does not report new ones. Compare the lists of methods between the two tags, and what Chrome answers with what Solen answers:

| Class | Chrome's answer | Solen's answer |
| --- | --- | --- |
| `content::ContentBrowserClient` | `chrome/browser/chrome_content_browser_client.cc` and its `extensions` part | `content/shell/browser/shell_content_browser_client.cc` |
| `content::ContentRendererClient` | `chrome/renderer/chrome_content_renderer_client.cc` | `content/shell/renderer/shell_content_renderer_client.cc` |
| `content::WebContentsDelegate` | `chrome/browser/ui/browser.cc` | `content/shell/browser/shell.cc` |
| `content::BrowserContext` | `chrome/browser/profiles/profile_impl.cc` | `content/shell/browser/shell_browser_context.cc` |
| `extensions::ExtensionsBrowserClient` | `chrome/browser/extensions/chrome_extensions_browser_client.cc` | `solen/extensions/solen_extensions_browser_client.cc` |
| `extensions::ExtensionsClient`, `ExtensionsRendererClient` | `chrome/common/extensions`, `chrome/renderer/extensions` | `solen/extensions/solen_extensions_client.cc`, `..._renderer.cc` |
| Start of the process | `chrome/app/chrome_main_delegate.cc` | `content/shell/app/shell_main_delegate.cc` |

### Other things that do not report themselves
- **APIs of extensions:** compare `_api_features.json`, `_permission_features.json` and `_manifest_features.json` of `chrome/common/extensions/api` with those in `solen/extensions/api`.
- **Storage and caches:** each new one needs an answer to "what about private tabs?" (patch 0046).
- **V8:** see the list of words in the section about patch v8/0005.
- **Switches** in `app/launcher.c` and build settings in `args.gn`: names that no longer exist are ignored silently.
- **`solen_ui_api.h`:** raise `kSolenUIVersion` if a method changed.

## 3. Build

1. Check patches (GitHub, *Actions*) compiles only the changed files on top of an earlier run. For another version of Chromium start with **Engine** without `resume_run`; it takes several rounds.
2. **Interface**, then `app/package.py`.

## 4. Test on a device

With an iPhone and an iPad if possible, in Normal and in Fast Mode. Everything here was once broken:

| Area | Test |
| --- | --- |
| Start | In English, in a language Solen has no texts for (Swedish) and in another one; as an app of its own and inside LiveContainer. First start after installation: the bar turns into the mark, a search engine is chosen, then Fast Mode, with the certificate from a file, from SideStore and from BariStore, alone and inside LiveContainer. Second start, start in airplane mode. The log has no `FATAL`. |
| Pages | Ten large websites; scroll, zoom, select text, type with keyboard and with dictation; a tap on a page with `width=device-width` becomes a click about 10 ms after the finger is up, two taps on a word in a text area select it, and two taps on a page wider than the screen zoom (not on Wikipedia, which forbids it with `touch-action`); long press on link and picture: it can be felt, and a very long address leaves room for the menu. Upright, a finger that drags a page that fits to the side moves nothing; a wide or zoomed page scrolls. On an iPhone the line with the clock, and the strips beside the page when it is turned, have the colour of the page. |
| Back and forward | With the buttons and with a swipe from the edge, several times: no gray page, the place on the page and its height stay; also in split view. Visit three pages in a tab and scroll, end the app and start it again, go back; the same after closing the tab and opening it again. Clear the history: nothing to go back to. |
| Selected text | Long press on a word: two handles and the menu. Drag each handle, also past the other and to the edge until the page scrolls; scroll and zoom with a selection; the same in a text field and in a private tab. Every entry of the menu, and the entry of an extension for `selection` and `editable`. |
| Sheets | Menu, an extension's popup and the settings, upright and turned: none can be pulled above its height, and each closes when it is pulled down. |
| Bar | Follows the finger; a tap on its small form brings it back; pages with a fixed header; lists of `<select>` and `<datalist>`; turning the device. An iPhone held upright: one box with two rows, one row while typing, and the page is seen through it; the pictures of its buttons after turning there and back; pulled up, the bar opens all tabs. Pull the beginning of a page down: the sign comes, is filled, and letting go loads the page again; not after scrolling back up, not in the middle of a page or on a map. Sheets with a menu or a popup of an extension cannot be pulled above their height, and close downwards. |
| Video | H.264, VP9, AV1; full screen, also of a page that offers no way out: the note comes, and a swipe from the left edge and Escape end it; picture in picture and sound while another app is in front; YouTube for longer than two minutes, also in a new private session. A closed picture in picture stays away when the app is left. `screen.orientation.lock("landscape")` in full screen with the device upright fills the screen, and afterwards everything is upright again. |
| Typing | Touch lines low on the page, ten times: the line is above the keyboard each time. Long editors with links, such as Wikipedia's. The arrows for undo and redo above the keyboard, `-1.5` in a number field, the arrow of a `<datalist>`. Words offered above the keys, a wrong word corrected by the space bar, both also after the page emptied the field (a chat after sending) and with a finger's tap elsewhere in the text; never in a password field. Leave a page with unsaved changes. |
| Two pages | Taps on both in turn, also with two fingers and quickly; the divider; change the tab while a finger is down. Hold a link and drag it onto the left and the right half, onto a half that has a page, beside the last tab and between two tabs; the same after its menu has opened, and in a private tab. |
| Graphics | WebGL and WebGPU, leave the app and come back. |
| Fast Mode | JetStream and Speedometer three times without a restart: the values must not sink, the address space must not grow. |
| Memory | Twenty tabs, close them, the memory comes back. A page that fills an array without end is stopped, and the others stay. |
| Files | Choose, save, write again, print, PDF, download in the background. |
| Permissions | Camera (front, back, `facingMode`), microphone, location, notifications, local network: asked once, and kept. What iOS itself denies is explained. `devicemotion` from a script in the head of a page. `navigator.vibrate([300, 200, 300])` on an iPhone, several times and again after it has ended, then `navigator.vibrate(5000)` stopped by `navigator.vibrate(0)`. |
| Extensions | A content blocker works for the first page after a start; popup, options, side panel, developer tools, user scripts; installation from a file and from the store; restart. |
| Private tabs | A page that writes cookies, local storage and IndexedDB: not visible in other tabs, gone after the last private tab is closed. Then search the app's files for its name. Extensions that are not allowed see nothing. |
| Passkeys | With a second device: create one, sign in with it, refuse there, cancel here, Bluetooth off. |

## 5. Write it down

`python3 tools/docs.py` writes FILES.md anew. Correct the sections in CHANGES.md, the version in the notes of the release, and [HOW-IT-WORKS.md](../HOW-IT-WORKS.md) if something about the principle changed. `python3 tools/docs.py --check` has to pass.
