import 'dart:io';
import 'package:barodoc/reader.dart';

void main(List<String> args) {
  for (final path in args) {
    try {
      final c = readDocument(path);
      stdout.writeln(
        '$path - ${c.paragraphs.length} paragraphs, ${c.sheets.length} sheets',
      );
      stdout.writeln(c.paragraphs.take(3).map((e) => e.text));
      for (final s in c.sheets) {
        stdout.writeln('${s.title} ${s.cells.entries.take(2)}');
      }
    } catch (e) {
      stdout.writeln('$path - $e');
    }
  }
}
