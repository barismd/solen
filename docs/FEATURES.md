# What Solen does

- **Tabs** in a strip on iPad and at the bottom on iPhone, groups, an overview, pinned tabs, two pages side by side with an address bar each (iPad, and the inner display of a folding iPhone held sideways), links that can be dragged onto a half of the page or between the tabs (iPad), full screen for any page, a bar that makes room while you scroll and comes back with a tap on it, back and forward with a swipe from the edge, reload by pulling the page down. Hold Back or Forward for the pages behind them, Tabs for new, private and recently closed tabs, the address to copy, share or paste.
- **Typing an address** finds the website you visit most first, and a tab that is open already instead of opening it twice. Solen connects to it while you still type.
- **Private tabs** in a session of their own: their cookies, storage and caches are kept apart from everything else and deleted with the last private tab. The app switcher shows a cover instead of them.
- **Extensions** of the Chrome Web Store, or from a file: manifest versions 2 and 3, content blockers, user scripts, popups, side panels, developer tools. Each works in private tabs only if you allow it.
- **Websites** can use what the engine offers, as far as iOS has it: WebGPU, WebAssembly with threads, notifications and push (while Solen is awake; iOS puts it to sleep in the background unless it plays sound, then they come when you return), picture in picture, files and folders, camera, sensors, printing. You are asked first.
- Downloads that go on in the background, a reader, translation on the device, reading list, bookmarks, passwords behind Face ID, passkeys of an iPhone, iPad or Android device nearby, developer tools, PDF export.
- **Pages in processes of their own**, inside LiveContainer too. One that crashes or needs too much memory can be loaded again while the others go on. Where iOS gives Solen no second process, all pages share one.
- **In your language:** English, Spanish, Portuguese, French, Italian, German, Dutch, Turkish, Vietnamese, Russian, Arabic, Chinese (Simplified and Traditional) and Japanese.

## Notifications

Notifications of websites come at once while Solen is open or has just been left. Some time after that iOS stops the app, and they come when you open it again: Apple's own way of waking an app is not open to sideloaded ones. What you have not read waits in a list; a bell in the bar shows that there is something.

## Websites as apps

A website with a manifest can be installed, from its own button or with "Add to Home Screen" in the menu. It then opens without tabs and address bar, in the colours and the direction that it asks for, keeps its own place in the overview and in the list "Apps", and takes the links that belong to it, as in Chrome on Android. A page outside of the app gets a narrow bar with its address and the way back. Swipe from the left edge on the first page to see your tabs.

What iOS keeps for itself: the icon is put on the Home Screen by a profile that you allow in Settings, and only you can remove it there. The number on an app is shown inside Solen, not on that icon. All apps share Solen's one window, and other apps cannot share files with a website.

## What is missing

Passkeys that are on the same device, for which Apple approves browsers one by one (those of another device work: its camera reads a code), USB, serial ports and other devices of that kind, which iOS does not give to apps, and Google's sync and language models.

## Speed without a compiler from Apple

iOS lets only its own browser turn JavaScript into machine code while it runs. Solen therefore has two modes:

- **Normal:** V8 interprets. Pages work; heavy web apps are slow.
- **Fast Mode:** V8 compiles JavaScript to machine code, and Solen signs each piece of code on the device, with your own developer certificate, before iOS runs it. The key stays in the device's keychain and signs nothing but this code. You choose the certificate as a file, or Solen asks SideStore or BariStore (1.7.6 or newer) for it; inside LiveContainer it uses LiveContainer's.

The packages for TrollStore and jailbreaks need no certificate. Solen asks iOS for the permission at each start, tries it with a small function, and turns Fast Mode on by itself when it works.

## Inside LiveContainer

Solen takes none of your three app slots there. Hold Solen in LiveContainer's list, open its settings and turn on **Fix Local Notifications**, or notifications of websites do not show.

In LiveContainer's multitasking windows a hardware keyboard [does not work](https://github.com/LiveContainer/LiveContainer/issues/524); open Solen without them to type on one. On an iPhone Duo leave **Spoof SDK Version** on in the same settings: iOS gives the whole large screen only to apps built for it.

## More memory for heavy pages

Sign the app with the entitlement *Increased Memory Limit*, if your tool offers it. Inside LiveContainer, LiveContainer needs it.
