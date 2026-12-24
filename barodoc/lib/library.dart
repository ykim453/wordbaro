import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';

const files = MethodChannel('kr.yesol.barodoc/files');

enum Format {
  pdf('PDF', 'PDF', ['pdf']),
  hangul('한글', '한', ['hwp', 'hwpx']),
  word('Word', 'W', ['doc', 'docx']),
  excel('Excel', 'X', ['xls', 'xlsx']),
  powerpoint('PowerPoint', 'P', ['ppt', 'pptx']);

  final String label, mark;
  final List<String> extensions;
  const Format(this.label, this.mark, this.extensions);
  static Format? of(String name) => values
      .where((e) => e.extensions.contains(name.split('.').last.toLowerCase()))
      .firstOrNull;
}

class Entry {
  final String name, path;
  final int size;
  DateTime opened;
  bool starred;
  Entry(this.name, this.path, this.size, this.opened, [this.starred = false]);
  Format get format => Format.of(name)!;
  String get extension => name.split('.').last.toUpperCase();
  String get sizeText => size < 1048576
      ? '${(size / 1024).ceil()} KB'
      : '${(size / 1048576).toStringAsFixed(1)} MB';
  File get meta => File('${File(path).parent.path}/info.json');
  void save() {
    final temp = File('${meta.path}.new');
    temp.writeAsStringSync(
      jsonEncode({
        'name': name,
        'opened': opened.millisecondsSinceEpoch,
        'starred': starred,
      }),
      flush: true,
    );
    temp.renameSync(meta.path);
  }

  void star() {
    starred = !starred;
    try {
      save();
    } catch (_) {
      starred = !starred;
      rethrow;
    }
  }

  void touch() {
    opened = DateTime.now();
    save();
  }
}

String _safe(String name) {
  final cleaned = name
      .replaceAll(RegExp(r'[/\\:\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]'), '_')
      .trim();
  if (Format.of(cleaned) == null || !cleaned.contains('.')) {
    throw const FormatException(
      'PDF, 한글, Word, Excel, PowerPoint 파일을 선택해 주세요.',
    );
  }
  final last = cleaned.lastIndexOf('.');
  return String.fromCharCodes(cleaned.substring(0, last).runes.take(58)) +
      cleaned.substring(last);
}

class Library {
  final String root;
  Library(this.root);
  List<Entry> list() {
    final output = <Entry>[];
    for (final dir in Directory(
      root,
    ).listSync(followLinks: false).whereType<Directory>()) {
      if (!RegExp(
        r'^[0-9a-f]{64}$',
      ).hasMatch(dir.uri.pathSegments.reversed.skip(1).first)) {
        continue;
      }
      try {
        final fields = jsonDecode(
          File('${dir.path}/info.json').readAsStringSync(),
        );
        final name = _safe(fields['name']);
        final file = File('${dir.path}/$name');
        output.add(
          Entry(
            name,
            file.path,
            file.lengthSync(),
            DateTime.fromMillisecondsSinceEpoch(fields['opened']),
            fields['starred'] == true,
          ),
        );
      } catch (_) {
        continue;
      }
    }
    output.sort((a, b) => b.opened.compareTo(a.opened));
    return output;
  }

  Future<Entry> add(String source, String displayName) async {
    final temp = File(source);
    try {
      final name = _safe(displayName);
      final size = await temp.length();
      if (size < 1 || size > 100 * 1024 * 1024) {
        throw const FormatException('100MB 이하의 문서를 선택해 주세요.');
      }
      final key = await Isolate.run(() async {
        final content = await sha256.bind(File(source).openRead()).first;
        return sha256.convert(utf8.encode('$content/$name')).toString();
      });
      final dir = Directory('$root/$key');
      await dir.create(recursive: true);
      final target = File('${dir.path}/$name');
      if (!await target.exists()) {
        try {
          await temp.rename(target.path);
        } on FileSystemException {
          final tempTarget = await temp.copy('${target.path}.new');
          await tempTarget.rename(target.path);
        }
      }
      final item = Entry(name, target.path, size, DateTime.now());
      if (item.meta.existsSync()) {
        try {
          item.starred =
              jsonDecode(item.meta.readAsStringSync())['starred'] == true;
        } catch (_) {}
      }
      item.save();
      return item;
    } finally {
      if (await temp.exists()) await temp.delete();
    }
  }

  void remove(Entry item) {
    final parent = File(item.path).parent;
    if (parent.parent.absolute.path != Directory(root).absolute.path) {
      throw const FileSystemException();
    }
    parent.deleteSync(recursive: true);
  }
}

String messageFor(Object e) {
  if (e is PlatformException && e.message != null) return e.message!;
  if (e is FormatException) return e.message;
  return '문서를 열 수 없어요. 파일과 기기 저장 공간을 확인해 주세요.';
}
