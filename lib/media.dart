/// Media session and background audio on Gizlet OS.
///
/// Report what is playing with a [GizletMediaSession] and handle the commands
/// the system sends from the FN menu, the Now Playing page, headphones and
/// Bluetooth remotes. Apps that declare `background = ["audio"]` in
/// `gizlet.toml` can keep playing while the player is on the home screen.
///
/// The Gizlet runner (`gizlet/flutter-pi`) connects to the system for you.
/// Everything here is a no-op where it isn't available (other platforms, older
/// runners, or before Gizlet OS has the system service), so apps can call it
/// unconditionally.
///
/// Lifecycle uses Flutter's own [AppLifecycleState]: the FN menu opening is
/// `inactive`, going to the background is `hidden`, coming back is `resumed`.
library;

import 'dart:async';

import 'package:flutter/services.dart';

/// A command the app supports; see [GizletMediaSession.setActions].
enum MediaAction {
  play('play'),
  pause('pause'),
  next('next'),
  previous('previous'),
  seek('seek'),
  skipTo('skipto'),
  stop('stop');

  const MediaAction(this.wireName);

  /// The name used on the `gizlet/media` channel.
  final String wireName;
}

/// Playback state; see [GizletMediaSession.setState].
enum MediaState {
  playing('playing'),
  paused('paused'),
  stopped('stopped');

  const MediaState(this.wireName);

  /// The name used on the `gizlet/media` channel.
  final String wireName;
}

/// What is playing now.
class MediaInfo {
  const MediaInfo({
    this.title,
    this.artist,
    this.album,
    this.artPath,
    this.duration,
  });

  /// Up to 200 bytes of UTF-8 each; longer text is cut.
  final String? title;
  final String? artist;
  final String? album;

  /// Absolute path of a PNG or JPEG cover, at most 2 MiB.
  final String? artPath;

  /// Length of the track. [Duration.zero] marks a live stream (no progress
  /// bar); `null` means unknown.
  final Duration? duration;

  Map<String, Object?> toMap() => {
    'title': title,
    'artist': artist,
    'album': album,
    'artPath': artPath,
    'duration': duration == null ? null : _seconds(duration!),
  };
}

/// An entry of the list shown on the Now Playing page.
class MediaItem {
  const MediaItem({required this.title, this.subtitle});

  final String title;
  final String? subtitle;

  Map<String, Object?> toMap() => {'title': title, 'subtitle': subtitle};
}

/// A command from the system: the FN menu, the Now Playing page, headphone
/// buttons, a Bluetooth remote or a media key.
sealed class MediaCommand {
  const MediaCommand();
}

final class MediaPlay extends MediaCommand {
  const MediaPlay();
}

final class MediaPause extends MediaCommand {
  const MediaPause();
}

final class MediaNext extends MediaCommand {
  const MediaNext();
}

final class MediaPrevious extends MediaCommand {
  const MediaPrevious();
}

final class MediaStop extends MediaCommand {
  const MediaStop();
}

/// Seek to an absolute position.
final class MediaSeek extends MediaCommand {
  const MediaSeek(this.seconds);

  final double seconds;

  Duration get position => Duration(
    microseconds: (seconds * Duration.microsecondsPerSecond).round(),
  );
}

/// Play item [index] of the list set with [GizletMediaSession.setList].
final class MediaSkipTo extends MediaCommand {
  const MediaSkipTo(this.index);

  final int index;
}

/// The connection to the system, as returned by
/// [GizletMediaSession.getStatus].
class MediaStatus {
  const MediaStatus({
    required this.connected,
    required this.otherAudioPlaying,
    required this.volume,
  });

  /// Whether the runner is connected to Gizlet OS's system service.
  final bool connected;

  /// Whether another app or service is playing.
  final bool otherAudioPlaying;

  /// The app's music volume (0–1). The runner already applies it to the
  /// app's audio and video players.
  final double volume;
}

/// The app's media session on Gizlet OS.
///
/// The first [setState] creates the session; it shows up in the FN menu and on
/// the Now Playing page, and "Home, keep playing" is offered while it is
/// [MediaState.playing]. Report state changes accurately. The runner sends the
/// whole session again if the system service restarts.
///
/// All instances share one session per app.
class GizletMediaSession {
  GizletMediaSession();

  static const MethodChannel _channel = MethodChannel('gizlet/media');
  static final _MediaEvents _events = _MediaEvents(
    const EventChannel('gizlet/media/events'),
    () => _channel.invokeMethod<Object?>('getStatus'),
  );

  /// The commands the app handles. The FN menu and the Now Playing page only
  /// show these buttons; list items can only be chosen with
  /// [MediaAction.skipTo].
  Future<void> setActions(Set<MediaAction> actions) => _invoke('setActions', {
    'actions': [
      for (final action in MediaAction.values)
        if (actions.contains(action)) action.wireName,
    ],
  });

  /// Track info. Fields left `null` are cleared.
  Future<void> setInfo(MediaInfo info) => _invoke('setInfo', info.toMap());

  /// The list shown on the right of the Now Playing page, under [heading]
  /// ("频道", "播放队列"). An empty [items] removes the list. At most 200 items.
  Future<void> setList(String heading, List<MediaItem> items) =>
      _invoke('setList', {
        'heading': heading,
        'items': [for (final item in items) item.toMap()],
      });

  /// Index into the list of what plays now; `null` when it isn't in the list.
  Future<void> setCurrent(int? index) =>
      _invoke('setCurrent', {'index': index ?? -1});

  /// Playback state and, when known, the position. The system advances the
  /// position itself while playing.
  Future<void> setState(MediaState state, {Duration? position}) =>
      _invoke('setState', {
        'state': state.wireName,
        'position': position == null ? null : _seconds(position),
      });

  /// Ends the session and forgets everything that was set.
  Future<void> end() => _invoke('end');

  /// The connection state, whether other audio plays, and the music volume.
  Future<MediaStatus> getStatus() async {
    Map<Object?, Object?>? status;
    try {
      status = await _channel.invokeMapMethod<Object?, Object?>('getStatus');
    } on MissingPluginException {
      status = null;
    }
    return MediaStatus(
      connected: status?['connected'] == true,
      otherAudioPlaying: status?['otherAudioPlaying'] == true,
      volume: (status?['volume'] as num?)?.toDouble() ?? 1.0,
    );
  }

  /// Commands from the system.
  Stream<MediaCommand> get commands => _events.stream
      .where((event) => event['type'] == 'command')
      .map(_parseCommand)
      .where((command) => command != null)
      .cast<MediaCommand>();

  /// Whether another app or service is playing; starts with the current value.
  /// Games can turn their own music off while it is `true`.
  Stream<bool> get otherAudioPlaying => _events
      .valueStream(
        'otherAudio',
        () => _events.otherAudioPlaying,
        (event) => event['playing'] == true,
      )
      .distinct();

  /// The app's music volume (0–1); starts with the current value. The runner
  /// already applies it to the app's audio and video players.
  Stream<double> get volume => _events
      .valueStream(
        'volume',
        () => _events.volume,
        (event) => (event['value'] as num?)?.toDouble() ?? 1.0,
      )
      .distinct();

  Future<void> _invoke(String method, [Map<String, Object?>? arguments]) async {
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } on MissingPluginException {
      // Not on Gizlet OS, or a runner without media session support.
    }
  }

  static MediaCommand? _parseCommand(Map<Object?, Object?> event) {
    switch (event['command']) {
      case 'play':
        return const MediaPlay();
      case 'pause':
        return const MediaPause();
      case 'next':
        return const MediaNext();
      case 'previous':
        return const MediaPrevious();
      case 'stop':
        return const MediaStop();
      case 'seek':
        final seconds = event['seconds'];
        return seconds is num ? MediaSeek(seconds.toDouble()) : null;
      case 'skipto':
        final index = event['index'];
        return index is int ? MediaSkipTo(index) : null;
      default:
        return null;
    }
  }
}

double _seconds(Duration duration) =>
    duration.inMicroseconds / Duration.microsecondsPerSecond;

/// One listener on the event channel shared by every session and stream, so
/// the runner sees a single subscription. Remembers the last values while
/// someone listens.
class _MediaEvents {
  _MediaEvents(this._channel, this._probe);

  final EventChannel _channel;

  /// Throws [MissingPluginException] where the runner has no media support,
  /// so the event channel isn't listened to (which would log an error).
  final Future<Object?> Function() _probe;

  StreamSubscription<Object?>? _subscription;
  int _generation = 0;
  late final StreamController<Map<Object?, Object?>> _controller =
      StreamController.broadcast(onListen: _start, onCancel: _stop);

  bool? otherAudioPlaying;
  double? volume;

  Stream<Map<Object?, Object?>> get stream => _controller.stream;

  /// Events of [type] mapped with [value], starting with the [current] one.
  Stream<T> valueStream<T>(
    String type,
    T? Function() current,
    T Function(Map<Object?, Object?> event) value,
  ) => Stream.multi((controller) {
    final subscription = stream.listen(
      (event) {
        if (event['type'] == type) controller.add(value(event));
      },
      onError: controller.addError,
      onDone: controller.close,
    );
    final known = current();
    if (known != null) controller.add(known);
    controller.onCancel = subscription.cancel;
  });

  Future<void> _start() async {
    final generation = ++_generation;
    try {
      await _probe();
    } on MissingPluginException {
      return;
    } on PlatformException {
      // The channel exists; listen anyway.
    }
    if (generation != _generation || !_controller.hasListener) return;
    _subscription = _channel.receiveBroadcastStream().listen((event) {
      if (event is! Map) return;
      switch (event['type']) {
        case 'otherAudio':
          otherAudioPlaying = event['playing'] == true;
        case 'volume':
          volume = (event['value'] as num?)?.toDouble();
        case 'connected':
          // Without the system service nothing else plays; tell listeners
          // too, in case the runner doesn't send that itself.
          if (event['connected'] != true && otherAudioPlaying == true) {
            otherAudioPlaying = false;
            _controller.add({'type': 'otherAudio', 'playing': false});
          }
      }
      _controller.add(event);
    }, onError: _controller.addError);
  }

  Future<void> _stop() async {
    _generation++;
    final subscription = _subscription;
    _subscription = null;
    otherAudioPlaying = null;
    volume = null;
    await subscription?.cancel();
  }
}
