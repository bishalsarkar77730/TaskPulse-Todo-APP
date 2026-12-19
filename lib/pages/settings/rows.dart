import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../widgets/widgets.dart';

const rowInset = 54.0;

bool roomyText(BuildContext context) => MediaQuery.textScalerOf(context).scale(10) <= 13;

class GroupLabel extends StatelessWidget {
  const GroupLabel(this.text, {super.key, this.trailing, this.top = 28});
  final String text;
  final Widget? trailing;
  final double top;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(4, top, 4, 8),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              text,
              style: context.text.labelMedium?.copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                letterSpacing: .2,
                color: context.colors.text2,
              ),
            ),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

class GroupNote extends StatelessWidget {
  const GroupNote(this.text, {super.key, this.color});
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
    child: Text(
      text,
      style: context.text.bodySmall?.copyWith(fontSize: 13, height: 1.45, color: color ?? context.colors.faint),
    ),
  );
}

class SettingsGroup extends StatelessWidget {
  const SettingsGroup({super.key, required this.children, this.title, this.note, this.inset = rowInset});
  final List<Widget> children;
  final String? title, note;
  final double inset;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (title != null) GroupLabel(title!),
      Card(
        child: Column(
          children: [
            for (final (i, child) in children.indexed) ...[if (i > 0) Divider(height: 1, indent: inset), child],
          ],
        ),
      ),
      if (note != null) GroupNote(note!),
    ],
  );
}

class Callout extends StatelessWidget {
  const Callout({super.key, required this.icon, required this.text, this.tone = Tone.neutral});
  final IconData icon;
  final String text;
  final Tone tone;

  @override
  Widget build(BuildContext context) {
    final colors = toneColors(context.colors, tone);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
      decoration: BoxDecoration(
        color: colors.bg,
        borderRadius: BorderRadius.circular(Radii.control),
        border: Border.all(color: colors.fg.withValues(alpha: .22)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          Icon(icon, size: 20, color: colors.fg),
          Expanded(
            child: Text(text, style: context.text.bodyMedium?.copyWith(color: context.colors.text, height: 1.4)),
          ),
        ],
      ),
    );
  }
}

class Chevron extends StatelessWidget {
  const Chevron({super.key});

  @override
  Widget build(BuildContext context) => Icon(Icons.chevron_right, size: 20, color: context.colors.faint);
}

class SettingsRow extends StatelessWidget {
  const SettingsRow(
    this.icon,
    this.title, {
    super.key,
    this.detail,
    this.value,
    this.onTap,
    this.destructive = false,
    this.opens = false,
    this.trailing,
  });
  final IconData icon;
  final String title;
  final String? detail, value;
  final VoidCallback? onTap;
  final bool destructive, opens;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.colors, inline = value != null && roomyText(context);
    final color = destructive ? c.negative : null;
    final lines = [?detail, if (value != null && !inline) value!];
    final end =
        trailing ??
        (inline || opens
            ? Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 2,
                children: [
                  if (inline)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 160),
                      child: Text(
                        value!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.end,
                        style: context.text.bodyMedium?.copyWith(color: c.text2),
                      ),
                    ),
                  if (opens) const Chevron(),
                ],
              )
            : null);
    return ListTile(
      leading: Icon(icon, color: color),
      title: Text(title, style: color == null ? null : TextStyle(color: color)),
      subtitle: lines.isEmpty ? null : Text(lines.join('\n')),
      trailing: end,
      onTap: onTap,
    );
  }
}

Future<({T value})?> choose<T>(
  BuildContext context, {
  required String title,
  required Map<T, String> options,
  required T current,
  String? note,
}) => showFormSheet<({T value})>(
  context,
  title: title,
  builder: (context) => [
    SettingsGroup(
      inset: 16,
      children: [
        for (final MapEntry(:key, :value) in options.entries)
          ListTile(
            title: Text(value),
            selected: key == current,
            selectedColor: context.colors.text,
            selectedTileColor: Colors.transparent,
            trailing: key == current ? Icon(Icons.check_rounded, color: context.colors.accentText) : null,
            onTap: () => Navigator.pop(context, (value: key)),
          ),
      ],
    ),
    if (note != null) GroupNote(note),
  ],
);
