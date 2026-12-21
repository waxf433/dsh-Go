import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../pets/lite_pet_memory.dart';
import '../settings/settings_widgets.dart';
import '../shell/page_frame.dart';

class PetHistoryPage extends ConsumerWidget {
  const PetHistoryPage({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PetHistoryPage()));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final memory = ref.watch(litePetMemoryProvider);
    return memory.when(
      data: (store) => ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final locale = MaterialLocalizations.of(context);
          return AppPage.list(
            title: l.litePetHistory,
            children: [
              if (store.history.isEmpty) SettingsTile(title: l.litePetMemoryEmpty),
              for (final entry in store.history.reversed)
                ListTile(
                  title: Text(entry.text),
                  subtitle: Text(
                    '${entry.role == LitePetRole.user ? l.litePetYou : store.persona.name} · '
                    '${locale.formatShortDate(entry.at.toLocal())} '
                    '${locale.formatTimeOfDay(TimeOfDay.fromDateTime(entry.at.toLocal()))}',
                  ),
                ),
            ],
          );
        },
      ),
      loading: () => AppPage.list(
        title: l.litePetHistory,
        children: const [Center(child: CircularProgressIndicator())],
      ),
      error: (_, _) => AppPage.list(
        title: l.litePetHistory,
        children: [SettingsTile(title: l.commonRetry, onTap: () => ref.invalidate(litePetMemoryProvider))],
      ),
    );
  }
}
