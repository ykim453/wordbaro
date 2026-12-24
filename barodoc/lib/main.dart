import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'library.dart';
import 'reader.dart';
import 'viewer.dart';

const ink = Color(0xff182443),
    blue = Color(0xff3954db),
    muted = Color(0xff67728b);
const page = Color(0xfff5f7fc);
void main() => runApp(const WordBaro());

class WordBaro extends StatelessWidget {
  const WordBaro({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: '워드바로',
    debugShowCheckedModeBanner: false,
    locale: const Locale('ko'),
    supportedLocales: const [Locale('ko'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: page,
      colorScheme: ColorScheme.fromSeed(
        seedColor: blue,
      ).copyWith(primary: blue, surface: Colors.white, onSurface: ink),
      iconTheme: const IconThemeData(color: ink),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
      ),
      appBarTheme: const AppBarTheme(
        centerTitle: false,
        backgroundColor: Colors.white,
        foregroundColor: ink,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle: SystemUiOverlayStyle.dark,
      ),
    ),
    home: const LibraryHome(),
  );
}

class LibraryHome extends StatefulWidget {
  const LibraryHome({super.key});
  @override
  State<LibraryHome> createState() => _LibraryHomeState();
}

class _LibraryHomeState extends State<LibraryHome> {
  final _ready = Completer<Library>();
  final _search = TextEditingController();
  final _scroll = ScrollController();
  List<Entry> items = [];
  Format? filter;
  bool stars = false, searching = false, loading = false, broken = false;
  bool _starting = true;
  Future<void> queue = Future.value();

  @override
  void initState() {
    super.initState();
    files.setMethodCallHandler((call) async {
      if (call.method == 'incoming') {
        enqueue(
          () => _import(
            Map<String, dynamic>.from(call.arguments),
            external: true,
          ),
        );
      } else if (call.method == 'failed') {
        if (mounted) setState(() => _starting = false);
        message(call.arguments.toString());
      }
    });
    _start();
  }

  Future<void> _start() async {
    try {
      final launch = await files.invokeMethod<Object>('start');
      final dir = launch is Map ? launch['directory'] : launch;
      if (dir is! String) throw const FileSystemException();
      final lib = Library(dir);
      final list = lib.list();
      _ready.complete(lib);
      if (mounted) {
        setState(() {
          items = list;
          _starting = launch is Map && launch['opening'] == true;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _starting = false;
          broken = true;
        });
      }
    }
  }

  @override
  void dispose() {
    files.setMethodCallHandler(null);
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  void enqueue(Future<void> Function() operation) {
    queue = queue.then((_) async {
      if (!mounted || broken) return;
      setState(() => loading = true);
      try {
        await operation();
      } catch (e) {
        message(messageFor(e));
      } finally {
        if (mounted) {
          setState(() {
            loading = false;
            _starting = false;
          });
        }
      }
    });
  }

  Future<void> pick() async {
    final data = await files.invokeMapMethod<String, dynamic>('pick');
    if (data != null) await _import(data);
  }

  Future<void> _import(
    Map<String, dynamic> data, {
    bool external = false,
  }) async {
    final library = await _ready.future;
    final entry = await library.add(data['path'], data['name']);
    if (!mounted) return;
    setState(() {
      _search.clear();
      searching = false;
      stars = false;
      filter = null;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    showEntry(entry, external: external);
  }

  Future<void> example() async {
    final bytes = await rootBundle.load('assets/examples/guide.pdf');
    final tmp = File(
      '${Directory.systemTemp.path}/example-${DateTime.now().microsecondsSinceEpoch}.pdf',
    );
    await tmp.writeAsBytes(
      bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
    );
    await _import({'path': tmp.path, 'name': '워드바로 사용 안내.pdf'});
  }

  void star(Entry e) {
    try {
      setState(e.star);
    } catch (_) {
      message('즐겨찾기를 저장할 수 없어요.');
    }
  }

  void showEntry(Entry e, {bool external = false}) {
    if (!File(e.path).existsSync()) {
      message('문서를 다시 선택해 주세요.');
      return;
    }
    try {
      e.touch();
    } catch (_) {
      message('최근 기록을 저장할 수 없어요.');
    }
    setState(() {
      items.removeWhere((x) => e.path == x.path);
      items.insert(0, e);
    });
    final nav = Navigator.of(context);
    final viewer = Viewer(item: e, onStar: () => star(e));
    if (external) {
      // A document selected in a messenger goes straight to the reader.
      // Replace any previous viewer or modal without flashing the library.
      nav.pushAndRemoveUntil<void>(
        PageRouteBuilder<void>(
          transitionDuration: Duration.zero,
          reverseTransitionDuration: Duration.zero,
          pageBuilder: (_, animation, secondary) => viewer,
        ),
        (route) => route.isFirst,
      );
    } else {
      nav.popUntil((r) => r.isFirst);
      nav.push(MaterialPageRoute<void>(builder: (_) => viewer));
    }
  }

  Future<void> options(Entry e) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: BadgeFile(e.format),
              title: Text(e.name, maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text(e.sizeText),
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.ios_share_rounded),
              title: const Text('공유하기'),
              onTap: () => Navigator.pop(c, 'share'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline, color: Colors.red),
              title: const Text('앱에서 사본 삭제'),
              subtitle: const Text('원본 파일은 그대로 남아요.'),
              onTap: () => Navigator.pop(c, 'delete'),
            ),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (action == 'share') {
      try {
        await files.invokeMethod('share', {'path': e.path});
      } catch (error) {
        message(messageFor(error));
      }
    }
    if (action == 'delete' && mounted) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('사본을 삭제할까요?'),
          content: Text('${e.name}\n\n휴대폰에 있는 원본은 유지돼요.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('삭제'),
            ),
          ],
        ),
      );
      if (ok == true) {
        final library = await _ready.future;
        try {
          library.remove(e);
          if (mounted) setState(() => items.remove(e));
        } catch (_) {
          message('사본을 삭제하지 못했어요.');
        }
      }
    }
  }

  void help() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 26),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                '워드바로 사용법',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
              ),
              for (final pair in const [
                [
                  '문서 열기',
                  '카카오톡에서 첨부파일을 내려받고 열기 또는 공유 메뉴에서 워드바로를 선택하세요. 목록에 없으면 기기에 저장한 뒤 여기서 파일 선택을 누르세요.',
                ],
                [
                  '읽을 수 있는 파일',
                  'PDF는 페이지를 넘기고 확대할 수 있어요. 한글(HWP 5.x, HWPX)과 Word(DOC, DOCX)는 본문을, Excel(XLS, XLSX)은 저장된 셀 값을 보여줘요. PowerPoint(PPT, PPTX)는 슬라이드별로 글을 읽고 옆으로 넘길 수 있어요.',
                ],
                [
                  '미리보기 범위',
                  'PDF는 100MB, 다른 문서는 40MB까지 미리 볼 수 있어요. 복잡한 표와 글꼴, 그림, 수식은 원본과 다르거나 빠질 수 있어요. 암호가 걸린 문서는 지원하지 않아요.',
                ],
                [
                  '사본과 개인정보',
                  '선택한 파일의 사본을 앱에 보관해요. 원본이 바뀌면 다시 선택하세요. 최근 문서의 더보기에서 사본을 지울 수 있어요. 공유하기를 누를 때만 선택한 앱에 전달해요.',
                ],
              ]) ...[
                const SizedBox(height: 18),
                Text(
                  pair[0],
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  pair[1],
                  style: const TextStyle(color: muted, height: 1.55),
                ),
              ],
              const SizedBox(height: 20),
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.pop(c);
                  enqueue(example);
                },
                icon: const Icon(Icons.menu_book_rounded),
                label: const Text('예시 PDF 열기'),
              ),
              const Divider(height: 30),
              const Text(notice, style: TextStyle(fontSize: 12, color: muted)),
              TextButton(
                onPressed: () => showLicensePage(
                  context: c,
                  applicationName: '워드바로',
                  applicationVersion: '1.0.0',
                ),
                child: const Text('오픈소스 라이선스'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_starting) {
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(
            strokeWidth: 3,
            semanticsLabel: '문서 여는 중',
          ),
        ),
      );
    }
    final query = _search.text.trim().toLowerCase();
    final visible = items
        .where(
          (e) =>
              (!stars || e.starred) &&
              (filter == null || e.format == filter) &&
              e.name.toLowerCase().contains(query),
        )
        .toList();
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 10, 10, 10),
                    child: Row(
                      children: [
                        if (!searching) ...[
                          const Brand(),
                          const SizedBox(width: 9),
                          const Expanded(
                            child: Text(
                              '워드바로',
                              style: TextStyle(
                                fontSize: 23,
                                letterSpacing: -1.1,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: '문서 검색',
                            onPressed: () => setState(() => searching = true),
                            icon: const Icon(Icons.search_rounded, size: 27),
                          ),
                          IconButton(
                            tooltip: '사용법',
                            onPressed: help,
                            icon: const Icon(
                              Icons.help_outline_rounded,
                              size: 24,
                            ),
                          ),
                        ] else ...[
                          Expanded(
                            child: TextField(
                              controller: _search,
                              autofocus: true,
                              onChanged: (_) => setState(() {}),
                              decoration: const InputDecoration(
                                hintText: '문서 이름 검색',
                                prefixIcon: Icon(Icons.search_rounded),
                                border: InputBorder.none,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () => setState(() {
                              searching = false;
                              _search.clear();
                            }),
                            child: const Text('취소'),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (loading) const LinearProgressIndicator(minHeight: 2),
                  if (broken)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('저장 공간을 확인하고 앱을 다시 시작해 주세요.'),
                    ),
                  Expanded(
                    child: CustomScrollView(
                      controller: _scroll,
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      slivers: [
                        SliverPadding(
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          sliver: SliverToBoxAdapter(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (!searching) ...[
                                  OpenBanner(
                                    onTap: loading || broken
                                        ? null
                                        : () => enqueue(pick),
                                  ),
                                  const SizedBox(height: 24),
                                ],
                                Row(
                                  children: [
                                    for (final pair in [
                                      (false, '최근 문서'),
                                      (true, '즐겨찾기'),
                                    ])
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          right: 18,
                                        ),
                                        child: Semantics(
                                          selected: stars == pair.$1,
                                          button: true,
                                          child: InkWell(
                                            onTap: () =>
                                                setState(() => stars = pair.$1),
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    vertical: 10,
                                                  ),
                                              child: Text(
                                                pair.$2,
                                                style: TextStyle(
                                                  fontWeight: FontWeight.w800,
                                                  letterSpacing: -.6,
                                                  fontSize: 18,
                                                  color: pair.$1 == stars
                                                      ? ink
                                                      : const Color(0xff8792a8),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    const Spacer(),
                                    Text(
                                      '${visible.length}개',
                                      style: const TextStyle(
                                        color: muted,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                                SizedBox(
                                  height: 54,
                                  child: ListView(
                                    scrollDirection: Axis.horizontal,
                                    children: [
                                      for (final fmt in <Format?>[
                                        null,
                                        ...Format.values,
                                      ])
                                        Center(
                                          child: Padding(
                                            padding: const EdgeInsets.only(
                                              right: 5,
                                            ),
                                            child: ChoiceChip(
                                              label: Text(
                                                fmt == Format.powerpoint
                                                    ? 'PPT'
                                                    : fmt?.label ?? '전체',
                                              ),
                                              selected: fmt == filter,
                                              showCheckmark: false,
                                              side: BorderSide(
                                                color: fmt == filter
                                                    ? ink
                                                    : const Color(0xffe1e5ef),
                                              ),
                                              shape: const StadiumBorder(),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 2,
                                                  ),
                                              backgroundColor: Colors.white,
                                              selectedColor: ink,
                                              labelStyle: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600,
                                                color: fmt == filter
                                                    ? Colors.white
                                                    : muted,
                                              ),
                                              onSelected: (selected) =>
                                                  setState(
                                                    () => filter = selected
                                                        ? fmt
                                                        : null,
                                                  ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 10),
                              ],
                            ),
                          ),
                        ),
                        if (visible.isEmpty)
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                              ),
                              child: empty(query),
                            ),
                          )
                        else
                          SliverPadding(
                            padding: const EdgeInsets.fromLTRB(20, 0, 20, 30),
                            sliver: SliverList.builder(
                              itemCount: visible.length,
                              itemBuilder: (context, i) {
                                final e = visible[i];
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: Material(
                                    borderRadius: BorderRadius.circular(18),
                                    clipBehavior: Clip.antiAlias,
                                    color: Colors.white,
                                    child: InkWell(
                                      onTap: () => showEntry(e),
                                      onLongPress: () => options(e),
                                      child: Padding(
                                        padding: const EdgeInsets.fromLTRB(
                                          14,
                                          16,
                                          0,
                                          16,
                                        ),
                                        child: Row(
                                          children: [
                                            BadgeFile(e.format),
                                            const SizedBox(width: 12),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    e.name,
                                                    maxLines: 2,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      fontSize: 15,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 6),
                                                  Text(
                                                    '${shortDate(e.opened)}  ·  ${e.sizeText}',
                                                    style: const TextStyle(
                                                      color: muted,
                                                      fontSize: 12,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            IconButton(
                                              tooltip: e.starred
                                                  ? '즐겨찾기 해제'
                                                  : '즐겨찾기 추가',
                                              onPressed: () => star(e),
                                              icon: Icon(
                                                e.starred
                                                    ? Icons.star_rounded
                                                    : Icons.star_border_rounded,
                                                color: e.starred
                                                    ? const Color(0xfff7a91c)
                                                    : const Color(0xff939db2),
                                                size: 25,
                                              ),
                                            ),
                                            IconButton(
                                              tooltip: '더보기',
                                              onPressed: () => options(e),
                                              icon: const Icon(
                                                Icons.more_vert_rounded,
                                                color: muted,
                                                size: 21,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String shortDate(DateTime d) {
    final today = DateUtils.dateOnly(DateTime.now());
    if (DateUtils.isSameDay(d, today)) {
      return '오늘 ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    }
    if (DateUtils.isSameDay(d, today.subtract(const Duration(days: 1)))) {
      return '어제';
    }
    return '${d.year}.${d.month}.${d.day}';
  }

  Widget empty(String query) {
    final first = items.isEmpty && filter == null && !stars && query.isEmpty;
    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 30, horizontal: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(22),
          ),
          child: Column(
            children: [
              Icon(
                query.isNotEmpty
                    ? Icons.search_off_rounded
                    : stars
                    ? Icons.star_outline_rounded
                    : Icons.folder_copy_rounded,
                size: 43,
                color: const Color(0xff9cace1),
              ),
              const SizedBox(height: 13),
              Text(
                query.isNotEmpty
                    ? '검색 결과가 없어요'
                    : stars
                    ? '즐겨찾는 문서가 없어요'
                    : filter != null
                    ? '${filter!.label} 문서가 없어요'
                    : '최근 문서가 없어요',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                query.isNotEmpty
                    ? '검색어와 파일 형식을 확인해 보세요.'
                    : stars
                    ? '문서 옆의 별을 누르면 여기에 모여요.'
                    : '열어 본 문서의 사본이 여기에 저장돼요.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: muted,
                  fontSize: 13,
                  height: 1.45,
                ),
              ),
              if (first) ...[
                const SizedBox(height: 12),
                TextButton.icon(
                  onPressed: loading || broken ? null : () => enqueue(example),
                  icon: const Icon(Icons.auto_stories_outlined, size: 19),
                  label: const Text('예시 PDF 열어보기'),
                ),
              ],
            ],
          ),
        ),
        if (first)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.lock_outline_rounded, size: 15, color: muted),
                SizedBox(width: 5),
                Flexible(
                  child: Text(
                    '문서는 이 기기에서만 처리해요',
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class Brand extends StatelessWidget {
  const Brand({super.key});
  @override
  Widget build(BuildContext context) => Container(
    width: 34,
    height: 34,
    decoration: BoxDecoration(
      color: blue,
      borderRadius: BorderRadius.circular(11),
    ),
    child: const Icon(
      Icons.auto_stories_rounded,
      color: Colors.white,
      size: 22,
    ),
  );
}

class BadgeFile extends StatelessWidget {
  final Format kind;
  const BadgeFile(this.kind, {super.key});
  @override
  Widget build(BuildContext context) {
    final color = const [
      Color(0xffcc394d),
      Color(0xff087d9f),
      Color(0xff315ad5),
      Color(0xff087b5b),
      Color(0xffc44322),
    ][kind.index];
    return Container(
      width: 43,
      height: 49,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: .10),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        kind.mark,
        style: TextStyle(
          fontWeight: FontWeight.w900,
          color: color,
          fontSize: kind == Format.pdf ? 14 : 22,
        ),
      ),
    );
  }
}

class OpenBanner extends StatelessWidget {
  final VoidCallback? onTap;
  const OpenBanner({super.key, this.onTap});
  @override
  Widget build(BuildContext context) {
    final narrow =
        MediaQuery.sizeOf(context).width < 365 ||
        MediaQuery.textScalerOf(context).scale(16) > 20;
    return Material(
      color: blue,
      borderRadius: BorderRadius.circular(25),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Ink(
          width: double.infinity,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xff3048cd), Color(0xff5365e8)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: Stack(
            children: [
              Positioned(
                right: -63,
                top: -86,
                child: Container(
                  width: 260,
                  height: 260,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: Color(0x10ffffff),
                  ),
                ),
              ),
              if (!narrow)
                const Positioned(
                  right: 3,
                  top: 12,
                  bottom: 6,
                  width: 130,
                  child: CustomPaint(painter: FolderArt()),
                ),
              Padding(
                padding: EdgeInsets.fromLTRB(21, 23, narrow ? 18 : 137, 22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '문서 열기',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        letterSpacing: -.9,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'PDF · 한글 · 워드 · 엑셀 · PPT',
                      style: TextStyle(
                        fontSize: 13,
                        color: Color(0xffebeeff),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 22),
                    Container(
                      padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.folder_open_rounded,
                            color: blue,
                            size: 21,
                          ),
                          SizedBox(width: 7),
                          Flexible(
                            child: Text(
                              '파일 선택',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                                color: blue,
                              ),
                            ),
                          ),
                          SizedBox(width: 6),
                          Icon(
                            Icons.arrow_forward_rounded,
                            color: blue,
                            size: 17,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class FolderArt extends CustomPainter {
  const FolderArt();
  @override
  void paint(Canvas c, Size size) {
    final scale = size.width / 142;
    c.translate(0, (size.height - 144 * scale) / 2);
    c.scale(scale);
    final p = Paint()..isAntiAlias = true;
    void rect(double x, double y, double w, double h, double r, int color) {
      c.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r)),
        p..color = Color(color),
      );
    }

    c.save();
    c.translate(71, 78);
    c.rotate(-.13);
    c.drawOval(
      const Rect.fromLTWH(-48, 37, 99, 19),
      p
        ..color = const Color(0x3023389d)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    p.maskFilter = null;
    rect(-51, -25, 102, 71, 10, 0xff6f94fb);
    rect(-51, -34, 45, 26, 8, 0xff6f94fb);
    c.save();
    c.rotate(-.19);
    rect(-37, -53, 65, 81, 7, 0xffafc7ff);
    c.restore();
    c.save();
    c.rotate(.22);
    rect(-23, -59, 66, 85, 7, 0xffeff5ff);
    rect(-12, -47, 22, 5, 2.5, 0xff6d84ea);
    rect(-12, -35, 43, 4, 2, 0xffb4c5fd);
    rect(-12, -25, 35, 4, 2, 0xffb4c5fd);
    c.restore();
    final front = Path()
      ..moveTo(-51, 32)
      ..lineTo(-42, -7)
      ..quadraticBezierTo(-40, -15, -32, -15)
      ..lineTo(50, -15)
      ..quadraticBezierTo(60, -15, 58, -5)
      ..lineTo(49, 36)
      ..quadraticBezierTo(47, 46, 37, 46)
      ..lineTo(-40, 46)
      ..quadraticBezierTo(-55, 46, -51, 32)
      ..close();
    c.drawPath(
      front,
      p
        ..shader = const LinearGradient(
          colors: [Color(0xffc2fff5), Color(0xff70dfd6)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(const Rect.fromLTWH(-52, -15, 110, 61)),
    );
    p.shader = null;
    rect(-26, 0, 26, 5, 2.5, 0xff42bdbb);
    c.restore();
    void star(double x, double y, double r) {
      final path = Path()
        ..moveTo(x, y - r)
        ..quadraticBezierTo(x + 1, y - 1, x + r, y)
        ..quadraticBezierTo(x + 1, y + 1, x, y + r)
        ..quadraticBezierTo(x - 1, y + 1, x - r, y)
        ..quadraticBezierTo(x - 1, y - 1, x, y - r)
        ..close();
      c.drawPath(path, p..color = const Color(0xffffed9f));
    }

    star(21, 22, 10);
    star(123, 48, 7);
    star(16, 115, 5);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
