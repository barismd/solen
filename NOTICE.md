# Copyright and licence of Solen

Copyright © 2026 the Solen contributors. All rights in Solen belong to them; each contributor keeps the rights in their own work and gives it under the terms below.

Solen is free software: you can redistribute it and/or modify it under the terms of the **GNU General Public License**, version 3 or (at your option) any later version, as published by the Free Software Foundation, together with the additional permissions below. It is distributed in the hope that it will be useful, but **without any warranty**, without even the implied warranty of merchantability or fitness for a particular purpose. The text of the licence is in [LICENSE](LICENSE).

`SPDX-License-Identifier: GPL-3.0-or-later`

## What this means

- **Whoever distributes Solen, a changed Solen, or a program that contains or builds on any part of its code, has to give everyone who gets it the complete source code under this same licence.** That holds for the interface, the launcher, the tools, and all changes and additions to the engine. No part of it may be distributed closed source.
- **A separate work may have any licence, closed source included.** It is separate if it neither contains nor changes nor builds on Solen's code and is not made to be one program with it: a website, an extension for browsers, a server, another app that is merely delivered beside Solen.
- Using Solen, also at work, and changing it for yourself needs nothing of this.

Where this summary and the licence differ, the licence counts.

## Additional permissions under section 7 of the GPL, version 3

1. *The engine.* You may combine Solen with Chromium and the libraries that Chromium contains, in original or changed form, and distribute the result, although some of them have terms of their own. Those terms go on applying to those parts, and the GPL to all others. For the source code of the engine it is enough to name the version of Chromium and to give all changes to it, as long as that version can be had from the Chromium project without charge; if not, you have to provide it.
2. *App stores and signing.* You may distribute Solen through an app store or in a form that has to be signed for a device, although the terms of the store or of the maker of the device limit what users may do with that copy, as long as everyone who gets it can also get the complete source code under this licence and is told where.

Whoever changes Solen may pass these permissions on with the changes, or leave them out.

## Parts by others

- **Chromium** is not in this repository. `engine/` holds its version and Solen's changes as patches. The lines of Chromium that the patches quote stay under Chromium's own licence, © The Chromium Authors:

  > Redistribution and use in source and binary forms, with or without modification, are permitted provided that the following conditions are met: Redistributions of source code must retain the above copyright notice, this list of conditions and the following disclaimer. Redistributions in binary form must reproduce the above copyright notice, this list of conditions and the following disclaimer in the documentation and/or other materials provided with the distribution. Neither the name of Google LLC nor the names of its contributors may be used to endorse or promote products derived from this software without specific prior written permission. THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT OWNER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.

  If a patch changes a file whose licence asks that changes stay under it, the change to that file is under that licence, too.
- **The libraries in the engine** have licences of their own. The build collects them into the file `Licenses.txt`, which every app contains and shows under Settings, Licences.
- **Roboto** (`ui/Fonts`), © 2011 The Roboto Project Authors, comes from [Google Fonts](https://github.com/google/fonts/tree/main/ofl/roboto) and is under the SIL Open Font License 1.1, whose text lies beside it and is shown in the app.
- Chromium and Google Chrome are trademarks of Google LLC; Solen is neither made nor endorsed by Google.

## Contributing

By sending a change you state that you have the right to give it, and you give it under the terms above.
