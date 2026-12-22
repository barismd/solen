#!/usr/bin/env python3
"""Builds the Solen probe app on Linux with Chromium's clang/lld and hand-written symbol lists."""
import pathlib, plistlib, shutil, subprocess, sys, zipfile
D = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(D.parent / "tools"))
from macho import sign
LLVM = D.parent / "chromium/src/third_party/llvm-build/Release+Asserts"
OUT = D / "out"; ST = OUT / "stubs"
MIN, SDK, BID = "15.0", "18.0", "com.solen.probe"
LIBS = {
    "libSystem": ("/usr/lib/libSystem.B.dylib", ["_snprintf", "_vsnprintf", "_strlen", "_getenv", "_sysctlbyname", "_mmap", "_munmap", "_mprotect", "___error", "_getpid", "_mach_task_self_", "_task_info", "_mach_vm_map", "_mach_vm_deallocate", "_mach_vm_region", "_notify_register_check", "_notify_set_state", "_notify_get_state", "_usleep", "_atexit", "__exit", "_sigaction", "_csops", "_abort", "_os_proc_available_memory", "_clock_gettime_nsec_np", "_dlsym", "_pipe", "_close", "_poll", "_read", "_write", "_mach_port_allocate", "_mach_port_insert_right", "_mach_make_memory_entry_64", "_mig_get_reply_port", "_mach_msg", "_xpc_dictionary_create", "_xpc_dictionary_set_fd", "_xpc_dictionary_set_mach_send", "_xpc_dictionary_dup_fd", "_xpc_dictionary_copy_mach_send", "__xpc_type_dictionary", "_fopen", "_fputs", "_fclose", "__NSConcreteStackBlock", "__NSConcreteGlobalBlock", "__Block_object_assign", "__Block_object_dispose", "___stack_chk_fail", "___stack_chk_guard", "_bzero", "_memset", "_memcpy", "__Unwind_Resume"], []),
    "libobjc": ("/usr/lib/libobjc.A.dylib", ["_objc_getClass", "_class_getInstanceMethod", "_method_setImplementation", "_objc_begin_catch", "_objc_end_catch", "_OBJC_EHTYPE_id", "_objc_terminate", "_objc_msgSend", "_objc_msgSendSuper2", "_objc_autoreleasePoolPush", "_objc_autoreleasePoolPop", "_objc_setProperty_nonatomic", "_objc_getProperty", "_objc_sync_enter", "_objc_sync_exit", "__objc_empty_cache", "___objc_personality_v0", "_objc_retain", "_objc_release", "_objc_alloc", "_objc_alloc_init", "_objc_opt_new", "_objc_autorelease", "_objc_autoreleaseReturnValue"], ["NSObject"]),
    "CoreFoundation": ("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation", ["___CFConstantStringClassReference"], []),
    "Foundation": ("/System/Library/Frameworks/Foundation.framework/Foundation", ["_NSExtensionMain", "_NSSetUncaughtExceptionHandler"], []),
    "UIKit": ("/System/Library/Frameworks/UIKit.framework/UIKit", ["_UIApplicationMain"], ["UIResponder"]),
    "QuartzCore": ("/System/Library/Frameworks/QuartzCore.framework/QuartzCore", [], ["CALayer"]),
    "Metal": ("/System/Library/Frameworks/Metal.framework/Metal", ["_MTLCreateSystemDefaultDevice"], []),
    "IOSurface": ("/System/Library/Frameworks/IOSurface.framework/IOSurface", [], ["IOSurface"]),
}
def run(*a): subprocess.run([str(x) for x in a], check=True)
def link(objs, out, libs):
    run(LLVM / "bin/ld64.lld", "-arch", "arm64", "-platform_version", "ios", MIN, SDK, "-adhoc_codesign", "-fixup_chains", "-dead_strip", "-ObjC",
        "-o", out, *objs, *[ST / f"{l}.tbd" for l in [*libs, "Metal"]], *[a for l in ("IOSurface", "QuartzCore", "UIKit") for a in ("-needed_library", ST / f"{l}.tbd")], next(LLVM.glob("lib/clang/*/lib/darwin/libclang_rt.ios.a")))
# Read by the sideloading tools, which decide what to ask Apple for. Nothing here is required: the engine must also run without it.
ENTITLEMENTS = {"com.apple.developer.kernel.increased-memory-limit": True, "get-task-allow": True}
def main():
    [shutil.rmtree(OUT / d, ignore_errors=True) for d in ("Payload", "stubs")]; ST.mkdir(parents=True)  # leaves out/empty-xcode alone (used by the local gn check)
    for n, (inst, syms, cls) in LIBS.items():
        q = lambda xs: ", ".join(f"'{x}'" for x in xs)
        body = (f"    symbols: [ {q(syms)} ]\n" if syms else "") + (f"    objc-classes: [ {q(cls)} ]\n" if cls else "")
        (ST / f"{n}.tbd").write_text(f"--- !tapi-tbd\ntbd-version: 4\ntargets: [ arm64-ios ]\ninstall-name: '{inst}'\nexports:\n  - targets: [ arm64-ios ]\n{body}...\n")
    for s in ("measure", "trace", "share", "main", "helper"):
        run(LLVM / "bin/clang", "-target", f"arm64-apple-ios{MIN}", "-ffreestanding", "-nostdlibinc", "-O2", "-Wall", "-Wno-objc-method-access", "-Wno-four-char-constants", "-Wno-multichar", "-Wno-incompatible-sysroot", "-fblocks", "-fobjc-exceptions", "-fexceptions", "-fno-objc-arc", "-fno-objc-msgsend-selector-stubs", "-fobjc-runtime=ios-15.0", "-c", D / f"{s}.m", "-o", OUT / f"{s}.o")
    app = OUT / "Payload/SolenProbe.app"; ex = app / "PlugIns/SolenHelper.appex"; ex.mkdir(parents=True)
    link([OUT / "main.o", OUT / "measure.o", OUT / "trace.o", OUT / "share.o"], app / "SolenProbe", ["libSystem", "libobjc", "CoreFoundation", "Foundation"])
    link([OUT / "helper.o", OUT / "measure.o", OUT / "trace.o", OUT / "share.o"], ex / "SolenHelper", ["libSystem", "libobjc", "CoreFoundation", "Foundation"])
    base = dict(CFBundleInfoDictionaryVersion="6.0", CFBundleShortVersionString="3.0", CFBundleVersion="4", MinimumOSVersion=MIN, CFBundleSupportedPlatforms=["iPhoneOS"], DTPlatformName="iphoneos", DTPlatformVersion=SDK, DTSDKName=f"iphoneos{SDK}", UIDeviceFamily=[1, 2], CFBundleDevelopmentRegion="en")
    allor = [f"UIInterfaceOrientation{x}" for x in ("Portrait", "PortraitUpsideDown", "LandscapeLeft", "LandscapeRight")]
    plistlib.dump(base | dict(CFBundleExecutable="SolenProbe", CFBundleIdentifier=BID, CFBundleName="Solen Probe", CFBundleDisplayName="Solen Probe", CFBundlePackageType="APPL", LSRequiresIPhoneOS=True, UILaunchScreen={}, UIUserInterfaceStyle="Light", UISupportedInterfaceOrientations=allor, UIFileSharingEnabled=True, LSSupportsOpeningDocumentsInPlace=True), (app / "Info.plist").open("wb"))
    plistlib.dump(base | dict(CFBundleExecutable="SolenHelper", CFBundleIdentifier=BID + ".helper", CFBundleName="SolenHelper", CFBundleDisplayName="SolenHelper", CFBundlePackageType="XPC!",
        NSExtension=dict(NSExtensionAttributes=dict(NSExtensionActivationRule="FALSEPREDICATE"), NSExtensionPointIdentifier="com.apple.ar.viewer", NSExtensionPrincipalClass="SolenHelper", NSExtensionContextClass="NSExtensionContext", NSExtensionContextHostClass="NSExtensionContext"),
        XPCService=dict(ServiceType="Application", _MultipleInstances=True, _ProcessType="App")), (ex / "Info.plist").open("wb"))
    sign(ex / "SolenHelper", BID + ".helper", ex / "Info.plist", ENTITLEMENTS); sign(app / "SolenProbe", BID, app / "Info.plist", ENTITLEMENTS)
    ipa = D / "SolenProbe.ipa"
    with zipfile.ZipFile(ipa, "w", zipfile.ZIP_DEFLATED) as z:
        for p in sorted((OUT / "Payload").rglob("*")):
            if p.is_file():
                i = zipfile.ZipInfo(str(p.relative_to(OUT)), (2026, 1, 1, 0, 0, 0)); i.create_system = 3
                i.external_attr = (0o100755 if p.suffix == "" else 0o100644) << 16; i.compress_type = zipfile.ZIP_DEFLATED
                z.writestr(i, p.read_bytes())
    print(ipa, ipa.stat().st_size, "bytes")
if __name__ == "__main__": main()
