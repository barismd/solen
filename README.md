<p align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="brand/solen-dark.svg"><img src="brand/solen-light.svg" width="112" alt="Solen"></picture></p>

<h1 align="center">Solen</h1>

<p align="center"><b>The real Chromium on iPhone and iPad:</b><br>
Blink and V8, and an interface made for iOS.</p>

<p align="center"><a href="https://barismd.github.io/solen/">Website</a> ·
<a href="#install">Install</a> ·
<a href="#benchmarks">Benchmarks</a> ·
<a href="HOW-IT-WORKS.md">How it works</a> ·
<a href="#building">Building</a> ·
<a href="#thanks-to">Thanks to</a></p>

<p align="center"><a href="https://buymeacoffee.com/barismd"><img src="https://img.shields.io/badge/Buy%20me%20a%20coffee-FFDD00?style=for-the-badge&logo=buymeacoffee&logoColor=black" height="34" alt="Buy me a coffee"></a>
<a href="https://github.com/sponsors/barismd"><img src="https://img.shields.io/badge/Sponsor-EA4AAA?style=for-the-badge&logo=githubsponsors&logoColor=white" height="34" alt="Sponsor on GitHub"></a><br>
<sub>Solen is free, without ads and without tracking. If it helps you, you can support it here.</sub></p>

<p align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/iphone-1-blink-dark.jpg"><img src="docs/images/iphone-1-blink.jpg" width="31%" alt="Blink on Wikipedia"></picture>
<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/iphone-2-store-dark.jpg"><img src="docs/images/iphone-2-store.jpg" width="31%" alt="uBlock Origin Lite in the Chrome Web Store"></picture>
<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/iphone-3-github-dark.jpg"><img src="docs/images/iphone-3-github.jpg" width="31%" alt="Chromium on GitHub"></picture></p>

## Install

<p><a href="https://barismd.github.io/solen/#baristore"><img src="https://img.shields.io/badge/Add%20to%20BariStore-33505F?style=for-the-badge" height="40" alt="Add to BariStore"></a>
<a href="https://altdirect.app/?url=https://raw.githubusercontent.com/barismd/BariStore/altsource/apps.json"><img src="https://img.shields.io/badge/SideStore%2C%20AltStore%20and%20others-1C7ED6?style=for-the-badge" height="40" alt="Add to SideStore, AltStore and others"></a>
<a href="https://github.com/barismd/solen/releases/latest/download/Solen.ipa"><img src="https://img.shields.io/badge/Download%20IPA-555555?style=for-the-badge" height="40" alt="Download the IPA"></a></p>

In [LiveContainer](https://github.com/LiveContainer/LiveContainer), turn on **Fix Local Notifications** in Solen's app settings after you install it, or notifications of websites do not show.

All four packages target **iOS 16 or newer on iPhone 8 or newer**, or **iPadOS 16 or newer on an iPad with an A11 or newer chip**. This includes iPads with M-series chips. Older iPads with A9, A10 or A10X chips are outside the supported range even if they run iPadOS 16. The older systems still need testing on hardware.

Every [release](https://github.com/barismd/solen/releases/latest) has these files:

| File | Installation |
| --- | --- |
| `Solen.ipa` | Sign with your Apple account or use LiveContainer. Fast Mode uses your certificate. |
| `Solen.tipa` | For devices on a version of iOS or iPadOS that both Solen and TrollStore support. |
| `Solen-rootful.deb` | For a compatible rootful jailbreak. Installs in `/Applications`. |
| `Solen-rootless.deb` | For a compatible rootless jailbreak with `/var/jb`. |

The last three packages request broad permissions, including running outside the app sandbox. They try Fast Mode automatically without a certificate. If the system denies execution, Solen uses the interpreter. Building a package does not establish that a compatible jailbreak exists.

## Benchmarks

Solen is ahead of Safari in **Speedometer 3.1**, which measures how fast real web apps answer. In the other four Safari is ahead.

| Benchmark | Solen | Safari |
| --- | ---: | ---: |
| [Speedometer 3.1](https://browserbench.org/Speedometer3.1/) | **36.5** | 31.3 |
| [MotionMark 1.3.1](https://browserbench.org/MotionMark1.3.1/) | 4,625 | **5,921** |
| [JetStream 3](https://browserbench.org/JetStream3.0/) | 228.5 | **272.8** |
| [Octane 2.0](https://chromium.github.io/octane/) | 80,512 | **89,022** |
| [Kraken 1.1](https://mozilla.github.io/krakenbenchmark.mozilla.org/kraken-1.1/driver.html) (ms, less is better) | 412 | **356** |

iPad (A16) with iPadOS 27.3.1, Solen inside LiveContainer with Fast Mode on, medians. [All runs, parts and conditions](docs/BENCHMARKS.md).

## What it does

- **Extensions** of the Chrome Web Store, also in private tabs if you allow it
- **Tabs** in groups, private tabs, two pages side by side
- **The modern web:** WebGPU, WebAssembly with threads, notifications, picture in picture, files, camera
- **Pages in processes of their own:** one that crashes or needs too much memory does not take the others with it
- **Websites as apps:** installed from the page, without tabs and address bar, with their own icon
- **Fast Mode** runs JavaScript as machine code compiled on the device
- Background downloads, reader, translation, passwords behind Face ID, developer tools
- 14 languages

[Everything in detail, and what is missing](docs/FEATURES.md)

## Building

The engine needs a Mac with Xcode, a few hundred gigabytes and many hours. GitHub's Macs can do it in a fork, under *Actions*:

1. **Engine** builds Chromium with the patches, in rounds of up to six hours. A later run can go on from an earlier one (`resume_run`) and then takes about half an hour. **Engine release** builds from the beginning on several Macs at once.
2. **Interface** builds the interface in a few minutes, and with `pictures` takes screenshots of it on simulators. With `tests` it opens and touches every part of it there, as an iPhone and as an iPad (over an hour).
3. Put both together on Linux or a Mac:

   ```
   app/package.py path/to/content_shell.app Solen.ipa path/to/SolenUI.framework
   ```

   Add `--all` to build all four packages. This needs the compiler that Chromium brings along (`chromium/src/third_party/llvm-build`).
4. Install `Solen.ipa` with a tool that signs apps with your Apple account.

**Check patches** compiles only the files that the patches touch.

## Documents

| File | For |
| --- | --- |
| [HOW-IT-WORKS.md](HOW-IT-WORKS.md) | The principle, in a few minutes |
| [docs/FEATURES.md](docs/FEATURES.md) | What Solen does in detail, its two modes, and what is missing |
| [docs/BENCHMARKS.md](docs/BENCHMARKS.md) | All measurements beside Safari's, with their parts and conditions |
| [docs/CHANGES.md](docs/CHANGES.md) | Every change to Chromium and V8, with its reason |
| [docs/FILES.md](docs/FILES.md) | Every changed file, and by which patch |
| [docs/UPDATING.md](docs/UPDATING.md) | Moving to a new version of Chromium, and what to test |
| [AGENTS.md](AGENTS.md) | Rules, commands and known mistakes for whoever works on Solen |

## Thanks to

- [The Chromium Authors](https://www.chromium.org) for Blink, V8 and everything around them, and for the experimental port to iOS that Solen started from.
- [LiveContainer](https://github.com/LiveContainer/LiveContainer), in which Solen runs beside other apps, for its certificate, which Fast Mode can use.
- [SideStore](https://github.com/SideStore/SideStore) and [AltStore](https://github.com/altstoreio/AltStore) for sideloading that anyone can do, and for the format of sources that Solen is offered in.
- [AltDirect](https://github.com/StikDebug/altdirect) for one link that opens a source in every store.
- [The Roboto Project](https://github.com/google/fonts/tree/main/ofl/roboto) for the font that websites expect.
- [Speedometer, MotionMark and JetStream](https://browserbench.org), whose authors, from several browsers, let everyone measure the same thing.
- [pymobiledevice3](https://github.com/doronz88/pymobiledevice3) and [XcodeGen](https://github.com/yonaskolb/XcodeGen), with which Solen is tested on devices and simulators.

## Licence

Solen belongs to its contributors and is free software under the [GNU General Public License](LICENSE), version 3 or later. In short: you may use, change and share it, but whoever distributes Solen or anything that contains or builds on its code has to give the complete source code under the same licence. [NOTICE.md](NOTICE.md) says it exactly, with the permissions for the engine and for app stores, and names the parts by others. Chromium keeps its own licence.

Solen is neither made nor endorsed by Google or Apple.
