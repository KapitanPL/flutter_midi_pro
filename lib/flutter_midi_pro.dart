import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_midi_pro/flutter_midi_pro_platform_interface.dart';
import 'package:path_provider/path_provider.dart';

/// A facade over the process-wide native MIDI engine.
///
/// Every construction returns the same facade because the Android implementation
/// owns one FluidSynth engine. Calling [dispose] therefore disposes shared engine
/// state, not resources belonging to one Dart reference.
class MidiPro {
  static final MidiPro _instance = MidiPro._();

  factory MidiPro() => _instance;

  MidiPro._();

  void _validateSoundfontId(int sfId) {
    if (sfId <= 0) {
      throw ArgumentError.value(sfId, 'sfId', 'must be greater than zero');
    }
  }

  void _validateChannel(int channel) {
    if (channel < 0 || channel > 15) {
      throw ArgumentError.value(channel, 'channel', 'must be between 0 and 15');
    }
  }

  void _validateMidiValue(int value, String name) {
    if (value < 0 || value > 127) {
      throw ArgumentError.value(value, name, 'must be between 0 and 127');
    }
  }

  Future<String> ping() async {
    return FlutterMidiProPlatform.instance.ping();
  }

  Future<void> loadNativeLibrary() async {
    return FlutterMidiProPlatform.instance.loadNativeLibrary();
  }

  Future<String> nativePing() async {
    return FlutterMidiProPlatform.instance.nativePing();
  }

  Future<void> init() async {
    return FlutterMidiProPlatform.instance.init();
  }

  /// Loads a soundfont file from the specified path.
  /// Returns the soundfont ID.
  Future<int> loadSoundfont(String path, {bool? resetPresets}) async {
    if (path.isEmpty || path == '/') {
      throw ArgumentError.value(path, 'path', 'must identify a SoundFont file');
    }
    String finalPath = '';
    if (path.startsWith('assets')) {
      final tempDir = await getTemporaryDirectory();
      final tempFile = File('${tempDir.path}/${path.split('/').last}');

      if (await tempFile.exists() && await tempFile.length() > 0) {
        finalPath = tempFile.path;
      }

      if (finalPath.isEmpty) {
        final byteData = await rootBundle.load(path);
        await tempFile.writeAsBytes(
          byteData.buffer.asUint8List(
            byteData.offsetInBytes,
            byteData.lengthInBytes,
          ),
        );
        finalPath = tempFile.path;
      }
    } else if (path.isNotEmpty && path != '/') {
      finalPath = path;
    }

    return FlutterMidiProPlatform.instance
        .loadSoundfont(finalPath, resetPresets: resetPresets);
  }

  /// Selects an instrument on the specified soundfont.
  /// The soundfont ID is the ID returned by the [loadSoundfont] method.
  /// The channel is a number from 1 to 16.
  /// The bank number is the bank number of the instrument on the soundfont.
  /// The program number is the program number of the instrument on the soundfont.
  /// This is the same as the patch number.
  /// If the soundfont does not have banks, set the bank number to 0.
  Future<void> selectInstrument({
    /// The soundfont ID. First soundfont loaded is 1.
    required int sfId,

    /// The program number of the instrument on the soundfont.
    /// This is the same as the patch number.
    required int program,

    /// The MIDI channel. This is a number from 0 to 15. Channel numbers start at 0.
    int channel = 0,

    /// The bank number of the instrument on the soundfont. If the soundfont does not
    /// have banks, set this to 0.
    int bank = 0,
  }) async {
    _validateSoundfontId(sfId);
    _validateChannel(channel);
    if (bank < 0 || bank > 16383) {
      throw ArgumentError.value(bank, 'bank', 'must be between 0 and 16383');
    }
    _validateMidiValue(program, 'program');
    return FlutterMidiProPlatform.instance
        .selectInstrument(sfId, channel, bank, program);
  }

  Future<Map<int, Map<int, String>>> listBanksAndPrograms(int sfId) async {
    _validateSoundfontId(sfId);
    return FlutterMidiProPlatform.instance.listBanksAndPrograms(sfId);
  }

  /// Plays a note on the specified channel.
  /// The channel is a number from 0 to 15.
  /// The key is the MIDI note number. This is a number from 0 to 127.
  /// The velocity is the velocity of the note. This is a number from 0 to 127.
  /// A velocity of 127 is the maximum velocity.
  /// The note will continue to play until it is stopped.
  /// To stop the note, use the [stopNote] method.
  Future<void> playNote({
    /// The MIDI channel. This is a number from 0 to 15. Channel numbers start at 0.
    int channel = 0,

    /// The MIDI note number. This is a number from 0 to 127.
    required int key,

    /// The velocity of the note. This is a number from 0 to 127.
    required int velocity,
  }) async {
    _validateChannel(channel);
    _validateMidiValue(key, 'key');
    _validateMidiValue(velocity, 'velocity');
    return FlutterMidiProPlatform.instance.playNote(channel, key, velocity);
  }

  /// Starts a note and returns an ID that can be used to stop this exact note.
  ///
  /// Unlike [stopNote], this remains unambiguous when multiple notes have the
  /// same channel and MIDI key.
  Future<int> startNote({
    int channel = 0,
    required int key,
    required int velocity,
  }) async {
    _validateChannel(channel);
    _validateMidiValue(key, 'key');
    _validateMidiValue(velocity, 'velocity');
    return FlutterMidiProPlatform.instance.startNote(channel, key, velocity);
  }

  /// Stops a note on the specified channel.
  /// The channel is a number from 0 to 15.
  /// The key is the MIDI note number. This is a number from 0 to 127.
  /// The note will stop playing.
  /// To play the note again, use the [playNote] method.
  /// To stop all notes on a channel, use the [stopAllNotes] method.
  Future<void> stopNote({
    /// The MIDI channel. This is a number from 0 to 15. Channel numbers start at 0.
    int channel = 0,

    /// The MIDI note number. This is a number from 0 to 127.
    required int key,
  }) async {
    _validateChannel(channel);
    _validateMidiValue(key, 'key');
    return FlutterMidiProPlatform.instance.stopNote(channel, key);
  }

  /// Stops the exact note returned by [startNote].
  Future<void> stopNoteById(int noteId) async {
    if (noteId <= 0) {
      throw ArgumentError.value(noteId, 'noteId', 'must be greater than zero');
    }
    return FlutterMidiProPlatform.instance.stopNoteById(noteId);
  }

  /// Unloads a soundfont from memory.
  /// The soundfont ID is the ID returned by the [loadSoundfont] method.
  /// If resetPresets is true, the presets will be reset to the default values.
  Future<void> unloadSoundfont(int sfId, {bool? resetPresets}) async {
    _validateSoundfontId(sfId);
    return FlutterMidiProPlatform.instance
        .unloadSoundfont(sfId, resetPresets: resetPresets);
  }

  /// Disposes of the FlutterMidiPro instance.
  /// This should be called when the instance is no longer needed.
  /// This will stop all notes and unload all soundfonts.
  /// This will also release all resources used by the instance.
  /// After disposing of the instance, the instance should not be used again.
  ///
  Future<void> dispose() async {
    return FlutterMidiProPlatform.instance.dispose();
  }

  /// Stops all notes on the specified channel.
  /// The channel is a number from 0 to 15.
  /// All notes on the channel will stop playing.
  Future<void> stopAllNotes({
    /// The MIDI channel. This is a number from 0 to 15. Channel numbers start at 0.
    required int channel,
  }) async {
    _validateChannel(channel);
    for (int i = 0; i < 128; i++) {
      await stopNote(
        channel: channel,
        key: i,
      );
    }
  }
}
