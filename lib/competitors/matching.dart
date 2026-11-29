import 'dart:math' as math;

String normalize(String text) {
  var result = text
      .toLowerCase()
      .replaceAll(RegExp(r'[\u0640\u064b-\u065f\u0670]'), '')
      .replaceAll(RegExp('[أإآٱ]'), 'ا')
      .replaceAll('ى', 'ي')
      .replaceAll('ة', 'ه')
      .replaceAll('ؤ', 'و')
      .replaceAll('ئ', 'ي')
      .replaceAll('ک', 'ك')
      .replaceAll('ی', 'ي');
  for (var i = 0; i < 10; i++) {
    result = result
        .replaceAll('٠١٢٣٤٥٦٧٨٩'[i], '$i')
        .replaceAll('۰۱۲۳۴۵۶۷۸۹'[i], '$i');
  }
  return result.replaceAll(RegExp(r'[^a-z0-9\u0621-\u064a]+'), ' ').trim();
}

String compact(String input) => normalize(input).replaceAll(' ', '');

const _aliasNames = [
  ['بنده', 'باندا', 'بندا', 'panda', 'hyper panda', 'هايبر بنده'],
  ['العثيم', 'عثيم', 'othaim', 'al othaim', 'othaim markets'],
  ['التميمي', 'تميمي', 'tamimi', 'tamimi markets'],
  ['أسواق النخبة', 'elnokhba', 'al nokhba', 'النخبة'],
  ['كارفور', 'carrefour'],
  ['لولو', 'lulu', 'lulu hypermarket', 'لولو هايبر'],
  ['بن داود', 'bindawood', 'bin dawood'],
  ['الدانوب', 'دانوب', 'danube'],
  ['سوبر ماركت', 'سوبرماركت', 'supermarket', 'super market'],
  ['هايبر ماركت', 'هايبرماركت', 'hypermarket', 'hyper market'],
  ['بقالة', 'بقالات', 'بقاله', 'تموينات', 'grocery', 'convenience store'],
];
final _aliases = _aliasNames
    .map((group) => group.map(compact).toSet())
    .toList(growable: false);

enum MatchLevel {
  typo('إملائي محتمل'),
  alias('مرادف'),
  exact('مطابق');

  const MatchLevel(this.label);
  final String label;
}

class SearchTerm {
  SearchTerm(String input)
    : original = input.trim(),
      normalized = normalize(input),
      key = compact(input);
  final String original, normalized, key;

  static List<SearchTerm> parse(String raw) {
    final seen = <String>{};
    return raw
        .split(RegExp(r'[\n\r,،؛;|،]+'))
        .map(SearchTerm.new)
        .where((t) => t.key.isNotEmpty && seen.add(t.key))
        .toList();
  }

  MatchLevel? find(Iterable<String> labels, {bool fuzzy = true}) {
    var alias = false, typo = false;
    final options = _aliases
        .where((g) => g.contains(key))
        .expand((g) => g)
        .where((q) => q != key)
        .toSet();
    for (final label in labels) {
      final normalizedLabel = normalize(label);
      if (normalizedLabel.isEmpty) continue;
      final windows = pieces(normalizedLabel, key.length).toSet();
      if (windows.contains(key)) return MatchLevel.exact;
      if (options.any(windows.contains)) alias = true;
      if (fuzzy && key.length >= 4 && int.tryParse(key) == null && !alias) {
        final budget = key.length >= 9 ? 2 : 1;
        if (windows.any(
          (w) => w.length >= 3 && edits(key, w, budget) <= budget,
        )) {
          typo = true;
        }
      }
    }
    return alias
        ? MatchLevel.alias
        : typo
        ? MatchLevel.typo
        : null;
  }
}

Iterable<String> pieces(String normalized, int targetLength) sync* {
  final parts = normalized.split(' ');
  for (var start = 0; start < parts.length; start++) {
    var word = '';
    for (var i = start; i < parts.length; i++) {
      word += parts[i];
      yield word;
      // A one-token remainder is also yielded for long brand aliases.
      if (word.length >= targetLength + 7) break;
    }
  }
}

/// Optimal string alignment distance. Transposed neighboring letters count once.
int edits(String left, String right, int budget) {
  if ((left.length - right.length).abs() > budget) return budget + 1;
  var older = List<int>.filled(right.length + 1, 0);
  var prior = List<int>.generate(right.length + 1, (i) => i);
  for (var i = 1; i <= left.length; i++) {
    final row = List<int>.filled(right.length + 1, 0)..[0] = i;
    for (var j = 1; j <= right.length; j++) {
      final substitution = left[i - 1] == right[j - 1] ? 0 : 1;
      row[j] = math.min(
        math.min(row[j - 1] + 1, prior[j] + 1),
        prior[j - 1] + substitution,
      );
      if (i > 1 &&
          j > 1 &&
          left[i - 1] == right[j - 2] &&
          left[i - 2] == right[j - 1]) {
        row[j] = math.min(row[j], older[j - 2] + 1);
      }
    }
    older = prior;
    prior = row;
  }
  return prior.last;
}
