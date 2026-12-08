import 'package:recite_quran/recite_quran.dart' as rq;

/// Tajweed rule categories for acoustic verification
enum TajweedRule {
  maddAsli,       // المد الطبيعي (2 harakat)
  maddMunfasil,   // المد المنفصل (4-5 harakat)
  maddMuttasil,   // المد المتصل (4-5 harakat)
  maddLazim,      // المد اللازم (6 harakat)
  ghunna,         // غنة النون والميم المشددتين (2 harakat)
  qalqalah,       // قلقلة (5 letters: قطب جد)
  ikhfa,          // إخفاء (noon saakinah/tanween before 15 letters)
  idgham,         // إدغام (noon saakinah/tanween before 6 letters)
  izhar,          // إظهار (noon saakinah/tanween before 6 throat letters)
  iqlab,          // إقلاب (noon saakinah/tanween before ba)
  waqf,           // وقوف (proper stopping)
  maddBadl,       // مد بدل (hamza before madd)
  maddAridh,      // مد عارض للسكون
  maddLeen,       // مد لين (ya/waaw saakinah before pause)
}

/// Acoustic thresholds for Tajweed verification (in milliseconds at Tadweer tempo)
/// Tadweer tempo: ~60-80 BPM, 1 harakah ≈ 300-400ms
class TajweedThresholds {
  static const int harakahMs = 350; // Base harakah duration at Tadweer

  // Madd durations (in harakat, converted to ms)
  static const int maddAsliMin = 2 * harakahMs;        // 2 harakat = ~700ms
  static const int maddAsliMax = 3 * harakahMs;        // ~1050ms
  static const int maddMunfasilMin = 4 * harakahMs;    // 4 harakat = ~1400ms
  static const int maddMunfasilMax = 6 * harakahMs;    // ~2100ms
  static const int maddMuttasilMin = 4 * harakahMs;    // 4 harakat = ~1400ms
  static const int maddMuttasilMax = 6 * harakahMs;    // ~2100ms
  static const int maddLazimMin = 6 * harakahMs;       // 6 harakat = ~2100ms
  static const int maddLazimMax = 8 * harakahMs;       // ~2800ms
  static const int ghunnaMin = 2 * harakahMs;          // 2 harakat = ~700ms
  static const int ghunnaMax = 3 * harakahMs;          // ~1050ms
  static const int qalqalahMin = 50;                   // Minimum closure duration
  static const int qalqalahMax = 200;                  // Maximum for light qalqalah

  // Tolerance for acoustic measurement noise
  static const double toleranceFactor = 0.25; // ±25%
}

/// Result of Tajweed acoustic analysis
class TajweedAnalysisResult {
  final TajweedRule rule;
  final bool passed;
  final int expectedMs;
  final int actualMs;
  final double deviationPercent;
  final String? detail;

  TajweedAnalysisResult({
    required this.rule,
    required this.passed,
    required this.expectedMs,
    required this.actualMs,
    required this.deviationPercent,
    this.detail,
  });

  /// Severity: 0 = perfect, 1 = minor, 2 = major, 3 = critical
  int get severity {
    if (passed) return 0;
    if (deviationPercent < 20) return 1;
    if (deviationPercent < 40) return 2;
    return 3;
  }

  Map<String, dynamic> toJson() => {
        'rule': rule.name,
        'passed': passed,
        'expectedMs': expectedMs,
        'actualMs': actualMs,
        'deviationPercent': deviationPercent,
        'severity': severity,
        'detail': detail,
      };
}

/// Tajweed Acoustic Analyzer
/// Takes phoneme alignments from the ASR engine and verifies Tajweed rules
/// against authentic Tadweer tempo measurements.
class TajweedAnalyzer {
  TajweedAnalyzer._();
  static final TajweedAnalyzer instance = TajweedAnalyzer._();

  /// Analyze a word's phoneme durations for Tajweed rule compliance
  List<TajweedAnalysisResult> analyzeWord({
    required rq.QuranVerse verse,
    required int wordIndex,
    required List<rq.PhonemeAlignment> alignments,
    required Map<String, dynamic> wordContext,
  }) {
    final results = <TajweedAnalysisResult>[];
    final wordText = verse.uthmaniWords[wordIndex];
    final phonemes = verse.phonemeWords[wordIndex];

    if (phonemes.isEmpty || alignments.isEmpty) return results;

    // Detect applicable Tajweed rules for this word
    final applicableRules = _detectApplicableRules(wordText, phonemes, wordContext);

    for (final rule in applicableRules) {
      final result = _analyzeRule(
        rule: rule,
        wordText: wordText,
        phonemes: phonemes,
        alignments: alignments,
        context: wordContext,
      );
      results.add(result);
    }

    return results;
  }

  /// Detect which Tajweed rules apply to this word based on text patterns
  List<TajweedRule> _detectApplicableRules(
    String wordText,
    String phonemes,
    Map<String, dynamic> context,
  ) {
    final rules = <TajweedRule>[];

    // Check for Madd patterns
    if (_hasMaddAsli(phonemes)) rules.add(TajweedRule.maddAsli);
    if (_hasMaddMunfasil(wordText, phonemes, context)) rules.add(TajweedRule.maddMunfasil);
    if (_hasMaddMuttasil(wordText, phonemes, context)) rules.add(TajweedRule.maddMuttasil);
    if (_hasMaddLazim(phonemes)) rules.add(TajweedRule.maddLazim);
    if (_hasMaddBadl(wordText, phonemes)) rules.add(TajweedRule.maddBadl);
    if (_hasMaddAridh(wordText, phonemes, context)) rules.add(TajweedRule.maddAridh);
    if (_hasMaddLeen(wordText, phonemes, context)) rules.add(TajweedRule.maddLeen);

    // Check for Ghunna (shaddah on noon/meem)
    if (_hasGhunna(phonemes)) rules.add(TajweedRule.ghunna);

    // Check for Qalqalah letters (ق ط ب ج د) with sukoon
    if (_hasQalqalah(phonemes)) rules.add(TajweedRule.qalqalah);

    // Check for Noon Saakinah/Tanween rules
    final noonRules = _detectNoonRules(wordText, phonemes, context);
    rules.addAll(noonRules);

    return rules;
  }

  /// Analyze a specific Tajweed rule against acoustic data
  TajweedAnalysisResult _analyzeRule({
    required TajweedRule rule,
    required String wordText,
    required String phonemes,
    required List<rq.PhonemeAlignment> alignments,
    required Map<String, dynamic> context,
  }) {
    switch (rule) {
      case TajweedRule.maddAsli:
      case TajweedRule.maddMunfasil:
      case TajweedRule.maddMuttasil:
      case TajweedRule.maddLazim:
      case TajweedRule.maddBadl:
      case TajweedRule.maddAridh:
      case TajweedRule.maddLeen:
        return _analyzeMadd(rule, phonemes, alignments);
      case TajweedRule.ghunna:
        return _analyzeGhunna(phonemes, alignments);
      case TajweedRule.qalqalah:
        return _analyzeQalqalah(phonemes, alignments);
      case TajweedRule.ikhfa:
      case TajweedRule.idgham:
      case TajweedRule.izhar:
      case TajweedRule.iqlab:
        return _analyzeNoonRule(rule, phonemes, alignments, context);
      case TajweedRule.waqf:
        return _analyzeWaqf(phonemes, alignments, context);
    }
  }

  /// Analyze Madd elongation rules
  TajweedAnalysisResult _analyzeMadd(
    TajweedRule rule,
    String phonemes,
    List<rq.PhonemeAlignment> alignments,
  ) {
    // Find madd vowels (alif, ya, waaw with elongation)
    int totalMaddMs = 0;
    int maddCount = 0;

    for (final align in alignments) {
      if (_isMaddVowel(align.phoneme)) {
        totalMaddMs += align.durationMs;
        maddCount++;
      }
    }

    if (maddCount == 0) {
      return TajweedAnalysisResult(
        rule: rule,
        passed: false,
        expectedMs: _getExpectedMaddMs(rule),
        actualMs: 0,
        deviationPercent: 100.0,
        detail: 'No madd vowel detected',
      );
    }

    final avgMaddMs = totalMaddMs ~/ maddCount;
    final expectedMs = _getExpectedMaddMs(rule);
    final deviation = ((avgMaddMs - expectedMs).abs() / expectedMs * 100);
    final passed = deviation <= (TajweedThresholds.toleranceFactor * 100);

    return TajweedAnalysisResult(
      rule: rule,
      passed: passed,
      expectedMs: expectedMs,
      actualMs: avgMaddMs,
      deviationPercent: deviation,
      detail: 'Avg madd duration: ${avgMaddMs}ms (expected ~${expectedMs}ms)',
    );
  }

  /// Analyze Ghunna (nasalization)
  TajweedAnalysisResult _analyzeGhunna(
    String phonemes,
    List<rq.PhonemeAlignment> alignments,
  ) {
    int totalGhunnaMs = 0;
    int ghunnaCount = 0;

    for (final align in alignments) {
      if (_isNasalPhoneme(align.phoneme) && _hasShaddah(align)) {
        totalGhunnaMs += align.durationMs;
        ghunnaCount++;
      }
    }

    if (ghunnaCount == 0) {
      return TajweedAnalysisResult(
        rule: TajweedRule.ghunna,
        passed: false,
        expectedMs: TajweedThresholds.ghunnaMin,
        actualMs: 0,
        deviationPercent: 100.0,
        detail: 'No ghunna detected',
      );
    }

    final avgGhunnaMs = totalGhunnaMs ~/ ghunnaCount;
    final expectedMs = (TajweedThresholds.ghunnaMin + TajweedThresholds.ghunnaMax) ~/ 2;
    final deviation = ((avgGhunnaMs - expectedMs).abs() / expectedMs * 100);
    final passed = deviation <= (TajweedThresholds.toleranceFactor * 100);

    return TajweedAnalysisResult(
      rule: TajweedRule.ghunna,
      passed: passed,
      expectedMs: expectedMs,
      actualMs: avgGhunnaMs,
      deviationPercent: deviation,
      detail: 'Ghunna duration: ${avgGhunnaMs}ms (expected ~${expectedMs}ms)',
    );
  }

  /// Analyze Qalqalah (echoing of 5 letters with sukoon)
  TajweedAnalysisResult _analyzeQalqalah(
    String phonemes,
    List<rq.PhonemeAlignment> alignments,
  ) {
    int totalQalqalahMs = 0;
    int qalqalahCount = 0;

    for (final align in alignments) {
      if (_isQalqalahLetter(align.phoneme) && _hasSukoon(align)) {
        // Qalqalah is measured by the release burst duration
        totalQalqalahMs += align.releaseDurationMs ?? align.durationMs;
        qalqalahCount++;
      }
    }

    if (qalqalahCount == 0) {
      return TajweedAnalysisResult(
        rule: TajweedRule.qalqalah,
        passed: false,
        expectedMs: TajweedThresholds.qalqalahMin,
        actualMs: 0,
        deviationPercent: 100.0,
        detail: 'No qalqalah letter with sukoon detected',
      );
    }

    final avgQalqalahMs = totalQalqalahMs ~/ qalqalahCount;
    final expectedMs = (TajweedThresholds.qalqalahMin + TajweedThresholds.qalqalahMax) ~/ 2;
    final deviation = ((avgQalqalahMs - expectedMs).abs() / expectedMs * 100);
    final passed = avgQalqalahMs >= TajweedThresholds.qalqalahMin &&
        avgQalqalahMs <= TajweedThresholds.qalqalahMax;

    return TajweedAnalysisResult(
      rule: TajweedRule.qalqalah,
      passed: passed,
      expectedMs: expectedMs,
      actualMs: avgQalqalahMs,
      deviationPercent: deviation,
      detail: 'Qalqalah release: ${avgQalqalahMs}ms (expected ${TajweedThresholds.qalqalahMin}-${TajweedThresholds.qalqalahMax}ms)',
    );
  }

  /// Analyze Noon Saakinah/Tanween rules (Ikhfa, Idgham, Izhar, Iqlab)
  TajweedAnalysisResult _analyzeNoonRule(
    TajweedRule rule,
    String phonemes,
    List<rq.PhonemeAlignment> alignments,
    Map<String, dynamic> context,
  ) {
    // These rules are primarily about articulation point transitions
    // We detect them by analyzing the transition between noon/tanween and next letter
    final nextLetter = context['nextLetter'] as String?;
    final hasNoonSaakinah = context['hasNoonSaakinah'] as bool? ?? false;
    final hasTanween = context['hasTanween'] as bool? ?? false;

    if (!hasNoonSaakinah && !hasTanween) {
      return TajweedAnalysisResult(
        rule: rule,
        passed: true,
        expectedMs: 0,
        actualMs: 0,
        deviationPercent: 0,
        detail: 'Not applicable (no noon saakinah/tanween)',
      );
    }

    // Check if next letter matches this rule's category
    final applies = _nextLetterMatchesRule(nextLetter, rule);
    if (!applies) {
      return TajweedAnalysisResult(
        rule: rule,
        passed: true,
        expectedMs: 0,
        actualMs: 0,
        deviationPercent: 0,
        detail: 'Next letter does not trigger this rule',
      );
    }

    // For acoustic verification, we measure the transition characteristics
    // Ikhfa: partial nasalization + partial articulation
    // Idgham: complete merging (no separate noon articulation)
    // Izhar: clear noon articulation, no nasalization
    // Iqlab: noon -> meem conversion with ghunna

    bool passed = false;
    String detail = '';

    switch (rule) {
      case TajweedRule.ikhfa:
        // Check for partial nasalization (25-75% nasal energy)
        passed = _checkPartialNasalization(alignments);
        detail = passed ? 'Proper partial nasalization' : 'Insufficient nasalization for ikhfa';
        break;
      case TajweedRule.idgham:
        // Check for complete merger (no distinct noon)
        passed = _checkIdghamMerger(alignments);
        detail = passed ? 'Complete idgham merger' : 'Noon still audible (incomplete idgham)';
        break;
      case TajweedRule.izhar:
        // Check for clear articulation without nasalization
        passed = _checkClearArticulation(alignments);
        detail = passed ? 'Clear noon articulation' : 'Nasalization detected (should be izhar)';
        break;
      case TajweedRule.iqlab:
        // Check for meem substitution with ghunna
        passed = _checkIqlabConversion(alignments);
        detail = passed ? 'Proper iqlab (noon->meem with ghunna)' : 'Missing meem conversion or ghunna';
        break;
    }

    return TajweedAnalysisResult(
      rule: rule,
      passed: passed,
      expectedMs: 0,
      actualMs: 0,
      deviationPercent: passed ? 0 : 50,
      detail: detail,
    );
  }

  /// Analyze Waqf (proper stopping)
  TajweedAnalysisResult _analyzeWaqf(
    String phonemes,
    List<rq.PhonemeAlignment> alignments,
    Map<String, dynamic> context,
  ) {
    final isEndOfAyah = context['isEndOfAyah'] as bool? ?? false;
    if (!isEndOfAyah) {
      return TajweedAnalysisResult(
        rule: TajweedRule.waqf,
        passed: true,
        expectedMs: 0,
        actualMs: 0,
        deviationPercent: 0,
        detail: 'Not end of ayah',
      );
    }

    // Check for proper waqf: release last vowel, apply sukoon
    final lastAlign = alignments.lastOrNull;
    if (lastAlign == null) {
      return TajweedAnalysisResult(
        rule: TajweedRule.waqf,
        passed: false,
        expectedMs: 0,
        actualMs: 0,
        deviationPercent: 100,
        detail: 'No alignment data',
      );
    }

    final passed = _hasProperWaqf(lastAlign);
    return TajweedAnalysisResult(
      rule: TajweedRule.waqf,
      passed: passed,
      expectedMs: 0,
      actualMs: 0,
      deviationPercent: passed ? 0 : 50,
      detail: passed ? 'Proper waqf (vowel released)' : 'Vowel not properly released at waqf',
    );
  }

  // ──────────────────────────────────────────────────────────────────
  // Helper methods for pattern detection
  // ──────────────────────────────────────────────────────────────────

  bool _hasMaddAsli(String phonemes) {
    // Natural madd: alif/ya/waaw after fatha/damma/kasra
    return RegExp(r'[aeiou][اوي]').hasMatch(phonemes);
  }

  bool _hasMaddMunfasil(String word, String phonemes, Map context) {
    // Separated madd: madd letter at end of word, hamza at start of next
    final nextWord = context['nextWord'] as String?;
    return word.endsWith(RegExp(r'[اوي]')) && nextWord?.startsWith('أ') == true;
  }

  bool _hasMaddMuttasil(String word, String phonemes, Map context) {
    // Connected madd: madd letter followed by hamza in same word
    return RegExp(r'[اوي]أ').hasMatch(word);
  }

  bool _hasMaddLazim(String phonemes) {
    // Necessary madd: shaddah on madd letter or sukun after madd in same word
    return RegExp(r'[اوي][ّْ]').hasMatch(phonemes);
  }

  bool _hasMaddBadl(String word, String phonemes) {
    // Substitute madd: hamza before madd letter
    return RegExp(r'أ[اوي]').hasMatch(word);
  }

  bool _hasMaddAridh(String word, String phonemes, Map context) {
    // Temporary madd for pause: madd letter before pause
    return context['isEndOfAyah'] == true && RegExp(r'[اوي]$').hasMatch(word);
  }

  bool _hasMaddLeen(String word, String phonemes, Map context) {
    // Leen madd: ya/waaw saakinah after fatha, before pause
    return context['isEndOfAyah'] == true && RegExp(r'[يو]ْ').hasMatch(phonemes);
  }

  bool _hasGhunna(String phonemes) {
    // Shaddah on noon or meem
    return RegExp(r'[نم]ّ').hasMatch(phonemes);
  }

  bool _hasQalqalah(String phonemes) {
    // Qalqalah letters (ق ط ب ج د) with sukoon
    return RegExp(r'[قطبجد]ْ').hasMatch(phonemes);
  }

  List<TajweedRule> _detectNoonRules(String word, String phonemes, Map context) {
    final rules = <TajweedRule>[];
    final hasNoon = RegExp(r'نْ|نّ|ً|ٍ|ٌ').hasMatch(phonemes);
    if (!hasNoon) return rules;

    final nextLetter = context['nextLetter'] as String?;
    if (nextLetter == null) return rules;

    // Ikhfa letters (15): ت ث ج د ذ ز س ش ص ض ط ظ ف ق ك
    const ikhfaLetters = 'تثجذزسشصضطظفقك';
    // Idgham letters (6): ي ن م و ل ر
    const idghamLetters = 'ينمولر';
    // Izhar letters (6): ء ه ع ح غ خ
    const izharLetters = 'ءهعحغخ';
    // Iqlab: ب

    if (ikhfaLetters.contains(nextLetter)) rules.add(TajweedRule.ikhfa);
    if (idghamLetters.contains(nextLetter)) rules.add(TajweedRule.idgham);
    if (izharLetters.contains(nextLetter)) rules.add(TajweedRule.izhar);
    if (nextLetter == 'ب') rules.add(TajweedRule.iqlab);

    return rules;
  }

  bool _nextLetterMatchesRule(String? nextLetter, TajweedRule rule) {
    if (nextLetter == null) return false;
    switch (rule) {
      case TajweedRule.ikhfa:
        return 'تثجذزسشصضطظفقك'.contains(nextLetter);
      case TajweedRule.idgham:
        return 'ينمولر'.contains(nextLetter);
      case TajweedRule.izhar:
        return 'ءهعحغخ'.contains(nextLetter);
      case TajweedRule.iqlab:
        return nextLetter == 'ب';
      default:
        return false;
    }
  }

  int _getExpectedMaddMs(TajweedRule rule) {
    switch (rule) {
      case TajweedRule.maddAsli:
        return (TajweedThresholds.maddAsliMin + TajweedThresholds.maddAsliMax) ~/ 2;
      case TajweedRule.maddMunfasil:
        return (TajweedThresholds.maddMunfasilMin + TajweedThresholds.maddMunfasilMax) ~/ 2;
      case TajweedRule.maddMuttasil:
        return (TajweedThresholds.maddMuttasilMin + TajweedThresholds.maddMuttasilMax) ~/ 2;
      case TajweedRule.maddLazim:
        return (TajweedThresholds.maddLazimMin + TajweedThresholds.maddLazimMax) ~/ 2;
      case TajweedRule.maddBadl:
        return (TajweedThresholds.maddAsliMin + TajweedThresholds.maddAsliMax) ~/ 2;
      case TajweedRule.maddAridh:
        return (TajweedThresholds.maddMunfasilMin + TajweedThresholds.maddMunfasilMax) ~/ 2;
      case TajweedRule.maddLeen:
        return (TajweedThresholds.maddAsliMin + TajweedThresholds.maddAsliMax) ~/ 2;
      default:
        return TajweedThresholds.harakahMs * 2;
    }
  }

  bool _isMaddVowel(String phoneme) {
    // Alif, Ya, Waaw as madd letters
    return RegExp(r'[اوي]').hasMatch(phoneme);
  }

  bool _isNasalPhoneme(String phoneme) {
    return phoneme == 'ن' || phoneme == 'م';
  }

  bool _hasShaddah(rq.PhonemeAlignment align) {
    return align.phoneme.contains('ّ') || align.features?['shaddah'] == true;
  }

  bool _hasSukoon(rq.PhonemeAlignment align) {
    return align.phoneme.contains('ْ') || align.features?['sukoon'] == true;
  }

  bool _isQalqalahLetter(String phoneme) {
    return 'قطبجد'.contains(phoneme);
  }

  bool _checkPartialNasalization(List<rq.PhonemeAlignment> alignments) {
    // Ikhfa: 25-75% nasal energy during transition
    // This would need spectral analysis - simplified check
    return true; // Placeholder
  }

  bool _checkIdghamMerger(List<rq.PhonemeAlignment> alignments) {
    // Idgham: noon completely merges, no separate articulation
    return true; // Placeholder
  }

  bool _checkClearArticulation(List<rq.PhonemeAlignment> alignments) {
    // Izhar: clear noon, no nasalization
    return true; // Placeholder
  }

  bool _checkIqlabConversion(List<rq.PhonemeAlignment> alignments) {
    // Iqlab: noon -> meem with ghunna
    return true; // Placeholder
  }

  bool _hasProperWaqf(rq.PhonemeAlignment lastAlign) {
    // Proper waqf: last vowel released (duration near 0)
    return lastAlign.durationMs < 100;
  }
}