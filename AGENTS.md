# For agents and new contributors

Read this first, then [HOW-IT-WORKS.md](HOW-IT-WORKS.md). Before you touch the engine, read the sections of the patches concerned in [docs/CHANGES.md](docs/CHANGES.md).

If there is a `HANDOFF.md` in this folder, it holds private notes of the maintainer about the state of the work. Read it too, never commit it, and do not quote it in public.

## Where things are

| Task | Place |
| --- | --- |
| Something in the interface | `ui/Sources/*.swift`; texts in English in the code, the other languages in `ui/*.lproj` |
| Something between interface and engine | `solen_ui_api.h` (in the patches), `solen_tabs_ios.mm`, then `Browser.swift` and `Model.swift` |
| An API of extensions | `solen/extensions/api/*.json`, `ExtensionCalls.swift`, `ExtensionMore.swift` |
| The engine | a patch in `engine/patches/src` or `engine/patches/v8` |
| Switches of V8 and Chromium, start, log | `app/launcher.c` |
| Processes for pages | `app/processes.m` (app), `app/helper.m` (the process), patch `src/0082`, `app/tests` |
| Fast Mode | `app/signed_code.c`, patch `v8/0005`, `ui/Sources/FastMode.swift` |
| Build | `engine/build_round.sh`, `.github/workflows` |

## Rules

- **Causes, not symptoms.** No limits, delays or retries that hide a fault. Find the mechanism and replace it. If something is impossible on iOS, say so in the interface and in the README.
- **As in Chrome.** For websites and extensions the right behaviour is Chrome's. Look it up in Chromium's source, do not guess.
- **Nothing may grow with use:** memory, address space, files. Measure after an hour, not after a start.
- **Smallest change** that does it. In files of others mark it with a comment that begins with `Solen:` and says why.
- **Documents belong to the change.** A changed patch changes its section in `docs/CHANGES.md` in the same commit; run `python3 tools/docs.py`, which also writes `docs/FILES.md`. GitHub checks it.
- **A new text of the interface** gets its translation in every `ui/*.lproj` in the same commit. Write what someone who speaks the language would expect at that place, short and natural, not the English sentence word by word; use Apple's words for what iOS itself has. `tools/docs.py --check` finds texts that are missing.
- Code, comments, documents and commit messages are in English. Commits are signed by their author and have no lines about tools or co-authoring tools.
- The repository is public: no logs, names, addresses, device identifiers, certificates or keys.
- The signing key of Fast Mode never leaves the device, is never written to a file or a log, and signs only code that Solen made.
- Everything Solen adds is under the licence in [LICENSE](LICENSE), with the permissions in [NOTICE.md](NOTICE.md). Do not add code whose licence does not fit, and name its origin.

## Commands

```bash
source tools/env.sh                                   # always first: sets the language of the tools
python3 engine/patches.py apply chromium/src          # patches onto clean sources
python3 tools/docs.py                                 # documents after a change of patches
python3 tools/docs.py --check
gh workflow run ui.yml --ref BRANCH                   # interface, a few minutes
gh workflow run ui.yml --ref BRANCH -f tests=all      # touches all of it on simulators; or names from ui/demo/Tests.swift
gh workflow run engine.yml --ref BRANCH -f resume_run=RUN -f resume_artifact=partial-1
app/package.py path/to/content_shell.app Solen.ipa path/to/SolenUI.framework
```

A run that failed leaves nothing to resume from; go on from the last good one. A run that changed a header used everywhere takes hours even when resumed.

To change a patch: apply all patches up to it in `chromium/src`, edit there, and write the difference back into the same patch. Then check that all of them still apply to clean sources, in order.

## Mistakes that were made before

- **Turkish locale:** `[a-z]` does not match `i`, and Chromium's tools fail in strange ways. `tools/env.sh` sets `C.UTF-8`.
- **An environment variable `TARGET`** stops Chromium's build scripts.
- **A method without a body upstream is not reported** when Solen forgets to answer it. See the table in [docs/UPDATING.md](docs/UPDATING.md).
- **One process or many:** the launcher decides at each start, and both must work. In one process `ReportBadMessage`, `CHECK` in the renderer and `exit` end every tab, and a "process id" says nothing about who asks. With many, a page shares no memory, setting or file with the app.
- **Main thread:** in one process all pages share Blink's main thread. A dialog or a file read that waits there stops everything.
- **The line with the clock** belongs to iOS: a button there gets no taps. `scrollViewShouldScrollToTop` does.
- **A large text in one SwiftUI `Text`** freezes the app for minutes. Use a list.
- **Setting an optional property of an Objective-C protocol** is not possible from Swift; use `setValue(_:forKey:)`.
- **Order of the start:** V8's cage first, then PartitionAlloc, then everything else.
- **Signed code:** an address that was used once is lost until the process ends. Whatever maps code again and again fills the address space.
- **Signed code and the disk:** `fsync` a file before it is mapped as code. Up to A14 and M1 the kernel panics when it has to write a page that runs (`attempt to map verified executable page`); newer devices do not show the mistake.
- **Measuring:** close other tabs, wait until the device is cool, restart between comparisons, and measure three times.
- **Attached developer tools change what is measured,** and some websites notice them.

## Before you say that it is done

Say what you tested and what you did not. Test the thing itself on a device, not only that it compiles; also after a restart, in a private tab, in split view and with an extension. Then the table in [docs/UPDATING.md](docs/UPDATING.md) for whatever you touched.
