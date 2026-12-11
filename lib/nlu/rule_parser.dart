// Analisador de comandos em português baseado em regras + busca aproximada
// nas entidades/áreas do Home Assistant. Roda 100% no aparelho, sem IA pesada,
// e funciona bem em hardware fraco.
//
// Exemplo:
//   "acenda ativa o cenário festa para a sala e desligue as lâmpadas da cozinha"
//   -> scene.turn_on(scene.festa_sala)
//   -> light.turn_off(light.cozinha_1, light.cozinha_2)

import 'models.dart';
import 'text_utils.dart';
import 'wake_matcher.dart';

enum Intent { on, off, toggle, open, close, stop, set, increase, decrease }

const Map<String, Intent> _verbs = {
  // ligar
  'liga': Intent.on, 'ligue': Intent.on, 'ligar': Intent.on, 'ligam': Intent.on,
  'acende': Intent.on, 'acenda': Intent.on, 'acender': Intent.on,
  'ascende': Intent.on, 'ascenda': Intent.on, 'acendam': Intent.on,
  'ativa': Intent.on, 'ative': Intent.on, 'ativar': Intent.on,
  'executa': Intent.on, 'execute': Intent.on, 'executar': Intent.on,
  'roda': Intent.on, 'rode': Intent.on, 'inicia': Intent.on, 'inicie': Intent.on,
  'aciona': Intent.on, 'acione': Intent.on, 'dispara': Intent.on, 'dispare': Intent.on,
  'coloque': Intent.set, 'coloca': Intent.set, 'colocar': Intent.set,
  // desligar
  'desliga': Intent.off, 'desligue': Intent.off, 'desligar': Intent.off,
  'apaga': Intent.off, 'apague': Intent.off, 'apagar': Intent.off,
  'desativa': Intent.off, 'desative': Intent.off, 'desativar': Intent.off,
  // alternar
  'alterna': Intent.toggle, 'alterne': Intent.toggle, 'inverte': Intent.toggle, 'inverta': Intent.toggle,
  // abrir / fechar / parar
  'abre': Intent.open, 'abra': Intent.open, 'abrir': Intent.open,
  'sobe': Intent.open, 'suba': Intent.open, 'levanta': Intent.open, 'levante': Intent.open,
  'fecha': Intent.close, 'feche': Intent.close, 'fechar': Intent.close,
  'desce': Intent.close, 'desca': Intent.close, 'abaixa': Intent.close, 'abaixe': Intent.close,
  'pare': Intent.stop, 'interrompe': Intent.stop, 'interrompa': Intent.stop,
  // ajustar
  'poe': Intent.set, 'ponha': Intent.set, 'deixa': Intent.set, 'deixe': Intent.set,
  'ajusta': Intent.set, 'ajuste': Intent.set, 'muda': Intent.set, 'mude': Intent.set,
  'define': Intent.set, 'defina': Intent.set, 'regula': Intent.set, 'regule': Intent.set,
  'configura': Intent.set, 'configure': Intent.set, 'troca': Intent.set, 'troque': Intent.set,
  'aumenta': Intent.increase, 'aumente': Intent.increase, 'clareia': Intent.increase, 'clareie': Intent.increase,
  'diminui': Intent.decrease, 'diminua': Intent.decrease, 'reduz': Intent.decrease, 'reduza': Intent.decrease,
  'escurece': Intent.decrease, 'escureca': Intent.decrease,
};

/// Palavras que indicam o tipo de dispositivo (domínio do HA).
const Map<String, String> _domainWords = {
  'luz': 'light', 'luzes': 'light', 'lampada': 'light', 'lampadas': 'light',
  'iluminacao': 'light', 'abajur': 'light', 'abajures': 'light', 'spot': 'light',
  'spots': 'light', 'led': 'light', 'leds': 'light', 'lustre': 'light',
  'luminaria': 'light', 'luminarias': 'light', 'refletor': 'light', 'fita': 'light',
  'tomada': 'switch', 'tomadas': 'switch', 'interruptor': 'switch', 'interruptores': 'switch',
  'cenario': 'scene', 'cenarios': 'scene', 'cena': 'scene', 'cenas': 'scene',
  'modo': 'scene', 'ambiente': 'scene',
  'script': 'script', 'scripts': 'script', 'rotina': 'script', 'rotinas': 'script',
  'ventilador': 'fan', 'ventiladores': 'fan',
  'cortina': 'cover', 'cortinas': 'cover', 'persiana': 'cover', 'persianas': 'cover',
  'toldo': 'cover', 'portao': 'cover',
  'ar': 'climate', 'condicionado': 'climate', 'climatizador': 'climate', 'aquecedor': 'climate',
  'tv': 'media_player', 'televisao': 'media_player', 'televisor': 'media_player',
};

/// Palavras de domínio genéricas ("luz", "cenário") são descartadas da busca
/// por nome; as específicas ("abajur", "persiana") também servem como nome.
const Set<String> _genericDomainWords = {
  'luz', 'luzes', 'lampada', 'lampadas', 'iluminacao', 'tomada', 'tomadas',
  'interruptor', 'interruptores', 'cenario', 'cenarios', 'cena', 'cenas', 'modo',
  'ambiente', 'script', 'scripts', 'rotina', 'rotinas', 'ar', 'condicionado',
};

const Set<String> _pluralMarkers = {
  'todas', 'todos', 'luzes', 'lampadas', 'tomadas', 'spots', 'leds', 'abajures',
  'luminarias', 'cortinas', 'persianas', 'ventiladores', 'interruptores',
};

const Set<String> _stopwords = {
  'a', 'o', 'as', 'os', 'da', 'do', 'das', 'dos', 'de', 'na', 'no', 'nas', 'nos',
  'em', 'para', 'pra', 'pro', 'por', 'favor', 'um', 'uma', 'e', 'me', 'que', 'ai',
  'agora', 'tambem', 'todas', 'todos', 'toda', 'todo', 'cento', 'porcento', '%',
  'graus', 'grau', 'brilho', 'intensidade', 'temperatura', 'cor', 'com', 'ao',
  'aos', 'pode', 'poderia', 'voce', 'gaia', 'gaya', 'caia', 'guaia', 'hey', 'ei',
  'oi', 'ola', 'rei',
  'ligado', 'ligada', 'desligado', 'desligada', 'maximo', 'minimo', 'metade',
  'posicao', 'velocidade', 'pouco', 'mais', 'menos', 'meu', 'minha', 'esse', 'essa',
  'este', 'esta', 'aquele', 'aquela', 'isso',
};

const Map<String, String> _colors = {
  'vermelho': 'red', 'vermelha': 'red', 'azul': 'blue', 'verde': 'green',
  'amarelo': 'yellow', 'amarela': 'yellow', 'branco': 'white', 'branca': 'white',
  'roxo': 'purple', 'roxa': 'purple', 'rosa': 'pink', 'laranja': 'orange',
  'lilas': 'violet', 'violeta': 'violet', 'ciano': 'cyan', 'quente': 'warm',
  'fria': 'cold', 'frio': 'cold', 'neutro': 'neutral', 'neutra': 'neutral',
  'amarelado': 'warm', 'amarelada': 'warm',
};

/// Tons de branco (temperatura de cor). "branco frio" e "branco quente" são
/// nomes compostos: o tom vence o "branco", em qualquer ordem.
const Map<String, int> _kelvin = {'warm': 2700, 'neutral': 4000, 'cold': 6000};

/// Cor de uma palavra, tolerando erros do reconhecimento ("braco", "banco"
/// -> branco). Palavras curtas precisam ser exatas.
String? _colorOf(String t) {
  final exact = _colors[t];
  if (exact != null) return exact;
  if (t.length < 5) return null;
  String? best;
  var bestSim = 0.0;
  for (final e in _colors.entries) {
    if (e.key.length < 5) continue;
    final sim = similarity(t, e.key);
    if (sim > bestSim) {
      bestSim = sim;
      best = e.value;
    }
  }
  return bestSim >= 0.8 ? best : null;
}

/// Domínios que podem ser controlados por voz (fechaduras e alarmes ficam
/// de fora de propósito, por segurança).
const Set<String> controllableDomains = {
  'light', 'switch', 'scene', 'script', 'fan', 'cover', 'climate',
  'media_player', 'input_boolean',
};

class RuleParserConfig {
  const RuleParserConfig({this.defaultArea, this.wakePhrases = const ['gaia']});

  /// Área usada quando o comando não diz o cômodo ("apague a luz").
  final String? defaultArea;

  /// Frases de ativação e o nome do assistente (removidos do começo do texto).
  final List<String> wakePhrases;
}

class _Seg {
  _Seg(this.text, this.tokens);
  final String text;
  final List<String> tokens;
  Intent? intent;
  bool hasOwnVerb = false;
  String? domain;
  String? area; // nome da área já normalizado
  bool plural = false;
  int? percent;
  int? temperature;
  String? color;
  List<String> residual = [];
}

class RuleParser {
  RuleParser(List<HaEntity> entities, List<String> areas, {this.config = const RuleParserConfig()})
      : entities = entities.where((e) => controllableDomains.contains(e.domain)).toList(),
        _areas = {for (final a in areas) normalize(a): tokenize(a)}..removeWhere((k, v) => k.isEmpty);

  final List<HaEntity> entities;
  final Map<String, List<String>> _areas; // área normalizada -> tokens
  final RuleParserConfig config;
  late final WakeMatcher _wake = WakeMatcher(config.wakePhrases);

  /// Palavras usadas nos nomes/apelidos dos dispositivos e nas áreas.
  late final Set<String> _entityWords = {
    for (final e in entities) ...e.nameTokens,
    for (final e in entities)
      for (final a in e.aliasTokens) ...a,
    for (final a in _areas.values) ...a,
  };
  bool _isEntityWord(String t) => _entityWords.contains(t);

  /// Todas as palavras (normalizadas, sem acento) que um comando pode ter:
  /// verbos, tipos de dispositivo, cores, números, ligações ("da", "para"),
  /// nomes dos dispositivos, apelidos e cômodos. O reconhecedor de voz é
  /// limitado a elas, o que evita trocas como "abajur" -> "a baio".
  Set<String> get vocabulary => {
        ..._verbs.keys,
        ..._domainWords.keys,
        ..._pluralMarkers,
        ..._stopwords,
        ..._colors.keys,
        ...numberWords,
        'por', 'cento', 'graus', 'tudo', 'casa', 'brilho', 'branco', 'branca',
        ..._entityWords,
      }..removeWhere((w) => w.isEmpty || w == '%');

  List<SegmentResult> parse(String rawText) {
    var text = wordsToNumbers(normalizeKeepCommas(rawText));
    text = _stripWakeWord(text);
    final pieces = text
        .split(RegExp(r'\s*,\s*|\s+e\s+(?:tambem\s+|depois\s+)?|\s+depois\s+|\s+em seguida\s+|\s+tambem\s+'))
        .map((s) => normalize(s))
        .where((s) => s.isNotEmpty)
        .expand(_splitOnVerbs)
        .toList();

    final segs = pieces.map((p) => _analyze(p)).toList();
    _inheritContext(segs);
    return segs.map(_resolve).toList();
  }

  /// "desligue a luz do quarto feche a persiana" -> dois trechos.
  /// Verbos seguidos ("acenda ativa o cenário") continuam num trecho só.
  Iterable<String> _splitOnVerbs(String piece) sync* {
    final t = piece.split(' ');
    var start = 0;
    var sawVerb = false, sawContent = false;
    for (var i = 0; i < t.length; i++) {
      if (_verbs.containsKey(t[i])) {
        if (sawVerb && sawContent) {
          yield t.sublist(start, i).join(' ');
          start = i;
          sawContent = false;
        }
        sawVerb = true;
      } else if (sawVerb && !_stopwords.contains(t[i])) {
        sawContent = true;
      }
    }
    yield t.sublist(start).join(' ');
  }

  String _stripWakeWord(String text) => _wake.strip(text);

  _Seg _analyze(String text) {
    final tokens = text.split(' ');
    final s = _Seg(text, tokens);
    final used = List<bool>.filled(tokens.length, false);

    // Verbo: usa o ÚLTIMO verbo do trecho ("acenda ativa o cenário" -> ativa).
    for (var i = 0; i < tokens.length; i++) {
      final v = _verbs[tokens[i]];
      if (v != null) {
        s.intent = v;
        s.hasOwnVerb = true;
        used[i] = true;
      }
    }

    // Área: maior sequência de palavras que bate com alguma área do HA.
    var bestLen = 0;
    for (final entry in _areas.entries) {
      final at = entry.value;
      for (var i = 0; i + at.length <= tokens.length; i++) {
        var match = true;
        for (var k = 0; k < at.length; k++) {
          final sim = similarity(tokens[i + k], at[k]);
          if (sim < (at[k].length <= 4 ? 1.0 : 0.85)) {
            match = false;
            break;
          }
        }
        if (match && at.length > bestLen) {
          bestLen = at.length;
          s.area = entry.key;
          for (var k = 0; k < at.length; k++) {
            used[i + k] = true;
          }
        }
      }
    }

    // Domínio, plural, valores, cores.
    for (var i = 0; i < tokens.length; i++) {
      final t = tokens[i];
      if (_pluralMarkers.contains(t)) s.plural = true;
      if (used[i]) continue; // já é verbo ou parte do nome da área ("quarto 2")
      final d = _domainWords[t];
      if (d != null) {
        // "ar condicionado": só considera "ar" seguido de "condicionado".
        if (t == 'ar' && !(i + 1 < tokens.length && tokens[i + 1] == 'condicionado')) continue;
        s.domain ??= d;
        if (_genericDomainWords.contains(t)) used[i] = true;
        continue;
      }
      // Só aceita cor aproximada se a palavra não fizer parte do nome de um
      // dispositivo ("banco" pode ser a "luz do banco").
      final c = _colors[t] ?? (_isEntityWord(t) ? null : _colorOf(t));
      if (c != null) {
        // "branco frio": o tom (frio/quente/neutro) vence o "branco".
        if (!(c == 'white' && _kelvin.containsKey(s.color))) s.color = c;
        used[i] = true;
        continue;
      }
      final n = int.tryParse(t.replaceAll('%', ''));
      if (n != null) {
        used[i] = true;
        final next = i + 1 < tokens.length ? tokens[i + 1] : '';
        if (t.endsWith('%') || next == 'por' || next == 'porcento' || next == '%') {
          s.percent = n.clamp(0, 100);
        } else if (next == 'graus' || next == 'grau') {
          s.temperature = n;
        } else {
          s.percent ??= n.clamp(0, 100);
        }
      }
      if (t == 'maximo') s.percent = 100;
      if (t == 'metade') s.percent = 50;
      if (t == 'minimo') s.percent = 5;
    }

    for (var i = 0; i < tokens.length; i++) {
      if (!used[i] && !_stopwords.contains(tokens[i])) s.residual.add(tokens[i]);
    }
    return s;
  }

  /// Trechos sem verbo herdam o verbo anterior ("acenda a luz da sala e da
  /// cozinha"). Trechos sem área podem pegar a área do trecho seguinte
  /// ("acenda a luz e o ventilador da sala").
  void _inheritContext(List<_Seg> segs) {
    for (var i = 0; i < segs.length; i++) {
      final s = segs[i];
      if (i > 0 && !s.hasOwnVerb) {
        final p = segs[i - 1];
        s.intent ??= p.intent;
        if (s.domain == null && s.residual.isEmpty) s.domain = p.domain;
        // Só herda brilho/cor se o trecho não disse nenhum valor próprio:
        // "abajur em branco quente e a cozinha em 50%" não pinta a cozinha.
        if (s.percent == null && s.color == null && s.temperature == null) {
          s.percent = p.percent;
          s.color = p.color;
        }
      }
    }
    for (var i = segs.length - 2; i >= 0; i--) {
      final s = segs[i], n = segs[i + 1];
      if (s.area == null && s.residual.isEmpty && n.area != null && !n.hasOwnVerb) {
        s.area = n.area;
      }
    }
  }

  SegmentResult _resolve(_Seg s) {
    if (s.intent == null) {
      if (s.percent != null || s.color != null || s.temperature != null) {
        s.intent = Intent.set;
      } else {
        return SegmentResult(s.text, error: 'não entendi a ação (ligar, desligar, ativar...)');
      }
    }
    // "abaixa a luz" = diminuir brilho, não fechar.
    if (s.domain == 'light' && s.intent == Intent.close) s.intent = Intent.decrease;

    final targets = _findTargets(s);
    if (targets.isEmpty) {
      return SegmentResult(s.text, error: 'não encontrei o dispositivo/cenário');
    }

    final grouped = <String, HaAction>{};
    for (final e in targets) {
      final svc = _serviceFor(e.domain, s);
      if (svc == null) continue;
      final key = '${e.domain}.${svc.$1}|${svc.$2}';
      grouped.putIfAbsent(
          key, () => HaAction(domain: e.domain, service: svc.$1, entityIds: [], data: svc.$2));
      grouped[key]!.entityIds.add(e.id);
    }
    if (grouped.isEmpty) {
      return SegmentResult(s.text, error: 'ação não suportada para esse dispositivo');
    }
    return SegmentResult(s.text, actions: grouped.values.toList());
  }

  List<HaEntity> _candidatePool(_Seg s) {
    final intentDomains = switch (s.intent!) {
      Intent.on => controllableDomains,
      Intent.off || Intent.toggle =>
        controllableDomains.difference({'scene', 'script'}),
      Intent.open || Intent.close || Intent.stop => {'cover'},
      Intent.set => {'light', 'cover', 'fan', 'climate', 'media_player'},
      Intent.increase || Intent.decrease => {'light', 'fan', 'cover', 'media_player', 'climate'},
    };
    return entities.where((e) {
      if (!intentDomains.contains(e.domain)) return false;
      if (s.domain == null) return true;
      if (e.domain == s.domain) return true;
      // Luz ligada por relé/tomada inteligente: switch com "luz" no nome.
      if (s.domain == 'light' && e.domain == 'switch') {
        return e.nameTokens.any((t) => _domainWords[t] == 'light');
      }
      return false;
    }).toList();
  }

  bool _inArea(HaEntity e, String area) {
    if (e.area != null && normalize(e.area!) == area) return true;
    final at = _areas[area] ?? tokenize(area);
    return at.every((a) => e.nameTokens.any((n) => similarity(n, a) >= 0.85));
  }

  List<HaEntity> _findTargets(_Seg s) {
    final pool = _candidatePool(s);
    final area = s.area ?? (config.defaultArea != null ? normalize(config.defaultArea!) : null);

    // Sem nome específico: "as lâmpadas da cozinha", "a luz da sala".
    if (s.residual.isEmpty) {
      if (area == null) {
        // "desligue todas as luzes" (sem área) => todas do domínio
        if (s.domain == null) return [];
        final sameDomain = pool.where((e) => e.domain == s.domain).toList();
        // "todas as luzes", ou só existe um ("feche a persiana").
        if (s.plural || sameDomain.length == 1) return sameDomain;
        return [];
      }
      final dom = s.domain ?? 'light';
      final inArea = pool
          .where((e) => (e.domain == dom || (dom == 'light' && e.domain == 'switch')) && _inArea(e, area))
          .toList();
      // "a luz da sala" (singular) e existe um dispositivo chamado só
      // "Luz Sala": é ele, não todas as luzes da sala (ex.: o abajur).
      if (!s.plural) {
        final areaTokens = _areas[area] ?? tokenize(area);
        final plain = inArea.where((e) => e.nameTokens
            .where((t) => !_stopwords.contains(t) && !areaTokens.contains(t))
            .every(_genericDomainWords.contains)).toList();
        if (plain.isNotEmpty) return plain;
      }
      return inArea;
    }

    // Com nome: pontua cada entidade.
    final areaTokens = area != null ? (_areas[area] ?? tokenize(area)) : const <String>[];
    final scored = <(HaEntity, double)>[];
    for (final e in pool) {
      var best = 0.0;
      for (final nameTokens in [e.nameTokens, ...e.aliasTokens]) {
        final ownArea = e.area != null ? tokenize(e.area!) : const <String>[];
        final n = nameTokens
            .where((t) =>
                !_stopwords.contains(t) &&
                !_genericDomainWords.contains(t) &&
                !areaTokens.any((a) => similarity(a, t) >= 0.85) &&
                !ownArea.contains(t))
            .toList();
        final sc = _dice(s.residual, n);
        if (sc > best) best = sc;
      }
      if (best <= 0) continue;
      if (area != null) {
        if (_inArea(e, area)) {
          best += 0.3;
        } else if (e.area != null || _mentionsOtherArea(e, area)) {
          best -= 0.5;
        }
      }
      if (s.domain != null && e.domain == s.domain) best += 0.1;
      scored.add((e, best));
    }
    scored.sort((a, b) => b.$2.compareTo(a.$2));
    if (scored.isEmpty || scored.first.$2 < 0.5) {
      // Só disse o tipo ("feche a persiana") e nenhum nome bateu: trata
      // como genérico ("cortina do quarto" também é persiana).
      if (s.residual.every(_domainWords.containsKey)) {
        s.residual = [];
        return _findTargets(s);
      }
      return [];
    }
    final top = scored.first.$2;
    return scored.where((x) => x.$2 >= top - 0.01).map((x) => x.$1).toList();
  }

  bool _mentionsOtherArea(HaEntity e, String area) => _areas.keys
      .where((a) => a != area)
      .any((a) => _areas[a]!.every((t) => e.nameTokens.contains(t)));

  /// Coeficiente de Dice com comparação aproximada de palavras.
  double _dice(List<String> q, List<String> n) {
    if (q.isEmpty || n.isEmpty) return 0;
    var m = 0.0;
    for (final a in q) {
      var best = 0.0;
      for (final b in n) {
        final sim = similarity(a, b);
        if (sim > best) best = sim;
      }
      if (best >= 0.8) m += best;
    }
    return 2 * m / (q.length + n.length);
  }

  /// Retorna (serviço, dados) para o domínio + intenção.
  (String, Map<String, dynamic>)? _serviceFor(String domain, _Seg s) {
    final p = s.percent;
    switch (domain) {
      case 'scene':
        return s.intent == Intent.on || s.intent == Intent.set ? ('turn_on', {}) : null;
      case 'script':
        return s.intent == Intent.on || s.intent == Intent.set ? ('turn_on', {}) : null;
      case 'light':
        final data = <String, dynamic>{};
        if (p != null) data['brightness_pct'] = p;
        // Temperatura de cor: o HA atual só aceita "color_temp_kelvin" (o
        // antigo "kelvin" foi removido e fazia o comando falhar).
        final kelvin = _kelvin[s.color];
        if (kelvin != null) {
          data['color_temp_kelvin'] = kelvin;
        } else if (s.color != null) {
          data['color_name'] = s.color;
        }
        return switch (s.intent!) {
          Intent.on || Intent.set => ('turn_on', data),
          Intent.off => ('turn_off', {}),
          Intent.toggle => ('toggle', {}),
          Intent.increase => ('turn_on', {'brightness_step_pct': p ?? 20}),
          Intent.decrease => ('turn_on', {'brightness_step_pct': -(p ?? 20)}),
          _ => null,
        };
      case 'cover':
        return switch (s.intent!) {
          Intent.on || Intent.open => p != null ? ('set_cover_position', {'position': p}) : ('open_cover', {}),
          Intent.off || Intent.close => ('close_cover', {}),
          Intent.stop => ('stop_cover', {}),
          Intent.toggle => ('toggle', {}),
          Intent.set => p != null ? ('set_cover_position', {'position': p}) : null,
          _ => null,
        };
      case 'fan':
        return switch (s.intent!) {
          Intent.on || Intent.set => p != null ? ('set_percentage', {'percentage': p}) : ('turn_on', {}),
          Intent.off => ('turn_off', {}),
          Intent.toggle => ('toggle', {}),
          Intent.increase => ('increase_speed', {}),
          Intent.decrease => ('decrease_speed', {}),
          _ => null,
        };
      case 'climate':
        final t = s.temperature ?? (s.intent == Intent.set ? p : null);
        return switch (s.intent!) {
          Intent.set when t != null => ('set_temperature', {'temperature': t}),
          Intent.on => t != null ? ('set_temperature', {'temperature': t}) : ('turn_on', {}),
          Intent.off => ('turn_off', {}),
          _ => null,
        };
      case 'media_player':
        return switch (s.intent!) {
          Intent.on => ('turn_on', {}),
          Intent.off => ('turn_off', {}),
          Intent.toggle => ('toggle', {}),
          Intent.set when p != null => ('volume_set', {'volume_level': p / 100}),
          Intent.increase => ('volume_up', {}),
          Intent.decrease => ('volume_down', {}),
          _ => null,
        };
      default: // switch, input_boolean
        return switch (s.intent!) {
          Intent.on || Intent.open => ('turn_on', {}),
          Intent.off || Intent.close => ('turn_off', {}),
          Intent.toggle => ('toggle', {}),
          _ => null,
        };
    }
  }
}
