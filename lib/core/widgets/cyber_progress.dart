import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

/// A separate label and track keep values readable even over a full bar.
class CyberProgress extends StatelessWidget {
  const CyberProgress({
    super.key,
    required this.label,
    required this.valueLabel,
    required this.consumed,
    required this.planned,
    required this.target,
    required this.color,
    this.pendingLabel,
  });

  final String label;
  final String valueLabel;
  final String? pendingLabel;
  final double consumed;
  final double planned;
  final double target;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final goal = target > 0 && target.isFinite ? target : 1.0;
    final actual = consumed.isFinite
        ? (consumed / goal).clamp(0.0, 1.0).toDouble()
        : 0.0;
    final forecast = planned.isFinite
        ? (planned / goal).clamp(actual, 1.0).toDouble()
        : actual;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  color: AppColors.text,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Text(
              valueLabel,
              style: const TextStyle(
                color: AppColors.text,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: SizedBox(
            height: 8,
            child: Stack(
              fit: StackFit.expand,
              children: [
                const ColoredBox(color: AppColors.outline),
                FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: forecast,
                  child: const ColoredBox(color: AppColors.amber),
                ),
                FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: actual,
                  child: ColoredBox(color: color),
                ),
              ],
            ),
          ),
        ),
        if (pendingLabel != null) ...[
          const SizedBox(height: 3),
          Text(
            pendingLabel!,
            style: const TextStyle(color: AppColors.amber, fontSize: 11),
          ),
        ],
      ],
    );
  }
}
