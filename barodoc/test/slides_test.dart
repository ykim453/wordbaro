import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart' show Archive, ArchiveFile, ZipEncoder;
import 'package:barodoc/reader.dart';
import 'package:flutter_test/flutter_test.dart';

final _pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

Uint8List _pptx({bool external = false, Uint8List? picture}) {
  final archive = Archive();
  void add(String path, List<int> data) {
    archive.addFile(ArchiveFile(path, data.length, data));
  }

  void xml(String path, String value) => add(path, utf8.encode(value));

  xml('ppt/presentation.xml', '''
    <p:presentation xmlns:p="urn:p" xmlns:r="urn:r">
      <p:sldIdLst>
        <p:sldId id="260" r:id="b"/>
        <p:sldId id="264" r:id="a"/>
      </p:sldIdLst>
    </p:presentation>''');
  xml('ppt/_rels/presentation.xml.rels', '''
    <Relationships>
      <Relationship Id="a" Target="slides/slide1.xml"/>
      <Relationship Id="b" Target="/ppt/slides/slide9.xml"
        TargetMode="${external ? "External" : "Internal"}"/>
    </Relationships>''');
  xml('ppt/slides/slide9.xml', '''
    <p:sld xmlns:p="urn:p" xmlns:a="urn:a" xmlns:r="urn:r">
      <p:cSld><p:spTree>
        <p:sp><p:nvSpPr><p:nvPr><p:ph type="ctrTitle"/></p:nvPr></p:nvSpPr>
          <p:txBody><a:p><a:r><a:t>팀 </a:t></a:r><a:r><a:t>소개</a:t></a:r></a:p></p:txBody>
        </p:sp>
        <p:grpSp><p:sp><p:txBody><a:p><a:r><a:t>첫째</a:t></a:r><a:br/>
          <a:r><a:t>발표 &amp; 시연</a:t></a:r></a:p></p:txBody></p:sp></p:grpSp>
        <p:graphicFrame><a:graphic><a:graphicData><a:tbl><a:tr>
          <a:tc><a:txBody><a:p><a:r><a:t>인원</a:t></a:r></a:p></a:txBody></a:tc>
          <a:tc><a:txBody><a:p><a:r><a:t>3명</a:t></a:r></a:p></a:txBody></a:tc>
        </a:tr></a:tbl></a:graphicData></a:graphic></p:graphicFrame>
        <p:pic><p:blipFill><a:blip r:embed="logo"/></p:blipFill></p:pic>
        <p:pic><p:blipFill><a:blip r:embed="web"/></p:blipFill></p:pic>
      </p:spTree></p:cSld>
    </p:sld>''');
  xml('ppt/slides/_rels/slide9.xml.rels', '''
    <Relationships>
      <Relationship Id="logo" Target="../media/image1.png"/>
      <Relationship Id="web" Target="https://example.org/image.png" TargetMode="External"/>
    </Relationships>''');
  add('ppt/media/image1.png', picture ?? _pixel);
  xml('ppt/slides/slide1.xml', '<sld><cSld><spTree/></cSld></sld>');
  xml('ppt/slides/slide2.xml', '<sld><p><t>삭제한 슬라이드</t></p></sld>');
  xml('ppt/notesSlides/notesSlide9.xml', '<notes><p><t>발표자 메모</t></p></notes>');
  return Uint8List.fromList(ZipEncoder().encode(archive)!);
}

List<int> _le(int value) =>
    (ByteData(4)..setUint32(0, value, Endian.little)).buffer.asUint8List();

List<int> _wide(String text) => [
  for (final c in text.codeUnits) ...[c & 255, c >> 8],
];

List<int> _record(int type, List<int> body, {int flags = 0}) => [
  ..._le((type << 16) | flags),
  ..._le(body.length),
  ...body,
];

// Small two-stream compound file. The presentation lists slides in reverse
// physical order. Outline text and shape text are stored separately.
Uint8List _ppt({bool locked = false, bool cycle = false}) {
  final list = _record(4080, [
    ..._record(1011, [..._le(3), ...Uint8List(16)]),
    ..._record(3999, _le(0)),
    ..._record(4000, _wide('첫 장')),
    ..._record(3999, _le(1)),
    ..._record(4008, ascii.encode('A\rB')),
    ..._record(1011, [..._le(2), ...Uint8List(16)]),
    ..._record(3999, _le(6)),
    ..._record(4000, _wide('끝')),
  ], flags: 15);
  final doc = _record(1000, [
    ..._record(4080, _record(4008, ascii.encode('Master')), flags: 31),
    ...list,
  ], flags: 15);
  var shapes = _record(0xf00d, [
    ..._record(3999, _le(4)),
    ..._record(4000, _wide('도형')),
  ]);
  for (final type in [0xf004, 0xf003, 0xf002, 1036, 1006]) {
    shapes = _record(type, shapes, flags: 15);
  }
  final second = _record(1006, [], flags: 15);
  final directory = _record(6002, [
    ..._le((3 << 20) | 1),
    ..._le(0),
    ..._le(doc.length),
    ..._le(doc.length + second.length),
  ]);
  final at = doc.length + second.length + shapes.length;
  final edit = at + directory.length;
  final stream = [
    ...doc,
    ...second,
    ...shapes,
    ...directory,
    ..._record(4085, [
      ...Uint8List(8),
      ..._le(cycle ? edit : 0),
      ..._le(at),
      ..._le(1),
      ..._le(4),
      ..._le(0),
    ]),
  ];
  final user = _record(4086, [
    ..._le(20),
    ..._le(locked ? 0xf3d1c4df : 0xe391c05f),
    ..._le(edit),
    ...Uint8List(12),
  ]);
  const none = 0xffffffff, end = 0xfffffffe;
  final bytes = Uint8List(512 * 5);
  void put(int offset, int value) => bytes.setAll(offset, _le(value));
  put(0, 0xe011cfd0);
  put(4, 0xe11ab1a1);
  put(24, 0x0003003e);
  put(28, 0x0009fffe);
  put(32, 6);
  put(44, 1);
  put(48, 1);
  put(56, 4096);
  put(60, 2);
  put(64, 1);
  put(68, end);
  bytes.fillRange(76, 1024, 255);
  put(76, 0);
  put(512, 0xfffffffd);
  for (var i = 1; i <= 3; i++) {
    put(512 + 4 * i, end);
  }
  void entry(int i, String name, int start, int size) {
    final pos = 1024 + i * 128;
    bytes.setAll(pos, _wide(name));
    bytes[pos + 64] = (name.length + 1) * 2;
    bytes[pos + 66] = i == 0 ? 5 : 2;
    bytes[pos + 67] = 1;
    put(pos + 68, none);
    put(pos + 72, i == 1 ? 2 : none);
    put(pos + 76, i == 0 ? 1 : none);
    put(pos + 116, start);
    put(pos + 120, size);
  }

  entry(0, 'Root Entry', 3, 512);
  entry(1, 'Current User', 0, user.length);
  entry(2, 'PowerPoint Document', 1, stream.length);
  bytes.fillRange(1536, 2048, 255);
  put(1536, end);
  for (var i = 1; i <= 7; i++) {
    put(1536 + i * 4, i == 7 ? end : i + 1);
  }
  bytes.setAll(2048, user);
  bytes.setAll(2112, stream);
  return bytes;
}

Matcher _issue(String message) =>
    throwsA(isA<ReadIssue>().having((e) => e.message, 'message', message));

void main() {
  test(
    'PPTX uses slide order, joins runs, reads tables and embedded images',
    () {
      final slides = parseDocument(_pptx(), 'pptx').slides;
      expect(slides, hasLength(2));
      expect(slides.first.title, '팀 소개');
      expect(slides.first.lines, ['첫째', '발표 & 시연', '인원  |  3명']);
      expect(slides.first.images.single, orderedEquals(_pixel));
      expect(slides.last.lines, isEmpty);
    },
  );
  test(
    'PPTX rejects external slides and skips oversized bitmap dimensions',
    () {
      expect(
        () => parseDocument(_pptx(external: true), 'pptx'),
        _issue(damaged),
      );
      final huge = Uint8List.fromList(_pixel)..fillRange(16, 24, 255);
      final slide = parseDocument(_pptx(picture: huge), 'pptx').slides.first;
      expect(slide.title, '팀 소개');
      expect(slide.images, isEmpty);
    },
  );
  test(
    'PPT uses persistence order, Unicode and shape text, excluding masters',
    () {
      final slides = parseDocument(_ppt(), 'ppt').slides;
      expect(slides.map((s) => s.title), ['첫 장', '끝']);
      expect(slides.first.lines, ['A', 'B', '도형']);
      expect(slides.last.lines, isEmpty);
    },
  );
  test('PPT stops on encryption and cyclic revision offsets', () {
    expect(() => parseDocument(_ppt(locked: true), 'ppt'), _issue(protected));
    expect(() => parseDocument(_ppt(cycle: true), 'ppt'), _issue(damaged));
  });
}
