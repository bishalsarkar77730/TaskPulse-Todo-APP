/// How notes look on the phone, in the editor and in the reader.
library;

import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
// The parser the HTML widget uses too.
import 'package:html/parser.dart' as html;

import '../../controllers/note_html.dart';
import '../../core/theme.dart';

DefaultStyles noteStyles(BuildContext context) {
  final c = context.colors;
  final base = context.text.bodyLarge!.copyWith(fontSize: 16, height: 1.45);
  final em = MediaQuery.textScalerOf(context).scale(16);
  DefaultTextBlockStyle block(TextStyle style, {double above = 0}) => DefaultTextBlockStyle(
      style, const HorizontalSpacing(0, 0), VerticalSpacing(above, 0), const VerticalSpacing(0, 0), null);
  TextStyle heading(double size) => base.copyWith(fontSize: size, height: 1.3, fontWeight: FontWeight.w700);
  return DefaultStyles(
    paragraph: block(base),
    align: block(base),
    indent: block(base),
    leading: block(base),
    h1: block(heading(25), above: 8),
    h2: block(heading(21), above: 6),
    h3: block(heading(18), above: 4),
    h4: block(heading(16), above: 4),
    h5: block(heading(15), above: 4),
    h6: block(heading(14), above: 4),
    placeHolder: block(base.copyWith(color: c.faint)),
    lists: DefaultListBlockStyle(
      base, const HorizontalSpacing(0, 0), const VerticalSpacing(4, 4), const VerticalSpacing(0, 2), null, null,
      // The editor's own widths don't grow with the phone's text size.
      numberPointWidthBuilder: (_, count) => em * ('$count'.length < 3 ? 2 : '$count'.length / 2 + 1),
      indentWidthBuilder: (block, _, count, numberWidth) {
        final style = block.style.attributes;
        final indent = (style[Attribute.indent.key]?.value as num? ?? 0) * em;
        final list = style[Attribute.list.key];
        return HorizontalSpacing(indent + (list == null ? 0 : numberWidth(16, list == Attribute.ol ? count : 1)), 0);
      },
    ),
    link: TextStyle(color: c.accent, decoration: TextDecoration.underline, decorationColor: c.accent),
    small: const TextStyle(), // see extraStyleKey
    color: c.text,
  );
}

/// Shows what [extraStyleKey] carries, as far as it is readable here.
TextStyle extraNoteStyle(Attribute attribute, AppColors colors) {
  if (attribute.key != extraStyleKey) return const TextStyle();
  final css = parseCss('${attribute.value ?? ''}');
  final (text, background) = _readable(css, colors);
  final font = '${css['font-family']}'.toLowerCase();
  return TextStyle(
    color: text,
    backgroundColor: background,
    fontSize: _fontSize(css['font-size']),
    fontFamily: font.contains('mono') || font.contains('courier') || font.contains('consolas') ? 'monospace' : null,
    fontWeight: switch (int.tryParse(css['font-weight'] ?? '')) {
      final w? when w < 600 => FontWeight.values[(w ~/ 100 - 1).clamp(0, 8)],
      _ => null,
    },
  );
}

double? _fontSize(String? css) => switch (css) {
      'x-small' || 'small' => 14,
      'large' => 19,
      'x-large' => 22,
      'xx-large' => 26,
      // The desktop's normal text is 9 or 10 pt, the phone's 16.
      final size? when size.endsWith('pt') => switch (double.tryParse(size.substring(0, size.length - 2))) {
          final pt? when pt > 10 => (pt * 1.6).clamp(16, 30).toDouble(),
          final pt? when pt < 9 => 14,
          _ => null,
        },
      _ => null,
    };

/// Text colours that would vanish on this theme's background are left out;
/// text on a coloured background gets a colour that can be read.
(Color?, Color?) _readable(Map<String, String> css, AppColors c) {
  final background = _color(css['background-color']);
  var text = _color(css['color']);
  if (text != null && _contrast(text, background ?? c.surface) < 3) text = null;
  if (text == null && background != null && _contrast(c.text, background) < 4.5) {
    text = background.computeLuminance() > .4 ? AppColors.light.text : AppColors.dark.text;
  }
  return (text, background);
}

double _contrast(Color a, Color b) {
  final x = a.computeLuminance() + .05, y = b.computeLuminance() + .05;
  return x > y ? x / y : y / x;
}

/// `#rgb`, `#rrggbb` and `rgb[a](...)`, which is all Qt writes.
Color? _color(String? css) {
  if (css == null) return null;
  if (css.startsWith('#')) {
    var hex = css.substring(1);
    if (hex.length == 3) hex = hex.split('').map((d) => '$d$d').join();
    final value = hex.length == 6 ? int.tryParse(hex, radix: 16) : null;
    return value == null ? null : Color(0xFF000000 | value);
  }
  if (css.startsWith('rgb')) {
    final n = [for (final m in RegExp(r'[\d.]+').allMatches(css)) double.tryParse(m[0]!) ?? 0];
    if (n.length < 3 || (n.length > 3 && n[3] < .1)) return null;
    return Color.fromARGB(255, n[0].round(), n[1].round(), n[2].round());
  }
  return null;
}

String cssColor(Color color) => '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

/// Note HTML for the read-only view: the phone's own font and size, colours
/// that can be read, and no pictures from outside the note (they may be files
/// on the computer, and loading them would tell a website about the note).
String readerHtml(String content, AppColors colors) {
  final body = html.parse(content).body!;
  for (final e in body.querySelectorAll('[style]')) {
    final css = parseCss(e.attributes['style']);
    var (text, background) = _readable(css, colors);
    if (e.parent?.localName == 'a') text = null; // links have the app's colour
    for (final name in ['font-family', 'color', 'background-color']) {
      css.remove(name);
    }
    if ('${css['font-size']}'.endsWith('pt')) css.remove('font-size');
    if (text != null) css['color'] = cssColor(text);
    if (background != null) css['background-color'] = cssColor(background);
    e.attributes['style'] = [for (final p in css.entries) '${p.key}:${p.value}'].join(';');
  }
  for (final e in body.querySelectorAll('[bgcolor]')) {
    e.attributes.remove('bgcolor');
  }
  for (final image in body.querySelectorAll('img')) {
    if (!'${image.attributes['src']}'.startsWith('data:image/')) {
      image.replaceWith(html.parseFragment('<i>[image on your computer]</i>'));
    }
  }
  return body.innerHtml;
}
