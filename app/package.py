#!/usr/bin/env python3
"""Turns the engine build into Solen.ipa, on Linux or a Mac.   usage: app/package.py [--all] path/to/content_shell.app Solen.ipa [path/to/SolenUI.framework]
The icon comes from the folder Icon beside SolenUI.framework (ui/build.sh)."""
import io, lzma, tarfile, pathlib, plistlib, re, shutil, struct, subprocess, sys, tempfile, zipfile
HERE = pathlib.Path(__file__).resolve().parent; ROOT = HERE.parent
sys.path.insert(0, str(ROOT / "tools"))
import macho
LLVM = ROOT / "chromium/src/third_party/llvm-build/Release+Asserts/bin"
VERSION = "0.7"; ENGINE = (ROOT / "engine/VERSION").read_text().strip(); BID = "com.solen.browser"; MIN = "16.0"
FW = "content_shell_framework"; UNUSED = "TestTraceProcessor"
KEEP = ("Info.plist", "PkgInfo", "Assets.car", "icudtl.dat", "content_shell.pak", "Frameworks")
OPTIONAL = ("locales", "Licenses.txt")
# Solen has its own, see app/processes.m: the engine's need Apple's browser entitlement. The rest is test data.
DROP = {"content_shell", "Extensions", "net", "Ahem.ttf", "ChromiumAATTest.ttf"}
# A bonus where the installer can get it; the engine has to start without it.
ENTITLEMENTS = {"com.apple.developer.kernel.increased-memory-limit": True, "get-task-allow": True}
TIME = 1767225600  # 2026-01-01 UTC, as in the zip.
FREE = ENTITLEMENTS | {"com.apple.developer.kernel.extended-virtual-addressing": True, "platform-application": True,
    "com.apple.private.security.no-sandbox": True, "com.apple.private.security.storage.AppDataContainers": True,
    "com.apple.security.iokit-user-client-class": ["IOSurfaceRootUserClient", "AGXDeviceUserClient", "AGXSharedUserClient", "AGXCommandQueue", "AGXDevice"]}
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
# The extension whose processes hold the pages, see app/processes.m. iOS starts this kind for the app itself, several at once, and gives
# each the memory of an app. The rule keeps it out of every share sheet.
HELPER = "SolenPage"
PAGE = dict(CFBundlePackageType="XPC!", XPCService=dict(ServiceType="Application", _MultipleInstances=True, _ProcessType="App"),
    NSExtension=dict(NSExtensionPointIdentifier="com.apple.ar.viewer", NSExtensionPrincipalClass="SolenHelper", NSExtensionContextClass="NSExtensionContext", NSExtensionContextHostClass="NSExtensionContext", NSExtensionAttributes=dict(NSExtensionActivationRule="FALSEPREDICATE")))
START_PAGE = "about:blank"  # The interface shows its own start page.
SYSTEM = {
    "/usr/lib/libSystem.B.dylib": "_exit access statfs atoi getenv backtrace signal setenv unsetenv pthread_mutex_lock pthread_mutex_unlock snprintf dprintf rename open dup dup2 pwrite close usleep lseek ftruncate fsync read sysctlbyname os_proc_available_memory clock_gettime_nsec_np pthread_create pthread_detach pthread_join pthread_from_mach_thread_np pthread_getname_np pthread_get_qos_class_np pthread_override_qos_class_start_np task_threads thread_suspend thread_resume thread_get_state memcmp strcmp strstr strlen strncmp dlsym getpid mach_task_self_ task_info mach_vm_region memset bzero memcpy __stack_chk_fail __stack_chk_guard _dyld_image_count _dyld_get_image_header _dyld_get_image_name __error fcntl free malloc mkdir mmap munmap unlink write "
        "posix_spawn waitpid kill ptrace csops mprotect sys_icache_invalidate _NSGetExecutablePath _NSGetEnviron "
        "dispatch_semaphore_create dispatch_semaphore_signal dispatch_semaphore_wait dispatch_time _NSConcreteStackBlock _NSConcreteGlobalBlock _Block_object_assign _Block_object_dispose _Unwind_Resume "
        "xpc_connection_activate xpc_connection_create xpc_connection_create_from_endpoint xpc_connection_set_event_handler xpc_dictionary_create xpc_dictionary_dup_fd xpc_dictionary_get_data xpc_dictionary_get_int64 xpc_dictionary_get_string xpc_dictionary_get_value xpc_dictionary_set_data xpc_dictionary_set_fd xpc_dictionary_set_int64 xpc_dictionary_set_string xpc_dictionary_set_value xpc_endpoint_create xpc_get_type _xpc_type_connection _xpc_type_dictionary _xpc_type_endpoint",
    "/usr/lib/libobjc.A.dylib": "objc_msgSend objc_msgSendSuper2 sel_registerName objc_getClass objc_alloc objc_alloc_init objc_opt_new objc_opt_class objc_retain objc_release objc_autorelease objc_autoreleaseReturnValue objc_retainAutoreleasedReturnValue objc_autoreleasePoolPush objc_autoreleasePoolPop objc_sync_enter objc_sync_exit objc_begin_catch objc_end_catch objc_terminate OBJC_EHTYPE_id __objc_personality_v0 _objc_empty_cache class_getInstanceMethod method_setImplementation OBJC_CLASS_$_NSObject OBJC_METACLASS_$_NSObject",
    "/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation": "__CFConstantStringClassReference",
    "/System/Library/Frameworks/Foundation.framework/Foundation": "NSSetUncaughtExceptionHandler NSExtensionMain",
    "/System/Library/Frameworks/Metal.framework/Metal": "MTLCreateSystemDefaultDevice",
}
def run(*a): return subprocess.run([str(x) for x in a], check=True, capture_output=True, text=True).stdout
# The app, and the process of a page. Both only start the engine, which is a library.
PROGRAMS = {"Solen": "launcher common signed_code sampler processes box", HELPER: "helper common signed_code box"}
def program(tmp, name, libraries, out, sdk):
    objects = [tmp / f"{n}.o" for n in PROGRAMS[name].split()]
    for o in objects:
        source = next(HERE.glob(f"{o.stem}.[cm]")); objc = ["-fblocks", "-fobjc-exceptions", "-fexceptions", "-fno-objc-arc", "-fno-objc-msgsend-selector-stubs", "-Wno-objc-method-access"] if source.suffix == ".m" else []
        run(LLVM / "clang", "-target", f"arm64-apple-ios{MIN}", "-ffreestanding", "-nostdlibinc", "-Wno-incompatible-sysroot", "-Os", "-Wall", "-Werror", *objc,
            f'-DVERSION="{VERSION} engine {ENGINE}"', f'-DSTART_PAGE="{START_PAGE}"', "-c", source, "-o", o)
    stubs = []
    for i, (library, symbols) in enumerate(SYSTEM.items()):
        stubs.append(tmp / f"{i}.tbd")
        stubs[-1].write_text(f"--- !tapi-tbd\ntbd-version: 4\ntargets: [ arm64-ios ]\ninstall-name: '{library}'\nexports:\n  - targets: [ arm64-ios ]\n    symbols: [ {', '.join(f"'_{s}'" for s in symbols.split())} ]\n...\n")
    # LiveContainer loads the helper into a program of its own, so the engine is found from the file, not from the program.
    run(LLVM / "ld64.lld", "-arch", "arm64", "-platform_version", "ios", MIN, sdk, "-adhoc_codesign", "-fixup_chains", "-dead_strip", "-ObjC", "-rpath", "@executable_path/Frameworks" if name == "Solen" else "@loader_path/../../Frameworks", "-o", out, *objects, *libraries, *stubs)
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
def deb(app, code, out, prefix, arch):
    """Write the three ar members in order, streaming the engine through xz."""
    place = f"{prefix}/Applications/{app.name}".lstrip("/")
    files = sorted(app.rglob("*"))
    size = sum((f.stat().st_size + 1023) // 1024 for f in files if f.is_file())
    control = (f"Package: {BID}\nName: Solen\nVersion: {VERSION}\nArchitecture: {arch}\nMaintainer: Solen\nSection: Applications\n"
               f"Depends: firmware (>= {MIN}), uikittools\nInstalled-Size: {size}\nHomepage: https://github.com/barismd/solen\n"
               "Description: A browser with Chromium's own engine and extensions\n")
    shell = f"#!{prefix}/bin/sh\n"
    scripts = {"control": control, "postinst": shell + f"uicache -p /{place}\n",
               "prerm": shell + f'case "$1" in remove|purge) uicache -u /{place};; esac\n'}
    def entries():
        parts = place.split("/")
        for n in range(1, len(parts) + 1): yield "/".join(parts[:n]), 0o755, None
        for f in files:
            yield f"{place}/{f.relative_to(app)}", 0o755 if f.is_dir() or f in code else 0o644, None if f.is_dir() else f
    def archive(items):
        raw = io.BytesIO()
        with lzma.LZMAFile(raw, "w", preset=1) as compressed, tarfile.open(fileobj=compressed, mode="w|", format=tarfile.GNU_FORMAT) as tar:
            for name, mode, data in items:
                i = tarfile.TarInfo("./" + name)
                i.mtime, i.uname, i.gname, i.mode = TIME, "root", "wheel", mode
                if data is None:
                    i.type = tarfile.DIRTYPE
                    tar.addfile(i)
                elif isinstance(data, bytes):
                    i.size = len(data)
                    tar.addfile(i, io.BytesIO(data))
                else:
                    i.size = data.stat().st_size
                    with data.open("rb") as source: tar.addfile(i, source)
        return raw.getvalue()
    with out.open("wb") as dest:
        def member(name, data):
            dest.write(f"{name:<16}{TIME:<12}{0:<6}{0:<6}{'100644':<8}{len(data):<10}`\n".encode())
            dest.write(data)
            if len(data) % 2: dest.write(b"\n")
        dest.write(b"!<arch>\n")
        member("debian-binary", b"2.0\n")
        member("control.tar.xz", archive((n, 0o644 if n == "control" else 0o755, s.encode()) for n, s in scripts.items()))
        member("data.tar.xz", archive(entries()))

def write_package(app, code, out, direct=False, prefix=None, arch=None):
    info = app / "Info.plist"
    # Only apps registered by uicache need the local notification flag.
    metadata = plistlib.loads(info.read_bytes())
    if arch: metadata["SBAppUsesLocalNotifications"] = True
    else: metadata.pop("SBAppUsesLocalNotifications", None)
    info.write_bytes(plistlib.dumps(metadata, fmt=plistlib.FMT_BINARY))
    for program, name in ((app / f"PlugIns/{HELPER}.appex" / HELPER, BID + ".page"), (app / "Solen", BID)):
        permissions = FREE | {"application-identifier": name, "keychain-access-groups": [BID]} if direct else ENTITLEMENTS
        macho.sign(program, name, program.parent / "Info.plist", permissions)
        macho.check(program)
    if arch:
        deb(app, code, out, prefix, arch)
    else:
        with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as z:
            for f in sorted(app.rglob("*")):
                if not f.is_file(): continue
                i = zipfile.ZipInfo(str(f.relative_to(app.parent.parent)), (2026, 1, 1, 0, 0, 0)); i.create_system = 3; i.compress_type = zipfile.ZIP_DEFLATED
                i.external_attr = (0o100755 if f in code else 0o100644) << 16
                with f.open("rb") as r, z.open(i, "w") as w: shutil.copyfileobj(r, w, 1 << 20)
    print(out, f"{out.stat().st_size:,} bytes")

def main(source, ipa, ui=None, *, all_packages=True):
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
        appex = app / f"PlugIns/{HELPER}.appex"; appex.mkdir(parents=True)
        # iOS decides by the SDK of the program how it treats the app, for example how much of an iPhone Duo's large screen it gets: what the interface was built with.
        sdk = macho.sdk(pathlib.Path(ui) / "SolenUI") if ui else p["DTPlatformVersion"]
        p |= dict(DTPlatformVersion=sdk, DTSDKName=f"iphoneos{sdk}")
        # The program brings the interface with it. In a window of LiveContainer iOS lets only LiveContainer itself load
        # libraries, which the engine's NSBundle does not know; it finds the interface there.
        program(tmp, "Solen", [engine] + ([pathlib.Path(ui) / "SolenUI"] if ui else []), app / "Solen", sdk); program(tmp, HELPER, [engine], appex / HELPER, sdk)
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
        page = base | PAGE | dict(CFBundleExecutable=HELPER, CFBundleName=HELPER, CFBundleDisplayName="Solen", CFBundleIdentifier=f"{BID}.page")
        for path, x in ((app, info), (appex, page), (folder, base | dict(CFBundleExecutable=FW, CFBundleName=FW, CFBundleIdentifier=BID + ".engine", CFBundlePackageType="FMWK"))):
            (path / "Info.plist").write_bytes(plistlib.dumps(x, fmt=plistlib.FMT_BINARY))
        macho.sign(engine, BID + ".engine", folder / "Info.plist", executable=False)
        code = [engine, app / "Solen", appex / HELPER]
        # Without the interface the engine shows its own plain window.
        if ui:
            uifw = app / "Frameworks/SolenUI.framework"; shutil.copytree(ui, uifw); code.append(uifw / "SolenUI")
            (uifw / "en.lproj").mkdir(); (uifw / "en.lproj/Localizable.strings").write_bytes(plistlib.dumps({}, fmt=plistlib.FMT_BINARY))
            (uifw / "Info.plist").write_bytes(plistlib.dumps(base | dict(CFBundleExecutable="SolenUI", CFBundleName="SolenUI", CFBundleIdentifier=BID + ".ui", CFBundlePackageType="FMWK", CFBundleDevelopmentRegion="en", CFBundleLocalizations=LANGUAGES), fmt=plistlib.FMT_BINARY))
            macho.sign(code[-1], BID + ".ui", uifw / "Info.plist", executable=False)
        for f in code:
            if f.parent.suffix == ".framework": macho.check(f)
        assert list(app.rglob("*.appex")) == [appex]
        ipa = pathlib.Path(ipa)
        write_package(app, code, ipa)
        if all_packages:
            write_package(app, code, ipa.with_suffix(".tipa"), True)
            for kind, prefix, arch in (("rootful", "", "iphoneos-arm"), ("rootless", "/var/jb", "iphoneos-arm64")):
                write_package(app, code, ipa.with_name(f"{ipa.stem}-{kind}.deb"), True, prefix, arch)

if __name__ == "__main__":
    args = sys.argv[1:]
    main(*(arg for arg in args if arg != "--all"), all_packages="--all" in args)
