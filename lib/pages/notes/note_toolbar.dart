import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';

import '../../core/theme.dart';
import '../../widgets/widgets.dart';

class NoteToolbar extends StatelessWidget {
  const NoteToolbar(this.controller, {super.key});
  final QuillController controller;

  static const _height = 52.0, _min = 44.0, _wide = 48.0, _inset = 4.0;
  static const space = _height + 12;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return TextFieldTapRegion(
      child: Padding(
        padding: EdgeInsets.fromLTRB(8, 0, 8, bottom + 10),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 8 * _wide + 2 * _inset + 30),
            child: GlassSurface(
              level: Glass.raised,
              blur: true,
              shadow: true,
              radius: const BorderRadius.all(Radius.circular(_height / 2 + _inset)),
              child: SizedBox(
                height: _height + 2 * _inset,
                child: ListenableBuilder(
                  listenable: controller,
                  builder: (context, _) => LayoutBuilder(
                    builder: (context, size) {
                      final groups = _groups(context);
                      final count = groups.fold(0, (n, g) => n + g.length);
                      final room = size.maxWidth - 2 * _inset;
                      if (room / count < _min) {
                        return ListView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.all(_inset),
                          children: [
                            for (final group in groups)
                              for (final button in group) SizedBox(width: _wide, child: button),
                          ],
                        );
                      }
                      final split = room >= count * _wide + (groups.length - 1) * 15;
                      return Padding(
                        padding: const EdgeInsets.all(_inset),
                        child: Row(
                          children: [
                            for (final (i, group) in groups.indexed) ...[
                              if (i > 0 && split) const _Rule(),
                              for (final button in group) Expanded(child: button),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<List<Widget>> _groups(BuildContext context) {
    final c = context.colors, style = controller.getSelectionStyle().attributes;
    Widget button(IconData icon, String tooltip, bool on, VoidCallback onPressed) => IconButton(
      tooltip: tooltip,
      isSelected: on,
      icon: Icon(icon, size: 22),
      style: IconButton.styleFrom(
        minimumSize: const Size(_min, _height),
        foregroundColor: on ? c.accentText : c.text2,
        backgroundColor: on ? c.accentSoft : null,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(_height / 2))),
      ),
      onPressed: onPressed,
    );
    Widget toggle(IconData icon, String tooltip, Attribute<dynamic> attribute) {
      final value = style[attribute.key]?.value;
      final on = attribute.key == Attribute.header.key ? value != null : value == attribute.value;
      return button(
        icon,
        tooltip,
        on,
        () => controller.formatSelection(on ? Attribute.clone(attribute, null) : attribute),
      );
    }

    return [
      [
        toggle(Icons.format_bold, 'Bold', Attribute.bold),
        toggle(Icons.format_italic, 'Italic', Attribute.italic),
        toggle(Icons.format_underlined, 'Underline', Attribute.underline),
        toggle(Icons.format_strikethrough, 'Strikethrough', Attribute.strikeThrough),
      ],
      [
        toggle(Icons.title, 'Heading', Attribute.h2),
        toggle(Icons.format_list_bulleted, 'Bulleted list', Attribute.ul),
        toggle(Icons.format_list_numbered, 'Numbered list', Attribute.ol),
      ],
      [button(Icons.link, 'Link', style[Attribute.link.key]?.value != null, () => _editLink(context))],
    ];
  }

  Future<void> _editLink(BuildContext context) async {
    final selection = controller.selection;
    var start = selection.start, length = selection.end - selection.start;
    String? address;
    for (final at in [start, if (length == 0) start - 1]) {
      final leaf = at < 0 ? null : controller.queryNode(at);
      final link = leaf?.style.attributes[Attribute.link.key]?.value;
      if (leaf == null || link == null) continue;
      address = '$link';
      if (length == 0) (start, length) = (leaf.documentOffset, leaf.length);
      break;
    }
    final text = length == 0 ? '' : controller.document.getPlainText(start, length);
    final result = await showFormSheet<({String text, String address})>(
      context,
      title: address == null ? 'Add link' : 'Edit link',
      builder: (_) => [_LinkForm(text: text, address: address)],
    );
    if (result == null) return;
    if (result.address.isEmpty) {
      controller.formatText(start, length, Attribute.clone(Attribute.link, null));
      return;
    }
    if (result.text != text) {
      controller.replaceText(start, length, result.text, TextSelection.collapsed(offset: start + result.text.length));
    }
    controller.formatText(start, result.text.length, LinkAttribute(result.address));
  }
}

class _Rule extends StatelessWidget {
  const _Rule();

  @override
  Widget build(BuildContext context) => Container(
    width: 1,
    height: 24,
    margin: const EdgeInsets.symmetric(horizontal: 7),
    color: context.colors.strokeStrong,
  );
}

const _schemes = {'http', 'https', 'mailto', 'tel'};

String? linkFrom(String input) {
  final text = input.trim();
  if (text.isEmpty || text.contains(RegExp(r'\s'))) return null;
  final scheme = RegExp(r'^([a-z][a-z0-9+.-]*):(?!\d)', caseSensitive: false).firstMatch(text)?[1];
  if (scheme == null && text.contains('@') && !text.contains('/')) return 'mailto:$text';
  final link = scheme == null ? 'https://$text' : text;
  final uri = Uri.tryParse(link);
  if (uri == null || !_schemes.contains(uri.scheme)) return null;
  return uri.scheme.startsWith('http') && uri.host.isEmpty ? null : link;
}

class _LinkForm extends StatefulWidget {
  const _LinkForm({required this.text, required this.address});
  final String text;
  final String? address;

  @override
  State<_LinkForm> createState() => _LinkFormState();
}

class _LinkFormState extends State<_LinkForm> {
  late final _text = TextEditingController(text: widget.text);
  late final _address = TextEditingController(text: widget.address);
  String? _problem;

  @override
  void dispose() {
    _text.dispose();
    _address.dispose();
    super.dispose();
  }

  void _save() {
    final link = linkFrom(_address.text);
    if (link == null) {
      setState(() => _problem = 'Enter a web or email address.');
      return;
    }
    final text = _text.text.trim().isEmpty ? _address.text.trim() : _text.text;
    Navigator.pop(context, (text: text, address: link));
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (!widget.text.contains('\n'))
        Field(
          'Text',
          child: TextField(controller: _text, textInputAction: TextInputAction.next),
        ),
      Field(
        'Address',
        child: TextField(
          controller: _address,
          autofocus: true,
          keyboardType: TextInputType.url,
          autocorrect: false,
          decoration: InputDecoration(hintText: 'https://', errorText: _problem, errorMaxLines: 3),
          onSubmitted: (_) => _save(),
        ),
      ),
      FilledButton(onPressed: _save, child: Text(widget.address == null ? 'Add link' : 'Save')),
      if (widget.address != null) ...[
        const SizedBox(height: 8),
        TextButton(
          onPressed: () => Navigator.pop(context, (text: widget.text, address: '')),
          child: const Text('Remove link'),
        ),
      ],
    ],
  );
}
