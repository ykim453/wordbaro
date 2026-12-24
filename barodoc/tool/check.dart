import 'dart:io';
import 'package:barodoc/reader.dart';

void main(List<String> args) {
  for (final path in args) {
    try {
      final c = readDocument(path);
      stdout.writeln(
        '$path - ${c.paragraphs.length} paragraphs, ${c.sheets.length} sheets, ${c.slides.length} slides',
      );
      stdout.writeln(c.paragraphs.take(3).map((e) => e.text));
      for (final slide in c.slides.take(3)) {
        stdout.writeln([slide.title, slide.lines.take(2), slide.images.length]);
      }
      for (final s in c.sheets) {
        stdout.writeln('${s.title} ${s.cells.entries.take(2)}');
      }
    } catch (e) {
      stdout.writeln('$path - $e');
    }
  }
}
