part of 'lite_pet_memory.dart';

@immutable
class LitePetPersona {
  const LitePetPersona({
    this.name = '',
    this.personality = '',
    this.speechStyle = '',
    this.userAddress = '',
    this.boundaries = '',
  });

  final String name;
  final String personality;
  final String speechStyle;
  final String userAddress;
  final String boundaries;

  LitePetPersona copyWith({
    String? name,
    String? personality,
    String? speechStyle,
    String? userAddress,
    String? boundaries,
  }) => LitePetPersona(
    name: name ?? this.name,
    personality: personality ?? this.personality,
    speechStyle: speechStyle ?? this.speechStyle,
    userAddress: userAddress ?? this.userAddress,
    boundaries: boundaries ?? this.boundaries,
  );

  factory LitePetPersona._fromJson(Map<String, dynamic> json) => LitePetPersona(
    name: json['name'] as String,
    personality: json['personality'] as String,
    speechStyle: json['speechStyle'] as String,
    userAddress: json['userAddress'] as String,
    boundaries: json['boundaries'] as String,
  );

  Map<String, Object?> _toJson() => {
    'name': name,
    'personality': personality,
    'speechStyle': speechStyle,
    'userAddress': userAddress,
    'boundaries': boundaries,
  };
}

enum LitePetRole { user, pet }

enum LitePetInteractionKind { tap, pet, wake, chat, proactive }

/// Relationship mood, not the existing sprite animation/activity state.
enum LitePetMood { calm, happy, sleepy }

@immutable
class LitePetMessage {
  const LitePetMessage(this.role, this.text, this.at);

  final LitePetRole role;
  final String text;
  final DateTime at;

  factory LitePetMessage._fromJson(Map<String, dynamic> json) =>
      LitePetMessage(LitePetRole.values.byName(json['role'] as String), json['text'] as String, _readTime(json));

  Map<String, Object?> _toJson() => {'role': role.name, 'text': text, 'at': at.millisecondsSinceEpoch};
}

@immutable
class LitePetFact {
  const LitePetFact(this.id, this.text, this.at);

  final int id;
  final String text;
  final DateTime at;

  factory LitePetFact._fromJson(Map<String, dynamic> json) =>
      LitePetFact(json['id'] as int, json['text'] as String, _readTime(json));

  Map<String, Object?> _toJson() => {'id': id, 'text': text, 'at': at.millisecondsSinceEpoch};
}

@immutable
class LitePetInteraction {
  const LitePetInteraction(this.kind, this.at);

  final LitePetInteractionKind kind;
  final DateTime at;

  factory LitePetInteraction._fromJson(Map<String, dynamic> json) =>
      LitePetInteraction(LitePetInteractionKind.values.byName(json['kind'] as String), _readTime(json));

  Map<String, Object?> _toJson() => {'kind': kind.name, 'at': at.millisecondsSinceEpoch};
}

DateTime _readTime(Map<String, dynamic> json) => DateTime.fromMillisecondsSinceEpoch(json['at'] as int);

class _LitePetState {
  const _LitePetState({
    this.persona = const LitePetPersona(),
    this.history = const [],
    this.memories = const [],
    this.interactions = const [],
    this.mood = LitePetMood.calm,
    this.nextMemoryId = 1,
  });

  static const _format = 'dsh-go.lite-pet-memory';
  static const _version = 1;

  final LitePetPersona persona;
  final List<LitePetMessage> history;
  final List<LitePetFact> memories;
  final List<LitePetInteraction> interactions;
  final LitePetMood mood;
  final int nextMemoryId;

  _LitePetState copyWith({
    LitePetPersona? persona,
    Iterable<LitePetMessage>? history,
    Iterable<LitePetFact>? memories,
    Iterable<LitePetInteraction>? interactions,
    LitePetMood? mood,
    int? nextMemoryId,
  }) => _LitePetState(
    persona: persona ?? this.persona,
    history: history == null ? this.history : List.unmodifiable(history),
    memories: memories == null ? this.memories : List.unmodifiable(memories),
    interactions: interactions == null ? this.interactions : List.unmodifiable(interactions),
    mood: mood ?? this.mood,
    nextMemoryId: nextMemoryId ?? this.nextMemoryId,
  );

  static _LitePetState decode(String source) {
    final json = jsonDecode(source);
    if (json is! Map<String, dynamic> || json['format'] != _format || json['version'] != _version) {
      throw const FormatException('Unsupported lite pet memory format');
    }
    try {
      List<T> entries<T>(String key, T Function(Map<String, dynamic>) decode) =>
          List.unmodifiable((json[key] as List).cast<Map<String, dynamic>>().map(decode));
      final memories = entries('memories', LitePetFact._fromJson);
      final nextMemoryId = json['nextMemoryId'] as int;
      final ids = <int>{};
      if (nextMemoryId < 1 || memories.any((fact) => fact.id < 1 || fact.id >= nextMemoryId || !ids.add(fact.id))) {
        throw const FormatException('Invalid lite pet memory identity');
      }
      return _LitePetState(
        persona: LitePetPersona._fromJson(json['persona'] as Map<String, dynamic>),
        history: entries('history', LitePetMessage._fromJson),
        memories: memories,
        interactions: entries('interactions', LitePetInteraction._fromJson),
        mood: LitePetMood.values.byName(json['mood'] as String),
        nextMemoryId: nextMemoryId,
      );
    } on TypeError {
      throw const FormatException('Invalid lite pet memory data');
    } on ArgumentError {
      throw const FormatException('Invalid lite pet memory data');
    }
  }

  Map<String, Object?> toJson() => {
    'format': _format,
    'version': _version,
    'persona': persona._toJson(),
    'history': history.map((message) => message._toJson()).toList(),
    'memories': memories.map((fact) => fact._toJson()).toList(),
    'interactions': interactions.map((event) => event._toJson()).toList(),
    'mood': mood.name,
    'nextMemoryId': nextMemoryId,
  };
}
