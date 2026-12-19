import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../pets/pet_prefs.dart';
import '../../pets/pet_signals.dart';
import '../../pets/pet_state.dart';
import '../../state/sessions_state.dart';
import '../chat/media/media_format.dart' show chatTitleShown;
import '../common/list_page_row.dart';
import '../session/session_detail_page.dart';
import '../settings/reply_prefs_page.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';

/// The first section of the conversations drawer: the pet, the open
/// conversation's details and the saved memory. It stays there with or
/// without a conversation; the two rows open the full pages.
class DrawerPetCard extends ConsumerWidget {
  const DrawerPetCard({super.key, required this.onClose, this.trailing});

  final VoidCallback onClose;
  final Widget? trailing;

  void _openPage(BuildContext context, Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
    Future<void>.delayed(AppMotion.slow, onClose);
  }

  void _openDetails(BuildContext context, String sessionId) {
    SessionDetailPage.open(context, sessionId);
    Future<void>.delayed(AppMotion.slow, onClose);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final id = ref.watch(petPrefsProvider.select((p) => p.packId));
    final packName = id == noPetId ? null : ref.watch(petPackProvider(id)).value?.name;
    final name = id == noPetId ? l10n.botsPets : packName ?? id;
    final current = ref.watch(currentSessionProvider);
    final sessions = ref.watch(sessionsProvider).value;
    String? title;
    if (current != null && sessions != null) {
      for (final s in sessions) {
        if (s.sessionId == current) {
          final t = s.title?.trim();
          if (t != null && t.isNotEmpty) title = chatTitleShown(t);
          break;
        }
      }
    }
    final editable = canEditReplyPrefs(ref);
    final memory = editable ? replyPrefsSummary(ref) : null;
    final trail = trailing;
    return Container(
      key: const ValueKey('drawer-pet-card'),
      decoration: ShapeDecoration(
        color: scheme.onSurface.withValues(alpha: 0.05),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.45)),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(AppIcons.pet, size: 20, color: scheme.onSurfaceVariant),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              if (trail != null) trail,
            ],
          ),
          const SizedBox(height: 2),
          ListPageRow(
            icon: AppIcons.sessionDetails,
            title: l10n.catalogChatDetails,
            subtitle: current == null ? '还没有对话' : title ?? l10n.commonUntitledChat,
            chevron: current != null,
            onTap: current == null ? null : () => _openDetails(context, current),
          ),
          ListPageRow(
            icon: AppIcons.profile,
            title: l10n.botsMemory,
            subtitle: editable ? memory ?? l10n.botsNoMemory : '仅本机可用',
            chevron: editable,
            onTap: editable ? () => _openPage(context, const ReplyPrefsPage(title: '记忆')) : null,
          ),
        ],
      ),
    );
  }
}
