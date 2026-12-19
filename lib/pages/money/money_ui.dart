import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'common.dart';

const categoryIcons = <String, IconData>{
  'General': Icons.receipt_outlined,
  'Food': Icons.restaurant_outlined,
  'Groceries': Icons.shopping_basket_outlined,
  'Shopping': Icons.shopping_bag_outlined,
  'Travel': Icons.directions_transit_outlined,
  'Health': Icons.medical_services_outlined,
  'Entertainment': Icons.movie_outlined,
  'Education': Icons.school_outlined,
  'Subscriptions': Icons.autorenew,
  'Gifts': Icons.card_giftcard_outlined,
  'Extras': Icons.bolt_outlined,
  'Fixed': Icons.home_outlined,
  'EMI': Icons.event_repeat_outlined,
  'Saving': Icons.savings_outlined,
};

IconData categoryIcon(String category) => categoryIcons[category] ?? Icons.receipt_outlined;

TextStyle? heroNumber(BuildContext context, {double size = 38, Color? color}) => context.text.displayMedium?.copyWith(
  fontSize: size,
  fontWeight: FontWeight.w600,
  letterSpacing: -size * .025,
  height: 1.1,
  color: color,
  fontFeatures: tabular,
);

class RowGlyph extends StatelessWidget {
  const RowGlyph(this.icon, {super.key, this.color, this.background});
  final IconData icon;
  final Color? color, background;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ExcludeSemantics(
      child: Container(
        width: 36,
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: background ?? c.fill, shape: BoxShape.circle),
        child: Icon(icon, size: 18, color: color ?? c.text2),
      ),
    );
  }
}

class InitialGlyph extends StatelessWidget {
  const InitialGlyph(this.name, {super.key});
  final String name;

  @override
  Widget build(BuildContext context) {
    final c = context.colors, letter = name.trim().isEmpty ? '?' : name.trim().characters.first.toUpperCase();
    return ExcludeSemantics(
      child: Container(
        width: 36,
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: c.fill,
          shape: BoxShape.circle,
          border: Border.all(color: c.stroke),
        ),
        child: Text(letter, style: context.text.titleSmall?.copyWith(color: c.text2)),
      ),
    );
  }
}

class MoneyHero extends StatelessWidget {
  const MoneyHero({
    super.key,
    required this.label,
    required this.amount,
    this.unit,
    this.amountColor,
    this.badge,
    this.caption,
    this.captionColor,
    this.progress,
    this.progressColor,
    this.footer,
    this.onTap,
    this.trailing,
  });

  final String label, amount;
  final String? unit, caption;
  final Color? amountColor, captionColor, progressColor;
  final Widget? badge, footer, trailing;
  final double? progress;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final number = heroNumber(context, color: amountColor);
    final figure = Text.rich(
      TextSpan(
        children: [
          TextSpan(text: amount, style: number),
          if (unit != null)
            TextSpan(
              text: unit,
              style: context.text.titleMedium?.copyWith(color: c.text2, fontWeight: FontWeight.w500),
            ),
        ],
      ),
      maxLines: 1,
    );
    final body = Padding(
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: context.text.labelLarge?.copyWith(color: c.text2, fontWeight: FontWeight.w500),
                ),
              ),
              if (badge != null) Flexible(child: badge!),
              ?trailing,
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: figure),
          if (caption != null) ...[
            const SizedBox(height: 6),
            Text(caption!, style: context.text.bodyMedium?.copyWith(color: captionColor ?? c.text2)),
          ],
          if (progress != null) ...[
            const SizedBox(height: 16),
            ExcludeSemantics(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(
                  value: progress!.clamp(0, 1),
                  minHeight: 4,
                  color: progressColor ?? c.text2,
                  backgroundColor: c.stroke,
                ),
              ),
            ),
          ],
          if (footer != null) ...[const SizedBox(height: 12), footer!],
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 20),
      child: onTap == null
          ? body
          : Material(
              type: MaterialType.transparency,
              borderRadius: BorderRadius.circular(Radii.card),
              clipBehavior: Clip.antiAlias,
              child: InkWell(onTap: onTap, child: body),
            ),
    );
  }
}

typedef SplitPart = ({String label, double amount, Color color});

class SplitBar extends StatelessWidget {
  const SplitBar(this.parts, {super.key, this.capacity, this.height = 8});
  final List<SplitPart> parts;
  final double? capacity;
  final double height;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final shown = parts.where((p) => p.amount > 0).toList();
    final sum = shown.fold(0.0, (total, p) => total + p.amount);
    final whole = capacity != null && capacity! > sum ? capacity! : sum;
    if (whole <= 0) {
      return ExcludeSemantics(
        child: Container(
          height: height,
          decoration: BoxDecoration(color: c.stroke, borderRadius: BorderRadius.circular(height)),
        ),
      );
    }
    int flex(double amount) => (amount / whole * 1000).round().clamp(1, 1000);
    final rest = whole - sum;
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(height),
        child: SizedBox(
          height: height,
          child: Row(
            spacing: 2,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final part in shown)
                Expanded(
                  flex: flex(part.amount),
                  child: ColoredBox(color: part.color),
                ),
              if (rest > 0)
                Expanded(
                  flex: flex(rest),
                  child: ColoredBox(color: c.stroke),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class LegendRow extends StatelessWidget {
  const LegendRow({
    super.key,
    required this.color,
    required this.label,
    required this.amount,
    this.share,
    this.strong = false,
  });
  final Color? color;
  final String label, amount;
  final String? share;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final value = Text(
      amount,
      style: context.text.titleSmall?.copyWith(fontFeatures: tabular, fontWeight: strong ? FontWeight.w700 : null),
    );
    final percent = share == null
        ? null
        : SizedBox(
            width: 44,
            child: Text(
              share!,
              textAlign: TextAlign.end,
              style: context.text.bodySmall?.copyWith(color: c.faint, fontFeatures: tabular),
            ),
          );
    final name = Text(label, style: context.text.bodyMedium?.copyWith(fontWeight: strong ? FontWeight.w600 : null));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 18,
            child: color == null
                ? null
                : Align(
                    alignment: Alignment.centerLeft,
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
                      child: const SizedBox.square(dimension: 10),
                    ),
                  ),
          ),
          Expanded(
            child: largeText(context)
                ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [name, value])
                : name,
          ),
          if (!largeText(context)) ...[const SizedBox(width: 12), value],
          ?percent,
        ],
      ),
    );
  }
}

typedef Figure = ({String label, String value, String? hint, Color? color});

class FigureStrip extends StatelessWidget {
  const FigureStrip(this.figures, {super.key});
  final List<Figure> figures;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget cell(Figure f) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(f.label, style: context.text.labelMedium?.copyWith(color: c.text2)),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              f.value,
              maxLines: 1,
              style: context.text.titleMedium?.copyWith(fontFeatures: tabular, color: f.color, letterSpacing: -.3),
            ),
          ),
          if (f.hint != null) ...[
            const SizedBox(height: 2),
            Text(f.hint!, style: context.text.bodySmall?.copyWith(color: c.faint)),
          ],
        ],
      ),
    );
    return Card(
      child: LayoutBuilder(
        builder: (context, size) {
          final stacked = largeText(context) || size.maxWidth / figures.length < 112;
          if (stacked) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, f) in figures.indexed) ...[if (i > 0) const Divider(), cell(f)],
              ],
            );
          }
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, f) in figures.indexed) ...[
                  if (i > 0) VerticalDivider(width: 1, thickness: 1, color: c.stroke, indent: 14, endIndent: 14),
                  Expanded(child: cell(f)),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class PlainCard extends StatelessWidget {
  const PlainCard({super.key, required this.child, this.padding = const EdgeInsets.fromLTRB(18, 16, 18, 16)});
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(padding: padding, child: child),
  );
}
