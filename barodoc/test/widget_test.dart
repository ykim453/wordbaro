import 'dart:io';
import 'package:barodoc/library.dart';
import 'package:barodoc/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('barodoc_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(files, (call) async {
          if (call.method == 'start') return tmp.path;
          if (call.method == 'pick') return null;
          throw UnsupportedError(call.method);
        });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(files, null);
    tmp.deleteSync(recursive: true);
  });
  test(
    'imports deduplicate, preserve favorites and delete only the private copy',
    () async {
      final lib = Library(tmp.path);
      Future<Entry> add(String contents) async {
        final staging = File('${tmp.path}/in.tmp')..writeAsStringSync(contents);
        return lib.add(staging.path, '견적서.XLSX');
      }

      final a = await add('one');
      a.star();
      expect((await add('one')).starred, isTrue);
      final b = await add('two');
      expect(a.path, isNot(b.path));
      expect(lib.list().length, 2);
      lib.remove(b);
      expect(lib.list().single.starred, isTrue);
      expect(File(a.path).readAsStringSync(), 'one');
    },
  );
  testWidgets('small screen, canceled file picker, filters, help and search', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const WordBaro());
    await tester.pumpAndSettle();
    expect(find.text('워드바로'), findsOneWidget);
    expect(find.text('최근 문서가 없어요'), findsOneWidget);
    await tester.tap(find.text('파일 선택'));
    await tester.pumpAndSettle();
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await tester.tap(find.text('한글'));
    await tester.pumpAndSettle();
    expect(find.text('한글 문서가 없어요'), findsOneWidget);
    await tester.tap(find.text('즐겨찾기'));
    await tester.pumpAndSettle();
    expect(find.text('즐겨찾는 문서가 없어요'), findsOneWidget);
    await tester.tap(find.byTooltip('문서 검색'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '인사');
    await tester.pumpAndSettle();
    expect(find.text('검색 결과가 없어요'), findsOneWidget);
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('사용법'));
    await tester.pumpAndSettle();
    expect(find.text('워드바로 사용법'), findsOneWidget);
  });
}
