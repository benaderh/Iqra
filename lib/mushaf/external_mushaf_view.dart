import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:recite_quran/recite_quran.dart' as rq;

import '../core/app_state.dart';
import '../core/highlighting_controller.dart';
import 'quran_image_service.dart';
import 'warsh_svg_service.dart';

/// Full-screen vector SVG reader for the Warsh ('warsh-kfqc') Mushaf with
/// direct on-page ayah polygon highlighting and tap inspection (no top box).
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
      WarshSvgService.totalPages,
    );
    _currentPage = initial;
    _pageController = PageController(initialPage: initial - 1);

    WarshSvgService.instance.checkReady();
    widget.controller.addListener(_onControllerChanged);
    widget.controller.activeAyah.addListener(_onActiveAyahChanged);
    AppState.instance.currentMushafPage.addListener(_onExternalPageChanged);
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

    final targetPage = await WarshSvgService.instance.getPageForAyah(
      surah,
      ayah,
    );
    if (!mounted || targetPage == null || targetPage == _currentPage) return;
    _jumpToPage(targetPage);
  }

  void _onExternalPageChanged() {
    final target = AppState.instance.currentMushafPage.value.clamp(
      1,
      WarshSvgService.totalPages,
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
      valueListenable: WarshSvgService.instance.isReadyNotifier,
      builder: (context, ready, _) {
        if (!ready) {
          return _buildNotDownloadedView(context, isDark, bgColor);
        }

        return Container(
          color: bgColor,
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: PageView.builder(
              controller: _pageController,
              itemCount: WarshSvgService.totalPages,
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
                return _WarshVectorPage(
                  pageNumber: pageNum,
                  controller: widget.controller,
                  isDark: isDark,
                  onPageTap: widget.onPageTap,
                );
              },
            ),
          ),
        );
      },
    );
  }

  Widget _buildNotDownloadedView(
    BuildContext context,
    bool isDark,
    Color bgColor,
  ) {
    final textColor = isDark ? Colors.white : const Color(0xFF1E293B);
    return Container(
      color: bgColor,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: ValueListenableBuilder<double?>(
        valueListenable: WarshSvgService.instance.downloadProgressNotifier,
        builder: (context, progress, _) {
          if (progress != null) {
            final isExtracting = progress < 0;
            final pct = isExtracting ? null : (progress * 100).round();
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 48,
                  height: 48,
                  child: CircularProgressIndicator(
                    value: isExtracting ? null : progress,
                    strokeWidth: 3.5,
                    color: const Color(0xFF0D9488),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  isExtracting
                      ? 'جاري تجهيز صفحات مصحف ورش...'
                      : 'جاري تحميل المصحف الذكي لورش... $pct%',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: textColor,
                  ),
                ),
              ],
            );
          }

          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.menu_book_rounded,
                size: 56,
                color: textColor.withValues(alpha: 0.7),
              ),
              const SizedBox(height: 16),
              Text(
                'المصحف الذكي برواية ورش غير محمّل بعد',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: textColor,
                ),
              ),
              const SizedBox(height: 20),
              if (widget.onRequestDownloadWarsh != null)
                ElevatedButton.icon(
                  onPressed: () => widget.onRequestDownloadWarsh!(),
                  icon: const Icon(Icons.download_rounded),
                  label: const Text(
                    'تحميل المصحف الذكي لورش',
                    style: TextStyle(
                      fontFamily: 'cairo',
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0D9488),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _WarshVectorPage extends StatefulWidget {
  final int pageNumber;
  final HighlightingController controller;
  final bool isDark;
  final VoidCallback? onPageTap;

  const _WarshVectorPage({
    required this.pageNumber,
    required this.controller,
    required this.isDark,
    this.onPageTap,
  });

  @override
  State<_WarshVectorPage> createState() => _WarshVectorPageState();
}

class _WarshVectorPageState extends State<_WarshVectorPage> {
  static const List<double> _darkInvertMatrix = <double>[
    -1, 0, 0, 0, 255, //
    0, -1, 0, 0, 255, //
    0, 0, -1, 0, 255, //
    0, 0, 0, 1, 0, //
  ];

  WarshPageGeometry? _geometry;

  @override
  void initState() {
    super.initState();
    _loadGeometry();
  }

  @override
  void didUpdateWidget(covariant _WarshVectorPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pageNumber != widget.pageNumber) {
      _geometry = null;
      _loadGeometry();
    }
  }

  Future<void> _loadGeometry() async {
    final geom = await WarshSvgService.instance.loadPageGeometry(
      widget.pageNumber,
    );
    if (mounted) {
      setState(() {
        _geometry = geom;
      });
    }
  }

  List<rq.ReciterError> _errorsForAyah(int surah, int ayah) {
    final collected = <rq.ReciterError>[];
    for (int w = 0; w < 64; w++) {
      final errs = widget.controller.getWordErrors(ayah, w, surah: surah);
      if (errs != null && errs.isNotEmpty) {
        collected.addAll(errs);
      }
    }
    return collected;
  }

  bool _isAyahCompleted(int surah, int ayah) {
    return widget.controller.getWordStatus(ayah, 0, surah: surah) == 1;
  }

  void _handleTap(Offset localPos, Size renderSize) {
    final geom = _geometry;
    if (geom == null || renderSize.width <= 0 || renderSize.height <= 0) {
      widget.onPageTap?.call();
      return;
    }

    final vb = geom.viewBox;
    final svgX = vb.left + (localPos.dx / renderSize.width) * vb.width;
    final svgY = vb.top + (localPos.dy / renderSize.height) * vb.height;
    final tapPoint = Offset(svgX, svgY);

    for (final ayah in geom.ayahs) {
      if (_pointInPolygon(tapPoint, ayah.points)) {
        final errs = _errorsForAyah(ayah.surah, ayah.ayah);
        if (errs.isNotEmpty) {
          _showAyahErrorsSheet(ayah.surah, ayah.ayah, errs);
          return;
        }
        break;
      }
    }
    widget.onPageTap?.call();
  }

  static bool _pointInPolygon(Offset p, List<Offset> poly) {
    bool inside = false;
    for (int i = 0, j = poly.length - 1; i < poly.length; j = i++) {
      final xi = poly[i].dx;
      final yi = poly[i].dy;
      final xj = poly[j].dx;
      final yj = poly[j].dy;
      final intersect = ((yi > p.dy) != (yj > p.dy)) &&
          (p.dx < (xj - xi) * (p.dy - yi) / ((yj - yi) == 0 ? 1e-9 : (yj - yi)) + xi);
      if (intersect) inside = !inside;
    }
    return inside;
  }

  void _showAyahErrorsSheet(
    int surah,
    int ayah,
    List<rq.ReciterError> errors,
  ) {
    final isDark = widget.isDark;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: isDark ? const Color(0xFF111827) : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'ملاحظات التلاوة — سورة $surah : آية $ayah',
                  style: TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: errors.length,
                    separatorBuilder: (_, __) => const Divider(height: 12),
                    itemBuilder: (_, idx) {
                      final e = errors[idx];
                      final expected = e.expectedPh;
                      final predicted = e.predictedPh;
                      final rule = e.expectedRule == null
                          ? ''
                          : e.expectedRule.toString().split('.').last;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (expected.isNotEmpty)
                            Text(
                              'المطلوب: $expected',
                              style: TextStyle(
                                fontFamily: 'cairo',
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: isDark
                                    ? const Color(0xFF34D399)
                                    : const Color(0xFF059669),
                              ),
                            ),
                          if (predicted.isNotEmpty)
                            Text(
                              'المقروء: $predicted',
                              style: TextStyle(
                                fontFamily: 'cairo',
                                fontSize: 14,
                                color: isDark
                                    ? const Color(0xFFF87171)
                                    : const Color(0xFFDC2626),
                              ),
                            ),
                          if (rule.isNotEmpty)
                            Text(
                              'الحكم: $rule',
                              style: TextStyle(
                                fontFamily: 'cairo',
                                fontSize: 13,
                                color: isDark
                                    ? Colors.white70
                                    : Colors.black54,
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final File? svgFile = WarshSvgService.instance.getSvgFile(widget.pageNumber);
    if (svgFile == null) {
      return const Center(child: CircularProgressIndicator());
    }

    final geom = _geometry;
    final viewBox =
        geom?.viewBox ?? const Rect.fromLTWH(-53.8766, -213.6427, 345, 550);
    final aspect = viewBox.width / (viewBox.height == 0 ? 1 : viewBox.height);
    final isLandscape =
        MediaQuery.of(context).orientation == Orientation.landscape;

    Widget svgWidget = SvgPicture.file(
      svgFile,
      fit: BoxFit.contain,
    );
    if (widget.isDark) {
      svgWidget = ColorFiltered(
        colorFilter: const ColorFilter.matrix(_darkInvertMatrix),
        child: svgWidget,
      );
    }

    Widget pageBody = AspectRatio(
      aspectRatio: aspect,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = Size(constraints.maxWidth, constraints.maxHeight);
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (details) => _handleTap(details.localPosition, size),
            child: Stack(
              fit: StackFit.expand,
              children: [
                svgWidget,
                if (geom != null)
                  ListenableBuilder(
                    listenable: Listenable.merge([
                      widget.controller,
                      widget.controller.activeAyah,
                    ]),
                    builder: (context, _) {
                      final (activeSurah, activeAyah) =
                          widget.controller.recitationCoordinate;
                      return CustomPaint(
                        painter: _WarshPolygonPainter(
                          geometry: geom,
                          activeSurah: activeSurah,
                          activeAyah: activeAyah,
                          isDark: widget.isDark,
                          hasError: (s, a) => _errorsForAyah(s, a).isNotEmpty,
                          isCompleted: _isAyahCompleted,
                        ),
                      );
                    },
                  ),
              ],
            ),
          );
        },
      ),
    );

    if (isLandscape) {
      return SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Center(child: pageBody),
      );
    }

    return Center(child: pageBody);
  }
}

class _WarshPolygonPainter extends CustomPainter {
  final WarshPageGeometry geometry;
  final int activeSurah;
  final int? activeAyah;
  final bool isDark;
  final bool Function(int surah, int ayah) hasError;
  final bool Function(int surah, int ayah) isCompleted;

  _WarshPolygonPainter({
    required this.geometry,
    required this.activeSurah,
    required this.activeAyah,
    required this.isDark,
    required this.hasError,
    required this.isCompleted,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final vb = geometry.viewBox;
    if (vb.width <= 0 || vb.height <= 0) return;

    final scaleX = size.width / vb.width;
    final scaleY = size.height / vb.height;

    for (final ayah in geometry.ayahs) {
      final isActive =
          activeAyah != null &&
          ayah.surah == activeSurah &&
          ayah.ayah == activeAyah;
      final err = hasError(ayah.surah, ayah.ayah);
      final done = !isActive && !err && isCompleted(ayah.surah, ayah.ayah);

      if (!isActive && !err && !done) continue;

      final path = Path();
      for (int i = 0; i < ayah.points.length; i++) {
        final pt = ayah.points[i];
        final x = (pt.dx - vb.left) * scaleX;
        final y = (pt.dy - vb.top) * scaleY;
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      path.close();

      final Color fillColor;
      if (err) {
        fillColor = isDark
            ? const Color(0x4DEF4444)
            : const Color(0x38EF4444);
      } else if (isActive) {
        fillColor = isDark
            ? const Color(0x4538BDF8)
            : const Color(0x332563EB);
      } else {
        fillColor = isDark
            ? const Color(0x2834D399)
            : const Color(0x2210B981);
      }

      canvas.drawPath(
        path,
        Paint()
          ..color = fillColor
          ..style = PaintingStyle.fill,
      );

      if (isActive) {
        canvas.drawPath(
          path,
          Paint()
            ..color = isDark
                ? const Color(0x9938BDF8)
                : const Color(0x772563EB)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _WarshPolygonPainter oldDelegate) {
    return oldDelegate.geometry != geometry ||
        oldDelegate.activeSurah != activeSurah ||
        oldDelegate.activeAyah != activeAyah ||
        oldDelegate.isDark != isDark;
  }
}
