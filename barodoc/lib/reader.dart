import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:archive/archive.dart'
    show ZipDirectory, InputStream, ZipFile, getCrc32;
import 'package:xml/xml.dart';

part 'legacy.dart';
part 'slides.dart';

const notice = '본 제품은 한컴의 HWP 문서 파일(.hwp) 공개 문서를 참고하여 개발하였습니다.';
const oversized = '문서가 너무 복잡하거나 커서 미리 볼 수 없어요.';
const protected = '암호가 걸렸거나 보호된 문서예요. 원본 앱에서 열어 주세요.';
const damaged = '파일의 형식이나 내용을 확인할 수 없어요.';
const noText = '표시할 본문이 없어요. 그림으로만 된 문서는 원본 앱에서 확인해 주세요.';

class ReadIssue implements Exception {
  final String message;
  const ReadIssue(this.message);
  @override
  String toString() => message;
}

class Paragraph {
  final String text;
  final bool heading;
  Paragraph(this.text, [this.heading = false]);
}

class Sheet {
  final String title;
  final cells = <int, Map<int, String>>{};
  int columns = 0;
  int count = 0;
  Sheet(this.title);
  void put(int row, int col, String text) {
    if (text.isEmpty || row < 1 || col < 0) return;
    if (++count > 120000 || col >= 16384 || row > 1048576) {
      throw const ReadIssue(oversized);
    }
    columns = max(columns, col + 1);
    (cells[row] ??= {})[col] = text;
  }
}

class Contents {
  final paragraphs = <Paragraph>[];
  final sheets = <Sheet>[];
  final slides = <Slide>[];
  int _length = 0;
  void append(String s, [bool heading = false]) {
    s = s.trim();
    if (s.isEmpty) return;
    _length += s.length;
    if (_length > 3000000 || paragraphs.length >= 70000) {
      throw const ReadIssue(oversized);
    }
    for (int i = 0; i < s.length; i += 5000) {
      paragraphs.add(
        Paragraph(s.substring(i, min(s.length, i + 5000)), heading),
      );
    }
  }
}

Contents readDocument(String path) {
  final file = File(path);
  if (file.lengthSync() > 40 * 1024 * 1024) {
    throw const ReadIssue('PDF 외 문서는 40MB까지 미리 볼 수 있어요.');
  }
  return parseDocument(
    file.readAsBytesSync(),
    path.split('.').last.toLowerCase(),
  );
}

Contents parseDocument(Uint8List data, String ext) {
  try {
    final result = Contents();
    if (['doc', 'xls', 'hwp', 'ppt'].contains(ext)) {
      final compound = _Compound(data);
      switch (ext) {
        case 'hwp':
          _hwp(compound, result);
        case 'doc':
          _doc(compound, result);
        case 'xls':
          _xls(compound, result);
        case 'ppt':
          _ppt(compound, result);
      }
    } else {
      if (data.length > 8 && data[0] == 0xd0 && data[1] == 0xcf) {
        throw const ReadIssue(protected);
      }
      final z = _Package(data);
      switch (ext) {
        case 'docx':
          _paragraphs(z.xml('word/document.xml'), result, false);
        case 'hwpx':
          final sections =
              z.files.keys
                  .where(
                    (e) => RegExp(r'^contents/section\d+\.xml$').hasMatch(e),
                  )
                  .toList()
                ..sort(_byNumber);
          if (sections.isEmpty) throw const ReadIssue(damaged);
          for (final path in sections) {
            _paragraphs(z.xml(path), result, true);
          }
        case 'xlsx':
          _workbook(z, result);
        case 'pptx':
          _pptx(z, result);
        default:
          throw const ReadIssue(damaged);
      }
    }
    if (result.paragraphs.isEmpty &&
        result.sheets.isEmpty &&
        result.slides.isEmpty) {
      throw const ReadIssue(noText);
    }
    return result;
  } on ReadIssue {
    rethrow;
  } catch (_) {
    throw const ReadIssue(damaged);
  }
}

class _Limit implements Sink<List<int>> {
  final int maxSize;
  final bytes = BytesBuilder(copy: false);
  _Limit(this.maxSize);
  @override
  void add(List<int> chunk) {
    if (bytes.length + chunk.length > maxSize) throw const ReadIssue(oversized);
    bytes.add(chunk);
  }

  @override
  void close() {}
}

Uint8List _inflate(Uint8List input, int limit) {
  final budget = _Limit(limit);
  final decoder = ZLibDecoder(raw: true).startChunkedConversion(budget);
  for (int i = 0; i < input.length; i += 4096) {
    decoder.add(Uint8List.sublistView(input, i, min(input.length, i + 4096)));
  }
  decoder.close();
  return budget.bytes.takeBytes();
}

class _Package {
  final files = <String, ZipFile>{};
  int budget = 24 * 1024 * 1024;
  _Package(Uint8List data) {
    final dir = ZipDirectory.read(InputStream(data));
    if (dir.fileHeaders.length > 10000) throw const ReadIssue(oversized);
    for (final header in dir.fileHeaders) {
      if (header.generalPurposeBitFlag & 1 != 0) {
        throw const ReadIssue(protected);
      }
      files[header.filename.toLowerCase()] = header.file!;
    }
  }
  Uint8List unpack(String path, int limit) {
    final f = files[path.toLowerCase()];
    if (f == null) throw const ReadIssue(damaged);
    final length = f.header!.uncompressedSize!;
    if (length > limit) {
      throw const ReadIssue(oversized);
    }
    final packed = f.rawContent!.toUint8List();
    final bytes = switch (f.compressionMethod) {
      0 => packed,
      8 => _inflate(packed, length),
      _ => throw const ReadIssue(damaged),
    };
    if (bytes.length != length || getCrc32(bytes) != f.header!.crc32) {
      throw const ReadIssue(damaged);
    }
    return bytes;
  }

  XmlDocument xml(String path) {
    final bytes = unpack(path, min(12 * 1024 * 1024, budget));
    budget -= bytes.length;
    final source = utf8.decode(bytes);
    if (source.contains('<!DOCTYPE') || source.contains('<!ENTITY')) {
      throw const ReadIssue(damaged);
    }
    if ('<'.allMatches(source).length > 460000) {
      throw const ReadIssue(oversized);
    }
    return XmlDocument.parse(source);
  }
}

int _byNumber(String a, String b) {
  int n(String s) =>
      int.tryParse(RegExp(r'\d+').firstMatch(s)?.group(0) ?? '') ?? 0;
  return n(a).compareTo(n(b));
}

extension _Local on XmlNode {
  Iterable<XmlElement> all(String tag) =>
      descendants.whereType<XmlElement>().where((e) => e.name.local == tag);
  String? attr(String key) =>
      attributes.where((e) => e.name.local == key).firstOrNull?.value;
  XmlElement? child(String tag) =>
      childElements.where((e) => e.name.local == tag).firstOrNull;
}

void _paragraphs(XmlDocument doc, Contents out, bool hwp) {
  // Visit each run exactly once, including paragraphs nested inside table cells.
  final line = StringBuffer();
  bool heading = false;
  void flush() {
    out.append(line.toString(), heading);
    line.clear();
  }

  void walk(XmlElement node, int level, bool inText) {
    if (level > 90) throw const ReadIssue(oversized);
    final tag = node.name.local;
    if (tag == 'del' || tag == 'instrText' || tag == 'moveFrom') return;
    final prev = heading;
    if (tag == 'p') {
      flush();
      final style =
          node.child('pPr')?.child('pStyle')?.attr('val')?.toLowerCase() ?? '';
      heading =
          style.startsWith('heading') ||
          style == 'title' ||
          style.startsWith('제목');
    } else if (tag == 'tab') {
      line.write('    ');
    } else if (['br', 'cr', 'lineBreak'].contains(tag)) {
      line.writeln();
    } else if (tag == 'fwSpace' || tag == 'nbSpace') {
      line.write(' ');
    }
    for (final c in node.children) {
      if (c is XmlElement) {
        walk(c, level + 1, tag == 't' || (hwp && inText));
      } else if ((c is XmlText || c is XmlCDATA) && (tag == 't' || inText)) {
        line.write(c.value);
      }
    }
    if (tag == 'p') {
      flush();
      heading = prev;
    }
  }

  walk(doc.rootElement, 0, false);
  flush();
}

String columnName(int i) {
  String s = '';
  for (int n = i + 1; n > 0; n = (n - 1) ~/ 26) {
    s = String.fromCharCode(65 + (n - 1) % 26) + s;
  }
  return s;
}

int _column(String ref) {
  int n = 0;
  for (final code in ref.toUpperCase().codeUnits) {
    if (code < 65 || code > 90) break;
    n = n * 26 + code - 64;
    if (n > 16384) throw const ReadIssue(oversized);
  }
  return n - 1;
}

String _number(String raw, int style, String format, bool date1904) {
  final number = double.tryParse(raw);
  if (number == null || !number.isFinite) return raw;
  final f = format
      .replaceAll(RegExp(r'"[^"]*"|\\.|(\[[^\]]*\])'), '')
      .toLowerCase();
  final date =
      (style >= 14 && style <= 17) ||
      (style >= 27 && style <= 36) ||
      (style >= 50 && style <= 58) ||
      style == 22 ||
      RegExp('[yd]').hasMatch(f);
  final time =
      (style >= 18 && style <= 22) ||
      (style >= 45 && style <= 47) ||
      RegExp('[hs]').hasMatch(f);
  if ((date || time) && number >= 0 && number < 2958466) {
    final base = date1904
        ? DateTime.utc(1904)
        : DateTime.utc(1899, 12, number < 60 ? 31 : 30);
    final d = base.add(Duration(seconds: (number * 86400).round()));
    String two(int n) => n.toString().padLeft(2, '0');
    return [
      if (date) '${d.year}-${two(d.month)}-${two(d.day)}',
      if (time) '${two(d.hour)}:${two(d.minute)}:${two(d.second)}',
    ].join(' ');
  }
  if (style == 9 || style == 10 || f.contains('%')) {
    final places = style == 10
        ? 2
        : RegExp(r'\.([0#]+)%').firstMatch(f)?.group(1)?.length ?? 0;
    return '${(number * 100).toStringAsFixed(min(places, 10))}%';
  }
  return raw;
}

void _workbook(_Package z, Contents out) {
  final book = z.xml('xl/workbook.xml');
  final date1904 = [
    '1',
    'true',
  ].contains(book.all('workbookPr').firstOrNull?.attr('date1904'));
  final rel = <String, String>{};
  if (z.files.containsKey('xl/_rels/workbook.xml.rels')) {
    for (final link
        in z.xml('xl/_rels/workbook.xml.rels').all('Relationship')) {
      final target = link.attr('Target') ?? '';
      if (target.isEmpty || link.attr('TargetMode') == 'External') continue;
      rel[link.attr('Id') ?? ''] = Uri.parse(
        '/xl/workbook.xml',
      ).resolve(target).path.substring(1);
    }
  }
  String textOf(XmlNode n) => n
      .all('t')
      .where((e) => e.parentElement?.name.local != 'rPh')
      .map((e) => e.innerText)
      .join();
  final strings = z.files.containsKey('xl/sharedstrings.xml')
      ? z.xml('xl/sharedstrings.xml').all('si').map(textOf).toList()
      : <String>[];
  final formats = <int, String>{};
  final styles = <int>[];
  if (z.files.containsKey('xl/styles.xml')) {
    final s = z.xml('xl/styles.xml');
    for (final f in s.all('numFmt')) {
      formats[int.tryParse(f.attr('numFmtId') ?? '') ?? -1] =
          f.attr('formatCode') ?? '';
    }
    for (final f in s.all('cellXfs').firstOrNull?.all('xf') ?? <XmlElement>[]) {
      styles.add(int.tryParse(f.attr('numFmtId') ?? '') ?? 0);
    }
  }
  int index = 0, total = 0;
  for (final item in book.all('sheet')) {
    index++;
    if (['hidden', 'veryHidden'].contains(item.attr('state'))) continue;
    final path = rel[item.attr('id')] ?? 'xl/worksheets/sheet$index.xml';
    if (!z.files.containsKey(path.toLowerCase()) ||
        path.contains('chartsheets/')) {
      continue;
    }
    final sheet = Sheet(item.attr('name') ?? '시트 $index');
    final document = z.xml(path);
    int row = 0;
    for (final r in document.all('row')) {
      if (['1', 'true'].contains(r.attr('hidden'))) continue;
      row = int.tryParse(r.attr('r') ?? '') ?? row + 1;
      int col = -1;
      for (final c in r.childElements.where((e) => e.name.local == 'c')) {
        col = c.attr('r') == null ? col + 1 : _column(c.attr('r')!);
        final type = c.attr('t');
        String value = c.child('v')?.innerText ?? '';
        switch (type) {
          case 's':
            final idx = int.tryParse(value) ?? -1;
            value = idx >= 0 && idx < strings.length ? strings[idx] : '';
          case 'inlineStr':
            value = textOf(c);
          case 'b':
            value = value == '1' ? 'TRUE' : 'FALSE';
          case 'n':
          case null:
            final style = int.tryParse(c.attr('s') ?? '') ?? 0;
            final format = style >= 0 && style < styles.length
                ? styles[style]
                : 0;
            value = _number(value, format, formats[format] ?? '', date1904);
        }
        if (value.isEmpty && (c.child('f')?.innerText.isNotEmpty ?? false)) {
          value = '=${c.child('f')!.innerText}';
        }
        sheet.put(row, col, value);
      }
    }
    total += sheet.count;
    if (total > 180000) throw const ReadIssue(oversized);
    out.sheets.add(sheet);
  }
}
