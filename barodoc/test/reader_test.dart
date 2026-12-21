import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart' show Archive, ArchiveFile, ZipEncoder;
import 'package:barodoc/reader.dart';
import 'package:flutter_test/flutter_test.dart';

// Keep only the parts the reader consumes. No network or sample files needed.
Uint8List _zip(Map<String, String> files, {bool compress = true}) {
  final archive = Archive();
  for (final entry in files.entries) {
    final bytes = utf8.encode(entry.value);
    archive.addFile(
      ArchiveFile(entry.key, bytes.length, bytes)..compress = compress,
    );
  }
  return Uint8List.fromList(ZipEncoder().encode(archive)!);
}

Matcher _issue(String message) =>
    throwsA(isA<ReadIssue>().having((e) => e.message, 'message', message));

Uint8List _workbook({bool date1904 = false}) => _zip({
  'xl/workbook.xml':
      '''
    <workbook xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
      <workbookPr date1904="$date1904"/>
      <sheets>
        <sheet name="일정" r:id="rId3" sheetId="7"/>
        <sheet name="내부" r:id="rId8" sheetId="2" state="hidden"/>
        <sheet name="빈 시트" r:id="rId9" sheetId="1"/>
      </sheets>
    </workbook>''',
  'xl/_rels/workbook.xml.rels': '''
    <Relationships>
      <Relationship Id="rId8" Target="worksheets/sheet2.xml"/>
      <Relationship Id="rId9" Target="/xl/worksheets/sheet1.xml"/>
      <Relationship Id="rId3" Target="worksheets/sheet7.xml"/>
    </Relationships>''',
  'xl/sharedStrings.xml': '''
    <sst><si><r><t>서울</t></r><r><t>역</t></r><rPh><t>발음</t></rPh></si></sst>''',
  'xl/styles.xml': '''
    <styleSheet>
      <numFmts><numFmt numFmtId="164" formatCode="yyyy-mm-dd hh:mm:ss"/></numFmts>
      <cellXfs><xf numFmtId="0"/><xf numFmtId="164"/><xf numFmtId="10"/></cellXfs>
    </styleSheet>''',
  'xl/worksheets/sheet7.xml': '''
    <worksheet><sheetData>
      <row r="1">
        <c r="A1" t="s"><v>0</v></c><c r="B1"/>
        <c r="C1" t="inlineStr"><is><t>약속</t></is></c>
        <c r="AA1" t="b"><v>1</v></c>
      </row>
      <row r="2" hidden="1"><c r="A2"><v>9</v></c></row>
      <row r="5">
        <c r="A5" s="1"><v>61.5</v></c>
        <c r="B5" s="2"><v>0.125</v></c>
        <c r="C5"><v>0</v></c>
        <c r="D5"><f>1+2</f><v>3</v></c>
        <c r="E5"><f>SUM(C5:D5)</f></c>
      </row>
    </sheetData></worksheet>''',
  'xl/worksheets/sheet1.xml': '<worksheet><sheetData/></worksheet>',
  'xl/worksheets/sheet2.xml':
      '<worksheet><sheetData><row><c><v>7</v></c></row></sheetData></worksheet>',
});

// A miniature CFB container with a FileHeader and one BodyText/Section0
// stream in the mini stream. The paragraph uses the HWP 5 text record tag.
Uint8List _hwp({bool compressed = true, bool locked = false}) {
  const none = 0xffffffff, end = 0xfffffffe;
  final bytes = Uint8List(5 * 512);
  final data = ByteData.sublistView(bytes);
  void word(int offset, int value) =>
      data.setUint16(offset, value, Endian.little);
  void dword(int offset, int value) =>
      data.setUint32(offset, value, Endian.little);

  // Header, FAT, directory, mini FAT and mini stream.
  dword(0, 0xe011cfd0);
  dword(4, 0xe11ab1a1);
  word(24, 0x3e);
  word(26, 3);
  word(28, 0xfffe);
  word(30, 9);
  word(32, 6);
  dword(44, 1);
  dword(48, 1);
  dword(56, 4096);
  dword(60, 2);
  dword(64, 1);
  dword(68, end);
  bytes.fillRange(76, 1024, 0xff);
  dword(76, 0);
  dword(512, 0xfffffffd);
  for (var i = 1; i <= 3; i++) {
    dword(512 + i * 4, end);
  }
  bytes.fillRange(1536, 2048, 0xff);
  dword(1536, 1);
  dword(1540, 2);
  dword(1544, 3);
  dword(1548, end);
  dword(1552, end);

  void entry(
    int index,
    String name,
    int type, {
    int left = none,
    int child = none,
    int start = 0,
    int length = 0,
  }) {
    final p = 1024 + 128 * index;
    for (var i = 0; i < name.length; i++) {
      word(p + i * 2, name.codeUnitAt(i));
    }
    word(p + 64, (name.length + 1) * 2);
    bytes[p + 66] = type;
    bytes[p + 67] = index == 2 ? 0 : 1;
    dword(p + 68, left);
    dword(p + 72, none);
    dword(p + 76, child);
    dword(p + 116, start);
    dword(p + 120, length);
  }

  entry(0, 'Root Entry', 5, child: 1, start: 3, length: 320);
  entry(1, 'FileHeader', 2, left: 2, length: 256);
  entry(2, 'BodyText', 1, child: 3);
  bytes.setAll(2048, ascii.encode('HWP Document File'));
  bytes[2048 + 35] = 5;
  dword(2048 + 36, (compressed ? 1 : 0) | (locked ? 2 : 0));

  final text = '한글 문서\r'.codeUnits;
  final record = ByteData(4 + 2 * text.length);
  record.setUint32(0, 67 | ((2 * text.length) << 20), Endian.little);
  for (var i = 0; i < text.length; i++) {
    record.setUint16(4 + 2 * i, text[i], Endian.little);
  }
  final raw = record.buffer.asUint8List();
  final body = compressed ? ZLibEncoder(raw: true).convert(raw) : raw;
  entry(3, 'Section0', 2, start: 4, length: body.length);
  bytes.setAll(2048 + 256, body);
  return bytes;
}

void main() {
  test('DOCX combines runs, marks headings, and reads cells once', () {
    final doc = parseDocument(
      _zip({
        'word/document.xml': '''
        <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
          <w:body>
            <w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr>
              <w:r><w:t>서울</w:t></w:r><w:r><w:t> 산책</w:t></w:r>
            </w:p>
            <w:tbl><w:tr><w:tc><w:p>
              <w:del><w:r><w:t>이전 장소</w:t></w:r></w:del>
              <w:r><w:t>공원 &amp; 숲</w:t><w:br/><w:t>10시</w:t></w:r>
            </w:p></w:tc></w:tr></w:tbl>
          </w:body>
        </w:document>''',
      }),
      'docx',
    );
    expect(doc.paragraphs.map((p) => p.text), ['서울 산책', '공원 & 숲\n10시']);
    expect(doc.paragraphs.map((p) => p.heading), [true, false]);
  });

  test('HWPX sorts sections by number and preserves line breaks', () {
    String section(String body) =>
        '''
      <hs:sec xmlns:hs="http://www.hancom.co.kr/hwpml/2011/section"
              xmlns:hp="http://www.hancom.co.kr/hwpml/2011/paragraph">
        <hp:p><hp:run><hp:t>$body</hp:t></hp:run></hp:p>
      </hs:sec>''';
    final files = {
      'Contents/section10.xml': section('끝'),
      'Contents/section0.xml': section('한글<hp:lineBreak/>문서'),
      'Contents/section2.xml': section('둘<hp:nbSpace/>셋'),
      'Contents/header.xml': section('제외'),
    };
    final result = parseDocument(_zip(files, compress: false), 'hwpx');
    expect(result.paragraphs.map((p) => p.text), ['한글\n문서', '둘 셋', '끝']);
  });

  for (final compressed in [true, false]) {
    test('HWP 5 reads a mini stream, compressed=$compressed', () {
      final result = parseDocument(_hwp(compressed: compressed), 'hwp');
      expect(result.paragraphs.single.text, '한글 문서');
    });
  }

  test('XLSX resolves part relationships and keeps sparse coordinates', () {
    final sheets = parseDocument(_workbook(), 'xlsx').sheets;
    expect(sheets.map((s) => s.title), ['일정', '빈 시트']);
    expect(sheets.last.cells, isEmpty);
    final sheet = sheets.first;
    expect(sheet.columns, 27);
    expect(columnName(26), 'AA');
    expect(sheet.count, 8);
    expect(sheet.cells.keys, [1, 5]);
    expect(sheet.cells[1], {0: '서울역', 2: '약속', 26: 'TRUE'});
    expect(sheet.cells[5], {
      0: '1900-03-01 12:00:00',
      1: '12.50%',
      2: '0',
      3: '3',
      4: '=SUM(C5:D5)',
    });
  });

  test('XLSX respects the 1904 date system', () {
    final result = parseDocument(_workbook(date1904: true), 'xlsx');
    expect(result.sheets.first.cells[5]![0], '1904-03-02 12:00:00');
  });

  test('Locked HWP and OLE-wrapped OOXML report protected content', () {
    expect(() => parseDocument(_hwp(locked: true), 'hwp'), _issue(protected));
    expect(() => parseDocument(_hwp(), 'docx'), _issue(protected));
  });

  test('Missing parts, malformed inputs and empty body are distinguished', () {
    final blank = _zip({'word/document.xml': '<document><p/></document>'});
    expect(() => parseDocument(blank, 'docx'), _issue(noText));
    expect(() => parseDocument(blank, 'hwpx'), _issue(damaged));
    expect(() => parseDocument(Uint8List(30), 'xls'), _issue(damaged));
    expect(() => parseDocument(Uint8List(30), 'doc'), _issue(damaged));
    final bad = _zip({'word/document.xml': '<document><p></document>'});
    expect(() => parseDocument(bad, 'docx'), _issue(damaged));
  });
}
