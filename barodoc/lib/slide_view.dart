part of 'viewer.dart';

/// Reflow each slide for a narrow screen. Keep long slides scrollable.
class _SlidePage extends StatelessWidget {
  const _SlidePage({
    required this.slide,
    required this.number,
    required this.size,
  });
  final Slide slide;
  final int number;
  final double size;

  Widget _picture(Uint8List data) => Image.memory(
    data,
    cacheWidth: 1400,
    fit: BoxFit.contain,
    errorBuilder: (_, error, trace) =>
        const Text('이 그림은 표시할 수 없어요.', style: TextStyle(color: _hint)),
  );

  @override
  Widget build(BuildContext context) {
    final lines = slide.lines;
    final images = slide.images;
    final empty = lines.isEmpty && images.isEmpty && slide.title.isEmpty;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 880),
        child: Container(
          margin: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: _rule),
          ),
          child: SelectionArea(
            child: ListView.builder(
              key: PageStorageKey<int>(number),
              primary: false,
              padding: const EdgeInsets.fromLTRB(20, 23, 20, 32),
              itemCount: 1 + lines.length + images.length,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.slideshow_rounded,
                            color: _blue,
                            size: 19,
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              '슬라이드 $number',
                              style: const TextStyle(
                                color: _blue,
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (slide.title.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        Text(
                          slide.title,
                          style: TextStyle(
                            color: _ink,
                            height: 1.35,
                            fontWeight: FontWeight.w800,
                            fontSize: size + 7,
                            letterSpacing: -.5,
                          ),
                        ),
                      ],
                      const Divider(height: 32, color: _rule),
                      if (empty)
                        const Text(
                          '이 슬라이드에 표시할 글이나 그림이 없어요. 도형이나 동영상은 원본 앱에서 확인해 주세요.',
                          style: TextStyle(color: _hint, height: 1.6),
                        ),
                    ],
                  );
                }
                if (index <= lines.length) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      lines[index - 1],
                      style: TextStyle(
                        fontSize: size,
                        color: _ink,
                        height: 1.55,
                      ),
                    ),
                  );
                }
                final image = images[index - lines.length - 1];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Semantics(
                    button: true,
                    label: '그림 확대',
                    child: InkWell(
                      onTap: () => showDialog<void>(
                        context: context,
                        builder: (context) {
                          return Dialog.fullscreen(
                            backgroundColor: Colors.black,
                            child: SafeArea(
                              child: Stack(
                                children: [
                                  Positioned.fill(
                                    child: InteractiveViewer(
                                      maxScale: 5,
                                      child: _picture(image),
                                    ),
                                  ),
                                  const Positioned(
                                    top: 8,
                                    right: 8,
                                    child: CloseButton(color: Colors.white),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                      child: _picture(image),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
