/// Fills in a club's own Word file (.docx). A spot like {{club name}} is
/// replaced by the real thing; a table row with spots from a list, like
/// {{swimmer}}, is repeated for everything in that list.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

/// The spots a report can fill in: name -> what it is.
class TemplateSpots {
  const TemplateSpots({
    required this.anywhere,
    this.pageOnly = const {},
    required this.lists,
  });

  final Map<String, String> anywhere;

  /// Different on each page, so they can't be in the header or footer.
  final Map<String, String> pageOnly;

  /// Lists by title. Their spots go inside a table row.
  final Map<String, Map<String, String>> lists;
}

/// What goes in a list's rows, given the spots the row uses.
typedef TemplateRows = List<Map<String, String>> Function(Set<String> used);

/// One copy of the template's page.
class TemplatePage {
  const TemplatePage(this.values, this.lists);
  final Map<String, String> values;

  /// By the same titles as [TemplateSpots.lists].
  final Map<String, TemplateRows> lists;
}

/// A problem with a template, with a message for the coach.
class TemplateException implements Exception {
  const TemplateException(this.message);
  final String message;
  @override
  String toString() => message;
}

final _spot = RegExp(r'\{\{([^{}]*)\}\}');

/// "Club  Name" and "club name" are the same spot.
String _spotName(String typed) =>
    typed.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

const _notWord = TemplateException(
  'That file couldn\'t be read as a Word file. Please pick one that ends in '
  '.docx.',
);

/// Far more than a real template needs, so a broken file can't fill up the
/// phone's memory.
const _maxXmlSize = 20 * 1024 * 1024;

class WordTemplate {
  /// Opens a Word file; throws a [TemplateException] when it isn't one.
  WordTemplate(Uint8List docx) {
    try {
      _files = ZipDecoder().decodeBytes(docx);
      for (final f in _files) {
        if (!_filled.hasMatch(f.name)) continue;
        if (f.size > _maxXmlSize) throw _notWord;
        _parts[f.name] = XmlDocument.parse(utf8.decode(f.readBytes()!));
      }
      _body = _parts['word/document.xml']!.rootElement.childElements.firstWhere(
        (e) => _is(e, 'body'),
      );
    } catch (_) {
      throw _notWord;
    }
  }

  static final _filled = RegExp(r'^word/(document|header\d*|footer\d*)\.xml$');

  late final Archive _files;
  final _parts = <String, XmlDocument>{};
  late final XmlElement _body;

  /// Throws a [TemplateException] that says what to fix, when something is
  /// spelled wrong or in the wrong place.
  void check(TemplateSpots spots) {
    final listed = {for (final l in spots.lists.values) ...l.keys};
    final known = {...spots.anywhere.keys, ...spots.pageOnly.keys, ...listed};
    var found = false;
    for (final MapEntry(key: file, value: part) in _parts.entries) {
      for (final p in _all(part, 'p')) {
        final text = [for (final t in _texts(p)) t.innerText].join();
        for (final m in _spot.allMatches(text)) {
          final name = _spotName(m[1]!);
          if (!known.contains(name)) {
            throw TemplateException(
              'SwimHQ doesn\'t know ${m[0]}. Please check its spelling '
              'against the list on this page.',
            );
          }
          if (listed.contains(name) && _above(p, 'tr') == null) {
            throw TemplateException(
              '${m[0]} has to be inside a table row, because SwimHQ repeats '
              'that row.',
            );
          }
          if (file != 'word/document.xml' &&
              !spots.anywhere.containsKey(name)) {
            throw TemplateException(
              '${m[0]} can\'t be in the header or footer. Please move it to '
              'the page itself.',
            );
          }
          found = true;
        }
        final rest = text.replaceAll(_spot, '');
        if (rest.contains('{{') || rest.contains('}}')) {
          throw TemplateException(
            'Something is missing in "${text.trim()}". Each spot needs two '
            '{{ in front and two }} after it.',
          );
        }
      }
    }
    if (!found) {
      throw const TemplateException(
        'There is nothing to fill in yet. Type spots like {{club name}} '
        'where SwimHQ should write, then upload it again.',
      );
    }
  }

  /// The finished Word file: the template's page once for each of [pages].
  Uint8List fill(
    TemplateSpots spots,
    Map<String, String> anywhere,
    List<TemplatePage> pages,
  ) {
    for (final part in _parts.values) {
      for (final p in _all(part, 'p')) {
        _fillParagraph(p, anywhere);
      }
    }
    // The last thing in the body can be the paper size; it stays last.
    final page = [
      for (final n in _body.children)
        if (n is! XmlElement || !_is(n, 'sectPr')) n,
    ];
    for (final n in page) {
      n.remove();
    }
    final made = <XmlNode>[];
    for (final (i, values) in pages.indexed) {
      final copy = XmlElement.tag(
        'copy',
        children: [for (final n in page) n.copy()],
      );
      if (i > 0) {
        _forgetIds(copy);
        _startOnNewPage(copy);
      }
      _fillLists(copy, spots, values.lists);
      for (final p in _all(copy, 'p')) {
        _fillParagraph(p, values.values);
      }
      final nodes = copy.children.toList();
      copy.children.clear();
      made.addAll(nodes);
    }
    _body.children.insertAll(0, made);

    final out = Archive();
    for (final f in _files) {
      if (!f.isFile) continue;
      final part = _parts[f.name];
      out.add(
        ArchiveFile.bytes(
          f.name,
          part == null ? f.readBytes()! : utf8.encode(part.toXmlString()),
        ),
      );
    }
    return ZipEncoder().encodeBytes(out);
  }

  void _fillLists(
    XmlElement page,
    TemplateSpots spots,
    Map<String, TemplateRows> lists,
  ) {
    // Innermost tables first.
    for (final row in _all(page, 'tr').reversed) {
      final used = <String>{
        for (final p in _all(row, 'p'))
          if (_above(p, 'tr') == row)
            for (final m in _spot.allMatches(
              [for (final t in _texts(p)) t.innerText].join(),
            ))
              _spotName(m[1]!),
      };
      // Two lists in one row go side by side, like boys next to girls.
      final columns = <String>{};
      final sides = <List<Map<String, String>>>[];
      for (final MapEntry(key: title, value: names) in spots.lists.entries) {
        final mine = used.intersection(names.keys.toSet());
        if (mine.isEmpty) continue;
        columns.addAll(mine);
        sides.add(lists[title]?.call(mine) ?? const []);
      }
      if (sides.isEmpty) continue;
      final count = sides.fold(0, (n, s) => s.length > n ? s.length : n);
      final parent = row.parentElement!;
      final rows = <XmlElement>[];
      for (var i = 0; i < count; i++) {
        final copy = row.copy();
        if (i > 0) _forgetIds(copy);
        final values = {
          for (final c in columns) c: '',
          for (final s in sides)
            if (i < s.length) ...s[i],
        };
        for (final p in _all(copy, 'p')) {
          _fillParagraph(p, values);
        }
        rows.add(copy);
      }
      final at = parent.children.indexOf(row);
      parent.children.removeAt(at);
      parent.children.insertAll(at, rows);
      // A table must have a row, so an empty one goes.
      if (_is(parent, 'tbl') &&
          !parent.childElements.any((e) => _is(e, 'tr'))) {
        parent.replace(XmlElement.tag('w:p'));
      }
    }
  }

  /// Word often cuts "{{club name}}" into pieces, so a spot can start in
  /// one piece of text and end in another.
  static void _fillParagraph(XmlElement p, Map<String, String> values) {
    final pieces = _texts(p);
    final texts = [for (final t in pieces) t.innerText];
    final matches = _spot.allMatches(texts.join()).toList();
    for (final m in matches.reversed) {
      final value = values[_spotName(m[1]!)];
      if (value == null) continue;
      var from = 0;
      var written = false;
      for (var i = 0; i < texts.length; i++) {
        final text = texts[i];
        final to = from + text.length;
        if (to > m.start && from < m.end) {
          final before = text.substring(
            0,
            (m.start - from).clamp(0, to - from),
          );
          final after = text.substring((m.end - from).clamp(0, to - from));
          final cut = written ? '$before$after' : '$before$value$after';
          written = true;
          pieces[i]
            ..innerText = cut.replaceAll(_unprintable, '')
            ..setAttribute('xml:space', 'preserve');
        }
        from = to;
      }
      // The spots before this one keep their places.
      for (var i = 0; i < texts.length; i++) {
        texts[i] = pieces[i].innerText;
      }
    }
  }

  static final _unprintable = RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]');

  /// Ids and bookmarks must not appear twice in a file.
  static void _forgetIds(XmlElement copy) {
    for (final e in copy.descendantElements.toList()) {
      if (_is(e, 'bookmarkStart') || _is(e, 'bookmarkEnd')) {
        e.remove();
      } else {
        e.attributes.removeWhere(
          (a) => const {'w14:paraId', 'w14:textId'}.contains(a.name.qualified),
        );
      }
    }
  }

  static void _startOnNewPage(XmlElement copy) {
    XmlElement w(
      String name, [
      List<XmlNode> children = const [],
      List<XmlAttribute> attributes = const [],
    ]) => XmlElement.tag('w:$name', children: children, attributes: attributes);
    final pageBreak = w('r', [
      w('br', const [], [XmlAttribute(XmlName('w:type'), 'page')]),
    ]);
    final first = copy.childElements.firstOrNull;
    if (first != null && _is(first, 'p')) {
      final look = first.childElements.firstOrNull;
      first.children.insert(
        look != null && _is(look, 'pPr') ? first.children.indexOf(look) + 1 : 0,
        pageBreak,
      );
    } else {
      copy.children.insert(0, w('p', [pageBreak]));
    }
  }

  static bool _is(XmlElement e, String name) => e.name.qualified == 'w:$name';

  static List<XmlElement> _all(XmlNode inside, String name) => [
    for (final e in inside.descendantElements)
      if (_is(e, name)) e,
  ];

  static XmlElement? _above(XmlNode node, String name) =>
      node.ancestorElements.where((e) => _is(e, name)).firstOrNull;

  /// The pieces of text of this paragraph, not of a text box inside it.
  static List<XmlElement> _texts(XmlElement p) => [
    for (final t in _all(p, 't'))
      if (_above(t, 'p') == p) t,
  ];
}
