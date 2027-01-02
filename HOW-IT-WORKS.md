# How Solen works

Solen is Chromium's engine with an interface of its own, made into one iOS app. This page explains the principle. Every single change is described in [docs/CHANGES.md](docs/CHANGES.md).

## Three parts

```
 app/       launcher    what iOS starts; prepares memory and switches, signs compiled code
   |
 engine/    Chromium    Blink, V8, network, graphics, media, extensions (patches on Google's source)
   |  solen_ui_api.h    the only thing both sides know
 ui/        interface   Swift: tabs, address bar, menus, settings, extension buttons
```

`brand/` has the logo and the script that draws the icons, `tools/` settings and helpers for the scripts, `ui/demo/` shows the interface in a simulator without the engine.

The parts are built apart from each other. The interface takes minutes, the engine hours, and `app/package.py` puts them together on any computer.

## What iOS makes different

| On a computer | On iOS | What Solen does |
| --- | --- | --- |
| Each website has a process | An app has one process, but iOS starts its extensions in others | Pages run in processes of their own, which are copies of one small extension. Where the installation has no room for it, everything runs in one; then what would end a process ends only the request, the script or the page. |
| V8 compiles JavaScript to machine code | Execution depends on installation permissions | Normal: V8 interprets. Fast Mode: see below. |
| 128 TB of address space | A few GiB split between free regions | Each process reserves space for V8 first, then the allocator. The tables are smaller. |
| Graphics at any time | None in the background | Pages are hidden before the app leaves the screen. Video in picture in picture goes directly from the decoder to iOS. |
| Apps go on in the background | iOS freezes them after seconds | Sound, downloads and extensions with permission keep the app awake. Nothing else does. |
| Push service of the browser maker | Only for paid accounts | A connection to Mozilla's push server while Solen runs. |

## Starting on iOS 16 and later

The app and each page process ask the kernel which addresses are free. V8 stores only the lower 32 bits of a pointer. Its heap must fit between two consecutive multiples of 4 GiB, but it can start partway through that interval. Solen builds V8 without fixed addresses for its read-only objects. PartitionAlloc reserves the largest usable part for V8 before taking its own two pools.

These are examples calculated for a process without extra memory permissions. They assume the usual system mappings. The actual ranges appear in the log under `addresses`.

| System | Device RAM | Example V8 start | Size |
| --- | --- | --- | --- |
| 16 | Up to 3 GB | `0x140000000` | 1 GiB |
| 16 | Over 3 GB | `0x300000000` | 3.375 GiB |
| 17, 18 and early 26 | Up to 3 GB | `0x140000000` | 1 GiB |
| 17, 18 and early 26 | Over 3 GB | `0x320000000` | 3.5 GiB |
| Any version with enough aligned space | Varies | A multiple of 4 GiB | 4 GiB |

On a small map each pool can shrink to 256 MiB. Fast Mode also needs space for code and may be unavailable. Free addresses say nothing about how much physical memory iOS allows a process to use.

Before iOS 17.4, UIKit asks for text and selection synchronously through `UITextInput`. The page can run in another process. Solen answers from the latest text plus edits that the keyboard has made since, then checks against the page after those edits arrive. Newer systems use BrowserEngineKit for keyboard interaction.

## Fast Mode

With ordinary sideloading, iOS runs machine code only from a signed file. Developers may sign code for their own devices, and a sideloaded app is signed like that anyway. In Fast Mode V8 compiles as in Chrome. The app makes a small library of the finished code, signs it with your certificate on the device, and maps it. V8 keeps a writable copy for the garbage collector and runs the signed one. Code is signed in batches while the page goes on in the interpreter, and it is kept for the next start. Before iOS hears that a file is code, the file is on the disk: otherwise iOS writes it while the code already runs, and up to A14 and M1 that restarts the device. The key stays in the Keychain and signs nothing but this code. Processes of pages never see it: they ask the app to sign.

The TrollStore and jailbreak packages offer a third way beside interpreting and signing. When iOS grants the no-sandbox entitlement, the launcher and each page process start a child to try a function that returns 42. A failed trial leaves the interpreter available. With permission, Solen copies V8’s code into fresh writable pages at the requested addresses, flushes the instruction cache and makes the pages read-only and executable. This path uses neither the certificate nor the signed library archive.

## Extensions

Chromium's own extension system runs in the engine: manifests, permissions, content scripts, service workers, blocking of requests. The part that belongs to Chrome's windows is Solen's: a call such as `chrome.tabs.create` is checked by the engine and then answered by the Swift interface. Pages that open in a window on a computer open in a tab. They may go on in the background if you allow it.

## The interface

One window for everything, because one engine serves all pages. `Model.swift` knows the tabs, `BrowserController.swift` places page and bars. Some things that are not obvious:

- **Two pages side by side** are two tabs that know each other as partners. They stay a pair while another tab is shown, and are one entry in the strip and one card in the overview. Whether two pages fit is one question, `fitsTwo`.
- **The bar leaves with the page:** Chromium decides how much of it is there, as on Android, and tells the interface. On iPad its small form lies on the line with the clock. iOS keeps taps there for itself and tells only scroll views, so an empty scroll view takes them.
- **A tab without a page** is normal: it sleeps when memory is short, and after a start each tab gets its page when it is first shown. Where Back and Forward lead is kept in the meantime, see `Pasts.swift`.
- **Moving cards in the overview** does not use drag and drop of the system: a card is lifted after a short press, the others make room at once, and only letting go changes the order of the tabs.
- **The reader** is an element in the page itself. It ends with the page and is there again when you come back to it.

## Private tabs

They run in the same engine as other tabs, but everything they store has a secret mark of this private session, and the engine finds only what has the same mark. So they know nothing of your other tabs. When the last one is closed, everything with the mark is deleted. Extensions see private tabs only if you allow it for each one.

## Passwords and passkeys

Passwords are kept by iOS on this device, and iOS asks for Face ID, Touch ID or the passcode.

Passkeys stay where they are: in iCloud Keychain, or on an Android device. Only browsers that Apple approves may use those of the device they run on, so Solen asks another one, the same way as Chrome on a computer. It shows a code, the camera of the other device reads it, and that device asks its owner and signs. A Bluetooth signal proves that both are in the same place. The answer comes over a server on the internet, encrypted with a secret from the code, so the server cannot read it.

## What Solen changes in Chromium

- **Start and memory:** order of the large areas, smaller tables, a page that needs too much is stopped alone.
- **Display:** pages in an ordinary view, the bar that follows the finger, pickers, keyboard, printing.
- **Media:** hardware decoding, picture in picture, sound in the background.
- **What the example browser lacks:** tabs, downloads, permissions, dialogs, notifications, push, sharing, files.
- **Extensions:** the owner that they have in Chrome.
- **V8:** signed code, newer WebAssembly in the interpreter.

## Updates of the engine

Solen follows Chromium by moving its patches to a new version. [docs/UPDATING.md](docs/UPDATING.md) says how, and what to test.
