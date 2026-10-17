import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_midi_pro/flutter_midi_pro_method_channel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('flutter_midi_pro');
  final calls = <MethodCall>[];
  final platform = MethodChannelFlutterMidiPro();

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

  test('sends unload and dispose commands', () async {
    await platform.unloadSoundfont(12, resetPresets: false);
    await platform.dispose();

    expect(calls[0].method, 'unloadSoundfont');
    expect(calls[0].arguments, {'sfId': 12, 'resetPresets': false});
    expect(calls[1].method, 'dispose');
  });
}
