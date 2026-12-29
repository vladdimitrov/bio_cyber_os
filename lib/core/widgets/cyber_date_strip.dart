import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

/// Calendar-day selection (not 24-hour duration arithmetic, so DST is safe).
class CyberDateStrip extends StatelessWidget {
  const CyberDateStrip({
    super.key,
    required this.selected,
    required this.onShift,
  });
  final DateTime selected;
  final ValueChanged<int> onShift;

  @override
  Widget build(BuildContext context) {
    final loc = MaterialLocalizations.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    return Row(
      children: [
        for (var offset = -3; offset <= 3; offset++)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: _DayChip(
                day: DateTime(
                  selected.year,
                  selected.month,
                  selected.day + offset,
                ),
                selected: offset == 0,
                accent: accent,
                localizations: loc,
                onTap: () => onShift(offset),
              ),
            ),
          ),
      ],
    );
  }
}

class _DayChip extends StatelessWidget {
  const _DayChip({
    required this.day,
    required this.selected,
    required this.accent,
    required this.localizations,
    required this.onTap,
  });
  final DateTime day;
  final bool selected;
  final Color accent;
  final MaterialLocalizations localizations;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    button: true,
    label: localizations.formatFullDate(day),
    child: Material(
      color: selected ? accent.withValues(alpha: .13) : AppColors.surface,
      shape: BeveledRectangleBorder(
        borderRadius: BorderRadius.circular(5),
        side: BorderSide(color: selected ? accent : AppColors.outline),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Column(
            children: [
              Text(
                localizations.narrowWeekdays[day.weekday % 7],
                style: TextStyle(
                  fontSize: 10,
                  color: selected ? accent : AppColors.muted,
                ),
              ),
              Text(
                '${day.day}',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: selected ? accent : AppColors.text,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
