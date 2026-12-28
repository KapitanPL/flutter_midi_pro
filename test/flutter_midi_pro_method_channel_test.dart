import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_midi_pro/flutter_midi_pro.dart';
import 'package:flutter_midi_pro/flutter_midi_pro_method_channel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('flutter_midi_pro');
  final calls = <MethodCall>[];
  final platform = MethodChannelFlutterMidiPro();
  final midi = MidiPro();

  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'ping':
          return 'pong';
        case 'nativePing':
          return 'native pong';
        case 'loadSoundfont':
          return 12;
        case 'listBanksAndPrograms':
          return <int, Map<int, String>>{
            0: {0: 'Piano', 4: 'Electric Piano'},
            128: {0: 'Drums'},
          };
        default:
          return null;
      }
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('exposes one facade for the process-wide native engine', () {
    expect(identical(MidiPro(), MidiPro()), isTrue);
  });

  test('uses the registered method-channel name for diagnostics', () async {
    expect(await platform.ping(), 'pong');
    expect(await platform.nativePing(), 'native pong');
    expect(calls.map((call) => call.method), ['ping', 'nativePing']);
  });

  test('sends the soundfont path and reset flag', () async {
    expect(
        await platform.loadSoundfont('/tmp/piano.sf2', resetPresets: true), 12);

    expect(calls.single.method, 'loadSoundfont');
    expect(calls.single.arguments, {
      'path': '/tmp/piano.sf2',
      'resetPresets': true,
    });
  });

  test('sends bank, program, channel, and soundfont selection', () async {
    await platform.selectInstrument(12, 3, 128, 9);

    expect(calls.single.method, 'selectInstrument');
    expect(calls.single.arguments, {
      'sfId': 12,
      'channel': 3,
      'bank': 128,
      'program': 9,
    });
  });

  test('converts nested platform maps into typed program maps', () async {
    final programs = await platform.listBanksAndPrograms(12);

    expect(programs, {
      0: {0: 'Piano', 4: 'Electric Piano'},
      128: {0: 'Drums'},
    });
    expect(calls.single.arguments, {'sfId': 12});
  });

  test('sends note-on and note-off commands', () async {
    await platform.playNote(2, 64, 100);
    await platform.stopNote(2, 64);

    expect(calls[0].method, 'playNote');
    expect(calls[0].arguments, {
      'channel': 2,
      'key': 64,
      'velocity': 100,
    });
    expect(calls[1].method, 'stopNote');
    expect(calls[1].arguments, {'channel': 2, 'key': 64});
  });

  test('starts a note with an ID and stops that ID', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'startNote') return 41;
      return null;
    });

    final noteId = await midi.startNote(key: 60, velocity: 100);
    await midi.stopNoteById(noteId);

    expect(noteId, 41);
    expect(calls[0].method, 'startNote');
    expect(calls[0].arguments, {
      'channel': 0,
      'key': 60,
      'velocity': 100,
    });
    expect(calls[1].method, 'stopNoteById');
    expect(calls[1].arguments, {'noteId': 41});
  });

  test('sends unload and dispose commands', () async {
    await platform.unloadSoundfont(12, resetPresets: false);
    await platform.dispose();

    expect(calls[0].method, 'unloadSoundfont');
    expect(calls[0].arguments, {'sfId': 12, 'resetPresets': false});
    expect(calls[1].method, 'dispose');
  });

  group('public argument validation', () {
    test('rejects invalid SoundFont paths and IDs before invoking the channel',
        () async {
      await expectLater(midi.loadSoundfont(''), throwsArgumentError);
      await expectLater(midi.listBanksAndPrograms(0), throwsArgumentError);
      await expectLater(midi.unloadSoundfont(-1), throwsArgumentError);
      expect(calls, isEmpty);
    });

    test('rejects invalid instrument selection values', () async {
      await expectLater(
        midi.selectInstrument(sfId: 1, channel: 16, bank: 0, program: 0),
        throwsArgumentError,
      );
      await expectLater(
        midi.selectInstrument(sfId: 1, channel: 0, bank: -1, program: 0),
        throwsArgumentError,
      );
      await expectLater(
        midi.selectInstrument(sfId: 1, channel: 0, bank: 0, program: 128),
        throwsArgumentError,
      );
      expect(calls, isEmpty);
    });

    test('rejects invalid note values', () async {
      await expectLater(
        midi.playNote(channel: -1, key: 60, velocity: 100),
        throwsArgumentError,
      );
      await expectLater(
        midi.playNote(channel: 0, key: 128, velocity: 100),
        throwsArgumentError,
      );
      await expectLater(
        midi.playNote(channel: 0, key: 60, velocity: 128),
        throwsArgumentError,
      );
      await expectLater(
        midi.stopNote(channel: 0, key: -1),
        throwsArgumentError,
      );
      expect(calls, isEmpty);
    });
  });
}
