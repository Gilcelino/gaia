import 'models.dart';

/// Monta a frase falada/exibida depois de executar os comandos.
/// Ex.: "Ativei o cenário Festa Sala e desliguei Lâmpada Cozinha 1 e Lâmpada Cozinha 2."
class ResponseBuilder {
  ResponseBuilder(Iterable<HaEntity> entities) : _names = {for (final e in entities) e.id: e.name};

  final Map<String, String> _names;

  String _objects(List<String> ids) {
    final names = ids.map((id) => _names[id] ?? id).toList();
    if (names.length > 3) return '${names.length} dispositivos';
    return joinPt(names);
  }

  /// Frase curta para uma ação ("desliguei Abajur").
  String describe(HaAction a) {
    final obj = _objects(a.entityIds);
    final d = a.data;
    switch ('${a.domain}.${a.service}') {
      case 'scene.turn_on':
        return a.entityIds.length == 1 ? 'ativei o cenário $obj' : 'ativei os cenários $obj';
      case 'script.turn_on':
        return 'executei $obj';
      case 'cover.open_cover':
        return 'abri $obj';
      case 'cover.close_cover':
        return 'fechei $obj';
      case 'cover.stop_cover':
        return 'parei $obj';
      case 'cover.set_cover_position':
        return 'deixei $obj em ${d['position']}%';
      case 'climate.set_temperature':
        return 'ajustei $obj para ${d['temperature']} graus';
      case 'fan.set_percentage':
        return 'ajustei $obj para ${d['percentage']}%';
      case 'fan.increase_speed':
        return 'aumentei a velocidade de $obj';
      case 'fan.decrease_speed':
        return 'diminuí a velocidade de $obj';
      case 'media_player.volume_set':
        return 'ajustei o volume de $obj para ${((d['volume_level'] as num) * 100).round()}%';
      case 'media_player.volume_up':
        return 'aumentei o volume de $obj';
      case 'media_player.volume_down':
        return 'diminuí o volume de $obj';
    }
    if (a.service == 'turn_on') {
      if (d['brightness_step_pct'] is num) {
        return (d['brightness_step_pct'] as num) >= 0
            ? 'aumentei o brilho de $obj'
            : 'diminuí o brilho de $obj';
      }
      if (d['color_name'] != null || d['color_temp_kelvin'] != null) return 'mudei a cor de $obj';
      if (d['brightness_pct'] != null) return 'deixei $obj em ${d['brightness_pct']}%';
      return 'liguei $obj';
    }
    if (a.service == 'turn_off') return 'desliguei $obj';
    if (a.service == 'toggle') return 'alternei $obj';
    return 'executei ${a.domain}.${a.service} em $obj';
  }

  /// Junta várias partes numa frase única, com inicial maiúscula e ponto final.
  static String sentence(List<String> parts) {
    final p = parts.where((s) => s.trim().isNotEmpty).map((s) => s.trim()).toList();
    if (p.isEmpty) return '';
    var s = joinPt(p);
    s = s[0].toUpperCase() + s.substring(1);
    if (!RegExp(r'[.!?]$').hasMatch(s)) s += '.';
    return s;
  }
}

/// "a", "a e b", "a, b e c"
String joinPt(List<String> items) {
  if (items.isEmpty) return '';
  if (items.length == 1) return items.first;
  return '${items.sublist(0, items.length - 1).join(', ')} e ${items.last}';
}
