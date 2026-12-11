import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

enum WarshLineType { surahName, basmallah, ayah }

class WarshWordToken {
  final String text;
  final int surah;
  final int ayah;
  final int wordIndex0;
  final bool isAyahEndMark;

  const WarshWordToken({
    required this.text,
    required this.surah,
    required this.ayah,
    required this.wordIndex0,
    this.isAyahEndMark = false,
  });
}

class WarshVisualLine {
  final WarshLineType type;
  final int surah;
  final int ayah;
  final String? nameAr;
  final bool centered;
  final List<WarshWordToken> tokens;

  const WarshVisualLine({
    required this.type,
    required this.surah,
    required this.ayah,
    this.nameAr,
    this.centered = false,
    this.tokens = const [],
  });
}

class WarshPageData {
  final int page;
  final List<WarshVisualLine> lines;

  const WarshPageData({required this.page, required this.lines});
}

/// Manages extracting `assets/warsh/warsh.zip`, loading the KFGQPC Warsh V2
/// font, and serving word-by-word Warsh Mushaf pages (1..599).
class WarshMushafService {
  WarshMushafService._();
  static final WarshMushafService instance = WarshMushafService._();

  static const int totalPages = 599;
  static const String warshFontFamily = 'KFGQPCWarshV2';
  static const String surahNamesFontFamily = 'SurahNames';
  static const String basmalaFontFamily = 'QCF2BSML';

  final ValueNotifier<bool> isReadyNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<double?> progressNotifier = ValueNotifier<double?>(null);

  String? _baseDirPath;
  bool _fontLoaded = false;
  Future<void>? _activeInstall;
  Map<int, String>? _surahNameGlyphs;
  final Map<int, WarshPageData> _pageCache = {};
  Map<(int, int), int>? _ayahToPageIndex;

  bool get isReady => isReadyNotifier.value && _fontLoaded;

  Future<String> _getBaseDirPath() async {
    if (_baseDirPath != null) return _baseDirPath!;
    final supportDir = await getApplicationSupportDirectory();
    _baseDirPath = '${supportDir.path}/warsh_mushaf';
    return _baseDirPath!;
  }

  Future<bool> checkReady() async {
    try {
      final base = await _getBaseDirPath();
      final ready =
          File('$base/assets/quran/warsh/pages/001.json').existsSync() &&
          File('$base/assets/quran/warsh/pages/599.json').existsSync() &&
          File('$base/assets/fonts/warsh/kfgqpc-warsh-v2-regular.ttf')
              .existsSync();
      if (ready) {
        await _ensureFontsAndGlyphsLoaded(base);
      }
      isReadyNotifier.value = ready && _fontLoaded;
      return isReadyNotifier.value;
    } catch (_) {
      isReadyNotifier.value = false;
      return false;
    }
  }

  Future<void> installFromBundledAsset() {
    if (_activeInstall != null) return _activeInstall!;
    final future = _doInstall().whenComplete(() {
      _activeInstall = null;
    });
    _activeInstall = future;
    return future;
  }

  Future<void> _doInstall() async {
    if (await checkReady()) return;

    progressNotifier.value = 0.2;
    try {
      final base = await _getBaseDirPath();
      final data = await rootBundle.load('assets/warsh/warsh.zip');
      final bytes = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      progressNotifier.value = 0.5;
      await Isolate.run(() => _extractZip(bytes, base));
      progressNotifier.value = 0.9;
      await _ensureFontsAndGlyphsLoaded(base);
      await checkReady();
    } finally {
      progressNotifier.value = null;
    }
  }

  static void _extractZip(Uint8List zipBytes, String outDirPath) {
    final archive = ZipDecoder().decodeBytes(zipBytes);
    final outDir = Directory(outDirPath);
    if (!outDir.existsSync()) {
      outDir.createSync(recursive: true);
    }
    for (final entry in archive) {
      if (!entry.isFile) continue;
      final normalized = entry.name
          .replaceAll('\\', '/')
          .replaceFirst(RegExp(r'^\./'), '');
      if (normalized.isEmpty ||
          normalized.startsWith('/') ||
          normalized.contains('..')) {
        continue;
      }
      final outFile = File('$outDirPath/$normalized');
      outFile.parent.createSync(recursive: true);
      outFile.writeAsBytesSync(entry.content as List<int>, flush: false);
    }
  }

  Future<void> _ensureFontsAndGlyphsLoaded(String baseDirPath) async {
    if (!_fontLoaded) {
      final fontFile = File(
        '$baseDirPath/assets/fonts/warsh/kfgqpc-warsh-v2-regular.ttf',
      );
      if (fontFile.existsSync()) {
        final bytes = await fontFile.readAsBytes();
        final loader = FontLoader(warshFontFamily)
          ..addFont(Future.value(ByteData.sublistView(bytes)));
        await loader.load();
        _fontLoaded = true;
      }
    }

    if (_surahNameGlyphs == null) {
      try {
        final raw = await rootBundle.loadString(
          'assets/warsh/surah_name_glyphs.json',
        );
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        final map = <int, String>{};
        decoded.forEach((k, v) {
          final id = int.tryParse(k);
          if (id != null && v is String) {
            map[id] = v;
          }
        });
        _surahNameGlyphs = map;
      } catch (_) {
        _surahNameGlyphs = const {};
      }
    }
  }

  String? getSurahGlyph(int surah) => _surahNameGlyphs?[surah];

  static const _eastern = ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];

  static String easternDigits(int number) {
    return number
        .toString()
        .split('')
        .map((d) => _eastern[int.tryParse(d) ?? 0])
        .join();
  }

  static String normalizeWarshText(String raw) {
    if (raw.isEmpty) return raw;
    var out = raw;
    if (out.contains('\u06D2')) {
      out = out.replaceAll('\u06D2\u0654', '\u0626');
    }
    if (out.contains('\u06D3')) {
      out = out.replaceAll('\u06D3', '\u0626');
    }
    return out;
  }

  /// Loads and caches a Warsh Mushaf page (1..599) with exact 0-based word indices.
  Future<WarshPageData?> loadPage(int page) async {
    if (page < 1 || page > totalPages) return null;
    final cached = _pageCache[page];
    if (cached != null) return cached;

    final base = await _getBaseDirPath();
    final p = page.toString().padLeft(3, '0');
    final file = File('$base/assets/quran/warsh/pages/$p.json');
    if (!file.existsSync()) return null;

    try {
      final jsonMap =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      final rawLines = jsonMap['lines'] as List<dynamic>? ?? const [];
      final visualLines = <WarshVisualLine>[];

      for (final block in rawLines) {
        if (block is! Map<String, dynamic>) continue;
        final typeStr = block['type'] as String? ?? '';
        if (typeStr == 'surah_name') {
          visualLines.add(
            WarshVisualLine(
              type: WarshLineType.surahName,
              surah: (block['surah'] as num?)?.toInt() ?? 1,
              ayah: 0,
              nameAr: block['nameAr'] as String?,
              centered: true,
            ),
          );
        } else if (typeStr == 'basmallah') {
          visualLines.add(
            const WarshVisualLine(
              type: WarshLineType.basmallah,
              surah: 0,
              ayah: 0,
              centered: true,
            ),
          );
        } else if (typeStr == 'ayah') {
          final surah = (block['surah'] as num?)?.toInt() ?? 1;
          final ayah = (block['ayah'] as num?)?.toInt() ?? 1;
          final complete = block['complete'] as bool? ?? true;
          final innerLines = block['lines'] as List<dynamic>? ?? const [];

          int wordOffset = _computeStartingWordOffset(base, page, surah, ayah);

          for (int li = 0; li < innerLines.length; li++) {
            final lineObj = innerLines[li];
            if (lineObj is! Map<String, dynamic>) continue;
            final centered = lineObj['centered'] as bool? ?? false;
            final words = lineObj['words'] as List<dynamic>? ?? const [];
            final tokens = <WarshWordToken>[];

            for (final w in words) {
              final wordStr = normalizeWarshText(w.toString());
              if (wordStr.isEmpty) continue;
              tokens.add(
                WarshWordToken(
                  text: wordStr,
                  surah: surah,
                  ayah: ayah,
                  wordIndex0: wordOffset,
                ),
              );
              wordOffset++;
            }

            final isLastInner = li == innerLines.length - 1;
            if (complete && isLastInner) {
              tokens.add(
                WarshWordToken(
                  text: '\u2009${easternDigits(ayah)}',
                  surah: surah,
                  ayah: ayah,
                  wordIndex0: wordOffset > 0 ? wordOffset - 1 : 0,
                  isAyahEndMark: true,
                ),
              );
            }

            if (tokens.isNotEmpty) {
              visualLines.add(
                WarshVisualLine(
                  type: WarshLineType.ayah,
                  surah: surah,
                  ayah: ayah,
                  centered: centered,
                  tokens: tokens,
                ),
              );
            }
          }
        }
      }

      final pageData = WarshPageData(page: page, lines: visualLines);
      _pageCache[page] = pageData;
      return pageData;
    } catch (e) {
      debugPrint('WarshMushafService.loadPage($page) error: $e');
      return null;
    }
  }

  /// Counts how many words of ([surah], [ayah]) already appeared on earlier pages.
  int _computeStartingWordOffset(
    String baseDirPath,
    int page,
    int surah,
    int ayah,
  ) {
    int offset = 0;
    for (int prev = page - 1; prev >= 1; prev--) {
      final p = prev.toString().padLeft(3, '0');
      final f = File('$baseDirPath/assets/quran/warsh/pages/$p.json');
      if (!f.existsSync()) break;
      try {
        final jsonMap = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
        final rawLines = jsonMap['lines'] as List<dynamic>? ?? const [];
        bool foundOnPrev = false;
        for (final block in rawLines) {
          if (block is! Map<String, dynamic>) continue;
          if (block['type'] == 'ayah' &&
              (block['surah'] as num?)?.toInt() == surah &&
              (block['ayah'] as num?)?.toInt() == ayah) {
            foundOnPrev = true;
            final innerLines = block['lines'] as List<dynamic>? ?? const [];
            for (final l in innerLines) {
              if (l is Map<String, dynamic>) {
                final words = l['words'] as List<dynamic>? ?? const [];
                offset += words.length;
              }
            }
          }
        }
        if (!foundOnPrev) break;
      } catch (_) {
        break;
      }
    }
    return offset;
  }

  Future<int?> getPageForAyah(int surah, int ayah) async {
    if (_ayahToPageIndex == null) {
      final base = await _getBaseDirPath();
      if (!await checkReady()) return null;
      _ayahToPageIndex = await Isolate.run(() => _buildAyahIndex(base));
    }
    return _ayahToPageIndex?[(surah, ayah)];
  }

  static Map<(int, int), int> _buildAyahIndex(String baseDirPath) {
    final map = <(int, int), int>{};
    for (int page = 1; page <= totalPages; page++) {
      final p = page.toString().padLeft(3, '0');
      final f = File('$baseDirPath/assets/quran/warsh/pages/$p.json');
      if (!f.existsSync()) continue;
      try {
        final jsonMap = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
        final rawLines = jsonMap['lines'] as List<dynamic>? ?? const [];
        for (final block in rawLines) {
          if (block is! Map<String, dynamic>) continue;
          if (block['type'] == 'ayah') {
            final s = (block['surah'] as num?)?.toInt();
            final a = (block['ayah'] as num?)?.toInt();
            if (s != null && a != null) {
              map.putIfAbsent((s, a), () => page);
            }
          }
        }
      } catch (_) {}
    }
    return map;
  }

  (int, int)? getFirstAyahOnPageSync(int page) {
    final cached = _pageCache[page];
    if (cached != null) {
      for (final l in cached.lines) {
        if (l.type == WarshLineType.ayah && l.surah > 0 && l.ayah > 0) {
          return (l.surah, l.ayah);
        }
      }
      return null;
    }
    final base = _baseDirPath;
    if (base == null || page < 1 || page > totalPages) return null;
    final p = page.toString().padLeft(3, '0');
    final f = File('$base/assets/quran/warsh/pages/$p.json');
    if (!f.existsSync()) return null;
    try {
      final jsonMap = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      final rawLines = jsonMap['lines'] as List<dynamic>? ?? const [];
      for (final block in rawLines) {
        if (block is Map<String, dynamic> && block['type'] == 'ayah') {
          final s = (block['surah'] as num?)?.toInt();
          final a = (block['ayah'] as num?)?.toInt();
          if (s != null && a != null) return (s, a);
        }
      }
    } catch (_) {}
    return null;
  }

  bool isAyahOnPageSync({
    required int pageNumber,
    required int surah,
    required int ayah,
  }) {
    final cached = _pageCache[pageNumber];
    if (cached != null) {
      return cached.lines.any(
        (l) => l.type == WarshLineType.ayah && l.surah == surah && l.ayah == ayah,
      );
    }
    final base = _baseDirPath;
    if (base == null || pageNumber < 1 || pageNumber > totalPages) return false;
    final p = pageNumber.toString().padLeft(3, '0');
    final f = File('$base/assets/quran/warsh/pages/$p.json');
    if (!f.existsSync()) return false;
    try {
      final jsonMap = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      final rawLines = jsonMap['lines'] as List<dynamic>? ?? const [];
      for (final block in rawLines) {
        if (block is Map<String, dynamic> &&
            block['type'] == 'ayah' &&
            (block['surah'] as num?)?.toInt() == surah &&
            (block['ayah'] as num?)?.toInt() == ayah) {
          return true;
        }
      }
    } catch (_) {}
    return false;
  }
}
