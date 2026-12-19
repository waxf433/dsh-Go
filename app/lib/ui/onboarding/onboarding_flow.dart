import 'package:flutter/material.dart';

import 'access_step.dart';
import 'onboarding_scaffold.dart';
import 'runtime_setup_page.dart';

/// First-run pages: where DSH runs (本机 / 远程主机 / 和角色聊天), then the
/// permission quick-jump page. Default full features; no welcome, feature
/// pick, slim/appearance/API key steps.
enum OnboardingStep { runtime, access, finishing }

/// Moves between the first-run pages. The step itself is owned by the root
/// gate, which also decides where a returning user resumes.
class OnboardingFlow extends StatefulWidget {
  const OnboardingFlow({
    super.key,
    required this.step,
    required this.onRuntimeDone,
    this.onAccessDone,
    this.onFinished,
    this.chooseRuntime = false,
    this.onRemote,
    this.onLocal,
    this.onTavern,
    this.beside = false,
  });

  final OnboardingStep step;
  final VoidCallback onRuntimeDone;

  /// Past the permission quick-jump page.
  final VoidCallback? onAccessDone;

  /// The unpack [OnboardingStep.finishing] waited for is done.
  final VoidCallback? onFinished;

  /// The runtime step asks first: this phone or a remote host
  /// ([RuntimeSetupPage.choose]); false installs (resume, upgrade, reset).
  final bool chooseRuntime;

  /// Picked 「远程主机」 (or gave up on a failed install for one).
  final VoidCallback? onRemote;

  /// Picked 「本机」: the caller starts the unpack and moves on to
  /// [OnboardingStep.access]. Null: the runtime page installs itself.
  final VoidCallback? onLocal;

  /// Picked 和角色聊天: 酒馆, with nothing installed and no key asked for yet.
  final VoidCallback? onTavern;

  /// The steps run beside an unpack (first run on this phone).
  final bool beside;

  @override
  State<OnboardingFlow> createState() => _OnboardingFlowState();
}

class _OnboardingFlowState extends State<OnboardingFlow> {
  late DateTime _since = DateTime.now();

  @override
  void didUpdateWidget(OnboardingFlow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.step != widget.step) _since = DateTime.now();
  }

  @override
  Widget build(BuildContext context) {
    final step = widget.step;
    final Widget page = switch (step) {
      OnboardingStep.runtime => RuntimeSetupPage(
        onDone: widget.onRuntimeDone,
        choose: widget.chooseRuntime,
        onRemote: widget.onRemote,
        onLocal: widget.onLocal,
        onTavern: widget.onTavern,
      ),
      OnboardingStep.access => AccessStepPage(onDone: widget.onAccessDone ?? () {}),
      OnboardingStep.finishing => RuntimeSetupPage(
        onDone: widget.onFinished ?? widget.onRuntimeDone,
        waiting: true,
        onRemote: widget.onRemote,
      ),
    };
    // First run has two questions: where DSH runs, then the quick permission
    // page. Upgrades/resets outside the unpack have no bar.
    final steps = widget.chooseRuntime || widget.beside
        ? const [OnboardingStep.runtime, OnboardingStep.access]
        : const <OnboardingStep>[];
    final index = steps.indexOf(step);
    return OnboardingSwitcher(
      child: KeyedSubtree(
        key: ValueKey(step),
        child: index < 0
            ? page
            : OnboardingProgress(
                step: index + 1,
                steps: steps.length,
                since: _since,
                runtime: widget.beside && step != OnboardingStep.runtime,
                onRemote: widget.onRemote,
                child: page,
              ),
      ),
    );
  }
}
