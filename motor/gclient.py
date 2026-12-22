solutions = [{
  "name": "src",
  "url": "https://chromium.googlesource.com/chromium/src.git",
  "managed": False,
  "custom_deps": {},
  "custom_vars": {
    "checkout_configuration": "small",
    "checkout_ios_webkit": False,
    "checkout_js_coverage_modules": False,
    "checkout_telemetry_dependencies": False,
    "checkout_pgo_profiles": False,
  },
}]
target_os = ["ios"]
