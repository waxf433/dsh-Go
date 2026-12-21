import 'dart:convert';
import 'dart:io';

import '../companion/companion_light.dart';
import '../pets/lite_pet_memory.dart';
import '../pets/pet_prefs.dart';

abstract interface class LitePetProactiveLedger {
  /// Null is a confirmed absent ledger; storage errors fail closed.
  Future<String?> read();
  Future<void> write(String json);
}

/// Keep only proactive quota timestamps in a pet-private sibling file.
class LitePetProactiveFileLedger implements LitePetProactiveLedger {
  const LitePetProactiveFileLedger(this.file);
  final File file;

  @override
  Future<String?> read() async => await file.exists() ? file.readAsString() : null;

  @override
  Future<void> write(String json) async {
    await file.parent.create(recursive: true);
    final staging = await file.parent.createTemp('.pet-proactive-');
    final temp = File('${staging.path}/ledger.json');
    try {
      await temp.writeAsString(json, flush: true);
      await temp.rename(file.path);
    } finally {
      try {
        await staging.delete(recursive: true);
      } on FileSystemException {
        // The committed ledger remains authoritative when staging cleanup fails.
      }
    }
  }
}

typedef LitePetProactiveGenerate = Future<String?> Function({
  required List<CompanionLine> lines,
  required String system,
  required bool Function() current,
});
typedef LitePetProactiveDeliver = Future<bool> Function(String text, int bubbleSeconds);

/// Produces at most one pet-only spontaneous line per eligible idle window.
class LitePetProactiveRuntime {
  LitePetProactiveRuntime({required this.ledger, DateTime Function()? now}) : now = now ?? DateTime.now;

  final LitePetProactiveLedger ledger;
  final DateTime Function() now;
  int _revision = 0;
  bool _busy = false;

  /// `eligible` rechecks visibility, idle policy, and active voice/chat/input.
  /// The caller owns private API selection and only invokes it when configured.
  Future<bool> trySpeak({
    required PetPrefs prefs,
    required LitePetMemory memory,
    required Duration idleFor,
    Duration minimumIdle = const Duration(minutes: 5),
    required bool Function() eligible,
    required LitePetProactiveGenerate generate,
    required LitePetProactiveDeliver deliver,
  }) async {
    final revision = ++_revision;
    bool current() {
      if (revision != _revision || !prefs.proactiveEnabled) return false;
      try {
        return eligible();
      } on Object {
        return false;
      }
    }

    if (!current() || _busy) return false;
    final pace = _pace(prefs.proactiveFrequency);
    DateTime instant;
    try {
      instant = now();
    } on Object {
      return false;
    }
    if (idleFor < minimumIdle || idleFor < Duration(milliseconds: pace.quietMs) || _quiet(instant, prefs)) return false;

    List<int>? history;
    try {
      history = _decode(await ledger.read());
    } on Object {
      return false;
    }
    if (!current() || _busy || history == null) return false;
    final epoch = instant.millisecondsSinceEpoch;
    if (history.any((time) => time > epoch)) return false;
    final recent = history.where((time) => epoch - time < const Duration(days: 1).inMilliseconds).toList();
    if (recent.length >= pace.maxPerDay || (recent.isNotEmpty && epoch - recent.last < pace.gapMs)) return false;

    _busy = true;
    try {
      final text = await generate(
        lines: [
          for (final message in memory.history.skip(memory.history.length > 12 ? memory.history.length - 12 : 0))
            if (message.role == LitePetRole.user) CompanionLine.user(message.text) else CompanionLine.her(message.text),
        ],
        system: jsonEncode({
          'instruction':
              'Speak briefly as this pet. This is an unsolicited greeting; do not use tools or claim outside access.',
          'persona': {
            'name': memory.persona.name,
            'personality': memory.persona.personality,
            'speechStyle': memory.persona.speechStyle,
            'userAddress': memory.persona.userAddress,
            'boundaries': memory.persona.boundaries,
          },
          'memories': [for (final fact in memory.memories) fact.text],
          'mood': memory.mood.name,
          'localTime': '${instant.hour.toString().padLeft(2, '0')}:${instant.minute.toString().padLeft(2, '0')}',
          'idleMinutes': idleFor.inMinutes,
          'activity': 'Pet is visible on the chat page; no chat, voice call, or text input is active.',
        }),
        current: current,
      );
      if (!current() || text == null || text.trim().isEmpty) return false;
      await ledger.write(
        jsonEncode({
          'v': 1,
          'at': [...recent, epoch],
        }),
      );
      if (!current()) return false;
      return await deliver(text.trim(), prefs.voiceBubbleSeconds) && current();
    } on Object {
      return false;
    } finally {
      _busy = false;
    }
  }

  /// Call when state changes; generators can observe cancellation through current().
  void cancel() => _revision++;

  static List<int>? _decode(String? raw) {
    if (raw == null) return <int>[];
    try {
      final json = jsonDecode(raw);
      final list = json is Map && json['v'] == 1 ? json['at'] : null;
      if (json is! Map ||
          json.length != 2 ||
          list is! List ||
          list.length > 12 ||
          list.any((value) => value is! int || value < 0)) {
        return null;
      }
      final times = list.cast<int>();
      for (var i = 1; i < times.length; i++) {
        if (times[i] <= times[i - 1]) return null;
      }
      return times;
    } on Object {
      return null;
    }
  }

  static _Pace _pace(PetProactiveFrequency frequency) => switch (frequency) {
    PetProactiveFrequency.low => const _Pace(2, 6 * 60 * 60000, 45000),
    PetProactiveFrequency.normal => const _Pace(6, 2 * 60 * 60000, 30000),
    PetProactiveFrequency.high => const _Pace(12, 30 * 60000, 20000),
  };

  static bool _quiet(DateTime instant, PetPrefs prefs) {
    final minute = instant.hour * 60 + instant.minute;
    final start = prefs.quietStartMinutes, end = prefs.quietEndMinutes;
    return start != end && (start < end ? minute >= start && minute < end : minute >= start || minute < end);
  }
}

class _Pace {
  const _Pace(this.maxPerDay, this.gapMs, this.quietMs);
  final int maxPerDay;
  final int gapMs;
  final int quietMs;
}
