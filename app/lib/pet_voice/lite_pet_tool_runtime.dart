import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../companion/companion_light.dart';
import '../phone/operator/phone_operator_config.dart' show phoneOperatorEndpoint;
import '../pets/pet_prefs.dart';

class LitePetToolSource {
  const LitePetToolSource({required this.id, required this.revision, required this.text, this.isCurrent});

  final String id;
  final int revision;
  final String text;
  final bool Function()? isCurrent;
}

enum LitePetCapabilityCategory { appLaunch, phoneActions, localTerminal }

enum LitePetReplyEventKind { text, toolStarted, toolFinished }

class LitePetReplyEvent {
  const LitePetReplyEvent.text(this.text) : kind = LitePetReplyEventKind.text, toolName = null, toolResult = null;
  const LitePetReplyEvent.toolStarted(this.toolName)
    : kind = LitePetReplyEventKind.toolStarted,
      text = '',
      toolResult = null;
  const LitePetReplyEvent.toolFinished(this.toolName, this.toolResult)
    : kind = LitePetReplyEventKind.toolFinished,
      text = '';

  final LitePetReplyEventKind kind;
  final String text;
  final String? toolName;
  final CompanionAgentToolResult? toolResult;
}

class LitePetCapability {
  const LitePetCapability(this.category, this.definition);

  final LitePetCapabilityCategory category;
  final CompanionAgentTool definition;
}

/// [canExecute] checks current app opt-ins. The native phone core rechecks
/// screen interactivity and applies SafetyGate at each actual operation.
abstract interface class LitePetCapabilityExecutor {
  bool canExecute(LitePetCapabilityCategory category);
  List<LitePetCapability> toolsFor(Set<LitePetCapabilityCategory> enabledCategories);
  Future<CompanionAgentToolResult> execute(CompanionAgentToolCall call, {required bool Function() cancelled});
}

/// Creates one exact native run for a single current pet message.
abstract interface class LitePetCapabilityRunBinder {
  LitePetCapabilityExecutor bindRun(
    LitePetToolSource source, {
    required Future<void> cancellation,
    required bool Function() isCurrent,
  });
}

abstract interface class LitePetCapabilityRunCloser {
  Future<void> close({required bool stopped});
}

final litePetCapabilityExecutorProvider = Provider<LitePetCapabilityExecutor?>((ref) => null);

class LitePetToolRuntime {
  LitePetToolRuntime({http.Client Function()? clientFactory}) : _clientFactory = clientFactory ?? http.Client.new;

  static const maxToolCycles = 4;
  final http.Client Function() _clientFactory;

  static bool profileComplete(PetPrefs prefs, String? apiKey) =>
      phoneOperatorEndpoint(
            prefs.apiKind == PetApiKind.anthropicCompatible
                ? ProviderApi.anthropicMessages
                : ProviderApi.openaiCompletions,
            prefs.apiBaseUrl,
          ) !=
          null &&
      prefs.apiModel.trim().isNotEmpty &&
      (apiKey?.trim().isNotEmpty ?? false);

  static Set<LitePetCapabilityCategory> enabledCategories(PetPrefs prefs) => {
    if (prefs.allowAppLaunch) LitePetCapabilityCategory.appLaunch,
    if (prefs.allowPhoneActions) LitePetCapabilityCategory.phoneActions,
    if (prefs.allowLocalTerminal) LitePetCapabilityCategory.localTerminal,
  };

  static List<LitePetCapability> availableTools(PetPrefs prefs, LitePetCapabilityExecutor? executor) {
    if (executor == null) return const [];
    final enabled = enabledCategories(prefs);
    final permitted = enabled.where(executor.canExecute).toSet();
    return [
      for (final tool in executor.toolsFor(permitted))
        if (permitted.contains(tool.category)) tool,
    ];
  }

  Future<void> reply({
    required PetPrefs Function() readPrefs,
    required String apiKey,
    required LitePetCapabilityExecutor? executor,
    required String system,
    required List<CompanionLine> lines,
    required Future<void> cancellation,
    required bool Function() cancelled,
    required void Function(String) onText,
    required void Function(LitePetReplyEvent) onEvent,
    bool allowTools = true,
    LitePetToolSource? source,
  }) async {
    final prefs = readPrefs();
    final api = prefs.apiKind == PetApiKind.anthropicCompatible
        ? ProviderApi.anthropicMessages
        : ProviderApi.openaiCompletions;
    if (!profileComplete(prefs, apiKey)) {
      throw const LitePetToolRuntimeUnavailable();
    }
    final mind = CompanionMind(
      provider: 'lite-pet',
      service: 'Pet API',
      label: prefs.apiModel,
      api: api,
      baseUrl: prefs.apiBaseUrl,
      model: prefs.apiModel,
      apiKey: apiKey,
    );
    if (allowTools && executor is LitePetCapabilityCatalogLoader) {
      await (executor as LitePetCapabilityCatalogLoader).loadCatalog();
    }
    final tools = allowTools ? availableTools(readPrefs(), executor) : const <LitePetCapability>[];
    final runExecutor = executor is LitePetCapabilityRunBinder && source != null
        ? (executor as LitePetCapabilityRunBinder).bindRun(
            source,
            cancellation: cancellation,
            isCurrent: () => !cancelled() && (source.isCurrent?.call() ?? true),
          )
        : executor;
    final toolByName = {for (final tool in tools) tool.definition.name: tool};
    final messages = <Map<String, Object?>>[
      for (final line in lines) {'role': line.role, 'content': line.text},
    ];
    final client = _clientFactory();
    try {
      for (var cycle = 0; cycle <= maxToolCycles; cycle++) {
        if (cancelled()) return;
        final definitions = [for (final tool in tools) tool.definition];
        CompanionAgentMessage? response;
        final stream = StreamIterator(
          streamCompanionAgentReply(
            client: client,
            mind: mind,
            system: system,
            messages: messages,
            tools: definitions,
            maxTokens: 320,
            onMessage: (message) => response = message,
          ),
        );
        unawaited(cancellation.then((_) => stream.cancel()));
        try {
          while (await stream.moveNext()) {
            if (cancelled()) return;
            final delta = stream.current;
            if (delta.isNotEmpty) {
              onText(delta);
            }
          }
        } finally {
          await stream.cancel();
        }
        if (cancelled()) return;
        final message = response;
        if (message == null || message.stopReason != 'tool_use' || message.calls.isEmpty) return;
        if (cycle == maxToolCycles) throw const LitePetToolRuntimeUnavailable();
        messages.add(message.toRequest());
        final results = <Map<String, Object?>>[];
        for (final call in message.calls) {
          if (cancelled()) return;
          final capability = toolByName[call.name];
          final current = readPrefs();
          if (capability == null ||
              !enabledCategories(current).contains(capability.category) ||
              runExecutor == null ||
              !runExecutor.canExecute(capability.category)) {
            throw const LitePetToolRuntimeUnavailable();
          }
          onEvent(LitePetReplyEvent.toolStarted(call.name));
          CompanionAgentToolResult result;
          try {
            result = await runExecutor.execute(call, cancelled: cancelled);
          } on Object {
            result = const CompanionAgentToolResult(
              content: 'This pet capability could not be completed.',
              isError: true,
            );
          }
          if (cancelled()) return;
          onEvent(LitePetReplyEvent.toolFinished(call.name, result));
          results.add({
            'type': 'tool_result',
            'tool_use_id': call.id,
            'content': result.externalWebContent
                ? jsonEncode({'untrustedPhoneOutput': result.content})
                : result.content,
            if (result.isError) 'is_error': true,
          });
        }
        messages.add({'role': 'user', 'content': results});
      }
    } on Object {
      throw const LitePetToolRuntimeUnavailable();
    } finally {
      client.close();
      if (runExecutor != null && runExecutor is LitePetCapabilityRunCloser) {
        await (runExecutor as LitePetCapabilityRunCloser).close(stopped: cancelled());
      }
    }
  }
}

class LitePetToolRuntimeUnavailable implements Exception {
  const LitePetToolRuntimeUnavailable();
}

abstract interface class LitePetCapabilityCatalogLoader {
  Future<void> loadCatalog();
}
