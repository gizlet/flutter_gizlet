## 0.4.2

- Upgrade the ARM64 runner's `gizlet-device-input` static library to `v2.3.0`
  (prefer `gizlet-vpad/*` canonical Xbox 360 virtual gamepads, track analog
  trigger taps, and decode Linux `xpad` `BTN_NORTH`/`BTN_WEST` face buttons).

## 0.4.1

- Pin `gizlet/flutter-pi` with the media session fix: a track whose length is
  unknown (`duration: null`) clears the previous track's length on Gizlet OS,
  instead of keeping it for the progress bar and seeking.

## 0.4.0

- Add `package:flutter_gizlet/media.dart` with `GizletMediaSession`: report
  actions, track info, a list, the current item and the playback state to
  Gizlet OS, and receive `MediaCommand`s (`MediaPlay`, `MediaPause`,
  `MediaNext`, `MediaPrevious`, `MediaStop`, `MediaSeek`, `MediaSkipTo`), the
  `otherAudioPlaying` and `volume` streams over the `gizlet/media` channels.
  The package now depends on the Flutter SDK.
- Copy `background = ["audio"]` from `gizlet.toml` into `manifest.json`
  (`audio` is the only value).
- Pin `gizlet/flutter-pi` with the `app.sock` plugin: lifecycle for the FN
  menu and background mode (DRM master hand-over), the `gizlet/media`
  channels, the system music volume in every GStreamer player, and reopening
  the audio device when the output changes.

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
