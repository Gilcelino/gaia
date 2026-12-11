import 'text_utils.dart';

/// Encontra uma frase de ativação ("olá gaia", "ei josé") dentro de um texto
/// reconhecido. Todas as palavras da frase precisam aparecer em sequência
/// (com tolerância a pequenos erros de reconhecimento).
class WakeMatcher {
  WakeMatcher(Iterable<String> phrases, {this.minSimilarity = 0.8})
      : phrases = phrases.map(tokenize).where((p) => p.isNotEmpty).toList()
          ..sort((a, b) => b.length.compareTo(a.length)); // frases longas primeiro

  final List<List<String>> phrases;
  final double minSimilarity;

  /// Todas as palavras usadas nas frases (para o interpretador ignorar).
  Set<String> get words => {for (final p in phrases) ...p};

  /// Índice (em [tokens]) logo após o fim da primeira frase encontrada, ou
  /// null se nenhuma frase aparece.
  int? matchEnd(List<String> tokens) => find(tokens)?.$2;

  /// (início, fim) da primeira frase encontrada em [tokens] (normalizados).
  (int, int)? find(List<String> tokens) {
    int? bestStart, bestEnd;
    for (final p in phrases) {
      for (var i = 0; i + p.length <= tokens.length; i++) {
        var ok = true;
        for (var k = 0; k < p.length; k++) {
          if (similarity(tokens[i + k], p[k]) < minSimilarity) {
            ok = false;
            break;
          }
        }
        if (ok) {
          // Primeira ocorrência; em empate, a frase mais longa (já ordenada).
          if (bestStart == null || i < bestStart) {
            bestStart = i;
            bestEnd = i + p.length;
          }
          break;
        }
      }
    }
    return bestStart == null ? null : (bestStart, bestEnd!);
  }

  bool matches(String text) => matchEnd(tokenize(text)) != null;

  /// Remove a frase de ativação (e o que veio antes dela) do começo do texto.
  /// "olá gaia acende a luz" -> "acende a luz". Só procura nas primeiras
  /// palavras, para não cortar um comando que cite o nome no meio.
  String strip(String text) {
    final t = text.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
    final norm = t.map(normalize).toList();
    final head = norm.length > 6 ? norm.sublist(0, 6) : norm;
    final end = matchEnd(head);
    if (end == null) return text.trim();
    return t.sublist(end).join(' ');
  }

  /// Saudações/interjeições que sobram quando o reconhecedor completo
  /// transcreve a frase de ativação de outro jeito ("olha gaia", "ei caia").
  static const _fillers = {
    'ola', 'olha', 'oi', 'ei', 'hei', 'hey', 'e', 'eh', 'ah', 'ai', 'alo', 'ok', 'okay',
  };

  /// Como [strip], mas também remove do começo restos da frase de ativação
  /// reconhecidos com erro ("olha caia acende a luz" -> "acende a luz").
  /// Se só sobrar resto da ativação, devolve "".
  String stripLoose(String text) {
    final t = strip(text).split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
    final wake = words;
    var i = 0;
    while (i < t.length && i < 4) {
      final w = normalize(t[i]);
      final looksLikeWake = _fillers.contains(w) ||
          wake.contains(w) ||
          (w.length >= 3 && wake.any((k) => k.length >= 3 && similarity(w, k) >= 0.6));
      if (!looksLikeWake) break;
      i++;
    }
    return t.sublist(i).join(' ');
  }
}
