import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../core/app_state.dart';
import '../core/highlighting_controller.dart';
import 'quran_image_service.dart';
import 'warsh_mushaf_service.dart';

/// Full-screen word-by-word Warsh Mushaf reader using KFGQPC Warsh V2 fonts,
/// per-word tap selection, live recitation highlighting, and Hide Words mode.
class ExternalMushafView extends StatefulWidget {
  final HighlightingController controller;
  final bool isRecording;
  final bool showBars;
  final VoidCallback? onPageTap;
  final Future<void> Function()? onRequestDownloadWarsh;
  final QuranRiwaya riwaya;

  const ExternalMushafView({
    super.key,
    required this.controller,
    required this.isRecording,
    required this.showBars,
    this.onPageTap,
    this.onRequestDownloadWarsh,
    this.riwaya = QuranRiwaya.warsh,
  });

  @override
  State<ExternalMushafView> createState() => _ExternalMushafViewState();
}

class _ExternalMushafViewState extends State<ExternalMushafView> {
  late PageController _pageController;
  int _currentPage = 1;
  bool _isProgrammaticJump = false;
  int? _lastFollowedSurah;
  int? _lastFollowedAyah;

  @override
  void initState() {
    super.initState();
    final initial = AppState.instance.currentMushafPage.value.clamp(
      1,
      WarshMushafService.totalPages,
    );
    _currentPage = initial;
    _pageController = PageController(initialPage: initial - 1);

    _ensureWarshReady();
    widget.controller.addListener(_onControllerChanged);
    widget.controller.activeAyah.addListener(_onActiveAyahChanged);
    AppState.instance.currentMushafPage.addListener(_onExternalPageChanged);
  }

  Future<void> _ensureWarshReady() async {
    final ready = await WarshMushafService.instance.checkReady();
    if (!ready) {
      await WarshMushafService.instance.installFromBundledAsset();
    }
  }

  @override
  void didUpdateWidget(covariant ExternalMushafView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      oldWidget.controller.activeAyah.removeListener(_onActiveAyahChanged);
      widget.controller.addListener(_onControllerChanged);
      widget.controller.activeAyah.addListener(_onActiveAyahChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    widget.controller.activeAyah.removeListener(_onActiveAyahChanged);
    AppState.instance.currentMushafPage.removeListener(_onExternalPageChanged);
    _pageController.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    if (mounted) {
      _followRecitationCoordinate();
    }
  }

  void _onActiveAyahChanged() {
    if (mounted) {
      _followRecitationCoordinate();
    }
  }

  Future<void> _followRecitationCoordinate() async {
    if (!widget.isRecording) return;
    final (surah, ayah) = widget.controller.recitationCoordinate;
    if (ayah == null || ayah <= 0) return;
    if (surah == _lastFollowedSurah && ayah == _lastFollowedAyah) return;
    _lastFollowedSurah = surah;
    _lastFollowedAyah = ayah;

    final targetPage = await WarshMushafService.instance.getPageForAyah(
      surah,
      ayah,
    );
    if (!mounted || targetPage == null || targetPage == _currentPage) return;
    _jumpToPage(targetPage);
  }

  void _onExternalPageChanged() {
    final target = AppState.instance.currentMushafPage.value.clamp(
      1,
      WarshMushafService.totalPages,
    );
    if (target != _currentPage && _pageController.hasClients) {
      _jumpToPage(target);
    }
  }

  void _jumpToPage(int page) {
    if (!_pageController.hasClients) return;
    _isProgrammaticJump = true;
    _currentPage = page;
    _pageController
        .animateToPage(
          page - 1,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
        )
        .whenComplete(() {
          _isProgrammaticJump = false;
        });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? Colors.black : const Color(0xFFFFFBF2);

    return ValueListenableBuilder<bool>(
      valueListenable: WarshMushafService.instance.isReadyNotifier,
      builder: (context, ready, _) {
        if (!ready) {
          return Container(
            color: bgColor,
            alignment: Alignment.center,
            child: const CircularProgressIndicator(color: Color(0xFF0D9488)),
          );
        }

        return Container(
          color: bgColor,
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: PageView.builder(
              controller: _pageController,
              itemCount: WarshMushafService.totalPages,
              onPageChanged: (index) {
                final page = index + 1;
                _currentPage = page;
                if (!_isProgrammaticJump &&
                    AppState.instance.currentMushafPage.value != page) {
                  AppState.instance.currentMushafPage.value = page;
                }
              },
              itemBuilder: (context, index) {
                final pageNum = index + 1;
                return _WarshWordPage(
                  pageNumber: pageNum,
                  controller: widget.controller,
                  isDark: isDark,
                  isRecording: widget.isRecording,
                  pageBgColor: bgColor,
                  onPageTap: widget.onPageTap,
                );
              },
            ),
          ),
        );
      },
    );
  }
}

class _WarshWordPage extends StatefulWidget {
  final int pageNumber;
  final HighlightingController controller;
  final bool isDark;
  final bool isRecording;
  final Color pageBgColor;
  final VoidCallback? onPageTap;

  const _WarshWordPage({
    required this.pageNumber,
    required this.controller,
    required this.isDark,
    required this.isRecording,
    required this.pageBgColor,
    this.onPageTap,
  });

  @override
  State<_WarshWordPage> createState() => _WarshWordPageState();
}

class _WarshWordPageState extends State<_WarshWordPage> {
  WarshPageData? _pageData;
  late Listenable _repaintListenable;

  @override
  void initState() {
    super.initState();
    _repaintListenable = _buildListenable();
    _loadPage();
  }

  Listenable _buildListenable() => Listenable.merge([
    widget.controller,
    widget.controller.activeAyah,
    AppState.instance.blurModeNotifier,
    AppState.instance.listenModeNotifier,
  ]);

  @override
  void didUpdateWidget(covariant _WarshWordPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _repaintListenable = _buildListenable();
    }
    if (oldWidget.pageNumber != widget.pageNumber) {
      _pageData = null;
      _loadPage();
    }
  }

  Future<void> _loadPage() async {
    final data = await WarshMushafService.instance.loadPage(widget.pageNumber);
    if (mounted) {
      setState(() {
        _pageData = data;
      });
    }
  }

  void _onWordTap(WarshWordToken token) {
    QuranInteractionService.handleWordTap(
      context: context,
      surah: token.surah,
      ayah: token.ayah,
      wordIndex: token.wordIndex0,
      wordText: token.text,
      controller: widget.controller,
      isRecording: widget.isRecording,
      onAyahTap: () {
        if (mounted) setState(() {});
      },
    );
  }

  double _computeFittingFontSize(
    List<WarshVisualLine> lines,
    double maxWidth,
  ) {
    // Start from a generous body size proportional to line width and shrink only
    // if any line's words would overflow horizontally.
    double size = (maxWidth / 15.2).clamp(16.0, 44.0);
    for (int iter = 0; iter < 4; iter++) {
      double maxLineWidth = 0;
      for (final line in lines) {
        if (line.type != WarshLineType.ayah || line.tokens.isEmpty) continue;
        final joined = line.tokens.map((t) => t.text).join(' ');
        final tp = TextPainter(
          text: TextSpan(
            text: joined,
            style: TextStyle(
              fontFamily: WarshMushafService.warshFontFamily,
              fontSize: size,
              letterSpacing: -0.2,
            ),
          ),
          textDirection: TextDirection.rtl,
          maxLines: 1,
        )..layout();
        if (tp.width > maxLineWidth) maxLineWidth = tp.width;
      }
      final allowed = maxWidth - 10.0;
      if (maxLineWidth <= allowed || maxLineWidth <= 0) break;
      size = size * (allowed / maxLineWidth) * 0.96;
    }
    return size.clamp(13.0, 44.0);
  }

  @override
  Widget build(BuildContext context) {
    final data = _pageData;
    if (data == null) {
      return const Center(
        child: CircularProgressIndicator(color: Color(0xFF0D9488)),
      );
    }

    final isLandscape =
        MediaQuery.of(context).orientation == Orientation.landscape;

    return SafeArea(
      top: true,
      bottom: true,
      left: true,
      right: true,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => widget.onPageTap?.call(),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final availWidth = math.max(100.0, constraints.maxWidth - 16.0);
            final availHeight = math.max(100.0, constraints.maxHeight - 8.0);
            final fontSize = _computeFittingFontSize(data.lines, availWidth);

            return ListenableBuilder(
              listenable: _repaintListenable,
              builder: (context, _) {
                final (activeSurah, activeAyah) =
                    widget.controller.recitationCoordinate;
                final isBlurEffective =
                    AppState.instance.isBlurMode &&
                    !AppState.instance.isListenMode;

                final int? leadWordIdx = (activeAyah != null && activeAyah > 0)
                    ? widget.controller.getLeadWordIndex(
                        surah: activeSurah,
                        ayah: activeAyah,
                        totalWords: 999,
                        isRecording: widget.isRecording,
                      )
                    : null;

                final lineWidgets = data.lines.map((line) {
                  return _buildLineWidget(
                    line: line,
                    availWidth: availWidth,
                    fontSize: fontSize,
                    activeSurah: activeSurah,
                    activeAyah: activeAyah,
                    leadWordIdx: leadWordIdx,
                    isBlurEffective: isBlurEffective,
                  );
                }).toList();

                if (isLandscape) {
                  return SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 8,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final w in lineWidgets) ...[
                          w,
                          const SizedBox(height: 6),
                        ],
                      ],
                    ),
                  );
                }

                // Portrait: distribute lines evenly across the full SafeArea height.
                return Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  child: SizedBox(
                    width: availWidth,
                    height: availHeight,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: lineWidgets,
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _buildLineWidget({
    required WarshVisualLine line,
    required double availWidth,
    required double fontSize,
    required int activeSurah,
    required int? activeAyah,
    required int? leadWordIdx,
    required bool isBlurEffective,
  }) {
    final inkColor = widget.isDark ? Colors.white : const Color(0xFF1A1A1A);

    if (line.type == WarshLineType.surahName) {
      final frameHeight = (availWidth * (2000 / 16320)).clamp(32.0, 60.0);
      final glyph = WarshMushafService.instance.getSurahGlyph(line.surah);
      return SizedBox(
        height: frameHeight,
        child: Stack(
          alignment: Alignment.center,
          children: [
            SvgPicture.asset(
              'assets/warsh/surah_frame.svg',
              width: availWidth,
              height: frameHeight,
              fit: BoxFit.fill,
              colorFilter: widget.isDark
                  ? const ColorFilter.mode(
                      Color(0xFFD4AF37),
                      BlendMode.srcIn,
                    )
                  : null,
            ),
            if (glyph != null && glyph.isNotEmpty)
              Text(
                glyph,
                style: TextStyle(
                  fontFamily: WarshMushafService.surahNamesFontFamily,
                  fontSize: frameHeight * 0.62,
                  color: inkColor,
                  height: 1.0,
                ),
              )
            else
              Text(
                line.nameAr ?? '',
                style: TextStyle(
                  fontFamily: WarshMushafService.warshFontFamily,
                  fontSize: frameHeight * 0.45,
                  color: inkColor,
                ),
              ),
          ],
        ),
      );
    }

    if (line.type == WarshLineType.basmallah) {
      return Center(
        child: Text(
          'بِسْمِ اِ۬للَّهِ اِ۬لرَّحْمَٰنِ اِ۬لرَّحِيمِ',
          textDirection: TextDirection.rtl,
          style: TextStyle(
            fontFamily: WarshMushafService.warshFontFamily,
            fontSize: fontSize * 0.92,
            color: inkColor,
            height: 1.25,
          ),
        ),
      );
    }

    // Ayah line: render every word individually for word-level tap, highlight, and blur.
    final wordWidgets = <Widget>[];
    for (final token in line.tokens) {
      final int state = token.isAyahEndMark
          ? 0
          : (widget.controller.getWordStatus(
                  token.ayah,
                  token.wordIndex0,
                  surah: token.surah,
                ) ??
                0);
      final bool isActiveAyah =
          activeAyah != null &&
          token.surah == activeSurah &&
          token.ayah == activeAyah;
      final bool isLead =
          isActiveAyah &&
          !token.isAyahEndMark &&
          leadWordIdx == token.wordIndex0;
      final bool shouldHide =
          isBlurEffective && state == 0 && !token.isAyahEndMark;

      Color textColor = inkColor;
      Color? bgHighlight;

      if (shouldHide) {
        textColor = Colors.transparent;
        bgHighlight = widget.isDark
            ? const Color(0x2294A3B8)
            : const Color(0x1864748B);
      } else if (state == 3) {
        textColor = widget.isDark
            ? const Color(0xFFF87171)
            : const Color(0xFFDC2626);
        bgHighlight = const Color(0x2AEF4444);
      } else if (state == 2) {
        textColor = widget.isDark
            ? const Color(0xFFFBBF24)
            : const Color(0xFFD97706);
        bgHighlight = const Color(0x2AF59E0B);
      } else if (state == 1) {
        textColor = widget.isDark
            ? const Color(0xFF34D399)
            : const Color(0xFF059669);
        bgHighlight = const Color(0x1F10B981);
      } else if (isLead) {
        bgHighlight = widget.isDark
            ? const Color(0x5538BDF8)
            : const Color(0x402563EB);
      } else if (isActiveAyah) {
        bgHighlight = widget.isDark
            ? const Color(0x2238BDF8)
            : const Color(0x1A2563EB);
      }

      wordWidgets.add(
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _onWordTap(token),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 1.5, vertical: 1),
            decoration: bgHighlight != null
                ? BoxDecoration(
                    color: bgHighlight,
                    borderRadius: BorderRadius.circular(5),
                  )
                : null,
            child: Text(
              token.text,
              textDirection: TextDirection.rtl,
              style: TextStyle(
                inherit: false,
                fontFamily: WarshMushafService.warshFontFamily,
                fontSize: token.isAyahEndMark ? fontSize * 0.85 : fontSize,
                height: 1.25,
                letterSpacing: -0.2,
                color: token.isAyahEndMark
                    ? (widget.isDark
                          ? const Color(0xFFD4AF37)
                          : const Color(0xFF92400E))
                    : textColor,
              ),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      width: availWidth,
      child: Row(
        textDirection: TextDirection.rtl,
        mainAxisAlignment: (line.centered || wordWidgets.length <= 2)
            ? MainAxisAlignment.center
            : MainAxisAlignment.spaceBetween,
        children: (line.centered || wordWidgets.length <= 2)
            ? [
                for (int i = 0; i < wordWidgets.length; i++) ...[
                  if (i > 0) const SizedBox(width: 6),
                  wordWidgets[i],
                ],
              ]
            : wordWidgets,
      ),
    );
  }
}
