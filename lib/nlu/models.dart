import 'text_utils.dart';

/// Entidade do Home Assistant (somente o que o parser precisa).
class HaEntity {
  HaEntity({required this.id, required this.name, this.area, this.aliases = const []})
      : nameTokens = tokenize(name),
        aliasTokens = aliases.map(tokenize).toList();

  final String id;
  final String name;
  final String? area;
  final List<String> aliases;
  final List<String> nameTokens;
  final List<List<String>> aliasTokens;

  String get domain => id.split('.').first;

  @override
  String toString() => '$id ($name${area != null ? ' @ $area' : ''})';
}

/// Uma chamada de serviço do Home Assistant.
class HaAction {
  HaAction({
    required this.domain,
    required this.service,
    required this.entityIds,
    Map<String, dynamic>? data,
  }) : data = data ?? {};

  final String domain;
  final String service;
  final List<String> entityIds;
  final Map<String, dynamic> data;

  Map<String, dynamic> toServiceBody() => {'entity_id': entityIds, ...data};

  Map<String, dynamic> toJson() =>
      {'service': '$domain.$service', 'entity_id': entityIds, 'data': data};

  @override
  String toString() =>
      '$domain.$service(${entityIds.join(', ')}${data.isEmpty ? '' : ', $data'})';
}

/// Resultado de um trecho da frase ("desligue as lâmpadas da cozinha").
class SegmentResult {
  SegmentResult(this.text, {this.actions = const [], this.error, this.source = 'regras'});

  final String text;
  final List<HaAction> actions;
  final String? error;
  final String source;

  bool get ok => actions.isNotEmpty && error == null;

  @override
  String toString() => ok ? '[$source] "$text" -> ${actions.join('; ')}' : '[erro] "$text": $error';
}
