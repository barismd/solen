# Every changed file

Written by `tools/docs.py`; do not edit. What the changes are for is in [CHANGES.md](CHANGES.md). A file with several patches has to be looked at with all of them.

## Chromium: files that upstream has (217)

| File | Lines | Patches |
| --- | --- | --- |
| `base/BUILD.gn` | +2 -1 | 0083 |
| `base/allocator/partition_allocator/src/partition_alloc/BUILD.gn` | +1 -0 | 0001 |
| `base/allocator/partition_allocator/src/partition_alloc/partition_address_space.cc` | +150 -0 | 0001 |
| `base/allocator/partition_allocator/src/partition_alloc/partition_address_space.h` | +5 -0 | 0083 |
| `base/apple/owned_objc_types.h` | +3 -3 | 0083 |
| `base/check.cc` | +7 -1 | 0004, 0024 |
| `base/debug/stack_trace_posix.cc` | +4 -0 | 0004 |
| `base/message_loop/message_pump_kqueue.cc` | +5 -3 | 0083 |
| `base/power_monitor/power_monitor_device_source.h` | +6 -0 | 0012 |
| `base/power_monitor/power_monitor_device_source_ios.mm` | +48 -2 | 0012 |
| `build/config/compiler/BUILD.gn` | +7 -0 | 0022 |
| `cc/input/input_handler.cc` | +22 -8 | 0076 |
| `cc/trees/draw_property_utils.cc` | +5 -1 | 0076 |
| `cc/trees/layer_tree_impl.cc` | +62 -6 | 0045, 0076 |
| `cc/trees/layer_tree_impl.h` | +10 -0 | 0076 |
| `cc/trees/render_frame_metadata.cc` | +6 -0 | 0045 |
| `components/BUILD.gn` | +4 -0 | 0021 |
| `components/content_settings/core/browser/website_settings_registry.cc` | +7 -0 | 0040 |
| `components/crx_file/id_util.cc` | +9 -0 | 0021 |
| `components/embedder_support/user_agent_utils.cc` | +16 -3 | 0007 |
| `components/input/web_input_event_builders_ios.mm` | +40 -26 | 0048, 0083 |
| `components/memory_pressure/system_memory_pressure_evaluator_mac.cc` | +18 -4 | 0032 |
| `components/policy/core/common/policy_merger.cc` | +2 -2 | 0021 |
| `components/sessions/BUILD.gn` | +4 -4 | 0021 |
| `components/viz/service/gl/gpu_service_impl.cc` | +18 -0 | 0020 |
| `content/app/content_main.cc` | +4 -1 | 0007 |
| `content/app/content_main_runner_impl.cc` | +2 -0 | 0082 |
| `content/app/ios/appex/child_process_bridge.mm` | +30 -29 | 0082 |
| `content/browser/BUILD.gn` | +12 -3 | 0029, 0044, 0055, 0083 |
| `content/browser/browser_interface_broker_impl.h` | +4 -2 | 0024 |
| `content/browser/btm/btm_bounce_detector.cc` | +5 -0 | 0046 |
| `content/browser/child_process_launcher_helper_ios.mm` | +72 -250 | 0003, 0082 |
| `content/browser/child_process_task_port_provider_mac.cc` | +5 -1 | 0082 |
| `content/browser/date_time_chooser/ios/date_time_chooser_coordinator.mm` | +24 -3 | 0019 |
| `content/browser/date_time_chooser/ios/date_time_chooser_view_controller.mm` | +70 -10 | 0019, 0083 |
| `content/browser/file_system_access/file_system_access_file_handle_impl.cc` | +16 -7 | 0044 |
| `content/browser/file_system_access/file_system_access_file_handle_impl.h` | +1 -1 | 0044 |
| `content/browser/file_system_access/file_system_access_file_writer_impl.cc` | +24 -0 | 0044 |
| `content/browser/generic_sensor/frame_sensor_provider_proxy.cc` | +6 -1 | 0029 |
| `content/browser/notifications/blink_notification_service_impl.cc` | +5 -0 | 0046 |
| `content/browser/push_messaging/push_messaging_manager.cc` | +8 -0 | 0046 |
| `content/browser/renderer_host/code_cache_host_impl.cc` | +7 -0 | 0046 |
| `content/browser/renderer_host/ios_extended_text_input_traits.h` | +3 -1 | 0083 |
| `content/browser/renderer_host/ios_extended_text_input_traits.mm` | +23 -2 | 0016, 0051 |
| `content/browser/renderer_host/navigation_request.cc` | +13 -3 | 0046, 0077 |
| `content/browser/renderer_host/render_frame_host_delegate.cc` | +5 -0 | 0046 |
| `content/browser/renderer_host/render_frame_host_delegate.h` | +4 -0 | 0046 |
| `content/browser/renderer_host/render_frame_host_impl.cc` | +5 -1 | 0046 |
| `content/browser/renderer_host/render_process_host_impl.cc` | +8 -3 | 0004, 0024 |
| `content/browser/renderer_host/render_widget_host_impl.cc` | +15 -1 | 0051, 0076 |
| `content/browser/renderer_host/render_widget_host_impl.h` | +4 -0 | 0051 |
| `content/browser/renderer_host/render_widget_host_view_ios.h` | +24 -0 | 0003, 0045, 0050, 0057, 0076, 0083 |
| `content/browser/renderer_host/render_widget_host_view_ios.mm` | +200 -49 | 0003, 0010, 0041, 0045, 0050, 0051, 0055, 0057, 0061, 0062, 0066, 0076, 0083 |
| `content/browser/renderer_host/render_widget_host_view_ios_uiview.h` | +35 -5 | 0048, 0053, 0055, 0056, 0057, 0083 |
| `content/browser/renderer_host/render_widget_host_view_ios_uiview.mm` | +959 -88 | 0013, 0041, 0048, 0053, 0055, 0056, 0057, 0060, 0062, 0083 |
| `content/browser/renderer_host/text_input_manager.cc` | +4 -2 | 0041 |
| `content/browser/service_host/utility_process_host.cc` | +7 -1 | 0082 |
| `content/browser/service_worker/service_worker_context_wrapper.cc` | +8 -1 | 0046 |
| `content/browser/speech/tts_mac.mm` | +13 -1 | 0029 |
| `content/browser/web_contents/web_contents_impl.cc` | +28 -3 | 0046, 0061, 0072, 0084 |
| `content/browser/web_contents/web_contents_impl.h` | +7 -1 | 0046, 0084 |
| `content/browser/web_contents/web_contents_view_ios.mm` | +18 -2 | 0027, 0050 |
| `content/browser/webauth/authenticator_common_impl.cc` | +17 -5 | 0046 |
| `content/common/content_paths.cc` | +9 -0 | 0044 |
| `content/public/browser/web_authentication_delegate.cc` | +7 -0 | 0046 |
| `content/public/browser/web_authentication_delegate.h` | +4 -0 | 0046 |
| `content/public/browser/web_contents.h` | +9 -0 | 0046 |
| `content/public/common/content_paths.h` | +1 -1 | 0044 |
| `content/shell/BUILD.gn` | +126 -7 | 0007, 0010, 0011, 0014, 0015, 0017, 0021, 0042, 0044, 0046, 0082, 0083, 0084 |
| `content/shell/DEPS` | +5 -0 | 0015, 0021 |
| `content/shell/app/ios/shell_application_ios.mm` | +53 -7 | 0004, 0010, 0011 |
| `content/shell/app/paths_apple.h` | +3 -0 | 0017 |
| `content/shell/app/paths_apple.mm` | +25 -0 | 0017 |
| `content/shell/app/shell_main_delegate.cc` | +40 -5 | 0007, 0017, 0046 |
| `content/shell/browser/DEPS` | +1 -0 | 0007 |
| `content/shell/browser/color_chooser/shell_color_chooser_ios.h` | +4 -2 | 0019 |
| `content/shell/browser/color_chooser/shell_color_chooser_ios.mm` | +102 -5 | 0019 |
| `content/shell/browser/shell.cc` | +190 -8 | 0007, 0010, 0014, 0021, 0023, 0045, 0046, 0076, 0084 |
| `content/shell/browser/shell.h` | +57 -1 | 0014, 0023, 0045, 0046, 0076, 0084 |
| `content/shell/browser/shell_browser_context.cc` | +51 -3 | 0007, 0011, 0014, 0015, 0044, 0046 |
| `content/shell/browser/shell_browser_context.h` | +12 -0 | 0007, 0014, 0015, 0044 |
| `content/shell/browser/shell_browser_main_parts.cc` | +80 -4 | 0007, 0021, 0024, 0029, 0046, 0082 |
| `content/shell/browser/shell_browser_main_parts.h` | +8 -0 | 0046 |
| `content/shell/browser/shell_content_browser_client.cc` | +562 -13 | 0007, 0010, 0011, 0014, 0021, 0023, 0024, 0028, 0033, 0039, 0040, 0042, 0046, 0061, 0068, 0081, 0082, 0084 |
| `content/shell/browser/shell_content_browser_client.h` | +131 -0 | 0010, 0021, 0028, 0039, 0040, 0046, 0081, 0084 |
| `content/shell/browser/shell_download_manager_delegate.cc` | +54 -0 | 0011, 0030 |
| `content/shell/browser/shell_javascript_dialog.h` | +1 -1 | 0010 |
| `content/shell/browser/shell_javascript_dialog_manager.cc` | +27 -5 | 0010, 0051 |
| `content/shell/browser/shell_javascript_dialog_manager.h` | +1 -1 | 0010 |
| `content/shell/browser/shell_permission_manager.cc` | +147 -19 | 0007, 0011, 0026, 0046, 0078, 0084 |
| `content/shell/browser/shell_permission_manager.h` | +15 -3 | 0011, 0046 |
| `content/shell/browser/shell_platform_delegate.cc` | +2 -1 | 0011 |
| `content/shell/browser/shell_platform_delegate_ios.mm` | +88 -19 | 0007, 0010, 0011 |
| `content/shell/browser/shell_web_contents_view_delegate_ios.mm` | +180 -12 | 0011, 0046, 0055, 0061, 0083 |
| `content/shell/common/shell_content_client.cc` | +10 -0 | 0021 |
| `content/shell/renderer/DEPS` | +4 -0 | 0042 |
| `content/shell/renderer/shell_content_renderer_client.cc` | +200 -0 | 0021, 0028, 0042, 0079, 0082 |
| `content/shell/renderer/shell_content_renderer_client.h` | +42 -0 | 0021 |
| `extensions/BUILD.gn` | +0 -1 | 0021 |
| `extensions/browser/api/BUILD.gn` | +7 -3 | 0021 |
| `extensions/browser/api/api_browser_context_keyed_service_factories.cc` | +6 -1 | 0021 |
| `extensions/browser/api/content_settings/content_settings_helpers.cc` | +3 -3 | 0041 |
| `extensions/browser/api/declarative_net_request/file_backed_ruleset_source.cc` | +14 -4 | 0069 |
| `extensions/browser/api/messaging/message_service.cc` | +12 -0 | 0046 |
| `extensions/browser/api/web_request/extension_web_request_event_router.cc` | +26 -8 | 0021, 0046 |
| `extensions/browser/api/web_request/web_request_api.cc` | +10 -4 | 0046 |
| `extensions/browser/api/web_request/web_request_api.h` | +4 -2 | 0046 |
| `extensions/browser/api/web_request/web_request_info.cc` | +2 -1 | 0046 |
| `extensions/browser/api/web_request/web_request_info.h` | +7 -0 | 0046 |
| `extensions/browser/api/web_request/web_request_permissions.cc` | +8 -0 | 0021 |
| `extensions/browser/api/web_request/web_request_proxying_url_loader_factory.cc` | +10 -5 | 0046 |
| `extensions/browser/api/web_request/web_request_proxying_url_loader_factory.h` | +6 -2 | 0046 |
| `extensions/browser/api/web_request/web_request_proxying_websocket.cc` | +24 -7 | 0046 |
| `extensions/browser/api/web_request/web_request_proxying_webtransport.cc` | +7 -0 | 0046 |
| `extensions/browser/bad_message.cc` | +4 -0 | 0021 |
| `extensions/browser/extension_navigation_throttle.cc` | +15 -1 | 0040 |
| `extensions/browser/extension_protocols.cc` | +31 -9 | 0046 |
| `extensions/browser/extension_protocols.h` | +2 -1 | 0046 |
| `extensions/browser/process_map.cc` | +38 -11 | 0021 |
| `extensions/browser/process_map.h` | +6 -2 | 0021 |
| `extensions/browser/renderer_startup_helper.cc` | +8 -2 | 0021, 0038 |
| `extensions/common/api/schema.gni` | +14 -3 | 0021 |
| `extensions/common/command.cc` | +1 -1 | 0021 |
| `extensions/common/features/feature.cc` | +1 -1 | 0021 |
| `extensions/common/mojom/frame.mojom` | +4 -0 | 0046 |
| `extensions/renderer/BUILD.gn` | +0 -1 | 0021 |
| `extensions/renderer/bindings/api_binding_util.cc` | +1 -1 | 0021 |
| `extensions/renderer/bindings/api_bindings_system.cc` | +6 -1 | 0024 |
| `extensions/renderer/extension_frame_helper.cc` | +4 -0 | 0046 |
| `extensions/renderer/extension_frame_helper.h` | +5 -0 | 0046 |
| `extensions/renderer/native_extension_bindings_system.cc` | +43 -19 | 0023, 0024, 0070 |
| `extensions/renderer/resources/BUILD.gn` | +26 -0 | 0023, 0031, 0040 |
| `extensions/renderer/user_script_set.cc` | +9 -0 | 0046 |
| `gin/v8_initializer.cc` | +49 -3 | 0002, 0025, 0036, 0041 |
| `gpu/command_buffer/service/dawn_context_provider.cc` | +30 -0 | 0020 |
| `gpu/command_buffer/service/dawn_context_provider.h` | +8 -0 | 0020 |
| `gpu/ipc/service/gpu_channel_manager.cc` | +15 -0 | 0020 |
| `gpu/ipc/service/image_transport_surface_overlay_mac.h` | +0 -8 | 0003 |
| `gpu/ipc/service/image_transport_surface_overlay_mac.mm` | +0 -35 | 0003 |
| `media/audio/ios/audio_session_manager_ios.mm` | +13 -20 | 0006, 0014 |
| `media/base/BUILD.gn` | +8 -0 | 0009 |
| `media/base/media_switches.cc` | +1 -1 | 0029 |
| `media/capture/video/apple/video_capture_device_factory_apple.mm` | +14 -4 | 0064, 0083 |
| `media/gpu/gpu_video_encode_accelerator_factory.cc` | +3 -3 | 0027 |
| `media/gpu/mac/video_toolbox_decompression_session_manager.mm` | +8 -0 | 0006 |
| `media/gpu/mac/video_toolbox_frame_converter.cc` | +15 -0 | 0009 |
| `media/gpu/mac/video_toolbox_video_decoder.cc` | +7 -3 | 0006 |
| `media/gpu/mac/vt_video_encode_accelerator_mac.mm` | +3 -2 | 0083 |
| `net/http/http_cache.cc` | +48 -1 | 0046 |
| `net/http/http_cache.h` | +11 -0 | 0046 |
| `net/http/http_cache_transaction.cc` | +5 -0 | 0046 |
| `net/url_request/url_request_http_job.cc` | +11 -0 | 0046 |
| `services/device/device_service.cc` | +6 -0 | 0071 |
| `services/device/generic_sensor/BUILD.gn` | +8 -0 | 0029 |
| `services/device/generic_sensor/platform_sensor_provider.cc` | +4 -0 | 0029 |
| `services/device/vibration/BUILD.gn` | +12 -0 | 0071 |
| `services/device/vibration/vibration_manager_impl.cc` | +1 -0 | 0071 |
| `services/device/wake_lock/power_save_blocker/BUILD.gn` | +3 -0 | 0010 |
| `services/network/mdns_responder.cc` | +124 -0 | 0063 |
| `services/network/mdns_responder.h` | +7 -0 | 0063 |
| `services/network/p2p/socket_manager.cc` | +5 -0 | 0063 |
| `services/proxy_resolver/proxy_resolver_v8.cc` | +9 -3 | 0065, 0082 |
| `services/proxy_resolver/proxy_resolver_v8_tracing.cc` | +8 -0 | 0065 |
| `services/shape_detection/BUILD.gn` | +6 -2 | 0029, 0035 |
| `services/shape_detection/shape_detection_service.cc` | +4 -4 | 0029 |
| `services/webnn/coreml/compiler_context_impl_coreml.h` | +2 -1 | 0083 |
| `services/webnn/coreml/context_impl_coreml.h` | +2 -1 | 0083 |
| `services/webnn/coreml/graph_builder_coreml.cc` | +3 -2 | 0083 |
| `services/webnn/coreml/graph_impl_coreml.h` | +2 -1 | 0083 |
| `services/webnn/webnn_compiler_service_impl.cc` | +3 -2 | 0083 |
| `services/webnn/webnn_compiler_service_impl.h` | +2 -1 | 0083 |
| `services/webnn/webnn_context_provider_impl.cc` | +3 -2 | 0083 |
| `services/webnn/webnn_context_provider_impl.h` | +2 -1 | 0083 |
| `third_party/blink/public/web/blink.h` | +6 -0 | 0018 |
| `third_party/blink/renderer/bindings/core/v8/v8_initializer.cc` | +47 -0 | 0018 |
| `third_party/blink/renderer/bindings/core/v8/v8_initializer.h` | +4 -0 | 0018 |
| `third_party/blink/renderer/controller/blink_initializer.cc` | +5 -0 | 0018 |
| `third_party/blink/renderer/core/editing/ime/input_method_controller.cc` | +13 -0 | 0053 |
| `third_party/blink/renderer/core/execution_context/navigator_base.cc` | +13 -0 | 0007, 0077 |
| `third_party/blink/renderer/core/exported/web_view_impl.cc` | +5 -1 | 0059 |
| `third_party/blink/renderer/core/exported/web_view_impl.h` | +3 -0 | 0059 |
| `third_party/blink/renderer/core/frame/local_frame_mojo_handler.cc` | +2 -1 | 0041 |
| `third_party/blink/renderer/core/frame/web_frame_widget_impl.cc` | +4 -1 | 0051 |
| `third_party/blink/renderer/core/loader/frame_fetch_context.cc` | +9 -0 | 0046 |
| `third_party/blink/renderer/core/loader/frame_fetch_context.h` | +1 -0 | 0046 |
| `third_party/blink/renderer/core/page/chrome_client_impl.cc` | +109 -0 | 0052 |
| `third_party/blink/renderer/modules/badging/navigator_badge.cc` | +4 -2 | 0084 |
| `third_party/blink/renderer/modules/storage_access/document_storage_access.cc` | +18 -0 | 0078 |
| `third_party/blink/renderer/platform/fonts/font_cache.cc` | +14 -0 | 0008 |
| `third_party/blink/renderer/platform/fonts/ios/font_cache_ios.mm` | +22 -0 | 0008 |
| `third_party/blink/renderer/platform/fonts/skia/font_cache_skia.cc` | +10 -0 | 0008 |
| `third_party/blink/renderer/platform/loader/fetch/fetch_context.h` | +3 -0 | 0046 |
| `third_party/blink/renderer/platform/loader/fetch/resource_fetcher.cc` | +4 -0 | 0046 |
| `third_party/blink/renderer/platform/media/video_frame_compositor.cc` | +37 -0 | 0009, 0082 |
| `third_party/blink/renderer/platform/media/video_frame_compositor.h` | +3 -0 | 0009 |
| `third_party/blink/renderer/platform/runtime_enabled_features.json5` | +1 -0 | 0029 |
| `third_party/blink/renderer/platform/widget/input/elastic_overscroll_controller.cc` | +8 -0 | 0073 |
| `third_party/blink/renderer/platform/wtf/allocator/partitions.cc` | +8 -0 | 0069 |
| `third_party/dawn/src/dawn/native/metal/PhysicalDeviceMTL.mm` | +7 -5 | 0083 |
| `third_party/dawn/src/dawn/native/metal/TextureMTL.mm` | +15 -7 | 0083 |
| `third_party/dawn/src/dawn/native/metal/UtilsMetal.mm` | +38 -32 | 0083 |
| `ui/accelerated_widget_mac/BUILD.gn` | +3 -2 | 0003, 0083 |
| `ui/accelerated_widget_mac/ca_layer_frame_sink_provider.h` | +2 -8 | 0003 |
| `ui/accelerated_widget_mac/ca_layer_frame_sink_provider.mm` | +4 -2 | 0085 |
| `ui/accelerated_widget_mac/ca_layer_tree_coordinator.mm` | +18 -2 | 0003, 0075 |
| `ui/accelerated_widget_mac/display_ca_layer_tree.h` | +5 -0 | 0076 |
| `ui/accelerated_widget_mac/display_ca_layer_tree.mm` | +12 -0 | 0003, 0076 |
| `ui/base/accelerators/command.cc` | +2 -2 | 0034 |
| `ui/base/clipboard/clipboard_ios.mm` | +29 -11 | 0047 |
| `ui/display/ios/screen_ios.mm` | +80 -11 | 0072 |
| `ui/events/keycodes/keyboard_code_conversion_ios.h` | +7 -7 | 0083 |
| `ui/events/keycodes/keyboard_code_conversion_ios.mm` | +8 -4 | 0083 |
| `ui/gfx/gpu_memory_buffer_handle.cc` | +3 -1 | 0005 |
| `ui/gfx/mojom/native_handle_types_mojom_traits.cc` | +13 -4 | 0005 |
| `ui/gfx/native_ui_types.h` | +3 -1 | 0083 |
| `ui/shell_dialogs/select_file_dialog_ios.h` | +14 -0 | 0043 |
| `ui/shell_dialogs/select_file_dialog_ios.mm` | +29 -0 | 0043 |

## Chromium: files that Solen adds (85)

| File | Lines | Patches |
| --- | --- | --- |
| `base/allocator/partition_allocator/src/partition_alloc/small_address_space.h` | +99 -0 | 0001 |
| `content/browser/file_system_access/replace_file_ios.h` | +21 -0 | 0044 |
| `content/browser/file_system_access/replace_file_ios.mm` | +42 -0 | 0044 |
| `content/browser/renderer_host/solen_selection_handles_ios.h` | +31 -0 | 0055 |
| `content/browser/renderer_host/solen_selection_handles_ios.mm` | +211 -10 | 0055, 0083 |
| `content/public/browser/solen_safe_area.h` | +22 -0 | 0084 |
| `content/shell/browser/shell_javascript_dialog_ios.mm` | +106 -0 | 0010 |
| `content/shell/browser/solen_files_ios.h` | +27 -0 | 0044 |
| `content/shell/browser/solen_files_ios.mm` | +304 -0 | 0044 |
| `content/shell/browser/solen_links_ios.h` | +38 -0 | 0010 |
| `content/shell/browser/solen_links_ios.mm` | +188 -0 | 0010, 0025 |
| `content/shell/browser/solen_overlay_window_ios.h` | +29 -0 | 0010, 0082 |
| `content/shell/browser/solen_overlay_window_ios.mm` | +475 -6 | 0010, 0082, 0083 |
| `content/shell/browser/solen_passkeys_ios.cc` | +153 -0 | 0046 |
| `content/shell/browser/solen_passkeys_ios.h` | +19 -0 | 0046 |
| `content/shell/browser/solen_private_session_ios.cc` | +192 -0 | 0046 |
| `content/shell/browser/solen_private_session_ios.h` | +29 -0 | 0046 |
| `content/shell/browser/solen_push_ios.h` | +22 -0 | 0015 |
| `content/shell/browser/solen_push_ios.mm` | +558 -0 | 0015 |
| `content/shell/browser/solen_services_ios.h` | +48 -0 | 0014, 0067 |
| `content/shell/browser/solen_services_ios.mm` | +686 -3 | 0014, 0040, 0041, 0046, 0067 |
| `content/shell/browser/solen_tabs_ios.h` | +149 -0 | 0011, 0028, 0029, 0030, 0042, 0044, 0045, 0046, 0051, 0055, 0061, 0067, 0077, 0084 |
| `content/shell/browser/solen_tabs_ios.mm` | +2467 -87 | 0011, 0023, 0025, 0026, 0027, 0028, 0029, 0030, 0031, 0032, 0037, 0040, 0041, 0042, 0043, 0044, 0045, 0046, 0049, 0051, 0054, 0055, 0058, 0061, 0067, 0074, 0076, 0077, 0078, 0080, 0081, 0082, 0084 |
| `content/shell/browser/solen_ui_api.h` | +379 -5 | 0011, 0023, 0028, 0029, 0030, 0031, 0037, 0040, 0042, 0043, 0044, 0045, 0046, 0054, 0055, 0067, 0074, 0076, 0080, 0081, 0084 |
| `content/shell/browser/solen_web_apps_ios.h` | +100 -0 | 0084 |
| `content/shell/browser/solen_web_apps_ios.mm` | +426 -0 | 0084 |
| `content/shell/common/solen_frames.mojom` | +19 -0 | 0082 |
| `content/shell/common/solen_printer.mojom` | +20 -0 | 0042 |
| `content/shell/renderer/solen_printer.cc` | +167 -0 | 0042 |
| `content/shell/renderer/solen_printer.h` | +64 -0 | 0042 |
| `media/base/solen_frame_tap.cc` | +202 -18 | 0009, 0082 |
| `media/base/solen_frame_tap.h` | +60 -3 | 0009, 0082 |
| `services/device/generic_sensor/platform_sensor_provider_ios.h` | +35 -0 | 0029 |
| `services/device/generic_sensor/platform_sensor_provider_ios.mm` | +162 -0 | 0029 |
| `services/device/vibration/vibration_manager_ios.h` | +31 -0 | 0071 |
| `services/device/vibration/vibration_manager_ios.mm` | +131 -0 | 0071 |
| `services/device/wake_lock/power_save_blocker/power_save_blocker_ios.mm` | +62 -0 | 0010 |
| `solen/extensions/BUILD.gn` | +165 -2 | 0021, 0023, 0037, 0040, 0065 |
| `solen/extensions/api/BUILD.gn` | +91 -0 | 0023, 0031, 0040, 0041 |
| `solen/extensions/api/_api_features.json` | +219 -0 | 0023, 0031, 0040 |
| `solen/extensions/api/_manifest_features.json` | +29 -0 | 0023 |
| `solen/extensions/api/_permission_features.json` | +130 -0 | 0023, 0031, 0037, 0040 |
| `solen/extensions/api/schemas.h` | +23 -0 | 0023 |
| `solen/extensions/api/schemas.py` | +108 -0 | 0023, 0033, 0040 |
| `solen/extensions/extensions_switch.cc` | +49 -2 | 0021, 0023, 0065 |
| `solen/extensions/extensions_switch.h` | +43 -2 | 0021, 0023, 0037, 0065 |
| `solen/extensions/extensions_switch_ios.mm` | +23 -0 | 0023 |
| `solen/extensions/solen_bridge.cc` | +315 -14 | 0023, 0040, 0041 |
| `solen/extensions/solen_bridge.h` | +93 -0 | 0023, 0040 |
| `solen/extensions/solen_capture.cc` | +741 -6 | 0040, 0046 |
| `solen/extensions/solen_capture.h` | +37 -0 | 0040 |
| `solen/extensions/solen_content_rules.cc` | +642 -1 | 0040, 0046 |
| `solen/extensions/solen_content_rules.h` | +94 -0 | 0040 |
| `solen/extensions/solen_downloads.cc` | +162 -0 | 0040 |
| `solen/extensions/solen_downloads.h` | +18 -0 | 0040 |
| `solen/extensions/solen_extension_delegates.cc` | +481 -13 | 0021, 0023, 0037, 0040 |
| `solen/extensions/solen_extension_delegates.h` | +209 -0 | 0021, 0023, 0040 |
| `solen/extensions/solen_extension_system.cc` | +801 -17 | 0021, 0023, 0037, 0046 |
| `solen/extensions/solen_extension_system.h` | +205 -3 | 0021, 0023, 0037, 0046 |
| `solen/extensions/solen_extensions.cc` | +1068 -10 | 0021, 0023, 0037, 0039, 0040, 0046, 0068, 0078 |
| `solen/extensions/solen_extensions.h` | +230 -3 | 0021, 0023, 0037, 0039, 0040, 0046, 0068, 0078 |
| `solen/extensions/solen_extensions_api_provider.cc` | +123 -0 | 0023, 0031, 0037, 0040 |
| `solen/extensions/solen_extensions_api_provider.h` | +39 -0 | 0023 |
| `solen/extensions/solen_extensions_browser_client.cc` | +520 -11 | 0021, 0023, 0037, 0040, 0046 |
| `solen/extensions/solen_extensions_browser_client.h` | +180 -0 | 0021, 0023, 0037 |
| `solen/extensions/solen_extensions_client.cc` | +159 -4 | 0021, 0023, 0037 |
| `solen/extensions/solen_extensions_client.h` | +53 -0 | 0021 |
| `solen/extensions/solen_extensions_renderer.cc` | +200 -1 | 0021, 0023, 0031, 0040, 0065 |
| `solen/extensions/solen_extensions_renderer.h` | +26 -0 | 0021 |
| `solen/extensions/solen_functions.cc` | +235 -51 | 0023, 0040, 0046 |
| `solen/extensions/solen_functions.h` | +18 -0 | 0023 |
| `solen/extensions/solen_gcm.cc` | +430 -0 | 0040 |
| `solen/extensions/solen_gcm.h` | +29 -0 | 0040 |
| `solen/extensions/solen_managed_storage.cc` | +73 -0 | 0037 |
| `solen/extensions/solen_managed_storage.h` | +32 -0 | 0037 |
| `solen/extensions/solen_settings.cc` | +1173 -0 | 0040, 0065, 0082 |
| `solen/extensions/solen_settings.h` | +197 -1 | 0040, 0065 |
| `solen/extensions/solen_sync_storage.cc` | +54 -0 | 0023 |
| `solen/extensions/solen_sync_storage.h` | +48 -0 | 0023 |
| `solen/extensions/solen_tab_helper.cc` | +239 -5 | 0021, 0023, 0040, 0046 |
| `solen/extensions/solen_tab_helper.h` | +96 -2 | 0021, 0023, 0040, 0046 |
| `solen/extensions/solen_web_authn.cc` | +290 -0 | 0040 |
| `solen/extensions/solen_web_authn.h` | +35 -0 | 0040 |
| `solen/extensions/solen_web_navigation.cc` | +458 -5 | 0023, 0037, 0046 |
| `solen/extensions/solen_web_navigation.h` | +66 -0 | 0023 |

## V8: files that upstream has (86)

| File | Lines | Patches |
| --- | --- | --- |
| `v8/BUILD.gn` | +20 -8 | 0005, 0006, 0007 |
| `v8/include/v8-internal.h` | +8 -2 | 0001 |
| `v8/src/api/api.cc` | +8 -0 | 0005 |
| `v8/src/baseline/baseline-batch-compiler.cc` | +10 -1 | 0005 |
| `v8/src/baseline/baseline.cc` | +2 -0 | 0005 |
| `v8/src/codegen/arm64/assembler-arm64-inl.h` | +17 -1 | 0005 |
| `v8/src/codegen/arm64/assembler-arm64.cc` | +15 -2 | 0005 |
| `v8/src/codegen/arm64/assembler-arm64.h` | +10 -0 | 0005 |
| `v8/src/codegen/arm64/constant-pool-arm64.cc` | +4 -0 | 0005 |
| `v8/src/codegen/arm64/macro-assembler-arm64.cc` | +29 -12 | 0005 |
| `v8/src/codegen/assembler.cc` | +2 -0 | 0005 |
| `v8/src/codegen/assembler.h` | +3 -0 | 0005 |
| `v8/src/codegen/compiler.cc` | +74 -0 | 0005 |
| `v8/src/codegen/compiler.h` | +8 -0 | 0005 |
| `v8/src/codegen/flush-instruction-cache.cc` | +1 -1 | 0005 |
| `v8/src/common/code-memory-access-inl.h` | +5 -2 | 0005 |
| `v8/src/common/code-memory-access.cc` | +1 -1 | 0005 |
| `v8/src/common/globals.h` | +6 -2 | 0001, 0005 |
| `v8/src/deoptimizer/deoptimizer.cc` | +3 -0 | 0005 |
| `v8/src/diagnostics/objects-debug.cc` | +3 -1 | 0005 |
| `v8/src/execution/arm64/simulator-arm64.h` | +5 -0 | 0005 |
| `v8/src/execution/frames.cc` | +1 -1 | 0005 |
| `v8/src/execution/isolate.cc` | +4 -0 | 0005 |
| `v8/src/execution/tiering-manager.cc` | +2 -1 | 0005 |
| `v8/src/flags/flag-definitions.h` | +44 -4 | 0002, 0005 |
| `v8/src/heap/base-page.h` | +2 -0 | 0005 |
| `v8/src/heap/code-range.cc` | +24 -3 | 0005 |
| `v8/src/heap/factory.cc` | +59 -5 | 0005 |
| `v8/src/heap/free-list.cc` | +1 -1 | 0005 |
| `v8/src/heap/free-list.h` | +2 -1 | 0005 |
| `v8/src/heap/heap.cc` | +14 -4 | 0003, 0005 |
| `v8/src/heap/main-allocator.cc` | +12 -2 | 0005 |
| `v8/src/heap/mark-compact.cc` | +4 -0 | 0005 |
| `v8/src/heap/memory-allocator.cc` | +9 -2 | 0005 |
| `v8/src/heap/memory-chunk-constants.h` | +4 -1 | 0005 |
| `v8/src/heap/mutable-page.h` | +2 -1 | 0005 |
| `v8/src/heap/paged-spaces-inl.h` | +14 -6 | 0005 |
| `v8/src/heap/paged-spaces.cc` | +13 -0 | 0005 |
| `v8/src/heap/paged-spaces.h` | +4 -0 | 0005 |
| `v8/src/init/isolate-group.cc` | +14 -0 | 0006 |
| `v8/src/init/v8.h` | +14 -0 | 0005 |
| `v8/src/maglev/maglev-code-generator.cc` | +4 -2 | 0005 |
| `v8/src/maglev/maglev-cse.h` | +16 -4 | 0005 |
| `v8/src/maglev/maglev-known-node-aspects.cc` | +8 -4 | 0005 |
| `v8/src/maglev/maglev-post-hoc-optimizations-processors.h` | +1 -1 | 0005 |
| `v8/src/maglev/maglev-reducer-inl.h` | +2 -1 | 0005 |
| `v8/src/objects/code-inl.h` | +7 -3 | 0005 |
| `v8/src/objects/feedback-vector.cc` | +2 -0 | 0005 |
| `v8/src/objects/instruction-stream-inl.h` | +5 -2 | 0005 |
| `v8/src/objects/instruction-stream.cc` | +4 -0 | 0005 |
| `v8/src/objects/intl-objects.cc` | +36 -6 | 0004 |
| `v8/src/objects/js-function-inl.h` | +3 -0 | 0005 |
| `v8/src/objects/js-regexp.cc` | +26 -2 | 0005 |
| `v8/src/objects/js-regexp.h` | +5 -1 | 0005 |
| `v8/src/objects/shared-function-info.cc` | +36 -1 | 0004 |
| `v8/src/regexp/arm64/regexp-macro-assembler-arm64.cc` | +33 -8 | 0005 |
| `v8/src/regexp/arm64/regexp-macro-assembler-arm64.h` | +2 -0 | 0005 |
| `v8/src/regexp/regexp-compiler.cc` | +2 -0 | 0005 |
| `v8/src/regexp/regexp-macro-assembler.cc` | +2 -1 | 0005 |
| `v8/src/regexp/regexp.cc` | +70 -20 | 0005 |
| `v8/src/runtime/runtime-internal.cc` | +7 -0 | 0005 |
| `v8/src/runtime/runtime-test.cc` | +6 -0 | 0005 |
| `v8/src/runtime/runtime-wasm.cc` | +22 -6 | 0005 |
| `v8/src/utils/allocation.cc` | +11 -4 | 0006 |
| `v8/src/utils/allocation.h` | +4 -0 | 0006 |
| `v8/src/wasm/function-compiler.cc` | +4 -0 | 0005 |
| `v8/src/wasm/interpreter/instruction-handlers.h` | +1 -0 | 0002 |
| `v8/src/wasm/interpreter/wasm-interpreter-runtime.cc` | +170 -88 | 0002 |
| `v8/src/wasm/interpreter/wasm-interpreter-runtime.h` | +14 -2 | 0002 |
| `v8/src/wasm/interpreter/wasm-interpreter.cc` | +284 -81 | 0002 |
| `v8/src/wasm/interpreter/wasm-interpreter.h` | +60 -2 | 0002 |
| `v8/src/wasm/jump-table-assembler.cc` | +38 -0 | 0005 |
| `v8/src/wasm/jump-table-assembler.h` | +10 -7 | 0005 |
| `v8/src/wasm/module-compiler.cc` | +23 -2 | 0005 |
| `v8/src/wasm/module-compiler.h` | +2 -1 | 0005 |
| `v8/src/wasm/module-instantiate.cc` | +5 -0 | 0005 |
| `v8/src/wasm/wasm-code-manager.cc` | +196 -26 | 0005 |
| `v8/src/wasm/wasm-code-manager.h` | +15 -0 | 0005 |
| `v8/src/wasm/wasm-debug.cc` | +8 -0 | 0005 |
| `v8/src/wasm/wasm-engine.cc` | +42 -1 | 0005 |
| `v8/src/wasm/wasm-engine.h` | +6 -0 | 0005 |
| `v8/src/wasm/wasm-import-wrapper-cache.cc` | +1 -0 | 0005 |
| `v8/src/wasm/wasm-module.cc` | +6 -0 | 0005 |
| `v8/src/wasm/wasm-serialization.cc` | +26 -6 | 0005 |
| `v8/src/wasm/wasm-wrapper-cache-inl.h` | +35 -6 | 0005 |
| `v8/src/wasm/wasm-wrapper-cache.h` | +1 -0 | 0005 |

## V8: files that Solen adds (8)

| File | Lines | Patches |
| --- | --- | --- |
| `v8/include/v8-reserved-cage.h` | +28 -0 | 0006 |
| `v8/include/v8-signed-code.h` | +42 -0 | 0005 |
| `v8/src/codegen/code-archive.cc` | +613 -0 | 0005 |
| `v8/src/codegen/code-archive.h` | +66 -0 | 0005 |
| `v8/src/codegen/signed-code.cc` | +1230 -0 | 0005 |
| `v8/src/codegen/signed-code.h` | +222 -0 | 0005 |
| `v8/src/wasm/signed-wasm-code.cc` | +255 -0 | 0005 |
| `v8/src/wasm/signed-wasm-code.h` | +83 -0 | 0005 |
