import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Shared clipped-corner surface for Cyber Clinical dashboards.
class CyberPanel extends StatelessWidget {
  const CyberPanel({
    super.key,
    required this.child,
    this.accent,
    this.padding = const EdgeInsets.all(16),
  });

  final Widget child;
  final Color? accent;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Container(
    decoration: ShapeDecoration(
      color: AppColors.surface,
      shape: BeveledRectangleBorder(
        borderRadius: BorderRadius.circular(9),
        side: BorderSide(
          color: accent?.withValues(alpha: .48) ?? AppColors.outline,
        ),
      ),
    ),
    padding: padding,
    child: child,
  );
}

class CyberMetric extends StatelessWidget {
  const CyberMetric({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    this.detail,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final String? detail;

  @override
  Widget build(BuildContext context) => CyberPanel(
    accent: color,
    padding: const EdgeInsets.all(12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Icon(icon, size: 19, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  color: AppColors.muted,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 11),
        Text(
          value,
          style: const TextStyle(
            color: AppColors.text,
            fontSize: 23,
            fontWeight: FontWeight.w700,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
        if (detail != null) ...[
          const SizedBox(height: 4),
          Text(
            detail!,
            style: const TextStyle(color: AppColors.muted, fontSize: 11),
          ),
        ],
      ],
    ),
  );
}
