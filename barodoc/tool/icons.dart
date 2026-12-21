// Regenerate the app icon raster sizes with "dart run tool/icons.dart".
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:math';
import 'package:archive/archive.dart' show getCrc32;

Uint8List icon(int n, {bool rounded = false}) {
  final bytes = BytesBuilder();
  void u32(int x) =>
      bytes.add((ByteData(4)..setUint32(0, x)).buffer.asUint8List());
  void chunk(String id, List<int> data) {
    final item = Uint8List.fromList([...id.codeUnits, ...data]);
    u32(data.length);
    bytes.add(item);
    u32(getCrc32(item));
  }

  bytes.add([137, 80, 78, 71, 13, 10, 26, 10]);
  chunk('IHDR', [
    ...(ByteData(8)
          ..setUint32(0, n)
          ..setUint32(4, n))
        .buffer
        .asUint8List(),
    8,
    rounded ? 6 : 2,
    0,
    0,
    0,
  ]);
  final raw = BytesBuilder();
  for (int y = 0; y < n; y++) {
    final b = Uint8List(1 + n * (rounded ? 4 : 3));
    int p = 1;
    for (int x = 0; x < n; x++) {
      int r = 0, g = 0, blue = 0, a = 0;
      final k = n < 300 ? 4 : 2;
      for (int i = 0; i < k; i++) {
        for (int j = 0; j < k; j++) {
          final u = (x + (i + .5) / k) * 100 / n;
          final v = (y + (j + .5) / k) * 100 / n;
          final dist = (u - 50).abs();
          final dx = max(0.0, dist - 28);
          final dy = max(0.0, (v - 50).abs() - 28);
          if (rounded && dx * dx + dy * dy > 22 * 22) continue;
          final t = (u + v) / 200;
          int rr = (46 + 41 * t).round(),
              gg = (66 + 47 * t).round(),
              bb = (201 + 45 * t).round();
          final curve = pow((dist - 25) / 25, 2) * 6;
          if (dist < 31 && dist > 1.7 && v >= 26 + curve && v <= 69 + curve) {
            rr = 255;
            gg = 255;
            bb = 255;
            if (u > 50) {
              rr = 176;
              gg = 255;
              bb = 238;
            }
          }
          if (u > 58 && u < 69 && v >= 25 && v < 47 - (u - 63.5).abs() * -.9) {
            rr = 35;
            gg = 165;
            bb = 165;
          }
          r += rr;
          g += gg;
          blue += bb;
          a++;
        }
      }
      b[p++] = r ~/ max(1, a);
      b[p++] = g ~/ max(1, a);
      b[p++] = blue ~/ max(1, a);
      if (rounded) b[p++] = a * 255 ~/ (k * k);
    }
    raw.add(b);
  }
  chunk('IDAT', zlib.encode(raw.takeBytes()));
  chunk('IEND', []);
  return bytes.takeBytes();
}

void main() {
  const ios = 'ios/Runner/Assets.xcassets';
  for (final e in const {
    'mdpi': 48,
    'hdpi': 72,
    'xhdpi': 96,
    'xxhdpi': 144,
    'xxxhdpi': 192,
  }.entries) {
    File(
      'android/app/src/main/res/mipmap-${e.key}/ic_launcher.png',
    ).writeAsBytesSync(icon(e.value, rounded: true));
  }
  final data = jsonDecode(
    File('$ios/AppIcon.appiconset/Contents.json').readAsStringSync(),
  );
  for (final info in data['images']) {
    final size =
        double.parse(info['size'].split('x')[0]) * int.parse(info['scale'][0]);
    File(
      '$ios/AppIcon.appiconset/${info['filename']}',
    ).writeAsBytesSync(icon(size.round()));
  }
  for (int x = 1; x <= 3; x++) {
    final suffix = x == 1 ? '' : '@${x}x';
    File(
      '$ios/LaunchImage.imageset/LaunchImage$suffix.png',
    ).writeAsBytesSync(icon(x * 82, rounded: true));
  }
}
