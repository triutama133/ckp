/// Repairs the typos people make when they type fast, so "mkan siang 25rb",
/// "bnsin 50rb" and "gjian 5jt" are read as makan, bensin and gajian.
///
/// Only typos that cannot be another real word are repaired: vowels dropped
/// from a word ("mkan", "bnsin") or a letter typed twice ("makaan"). A word that
/// is already known is never touched, a capitalised name is skipped, and a
/// word that could mean two known words is left alone.
library;

/// Words of [text] that look like a typo of a word in [vocabulary], mapped to
/// the word they most likely meant.
Map<String, String> typoCorrections(String text, Set<String> vocabulary) {
  final fixes = <String, String>{};
  final words = RegExp(r'[A-Za-z]{4,}').allMatches(text).toList();
  for (var i = 0; i < words.length; i++) {
    final raw = words[i].group(0)!;
    // A capital in the middle of a sentence is a name ("Budi"), not a typo.
    if (raw[0] != raw[0].toLowerCase() && words[i].start > 0) continue;
    final word = raw.toLowerCase();
    if (vocabulary.contains(word)) continue;
    final found = <String>{};
    for (final known in vocabulary) {
      if (known.length < 4 || known[0] != word[0]) continue;
      if (_isTypoOf(word, known)) found.add(known);
    }
    if (found.length == 1) fixes[raw] = found.first;
  }
  return fixes;
}

/// [text] with its typos repaired, or null when nothing needed repairing.
String? fixTypos(String text, Set<String> vocabulary) {
  final fixes = typoCorrections(text, vocabulary);
  if (fixes.isEmpty) return null;
  var out = text;
  fixes.forEach((typo, word) {
    out = out.replaceAllMapped(
      RegExp('(?<![A-Za-z])${RegExp.escape(typo)}(?![A-Za-z])'),
      (_) => word,
    );
  });
  return out == text ? null : out;
}

bool _isVowel(String c) => 'aeiou'.contains(c);

bool _isTypoOf(String word, String known) {
  if (word == known) return false;
  // Letters dropped: only vowels, so "mkan" and "bnsin" qualify but "bayam"
  // (a vegetable) is not read as "bayar".
  if (word.length < known.length &&
      known.length - word.length <= 2 &&
      word[word.length - 1] == known[known.length - 1] &&
      _isVowelDropped(word, known)) {
    return true;
  }
  // A letter typed twice: "makaan", "kopii".
  if (word.length == known.length + 1) {
    for (var i = 1; i < word.length; i++) {
      if (word[i] == word[i - 1] &&
          word.substring(0, i) + word.substring(i + 1) == known) {
        return true;
      }
    }
  }
  return false;
}

/// True when [known] becomes [word] by deleting vowels only (not the first
/// letter), keeping the order of the rest.
bool _isVowelDropped(String word, String known) {
  var w = 0;
  for (var k = 0; k < known.length; k++) {
    if (w < word.length && word[w] == known[k]) {
      w++;
    } else if (!_isVowel(known[k]) || k == 0) {
      return false;
    }
  }
  return w == word.length;
}
