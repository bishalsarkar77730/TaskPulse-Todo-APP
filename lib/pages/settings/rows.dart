/// Building blocks of the settings page.
library;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../widgets/widgets.dart';

/// A row that does something or opens a page.
class SettingsRow extends StatelessWidget {
  const SettingsRow(this.icon, this.title,
      {super.key, this.detail, this.onTap, this.destructive = false, this.trailing});
  final IconData icon;
  final String title;
  final String? detail;
  final VoidCallback? onTap;
  final bool destructive;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final color = destructive ? context.colors.negative : null;
    return ListTile(
      leading: Icon(icon, color: color),
      title: Text(title, style: TextStyle(color: color)),
      subtitle: detail == null ? null : Text(detail!, style: TextStyle(color: context.colors.muted)),
      trailing: trailing,
      onTap: onTap,
    );
  }
}

/// Lets the user pick one of [options] (value -> text).
Future<({T value})?> choose<T>(BuildContext context,
        {required String title, required Map<T, String> options, required T current, String? note}) =>
    showFormSheet<({T value})>(context, title: title, builder: (context) => [
          RowGroup(children: [
            for (final MapEntry(:key, :value) in options.entries)
              ListTile(
                title: Text(value),
                selected: key == current,
                selectedColor: context.colors.text,
                trailing: key == current ? Icon(Icons.check, color: context.colors.accent) : null,
                onTap: () => Navigator.pop(context, (value: key)),
              ),
          ]),
          if (note != null) ...[
            const SizedBox(height: 10),
            Text(note, style: TextStyle(color: context.colors.muted)),
          ],
        ]);
