import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../widgets/glass.dart';

class FocalCard extends StatelessWidget {
  const FocalCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(Space.xl, Space.xl, Space.xl, Space.lg),
  });
  final Widget child;
  final EdgeInsetsGeometry padding;

  static const radius = BorderRadius.all(Radius.circular(Radii.panel + 2));

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return GlassSurface(
      radius: radius,
      child: ClipRRect(
        borderRadius: radius,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(1.05, -1.15),
              radius: 1.35,
              colors: [
                c.accent.withValues(alpha: c.isDark ? .13 : .10),
                c.accent.withValues(alpha: 0),
              ],
            ),
          ),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}
