import 'package:flutter/material.dart';

/// A square, lightly filled module button for the feet of the side panels.
///
/// The panels are already glass; a small fill and hairline make each shortcut
/// a separate module instead of a bare glyph. The tooltip and semantics keep
/// the name that the icon alone doesn't say.
class ModuleIconButton extends StatelessWidget {
  const ModuleIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.onLongPress,
    this.size = 48,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(size * 0.33);
    return Tooltip(
      message: tooltip,
      triggerMode: onLongPress == null ? null : TooltipTriggerMode.manual,
      child: Semantics(
        button: true,
        label: tooltip,
        onTap: onTap,
        excludeSemantics: true,
        child: Material(
          color: scheme.onSurface.withValues(alpha: 0.06),
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.55)),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            onLongPress: onLongPress,
            child: SizedBox.square(
              dimension: size,
              child: Icon(icon, size: size * 0.48, color: scheme.onSurfaceVariant),
            ),
          ),
        ),
      ),
    );
  }
}
