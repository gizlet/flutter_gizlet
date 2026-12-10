import 'package:flutter/services.dart';
import 'package:flutter_gizlet/media.dart';
import 'package:flutter_test/flutter_test.dart';

const methods = MethodChannel('gizlet/media');
const events = EventChannel('gizlet/media/events');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late List<MethodCall> calls;
  MockStreamHandlerEventSink? sink;
  late int listens;

  setUp(() {
    calls = [];
    sink = null;
    listens = 0;
    messenger.setMockMethodCallHandler(methods, (call) async {
      calls.add(call);
      if (call.method == 'getStatus') {
        return {'connected': true, 'otherAudioPlaying': true, 'volume': 0.8};
      }
      return null;
    });
    messenger.setMockStreamHandler(
      events,
      MockStreamHandler.inline(
        onListen: (arguments, events) {
          listens++;
          sink = events;
          // The runner starts every listener from the current state.
          events.success({'type': 'connected', 'connected': true});
          events.success({'type': 'otherAudio', 'playing': false});
          events.success({'type': 'volume', 'value': 0.8});
        },
        onCancel: (arguments) => sink = null,
      ),
    );
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(methods, null);
    messenger.setMockStreamHandler(events, null);
  });

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('sends the session over gizlet/media', () async {
    final media = GizletMediaSession();
    await media.setActions({
      MediaAction.stop,
      MediaAction.play,
      MediaAction.skipTo,
      MediaAction.previous,
      MediaAction.next,
      MediaAction.pause,
    });
    await media.setInfo(
      const MediaInfo(
        title: '城市夜跑电台',
        artist: 'Lofi · 24 小时',
        artPath: '/data/art/1.png',
        duration: Duration.zero,
      ),
    );
    await media.setList('频道', const [
      MediaItem(title: '城市夜跑电台', subtitle: 'Lofi · 24 小时'),
      MediaItem(title: '深夜新闻'),
    ]);
    await media.setCurrent(3);
    await media.setCurrent(null);
    await media.setState(MediaState.playing);
    await media.setState(
      MediaState.paused,
      position: const Duration(seconds: 12, milliseconds: 500),
    );
    await media.setInfo(const MediaInfo(title: 'x', duration: null));
    await media.end();

    expect(calls.map((call) => call.method), [
      'setActions',
      'setInfo',
      'setList',
      'setCurrent',
      'setCurrent',
      'setState',
      'setState',
      'setInfo',
      'end',
    ]);
    expect(calls[0].arguments, {
      'actions': ['play', 'pause', 'next', 'previous', 'skipto', 'stop'],
    });
    expect(calls[1].arguments, {
      'title': '城市夜跑电台',
      'artist': 'Lofi · 24 小时',
      'album': null,
      'artPath': '/data/art/1.png',
      'duration': 0.0,
    });
    expect(calls[2].arguments, {
      'heading': '频道',
      'items': [
        {'title': '城市夜跑电台', 'subtitle': 'Lofi · 24 小时'},
        {'title': '深夜新闻', 'subtitle': null},
      ],
    });
    expect(calls[3].arguments, {'index': 3});
    expect(calls[4].arguments, {'index': -1});
    expect(calls[5].arguments, {'state': 'playing', 'position': null});
    expect(calls[6].arguments, {'state': 'paused', 'position': 12.5});
    expect((calls[7].arguments as Map)['duration'], isNull);
    expect(calls[8].arguments, isNull);
  });

  test('reports the status', () async {
    final status = await GizletMediaSession().getStatus();
    expect(status.connected, isTrue);
    expect(status.otherAudioPlaying, isTrue);
    expect(status.volume, 0.8);
  });

  test('turns events into commands', () async {
    final media = GizletMediaSession();
    final received = <MediaCommand>[];
    final subscription = media.commands.listen(received.add);
    await settle();
    expect(listens, 1);

    for (final event in [
      {'type': 'command', 'command': 'play', 'seconds': null, 'index': null},
      {'type': 'command', 'command': 'pause'},
      {'type': 'command', 'command': 'next'},
      {'type': 'command', 'command': 'previous'},
      {'type': 'command', 'command': 'stop'},
      {'type': 'command', 'command': 'seek', 'seconds': 83.25},
      {'type': 'command', 'command': 'skipto', 'index': 3},
      {'type': 'command', 'command': 'rewind'},
      {'type': 'command', 'command': 'seek', 'seconds': null},
      {'type': 'volume', 'value': 0.5},
    ]) {
      sink!.success(event);
    }
    await settle();

    expect(received, hasLength(7));
    expect(received[0], isA<MediaPlay>());
    expect(received[1], isA<MediaPause>());
    expect(received[2], isA<MediaNext>());
    expect(received[3], isA<MediaPrevious>());
    expect(received[4], isA<MediaStop>());
    final seek = received[5] as MediaSeek;
    expect(seek.seconds, 83.25);
    expect(seek.position, const Duration(seconds: 83, milliseconds: 250));
    expect((received[6] as MediaSkipTo).index, 3);

    // Exhaustive switch over the sealed commands, as apps write it.
    String describe(MediaCommand command) => switch (command) {
      MediaPlay() => 'play',
      MediaPause() => 'pause',
      MediaNext() => 'next',
      MediaPrevious() => 'previous',
      MediaStop() => 'stop',
      MediaSeek(:final seconds) => 'seek $seconds',
      MediaSkipTo(:final index) => 'skipto $index',
    };
    expect(received.map(describe).last, 'skipto 3');

    await subscription.cancel();
    await settle();
    expect(sink, isNull);
  });

  test(
    'streams other audio and volume, starting from the current value',
    () async {
      final media = GizletMediaSession();
      final otherAudio = <bool>[];
      final volumes = <double>[];
      final commands = media.commands.listen((_) {});
      final otherAudioSubscription = media.otherAudioPlaying.listen(
        otherAudio.add,
      );
      await settle();

      sink!.success({'type': 'otherAudio', 'playing': true});
      sink!.success({'type': 'otherAudio', 'playing': true});
      sink!.success({'type': 'otherAudio', 'playing': false});
      await settle();
      expect(otherAudio, [false, true, false]);

      // A later listener gets the last value first; one event channel listener
      // is shared by everything.
      sink!.success({'type': 'volume', 'value': 0.25});
      await settle();
      final volumeSubscription = media.volume.listen(volumes.add);
      final second = <bool>[];
      final secondSubscription = GizletMediaSession().otherAudioPlaying.listen(
        second.add,
      );
      await settle();
      expect(volumes, [0.25]);
      expect(second, [false]);
      expect(listens, 1);

      sink!.success({'type': 'volume', 'value': 1});
      await settle();
      expect(volumes, [0.25, 1.0]);

      await secondSubscription.cancel();
      await volumeSubscription.cancel();
      await otherAudioSubscription.cancel();
      await commands.cancel();
      await settle();
      expect(sink, isNull);
    },
  );

  test('other audio stops when the system service disconnects', () async {
    final media = GizletMediaSession();
    final otherAudio = <bool>[];
    final subscription = media.otherAudioPlaying.listen(otherAudio.add);
    await settle();

    sink!.success({'type': 'otherAudio', 'playing': true});
    sink!.success({'type': 'connected', 'connected': false});
    await settle();
    expect(otherAudio, [false, true, false]);

    // Later listeners start from false as well.
    final later = <bool>[];
    final laterSubscription = media.otherAudioPlaying.listen(later.add);
    await settle();
    expect(later, [false]);

    await laterSubscription.cancel();
    await subscription.cancel();
  });

  test('does nothing where the runner has no media support', () async {
    messenger.setMockMethodCallHandler(methods, null);
    messenger.setMockStreamHandler(events, null);

    final media = GizletMediaSession();
    await media.setActions({MediaAction.play});
    await media.setInfo(const MediaInfo(title: 'x'));
    await media.setList('', const []);
    await media.setCurrent(0);
    await media.setState(MediaState.stopped);
    await media.end();

    final status = await media.getStatus();
    expect(status.connected, isFalse);
    expect(status.otherAudioPlaying, isFalse);
    expect(status.volume, 1.0);

    final received = <Object>[];
    final errors = <Object>[];
    final subscription = media.commands.listen(
      received.add,
      onError: errors.add,
    );
    final volumeSubscription = media.volume.listen(received.add);
    await settle();
    await settle();
    expect(received, isEmpty);
    expect(errors, isEmpty);
    await subscription.cancel();
    await volumeSubscription.cancel();
  });
}
