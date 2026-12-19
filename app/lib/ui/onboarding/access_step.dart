// First run's permission page: the quick-jump summary. Default features are
// full (everything this phone offers); the page only jumps to each permission
// and applies the safe defaults, with no feature pick or step-by-step walk.

import 'dart:async';

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../state/access_state.dart';
import '../../state/android_features.dart';
import '../../state/phone_state.dart';
import '../access/access_summary_page.dart';
import 'onboarding_scaffold.dart';

class AccessStepPage extends ConsumerStatefulWidget {
  const AccessStepPage({super.key, required this.onDone});

  final VoidCallback onDone;

  @override
  ConsumerState<AccessStepPage> createState() => _AccessStepPageState();
}

class _AccessStepPageState extends ConsumerState<AccessStepPage> {
  bool _preparing = false;
  bool _ready = false;
  bool _finishing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _prepare());
  }

  Future<void> _prepare() async {
    if (_preparing) return;
    _preparing = true;
    try {
      final setup = ref.read(accessSetupProvider);
      if (!setup.loaded) {
        _preparing = false;
        return;
      }
      final os = ref.read(operatingSystemProvider);
      final all = accessFeaturesFor(os);
      // Full feature set by default. 手机操控 stays off until its disclosure
      // is accepted (settings shows the prompt when it is turned on), while the
      // permission row still appears on this page.
      final phoneOk = ref.read(phoneProvider).disclosureAccepted;
      final apply = <AccessFeature>{
        for (final feature in all)
          if (feature != AccessFeature.phone || phoneOk) feature,
      };
      if (setup.features == null || !setEquals(setup.features, apply)) {
        await ref.read(accessSetupProvider.notifier).choose(apply);
      }
      if (!mounted) return;
      setState(() => _ready = true);
    } finally {
      _preparing = false;
    }
  }

  Future<void> _finish() async {
    if (_finishing) return;
    _finishing = true;
    try {
      await ref.read(accessSetupProvider.notifier).finish();
    } catch (_) {
      _finishing = false;
      if (mounted) {
        final l10n = context.l10n;
        ScaffoldMessenger.maybeOf(context)
          ?..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(l10n.accessFinishFailed),
              persist: false,
              duration: const Duration(seconds: 6),
              action: SnackBarAction(label: l10n.commonRetry, onPressed: () => unawaited(_finish())),
            ),
          );
      }
      return;
    }
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final setup = ref.watch(accessSetupProvider);
    if (!setup.loaded) {
      return const OnboardingScaffold(key: ValueKey('loading'), children: [SizedBox.shrink()]);
    }
    if (!_ready) {
      if (!_preparing) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_prepare());
        });
      }
      return const OnboardingScaffold(key: ValueKey('loading'), children: [SizedBox.shrink()]);
    }
    final readings = ref.watch(accessReadingsProvider).value;
    if (readings == null) {
      return const OnboardingScaffold(key: ValueKey('loading'), children: [SizedBox.shrink()]);
    }
    final os = ref.watch(operatingSystemProvider);
    final features = accessFeaturesFor(os);
    final items = accessWalk(features, readings.vendor);
    return OnboardingSwitcher(
      child: AccessSummaryPage(
        key: const ValueKey('summary'),
        items: items,
        voice: features.contains(AccessFeature.voice) && accessVoiceDownloads(os),
        onDone: () => unawaited(_finish()),
      ),
    );
  }
}
