part of 'reader.dart';

/// A reading view. Only text and local raster pictures are exposed to the UI.
class Slide {
  String title = '';
  final lines = <String>[];
  final images = <Uint8List>[];
}

class _Deck {
  final Contents out;
  int _characters = 0, _lines = 0;
  _Deck(this.out);

  Slide next() {
    if (out.slides.length >= 2048) throw const ReadIssue(oversized);
    final slide = Slide();
    out.slides.add(slide);
    return slide;
  }

  void add(Slide slide, String text, {bool heading = false}) {
    _characters += text.length;
    if (_characters > 3000000) throw const ReadIssue(oversized);
    for (final value in LineSplitter.split(text)) {
      final line = value.trim();
      if (line.isEmpty) continue;
      if (++_lines > 70000 || line.length > 64000) {
        throw const ReadIssue(oversized);
      }
      if (heading && slide.title.isEmpty) {
        slide.title = line;
      } else {
        slide.lines.add(line);
      }
    }
  }
}

// Resolve only parts already present in this archive. A presentation can also
// contain relationships pointing to external URLs, notes or embedded objects.
Map<String, String> _links(_Package z, String part, String kind) {
  final i = part.lastIndexOf('/') + 1;
  final path = '${part.substring(0, i)}_rels/${part.substring(i)}.rels';
  final result = <String, String>{};
  if (!z.files.containsKey(path)) return result;
  final base = Uri(path: '/$part');
  for (final link in z.xml(path).all('Relationship')) {
    final id = link.attr('Id');
    final type = link.attr('Type');
    final raw = link.attr('Target');
    if (id == null ||
        raw == null ||
        raw.isEmpty ||
        link.attr('TargetMode')?.toLowerCase() == 'external' ||
        (type != null && !type.endsWith('/$kind'))) {
      continue;
    }
    final target = Uri.tryParse(raw);
    if (target == null || target.hasScheme || target.hasAuthority) continue;
    final resolved = base.resolveUri(target);
    final key = resolved.path.substring(1).toLowerCase();
    if (z.files.containsKey(key)) {
      result[id] = key;
    } else {
      try {
        final decoded = Uri.decodeComponent(key).toLowerCase();
        if (z.files.containsKey(decoded)) result[id] = decoded;
      } on FormatException {
        continue;
      }
    }
  }
  return result;
}

void _pptx(_Package z, Contents out) {
  const main = 'ppt/presentation.xml';
  final root = z.xml(main).rootElement;
  if (root.name.local != 'presentation') throw const ReadIssue(damaged);
  final order = root.child('sldIdLst');
  if (order == null) return;
  final targets = _links(z, main, 'slide');
  final pictures = _Pictures(z);
  final deck = _Deck(out);
  final seen = <String>{};
  for (final id in order.childElements.where((e) => e.name.local == 'sldId')) {
    // The unprefixed id is numeric. r:id identifies the slide part.
    final key = id.attributes
        .where((a) => a.name.local == 'id' && a.name.prefix != null)
        .firstOrNull
        ?.value;
    final part = targets[key];
    if (part == null || !seen.add(part)) throw const ReadIssue(damaged);
    final slide = deck.next();
    final doc = z.xml(part).rootElement;
    if (doc.name.local != 'sld') throw const ReadIssue(damaged);
    late final media = _links(z, part, 'image');
    final paths = <String>{};

    void visit(XmlElement node, int depth, [bool title = false]) {
      if (depth > 64) throw const ReadIssue(oversized);
      switch (node.name.local) {
        case 'sp':
          final ph = node.child('nvSpPr')?.child('nvPr')?.child('ph');
          title = const ['title', 'ctrTitle'].contains(ph?.attr('type'));
        case 'p':
          deck.add(slide, _slideText(node), heading: title);
          return;
        case 'tr':
          final cells = node.childElements.where((e) => e.name.local == 'tc');
          final values = cells.map(
            (cell) => cell.all('p').map(_slideText).join(' ').trim(),
          );
          final row = values.toList();
          if (row.any((v) => v.isNotEmpty)) {
            deck.add(slide, row.join('  |  '));
          }
          return;
        case 'pic':
          final blip = node.child('blipFill')?.child('blip');
          final path = media[blip?.attr('embed')];
          if (path != null && paths.add(path)) pictures.add(slide, path);
          return;
        case 'AlternateContent':
          final branch = node.child('Choice') ?? node.child('Fallback');
          if (branch != null) visit(branch, depth + 1, title);
          return;
        case 'extLst':
        case 'timing':
        case 'transition':
          return;
      }
      for (final child in node.childElements) {
        visit(child, depth + 1, title);
      }
    }

    visit(doc.child('cSld') ?? doc, 0);
  }
}

String _slideText(XmlElement p) {
  final line = StringBuffer();
  for (final child in p.childElements) {
    switch (child.name.local) {
      case 'r':
      case 'fld':
        line.write(child.child('t')?.innerText ?? '');
      case 't':
        line.write(child.innerText);
      case 'br':
        line.writeln();
      case 'tab':
        line.write('    ');
    }
  }
  return line.toString();
}

class _Pictures {
  final _Package z;
  final _cache = <String, Uint8List?>{};
  int _remaining = 12 * 1024 * 1024;
  int _count = 0;
  _Pictures(this.z);

  void add(Slide slide, String path) {
    if (_count >= 512 || slide.images.length >= 16) return;
    final bytes = _cache.putIfAbsent(path, () => _read(path));
    if (bytes == null) return;
    slide.images.add(bytes);
    _count++;
  }

  Uint8List? _read(String path) {
    final length = z.files[path]?.header?.uncompressedSize;
    if (length == null ||
        length < 24 ||
        length > min(4 * 1024 * 1024, _remaining)) {
      return null;
    }
    _remaining -= length;
    try {
      final bytes = z.unpack(path, length);
      if (_smallBitmap(bytes)) return bytes;
    } on Exception {
      // A damaged optional picture should not prevent reading the slide text.
    }
    return null;
  }

  // Bound decoded dimensions as well as the compressed file size.
  bool _smallBitmap(Uint8List bytes) {
    bool allowed(int w, int h) =>
        w > 0 && h > 0 && w <= 8192 && h <= 8192 && w * h <= 6000000;
    final b = ByteData.sublistView(bytes);
    if (b.getUint32(0) == 0x89504e47 &&
        b.getUint32(4) == 0x0d0a1a0a &&
        b.getUint32(12) == 0x49484452) {
      return allowed(b.getUint32(16), b.getUint32(20));
    }
    if (b.getUint16(0) != 0xffd8) return false;
    int i = 2;
    while (i + 9 <= bytes.length && bytes[i] == 0xff) {
      final marker = bytes[i + 1];
      if (marker == 0xff) {
        i++;
        continue;
      }
      final size = b.getUint16(i + 2);
      if (size < 2 || i + 2 + size > bytes.length) break;
      if (marker >= 0xc0 && marker <= 0xc2 && size >= 8) {
        return allowed(b.getUint16(i + 7), b.getUint16(i + 5));
      }
      i += 2 + size;
    }
    return false;
  }
}

// PowerPoint 97–2003. Follow the current edit and its persist directory,
// because physical file order can include deleted slides and stale revisions.
// https://learn.microsoft.com/openspecs/office_file_formats/ms-ppt/1fc22d56-28f9-4818-bd45-67c2bf721ccf
class _PptRecord {
  final int type, instance;
  final Uint8List body;
  _PptRecord(Uint8List data, int offset)
    : type = data.u16(offset + 2),
      instance = data.u16(offset) >> 4,
      body = data.view(offset + 8, offset + 8 + data.u32(offset + 4));
}

class _PptRecords {
  int _left = 500000;
  Iterable<_PptRecord> children(_PptRecord container) sync* {
    final data = container.body;
    int i = 0;
    while (i + 8 <= data.length) {
      if (--_left < 0) throw const ReadIssue(oversized);
      final record = _PptRecord(data, i);
      i += record.body.length + 8;
      yield record;
    }
  }

  Iterable<_PptRecord> shapeText(_PptRecord container, int depth) sync* {
    if (depth > 48) throw const ReadIssue(oversized);
    for (final r in children(container)) {
      switch (r.type) {
        case 1036: // PPDrawing
        case 0xf002: // Drawing
        case 0xf003: // Shape group
        case 0xf004: // Shape
        case 0xf00d: // Client textbox
          yield* shapeText(r, depth + 1);
        case 3999:
        case 4000:
        case 4008:
          yield r;
      }
    }
  }
}

void _ppt(_Compound file, Contents out) {
  final current = file.read('Current User');
  if (current.u16(2) != 0x0ff6) throw const ReadIssue(damaged);
  if (current.u32(12) == 0xf3d1c4df) throw const ReadIssue(protected);
  final data = file.read('PowerPoint Document');
  final offsets = <int, int>{};
  int edit = current.u32(16);
  int? main;
  int remaining = 150000;
  int revisions = 0;
  while (edit != 0) {
    if (++revisions > 4096) throw const ReadIssue(oversized);
    final record = _PptRecord(data, edit);
    if (record.type != 4085) throw const ReadIssue(damaged);
    final user = record.body;
    main ??= user.u32(16);
    final directory = _PptRecord(data, user.u32(12));
    if (directory.type != 6002 && directory.type != 6001) {
      throw const ReadIssue(damaged);
    }
    final b = directory.body;
    int pos = 0;
    while (pos < b.length) {
      final entry = b.u32(pos);
      pos += 4;
      final start = entry & 0xfffff;
      final count = entry >> 20;
      if (count == 0 || pos + count * 4 > b.length) {
        throw const ReadIssue(damaged);
      }
      remaining -= count;
      if (remaining < 0) throw const ReadIssue(oversized);
      for (int i = 0; i < count; i++, pos += 4) {
        offsets[start + i] ??= b.u32(pos);
      }
    }
    final prev = user.u32(8);
    if (prev >= edit) throw const ReadIssue(damaged);
    edit = prev;
  }

  _PptRecord object(int? id, int expected) {
    final pos = offsets[id];
    if (pos == null) throw const ReadIssue(damaged);
    final record = _PptRecord(data, pos);
    if (record.type != expected) throw const ReadIssue(damaged);
    return record;
  }

  final records = _PptRecords();
  final document = object(main, 1000);
  final list = records
      .children(document)
      .where((r) => r.type == 4080 && r.instance == 0)
      .firstOrNull;
  if (list == null) return;
  final deck = _Deck(out);
  final seen = <int>{};
  Slide? slide;
  _PptRecord? shape;
  bool title = false;
  void accept(_PptRecord r) {
    if (r.type == 3999) {
      final kind = r.body.u32(0);
      title = kind == 0 || kind == 6;
    } else if (r.type == 4000 || r.type == 4008) {
      if (r.body.length > 6000000) throw const ReadIssue(oversized);
      final text = r.type == 4000
          ? r.body.wide(0, r.body.length ~/ 2)
          : latin1.decode(r.body);
      deck.add(
        slide!,
        text.replaceAll('\u000b', '\n').replaceAll('\u0000', ''),
        heading: title,
      );
      title = false;
    }
  }

  void finish() {
    if (shape == null) return;
    title = false;
    for (final r in records.shapeText(shape, 0)) {
      accept(r);
    }
  }

  for (final r in records.children(list)) {
    if (r.type == 1011) {
      finish();
      final id = r.body.u32(0);
      shape = object(id, 1006);
      if (!seen.add(offsets[id]!)) throw const ReadIssue(damaged);
      slide = deck.next();
      title = false;
    } else if (slide != null) {
      accept(r);
    }
  }
  finish();
}
