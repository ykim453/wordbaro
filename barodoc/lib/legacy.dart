part of 'reader.dart';

// 본 제품은 한컴의 HWP 문서 파일(.hwp) 공개 문서를 참고하여 개발하였습니다.
extension _Binary on Uint8List {
  int u16(int o) => ByteData.sublistView(this).getUint16(o, Endian.little);
  int u32(int o) => ByteData.sublistView(this).getUint32(o, Endian.little);
  double f64(int o) => ByteData.sublistView(this).getFloat64(o, Endian.little);
  Uint8List view(int start, [int? end]) =>
      Uint8List.sublistView(this, start, end);
  String wide(int start, int chars) => String.fromCharCodes(
    List<int>.generate(chars, (i) => u16(start + i * 2), growable: false),
  );
}

// Read-only compound storage. Follow both allocation tables, never extract paths.
class _Compound {
  final Uint8List data;
  late final int size;
  late final Uint8List fat, miniFat, mini;
  final streams = <String, Uint8List>{};
  int budget = 65 * 1024 * 1024;
  _Compound(this.data) {
    if (data.length < 512 ||
        data.u32(0) != 0xe011cfd0 ||
        data.u32(4) != 0xe11ab1a1 ||
        ![9, 12].contains(data.u16(30)) ||
        data.u16(32) != 6) {
      throw const ReadIssue(damaged);
    }
    size = 1 << data.u16(30);
    final count = data.u32(44);
    if (count > data.length ~/ size || count > 2048) {
      throw const ReadIssue(oversized);
    }
    final table = BytesBuilder(copy: false);
    final visited = <int>{};
    void addFat(int n) {
      if (table.length ~/ size >= count || n >= 0xfffffffa) return;
      if (!visited.add(n)) throw const ReadIssue(damaged);
      table.add(_sector(n));
    }

    for (int i = 76; i < 512; i += 4) {
      addFat(data.u32(i));
    }
    int next = data.u32(68);
    while (table.length ~/ size < count && next < 0xfffffffa) {
      if (!visited.add(next) || visited.length > 4096) {
        throw const ReadIssue(damaged);
      }
      final s = _sector(next);
      for (int i = 0; i < size - 4; i += 4) {
        addFat(s.u32(i));
      }
      next = s.u32(size - 4);
    }
    fat = table.takeBytes();
    final directory = _chain(data.u32(48), fat, limit: 4 * 1024 * 1024);
    if (directory.length < 128 || directory[66] != 5) {
      throw const ReadIssue(damaged);
    }
    miniFat = _chain(
      data.u32(60),
      fat,
      length: data.u32(64) * size,
      limit: 4 * 1024 * 1024,
    );
    mini = _chain(directory.u32(116), fat, length: directory.u32(120));
    // Only visit entries reachable from the root directory tree.
    final seen = <int>{0};
    void visit(int idx, String prefix, int depth) {
      if (idx == 0xffffffff) return;
      if (!seen.add(idx) || depth > 80) throw const ReadIssue(damaged);
      final entry = directory.view(idx * 128, (idx + 1) * 128);
      final len = entry.u16(64);
      if (len < 2 || len > 64) throw const ReadIssue(damaged);
      final name = prefix + entry.wide(0, len ~/ 2 - 1);
      visit(entry.u32(68), prefix, depth + 1);
      if (entry[66] == 1) {
        visit(entry.u32(76), '$name/', depth + 1);
      } else if (entry[66] == 2) {
        streams[name] = entry;
      }
      visit(entry.u32(72), prefix, depth + 1);
    }

    visit(directory.u32(76), '', 0);
    if (streams.containsKey('EncryptedPackage')) {
      throw const ReadIssue(protected);
    }
  }
  Uint8List _sector(int n) => data.view((n + 1) * size, (n + 2) * size);
  Uint8List _chain(
    int n,
    Uint8List table, {
    int? length,
    int limit = 42 * 1024 * 1024,
    bool small = false,
  }) {
    if (length != null && length > limit) throw const ReadIssue(oversized);
    final result = BytesBuilder(copy: false);
    final seen = <int>{};
    while (n < 0xfffffffa && (length == null || result.length < length)) {
      if (!seen.add(n)) throw const ReadIssue(damaged);
      final block = small ? mini.view(n * 64, n * 64 + 64) : _sector(n);
      final bytes = length == null
          ? block.length
          : min(block.length, length - result.length);
      budget -= bytes;
      if (result.length + bytes > limit || budget < 0) {
        throw const ReadIssue(oversized);
      }
      result.add(block.view(0, bytes));
      n = table.u32(n * 4);
    }
    if (length != null && length != result.length) {
      throw const ReadIssue(damaged);
    }
    return result.takeBytes();
  }

  Uint8List read(String name) {
    final e = streams[name];
    if (e == null) throw const ReadIssue(damaged);
    final len = e.u32(120);
    return _chain(
      e.u32(116),
      len < 4096 ? miniFat : fat,
      length: len,
      small: len < 4096,
    );
  }
}

void _hwp(_Compound file, Contents out) {
  final header = file.read('FileHeader');
  if (!latin1.decode(header.view(0, 24)).startsWith('HWP Document File') ||
      header[35] != 5) {
    throw const ReadIssue('한글 5.x 문서만 미리 볼 수 있어요.');
  }
  final flags = header.u32(36);
  if (flags & 0x116 != 0) throw const ReadIssue(protected);
  final sections =
      file.streams.keys
          .where((n) => RegExp(r'^BodyText/Section\d+$').hasMatch(n))
          .toList()
        ..sort(_byNumber);
  int budget = 24 * 1024 * 1024;
  for (final path in sections) {
    final bytes = file.read(path);
    final data = (flags & 1) == 1 ? _inflate(bytes, budget) : bytes;
    budget -= data.length;
    if (budget < 0) throw const ReadIssue(oversized);
    int p = 0;
    while (p + 4 <= data.length) {
      final h = data.u32(p);
      p += 4;
      int len = h >> 20;
      if (len == 4095) {
        len = data.u32(p);
        p += 4;
      }
      if (p + len > data.length) throw const ReadIssue(damaged);
      if (h & 1023 == 67) {
        final line = StringBuffer();
        for (int i = p; i + 1 < p + len; i += 2) {
          final c = data.u16(i);
          if (c == 9 || c == 30 || c == 31) line.write(' ');
          if (c == 10 || c == 13) line.writeln();
          if (c >= 32) {
            line.writeCharCode(c);
          } else if ((c >= 1 && c <= 9) ||
              c == 11 ||
              c == 12 ||
              (c >= 14 && c <= 23)) {
            i += 14;
          }
        }
        for (final s in line.toString().split('\n')) {
          out.append(s);
        }
      }
      p += len;
    }
  }
}

// Word 97-2003 piece table. Only main-story character positions are displayed.
void _doc(_Compound file, Contents out) {
  final word = file.read('WordDocument');
  if (word.u16(0) != 0xa5ec || word.u16(2) < 0xc1) {
    throw const ReadIssue(damaged);
  }
  final flags = word.u16(10);
  if (flags & 0x8100 != 0) throw const ReadIssue(protected);
  final table = file.read(flags & 0x200 != 0 ? '1Table' : '0Table');
  final count = word.u32(76);
  if (count > 3000000) throw const ReadIssue(oversized);
  int pos = word.u32(418);
  final end = pos + word.u32(422);
  while (pos < end && table[pos] == 1) {
    pos += 3 + table.u16(pos + 1);
  }
  if (pos >= end || table[pos] != 2) throw const ReadIssue(damaged);
  final length = table.u32(pos + 1);
  final pieces = (length - 4) ~/ 12;
  pos += 5;
  if (pos + length > table.length || pieces > 300000) {
    throw const ReadIssue(damaged);
  }
  final body = StringBuffer();
  int written = 0;
  for (int i = 0; i < pieces; i++) {
    final cp = table.u32(pos + 4 * i);
    if (cp >= count) break;
    final chars = min(count, table.u32(pos + 4 * i + 4)) - cp;
    written += chars;
    if (chars < 0 || written > 3000000) throw const ReadIssue(damaged);
    final offset = table.u32(pos + 4 * (pieces + 1) + 8 * i + 2);
    final start = offset & 0x3fffffff;
    if (offset & 0x40000000 != 0) {
      body.write(latin1.decode(word.view(start ~/ 2, start ~/ 2 + chars)));
    } else {
      body.write(word.wide(start, chars));
    }
  }
  final clean = body.toString().replaceAll(
    RegExp('\u0013[^\u0014\u0015]*[\u0014\u0015]'),
    '',
  );
  for (final s in clean.split(RegExp('[\r\n\u0007\u000b\u000c]'))) {
    out.append(s.replaceAll(RegExp('[\u0000-\u0008\u000e-\u001f]'), ''));
  }
}

class _Strings {
  final List<Uint8List> parts;
  int section = 0, offset = 8;
  _Strings(this.parts);
  int byte() {
    while (offset >= parts[section].length) {
      section++;
      offset = 0;
    }
    return parts[section][offset++];
  }

  int half() => byte() | (byte() << 8);
  int integer() => half() | (half() << 16);
  String next() {
    final length = half();
    final flags = byte();
    var wide = flags & 1 != 0;
    final runs = flags & 8 != 0 ? half() : 0;
    final extra = flags & 4 != 0 ? integer() : 0;
    final s = StringBuffer();
    for (int i = 0; i < length; i++) {
      if (offset == parts[section].length) {
        wide = byte() & 1 != 0;
      }
      s.writeCharCode(wide ? half() : byte());
    }
    if (extra > 8000000) throw const ReadIssue(oversized);
    for (int i = 0; i < 4 * runs + extra; i++) {
      byte();
    }
    return s.toString();
  }
}

String _rk(int value) {
  num result;
  if (value & 2 != 0) {
    result = value.toSigned(32) >> 2;
  } else {
    final b = ByteData(8)..setUint32(4, value & 0xfffffffc, Endian.little);
    result = b.getFloat64(0, Endian.little);
  }
  return (value & 1 != 0 ? result / 100 : result).toString();
}

void _xls(_Compound file, Contents out) {
  final b = file.read(
    file.streams.containsKey('Workbook') ? 'Workbook' : 'Book',
  );
  if (b.u16(0) != 0x809 || b.u16(4) != 0x600) {
    throw const ReadIssue('Excel 97 이후의 XLS 문서만 지원해요.');
  }
  final tabs = <int, Sheet>{};
  final parts = <Uint8List>[];
  final styles = <int>[];
  final strings = <String>[];
  bool continued = false, date1904 = false;
  int p = 0;
  while (p + 4 <= b.length) {
    final type = b.u16(p), len = b.u16(p + 2);
    final r = b.view(p + 4, p + 4 + len);
    p += 4 + len;
    if (type == 10) break;
    if (type == 0x2f) throw const ReadIssue(protected);
    if (type == 0x85 && r[4] == 0 && r[5] == 0) {
      final name = r[7] & 1 == 0
          ? latin1.decode(r.view(8, 8 + r[6]))
          : r.wide(8, r[6]);
      tabs[r.u32(0)] = Sheet(name);
    }
    if (type == 0xe0) styles.add(r.u16(2));
    if (type == 0x22) date1904 = r.u16(0) != 0;
    continued = type == 0xfc || (type == 0x3c && continued);
    if (continued) parts.add(r);
  }
  if (parts.isNotEmpty) {
    final reader = _Strings(parts);
    final count = parts.first.u32(4);
    if (count > 150000) throw const ReadIssue(oversized);
    for (int i = 0; i < count; i++) {
      strings.add(reader.next());
    }
  }
  int total = 0;
  for (final tab in tabs.entries) {
    final sheet = tab.value;
    out.sheets.add(sheet);
    p = tab.key;
    if (tabs.length > 512) throw const ReadIssue(oversized);
    while (p + 4 <= b.length) {
      final type = b.u16(p), len = b.u16(p + 2);
      final r = b.view(p + 4, p + 4 + len);
      p += 4 + len;
      if (type == 10) break;
      if (++total > 500000) throw const ReadIssue(oversized);
      if (len < 6) continue;
      final row = r.u16(0) + 1, col = r.u16(2);
      String fmt(String s, int xf) {
        final f = xf < styles.length ? styles[xf] : 0;
        return _number(s.replaceFirst(RegExp(r'\.0$'), ''), f, '', date1904);
      }

      switch (type) {
        case 0xfd:
          sheet.put(row, col, strings[r.u32(6)]);
        case 0x203:
        case 6:
          if (type != 6 || r.u16(12) != 0xffff) {
            sheet.put(row, col, fmt(r.f64(6).toString(), r.u16(4)));
          }
        case 0x27e:
          sheet.put(row, col, fmt(_rk(r.u32(6)), r.u16(4)));
        case 0xbd:
          for (int i = 4; i + 6 <= len - 2; i += 6) {
            sheet.put(
              row,
              col + (i - 4) ~/ 6,
              fmt(_rk(r.u32(i + 2)), r.u16(i)),
            );
          }
        case 0x205:
          sheet.put(
            row,
            col,
            r[7] == 0 ? (r[6] == 0 ? 'FALSE' : 'TRUE') : '#ERROR',
          );
        case 0x204:
          final n = r.u16(6);
          sheet.put(
            row,
            col,
            r[8] & 1 != 0 ? r.wide(9, n) : latin1.decode(r.view(9, 9 + n)),
          );
      }
    }
  }
}
