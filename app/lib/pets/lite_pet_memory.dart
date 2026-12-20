import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

part 'lite_pet_memory_model.dart';

/// One app-local owner, independent of the selected appearance and chat host.
final litePetMemoryProvider = FutureProvider<LitePetMemory>((ref) async {
  final support = await getApplicationSupportDirectory();
  final owner = await LitePetMemory.open(Directory('${support.path}/lite-pet'));
  if (!ref.mounted) {
    owner.dispose();
    throw StateError('Lite pet memory owner closed');
  }
  ref.onDispose(owner.dispose);
  return owner;
});

const litePetMemoryBackupSuffix = '.dshpet-memory.json';
const litePetMemoryMaxBackupBytes = 64 * 1024 * 1024;

/// No chat sessions, companion stores, or model providers are read or written
/// here. Consumers should share this owner rather than opening the same file
/// concurrently.
class LitePetMemory extends ChangeNotifier {
  LitePetMemory._(this._file, this._state, this._now);

  final File _file;
  final DateTime Function() _now;
  _LitePetState _state;
  Future<void> _tail = Future.value();
  bool _disposed = false;

  static Future<LitePetMemory> open(Directory root, {DateTime Function()? now}) async {
    final file = File('${root.path}/memory.json');
    final state = await file.exists() ? _LitePetState.decode(await file.readAsString()) : const _LitePetState();
    return LitePetMemory._(file, state, now ?? DateTime.now);
  }

  LitePetPersona get persona => _state.persona;
  List<LitePetMessage> get history => _state.history;
  List<LitePetFact> get memories => _state.memories;
  List<LitePetInteraction> get interactions => _state.interactions;
  LitePetMood get mood => _state.mood;

  Future<void> savePersona(LitePetPersona persona) => _change((state) => state.copyWith(persona: persona));

  /// A delayed reply can anchor itself to the user message that started it.
  /// Clearing or replacing the archive must not let that reply resurrect it.
  Future<LitePetMessage?> appendMessage(LitePetRole role, String text, {LitePetMessage? after}) => _enqueue(() async {
    if (text.trim().isEmpty || (after != null && !_state.history.contains(after))) return null;
    final message = LitePetMessage(role, text, _now());
    await _save(_state.copyWith(history: [..._state.history, message]));
    return message;
  });

  Future<void> clearHistory() => _change((state) => state.copyWith(history: []));

  Future<void> addMemory(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return Future.value();
    return _change((state) {
      if (state.memories.any((fact) => fact.text == trimmed)) return state;
      final id = state.nextMemoryId;
      return state.copyWith(memories: [...state.memories, LitePetFact(id, trimmed, _now())], nextMemoryId: id + 1);
    });
  }

  Future<void> removeMemory(int id) =>
      _change((state) => state.copyWith(memories: state.memories.where((fact) => fact.id != id)));

  Future<void> clearMemories() => _change((state) => state.copyWith(memories: []));

  Future<void> clearAllMemory() =>
      _change((state) => state.copyWith(history: [], memories: [], interactions: [], mood: LitePetMood.calm));

  Future<void> recordInteraction(LitePetInteractionKind kind, {LitePetMessage? after, LitePetMood? mood}) =>
      _change((state) {
        if (after != null && !state.history.contains(after)) return state;
        return state.copyWith(interactions: [...state.interactions, LitePetInteraction(kind, _now())], mood: mood);
      });

  Future<void> setMood(LitePetMood mood) => _change((state) => state.mood == mood ? state : state.copyWith(mood: mood));

  /// Explicit export. This file contains private pet dialogue and memories in
  /// plaintext; the caller should only save it where the user asks.
  Future<void> exportBackup(File file) => _enqueue(() => _write(file, _state, isBackup: true));

  /// Replaces only the pet archive. The caller should confirm the replacement.
  /// Decode everything before writing so an unrelated or invalid file changes nothing.
  Future<void> restoreBackup(File file) => _enqueue(() async {
    if (await file.length() > litePetMemoryMaxBackupBytes) {
      throw const FormatException('Lite pet memory backup is too large');
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in file.openRead()) {
      if (bytes.length + chunk.length > litePetMemoryMaxBackupBytes) {
        throw const FormatException('Lite pet memory backup is too large');
      }
      bytes.add(chunk);
    }
    final state = _LitePetState.decode(utf8.decode(bytes.takeBytes()));
    await _save(state);
  });

  Future<void> _change(_LitePetState Function(_LitePetState) change) => _enqueue(() async {
    final next = change(_state);
    if (!identical(next, _state)) await _save(next);
  });

  Future<void> _save(_LitePetState state) async {
    await _write(_file, state);
    _state = state;
    if (!_disposed) notifyListeners();
  }

  Future<T> _enqueue<T>(Future<T> Function() work) {
    if (_disposed) return Future.error(StateError('Lite pet memory owner closed'));
    final done = _tail.then((_) => work());
    // A failed write must not poison later writes or publish unsaved state.
    _tail = done.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return done;
  }

  static Future<void> _write(File target, _LitePetState state, {bool isBackup = false}) async {
    final bytes = utf8.encode(jsonEncode(state.toJson()));
    if (isBackup && bytes.length > litePetMemoryMaxBackupBytes) {
      throw const FormatException('Lite pet memory backup is too large');
    }
    await target.parent.create(recursive: true);
    // Stage on the same filesystem; only replace the visible file after flush.
    final staging = await target.parent.createTemp('.lite-pet-');
    final temp = File('${staging.path}/memory.json');
    try {
      await temp.writeAsBytes(bytes, flush: true);
      await temp.rename(target.path);
    } finally {
      try {
        await staging.delete(recursive: true);
      } on FileSystemException {
        // Cleanup must not change the result of the primary write.
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
