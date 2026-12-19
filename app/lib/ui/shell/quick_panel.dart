// 快捷入口: the panel a left swipe over the chat pulls in from the right, the
// sessions drawer's mirror. It lists destinations the drawer already has and
// opens them the way the drawer does; what each page requires stays with the
// page. Which ones and in what order: 设置 › 界面 (quick_panel_items_sheet.dart).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../state/chat_reveal.dart';
import '../../state/quick_panel_state.dart';
import '../common/module_icon_button.dart';
import '../session/agent_conversation_panel.dart';
import '../session/conversation_overview.dart' show ConversationPanelClose;
import '../session/conversation_panel.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import 'drawer/drawer_destination.dart';

/// A destination as 快捷入口 and its settings show it, by the name and the
/// glyph its other ways in use.
extension DrawerDestinationLook on DrawerDestination {
  IconData get icon => switch (this) {
    DrawerDestination.web => AppIcons.webApp,
    DrawerDestination.remote => AppIcons.remoteHosts,
    DrawerDestination.plugins => AppIcons.plugin,
    DrawerDestination.engine => AppIcons.engine,
    DrawerDestination.settings => AppIcons.settings,
    DrawerDestination.settingsSearch => AppIcons.search,
    DrawerDestination.features => AppIcons.allFeatures,
  };

  String label(L10n l10n) => switch (this) {
    DrawerDestination.web => l10n.commonWeb,
    DrawerDestination.remote => l10n.commonRemoteHost,
    DrawerDestination.plugins => l10n.hubPlugins,
    DrawerDestination.engine => l10n.hubSettingsEngine,
    DrawerDestination.settings => l10n.commonSettings,
    DrawerDestination.settingsSearch => l10n.searchSettingsHint,
    DrawerDestination.features => l10n.hubSettingsAllFeatures,
  };
}

class QuickPanel extends ConsumerWidget {
  const QuickPanel({
    super.key,
    required this.motion,
    required this.onOpen,
    this.onClose,
    this.sessionId,
    this.agent = false,
  });

  /// The conversation open behind it: the panel is about that one, the shortcuts become
  /// its foot. Null: just the shortcuts.
  final String? sessionId;

  /// An external agent's conversation is open behind it instead ([AgentConversationPanel]).
  final bool agent;

  /// The panel's 0 → 1 animation, for its glass ([SlidingGlass]).
  final Animation<double> motion;
  final ValueChanged<DrawerDestination> onOpen;

  /// Slides the panel away (it moves out of the way of what it opened in the window).
  final VoidCallback? onClose;

  /// Short labels need less than the drawer's 320.
  static const width = 260.0;

  /// With a conversation, as wide as what it shows wants: its panes are the page's tabs.
  static const conversationWidth = 360.0;

  static const _radius = BorderRadius.only(
    topLeft: Radius.circular(AppShape.xl),
    bottomLeft: Radius.circular(AppShape.xl),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final items = ref.watch(quickPanelProvider.select((p) => p.items));
    // A turn picked in its trajectory (here, or on the page opened over it):
    // the chat is where it is read.
    ref.listen(chatRevealProvider, (_, reveal) {
      if (reveal != null && reveal.toTurn && reveal.sessionId == sessionId) onClose?.call();
    });
    final content = Material(
      type: MaterialType.transparency,
      child: SafeArea(
        left: false,
        child: switch (sessionId) {
          _ when agent => ConversationPanelClose(
            onClose: onClose,
            child: AgentConversationPanel(onOpen: onOpen),
          ),
          final sessionId? => ConversationPanelClose(
            onClose: onClose,
            child: ConversationPanel(sessionId: sessionId, onOpen: onOpen),
          ),
          null => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
                child: Semantics(
                  header: true,
                  child: Text(
                    l10n.shellQuickPanel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleLarge,
                  ),
                ),
              ),
              Expanded(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    children: [
                      for (final destination in items) ...[
                        ModuleBarButton(
                          key: ValueKey('quick-panel-${destination.name}'),
                          icon: destination.icon,
                          label: destination.label(l10n),
                          onTap: () => onOpen(destination),
                        ),
                        if (destination != items.last) const SizedBox(height: 8),
                      ],
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 13),
                child: Text(
                  l10n.shellQuickPanelHint('${l10n.commonSettings} › ${l10n.hubSettingsInterface}'),
                  style: theme.textTheme.bodySmall?.copyWith(color: DshColors.of(context).textTertiary),
                ),
              ),
            ],
          ),
        },
      ),
    );
    return SlidingGlass(motion: motion, tier: GlassTier.sheet, borderRadius: _radius, child: content);
  }
}
