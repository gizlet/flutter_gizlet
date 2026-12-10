## 0.3.1

- Upgrade the ARM64 runner's `gizlet-device-input` static library to `v2.0.0`
  (removing `text_mode` and adding Xbox BLE gamepad evdev mapping) and pin
  `gizlet/flutter-pi` to the matching `gizlet_input_read` call.

## 0.3.0

- Build the ARM64 runner from `gizlet/flutter-pi` with LTO, non-blocking KMS
  presentation, opt-in DRM/KMS logical render scaling, and built-in GStreamer
  audio/video plugins (with DMA-BUF zero-copy and fullscreen DRM video overlay).
- Add `--logical-size` (`WxH`) to `flutter_gizlet build` to package a
  `flutter-pi.conf` for hardware-scaled handheld rendering.

## 0.2.0

- Link `gizlet-device-input` (`v1.4.2`) in the ARM64 runner and stream mapped
  Gizlet buttons, presses, sticks, and triggers over the `gizlet/input`
  `EventChannel` (replacing the hardcoded key synthesizer).

## 0.1.0

- Build release Flutter bundles for ARM64 Gizlet OS and write Gizlet Store
  `.gzl` packages.
