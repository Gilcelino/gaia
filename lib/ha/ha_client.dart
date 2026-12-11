import 'dart:convert';

import 'package:http/http.dart' as http;

import '../nlu/models.dart';
import '../nlu/rule_parser.dart' show controllableDomains;

/// Cliente REST do Home Assistant (rede local, sem nuvem).
/// Token: Perfil do usuário no HA -> Segurança -> Tokens de acesso de longa duração.
class HaClient {
  HaClient(String baseUrl, this.token, {http.Client? client})
      : baseUrl = baseUrl.replaceAll(RegExp(r'/+$'), ''),
        _http = client ?? http.Client();

  final String baseUrl;
  final String token;
  final http.Client _http;

  Map<String, String> get _headers => {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      };

  Future<String> _renderTemplate(String template) async {
    final r = await _http
        .post(Uri.parse('$baseUrl/api/template'),
            headers: _headers, body: jsonEncode({'template': template}))
        .timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) {
      throw Exception('HA /api/template: HTTP ${r.statusCode} ${r.body}');
    }
    return utf8.decode(r.bodyBytes);
  }

  /// Entidades controláveis com nome amigável e área (inclusive área herdada
  /// do dispositivo). Usa template para não precisar de WebSocket.
  Future<List<HaEntity>> fetchEntities() async {
    final domains = controllableDomains.map((d) => "'$d'").join(',');
    final tpl = '{% for s in states if s.domain in [$domains] %}'
        '{{ s.entity_id }}\u0001{{ s.name }}\u0001{{ area_name(s.entity_id) or "" }}\u0002'
        '{% endfor %}';
    final out = await _renderTemplate(tpl);
    return out
        .split('\u0002')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .map((l) {
          final p = l.split('\u0001');
          return HaEntity(
            id: p[0].trim(),
            name: p.length > 1 && p[1].trim().isNotEmpty ? p[1].trim() : p[0],
            area: p.length > 2 && p[2].trim().isNotEmpty ? p[2].trim() : null,
          );
        })
        .toList();
  }

  Future<List<String>> fetchAreas() async {
    final out = await _renderTemplate(
        '{% for a in areas() %}{{ area_name(a) }}\u0002{% endfor %}');
    return out.split('\u0002').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
  }

  Future<void> callService(HaAction a) async {
    final r = await _http
        .post(Uri.parse('$baseUrl/api/services/${a.domain}/${a.service}'),
            headers: _headers, body: jsonEncode(a.toServiceBody()))
        .timeout(const Duration(seconds: 10));
    if (r.statusCode >= 300) {
      throw Exception('${a.domain}.${a.service}: HTTP ${r.statusCode} ${r.body}');
    }
  }

  /// Fallback: o próprio Assist do Home Assistant (offline, entende pt).
  /// Retorna a resposta falada do HA ou null se ele não entendeu.
  Future<String?> assist(String text, {String language = 'pt'}) async {
    final r = await _http
        .post(Uri.parse('$baseUrl/api/conversation/process'),
            headers: _headers, body: jsonEncode({'text': text, 'language': language}))
        .timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) return null;
    final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    final resp = j['response'] as Map<String, dynamic>?;
    if (resp == null || resp['response_type'] == 'error') return null;
    return (resp['speech']?['plain']?['speech'] as String?) ?? 'ok';
  }
}
