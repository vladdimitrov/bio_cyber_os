import 'package:flutter/material.dart';

/// Renders one square tile from the generated 4×4 food illustration atlas.
class FoodIllustration extends StatelessWidget {
  const FoodIllustration({
    super.key,
    required this.index,
    required this.size,
    required this.fallback,
  });
  static const asset = 'assets/images/food_illustrations_atlas.png';
  static const asset2 = 'assets/images/food_illustrations_atlas_2.png';
  final int index;
  final double size;
  final Widget fallback;

  @override
  Widget build(BuildContext context) {
    if (index < 0 || index >= 32) return fallback;
    final tile = index % 16;
    final side = size * 4;
    return Stack(
      fit: StackFit.expand,
      children: [
        fallback,
        ClipRect(
          child: OverflowBox(
            alignment: Alignment.topLeft,
            minWidth: side,
            maxWidth: side,
            minHeight: side,
            maxHeight: side,
            child: Transform.translate(
              offset: Offset(-(tile % 4) * size, -(tile ~/ 4) * size),
              child: Image.asset(
                index < 16 ? asset : asset2,
                width: side,
                height: side,
                fit: BoxFit.fill,
                excludeFromSemantics: true,
                errorBuilder: (_, _, _) => SizedBox.shrink(),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
