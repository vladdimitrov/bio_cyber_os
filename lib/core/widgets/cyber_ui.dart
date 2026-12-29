import 'package:flutter/material.dart';
import '../theme/app_colors.dart';
import '../theme/cyber_theme_settings.dart';
import 'cyber_panel.dart';

String cyberTr(BuildContext c, String en, String bg) =>
    Localizations.localeOf(c).languageCode == 'bg' ? bg : en;

class CyberButton extends StatelessWidget {
  const CyberButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.busy = false,
    this.primary = true,
  });
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool busy, primary;
  @override
  Widget build(BuildContext context) {
    final child = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (busy)
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        else if (icon != null)
          Icon(icon, size: 19),
        if (busy || icon != null) const SizedBox(width: 8),
        Flexible(child: Text(label, textAlign: TextAlign.center)),
      ],
    );
    return primary
        ? FilledButton(onPressed: busy ? null : onPressed, child: child)
        : OutlinedButton(onPressed: busy ? null : onPressed, child: child);
  }
}

class CyberTextField extends StatelessWidget {
  const CyberTextField({
    super.key,
    required this.controller,
    required this.label,
    this.icon,
    this.keyboardType,
    this.obscure = false,
    this.suffix,
    this.onSubmitted,
    this.enabled = true,
  });
  final TextEditingController controller;
  final String label;
  final IconData? icon;
  final TextInputType? keyboardType;
  final bool obscure, enabled;
  final Widget? suffix;
  final ValueChanged<String>? onSubmitted;
  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    enabled: enabled,
    keyboardType: keyboardType,
    obscureText: obscure,
    autocorrect: !obscure,
    enableSuggestions: !obscure,
    onSubmitted: onSubmitted,
    decoration: InputDecoration(
      labelText: label,
      prefixIcon: icon == null ? null : Icon(icon),
      suffixIcon: suffix,
    ),
  );
}

class CyberStatusChip extends StatelessWidget {
  const CyberStatusChip({
    super.key,
    required this.label,
    required this.color,
    this.icon,
  });
  final String label;
  final Color color;
  final IconData? icon;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .10),
      borderRadius: BorderRadius.circular(5),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 5),
        ],
        Flexible(
          child: Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}

class CyberProductCard extends StatelessWidget {
  const CyberProductCard({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
    child: CyberPanel(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: child,
    ),
  );
}

class CyberTimeline extends StatelessWidget {
  const CyberTimeline({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) =>
      CyberPanel(padding: const EdgeInsets.all(12), child: child);
}

class CyberChart extends StatelessWidget {
  const CyberChart({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => CyberPanel(
    padding: const EdgeInsets.fromLTRB(8, 12, 12, 8),
    child: child,
  );
}

class CyberDialog extends StatelessWidget {
  const CyberDialog({
    super.key,
    required this.title,
    required this.content,
    required this.actions,
    this.fullScreenOnMobile = false,
  });
  final Widget title, content;
  final List<Widget> actions;
  final bool fullScreenOnMobile;
  @override
  Widget build(BuildContext context) {
    if (fullScreenOnMobile && MediaQuery.sizeOf(context).width < 600) {
      return Dialog.fullscreen(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.all(20),
                child: DefaultTextStyle(
                  style: Theme.of(context).textTheme.titleLarge!,
                  child: title,
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: content,
                ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.all(12),
                child: OverflowBar(
                  alignment: MainAxisAlignment.end,
                  spacing: 8,
                  children: actions,
                ),
              ),
            ],
          ),
        ),
      );
    }
    return AlertDialog(title: title, content: content, actions: actions);
  }
}

class CyberPalettePicker extends StatelessWidget {
  const CyberPalettePicker({super.key});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<CyberPalette>(
    valueListenable: CyberThemeSettings.palette,
    builder: (context, current, _) => Column(
      children: [
        for (final p in CyberPalette.values)
          CyberProductCard(
            child: ListTile(
              leading: Icon(Icons.palette_outlined, color: p.accent),
              title: Text(p.label),
              trailing: Icon(
                current == p ? Icons.check_circle : Icons.circle_outlined,
                color: current == p ? p.accent : AppColors.muted,
              ),
              onTap: () => CyberThemeSettings.select(p),
            ),
          ),
      ],
    ),
  );
}
