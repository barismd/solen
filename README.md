# Solen

An iPhone and iPad browser built on the real Chromium (Blink) engine that does not need JIT. Early stage: there is no installable browser yet.

- `probe/`: a small test app that measures memory, address space and helper process limits on a device.
- `engine/`: the Chromium version, build settings and the script for one build round.
- `.github/workflows/engine.yml`: builds the engine on GitHub's Macs (started by hand).
