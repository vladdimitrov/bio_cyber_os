import 'package:flutter/material.dart';

/// Semi-transparent search field aligned with Library / Bio-Cyber styling.
class BioCyberSearchBar extends StatelessWidget {
  const BioCyberSearchBar({
    super.key,
    required this.controller,
    this.hintText = 'SEARCH…',
    this.onChanged,
    this.suffix,
    this.isLookupBusy = false,
  });

  final TextEditingController controller;
  final String hintText;
  final ValueChanged<String>? onChanged;

  /// Optional trailing control (e.g. barcode scan).
  final Widget? suffix;

  /// When true, shows a small spinner beside the suffix (barcode lookup in progress).
  final bool isLookupBusy;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    Widget? suffixIcon;
    if (isLookupBusy && suffix != null) {
      suffixIcon = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: accent.withValues(alpha: 0.9),
            ),
          ),
          const SizedBox(width: 6),
          suffix!,
        ],
      );
    } else if (isLookupBusy) {
      suffixIcon = Padding(
        padding: const EdgeInsetsDirectional.only(end: 10),
        child: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: accent.withValues(alpha: 0.9),
          ),
        ),
      );
    } else {
      suffixIcon = suffix;
    }

    return TextField(
      controller: controller,
      onChanged: onChanged,
      decoration: InputDecoration(
        hintText: hintText,
        prefixIcon: const Icon(Icons.search),
        suffixIcon:
            suffixIcon ??
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: controller,
              builder: (context, value, _) => value.text.isEmpty
                  ? const SizedBox.shrink()
                  : IconButton(
                      tooltip: MaterialLocalizations.of(
                        context,
                      ).deleteButtonTooltip,
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        controller.clear();
                        onChanged?.call('');
                      },
                    ),
            ),
      ),
    );
  }
}
