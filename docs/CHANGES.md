# Every change to Chromium and V8

Solen does not keep a copy of Chromium. The engine is Google's source at the tag in [engine/VERSION](../engine/VERSION) plus the patches in [engine/patches](../engine/patches), applied in the order of their numbers: first `src` (Chromium), then `v8`. This file has one section for each patch: what it changes, why, and what to look at when the engine is updated. [FILES.md](FILES.md) lists every changed file; it is written by `tools/docs.py`.

**Rules for this file.** A patch that is added, removed, renamed or changed in what it does changes its section here in the same commit. `python3 tools/docs.py --check` fails, also on GitHub, if a patch has no section, a section has no patch, or the list of files is old.

How to read a section: **Why** is the reason that has to be gone before the patch may go. **Update** says what tends to break, and how to see that it works. How an update is done step by step is in [UPDATING.md](UPDATING.md).

Things that hold for all patches:

- Pages run in helpers where the installation permits it (0082). In one process a renderer failure can end the app, so several patches limit the damage to one page.
- An ordinary app has few **free addresses** and may not create executable memory. On iOS 27 it is about 6 GiB in one piece. On iOS 26 it is about 7 GiB in two pieces, or 3 GiB on devices with 3 GB of memory.
- The product is `content_shell`, which Chromium builds as an example of a browser. Files in `content/shell` are therefore the natural place for what Solen adds. New files are called `solen_*`.
- Changes to files of others are marked `Solen:` in a comment.

## Chromium (`engine/patches/src`)

### 0001-reserve-v8-cage-before-partition-pools
V8 needs addresses whose upper halves are the same, that is, a range within 4 GiB that start at a multiple of 4 GiB (its "cage" for compressed pointers). An app without memory entitlements has one good place for it at most. PartitionAlloc starts first and would take it; now it sets V8's range aside before it makes its own pools, which are smaller if the usual ones do not fit (`small_address_space.h`).

- The free ranges are looked up in the kernel's list, and everything is asked for at one address. Where iOS puts a mapping that may go anywhere (lowest address, highest, random) is no longer important.
- If something else is in the cage, V8 gets the largest free part of it. iOS 26.0 to 26.3 have 512 MB of malloc exactly at the beginning of the only whole cage. At least 1 GiB for V8, and 2 GiB stay free for everything else if possible.

**Why:** without it V8 cannot start on a free Apple account. **Update:** look at `partition_address_space.cc` for new pools or sizes. If there is no place, the app ends at the start; the line "addresses" at the top of Solen's log shows the free ranges and what V8 got.

### 0002-gin-use-reserved-cage-and-jitless-defaults
Hands the reserved range to V8 (`v8-reserved-cage.h`, see v8/0006), and sets V8's flags for a process without executable memory: no JIT, WebAssembly in the interpreter, WebAssembly memories without a declared maximum reserve less. Set in code so that every process with V8 gets them.
**Why:** iOS. **Update:** names of V8 flags change; an unknown flag is only a warning in the log, so read the first lines of the log.

### 0003-show-pages-without-browserenginekit
Chromium for iOS draws through `BELayerHierarchyHostingView`, which only works with Apple's browser engine entitlement. This patch shows the compositor's layers in an ordinary `UIView` of the same process and removes the way across processes.
**Why:** the entitlement. **Update:** the files in `ui/accelerated_widget_mac` and `render_widget_host_view_ios.mm` are worked on often upstream. If it is wrong, pages stay white while everything else works.

### 0004-first-run-robustness
Failed checks report their text as in developer builds; crash reports know the trap instruction of arm64; threads get a larger stack, because V8 alone uses up to 984 KB of the 1 MB default; pages are hidden before iOS puts the app into the background, since iOS takes the graphics context away from an app that draws there.
**Update:** `shell_application_ios.mm` changes when Chromium's own iOS shell does.

### 0005-return-video-frames
A mach port of an IOSurface counts as a use of it, so frames were never returned to the decoder and video stopped after a few pictures. The port is now made only when a handle is sent, and closed when it is not needed.
**Update:** test a long video, also VP9.

### 0006-hardware-vp9-and-playback-audio
VP9 in hardware (public on iOS since 26.2), decoded frames always backed by an IOSurface, and an audio session for playback only, so that Bluetooth headphones do not drop to call quality.
**Update:** look for "Hardware VP9: 1" in the log.

### 0007-browser-identity-and-shell-defaults
User agent and client hints of desktop Chrome that agree with each other, languages of the phone, no debugging server unless asked for, cookies and cache on disk, a cache for tiles that fits the address space, and no permission given without a question.
**Why:** many websites offer their full version only to desktop Chrome. **Update:** compare `navigator.userAgent`, `navigator.userAgentData` and the request headers with each other.

### 0008-system-font
`system-ui`, `-apple-system` and `BlinkMacSystemFont` give San Francisco. The system font has no family name that can be looked up, so it is asked from UIKit.

### 0009-frames-for-picture-in-picture
`media/base/solen_frame_tap.*` hands the decoder's pixel buffers of the video in picture in picture to iOS's floating window, without graphics work, which iOS refuses in the background.
**Update:** depends on `VideoToolboxFrameConverter` and `VideoFrameCompositor`. Test picture in picture while another app is in front.

### 0010-full-screen-links-dialogs-wake-lock
What the example browser lacks on iOS: full screen without the system's bars, links that other apps open in Solen (`solen:`) and links to other apps, `alert`, `confirm` and `prompt`, the picture in picture window (`solen_overlay_window_ios.*`) and the screen staying on during a video. Also a wrong hinge of folding screens is taken out, because of which elements in full screen had no height.

When the small window of a video is closed, its layer and its content source go too. Otherwise iOS opens it again by itself whenever the app is left, with the last picture of a page that is long gone.

### 0011-tabs-for-a-separate-user-interface
The heart of the split between engine and interface. `solen_ui_api.h` is the only thing that both sides share: Objective-C protocols for the engine, a tab and the interface. `solen_tabs_ios.mm` connects one `content::Shell` per tab to it. The interface is `SolenUI.framework`, loaded at the start. Downloads, permissions and the page's menu go to the interface.
**Update:** nearly all later patches build on `solen_tabs_ios.mm`. Raise `kSolenUIVersion` when a method changes.

### 0012-keep-running-in-the-background
Chromium reports every move to the background as if the device went to sleep, which stops sound and connections. Now a timer that fires much too late shows that iOS really froze the app, and only then the "wake up" is reported.
**Update:** test music while another app is in front.

### 0013-page-view-outlives-its-page
The `UIView` of a page can live longer than the page, because UIKit keeps it for text input and gestures. All ways from the view to the page are now checked.
**Update:** every new method in `render_widget_host_view_ios_uiview.mm` that uses `_view` needs the same check, or closing a tab while typing ends the app.

### 0014-notifications-sharing-recording
Website notifications as local notifications of iOS, `navigator.share()` through the system's sheet, and camera and microphone. The audio session allows recording only while a page may use the microphone.

### 0015-web-push
Web Push without Apple's push service, which free accounts may not use: a connection to Mozilla's public push server while the app runs (`solen_push_ios.mm`). Messages wait on the server until then. Encryption is that of the Web Push standard, so the server cannot read them.
**Update:** uses `components/fcm/crypto`, or `gcm_driver/crypto` in older versions.

### 0016-saved-passwords-from-the-keyboard
Tells iOS what a field is for, so that the keyboard offers passwords, addresses and codes.

### 0017-words-in-the-phones-language
Packs the texts of form controls and messages in all languages, and chooses the one of the phone. What is missing appears in English.
**Update:** start the app once with the phone in English and once in a language without a file, such as Swedish. Up to 0.6 both ended the app at the start.

### 0018-stop-a-page-that-needs-too-much-memory
All pages share one V8 heap. When it is full, the scripts of the page that asked are stopped and the page is replaced by an explanation; V8 would end the process.
**Update:** depends on V8's near-heap-limit callback. Test with a page that fills an array without end.

### 0019-date-and-color-pickers
Pickers of iOS for `<input type=date>` and its relatives and for `<input type=color>`, with the range that the page allows. A touch outside closes them without a choice. On an iPhone the sheet is as high as the picker and leaves the page visible above it.

### 0020-replace-a-lost-graphics-device
A GPU process that loses its device is replaced in Chrome. Here `DawnContextProvider` gets a new device in place, and the browser waits a little before it asks again.
**Update:** `dawn_context_provider.cc` changes often. Test by leaving the app during WebGL and WebGPU pages.

### 0021-extensions
Chromium keeps the core of the extension system in `extensions/`, but its owner, `chrome/browser/extensions`, needs all of Chrome. `solen/extensions` takes that place: it loads unpacked extensions (`solen_extension_system.*`), decides what they may do (`solen_extension_delegates.*`), implements the clients of browser and renderer (`solen_extensions_*client.*`) and connects tabs to the system (`solen_tab_helper.*`). Changes in `extensions/` deal with the single process: which page belongs to an extension follows from its address, not from its process (`process_map.*`), and the initiator of a request tells websites and extensions apart.
**Why:** content_shell has no extensions. **Update:** the largest risk of every update. Compare with `chrome/browser/extensions` and `extensions/shell` of the new version: new pure virtual functions are found by the compiler, *new virtual functions with an empty body are not*. See "Answers that only Chrome gives" in [UPDATING.md](UPDATING.md).

### 0022-compile-for-the-a11
Compile C, C++ and Rust for the A11 on devices. It has LSE atomics but lacks the A12’s RCPC instructions.
**Update:** inspect the generated V8 builtins as well as compiler output. The snapshot uses compiler features from the build host. Check the Atomics builtins on an iPhone 8.

### 0023-every-extension-api-goes-to-the-interface
A call like `chrome.tabs.create` is checked by Chromium's own schemas, features and permissions, and then goes as JSON to the interface (`solen_bridge.*`, `extensionCall:` in `solen_ui_api.h`). `solen/extensions/api` says which of Chrome's APIs exist; `schemas.py` packs their descriptions from `chrome/common/extensions/api`. What needs the inside of the engine is answered here: scripts in pages (`solen_functions.*`), `webNavigation`, `storage.sync` (kept on the device). Also installation from a file or the Chrome Web Store, with a check of the signature.
**Update:** new or changed schemas in `chrome/common/extensions/api` come along by themselves; new APIs have to be added to `_api_features.json` and to `ExtensionCalls.swift` or `ExtensionMore.swift`.

### 0024-a-missing-api-ends-nothing
Where Chromium ends a renderer because a page asked for an interface that this build lacks, only the request fails. Checks that become fatal at a certain version number (`base::NotFatalUntil`) stay reports.
**Update:** new `ReportBadMessage` and `CHECK(..., NotFatalUntil)` upstream. Look for "bad message" in the log.

### 0025-compiled-code-that-the-app-signs
Connects the app's signer to V8: if the launcher brings one (`app/signed_code.c`), V8 may compile. Also takes the certificate from a link that the user opens on purpose. See V8's patch 0005. The initializer includes both the reserved cage and signing headers after 0002.

### 0026-more-permission-questions
MIDI, idle detection, window management, fonts and storage access are asked for as in Chrome.

### 0027-window-size-and-video-encoding
Windows that a page opens have a size at once, also in the background; video encoding in hardware for `WebCodecs` and `MediaRecorder`.

### 0028-why-a-page-cannot-be-opened
The interface learns the network error and shows its own page. The user may go on in spite of a wrong certificate if the website did not forbid it; this is never saved.

### 0029-voices-sensors-barcodes-orientation
Voices of iOS for `speechSynthesis`, movement sensors from Core Motion, `BarcodeDetector` and face and text detection through Vision, `screen.orientation.lock()` on iPhones.

A page that asks for a sensor while it is loading gets it asleep, because it does not have the focus yet. Upstream only puts sensors to sleep at the end of the request and wakes them when the focus comes; if the focus came in between, they slept for good. Now the state is looked at again at the end. The focus itself is announced by 0066.

### 0030-more-doors-for-the-interface
Methods for the interface: zoom, scripts in a world of their own (reader, passwords, translation), the DevTools protocol for `chrome.debugger` and for Solen's developer tools.

### 0031-more-functions-for-extensions-and-found-matches
Limits for `chrome.debugger` as in Chrome (no local files, no other extensions, not the store), the number of matches of a search, more APIs.

### 0032-free-caches-when-memory-is-low
iOS's warnings about memory reach Chromium's memory pressure system, although the sysctl behind it is not readable for apps. On a warning the engine drops what it keeps only for speed.

### 0033-extension-popups-open-at-their-size
Popups without a viewport do not start at the smallest scale.

### 0034-shortcuts-of-extensions-on-ios
`Command` in the shortcuts of extensions, as on a Mac.

### 0035-barcodes-need-coreimage
A framework that the linker has to be told about on iOS.

### 0036-webassembly-through-signed-code
WebAssembly is compiled when there is a signer, otherwise it stays in the interpreter.

### 0037-extensions-without-a-page-and-trusted-tools
Calls from service workers, `chrome.userScripts` with the user's permission, `_favicon/`, an empty `storage.managed`, and a switch that starts Solen with all extensions off after it ended early several times.

### 0038-user-script-worlds-after-a-restart
The only renderer starts before the extensions are loaded; it is told about their user script worlds afterwards.

### 0039-extension-storage-as-in-chrome
Extension pages have storage of their own also inside of websites, may use the private file system, and clearing website data does not remove a background that is in use. The answers are copied from `ChromeContentBrowserClient`.

### 0040-remaining-extension-apis
The APIs that need more of the engine: recording tabs (`solen_capture.*`, also `getDisplayMedia()`), `declarativeContent` (`solen_content_rules.*`), downloads with the user's cookies (`solen_downloads.*`), messages from Google's servers (`solen_gcm.*`), the settings that extensions may change, such as proxy, privacy, fonts and content settings (`solen_settings.*`), `webAuthenticationProxy` (`solen_web_authn.*`), `browsingData`, and `devtools_page`. The developer tools are the web page of the Chromium project, and extensions show their panels in it.
**Update:** compare `solen_settings.cc` with the names in `chrome/common/pref_names.h` and `chrome/browser/extensions/api`.

### 0041-keys-for-editing-kept-code-and-system-apis
Commands of a keyboard (Cmd+V and others) work and cannot end the app; the page uses the room of the hidden bar at once; shared files; icons of websites in good sizes; compiled code that is kept between two starts gets its folder; more `chrome.system.*`.

### 0042-print-as-text-and-window-print
Makes a PDF with text, links and print styles in the renderer (`content/shell/renderer/solen_printer.*`, a small Mojo interface). Used for `window.print()`, printing and saving as PDF.
**Update:** uses Blink's `PrintBegin`, `PrintPage`, `PrintEnd`; page descriptions change now and then.

### 0043-websites-get-files-from-the-interface
`<input type=file>` and the file pickers of pages open the sheets of the interface instead of Chromium's own.

### 0044-websites-write-files
`showOpenFilePicker`, `showSaveFilePicker` and `showDirectoryPicker` with writing. On iOS only the chosen file is reachable, not its folder, so contents are replaced through a file coordinator (`replace_file_ios.*`). `solen_files_ios.*` decides what a website may read and change.
**Update:** `FileSystemAccessPermissionContext` gets new pure virtual methods often.

### 0045-the-bar-follows-the-finger
The interface's bar moves with the page on the compositor, without a new layout for each frame. The page always has the size without the bar, and is laid out anew only when nothing moves. On an iPhone the bar is glass, so the page is also drawn behind it.

**Why:** Chromium cuts the page off where its lower controls begin, because on Android they are opaque. Then the glass had only the plain ground of the page to show, black on dark pages. Only the clip of the page grows (`LayerTreeImpl::UpdateViewportContainerSizes`): its size and the longest way to scroll stay, so what is fixed to the lower edge, and the end of the page, stand above the bar as in Safari. While text is searched or the developer tools are open the bar stays where it is (`keepBar:`, in patches 0046 and 0067, which change the same files last), and the page still goes on behind it.

**Update:** builds on Chromium's browser controls (`cc/input/browser_controls_offset_manager`) and `ui/events` for iOS. Test: scroll slowly and fast, change tabs with a finger on the page; on an iPhone text shows blurred behind the bar, and the last line of a page can be read above it.

### 0046-private-tabs-in-the-engine
Three things, which belong together because they decide what a page may see and leave behind.

*Private tabs.* They share the browser context with the other tabs, so an extension runs once and has the same settings everywhere. A private `WebContents` has a session token (`GetPrivateSession()`), which becomes the **nonce** of all its storage keys, cookie partitions and network partitions, as for a credentialless iframe. So nothing is shared with other tabs. Extensions see private tabs, their requests, messages and events only if the user allowed it. Nothing goes to disk where that can be avoided: responses are cached in memory (`HttpCache::GetCacheForNonces()`), there is no code cache, no HSTS entry, no notification or push. Storage of websites is on disk while a private tab is open, is deleted with the last one, and again at the next start if iOS ended the app (`solen_private_session_ios.*`).
Also as in Chrome: the caches and connections of all websites are kept apart by the website in the address bar.

*Extensions as in Chrome.* The first pages wait until the extensions are loaded; answers of `ChromeContentBrowserClient` that were missing; pages of an extension go on at full speed in the background if the user allows it. `navigator.connection` gets measured values, as Chrome's network quality tracker gives them.

*Passkeys.* `navigator.credentials` goes to the interface (`solen_passkeys_ios.*`), which asks another device for the passkey (`ui/Sources/PhonePasskey.swift`). An attached extension goes first. Chromium checks before that the website may ask for this name. A request that the page takes back closes its question, and so does the end of the page (`~AuthenticatorCommonImpl`).
**Update:** search upstream for new kinds of storage and caches, and ask for each: does its key have the storage key's nonce, and does it write to disk? Test as described in [UPDATING.md](UPDATING.md).

### 0047-websites-paste-pictures
A picture on the clipboard is offered to websites as `image/png`, as on macOS. Upstream's iOS clipboard can read pictures but never names them, so neither `navigator.clipboard.read()` nor a paste event had one. Text from other apps is named too: it is called `public.utf8-plain-text`, and upstream's list knows only `public.plain-text`, so a paste event had no text and editors such as CodeMirror pasted nothing. A link that was copied alone is pasted as its address.
**Update:** drop it when `ClipboardIOS::GetStandardFormats()` names `image/png` itself. The text needs no change any more when `ReadText()` asks for `UIPasteboard.string`. Test: copy a picture, paste it into an editor and read it with `navigator.clipboard`. Copy text and a link in another app and paste both into a page and an extension.

### 0048-each-touch-ends-on-its-page
Chromium for iOS counts the fingers of all pages in one list and expects UIKit to report the end of each. A page that leaves the screen under a finger never hears of it, and all later touches would count as second fingers. And UIKit reports an end late while a gesture still waits for a second tap; in split view the next tap is on the other page by then. So each page keeps its own touches, ends them itself with a cancel when it leaves the window, and ignores what comes after that. A finger on one page is no finger on the other.
**Update:** look at `RenderWidgetUIView`'s `touches…` methods and `web_input_event_builders_ios.mm`. Test: in split view tap quickly on both pages in turn, with one and two fingers; change tabs with a finger on the page.

### 0049-mobile-site-on-ipad
On an iPad websites get the desktop's page from the start, so *Desktop Site* did nothing there. It is now ticked from the beginning, and without the tick the page comes as on a phone. On an iPhone nothing changes.

### 0050-pages-come-back-from-the-cache
*Back* and *Forward* take a page out of memory instead of loading it again. Upstream's iOS code takes the view of the page that leaves off the screen, but never puts the view of a returning page there, because such a view already exists; Android's does. The page stayed gray, with a size of 0. It is now attached again, with its place in the scroll view, and every page begins with the bar shown, so that nobody takes the page for higher than it is.
The returning page also gives the scroll view its own size before its place: with the size of the shorter page before it, iOS moved the view back and the scrolled page stayed gray.
**Update:** compare `WebContentsViewIOS::RenderViewHostChanged()` with Android's; drop the part that upstream does itself. Test: scroll down, follow a link, go back and forward several times; the page has its place, and `innerHeight` is the same as after loading.

### 0051-the-keyboard-does-not-hide-what-is-typed

When the keyboard opens, the request to scroll to the caret travels in the same message as the new size of the visible part; it waits with it when an earlier size has not been confirmed. Without a caret nothing is scrolled or enlarged. The question before a page with unsaved changes is left has Chrome's meaning and the user's language. A number field gets the keyboard with minus and decimal signs, as in Safari; the pads of numbers belong to `inputmode`.

**Why:** the request took a way of its own and often arrived before the size: in six of ten attempts the line that was touched stayed below the keyboard. Editors that take the caret away while they get the focus (Wikipedia's) were enlarged five times, to an empty place. **Update:** `RenderWidgetHostImpl::SynchronizeVisualProperties` has a parameter for this, meant for Android's WebView; if upstream removes it, the order must come from somewhere else. The missing check for a caret is a fault of upstream and can be dropped once it is fixed there.

### 0052-suggestions-of-a-datalist

The arrow in a field with a `<datalist>`, and `showPicker()`, open the suggestions that fit what was typed, in the same menu as `<select>`.

**Why:** in other browsers this belongs to autofill, a part above `content/` that Solen does not have; the arrow did nothing. Unlike in Chrome the list does not open by itself while the user types, because a menu of iOS would interrupt the typing. **Update:** compare `ChromeClientImpl::OpenTextDataListChooser()` and `ExternalPopupMenu::ShowInternal()`; if upstream gives iOS a list of its own, drop the patch.

### 0053-undo-above-the-keyboard

The arrows for undo and redo above the keyboard of the iPad, shaking the device and the swipe with three fingers work in pages; the arrows are gray when there is nothing to undo.

**Why:** the page keeps the steps and iOS asked an `NSUndoManager` that never knew any. The renderer now says with each state of the text field whether there is a step to undo or redo, in two bits that upstream does not use. **Update:** compare the numbers in `InputMethodController::TextInputFlags()` and `render_widget_host_view_ios_uiview.mm` with `ui::TextInputFlags`; upstream counts up from the other end.

### 0054-tabs-keep-their-pages

A tab that slept, was closed and opened again, was copied, or comes back at the next start has its pages for back and forward, the places they were scrolled to and what was typed there. `past` gives them to the interface as data, `openTabWithPast:` goes on with them, `forgetPages:` removes those that the user deletes from the history.

**Why:** the interface knew only the address of a tab, and iOS ends an app that is out of sight at any time. The interface keeps the data in one file for each open tab (`Pasts.swift`); of private tabs only in memory. **Update:** compare with `android_webview/browser/state_serializer.cc`. Raise `kPastVersion` when the order of the values changes; data of another version is ignored and the tab opens with its address.

### 0055-handles-and-menu-for-selected-text

Text that is selected with a finger has its two handles, a loupe while one is dragged, and scrolls when the finger comes near the edge. The menu of selected text and of text fields is the one of iOS above the text, with Select All and with what the interface and extensions add (`tab:menuForText:isEditable:`). Links and pictures keep the larger menu.

**Why:** upstream asks BrowserEngineKit for the handles, which draws nothing in an app without Apple's permission for engines, so a selection could not be changed. The places of the handles now come with each frame, as on Android, and `SolenSelectionHandles` draws them. A drag moves the free end of Blink's selection, so the other end may be out of sight. Cut, Copy and Paste are iOS's own entries, because those paste without a question. **Update:** upstream may draw handles itself one day; then two appear.

### 0056-suggestions-and-corrections-while-typing

The keyboard of iOS offers words above the keys, corrects mistakes and writes the first letter of a sentence large, in pages as in any app; `autocorrect`, `autocapitalize` and `spellcheck` of the page decide.

**Why:** iOS asks the view for the text around the caret, and upstream answered with nothing. iOS stops the main thread until it has the answer, so the answer cannot wait for the page: that hung the app at the first letter. The view keeps the text as the keyboard has to see it, which is what the page said last with the keyboard's own changes since then, and goes back to the page's word as soon as the page has shown them. When the page or a touch changes the text, the keyboard is told to ask again. The content of password fields is not given. **Update:** compare `requestDocumentContext:` and `requestTextContextForAutocorrectionWithCompletionHandler:` with upstream, which may fill them itself.

### 0057-pull-down-to-reload

A finger that pulls the beginning of a page down loads the page again. The view of the page sends the distance through the chain of responders (`page:pulledBy:released:`), and the interface shows the sign.

**Why:** upstream has this only for Android (`ui/android/overscroll_refresh.cc`), and iOS's own control needs a scroll view. The same rules hold: the page was at its beginning when the finger came down, it did not use the movement itself, and `overscroll-behavior` allows it. **Update:** compare with that file.

### 0058-icons-belong-to-their-page

An icon that arrives after its page is gone is thrown away.

**Why:** icons are loaded on their own, and a slow one was given to the page that the tab showed by then. The interface keeps icons by address, so the wrong one stayed. A page from the back/forward cache does not announce its icons again, so the tab asks for them itself. **Update:** nothing special; the change is in Solen's own `solen_tabs_ios.mm`.

### 0059-the-first-page-of-a-tab-fits

The first page of a tab gets its scale from its own width, like every page after it.

**Why:** it replaces the empty document a tab begins with, and Blink keeps the scale when a page is replaced. A link opened beside another page loaded in a tab that had just become half as wide, and showed only the left part of a desktop page. **Update:** nothing special. Test: *Open Beside* on a Wikipedia link with a window wide enough for the desktop page.

### 0060-the-page-keeps-its-place-under-the-keyboard

A tap into a field no longer moves the page's view for a moment, and brings the field into view even if the keyboard is already there, as on Android.

**Why:** at each tap into a field, upstream sets the frame of the view to its bounds, which is the start of the scroll view. In a scrolled page the keyboard then covered nothing by calculation: the page grew, jumped to its start and shrank, and the field was behind the keyboard. It also was there when a tap opened the keyboard for one field and then moved to a lower one, because nothing asked for the new one. **Update:** compare `showKeyboard:withBounds:` with upstream. Test: tap into a text area low on a short page, then tap another word in it.

### 0061-long-press-and-the-store-on-a-phone

A long press that does something can be felt. The address above the menu of a link ends after 100 letters. The Chrome Web Store comes as for a computer on every device, but as wide as the screen, and an iPad that asks for the page of a phone gets it in the right width.

**Why:** the menu is opened by the app and not by a gesture of iOS, so iOS gives no feedback; Chrome for Android gives it at the same event. iOS never shortens the title of a menu, and a long address left no room for the entries; Chrome for iOS cuts at the same length. The store offers its button only to computers, but upstream lets every page that is asked for with another name lose its `viewport` tag, except on Android, where only desktop pages do. As in Chrome for Android, a tab is always ready to ask as the other kind of device (`PrepareOtherSite`), and each navigation decides whether it does (`isOtherSite:`). **Update:** compare the lines about `viewport_meta_enabled` in `WebContentsImpl::ComputeWebPreferences`. Test: open the store from the menu, by a link and by its address on an iPhone, then another website in the same tab; Desktop Site on and off on both devices: on an iPhone a desktop page is 980 wide (`innerWidth`).

### 0062-a-tap-does-not-wait-for-a-second-one

On pages made for phones and tablets a tap works at once, and two quick taps are a double click: they select a word, and the page hears `dblclick`.

**Why:** two things held back every tap for more than 300 ms. Upstream never tells the gesture detector on iOS that a page needs no zoom by a double tap, as it does on Android; the second tap zoomed the page to 1.2 instead of reaching it. And iOS's own text interaction (`UITapAndAHalfRecognizer`) kept the end of each touch from the view until no second tap could come. That recognizer does not come through `addGestureRecognizer:`, so the view switches the delay off at the start of each touch (`hitTest:withEvent:`). Pages made for wide screens still wait for the zoom, as in Chrome for Android. **Update:** the first half goes away when upstream's `OnRenderFrameMetadataChangedBeforeActivation` has the call. Test: time from `touchend` to `click` on a page with `width=device-width` (about 10 ms), two quick taps on a word there and in a text area; on a page wider than the screen two taps still zoom, unless its `touch-action` forbids it, as on Wikipedia.

### 0063-webrtc-finds-devices-in-the-same-network

Calls and data between two devices in the same network, or two tabs of one device, connect directly.

**Why:** Chromium hides the addresses of a device behind random names that end in `.local`, and announces and looks up these names with multicast packets of its own. iOS drops them without a permission that Apple gives on request only. Now iOS's own service (`dns_sd.h`) announces the names, and its resolver looks them up. They end with the connection to the service; if iOS ended it while the app slept, the next name makes a new one with all names.
**Update:** `MdnsResponder` and `P2PSocketManager::DnsRequest`.

### 0064-websites-know-the-front-and-the-back-camera

`facingMode` works: a page that asks for the back camera, as readers of QR codes do, gets it. Upstream does not say on iOS where a camera looks.

### 0065-scripts-for-proxies-run-in-v8

Extensions for VPNs and automatic proxy settings (PAC) work as in Chrome. On iOS upstream gives these scripts to CFNetwork, which knows no proxies with HTTPS, and those are what most of these extensions use: every page then failed. Solen runs them in V8 as Chrome does on Android, in the same process. Nothing starts before a page or the network asks for it, and it waits until Blink has set V8 up.
**Update:** `proxy_resolver_v8.cc` must not set V8's flags or its allocator on iOS, because Blink uses the same V8.

### 0066-observers-hear-of-the-focus-of-a-new-page

On iOS the view of a new page becomes the first responder while the old page is still the page of the tab, so the focus goes to the old one. The new page got its own later, when its view was laid out, but nobody was told: `devicemotion` that a page asked for while it loaded stayed silent. Now observers hear of it.
**Update:** goes away when upstream follows the focus of the window itself (`TODO` in `layoutSubviews` of `render_widget_host_view_ios_uiview.mm`).

### 0067-the-interface-lists-notifications

The interface hears of every notification of a website (`didShowNotification`) and of its end, and can open one as if it had been tapped (`openNotification`). It keeps the last hundred in a list, with a bell in the bar while one of them was not read.
**Why:** iOS shows a notification once. Waking a closed app for new ones needs Apple's push service, which is not open to apps signed with a free account or running in LiveContainer.

### 0068-extensions-answer-questions-for-passwords

When a proxy or a website wants a password, extensions are asked first (`webRequest.onAuthRequired`), then the user. Without it a VPN whose servers want a password made Solen ask the user for one that only the extension knows.
**Update:** compare `CreateLogin()` in `solen_extensions.cc` with `chrome/browser/ui/login/http_auth_coordinator.cc`.

### 0069-large-pieces-fit-in-a-small-address-space

On an iPhone without memory entitlements PartitionAlloc has two pools of 512 MB. Nearly everything was in the first, which was then too full for one large piece, and the app ended: with a script of 15 million characters, and with the list of a filter extension (33,000 rules). Now Blink's texts and tables are in the second pool, and the rules of an extension are read without a table that grows and without keeping the text.
**Update:** look at `Partitions::InitializeOnce()` for new partitions and at `FileBackedRulesetSource::ReadJSONRules()`. Check: AdGuard AdBlocker can be installed on an iPhone with a free account.

### 0070-panels-of-extensions-that-use-the-name-browser
An extension with a page for the developer tools finds `browser.devtools` there, not only `chrome.devtools`.

**Why:** Chromium adds the name only if the tools have the scheme `devtools:`; Solen's come from `chrome-devtools-frontend.appspot.com`. Since `browser` exists everywhere else, the usual library `webextension-polyfill` takes it as it is, and the panels of AdGuard and others did not come. **Update:** `IsDevToolsPageOrFrame()` in `native_extension_bindings_system.cc`. Test: install AdGuard, open the developer tools, Elements: there is a tab “AdGuard” beside Styles.

### 0071-websites-can-vibrate-the-phone
`navigator.vibrate()` moves the motor of the iPhone, with Core Haptics, and stops it.

**Why:** Chromium has this only for Android. Elsewhere the call says that it worked and nothing happens. An iPad has no motor, so there it stays that way. **Update:** `services/device/vibration`; `Cancel()` did not reach the platform. Each vibration has an engine of its own that ends with it: Core Haptics throws an exception, which ends the app, when a player of an engine that has already stopped is told to stop. Test on an iPhone after a tap on the page: `navigator.vibrate([200, 100, 200])`, then `navigator.vibrate(5000)` and at once `navigator.vibrate(0)`.

### 0072-the-screen-turns-with-the-interface
What Chromium knows about the screen (`screen.width`, `screen.orientation`, the size of the picture) follows the interface instead of the device, and `screen.orientation.lock()` keeps its promise.

**Why:** `ScreenIos` listened only for turns of the device. When a page in full screen locked the orientation, the interface turned and the device did not: the page was drawn into the old size, with a red area beside it, and the promise stayed open, since only Android reports a turn to `ScreenOrientationProvider`. An iPhone lying flat also counted as upright. **Update:** `ui/display/ios/screen_ios.mm`, `WebContentsImpl::DidChangeScreenOrientation()`. Test on an iPhone held upright: full screen, then `screen.orientation.lock("landscape")`; the page fills the screen, the promise is fulfilled, and everything is as before when full screen ends.

### 0073-a-page-that-fits-does-not-move-sideways
The elastic edge pulls a page sideways only if it is wider than the screen.

**Why:** Chromium stretches in directions without anything to scroll, except on Android. With a finger on an iPhone every page slid left and right. Up and down it stays as it was, as in Safari and for reloading. **Update:** `kOverscrollNonScrollableDirection` in `elastic_overscroll_controller.cc`. Test: drag sideways on a page that fits (nothing moves), on a wide one (it scrolls and gives at the edge), and on a page zoomed with two fingers.

### 0074-the-page-tells-its-colour
The interface learns the background of the page and its `theme-color`, also when they change.

**Why:** On an iPhone the line with the clock, and the strips beside the page when the device is turned, had the colour of the system: black around a white page. Now they have the page's, as in Safari. **Update:** `WebContents::GetBackgroundColor()` and `GetThemeColor()`. Test: a page with and without `theme-color`, light and dark, upright and turned; the clock stays readable; the start page has the colour of the system.

### 0075-frames-commit-only-their-own-layers
The graphics thread commits a transaction of Core Animation for every frame. Such a commit lays out the layers of all contexts of the process, not only its own, and in one process these include the windows of UIKit. When the main thread had just made a window, for example for the menu of a link, the graphics thread laid it out and UIKit ended the app. The transaction now names the one context that it belongs to.
**Update:** `setCommittingContexts:` is not public; it is looked up before the call. Without it the old behaviour, with its rare crash, returns.

### 0076-the-page-goes-on-behind-the-clock
On an iPhone held upright what is scrolled away at the top of a page is still drawn behind the line with the clock, as in Safari, instead of ending at a hard edge.

**Why like this:** the view of the page, and with it every place that a finger, a menu or the page itself names, begins below the clock as before. Only what is drawn begins higher: the browser makes the surface that much taller and moves its layer up, and says how much with the origin of `VisualProperties::compositor_viewport_pixel_rect`, which is otherwise always zero. The compositor moves everything down by the same way (`LayerTreeImpl::RoomAbovePage`), lets the clip of the page grow upwards as patch 0045 does downwards, and corrects the points of touches and the ends of a selection. Chromium's own upper controls do not fit: they make the page itself shorter, and nothing is drawn above it. A header that is fixed to the upper edge stays below the clock. The interface says how high the line is (`goBehindClock:`) and lays its own blur over it.
**Update:** look for new uses of `ActiveTree().device_scale_factor()` with a point in `cc/input/input_handler.cc`, and for other senders of a viewport with an origin. Test: scroll a page; tap and long-press links near the upper edge and scroll an inner list there; select text and look at the handles; a picture of the tab has no empty line on top; turn the device, watch a video in full screen. Move a finger up and down without lifting it, so that the bar stops half way: the page has to reach the lower edge of the screen all the time.

### 0077-googles-sign-in-gets-the-real-name
Google refuses to sign people in ("This browser or app may not be secure") if a browser gives itself out as another one, as [its rules](https://support.google.com/accounts/answer/7675428) say. On `accounts.google.com` Solen now says what it is: Solen on an iPad or an iPhone, in the `User-Agent`, in the client hints and in `navigator.platform`.

**Why like this:** everywhere else Solen goes on as Chromium on a Mac or on Android (patch 0007), because websites answer "iPhone" and "iPad" with what they made for Safari, whose engine this is not. The name is chosen when a page is asked for and again at every redirect, since other websites send people to the sign-in and get them back that way. Chromium allows that change only at the start of a navigation; the request to the new address is put together later, so it is as good at a redirect.
**Update:** `NavigationRequest::SetIsOverridingUserAgent` and where `DidRedirectNavigation` is called. Test: sign in to Google on an iPad and on an iPhone, directly and through "Sign in with Google" of another website; look at `navigator.userAgent`, `navigator.userAgentData` and `navigator.platform` there, and on the page after it.

### 0078-storage-access-as-in-chrome
A website inside another one may ask for its cookies there (`document.requestStorageAccess()`). Solen gives websites these cookies anyway, so the request is granted without a question. Only where an extension blocks them does Solen ask, as Chrome does (`StorageAccessGrantPermissionContext`). The question names the website that wants its cookies, not the one around it, and the network service gets the pair of both before the website hears of it (`GrantStorageAccess`). In a private tab a frame has the cookies of the private session anyway, so the request is granted at once; a handle to other storage is refused, because it would lead to the storage of the other tabs. Upstream ends the process there, since it expects no storage key with a nonce (`DocumentStorageAccess`).
**Update:** test with a frame of another website that calls it, with and without an extension that sets `chrome.privacy.websites.thirdPartyCookiesAllowed`, also in a private tab.

### 0079-room-for-googles-first-row
Google's front page, signed out and in Turkish, needs 163 px for its links "Tümü" and "Görseller" and has 155 on a screen of 390 px, so the second one falls below the first. Chrome shows it the same way. On screens up to 401 px Solen makes the gaps between these links smaller.
**Update:** goes away when Google changes the page; look at `google.com/?hl=tr`, signed out, 375 and 390 px wide.

### 0080-pages-behind-back-and-forward
The interface shows the pages that Back and Forward lead to when the button is held, and goes to the chosen one (`pagesBehind:`, `goBy:`), as Chrome does on a computer.
**Update:** nothing special; `NavigationController` has had these methods for many years.

### 0081-connect-early
Two things that Chrome does and content_shell does not. The server of a page is connected as soon as the navigation begins, not only after everything before the request is done (`ShouldPreconnectNavigation`); not while an extension may block requests. And while an address is typed, the interface can have a server connected that will probably be asked next (`connectTo:`): the search engine, or a website that was visited before. Never for private tabs.
**Update:** compare with `ChromeContentBrowserClient::ShouldPreconnectNavigation` and `NavigationRequest`, which makes the same call.

### 0082-pages-in-processes-of-their-own
Pages live in processes of their own where iOS lets Solen have them, as in Chrome. A page that crashes or needs too much memory takes no other page with it, and each has room of its own. Everything that is not a page (graphics, network, sound, the services) stays in the app.

- **Start.** Chromium starts its processes with BrowserEngineKit, which needs a permission from Apple. Here the app's launcher starts them (`app/processes.m`) and hands them to the engine through `SolenSetHelpers`. In the process `ChildProcessHandleNewConnection` takes over as upstream wrote it, with a larger stack and an end when the app goes.
- **One or many.** The launcher decides at each start. Without the helper it passes `--single-process`, and everything is as before; so nothing may rely on one of the two.
- **Services** run in the app with many processes as well (`UtilityProcessHost`, `ContentClientInitializer`). The storage service gets no folder to itself (`GetSandboxedStorageServiceDataDirectory`): believing that it has a process of its own, it would make its restricted file layer the one of every SQLite database in the app, and then no website could store anything.
- **Scripts for proxies** run in the browser. With many processes no page has set V8 up there, so `proxy_resolver_v8.cc` does it.
- **Extensions.** Only the browser can ask the interface whether it serves extensions; pages hear it through `--solen-extensions`.
- **Picture in picture.** The page names its frame, or sends the surface of a software decoder, through `SolenFrames`. Once the window is there, the browser takes them only from the page in it.
- **iOS ended the process** of a page that nobody saw: it loads again when it is shown, as in Chrome. This also holds for the page in front if it has drawn nothing since the app came back.

**Why:** one process has one address space and one limit for all pages. **Update:** compare `child_process_launcher_helper_ios.mm` and `child_process_bridge.mm`. Search for new uses of `run_renderer_in_process()` and `kSingleProcess`, and try both ways.

### 0083-run-on-older-ios
Keep the iOS 16 deployment target while using newer features on systems that have them. Link BrowserEngineCore and BrowserEngineKit weakly (also v8/0007). Use `kevent64` before iOS 18.4. Chromium’s own extensions for processes are not built: they need 17.4 and a permission from Apple. The page view holds the keyboard’s delegate weakly, as `BETextInput` declares it; before, the view of every closed tab stayed in memory. PartitionAlloc reports the size of the pools it actually reserved, including the smaller ones from 0001.

Before 17.4 the page view answers UIKit’s synchronous text queries from its local copy of Blink’s field. It tracks UTF-16 positions, composed characters, marked text and corrections, and forwards selection and direction changes to the focused frame. Geometry uses the last selection edges supplied by Blink. UIKit presses use the same event builder as tvOS. The keyboard magnifier and separate sample buffer renderer start at 17.0. Older systems keep the handles and queue frames on the display layer.

Dawn checks BC texture support at runtime from 16.4. Camera diagnostics, video quality metrics and WebNN check the iOS versions of their APIs. Core ML compute plans require 17.4 and the newer graph operations require 18. Before 17.4 a menu at a point opens by the older, private name of the same method, and a field for a month shows the day too.
**Why:** a macOS availability check alone succeeds on every iOS version. **Update:** check the minimum build, weak imports, text entry, media and WebGPU as described in UPDATING.md.

### 0084-websites-as-apps
What a page and the engine have to know of installed websites (PWA); the list and the looks are in the interface (`ui/Sources/WebApps.swift`). `solen_web_apps_ios.*` reads the manifest with the rules of the page, decides like Chrome's `InstallableEvaluator` whether it can be installed, and sends `beforeinstallprompt`, `appinstalled` and what `window.launchQueue` hears. A tab that runs an app has a `SolenAppMode`: `display-mode`, `application-context` and the scope in which videos may play by themselves. `navigator.setAppBadge()` reaches the interface, also from a service worker. Periodic background sync, until now allowed for everybody, is allowed only for installed websites. `env(safe-area-inset-*)` tells a page how much of it lies under the line and the corners of iOS, through the same `SafeAreaInsetsHost` as on Android; an app that does not say `viewport-fit=cover` ends above the line.
**Why:** `components/webapps` does this for Chrome, but needs site engagement, segmentation and about thirty answers of Chrome. **Update:** compare with `installable_evaluator.cc`, `app_banner_manager.cc`, `launch_queue.cc` and `periodic_background_sync_permission_context.cc`.

### 0085-closed-tabs-free-their-view
`CALayerFrameSinkProvider` keeps every view in a map, by the number under which the compositor finds it. The map was strong, and a view is taken out of it only when it is freed, so the view of every closed tab stayed in memory with everything that UIKit had attached to it. Now the map is weak.
**Why:** the file is compiled with ARC, where a pointer in a map owns the object unless it says otherwise. **Update:** drop this if Chromium's map has become weak. To check, open and close many tabs and count the objects of `RenderWidgetUIView`.

## V8 (`engine/patches/v8`)

### 0001-shrink-ios-pointer-tables
Tables of external pointers reserve 32 MB each instead of much more, because of the small address space.
**Update:** if V8 adds another table, its reservation has to be looked at too.

### 0002-modern-wasm-exceptions-in-the-interpreter
V8's WebAssembly interpreter does not know the final version of exception handling (`try_table`, `throw_ref`). Programs made with new tools need it. The patch adds it, with tests.
**Why:** without Fast Mode the interpreter is the only way to run WebAssembly. **Update:** goes away when upstream has it.

### 0003-a-too-large-array-is-an-exception
Asking for an impossible amount of memory gives the script a `RangeError`, not a full heap, which would stop the page.

### 0004-faster-turkish-order-and-function-texts
A short way for comparing ASCII texts in Turkish and other languages that ICU treats slowly, and function texts that V8 can read without a call to the runtime.
**Update:** compare results with ICU for `i`, `I`, `h` and upper and lower case.

### 0005-run-compiled-code-that-the-app-signs
Fast Mode, the largest change (`--signed-code`). iOS runs a page of machine code only if it comes from a signed file, and never lets it be changed. The long comment in `src/codegen/signed-code.h` is the description of the design. In short:

- V8 writes code into ordinary memory as always. The app's signer makes a signed copy, the **twin**, at a constant distance. Only the twin runs.
- Signed instructions must not contain what changes: the garbage collector's constants are loaded from the writable half, and no address of the process may be in the instructions.
- Signing takes milliseconds, so it happens on other threads and in batches; functions go on in their old tier until then. Regular expressions start in the interpreter.
- An address where signed code was once can never be used for something else until the process ends. So dead code is found again when the same function is compiled again, and memory of dead functions is reused through fresh "homes".
- The code of a regular expression finds its own beginning relative to where it runs. It can be larger than the megabyte that one `adr` reaches (Microsoft Teams has such expressions), so that uses `kAdrFar`.
- `code-archive.*` keeps signed code between starts. That works only if the compilers write the same instructions each time; places where the order depended on addresses are fixed (`maglev-*`).
- WebAssembly has the same with its own rules in `src/wasm/signed-wasm-code.*`: a module is published as a whole, and jump tables read their targets from the writable half.
- The address space for all this lies inside V8's cage as long as the heaps keep enough of it (`SignedCode::AllocateArena`). Without an entitlement an iPhone gives an app about 6 GB, of which the cage takes most; nothing of 256 MB is free beside it, and a page with many WebAssembly modules ended the app. Where there is really no room, a new module is refused with an exception.

**Why:** iOS gives no JIT to apps. **Update:** the second large risk. Every new place in V8 that writes or patches code after it was made, stores the address of code, or puts an address into code has to be found. Search upstream's changes for `JitPage`, `WritableJitAllocation`, `CodePageMemoryModificationScope`, `FlushInstructionCache`, `RelocInfo` and `PatchingAssembler`. The patch runs in V8's own simulator and on Macs, so test with `V8 bench` before a whole engine is built.

### 0006-the-heap-fits-into-a-part-of-its-cage
V8's heap can live in a part of its 4 GiB cage; the rest may belong to iOS. The embedder gives the range with `v8::SetReservedCage()`. V8 put its read-only objects at the very beginning of the cage and had their addresses in its code ("static roots"). Solen builds with `v8_enable_static_roots=false`, and then this patch also turns off the rule that read-only objects are at the beginning.
**Why:** on iOS 26.0 to 26.3 the beginning of the only whole cage belongs to malloc. **Update:** search for new uses of `V8_CONTIGUOUS_COMPRESSED_RO_SPACE` and for code that takes an address below some limit in the cage for something special. Test d8 with a cage whose first part is taken.

### 0007-weak-link-browserenginekit
V8’s internal headers target adds BrowserEngineKit to the final link independently of Chromium. Make it optional as in src/0083 so dyld can start the process on iOS 16.
**Update:** check the framework load commands after linking. With the 16.0 deployment target V8 does not compile in BrowserEngineCore’s JIT write protection.

## What the app adds outside of the engine

| Part | What it does |
| --- | --- |
| `app/launcher.c` | The program iOS starts: a log that the user can reach, V8's and Chromium's switches, address space, starts that ended early (extensions and Fast Mode off), then the engine. |
| `app/processes.m`, `app/helper.m` | Processes for pages. iOS starts Solen's only extension, `SolenPage.appex`, as often as the app asks, and each time the engine runs in it as in a process of Chrome's. The launcher starts the first one and waits for its answer before the engine starts. No answer, no helper in the installation or no signed code in it although Fast Mode is on: everything runs in one process. `--solen-processes=one` in `solen-flags.txt` asks for that. |
| `app/common.c`, `app/box.m`, `app/objc.h` | What both programs need: faults in the log, the time zone, files and ports in messages, and iOS's interfaces declared by hand. |
| `app/signed_code.c` | Fast Mode tests direct execution separately in each eligible process. Otherwise it signs code. Reads the certificate only when it signs; the key never leaves the device. A page's process never sees it: it sends its code to the app and gets it back signed. It tries three ways to run it, because iOS may refuse some: a file without a name, a file with a name, a file of the app. The way that works is kept in `Library/Caches/solen-processes` for this version of Solen and iOS. |
| `app/tests/` | Starts, ends and breaks such processes on a simulator, with a small program in place of the engine (`.github/workflows/processes.yml`). What iOS makes of signed code only a device shows. |
| `app/sampler.c` | Measures which code is busy. Only when asked for. |
| `app/package.py` | Packs engine, launcher and interface into an `.ipa`. With `--all` it also builds a TrollStore `.tipa` and rootful and rootless `.deb` packages. Only those three request direct execution. `tools/macho.py` signs the app and helper with XML and DER entitlements. Only the Debian packages use `uicache` and the local notification flag. Writes the file with the English words, without which the engine ends at the start on a phone in English. |
| `ui/` | The whole interface. It knows the engine only through `solen_ui_api.h`. |
| `engine/args.gn`, `engine/release.gn` | Build settings, with the reasons as comments. |
