/// Notes are stored as the rich-text HTML Qt writes (`QTextEdit.toHtml()`), or
/// as simple HTML. This turns it into the phone editor's document and back.
///
/// Everything Qt can put in a line of text survives an edit on the phone:
/// what the editor has no button for (fonts, colours, spacing, list types)
/// travels along in hidden attributes. Notes with tables, images and the like
/// are not converted; see [NoteDocument.readOnlyReason].
library;

import 'package:flutter_quill/quill_delta.dart';
// The parser flutter_quill and the HTML widget use too.
import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;

/// Character CSS without an editor equivalent, e.g. `color:#b85432;`. The
/// editor only accepts attribute names it knows on text, so this borrows one
/// that nothing in the app uses.
const extraStyleKey = 'small';

/// Paragraph CSS other than the defaults below.
const _blockKey = 'qt-block';

/// `<number of the list>|type=a|start=3`. The number keeps two lists that
/// follow each other apart.
const _listKey = 'qt-list';

const _blockDefaults = {
  'margin-top': '0px',
  'margin-bottom': '0px',
  'margin-left': '0px',
  'margin-right': '0px',
  '-qt-block-indent': '0',
  'text-indent': '0px',
};

/// Qt's sizes for h1 to h5 (h6 is plain text).
const _headingSizes = ['xx-large', 'x-large', 'large', 'medium', 'small', ''];

const _characterCss = {
  'font-family', 'font-size', 'color', 'background-color', 'letter-spacing', 'word-spacing', //
  'font-variant', 'text-transform',
};

const _newDocument = '<!DOCTYPE HTML PUBLIC "-//W3C//DTD HTML 4.0//EN" "http://www.w3.org/TR/REC-html40/strict.dtd">\n'
    '<html><head><meta name="qrichtext" content="1" /><meta charset="utf-8" /><style type="text/css">\n'
    'p, li { white-space: pre-wrap; }\n'
    'hr { height: 1px; border-width: 0; }\n'
    'li.unchecked::marker { content: "\\2610"; }\n'
    'li.checked::marker { content: "\\2612"; }\n'
    '</style></head><body>';

class NoteDocument {
  NoteDocument._(this.delta, this._head, this.readOnlyReason);

  final Delta delta;

  /// The original up to and including `<body ...>`: it holds the note's font.
  final String _head;

  /// Why the note can't be edited on the phone, e.g. "a table", or null.
  final String? readOnlyReason;

  factory NoteDocument.parse(String? content) {
    final source = content ?? '';
    final reader = _Reader(source)..read();
    final body = RegExp(r'<body\b[^>]*>', caseSensitive: false).firstMatch(source);
    final head = reader.fromQt && body != null ? source.substring(0, body.end) : _newDocument;
    var missing = reader.missing.toList();
    if (missing.length > 1) missing.remove(_unknown);
    // A last check that nothing would get lost, whatever the note contains.
    if (missing.isEmpty && _letters(_write(reader.delta, head)) != _letters(source)) {
      missing = [_unknown];
    }
    return NoteDocument._(reader.delta, head, missing.isEmpty ? null : _join(missing));
  }

  /// The HTML for an edited version of this note.
  String toHtml(Delta edited) => _write(edited, _head);

  static String _letters(String content) => plainText(content).replaceAll(RegExp(r'\s'), '');

  static String _join(List<String> parts) => parts.length == 1
      ? parts.single
      : '${parts.take(parts.length - 1).join(', ')} and ${parts.last}';
}

const _unknown = 'formatting the phone can\'t edit';

// ── plain text ───────────────────────────────────────────────────────────

final _head = RegExp(r'<(head|style|script)\b.*?</\1\s*>', caseSensitive: false, dotAll: true);
final _blockEnd = RegExp(r'<\s*(br|/p|/div|ul|ol|/li|/h[1-6]|/tr|hr)\b[^>]*>', caseSensitive: false);
final _tag = RegExp(r'<[^>]+>');
final _spaces = RegExp(r'[ \t\r\f\v]+');

/// The words of a note, for searching and previews. The same as the desktop's.
String plainText(Object? content) {
  var text = '${content ?? ''}';
  if (text.isEmpty) return '';
  text = text.replaceAll(_head, '').replaceAll(_blockEnd, '\n').replaceAll(_tag, '');
  if (text.contains('&')) text = html.parseFragment(text).text ?? '';
  return [
    for (final line in text.replaceAll(' ', '\n').replaceAll(' ', ' ').split('\n'))
      if (line.replaceAll(_spaces, ' ').trim() case final l when l.isNotEmpty) l
  ].join('\n');
}

// ── reading ──────────────────────────────────────────────────────────────

Map<String, String> parseCss(String? text) => {
      for (final part in (text ?? '').split(';'))
        if (part.indexOf(':') case final at when at > 0)
          part.substring(0, at).trim().toLowerCase(): part.substring(at + 1).trim()
    };

String _css(Map<String, String> css) => [for (final e in css.entries) '${e.key}:${e.value};'].join(' ');

/// How a piece of text looks; children start with a copy of their parent's.
class _Format {
  _Format();
  _Format.from(_Format f)
      : weight = f.weight,
        italic = f.italic,
        underline = f.underline,
        strike = f.strike,
        script = f.script,
        link = f.link,
        css = {...f.css};

  int? weight;
  bool italic = false, underline = false, strike = false;
  String? script, link;
  Map<String, String> css = {};

  void apply(Map<String, String> style) {
    for (final MapEntry(:key, :value) in style.entries) {
      switch (key) {
        case 'font-weight':
          weight = switch (value) { 'bold' => 700, 'normal' => 400, _ => int.tryParse(value) ?? weight };
        case 'font-style':
          italic = value != 'normal';
        case 'text-decoration':
          underline = value.contains('underline');
          strike = value.contains('line-through');
          value.contains('overline') ? css[key] = 'overline' : css.remove(key);
        case 'vertical-align':
          script = switch (value) { 'sub' => 'sub', 'super' => 'super', _ => null };
        case _ when _characterCss.contains(key):
          css[key] = value;
      }
    }
  }

  Map<String, dynamic>? attributes(int heading) {
    final extra = {...css};
    final bold = (weight ?? 400) >= 600;
    if (heading > 0 && heading < 6) {
      // Headings are bold and large by themselves.
      if (weight != null && !bold) extra['font-weight'] = '$weight';
      if (extra['font-size'] == _headingSizes[heading - 1]) extra.remove('font-size');
    } else if (weight != null && weight != 400 && weight != 700) {
      extra['font-weight'] = '$weight';
    }
    if (heading == 0 && extra['font-size'] == 'medium') extra.remove('font-size');
    if (link != null) extra.remove('color'); // links have their own colour and line
    final result = {
      if (bold && (heading == 0 || heading == 6)) 'bold': true,
      if (italic) 'italic': true,
      if (underline && link == null) 'underline': true,
      if (strike) 'strike': true,
      'script': ?script,
      'link': ?link,
      if (extra.isNotEmpty) extraStyleKey: _css(extra),
    };
    return result.isEmpty ? null : result;
  }
}

class _Line {
  _Line(this.attributes, {this.heading = 0, this.keep = false, this.ignoreBreak = false});
  final Map<String, dynamic> attributes;
  final int heading;
  final bool keep; // even if it stays empty
  bool ignoreBreak; // Qt puts a <br> in empty paragraphs
  final runs = <(String, _Format)>[];
}

class _List {
  _List(this.ordered, this.level, this.info);
  final bool ordered;
  final int level;
  final String info;
}

class _Reader {
  _Reader(String source)
      : fromQt = source.contains('qrichtext'),
        // List items whose bullet has a style get two style attributes from Qt.
        _source = source.replaceAllMapped(
            RegExp(r'''(<li\b[^>]*?)style="([^"]*)" style="([^"]*)"''', caseSensitive: false),
            (m) => '${m[1]}style="${m[2]} ${m[3]}"');

  final bool fromQt;
  final String _source;
  final delta = Delta();
  final missing = <String>{};
  var _lists = 0;
  _Line? _line;

  void read() {
    if (_source.trim().isNotEmpty) _children(html.parse(_source).body!, _Format(), const []);
    _endLine();
    if (delta.isEmpty) delta.insert('\n');
  }

  void _children(Node parent, _Format format, List<_List> lists) {
    for (final node in parent.nodes) {
      if (node is Text) {
        _text(node.data, format, lists);
      } else if (node is Element) {
        _element(node, format, lists);
      }
    }
  }

  void _text(String text, _Format format, List<_List> lists) {
    if (_line == null && text.trim().isEmpty) return;
    final line = _line ??= _Line(_paragraph(const {}, lists));
    if (fromQt) {
      text = text.replaceAll(RegExp(r'[\r\n]'), '');
    } else {
      text = text.replaceAll(RegExp(r'[ \t\r\n\f]+'), ' ');
      final before = line.runs.isEmpty ? '' : line.runs.last.$1;
      if (before.isEmpty || before.endsWith(' ') || before.endsWith(' ')) text = text.trimLeft();
    }
    if (text.isNotEmpty) line.runs.add((text, _Format.from(format)));
  }

  void _element(Element e, _Format parent, List<_List> lists) {
    final tag = e.localName!;
    final style = parseCss(e.attributes['style']);
    final format = _Format.from(parent);
    switch (tag) {
      case 'head' || 'style' || 'script' || 'meta' || 'title':
        return;
      case 'br':
        final line = _line ??= _Line(_paragraph(const {}, lists));
        if (line.ignoreBreak) {
          line.ignoreBreak = false;
        } else {
          line.runs.add((' ', _Format.from(format)));
        }
        return;
      case 'div' || 'center':
        _endLine();
        _children(e, format..apply(style), lists);
        _endLine();
        return;
      case 'p' || 'h1' || 'h2' || 'h3' || 'h4' || 'h5' || 'h6':
        final heading = tag == 'p' ? 0 : int.parse(tag[1]);
        final empty = style['-qt-paragraph-type'] == 'empty';
        final item = _line;
        if (item != null && item.attributes.containsKey(_listKey) && item.runs.isEmpty) {
          // <li><p>: the paragraph is the list item.
          _line = _Line({...item.attributes, if (heading > 0) 'header': heading}, heading: heading, keep: true);
        } else {
          _endLine();
          _line = _Line(_paragraph(style, lists, e, heading), heading: heading, keep: empty, ignoreBreak: empty);
        }
        _children(e, format..apply(style), lists);
        _endLine();
        return;
      case 'ul' || 'ol':
        _endLine();
        final level = int.tryParse(style['-qt-list-indent'] ?? '') ?? lists.length + 1;
        final info = [
          '${++_lists}',
          if (e.attributes['type'] case final type?) 'type=$type',
          if (e.attributes['start'] case final start?) 'start=$start',
        ].join('|');
        _children(e, format, [...lists, _List(tag == 'ol', level < 1 ? 1 : level, info)]);
        _endLine();
        return;
      case 'li' when lists.isNotEmpty:
        _endLine();
        final list = lists.last, empty = style['-qt-paragraph-type'] == 'empty';
        final checked = e.classes.contains('checked'), unchecked = e.classes.contains('unchecked');
        _line = _Line({
          ..._paragraph(style, const [], e),
          'list': list.ordered ? 'ordered' : checked ? 'checked' : unchecked ? 'unchecked' : 'bullet',
          if (list.level > 1) 'indent': list.level - 1,
          _listKey: list.info,
        }, keep: true, ignoreBreak: empty);
        _children(e, format..apply(style), lists);
        _endLine();
        return;
      case 'b' || 'strong':
        format.weight = 700;
      case 'i' || 'em':
        format.italic = true;
      case 'u' || 'ins':
        format.underline = true;
      case 's' || 'strike' || 'del':
        format.strike = true;
      case 'sub':
        format.script = 'sub';
      case 'sup':
        format.script = 'super';
      case 'a':
        if (e.attributes['href'] case final href? when href.isNotEmpty) format.link = href;
      case 'span':
        break;
      case 'table':
        missing.add('a table');
        if (e.querySelector('img') != null) missing.add('an image');
        return;
      case 'img':
        missing.add('an image');
      case 'hr':
        missing.add('a dividing line');
      case 'pre':
        missing.add('a block of code');
      default:
        missing.add(_unknown);
    }
    _children(e, format..apply(style), lists);
  }

  Map<String, dynamic> _paragraph(Map<String, String> style, List<_List> lists, [Element? e, int heading = 0]) {
    final css = {
      for (final MapEntry(:key, :value) in style.entries)
        if (!key.startsWith('font') &&
            !const {'-qt-paragraph-type', 'color', 'text-decoration', 'vertical-align', '-qt-user-state'}.contains(key) &&
            _blockDefaults[key] != value)
          key: value
    };
    final item = e?.localName == 'li', rtl = e?.attributes['dir'] == 'rtl';
    // Text inside a list item's second paragraph stays under the item.
    var indent = int.tryParse(css['-qt-block-indent'] ?? '') ?? lists.length;
    if (item) indent = 0; // the list decides
    if (!item) css.remove('-qt-block-indent');
    return {
      if (heading > 0) 'header': heading,
      'align': ?_align(e?.attributes['align'], rtl),
      if (rtl) 'direction': 'rtl',
      if (indent > 0) 'indent': indent,
      if (css.isNotEmpty) _blockKey: _css(css),
    };
  }

  void _endLine() {
    final line = _line;
    _line = null;
    if (line == null) return;
    if (!fromQt && line.runs.isNotEmpty) {
      final (text, format) = line.runs.removeLast();
      line.runs.add((text.endsWith(' ') ? text : text.trimRight(), format));
    }
    line.runs.removeWhere((r) => r.$1.isEmpty);
    if (line.runs.isEmpty && !line.keep) return;
    for (final (text, format) in line.runs) {
      delta.insert(text, format.attributes(line.heading));
    }
    delta.insert('\n', line.attributes.isEmpty ? null : line.attributes);
  }
}

/// In right-to-left paragraphs the editor's "left" is the start of the line,
/// so the right; Qt's is always the left.
String? _align(Object? align, bool rtl) => switch (align) {
      'left' => rtl ? 'right' : 'left',
      'right' => rtl ? 'left' : 'right',
      'center' || 'justify' => '$align',
      _ => null,
    };

// ── writing ──────────────────────────────────────────────────────────────

String _escape(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll(' ', '&nbsp;')
    .replaceAll(' ', '<br />');

class _Open {
  _Open(this.level, this.tag, this.number);
  final int level;
  final String tag;
  String? number;
}

String _write(Delta delta, String head) {
  final out = StringBuffer(head);
  final lists = <_Open>[];

  void closeList() => out.write('</li></${lists.removeLast().tag}>');

  void line(String content, Map<String, dynamic> attributes) {
    final kind = attributes['list'] as String?;
    final heading = (attributes['header'] as num?)?.toInt() ?? 0;
    final indent = (attributes['indent'] as num?)?.toInt() ?? 0;
    final css = {
      ..._blockDefaults,
      ...parseCss(attributes[_blockKey] as String?),
      if (kind == null && indent > 0) '-qt-block-indent': '$indent',
    };
    final rtl = attributes['direction'] == 'rtl', align = _align(attributes['align'], rtl);
    final tag = [
      if (align != null) ' align="$align"',
      if (rtl) ' dir=\'rtl\'',
      ' style="${content.isEmpty ? '-qt-paragraph-type:empty;' : ''} ${_escape(_css(css))}"',
    ].join();
    final text = content.isEmpty ? '<br />' : content;

    if (kind == null) {
      while (lists.isNotEmpty) {
        closeList();
      }
      final name = heading > 0 ? 'h$heading' : 'p';
      out.write('\n<$name$tag>$text</$name>');
      return;
    }

    final level = indent + 1, name = kind == 'ordered' ? 'ol' : 'ul';
    final info = '${attributes[_listKey] ?? ''}'.split('|');
    final number = info.first.isEmpty ? null : info.first;
    while (lists.isNotEmpty && lists.last.level > level) {
      closeList();
    }
    if (lists.isNotEmpty && lists.last.level == level) {
      final open = lists.last;
      if (open.tag == name && (number == null || open.number == null || number == open.number)) {
        open.number ??= number;
        out.write('</li>');
      } else {
        closeList();
      }
    }
    if (lists.isEmpty || lists.last.level < level) {
      lists.add(_Open(level, name, number));
      final details = [
        for (final part in info.skip(1))
          if (part.split('=') case [final key, final value]
              // The kind of list may have been changed since.
              when const {'disc', 'circle', 'square'}.contains(value) ? name == 'ul' : name == 'ol')
            ' $key="${_escape(value)}"'
      ].join();
      out.write('\n<$name$details style="margin-top: 0px; margin-bottom: 0px; margin-left: 0px; '
          'margin-right: 0px; -qt-list-indent: $level;">');
    }
    final mark = kind == 'checked' || kind == 'unchecked' ? ' class="$kind"' : '';
    out.write(heading > 0 ? '\n<li$mark$tag><h$heading$tag>$text</h$heading>' : '\n<li$mark$tag>$text');
  }

  var content = StringBuffer();
  for (final op in delta.toList()) {
    if (op.data is! String) continue;
    final parts = (op.data as String).split('\n');
    for (final (i, part) in parts.indexed) {
      if (i > 0) {
        line(content.toString(), op.attributes ?? const {});
        content = StringBuffer();
      }
      if (part.isNotEmpty) content.write(_run(part, op.attributes ?? const {}));
    }
  }
  if (content.isNotEmpty) line(content.toString(), const {});
  while (lists.isNotEmpty) {
    closeList();
  }
  return '$out</body></html>';
}

String _run(String text, Map<String, dynamic> attributes) {
  final css = parseCss(attributes[extraStyleKey] as String?);
  final bold = attributes['bold'] == true, weight = int.tryParse(css['font-weight'] ?? '');
  // Bold may have been switched on or off since the weight was read.
  if (weight != null && (weight >= 600) != bold) css.remove('font-weight');
  if (bold) css.putIfAbsent('font-weight', () => '700');
  if (attributes['italic'] == true) css['font-style'] = 'italic';
  final lines = [
    if (attributes['underline'] == true) 'underline',
    ?css['text-decoration'],
    if (attributes['strike'] == true) 'line-through',
  ];
  if (lines.isNotEmpty) css['text-decoration'] = lines.join(' ');
  if (attributes['script'] case final String script) css['vertical-align'] = script;

  var result = _escape(text);
  if (css.isNotEmpty) result = '<span style=" ${_escape(_css(css))}">$result</span>';
  if (attributes['link'] case final String link) result = '<a href="${_escape(link)}">$result</a>';
  return result;
}
