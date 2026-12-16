/// Building blocks shared by every page.
library;

import 'package:flutter/material.dart';

import '../core/theme.dart';
import 'refresh.dart';

const pagePadding = EdgeInsets.fromLTRB(16, 8, 16, 96); // room for the round button

/// Keeps content readable on tablets.
class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.children, this.padding = pagePadding, this.maxWidth = 720});
  final List<Widget> children;
  final EdgeInsets padding;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, size) {
        final side = ((size.maxWidth - maxWidth) / 2).clamp(0.0, double.infinity);
        return PullToRefresh(
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: padding + EdgeInsets.symmetric(horizontal: side),
            children: children,
          ),
        );
      });
}

/// Small heading above a group.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 8),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          children: [
            Semantics(
              header: true,
              child: Text(text, style: context.text.titleSmall?.copyWith(color: context.colors.muted)),
            ),
            ?trailing,
          ],
        ),
      );
}

/// A card of rows separated by hairlines.
class RowGroup extends StatelessWidget {
  const RowGroup({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card(
        child: Column(children: [
          for (final (i, child) in children.indexed) ...[if (i > 0) const Divider(), child],
        ]),
      );
}

/// A labelled number, e.g. "Spent this month  ₹12,400".
class StatTile extends StatelessWidget {
  const StatTile({super.key, required this.label, required this.value, this.hint, this.color});
  final String label, value;
  final String? hint;
  final Color? color;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(label, style: context.text.bodySmall?.copyWith(color: context.colors.muted)),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(value, style: context.text.titleLarge?.copyWith(color: color)),
            ),
            if (hint != null) ...[
              const SizedBox(height: 2),
              Text(hint!, style: context.text.bodySmall?.copyWith(color: context.colors.faint)),
            ],
          ]),
        ),
      );
}

/// Tiles side by side, as many columns as fit.
class TileGrid extends StatelessWidget {
  const TileGrid({super.key, required this.children, this.minWidth = 150});
  final List<Widget> children;
  final double minWidth;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, size) {
        final columns = (size.maxWidth / minWidth).floor().clamp(1, children.isEmpty ? 1 : children.length);
        return Column(spacing: 10, children: [
          for (var i = 0; i < children.length; i += columns)
            IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 10, children: [
                for (var j = i; j < i + columns; j++)
                  Expanded(child: j < children.length ? children[j] : const SizedBox()),
              ]),
            ),
        ]);
      });
}

enum Tone { neutral, accent, positive, warning, negative }

class Tag extends StatelessWidget {
  const Tag(this.text, {super.key, this.tone = Tone.neutral});
  final String text;
  final Tone tone;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final color = switch (tone) {
      Tone.neutral => c.muted,
      Tone.accent => c.accent,
      Tone.positive => c.positive,
      Tone.warning => c.warning,
      Tone.negative => c.negative,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
          color: tone == Tone.accent ? c.accentSoft : c.raised, borderRadius: BorderRadius.circular(5)),
      child: Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color)),
    );
  }
}

/// What a page shows before there is anything in it.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, required this.message, this.action});
  final IconData icon;
  final String title, message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 56),
        child: Column(children: [
          Icon(icon, size: 36, color: context.colors.faint),
          const SizedBox(height: 12),
          Text(title, style: context.text.titleMedium, textAlign: TextAlign.center),
          const SizedBox(height: 4),
          Text(message, style: TextStyle(color: context.colors.muted), textAlign: TextAlign.center),
          if (action != null) ...[const SizedBox(height: 16), action!],
        ]),
      );
}

/// A label above a form field.
class Field extends StatelessWidget {
  const Field(this.label, {super.key, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: context.text.bodySmall?.copyWith(color: context.colors.muted)),
          const SizedBox(height: 6),
          child,
        ]),
      );
}

/// Opens a form from the bottom of the screen. It scrolls, and moves up with
/// the keyboard. [builder]'s column stretches to the full width.
Future<T?> showFormSheet<T>(BuildContext context,
        {required String title, required List<Widget> Function(BuildContext context) builder}) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: context.text.titleLarge),
            const SizedBox(height: 16),
            ...builder(context),
          ]),
        ),
      ),
    );

Future<bool> confirm(BuildContext context,
    {required String title, required String message, required String action, bool destructive = false}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          style: destructive ? TextButton.styleFrom(foregroundColor: context.colors.negative) : null,
          child: Text(action),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// A short message at the bottom, optionally with one action such as Undo.
void notify(BuildContext context, String message, {String? action, VoidCallback? onAction}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(message),
      persist: false,
      action: action == null ? null : SnackBarAction(label: action, onPressed: onAction!),
    ));
}
