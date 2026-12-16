import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/painting.dart' show TextSelection;
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_quill/quill_delta.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:taskpulse/controllers/note_html.dart';
import 'package:taskpulse/controllers/notes.dart';
import 'package:taskpulse/models/merge.dart';

import 'support.dart';

const _qt = r'''
import json, os, sys, tempfile
os.environ["QT_QPA_PLATFORM"] = "offscreen"
os.environ["APPDATA"] = tempfile.mkdtemp()
sys.path.insert(0, "../soft")
from PySide6.QtCore import Qt
from PySide6.QtGui import QFont, QTextCursor, QTextListFormat, QTextTableFormat, QTextBlockFormat
from PySide6.QtTest import QTest
from PySide6.QtWidgets import QApplication
app = QApplication([])
from taskpulse.views.pages.notes import RichEditor
DISC, DECIMAL = QTextListFormat.Style.ListDisc, QTextListFormat.Style.ListDecimal

def editor(html=None):
    e = RichEditor()
    if html is not None:
        e.set_html_quietly(html)
    return e

def describe(html):
    e = editor(html)
    out, block = [], e.document().begin()
    while block.isValid():
        runs, it = [], block.begin()
        while not it.atEnd():
            f = it.fragment(); c = f.charFormat()
            brush = lambda b: None if b.style() == Qt.BrushStyle.NoBrush else b.color().name()
            look = {"bold": c.fontWeight() >= 600, "italic": c.fontItalic(), "strike": c.fontStrikeOut(),
                    "underline": c.fontUnderline(), "link": c.anchorHref(),
                    "color": None if c.isAnchor() else brush(c.foreground()), "background": brush(c.background()),
                    "family": c.fontFamilies() or [], "size": [c.fontPointSize(), c.intProperty(c.Property.FontSizeAdjustment)],
                    "script": c.verticalAlignment().name}
            if runs and runs[-1][1] == look:
                runs[-1][0] += f.text()
            else:
                runs.append([f.text(), look])
            it += 1
        l, b = block.textList(), block.blockFormat()
        out.append({"runs": runs, "heading": b.headingLevel(), "align": int(b.alignment().value),
                    "indent": b.indent(), "rtl": b.layoutDirection() == Qt.LayoutDirection.RightToLeft,
                    "margins": [b.topMargin(), b.bottomMargin(), b.leftMargin()], "marker": b.marker().name,
                    "list": [l.format().style().name, l.format().indent(), l.itemNumber(block), l.format().start()] if l else None})
        block = block.next()
    return out

def typed():
    e = editor()
    e.setFont(QFont("Segoe UI", 10))
    e.insertPlainText("Shopping for Asha & <Co>"); e.toggle_heading()
    QTest.keyClick(e, Qt.Key.Key_Return); e.toggle_heading()
    e.insertPlainText("Plain, "); e.toggle_bold(); e.insertPlainText("bold, "); e.toggle_italic()
    e.insertPlainText("both, "); e.toggle_bold(); e.toggle_underline(); e.insertPlainText("italic underlined"); e.toggle_italic()
    e.toggle_underline(); e.toggle_strike(); e.insertPlainText(" gone"); e.toggle_strike()
    QTest.keyClick(e, Qt.Key.Key_Return); QTest.keyClick(e, Qt.Key.Key_Return)
    e.make_list(DISC); e.insertPlainText("milk"); QTest.keyClick(e, Qt.Key.Key_Return); e.insertPlainText("two  spaces\tand a tab")
    QTest.keyClick(e, Qt.Key.Key_Return)
    c = e.textCursor(); f = QTextListFormat(); f.setStyle(DECIMAL); f.setIndent(2); c.createList(f)
    e.insertPlainText("first"); QTest.keyClick(e, Qt.Key.Key_Return); e.toggle_bold(); e.insertPlainText("second"); e.toggle_bold()
    QTest.keyClick(e, Qt.Key.Key_Return)
    e.make_list(DECIMAL); e.textCursor().currentList()
    e.insertPlainText("कल मिलते हैं   😀 ₹500"); QTest.keyClick(e, Qt.Key.Key_Return, Qt.KeyboardModifier.ShiftModifier)
    e.insertPlainText("same paragraph")
    return e.toHtml()

def pasted():
    return editor("""<h1>Big</h1><h3>Small <i>one</i></h3><p>See <a href='https://a.b/?x=1&y=2'>the &quot;page&quot;</a> now</p>
      <p style='margin-left:40px; line-height:150%'>In <span style='color:#c00000; background-color:#ffff00'>colour</span>,
      <span style='font-family:Georgia; font-size:14pt; letter-spacing:2px'>large</span>, H<sub>2</sub>O, x<sup>2</sup></p>
      <p align=center>middle</p><p align=right dir=rtl>شكرا</p><p align=justify>wide</p>
      <ul><li>one<ul><li>in<ol><li>deeper</li></ol></li><li>in 2</li></ul></li><li>two</li></ul>
      <ol><li>a</li><li>b</li></ol><ol type=a start=3><li>c</li><li>d</li></ol><ul type=square><li>s</li></ul>
      <ul><li class=checked>done</li><li class=unchecked>open</li></ul><h2>End <span style='font-weight:400'>light</span></h2>
      <p><b>all bold</b></p><ol><li><b>bold item</b></li></ol>""").toHtml()

def extras():
    out = {}
    e = editor("<p>before</p>"); t = QTextTableFormat(); t.setBorder(1); e.moveCursor(QTextCursor.MoveOperation.End)
    e.textCursor().insertTable(2, 2, t); out["table"] = e.toHtml()
    out["image"] = editor('<p>a<img src="data:image/png;base64,iVBORw0KGgo=" width="20"/></p>').toHtml()
    out["rule"] = editor("<p>a</p><hr><p>b</p>").toHtml()
    out["code"] = editor("<pre>a\n  b</pre>").toHtml()
    return out

if sys.argv[1] == "make":
    result = {"notes": {"typed": typed(), "pasted": pasted(), "empty": editor().toHtml()}, "extras": extras()}
else:
    result = {"read": [describe(h) for h in json.load(open(sys.argv[2], encoding="utf-8"))]}
sys.stdout.buffer.write(("@@" + json.dumps(result)).encode())
sys.stdout.flush()
os._exit(0)
''';

Json _runQt(List<String> arguments) {
  final result = Process.runSync(python, ['-c', _qt, ...arguments], stdoutEncoding: utf8, stderrEncoding: utf8);
  final at = '${result.stdout}'.indexOf('@@');
  if (at < 0) throw StateError('Qt failed: ${result.stderr}');
  return jsonDecode('${result.stdout}'.substring(at + 2)) as Json;
}

List<dynamic> _readInQt(List<String> pages) {
  final file = File('${Directory.systemTemp.createTempSync('taskpulse-qt-').path}/notes.json')
    ..writeAsStringSync(jsonEncode(pages));
  return _runQt(['read', file.path])['read'] as List;
}

final _hasQt = hasDesktop && Process.runSync(python, ['-c', 'import PySide6.QtWidgets']).exitCode == 0;

String _through(String content) {
  final note = NoteDocument.parse(content);
  expect(note.readOnlyReason, isNull, reason: content);
  return note.toHtml(Document.fromDelta(note.delta).toDelta());
}

Delta _delta(String content) => NoteDocument.parse(content).delta;

void main() {
  group('reading', () {
    test('simple HTML', () {
      expect(_delta('<p>x</p>'), Delta()..insert('x\n'));
      expect(_delta(''), Delta()..insert('\n'));
      expect(_delta('just  text'), Delta()..insert('just text\n'));
      expect(
        _delta(
          '<h2>Title</h2>\n<p>a <b>b</b> <i>c</i> &amp; &eacute;<br>next</p>\n<ul><li>1<ul><li>2</li></ul></li></ul>',
        ),
        Delta()
          ..insert('Title')
          ..insert('\n', {'header': 2})
          ..insert('a ')
          ..insert('b', {'bold': true})
          ..insert(' ')
          ..insert('c', {'italic': true})
          ..insert(' & é next\n1')
          ..insert('\n', {'list': 'bullet', 'qt-list': '1'})
          ..insert('2')
          ..insert('\n', {'list': 'bullet', 'indent': 1, 'qt-list': '2'}),
      );
    });

    test('links lose the colour of the theme they were made in', () {
      const qt =
          '<html><head><meta name="qrichtext"/></head><body><p><a href="https://x.y">'
          '<span style=" text-decoration: underline; color:#b85432;">here</span></a></p></body></html>';
      expect(
        _delta(qt),
        Delta()
          ..insert('here', {'link': 'https://x.y'})
          ..insert('\n'),
      );
    });

    test('list items whose bullet has a style of its own', () {
      const qt =
          '<html><head><meta name="qrichtext"/></head><body><ul><li style=" font-weight:700;" '
          'style=" margin-top:4px; margin-bottom:0px;">a<span style=" font-weight:400;">b</span></li></ul></body></html>';
      expect(
        _delta(qt),
        Delta()
          ..insert('a', {'bold': true})
          ..insert('b')
          ..insert('\n', {'list': 'bullet', 'qt-list': '1', 'qt-block': 'margin-top:4px;'}),
      );
    });

    test('what the phone cannot edit is named', () {
      String? reason(String html) => NoteDocument.parse(html).readOnlyReason;
      expect(reason('<table><tr><td>a</td></tr></table>'), 'a table');
      expect(reason('<p><img src="a.png"></p><table></table><hr>'), 'an image, a table and a dividing line');
      expect(reason('<marquee>hi</marquee>'), "formatting the phone can't edit");
      expect(reason('<p>fine</p>'), isNull);
      expect(reason('<ul><li>a<ul><li>b</li></ul></li></ul><div>c<p>d</p></div>'), isNull);
    });

    test('plain text', () {
      expect(
        plainText('<html><head><style>p{}</style></head><body><p>a&nbsp;b</p><p>&lt;c&gt;<br/>d</p></body></html>'),
        'a b\n<c>\nd',
      );
    });
  });

  group('writing', () {
    test('edits made on the phone', () {
      final edited = Delta()
        ..insert('Plan')
        ..insert('\n', {'header': 2})
        ..insert('go', {'bold': true, 'italic': true, 'underline': true, 'strike': true})
        ..insert(' to ')
        ..insert('it', {'link': 'https://x.y/?a=1&b="2"'})
        ..insert('\n\none')
        ..insert('\n', {'list': 'ordered'})
        ..insert('in')
        ..insert('\n', {'list': 'bullet', 'indent': 2})
        ..insert('two')
        ..insert('\n', {'list': 'ordered'});
      final html = NoteDocument.parse('').toHtml(edited);
      final again = _delta(html);
      final visible = Delta();
      for (final op in again.toList()) {
        visible.insert(op.data, {...?op.attributes}..remove('qt-list'));
      }
      expect(visible, edited);
      expect(_through(html), html);
    });

    test('a list type only stays while the list is of that kind', () {
      final note = NoteDocument.parse('<ol type="a" start="3"><li>x</li></ol>');
      String html(String kind) => note.toHtml(
        Delta()
          ..insert('x')
          ..insert('\n', {'list': kind, 'qt-list': '1|type=a|start=3'}),
      );
      expect(html('ordered'), contains('<ol type="a" start="3"'));
      expect(html('bullet'), contains('<ul style'));
    });

    test('bold can be taken off text with a semi-bold font', () {
      final note = NoteDocument.parse('<p><span style="font-weight:600">x</span></p>');
      expect(note.delta.first.attributes, {'bold': true, extraStyleKey: 'font-weight:600;'});
      expect(
        note.toHtml(
          Delta()
            ..insert('x', {extraStyleKey: 'font-weight:600;'})
            ..insert('\n'),
        ),
        isNot(contains('font-weight')),
      );
    });
  });

  group('with the desktop\'s editor', skip: _hasQt ? false : 'needs the desktop software and PySide6', () {
    late final made = _runQt(['make']);

    test('its notes come back exactly as they were', () {
      final notes = (made['notes'] as Map).cast<String, String>();
      final ours = [for (final html in notes.values) _through(html)];
      final seen = _readInQt([...notes.values, ...ours]);
      for (final (i, name) in notes.keys.indexed) {
        expect(seen[i + notes.length], seen[i], reason: name);
      }
      for (final html in ours) {
        expect(_through(html), html);
      }
    });

    test('an edit changes only what was edited', () {
      final html = (made['notes'] as Map)['pasted'] as String;
      final note = NoteDocument.parse(html);
      final document = Document.fromDelta(note.delta)..insert(0, 'Very ');
      final [before, after] = _readInQt([html, note.toHtml(document.toDelta())]);
      expect(after[0]['runs'][0][0], 'Very Big');
      after[0]['runs'][0][0] = 'Big';
      expect(after, before);
    });

    test('notes written on the phone look right there', () {
      final html = NoteDocument.parse('').toHtml(
        Delta()
          ..insert('Head')
          ..insert('\n', {'header': 2})
          ..insert('b', {'bold': true})
          ..insert('i', {'italic': true})
          ..insert('u', {'underline': true})
          ..insert('s', {'strike': true})
          ..insert('l', {'link': 'https://x.y'})
          ..insert('\n\none')
          ..insert('\n', {'list': 'bullet'})
          ..insert('in')
          ..insert('\n', {'list': 'ordered', 'indent': 1})
          ..insert('two')
          ..insert('\n', {'list': 'bullet'}),
      );
      final blocks = _readInQt([html]).single as List;
      expect(
        [for (final b in blocks) (b['runs'] as List).map((r) => r[0]).join()],
        ['Head', 'biusl', '', 'one', 'in', 'two'],
      );
      expect(blocks[0]['heading'], 2);
      expect(blocks[0]['runs'][0][1], containsPair('bold', true));
      final runs = blocks[1]['runs'] as List;
      expect(runs[0][1]['bold'], isTrue);
      expect(runs[1][1]['italic'], isTrue);
      expect(runs[2][1]['underline'], isTrue);
      expect(runs[3][1]['strike'], isTrue);
      expect(runs[4][1]['link'], 'https://x.y');
      expect(
        [for (final b in blocks) (b['list'] as List?)?.take(3).toList()],
        [
          null,
          null,
          null,
          ['ListDisc', 1, 0],
          ['ListDecimal', 2, 0],
          ['ListDisc', 1, 1],
        ],
      );
    });

    test('any editing on the phone reads the same there', () {
      final start = (made['notes'] as Map)['pasted'] as String;
      String spaced(String text) => text.replaceAll(RegExp(' +'), ' ').trim();
      final pages = <String>[], expected = <List<Object?>>[];
      for (var seed = 0; seed < 60; seed++) {
        final random = Random(seed), note = NoteDocument.parse(seed.isEven ? start : '');
        final editor = QuillController(
          document: Document.fromDelta(note.delta),
          selection: const TextSelection.collapsed(offset: 0),
        );
        for (var i = 0; i < 25; i++) {
          final end = editor.document.length - 1, at = random.nextInt(end + 1);
          final length = random.nextInt(min(8, end - at + 1));
          editor.updateSelection(TextSelection(baseOffset: at, extentOffset: at + length), ChangeSource.local);
          if (random.nextBool()) {
            final text = ['x', ' y ', '\n', '\n', 'a & <b>', 'p\nq', ''][random.nextInt(7)];
            editor.replaceText(at, length, text, TextSelection.collapsed(offset: at + text.length));
          } else {
            final format = [
              Attribute.bold,
              Attribute.italic,
              Attribute.underline,
              Attribute.h2,
              Attribute.ul,
              Attribute.ol,
              const LinkAttribute('https://x.y'),
            ][random.nextInt(7)];
            editor.formatSelection(random.nextInt(3) == 0 ? Attribute.clone(format, null) : format);
          }
        }
        final edited = editor.document.toDelta(), html = note.toHtml(edited), lines = <Object?>[];
        var text = '';
        for (final op in edited.toList()) {
          final parts = '${op.data}'.split('\n');
          for (final (i, part) in parts.indexed) {
            if (i > 0) {
              final look = op.attributes ?? const {}, level = (look['indent'] as int? ?? 0) + 1;
              lines.add([
                spaced(text),
                look['header'] ?? 0,
                look['list'] == null ? null : level,
                look['list'] == 'ordered',
              ]);
              text = '';
            }
            text += part;
          }
        }
        expected.add(lines);
        pages.add(html);
      }
      final seen = [
        for (final page in _readInQt(pages))
          [
            for (final b in page as List)
              [
                spaced((b['runs'] as List).map((r) => r[0]).join()),
                b['heading'],
                (b['list'] as List?)?[1],
                const ['ListDecimal', 'ListLowerAlpha'].contains((b['list'] as List?)?[0]),
              ],
          ],
      ];
      for (final (seed, lines) in expected.indexed) {
        expect(seen[seed], lines, reason: 'seed $seed');
      }
    });

    test('notes with tables and images are left alone', () {
      final reasons = (made['extras'] as Map).map(
        (name, html) => MapEntry('$name', NoteDocument.parse(html as String).readOnlyReason),
      );
      expect(reasons, {'table': 'a table', 'image': 'an image', 'rule': 'a dividing line', 'code': 'a block of code'});
    });
  });

  test('a preview is the start of the words, however long the note', () {
    String reference(String content) {
      final text = plainText(content).replaceAll('\n', ' ');
      return text.length <= 160 ? text : '${String.fromCharCodes(text.runes.take(160)).trimRight()}…';
    }

    final random = Random(4);
    String words(int count) => [
      for (var i = 0; i < count; i++)
        ['tea &amp; milk', '<b>bold</b>', 'hindi \u0939\u093f', '\u{1F600}', 'a&nbsp;b', '&#8377;50', ' '][random
            .nextInt(7)],
    ].join(' ');
    for (var i = 0; i < 60; i++) {
      final head = i.isEven ? '<html><head><style>${'p { } ' * (i * 20)}</style></head><body>' : '';
      final style = i % 3 == 0 ? '<style>p { } </p> ${'x ' * 2000}</style>' : '';
      final content =
          '$head$style${[for (var p = 0; p < i * 2; p++) '<p style=" margin:0px;">${words(random.nextInt(30))}</p>'].join('\n')}';
      expect(previewText(content), reference(content));
    }
    expect(previewText(null), '');
  });

  group('NotesController', () {
    test('newest first, searches words and keeps the computer\'s fields', () async {
      final db = await signedInPhone();
      final notes = NotesController(db);
      List<Object?> titles(Iterable<String> ids) => [for (final id in ids) db.notes.get(id)!['title']];
      final a = await db.notes.save({
        'title': 'Trip',
        'content': '<p>pack <b>boots</b></p>',
        'is_sticky': true,
        'geometry': {'x': 1, 'y': 2, 'w': 300, 'h': 200},
        'future_field': 7,
      });
      await Future<void>.delayed(const Duration(milliseconds: 2));
      await notes.save(NotesController.draft(), title: 'Work', content: '<p>call</p>');
      expect(titles(notes.ids()), ['Work', 'Trip']);
      expect(titles(notes.scan(' BOOTS ').nonNulls), ['Trip']);
      expect(titles(notes.scan('work').nonNulls), ['Work']);
      expect(notes.scan('span').nonNulls, isEmpty);
      await db.notes.save({...db.notes.get(a['id'])!, 'title': 'Long trip'});
      await notes.save(a, content: '<p>pack hats</p>');
      final now = db.notes.get('${a['id']}')!;
      expect(now['title'], 'Long trip');
      expect(now['content'], '<p>pack hats</p>');
      expect(now['is_sticky'], isTrue);
      expect(now['geometry'], {'x': 1, 'y': 2, 'w': 300, 'h': 200});
      expect(now['future_field'], 7);
      expect(notes.scan('hats').nonNulls, hasLength(1));
      expect(notes.scan('boots').nonNulls, isEmpty);

      await notes.delete('${a['id']}');
      expect(db.notes.get('${a['id']}'), isNull);
      expect(db.trash.all(), hasLength(1));
      await notes.restore('${a['id']}');
      expect(db.notes.get('${a['id']}')!['content'], '<p>pack hats</p>');
      expect(db.trash.all(), isEmpty);
    });
  });
}
