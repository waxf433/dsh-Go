// The pet's long-press menu (换宠物 · 宠物设置), in the same sheet as the
// message menu.

import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../pets/pet_pack.dart';
import '../chat/widgets/message_menu.dart' show MenuItem, MenuSheet;
import '../common/app_sheet.dart';
import '../common/sheet_title_bar.dart';
import '../theme/app_icons.dart';
import 'pet_picker.dart';
import 'pet_settings_page.dart';

/// What the menu offers, in its order.
enum PetMenuAction {
  swap,
  settings;

  String get label => switch (this) {
    swap => appL10n.botsPetChange,
    settings => appL10n.botsPetSettings,
  };

  IconData get icon => switch (this) {
    swap => AppIcons.swap,
    settings => AppIcons.settings,
  };
}

Future<void> showPetMenu(BuildContext context, {required PetPack pack}) async {
  final action = await showAppSheet<PetMenuAction>(
    context,
    isScrollControlled: true,
    builder: (sheet) => MenuSheet(
      preview: _MenuPreview(pack: pack),
      groups: [
        [
          MenuItem(
            icon: PetMenuAction.swap.icon,
            label: PetMenuAction.swap.label,
            onTap: () => Navigator.pop(sheet, PetMenuAction.swap),
          ),
        ],
        [
          MenuItem(
            icon: PetMenuAction.settings.icon,
            label: PetMenuAction.settings.label,
            onTap: () => Navigator.pop(sheet, PetMenuAction.settings),
          ),
        ],
      ],
    ),
  );
  if (action == null || !context.mounted) return;
  switch (action) {
    case PetMenuAction.swap:
      await showAppSheet<void>(
        context,
        isScrollControlled: true,
        builder: (sheet) => SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SheetTitleBar(context.l10n.botsPetChange),
              // Brought pets add rows: past the sheet's height the grid
              // scrolls under the title instead of pushing 不显示 off.
              Flexible(
                child: SingleChildScrollView(
                  child: PetPicker(
                    padding: const EdgeInsets.fromLTRB(SheetTitleBar.inset, 8, SheetTitleBar.inset, 24),
                    onPicked: (_) => Navigator.pop(sheet),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    case PetMenuAction.settings:
      await PetSettingsPage.open(context);
  }
}

class _MenuPreview extends StatelessWidget {
  const _MenuPreview({required this.pack});

  final PetPack pack;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        SizedBox.square(dimension: 56, child: PetPreview(pack: pack, side: 56)),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            pack.name,
            style: theme.textTheme.titleMedium?.copyWith(color: theme.colorScheme.onSurface),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}
