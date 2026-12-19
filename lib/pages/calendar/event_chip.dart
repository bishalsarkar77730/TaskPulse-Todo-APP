import 'package:flutter/material.dart';

import '../../core/theme.dart';

class EventChip extends StatelessWidget {
  const EventChip({super.key, required this.icon, required this.label, this.detail, this.trailing, this.onTap});
  final IconData icon;
  final String label;
  final String? detail, trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      color: c.fill,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.all(Radius.circular(24)),
        side: BorderSide(color: c.stroke),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 7, 14, 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 17, color: c.text2),
                const SizedBox(width: 10),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(label, style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w500, height: 1.25)),
                      if (detail case final detail?)
                        Text(detail, style: context.text.bodySmall?.copyWith(color: c.text2, height: 1.3)),
                    ],
                  ),
                ),
                if (trailing case final trailing?) ...[
                  const SizedBox(width: 12),
                  Text(trailing, style: context.text.titleSmall?.copyWith(fontFeatures: tabular)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class EventChips extends StatelessWidget {
  const EventChips({super.key, required this.label, required this.children, this.padding = EdgeInsets.zero});
  final String label;
  final List<Widget> children;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Padding(
    padding: padding.copyWith(bottom: Space.md),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: Space.sm),
          child: Text(label, style: context.text.labelMedium?.copyWith(color: context.colors.faint)),
        ),
        Wrap(spacing: Space.sm, runSpacing: Space.sm, children: children),
      ],
    ),
  );
}
