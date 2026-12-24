import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'library.dart';
import 'reader.dart';

part 'slide_view.dart';

const _blue = Color(0xFF3954DB);
const _ink = Color(0xFF182443);
const _hint = Color(0xFF596886);
const _mist = Color(0xFFF4F6FB);
const _rule = Color(0xFFE2E7F1);

class Viewer extends StatefulWidget {
  const Viewer({super.key, required this.item, required this.onStar});
  final Entry item;
  final VoidCallback onStar;

  @override
  State<Viewer> createState() => _ViewerState();
}

class _ViewerState extends State<Viewer> {
  late Future<Object> _reading = _open();
  Entry get item => widget.item;
  bool get _quickLook =>
      Platform.isIOS &&
      (item.format == Format.word ||
          item.format == Format.excel ||
          item.format == Format.powerpoint);

  Future<Object> _open() async {
    if (item.format != Format.pdf) {
      return compute(readDocument, item.path);
    }
    final count = await files.invokeMethod<int>('pdf', {'path': item.path});
    if (count == null || count <= 0) throw const ReadIssue(damaged);
    return count;
  }

  Future<void> _action(String name) async {
    try {
      await files.invokeMethod<void>(name, {'path': item.path});
    } catch (e) {
      _alert(messageFor(e));
    }
  }

  void _alert(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _toggle() {
    try {
      widget.onStar();
      setState(() {});
    } catch (_) {
      _alert('즐겨찾기를 저장할 수 없어요.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final star = item.starred;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: _ink,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        titleSpacing: 0,
        toolbarHeight: 68,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              item.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 3),
            Text(
              '${item.extension}  ·  ${item.sizeText}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: _hint),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: star ? '즐겨찾기 해제' : '즐겨찾기 추가',
            icon: Icon(
              star ? Icons.star_rounded : Icons.star_outline_rounded,
              color: star ? const Color(0xFFE99B0E) : _ink,
              size: 27,
            ),
            onPressed: _toggle,
          ),
          IconButton(
            tooltip: '문서 공유',
            icon: Icon(
              Platform.isIOS ? Icons.ios_share : Icons.share_outlined,
              size: 22,
            ),
            onPressed: () => _action('share'),
          ),
          if (_quickLook)
            IconButton(
              tooltip: '원본 보기',
              icon: const Icon(Icons.open_in_new_rounded, size: 21),
              onPressed: () => _action('preview'),
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        top: false,
        child: FutureBuilder<Object>(
          future: _reading,
          builder: (context, state) {
            if (state.connectionState != ConnectionState.done) {
              return const _Busy();
            }
            if (state.hasError) {
              final error = state.error!;
              return _Message(
                text: error is ReadIssue ? error.message : messageFor(error),
                button: _quickLook ? '원본 보기' : '다시 시도',
                onTap: _quickLook
                    ? () => _action('preview')
                    : () => setState(() => _reading = _open()),
              );
            }
            final content = state.requireData;
            if (content is int) return _Pages.pdf(item.path, content);
            final doc = content as Contents;
            if (doc.slides.isNotEmpty) return _Pages.slides(doc.slides);
            if (doc.sheets.isNotEmpty) return _Sheets(doc.sheets);
            return _TextReader(doc.paragraphs, item.format == Format.hangul);
          },
        ),
      ),
    );
  }
}

class _Busy extends StatelessWidget {
  const _Busy();
  @override
  Widget build(BuildContext context) => const Center(
    child: CircularProgressIndicator(
      strokeWidth: 3,
      color: _blue,
      semanticsLabel: '문서 여는 중',
    ),
  );
}

class _Message extends StatelessWidget {
  const _Message({required this.text, this.button, this.onTap});
  final String text;
  final String? button;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.description_outlined, color: _hint, size: 36),
          const SizedBox(height: 14),
          Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(color: _hint, height: 1.6),
          ),
          if (onTap != null) TextButton(onPressed: onTap, child: Text(button!)),
        ],
      ),
    ),
  );
}

class _Pages extends StatefulWidget {
  const _Pages.pdf(this.path, this._count) : slides = null;
  const _Pages.slides(this.slides) : path = null, _count = 0;
  final String? path;
  final List<Slide>? slides;
  final int _count;
  int get count => slides?.length ?? _count;
  @override
  State<_Pages> createState() => _PagesState();
}

class _PagesState extends State<_Pages> {
  double _fontSize = 17;
  bool get _deck => widget.slides != null;
  final _pager = PageController();
  int _page = 0;
  bool _zoomed = false;

  @override
  void dispose() {
    _pager.dispose();
    super.dispose();
  }

  Future<void> _jump() async {
    int? number;
    final target = await showDialog<int>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) {
          final valid =
              number != null && number! >= 1 && number! <= widget.count;
          return AlertDialog(
            title: Text(_deck ? '슬라이드 이동' : '페이지 이동'),
            content: TextField(
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(hintText: '1 ~ ${widget.count}'),
              onChanged: (v) => update(() => number = int.tryParse(v)),
              onSubmitted: (_) {
                if (valid) Navigator.pop(context, number);
              },
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('취소'),
              ),
              FilledButton(
                onPressed: valid ? () => Navigator.pop(context, number) : null,
                child: const Text('이동'),
              ),
            ],
          );
        },
      ),
    );
    if (target != null && mounted) _pager.jumpToPage(target - 1);
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: ColoredBox(
          color: const Color(0xFFE8ECF5),
          child: PageView.builder(
            controller: _pager,
            itemCount: widget.count,
            physics: _zoomed ? const NeverScrollableScrollPhysics() : null,
            onPageChanged: (i) => setState(() {
              _page = i;
              _zoomed = false;
            }),
            itemBuilder: (context, i) => _deck
                ? _SlidePage(
                    slide: widget.slides![i],
                    number: i + 1,
                    size: _fontSize,
                  )
                : _PdfPage(
                    path: widget.path!,
                    index: i,
                    onZoom: (isZoomed) {
                      if (mounted && i == _page && isZoomed != _zoomed) {
                        setState(() => _zoomed = isZoomed);
                      }
                    },
                  ),
          ),
        ),
      ),
      Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          IconButton(
            tooltip: _deck ? '이전 슬라이드' : '이전 페이지',
            icon: const Icon(Icons.chevron_left_rounded),
            onPressed: _page == 0 ? null : () => _pager.jumpToPage(_page - 1),
          ),
          TextButton(
            onPressed: _jump,
            child: Text(
              '${_page + 1}  /  ${widget.count}',
              semanticsLabel: '총 ${widget.count}쪽 중 ${_page + 1}쪽, 페이지 이동',
            ),
          ),
          IconButton(
            tooltip: _deck ? '다음 슬라이드' : '다음 페이지',
            icon: const Icon(Icons.chevron_right_rounded),
            onPressed: _page >= widget.count - 1
                ? null
                : () => _pager.jumpToPage(_page + 1),
          ),
          if (_deck) ...[
            const SizedBox(height: 20, child: VerticalDivider()),
            IconButton(
              tooltip: '글자 작게',
              onPressed: _fontSize > 13
                  ? () => setState(() => _fontSize -= 2)
                  : null,
              icon: const Icon(Icons.text_decrease_rounded),
            ),
            IconButton(
              tooltip: '글자 크게',
              onPressed: _fontSize < 29
                  ? () => setState(() => _fontSize += 2)
                  : null,
              icon: const Icon(Icons.text_increase_rounded),
            ),
          ],
        ],
      ),
    ],
  );
}

class _PdfPage extends StatefulWidget {
  const _PdfPage({
    required this.path,
    required this.index,
    required this.onZoom,
  });
  final String path;
  final int index;
  final ValueChanged<bool> onZoom;
  @override
  State<_PdfPage> createState() => _PdfPageState();
}

class _PdfPageState extends State<_PdfPage> {
  final _zoom = TransformationController();
  late Future<Uint8List?> _image = _render();
  Offset _focus = Offset.zero;
  bool _enlarged = false;

  Future<Uint8List?> _render() => files.invokeMethod<Uint8List>('pdf', {
    'path': widget.path,
    'page': widget.index,
    'width': 1650,
  });

  @override
  void initState() {
    super.initState();
    _zoom.addListener(_changed);
  }

  void _changed() {
    final zoomed = _zoom.value.getMaxScaleOnAxis() > 1.01;
    if (_enlarged == zoomed) return;
    _enlarged = zoomed;
    widget.onZoom(zoomed);
  }

  @override
  void dispose() {
    _zoom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: _image,
    builder: (context, frame) {
      if (frame.connectionState != ConnectionState.done) return const _Busy();
      if (!frame.hasData) {
        return _Message(
          text: '페이지를 표시할 수 없어요.',
          button: '다시 시도',
          onTap: () => setState(() => _image = _render()),
        );
      }
      return GestureDetector(
        onDoubleTapDown: (tap) => _focus = tap.localPosition,
        onDoubleTap: () {
          _zoom.value = _enlarged
              ? Matrix4.identity()
              : (Matrix4.identity()
                  ..setEntry(0, 0, 2)
                  ..setEntry(1, 1, 2)
                  ..setEntry(0, 3, -_focus.dx)
                  ..setEntry(1, 3, -_focus.dy));
        },
        child: InteractiveViewer(
          transformationController: _zoom,
          maxScale: 5,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Image.memory(
              frame.data!,
              fit: BoxFit.contain,
              semanticLabel: '${widget.index + 1}쪽',
            ),
          ),
        ),
      );
    },
  );
}

class _TextReader extends StatefulWidget {
  const _TextReader(this.paragraphs, this.hangul);
  final List<Paragraph> paragraphs;
  final bool hangul;
  @override
  State<_TextReader> createState() => _TextReaderState();
}

class _TextReaderState extends State<_TextReader> {
  double _size = 17;
  bool _search = false;
  RegExp? _pattern;
  late List<Paragraph> _visible = widget.paragraphs;
  final _scroll = ScrollController();

  void _filter(String value) {
    final q = value.trim();
    final pattern = q.isEmpty
        ? null
        : RegExp(RegExp.escape(q), caseSensitive: false);
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _pattern = pattern;
      _visible = pattern == null
          ? widget.paragraphs
          : widget.paragraphs.where((p) => pattern.hasMatch(p.text)).toList();
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  TextSpan _paragraph(Paragraph p) {
    final style = TextStyle(
      color: _ink,
      height: p.heading ? 1.5 : 1.8,
      fontSize: _size + (p.heading ? 4 : 0),
      fontWeight: p.heading ? FontWeight.w700 : FontWeight.w400,
    );
    final pattern = _pattern;
    if (pattern == null) return TextSpan(text: p.text, style: style);
    final parts = <TextSpan>[];
    int start = 0;
    for (final match in pattern.allMatches(p.text)) {
      if (match.start > start) {
        parts.add(TextSpan(text: p.text.substring(start, match.start)));
      }
      parts.add(
        TextSpan(
          text: match.group(0),
          style: const TextStyle(backgroundColor: Color(0xFFFFE498)),
        ),
      );
      start = match.end;
    }
    parts.add(TextSpan(text: p.text.substring(start)));
    return TextSpan(style: style, children: parts);
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      ColoredBox(
        color: _mist,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              if (_search) ...[
                Expanded(
                  child: TextField(
                    autofocus: true,
                    onChanged: _filter,
                    textInputAction: TextInputAction.search,
                    decoration: const InputDecoration(
                      hintText: '본문에서 찾기',
                      border: InputBorder.none,
                    ),
                  ),
                ),
                if (_pattern != null)
                  Text(
                    '${_visible.length}개 문단',
                    style: const TextStyle(fontSize: 12, color: _hint),
                  ),
                IconButton(
                  tooltip: '검색 닫기',
                  onPressed: () {
                    _search = false;
                    _filter('');
                  },
                  icon: const Icon(Icons.close_rounded),
                ),
              ] else ...[
                const SizedBox(width: 6),
                const Expanded(
                  child: Text(
                    '본문 보기',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: _hint,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '글자 작게',
                  icon: const Icon(Icons.text_decrease_rounded, size: 21),
                  onPressed: _size <= 13
                      ? null
                      : () => setState(() => _size -= 2),
                ),
                IconButton(
                  tooltip: '글자 크게',
                  icon: const Icon(Icons.text_increase_rounded, size: 21),
                  onPressed: _size >= 31
                      ? null
                      : () => setState(() => _size += 2),
                ),
                IconButton(
                  tooltip: '본문에서 찾기',
                  onPressed: () => setState(() => _search = true),
                  icon: const Icon(Icons.search_rounded, color: _blue),
                ),
              ],
            ],
          ),
        ),
      ),
      Expanded(
        child: _visible.isEmpty
            ? const _Message(text: '검색한 내용이 없어요.')
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: Scrollbar(
                    controller: _scroll,
                    child: ListView.builder(
                      padding: const EdgeInsets.fromLTRB(22, 22, 22, 40),
                      controller: _scroll,
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      itemCount: _visible.length + 1,
                      itemBuilder: (context, i) {
                        if (i == _visible.length) {
                          return Padding(
                            padding: const EdgeInsets.only(top: 16),
                            child: Text(
                              '그림과 표 서식은 생략될 수 있어요.${widget.hangul ? '\n$notice' : ''}',
                              style: const TextStyle(
                                fontSize: 12,
                                height: 1.6,
                                color: _hint,
                              ),
                            ),
                          );
                        }
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: SelectableText.rich(_paragraph(_visible[i])),
                        );
                      },
                    ),
                  ),
                ),
              ),
      ),
    ],
  );
}

class _Sheets extends StatefulWidget {
  const _Sheets(this.sheets);
  final List<Sheet> sheets;
  @override
  State<_Sheets> createState() => _SheetsState();
}

class _SheetsState extends State<_Sheets> {
  int _index = 0;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      DecoratedBox(
        decoration: const BoxDecoration(
          color: _mist,
          border: Border(bottom: BorderSide(color: _rule)),
        ),
        child: SizedBox(
          height: 52,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 12),
            itemCount: widget.sheets.length,
            separatorBuilder: (_, _) => const SizedBox(width: 4),
            itemBuilder: (context, i) {
              final selected = _index == i;
              return Semantics(
                selected: selected,
                child: TextButton(
                  style: TextButton.styleFrom(
                    backgroundColor: selected ? _blue : Colors.transparent,
                    foregroundColor: selected ? Colors.white : _hint,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                  ),
                  onPressed: () => setState(() => _index = i),
                  child: Text(widget.sheets[i].title),
                ),
              );
            },
          ),
        ),
      ),
      Expanded(
        child: _Grid(key: ValueKey(_index), sheet: widget.sheets[_index]),
      ),
      const Divider(color: _rule, height: 1),
      const Padding(
        padding: EdgeInsets.all(12),
        child: Text(
          '셀을 누르면 전체 값을 볼 수 있어요.',
          style: TextStyle(color: _hint, fontSize: 13),
        ),
      ),
    ],
  );
}

class _Grid extends StatefulWidget {
  const _Grid({super.key, required this.sheet});
  final Sheet sheet;
  @override
  State<_Grid> createState() => _GridState();
}

class _GridState extends State<_Grid> {
  final _horizontal = ScrollController(keepScrollOffset: false);
  final _vertical = ScrollController(keepScrollOffset: false);
  late final List<int> _rows = widget.sheet.cells.keys.toList()..sort();
  static const _gutter = 64.0;
  static const _width = 134.0;
  int _first = 0;

  @override
  void initState() {
    super.initState();
    // The horizontal scroll extent includes all columns. Build only the columns
    // intersecting the viewport, even if the last populated cell is XFD1.
    _horizontal.addListener(() {
      final start = math.max(0, (_horizontal.offset - _gutter) ~/ _width);
      if (start != _first) setState(() => _first = start);
    });
  }

  @override
  void dispose() {
    _vertical.dispose();
    _horizontal.dispose();
    super.dispose();
  }

  void _showCell(int row, int col, String value) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${widget.sheet.title}  ·  ${columnName(col)}$row',
                style: const TextStyle(
                  color: _blue,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 14),
              SelectableText(
                value,
                style: const TextStyle(fontSize: 18, height: 1.6, color: _ink),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cell(int? row, int col) {
    final header = row == null || col < 0;
    final text = row == null
        ? (col < 0 ? '' : columnName(col))
        : col < 0
        ? '$row'
        : (widget.sheet.cells[row]?[col] ?? '');
    final numeric = !header && double.tryParse(text) != null;
    return Container(
      width: col < 0 ? _gutter : _width,
      alignment: header
          ? Alignment.center
          : numeric
          ? Alignment.centerRight
          : Alignment.centerLeft,
      padding: EdgeInsets.symmetric(horizontal: header ? 4 : 10),
      decoration: BoxDecoration(
        color: header ? _mist : Colors.white,
        border: const Border(
          right: BorderSide(color: _rule),
          bottom: BorderSide(color: _rule),
        ),
      ),
      child: Text(
        text,
        overflow: TextOverflow.ellipsis,
        maxLines: 1,
        style: TextStyle(
          color: header ? _hint : _ink,
          fontSize: header ? 12 : 14,
          fontWeight: header ? FontWeight.w600 : FontWeight.w400,
        ),
      ),
    );
  }

  Widget _row(int? row, int last) {
    final cells = widget.sheet.cells[row];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _cell(row, -1),
        SizedBox(width: _width * _first),
        for (int c = _first; c < last; c++)
          if (row != null && cells?[c] != null)
            GestureDetector(
              onTap: () => _showCell(row, c, cells![c]!),
              child: _cell(row, c),
            )
          else
            _cell(row, c),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_rows.isEmpty) return const _Message(text: '비어 있는 시트예요.');
    return LayoutBuilder(
      builder: (context, box) {
        final columns = widget.sheet.columns;
        final width = math.max(box.maxWidth, _gutter + _width * columns);
        final last = math.min(
          columns,
          _first + (box.maxWidth / _width).ceil() + 2,
        );
        return Scrollbar(
          controller: _horizontal,
          notificationPredicate: (n) => n.metrics.axis == Axis.horizontal,
          child: SingleChildScrollView(
            controller: _horizontal,
            scrollDirection: Axis.horizontal,
            physics: const ClampingScrollPhysics(),
            child: SizedBox(
              width: width,
              child: Column(
                children: [
                  SizedBox(height: 34, child: _row(null, last)),
                  Expanded(
                    child: ListView.builder(
                      controller: _vertical,
                      itemCount: _rows.length,
                      itemExtent: 46,
                      itemBuilder: (context, i) => _row(_rows[i], last),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
