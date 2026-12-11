// Utilidades de texto em português: normalização, números por extenso e
// similaridade aproximada (para tolerar erros do reconhecimento de voz).

const _accentMap = {
  'á': 'a', 'à': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a',
  'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e',
  'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i',
  'ó': 'o', 'ò': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o',
  'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u',
  'ç': 'c', 'ñ': 'n',
};

String stripAccents(String s) {
  final b = StringBuffer();
  for (final ch in s.split('')) {
    b.write(_accentMap[ch] ?? ch);
  }
  return b.toString();
}

/// Minúsculas, sem acentos, sem pontuação (mantém dígitos, '%' e ',').
String normalizeKeepCommas(String s) => stripAccents(s.toLowerCase())
    .replaceAll(RegExp(r'[^a-z0-9%,\s]'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// Minúsculas, sem acentos e sem pontuação.
String normalize(String s) => normalizeKeepCommas(s).replaceAll(',', ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

List<String> tokenize(String s) =>
    normalize(s).split(' ').where((t) => t.isNotEmpty).toList();

int levenshtein(String a, String b) {
  if (a == b) return 0;
  if (a.isEmpty) return b.length;
  if (b.isEmpty) return a.length;
  var prev = List<int>.generate(b.length + 1, (i) => i);
  var cur = List<int>.filled(b.length + 1, 0);
  for (var i = 1; i <= a.length; i++) {
    cur[0] = i;
    for (var j = 1; j <= b.length; j++) {
      final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
      final del = prev[j] + 1, ins = cur[j - 1] + 1, sub = prev[j - 1] + cost;
      cur[j] = del < ins ? (del < sub ? del : sub) : (ins < sub ? ins : sub);
    }
    final tmp = prev;
    prev = cur;
    cur = tmp;
  }
  return prev[b.length];
}

/// 1.0 = idêntico, 0.0 = totalmente diferente. Também trata singular/plural.
double similarity(String a, String b) {
  if (a == b) return 1.0;
  final sa = singular(a), sb = singular(b);
  if (sa == sb) return 0.97;
  final maxLen = sa.length > sb.length ? sa.length : sb.length;
  if (maxLen == 0) return 0;
  return 1.0 - levenshtein(sa, sb) / maxLen;
}

/// Singularização simples para comparação ("lampadas" -> "lampada").
String singular(String w) {
  if (w.length <= 3) return w;
  if (w.endsWith('oes') || w.endsWith('aes')) {
    return '${w.substring(0, w.length - 3)}ao';
  }
  if (w.endsWith('ais')) return '${w.substring(0, w.length - 3)}al';
  if (w.endsWith('eis')) return '${w.substring(0, w.length - 3)}el';
  if (w.endsWith('res') || w.endsWith('zes') || w.endsWith('les')) {
    return w.substring(0, w.length - 2);
  }
  if (w.endsWith('s')) return w.substring(0, w.length - 1);
  return w;
}

const Map<String, int> _units = {
  'zero': 0, 'um': 1, 'uma': 1, 'dois': 2, 'duas': 2, 'tres': 3,
  'quatro': 4, 'cinco': 5, 'seis': 6, 'sete': 7, 'oito': 8, 'nove': 9,
  'dez': 10, 'onze': 11, 'doze': 12, 'treze': 13, 'quatorze': 14,
  'catorze': 14, 'quinze': 15, 'dezesseis': 16, 'dezasseis': 16,
  'dezessete': 17, 'dezassete': 17, 'dezoito': 18, 'dezenove': 19,
  'dezanove': 19,
};
const Map<String, int> _tens = {
  'vinte': 20, 'trinta': 30, 'quarenta': 40, 'cinquenta': 50,
  'sessenta': 60, 'setenta': 70, 'oitenta': 80, 'noventa': 90,
};

int? _wordValue(String w) =>
    _units[w] ?? _tens[w] ?? (w == 'cem' || w == 'cento' ? 100 : int.tryParse(w));

/// Converte números por extenso em dígitos ("vinte e cinco por cento" ->
/// "25 por cento"). Precisa rodar ANTES de dividir a frase por " e ".
/// "um/uma" isolados só viram número quando seguidos de unidade
/// (por cento, %, graus), para não confundir com artigo.
String wordsToNumbers(String normalized) {
  final t = normalized.split(' ');
  final out = <String>[];
  var i = 0;
  bool isUnitAhead(int k) =>
      k < t.length && (t[k] == 'por' || t[k] == '%' || t[k] == 'graus' || t[k] == 'porcento');
  while (i < t.length) {
    final v = _wordValue(t[i]);
    final isArticle = (t[i] == 'um' || t[i] == 'uma');
    final isPorCento = t[i] == 'cento' && i > 0 && t[i - 1] == 'por';
    if (v == null || isPorCento || (isArticle && !isUnitAhead(i + 1))) {
      out.add(t[i]);
      i++;
      continue;
    }
    var value = v;
    var j = i + 1;
    // "vinte e cinco", "cento e vinte e dois"
    while (j + 1 < t.length && t[j] == 'e') {
      final n = _wordValue(t[j + 1]);
      if (n == null) break;
      final ok = (value % 100 == 0 && n < 100) || (value % 10 == 0 && value < 100 && n < 10);
      if (!ok) break;
      value += n;
      j += 2;
    }
    out.add('$value');
    i = j;
  }
  return out.join(' ');
}

/// Números por extenso que o interpretador entende (para o vocabulário).
Set<String> get numberWords => {..._units.keys, ..._tens.keys, 'cem', 'cento'};
