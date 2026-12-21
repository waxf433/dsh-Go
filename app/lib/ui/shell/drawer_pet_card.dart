import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../pets/pet_prefs.dart';
import '../../pets/pet_signals.dart';
import '../../pets/pet_state.dart';
import '../common/list_page_row.dart';
import '../pets/pet_history_page.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';

/// The pet's private history stays available independently of host sessions.
class DrawerPetCard extends ConsumerWidget {
  const DrawerPetCard({super.key, required this.onClose, this.trailing});

  final VoidCallback onClose;
  final Widget? trailing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final id = ref.watch(petPrefsProvider.select((p) => p.packId));
    final packName = id == noPetId ? null : ref.watch(petPackProvider(id)).value?.name;
    final name = id == noPetId ? l10n.botsPets : packName ?? id;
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
              ?trailing,
            ],
          ),
          const SizedBox(height: 2),
          ListPageRow(
            icon: AppIcons.sessionDetails,
            title: l10n.litePetHistory,
            onTap: () {
              unawaited(PetHistoryPage.open(context));
              Future<void>.delayed(AppMotion.slow, onClose);
            },
          ),
        ],
      ),
    );
  }
}
