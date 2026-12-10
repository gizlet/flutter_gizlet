# Flutter Gizlet

`flutter_gizlet` builds release packages for the Gizlet Store from existing
Flutter applications. Develop and debug on your computer with `flutter run`.
Build the ARM64 `.gzl` in CI and publish it with the Gizlet Store workflow.
Players install from the Store in the Launcher.

## Build an app

Use Flutter **3.47.0** to build the initial release. On Apple Silicon, the upstream
AOT compiler runs through Rosetta. The package targets ARM64 Gizlet OS runtime 1.

Add `gizlet.toml` beside your app's `pubspec.yaml` and declare the ARM64 package:

```toml
id = "io.example.hello"
name = "Hello"
version = "0.1.0"
runtime = 1

[[packages]]
target = "aarch64-unknown-linux-gnu"
tier = "lite"
entry = "flutter-pi"
```

From the Flutter app directory:

```sh
flutter pub global activate flutter_gizlet
flutter pub global run flutter_gizlet build --arch=arm64 --cpu=generic --release
```

Pass `--logical-size=640x480` on handhelds with larger panels when you want
Flutter to render at a fixed logical resolution and let the display controller
scale the frame via DRM/KMS.

The command writes a `.gzl` under `build/gizlet/`. In GitHub Actions, upload that
file under the `gizlet-packages` artifact and call
[`gizlet/.github`'s Store release workflow](https://github.com/gizlet/.github#releasing-to-gizlet-store).
Give the package an icon and a description when preparing the Store listing.

The runner is built from [`gizlet/flutter-pi`](https://github.com/gizlet/flutter-pi)
with DRM/KMS, GStreamer audio and video playback (DMA-BUF zero-copy and
fullscreen DRM video overlay), and
[`gizlet-device-input` `v2.0.0`](https://github.com/gizlet/device-input) to read
handheld and controller controls using the Launcher's `GIZLET_INPUT_CONFIG`
mapping (or defaults with `GIZLET_SWAP_AB`). Mapped buttons, presses, sticks,
and triggers are streamed over the `gizlet/input` `EventChannel`. Wrap your app
in `GizletInputScope` from the `gizlet_device_input` package so Gizlet controls
drive focus, activation, and `GizletButtonIntent`s consistently across Gizlet OS
and web. Native desktop plugins need separate support in the embedded runner.

## Background audio and the media session

Music and radio apps can keep playing while the player is on the home screen.
Declare it in `gizlet.toml`; the build copies it into the package's
`manifest.json`:

```toml
background = ["audio"]
```

`audio` is the only value, and only apps (`kind = "app"`) may use it. The FN
menu then offers "Home, keep playing" while your media session is playing.

Report what plays with `GizletMediaSession` from
`package:flutter_gizlet/media.dart` (add `flutter_gizlet` to `dependencies`),
and handle the commands the system sends from the FN menu, the Now Playing
page, headphones, Bluetooth remotes and media keys:

```dart
import 'package:flutter_gizlet/media.dart';

final media = GizletMediaSession();
await media.setActions({MediaAction.play, MediaAction.pause, MediaAction.next,
    MediaAction.previous, MediaAction.skipTo, MediaAction.stop});
await media.setInfo(const MediaInfo(
  title: '城市夜跑电台',
  artist: 'Lofi · 24 小时',
  artPath: '/absolute/path/to/cover.png', // PNG or JPEG, at most 2 MiB
  duration: Duration.zero, // a live stream: no progress bar
));
// Optional: a list on the right of the Now Playing page.
await media.setList('频道', [
  for (final s in stations) MediaItem(title: s.name, subtitle: s.genre),
]);
await media.setCurrent(radio.index);
await media.setState(MediaState.playing);

media.commands.listen((command) async {
  switch (command) {
    case MediaPlay(): await radio.play();
    case MediaPause(): await radio.pause();
    case MediaNext(): await radio.nextStation();
    case MediaPrevious(): await radio.previousStation();
    case MediaSkipTo(:final index): await radio.tune(index);
    case MediaStop(): await radio.stop();
    case MediaSeek(:final position): await radio.seek(position);
  }
  await media.setCurrent(radio.index);
  await media.setState(radio.state, position: radio.position);
});
```

- The first `setState` creates the session. "Home, keep playing" is only
  offered while it is `MediaState.playing`, so report the state accurately.
  `end()` ends the session and forgets everything set before.
- `setInfo` clears the fields you leave `null`. A `duration` of
  `Duration.zero` marks a live stream; `null` means unknown.
- `setList` replaces the list (at most 200 items); an empty list removes it.
  Items can only be chosen when you declare `MediaAction.skipTo`.
- Text is cut to 200 bytes of UTF-8. Line breaks and tabs become spaces.
- `otherAudioPlaying` (`Stream<bool>`) tells games to turn their own music
  off while another app plays. `volume` (`Stream<double>`) is the app's music
  volume; the runner already multiplies it into every audio and video player,
  so you only need it for audio you mix yourself.
- Lifecycle uses Flutter's `AppLifecycleState`: the FN menu opening is
  `inactive`, going to the background is `hidden`, coming back is `resumed`.
  In the background the runner gives up the display and input and stops
  drawing; Dart, timers and GStreamer keep running. Release what you don't need
  on `hidden` if you want to save memory.
- When the audio output changes (headphones, Bluetooth, cast), the runner
  reopens the audio device of every player.

Everything is a no-op where it isn't available: on other platforms, with older
runners, or on Gizlet OS versions without the system service. You can call it
unconditionally.

## Development and release

The Dart CLI is in `bin/` and `lib/src/`; `lib/media.dart` is the media session
library for apps. `tool/build-runtime.sh` builds the ARM64
runner from pinned [`gizlet/flutter-pi`](https://github.com/gizlet/flutter-pi)
and `gizlet-device-input` `v2.0.0` commits with LTO and GStreamer audio/video
plugins enabled. `tool/ci.sh` checks a real Flutter AOT build and verifies the
resulting archive. CI runs on the organization's ARM64 runner. The release
workflow builds on GitHub-hosted runners when `main` contains an unpublished
package version.

The publishing job restores the credential from `secrets/pub.dev.enc.json`
using the organization's `SOPS_AGE_KEY`. The file contains Dart CLI OAuth
credentials for a pub.dev uploader and is encrypted with the age recipient
in `.sops.yaml`.
