import 'dart:convert';

import 'package:http/http.dart' as http;

import 'models.dart';
import 'rule_parser.dart' show controllableDomains;

/// Fallback opcional: LLM local via Ollama (ex.: qwen2.5:3b, llama3.2:3b)
/// rodando em algum PC da rede. Só é usado para trechos que as regras não
/// entenderam. Nada sai da rede local.
class LlmParser {
  LlmParser({required this.url, required this.model, http.Client? client})
      : _http = client ?? http.Client();

  final String url;
  final String model;
  final http.Client _http;

  Future<List<HaAction>> parse(String text, List<HaEntity> entities) async {
    final list = entities
        .where((e) => controllableDomains.contains(e.domain))
        .map((e) => '${e.id} | ${e.name}${e.area != null ? ' | ${e.area}' : ''}')
        .join('\n');
    const system = '''
Você converte comandos de casa inteligente em português para chamadas de serviço do Home Assistant.
Responda SOMENTE com JSON no formato:
{"actions":[{"service":"light.turn_off","entity_id":["light.x"],"data":{}}]}
Serviços permitidos: light.turn_on (data opcional: brightness_pct, color_name), light.turn_off,
switch.turn_on, switch.turn_off, scene.turn_on, script.turn_on, fan.turn_on, fan.turn_off,
cover.open_cover, cover.close_cover, cover.set_cover_position (data: position),
climate.turn_on, climate.turn_off, climate.set_temperature (data: temperature),
media_player.turn_on, media_player.turn_off.
Use apenas entity_id da lista fornecida. Se não entender, responda {"actions":[]}.''';
    final user = 'Entidades (entity_id | nome | área):\n$list\n\nComando: "$text"';

    final r = await _http
        .post(Uri.parse('${url.replaceAll(RegExp(r'/+$'), '')}/api/chat'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'model': model,
              'stream': false,
              'format': 'json',
              'options': {'temperature': 0},
              'messages': [
                {'role': 'system', 'content': system},
                {'role': 'user', 'content': user},
              ],
            }))
        .timeout(const Duration(seconds: 60));
    if (r.statusCode != 200) throw Exception('Ollama HTTP ${r.statusCode}');
    final content =
        (jsonDecode(utf8.decode(r.bodyBytes))['message']?['content'] as String?) ?? '{}';
    return validate(content, entities);
  }

  /// Valida a saída do LLM: só aceita entidades existentes e domínios permitidos.
  static List<HaAction> validate(String json, List<HaEntity> entities) {
    final ids = entities.map((e) => e.id).toSet();
    final out = <HaAction>[];
    final decoded = jsonDecode(json);
    final actions = decoded is Map ? decoded['actions'] : null;
    if (actions is! List) return out;
    for (final a in actions) {
      if (a is! Map) continue;
      final svc = (a['service'] as String?)?.split('.');
      if (svc == null || svc.length != 2 || !controllableDomains.contains(svc[0])) continue;
      final raw = a['entity_id'];
      final eids = (raw is List ? raw : [raw])
          .whereType<String>()
          .where((id) => ids.contains(id) && id.startsWith('${svc[0]}.'))
          .toList();
      if (eids.isEmpty) continue;
      final data = a['data'] is Map ? Map<String, dynamic>.from(a['data'] as Map) : <String, dynamic>{};
      out.add(HaAction(domain: svc[0], service: svc[1], entityIds: eids, data: data));
    }
    return out;
  }
}
