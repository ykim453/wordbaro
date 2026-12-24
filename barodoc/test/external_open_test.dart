import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:barodoc/library.dart';
import 'package:barodoc/main.dart';
import 'package:barodoc/viewer.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

List<int> _deck() {
  final zip = Archive();
  void add(String path, String xml) {
    final data = utf8.encode(xml);
    zip.addFile(ArchiveFile(path, data.length, data));
  }

  add(
    'ppt/presentation.xml',
    '<presentation xmlns:r="urn:r"><sldIdLst><sldId r:id="a"/><sldId r:id="b"/></sldIdLst></presentation>',
  );
  add(
    'ppt/_rels/presentation.xml.rels',
    '<Relationships><Relationship Id="a" Target="slides/slide1.xml"/><Relationship Id="b" Target="slides/slide2.xml"/></Relationships>',
  );
  for (var n = 1; n <= 2; n++) {
    add(
      'ppt/slides/slide$n.xml',
      '<sld><cSld><spTree><sp><txBody><p><r><t>발표 자료 $n</t></r></p></txBody></sp></spTree></cSld></sld>',
    );
  }
  return ZipEncoder().encode(zip)!;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory tmp;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('wordbaro_external_');
    messenger.setMockMethodCallHandler(files, (call) async {
      if (call.method == 'start') {
        return {'directory': tmp.path, 'opening': true};
      }
      if (call.method == 'pdf') {
        if (call.arguments['page'] == null) return 2;
        return base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
        );
      }
      throw UnsupportedError(call.method);
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(files, null);
    tmp.deleteSync(recursive: true);
  });
  Future<void> send(String event, Object value) async {
    await messenger.handlePlatformMessage(
      files.name,
      files.codec.encodeMethodCall(MethodCall(event, value)),
      (_) {},
    );
  }

  Future<void> waitFor(WidgetTester tester, Finder target) async {
    for (var i = 0; i < 120; i++) {
      await tester.pump(const Duration(milliseconds: 32));
      if (target.evaluate().isNotEmpty) return;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
    }
    expect(target, findsWidgets);
  }

  testWidgets('external PDF opens before home and a new PPTX replaces it', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const WordBaro());
    await tester.pump();
    expect(find.text('파일 선택'), findsNothing);
    final pdf = File('${tmp.path}/first.tmp')..writeAsBytesSync([1, 2]);
    await send('incoming', {'name': '안내.PDF', 'path': pdf.path});
    await waitFor(tester, find.text('1  /  2'));
    expect(find.text('안내.PDF'), findsOneWidget);
    expect(find.byType(Viewer), findsOneWidget);
    final deck = File('${tmp.path}/second.tmp')..writeAsBytesSync(_deck());
    await send('incoming', {'name': '발표.PPTX', 'path': deck.path});
    await waitFor(tester, find.text('발표 자료 1'));
    expect(find.text('발표.PPTX'), findsOneWidget);
    expect(find.text('안내.PDF'), findsNothing);
    await tester.tap(find.byTooltip('다음 슬라이드'));
    await tester.pumpAndSettle();
    expect(find.text('발표 자료 2'), findsOneWidget);
    await tester.tap(find.byTooltip('글자 크게'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byType(Viewer), findsNothing);
    expect(Library(tmp.path).list(), hasLength(2));
    expect(find.text('워드바로'), findsOneWidget);
  });
  testWidgets('failed share restores picker and explains the error', (
    tester,
  ) async {
    await tester.pumpWidget(const WordBaro());
    await tester.pump();
    await send('failed', '지원하지 않는 파일입니다.');
    await tester.pumpAndSettle();
    expect(find.text('파일 선택'), findsOneWidget);
    expect(find.text('지원하지 않는 파일입니다.'), findsOneWidget);
  });

  test('both mobile platforms register the complete document family', () {
    final android = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    final ios = File('ios/Runner/Info.plist').readAsStringSync();
    const types = {
      'pdf': ['application/pdf', 'com.adobe.pdf'],
      'ppt': ['application/vnd.ms-powerpoint', 'com.microsoft.powerpoint.ppt'],
      'pptx': [
        'application/vnd.openxmlformats-officedocument.presentationml.presentation',
        'org.openxmlformats.presentationml.presentation',
      ],
      'doc': ['application/msword', 'com.microsoft.word.doc'],
      'docx': [
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        'org.openxmlformats.wordprocessingml.document',
      ],
      'xls': ['application/vnd.ms-excel', 'com.microsoft.excel.xls'],
      'xlsx': [
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        'org.openxmlformats.spreadsheetml.sheet',
      ],
      'hwp': ['application/x-hwp', 'com.hancom.hwp'],
      'hwpx': ['application/hwp+zip', 'com.hancom.hwpx'],
    };
    for (final e in types.entries) {
      expect(Format.of('sample.${e.key.toUpperCase()}'), isNotNull);
      for (final action in ['VIEW', 'SEND']) {
        final filter = android
            .split('</intent-filter>')
            .singleWhere((s) => s.contains('android.intent.action.$action'));
        expect(filter, contains('"${e.value.first}"'));
      }
      expect(ios, contains('<string>${e.value.last}</string>'));
    }
    expect(android, isNot(contains('android.permission.INTERNET')));
  });
}
