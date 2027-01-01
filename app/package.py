#!/usr/bin/env python3
"""Turns the engine build into Solen.ipa, on Linux or a Mac.   usage: app/package.py path/to/content_shell.app Solen.ipa [path/to/SolenUI.framework]
The icon comes from the folder Icon beside SolenUI.framework (ui/build.sh)."""
import pathlib, plistlib, re, shutil, struct, subprocess, sys, tempfile, zipfile
HERE = pathlib.Path(__file__).resolve().parent; ROOT = HERE.parent
sys.path.insert(0, str(ROOT / "tools"))
import macho
LLVM = ROOT / "chromium/src/third_party/llvm-build/Release+Asserts/bin"
VERSION = "0.6.1"; ENGINE = (ROOT / "engine/VERSION").read_text().strip(); BID = "com.solen.browser"; MIN = "27.0"
FW = "content_shell_framework"; UNUSED = "TestTraceProcessor"
KEEP = ("Info.plist", "PkgInfo", "Assets.car", "icudtl.dat", "content_shell.pak", "Frameworks")
OPTIONAL = ("locales", "Licenses.txt")
# The extensions need Apple's browser entitlement; the rest is test data.
DROP = {"content_shell", "Extensions", "net", "Ahem.ttf", "ChromiumAATTest.ttf"}
# A bonus where the installer can get it; the engine has to start without it.
ENTITLEMENTS = {"com.apple.developer.kernel.increased-memory-limit": True, "get-task-allow": True}
LANGUAGES = ["en"] + sorted(d.stem for d in (ROOT / "ui").glob("*.lproj"))
# iOS ends an app that touches one of these without a sentence for its question. The other languages are in ui/*.lproj/InfoPlist.strings.
USAGE = {
    "NSBluetoothAlwaysUsageDescription": "Another device nearby can sign you in with its passkey. Websites you allow can connect to Bluetooth devices.",
    "NSCameraUsageDescription": "Websites you allow can use the camera.",
    "NSFaceIDUsageDescription": "Protects your saved data.",
    "NSLocalNetworkUsageDescription": "Websites you allow can reach devices on your network.",
    "NSLocationWhenInUseUsageDescription": "Websites you allow can see where you are.",
    "NSMicrophoneUsageDescription": "Websites you allow can use the microphone.",
    "NSPhotoLibraryAddUsageDescription": "Pictures you save from websites go to your photos.",
    "NSPhotoLibraryUsageDescription": "You can upload your photos to websites.",
}
START_PAGE = "about:blank"  # The interface shows its own start page.
SYSTEM = {
    "/usr/lib/libSystem.B.dylib": "atoi getenv backtrace signal setenv unsetenv pthread_mutex_lock pthread_mutex_unlock snprintf dprintf rename open dup2 pwrite close usleep lseek ftruncate read sysctlbyname os_proc_available_memory clock_gettime_nsec_np pthread_create pthread_detach pthread_join pthread_from_mach_thread_np pthread_getname_np pthread_get_qos_class_np pthread_override_qos_class_start_np task_threads thread_suspend thread_resume thread_get_state memcmp strstr strlen strncmp dlsym mach_task_self_ mach_vm_region memset bzero memcpy __stack_chk_fail __stack_chk_guard _dyld_image_count _dyld_get_image_header _dyld_get_image_name __error fcntl free malloc mkdir mmap munmap unlink write",
    "/usr/lib/libobjc.A.dylib": "objc_msgSend sel_registerName objc_getClass objc_release objc_autoreleasePoolPush objc_autoreleasePoolPop",
    "/System/Library/Frameworks/Foundation.framework/Foundation": "NSSetUncaughtExceptionHandler",
    "/System/Library/Frameworks/Metal.framework/Metal": "MTLCreateSystemDefaultDevice",
}
def run(*a): return subprocess.run([str(x) for x in a], check=True, capture_output=True, text=True).stdout
def launcher(tmp, engine, out, sdk):
    objects = [tmp / f"{n}.o" for n in ("launcher", "signed_code", "sampler")]
    for o in objects: run(LLVM / "clang", "-target", f"arm64-apple-ios{MIN}", "-ffreestanding", "-nostdlibinc", "-Wno-incompatible-sysroot", "-Os", "-Wall", "-Werror",
        f'-DVERSION="{VERSION} engine {ENGINE}"', f'-DSTART_PAGE="{START_PAGE}"', "-c", HERE / f"{o.stem}.c", "-o", o)
    stubs = []
    for i, (name, symbols) in enumerate(SYSTEM.items()):
        stubs.append(tmp / f"{i}.tbd")
        stubs[-1].write_text(f"--- !tapi-tbd\ntbd-version: 4\ntargets: [ arm64-ios ]\ninstall-name: '{name}'\nexports:\n  - targets: [ arm64-ios ]\n    symbols: [ {', '.join('_' + s for s in symbols.split())} ]\n...\n")
    run(LLVM / "ld64.lld", "-arch", "arm64", "-platform_version", "ios", MIN, sdk, "-adhoc_codesign", "-fixup_chains", "-dead_strip", "-rpath", "@executable_path/Frameworks", "-o", out, *objects, engine, *stubs)
def words(file):
    """The texts of one of Chromium's .pak files, by their numbers."""
    data = file.read_bytes(); version, encoding, count, aliases = struct.unpack_from("<IB3xHH", data)
    assert (version, encoding) == (5, 1), f"{file.name}: another format"
    entries = [struct.unpack_from("<HI", data, 12 + 6 * i) for i in range(count + 1)]
    found = {n: data[at:entries[i + 1][1]] for i, (n, at) in enumerate(entries[:-1])}
    return found | {n: found[entries[i][0]] for n, i in (struct.unpack_from("<HH", data, 12 + 6 * (count + 1) + 4 * k) for k in range(aliases))}
def english(app):
    """The engine looks for a file with the words of the phone's language. It had none for English, asked iOS for the path "" and ended at the start."""
    numbers = sorted(words(app / "locales/de.pak")); every = words(app / "content_shell.pak"); texts = [every[n] for n in numbers] + [b""]
    at = 12 + 6 * len(texts); table = b""
    for n, one in zip(numbers + [0], texts): table += struct.pack("<HI", n, at); at += len(one)
    (app / "locales/en.pak").write_bytes(struct.pack("<IB3xHH", 5, 1, len(numbers), 0) + table + b"".join(texts))
def main(source, ipa, ui=None):
    source = pathlib.Path(source); extra = {p.name for p in source.iterdir()} - set(KEEP + OPTIONAL) - DROP
    assert not extra, f"new files in the engine build, decide what to do with them: {extra}"
    with tempfile.TemporaryDirectory() as tmp:
        tmp = pathlib.Path(tmp); app = tmp / "Payload/Solen.app"; app.mkdir(parents=True)
        # Always copies: the build may hard-link these files to its own sources.
        for n in KEEP + tuple(n for n in OPTIONAL if (source / n).exists()): (shutil.copytree if (source / n).is_dir() else shutil.copyfile)(source / n, app / n)
        english(app)
        folder = app / f"Frameworks/{FW}.framework"; engine = folder / FW
        # An unpatched engine stops before main(), without a log. This text comes from engine/patches/src/0002.
        assert b"--wasm-max-mem-pages=8192" in engine.read_bytes(), "this engine was built without our patches"
        assert f"(from {UNUSED})" not in run(LLVM / "llvm-nm", "-m", "-u", engine), f"{UNUSED} is needed after all"
        shutil.rmtree(app / f"Frameworks/{UNUSED}.framework"); macho.make_optional(engine, UNUSED)
        run(LLVM / "llvm-strip", "-x", "-S", "-D", engine)
        p = plistlib.loads((app / "Info.plist").read_bytes()); icon = {}; pictures = pathlib.Path(ui).parent / "Icon" if ui else None
        if pictures and pictures.exists():
            icon = plistlib.loads((pictures / "Icon.plist").read_bytes())
            for f in pictures.iterdir():
                if f.suffix in (".car", ".png"): shutil.copyfile(f, app / f.name)
        launcher(tmp, engine, app / "Solen", p["DTPlatformVersion"])
        base = {k: p[k] for k in p if k.startswith("DT") or k in ("UIDeviceFamily", "CFBundleSupportedPlatforms", "BuildMachineOSBuild", "CFBundleInfoDictionaryVersion", "CFBundleDevelopmentRegion")}
        base |= dict(MinimumOSVersion=MIN, CFBundleShortVersionString=VERSION, CFBundleVersion=ENGINE.split(".", 2)[2])
        usage = {k for k in p if k.endswith("UsageDescription") and not k.startswith("NFC")} - set(USAGE)
        assert not usage, f"the engine asks for more, write the sentences: {usage}"
        for language in LANGUAGES[1:]:
            sentences = dict(re.findall(r'^"(\w+)" = "(.*)";$', (ROOT / f"ui/{language}.lproj/InfoPlist.strings").read_text(encoding="utf-8"), re.M))
            if set(sentences) != set(USAGE): sys.exit(f"{language}: the sentences for iOS's questions are not complete")
            (app / f"{language}.lproj").mkdir(); (app / f"{language}.lproj/InfoPlist.strings").write_bytes(plistlib.dumps(sentences, fmt=plistlib.FMT_BINARY))
        orientations = {k: v for k, v in p.items() if k.startswith(("UISupportedInterfaceOrientations", "CADisable", "NSAppTransport"))}
        info = base | USAGE | orientations | icon | dict(CFBundleExecutable="Solen", CFBundleName="Solen", CFBundleDisplayName="Solen", CFBundleIdentifier=BID, CFBundlePackageType="APPL",
            LSRequiresIPhoneOS=True, UILaunchScreen={}, UIFileSharingEnabled=True, LSSupportsOpeningDocumentsInPlace=True, UIApplicationSceneManifest=dict(UIApplicationSupportsMultipleScenes=False),
            UIBackgroundModes=["audio"], CFBundleLocalizations=LANGUAGES, CFBundleAllowMixedLocalizations=True, CFBundleURLTypes=[dict(CFBundleURLName=BID, CFBundleURLSchemes=["solen"])])
        assert not info["CFBundleExecutable"].endswith("Runner")  # PartitionAlloc treats that name as a test and takes V8's address range.
        for path, x in ((app, info), (folder, base | dict(CFBundleExecutable=FW, CFBundleName=FW, CFBundleIdentifier=BID + ".engine", CFBundlePackageType="FMWK"))):
            (path / "Info.plist").write_bytes(plistlib.dumps(x, fmt=plistlib.FMT_BINARY))
        macho.sign(engine, BID + ".engine", folder / "Info.plist", executable=False)
        macho.sign(app / "Solen", BID, app / "Info.plist", ENTITLEMENTS)
        code = [engine, app / "Solen"]
        # Without the interface the engine shows its own plain window.
        if ui:
            uifw = app / "Frameworks/SolenUI.framework"; shutil.copytree(ui, uifw); code.append(uifw / "SolenUI")
            (uifw / "en.lproj").mkdir(); (uifw / "en.lproj/Localizable.strings").write_bytes(plistlib.dumps({}, fmt=plistlib.FMT_BINARY))
            (uifw / "Info.plist").write_bytes(plistlib.dumps(base | dict(CFBundleExecutable="SolenUI", CFBundleName="SolenUI", CFBundleIdentifier=BID + ".ui", CFBundlePackageType="FMWK", CFBundleDevelopmentRegion="en", CFBundleLocalizations=LANGUAGES), fmt=plistlib.FMT_BINARY))
            macho.sign(code[-1], BID + ".ui", uifw / "Info.plist", executable=False)
        for f in code: macho.check(f)
        assert not list(app.rglob("*.appex"))
        with zipfile.ZipFile(ipa, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as z:
            for f in sorted(app.rglob("*")):
                if not f.is_file(): continue
                i = zipfile.ZipInfo(str(f.relative_to(tmp)), (2026, 1, 1, 0, 0, 0)); i.create_system = 3; i.compress_type = zipfile.ZIP_DEFLATED
                i.external_attr = (0o100755 if f in code else 0o100644) << 16
                with f.open("rb") as r, z.open(i, "w") as w: shutil.copyfileobj(r, w, 1 << 20)
                print(f"{f.stat().st_size:>12,}  {f.relative_to(app)}")
    print(ipa, f"{pathlib.Path(ipa).stat().st_size:,} bytes")
if __name__ == "__main__": main(*sys.argv[1:])
