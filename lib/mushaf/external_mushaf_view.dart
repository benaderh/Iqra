import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../core/app_state.dart';
import '../core/highlighting_controller.dart';
import '../ui/widgets/dialogs/error_detail_dialog.dart';
import 'mushaf_provider.dart';
import 'quran_image_service.dart';

/// Full-screen reader for Warsh (and external) Mushaf pages with live AI
/// recitation page-following and real-time word/Tajweed feedback bar.
/// In portrait: horizontal PageView (right to left).
/// In landscape: full-width vertical continuous scroll.
class ExternalMushafView extends StatefulWidget {
  final HighlightingController controller;
  final VoidCallback? onPageTap;
  final Future<void> Function()? onRequestDownloadWarsh;
  final QuranRiwaya riwaya;
  final bool isRecording;
  final bool showBars;

  const ExternalMushafView({
    super.key,
    required this.controller,
    this.onPageTap,
    this.onRequestDownloadWarsh,
    this.riwaya = QuranRiwaya.hafs,
    this.isRecording = false,
    this.showBars = true,
  });

  @override
  State<ExternalMushafView> createState() => _ExternalMushafViewState();
}

class _ExternalMushafViewState extends State<ExternalMushafView> {
  late PageController _pageController;
  late ScrollController _verticalScrollController;
  late int _currentPage;
  bool _isProgrammaticScroll = false;
  double _lastTotalItemHeight = 0;
  bool _hasInitialScrolledLandscape = false;
  bool? _lastWasLandscape;
  int? _lastTrackedSurah;
  int? _lastTrackedAyah;

  @override
  void initState() {
    super.initState();
    _currentPage = AppState.instance.currentMushafPage.value.clamp(1, 604);
    _pageController = PageController(initialPage: _currentPage - 1);
    _verticalScrollController = ScrollController();
    AppState.instance.currentMushafPage.addListener(_onExternalPageChanged);
    widget.controller.activeAyah.addListener(_onRecitationCoordinateChanged);
    widget.controller.addListener(_onControllerUpdated);
  }

  @override
  void didUpdateWidget(covariant ExternalMushafView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.activeAyah.removeListener(_onRecitationCoordinateChanged);
      oldWidget.controller.removeListener(_onControllerUpdated);
      widget.controller.activeAyah.addListener(_onRecitationCoordinateChanged);
      widget.controller.addListener(_onControllerUpdated);
    }
  }

  @override
  void dispose() {
    AppState.instance.currentMushafPage.removeListener(_onExternalPageChanged);
    widget.controller.activeAyah.removeListener(_onRecitationCoordinateChanged);
    widget.controller.removeListener(_onControllerUpdated);
    _pageController.dispose();
    _verticalScrollController.dispose();
    super.dispose();
  }

  void _onControllerUpdated() {
    if (!mounted) return;
    _onRecitationCoordinateChanged();
    setState(() {});
  }

  void _onRecitationCoordinateChanged() {
    if (!mounted || !widget.isRecording) return;
    final (int activeSurah, int? activeAyah) = widget.controller.recitationCoordinate;
    if (activeAyah == null ||
        (activeSurah == _lastTrackedSurah && activeAyah == _lastTrackedAyah)) {
      return;
    }
    _lastTrackedSurah = activeSurah;
    _lastTrackedAyah = activeAyah;

    final targetPage = MushafProvider.instance.getPageForAyah(activeSurah, activeAyah);
    if (targetPage != null &&
        targetPage >= 1 &&
        targetPage <= 604 &&
        targetPage != _currentPage) {
      AppState.instance.currentMushafPage.value = targetPage;
      AppState.instance.saveMushafPage(targetPage);
      _goToPage(targetPage);
    }
  }

  void _onExternalPageChanged() {
    if (!mounted) return;
    final targetPage = AppState.instance.currentMushafPage.value;
    if (targetPage > 0 && targetPage != _currentPage && targetPage <= 604) {
      _goToPage(targetPage);
    }
  }

  void _goToPage(int page) {
    if (_currentPage == page) return;
    setState(() {
      _currentPage = page;
    });
    _isProgrammaticScroll = true;
    if (_pageController.hasClients) {
      final targetIndex = page - 1;
      final currentIndex = _pageController.page?.round() ?? _pageController.initialPage;
      if (currentIndex != targetIndex) {
        _pageController.jumpToPage(targetIndex);
      }
    }
    if (_verticalScrollController.hasClients && _lastTotalItemHeight > 0) {
      final targetOffset = (page - 1) * _lastTotalItemHeight;
      _verticalScrollController.jumpTo(targetOffset);
    }
    _isProgrammaticScroll = false;
  }

  void _onPageChanged(int index) {
    if (_isProgrammaticScroll) return;
    final pageNum = index + 1;
    if (_currentPage != pageNum) {
      setState(() {
        _currentPage = pageNum;
      });
      if (AppState.instance.currentMushafPage.value != pageNum) {
        AppState.instance.currentMushafPage.value = pageNum;
        AppState.instance.saveMushafPage(pageNum);
      }
      final first = MushafProvider.instance.getFirstAyahOnPage(pageNum);
      if (first != null) {
        widget.controller.setTargetSurah(
          first.$1,
          preserveOtherSurahStates: true,
          clearTargetSurah: false,
        );
        widget.controller.setManualAyah(first.$1, first.$2);
        AppState.instance.saveLastPosition(first.$1, first.$2);
      }
    }
  }

  void _onVerticalScroll() {
    if (_isProgrammaticScroll || !_verticalScrollController.hasClients || _lastTotalItemHeight <= 0) {
      return;
    }
    final offset = _verticalScrollController.offset;
    if (offset < 0) return;
    final pageNum = (offset / _lastTotalItemHeight).floor() + 1;
    final clamped = pageNum.clamp(1, 604);
    if (clamped != _currentPage) {
      setState(() {
        _currentPage = clamped;
      });
      if (AppState.instance.currentMushafPage.value != clamped) {
        AppState.instance.currentMushafPage.value = clamped;
        AppState.instance.saveMushafPage(clamped);
      }
      final first = MushafProvider.instance.getFirstAyahOnPage(clamped);
      if (first != null) {
        widget.controller.setTargetSurah(
          first.$1,
          preserveOtherSurahStates: true,
          clearTargetSurah: false,
        );
        widget.controller.setManualAyah(first.$1, first.$2);
        AppState.instance.saveLastPosition(first.$1, first.$2);
      }
    }
  }

  // Dark-mode inversion matrix so light-paper Warsh pages match Hafs OLED dark theme
  static const ColorFilter _darkModeInvertFilter = ColorFilter.matrix(<double>[
    -1,  0,  0, 0, 255,
     0, -1,  0, 0, 255,
     0,  0, -1, 0, 255,
     0,  0,  0, 1,   0,
  ]);

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final c = app.colors;
    final isDark = app.isDarkMode;
    final padding = MediaQuery.paddingOf(context);
    final viewPadding = MediaQuery.viewPaddingOf(context);
    final safeTop = math.max(padding.top, viewPadding.top);
    final safeBottom = math.max(padding.bottom, viewPadding.bottom);
    final safeLeft = math.max(padding.left, viewPadding.left);
    final bool isLandscape = MediaQuery.orientationOf(context) == Orientation.landscape;

    if (_lastWasLandscape != isLandscape) {
      _lastWasLandscape = isLandscape;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (isLandscape) {
          if (_verticalScrollController.hasClients && _lastTotalItemHeight > 0) {
            _verticalScrollController.jumpTo((_currentPage - 1) * _lastTotalItemHeight);
          }
        } else {
          if (_pageController.hasClients) {
            _pageController.jumpToPage(_currentPage - 1);
          }
        }
      });
    }

    const double barHeight = 32.0;
    final double topPadding = isLandscape ? 0.0 : (safeTop + (widget.showBars ? barHeight : 0.0));
    final double bottomPadding = safeBottom + (widget.showBars ? barHeight : 0.0);

    Widget buildPageImage(File imageFile, {double? width, double? height, BoxFit fit = BoxFit.contain, required int pageNum}) {
      Widget img = Image.file(
        imageFile,
        width: width,
        height: height,
        fit: fit,
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => _buildFallback(pageNum, isDark),
      );
      if (isDark) {
        img = ColorFiltered(colorFilter: _darkModeInvertFilter, child: img);
      }
      return img;
    }

    Widget readerContent;
    if (isLandscape) {
      readerContent = LayoutBuilder(
        builder: (context, constraints) {
          final screenWidth = constraints.maxWidth;
          final pageHeight = screenWidth * 1.4142;
          const separatorHeight = 6.0;
          _lastTotalItemHeight = pageHeight + separatorHeight;

          if (!_hasInitialScrolledLandscape && _currentPage > 1) {
            _hasInitialScrolledLandscape = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && _verticalScrollController.hasClients) {
                _verticalScrollController.jumpTo((_currentPage - 1) * _lastTotalItemHeight);
              }
            });
          }

          return NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              _onVerticalScroll();
              return false;
            },
            child: ListView.builder(
              controller: _verticalScrollController,
              physics: const ClampingScrollPhysics(),
              itemCount: 604,
              itemExtent: _lastTotalItemHeight,
              itemBuilder: (context, index) {
                final pageNum = index + 1;
                final imageFile = QuranImageService.getPageImage(pageNum, riwaya: widget.riwaya);

                Widget content;
                if (imageFile != null) {
                  content = buildPageImage(
                    imageFile,
                    width: screenWidth,
                    height: pageHeight,
                    fit: BoxFit.fill,
                    pageNum: pageNum,
                  );
                } else {
                  content = SizedBox(
                    width: screenWidth,
                    height: pageHeight,
                    child: _buildFallback(pageNum, isDark),
                  );
                }

                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onPageTap,
                  child: Column(
                    children: [
                      content,
                      Container(
                        height: separatorHeight,
                        color: const Color(0xFF1A1A1A),
                      ),
                    ],
                  ),
                );
              },
            ),
          );
        },
      );
    } else {
      readerContent = LayoutBuilder(
        builder: (context, constraints) {
          final double usableHeight = math.max(0.0, constraints.maxHeight);
          final bool isWideScreen = constraints.maxWidth > 650;
          final double pageContainerWidth = isWideScreen
              ? math.min(constraints.maxWidth, usableHeight * 0.72)
              : constraints.maxWidth;

          return Center(
            child: SizedBox(
              width: pageContainerWidth,
              height: usableHeight,
              child: Directionality(
                textDirection: TextDirection.rtl,
                child: PageView.builder(
                  controller: _pageController,
                  physics: const BouncingScrollPhysics(),
                  itemCount: 604,
                  onPageChanged: _onPageChanged,
                  itemBuilder: (context, index) {
                    final pageNum = index + 1;
                    final imageFile = QuranImageService.getPageImage(pageNum, riwaya: widget.riwaya);

                    if (imageFile != null) {
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: widget.onPageTap,
                        child: Container(
                          color: isDark ? c.surface : const Color(0xFFFFFDF9),
                          alignment: Alignment.center,
                          child: buildPageImage(
                            imageFile,
                            fit: BoxFit.contain,
                            pageNum: pageNum,
                          ),
                        ),
                      );
                    }

                    return _buildFallback(pageNum, isDark);
                  },
                ),
              ),
            ),
          );
        },
      );
    }

    return Stack(
      children: [
        Padding(
          padding: EdgeInsets.only(top: topPadding, bottom: bottomPadding),
          child: readerContent,
        ),
        Positioned(
          left: safeLeft + 16.0,
          bottom: safeBottom + (widget.showBars ? 38.0 : 8.0),
          child: Text(
            '$_currentPage',
            textDirection: TextDirection.ltr,
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              fontFamily: 'cairo',
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: c.textSecondary,
              height: 1.0,
            ),
          ),
        ),
        _buildLiveRecitationBar(c, isDark, safeTop),
      ],
    );
  }

  Widget _buildLiveRecitationBar(ThemeColors c, bool isDark, double safeTop) {
    final (int surah, int? ayah) = widget.controller.recitationCoordinate;
    if (ayah == null) return const SizedBox.shrink();
    final verse = widget.controller.repository.getVerse(surah, ayah);
    if (verse == null || verse.uthmaniWords.isEmpty) return const SizedBox.shrink();

    bool hasHighlights = false;
    for (int i = 0; i < verse.uthmaniWords.length; i++) {
      if (widget.controller.getWordStatus(ayah, i, surah: surah) != null) {
        hasHighlights = true;
        break;
      }
    }
    if (!widget.isRecording && !hasHighlights) return const SizedBox.shrink();

    return Positioned(
      left: 14,
      right: 14,
      top: safeTop + (widget.showBars ? 38.0 : 10.0),
      child: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 540),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: (isDark ? const Color(0xE60F1715) : const Color(0xF0FFFFFF)),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: c.primary.withValues(alpha: 0.35),
              width: 1.0,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.25),
                blurRadius: 12,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: List.generate(verse.uthmaniWords.length, (i) {
                  final word = verse.uthmaniWords[i];
                  final status = widget.controller.getWordStatus(ayah, i, surah: surah);
                  Color wordColor;
                  Color? bgColor;
                  if (status == 1) {
                    wordColor = const Color(0xFF22C55E);
                  } else if (status == 2) {
                    wordColor = const Color(0xFFF59E0B);
                    bgColor = const Color(0x33F59E0B);
                  } else if (status == 3) {
                    wordColor = const Color(0xFFEF4444);
                    bgColor = const Color(0x33EF4444);
                  } else {
                    wordColor = isDark ? Colors.white70 : Colors.black87;
                  }

                  return GestureDetector(
                    onTap: (status == 2 || status == 3)
                        ? () {
                            final errs = widget.controller.getWordErrors(
                              ayah,
                              i,
                              surah: surah,
                            );
                            if (errs != null && errs.isNotEmpty) {
                              ErrorDetailDialog.show(
                                context,
                                word: word,
                                errors: errs,
                                surah: surah,
                                ayah: ayah,
                                wordIndex: i,
                              );
                            }
                          }
                        : null,
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      padding: bgColor != null
                          ? const EdgeInsets.symmetric(horizontal: 5, vertical: 2)
                          : EdgeInsets.zero,
                      decoration: bgColor != null
                          ? BoxDecoration(
                              color: bgColor,
                              borderRadius: BorderRadius.circular(6),
                            )
                          : null,
                      child: Text(
                        word,
                        style: TextStyle(
                          fontFamily: 'HafsSmart',
                          fontSize: 18,
                          color: wordColor,
                          fontWeight: status != null ? FontWeight.bold : FontWeight.normal,
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFallback(int pageNum, bool isDark) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onPageTap,
      child: Container(
        color: isDark ? Colors.black : const Color(0xFFFAF8F5),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.auto_stories_rounded,
              size: 56,
              color: isDark ? Colors.white24 : Colors.black26,
            ),
            const SizedBox(height: 14),
            Text(
              'صفحة $pageNum',
              style: TextStyle(
                fontFamily: 'cairo',
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.white70 : Colors.black87,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'لم يتم تحميل صفحات مصحف ورش بعد.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'cairo',
                fontSize: 13.5,
                color: isDark ? Colors.white54 : Colors.black54,
              ),
            ),
            const SizedBox(height: 16),
            if (widget.onRequestDownloadWarsh != null)
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF10B981),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: widget.onRequestDownloadWarsh,
                icon: const Icon(Icons.cloud_download_rounded, size: 18),
                label: const Text(
                  'تحميل مصحف ورش الآن',
                  style: TextStyle(fontFamily: 'cairo', fontWeight: FontWeight.bold),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
