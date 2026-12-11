import '../config.dart';
import '../ha/ha_client.dart';
import 'llm_parser.dart';
import 'models.dart';
import 'response_builder.dart';
import 'rule_parser.dart';

/// Resultado de um comando completo.
class ExecutionReport {
  ExecutionReport({required this.reply, required this.ok, required this.details});

  /// Frase curta para mostrar/falar ("Liguei Luz do Teto.").
  final String reply;

  /// true se pelo menos uma ação foi executada e nada falhou.
  final bool ok;

  /// Linhas técnicas (serviços chamados, erros).
  final List<String> details;
}

/// Encadeia: regras no aparelho -> (opcional) Ollama -> (opcional) Assist do HA.
/// Cada trecho da frase é resolvido e executado independentemente.
class CommandProcessor {
  CommandProcessor(this.config);

  final AppConfig config;
  HaClient? _ha;
  RuleParser? _rules;
  List<HaEntity> _entities = [];

  int get entityCount => _entities.length;

  /// Palavras dos comandos da casa (ver [RuleParser.vocabulary]).
  Set<String> get vocabulary => _rules?.vocabulary ?? const {};

  Future<void> refresh() async {
    _ha = HaClient(config.haUrl, config.haToken);
    final aliasMap = config.aliasMap;
    final raw = await _ha!.fetchEntities();
    final areas = await _ha!.fetchAreas();
    _entities = raw
        .map((e) => aliasMap.containsKey(e.id)
            ? HaEntity(id: e.id, name: e.name, area: e.area, aliases: aliasMap[e.id]!)
            : e)
        .toList();
    _rules = RuleParser(
      _entities,
      areas,
      config: RuleParserConfig(
        defaultArea: config.defaultArea.trim().isEmpty ? null : config.defaultArea.trim(),
        wakePhrases: [...config.wakePhraseList, config.assistantName, 'hey ${config.assistantName}'],
      ),
    );
  }

  /// Interpreta sem executar (útil para testar).
  Future<List<SegmentResult>> interpret(String text) async {
    if (_rules == null) await refresh();
    final results = _rules!.parse(text);
    final out = <SegmentResult>[];
    for (final r in results) {
      if (r.ok) {
        out.add(r);
        continue;
      }
      if (config.useOllama) {
        try {
          final llm = LlmParser(url: config.ollamaUrl, model: config.ollamaModel);
          final actions = await llm.parse(r.text, _entities);
          if (actions.isNotEmpty) {
            out.add(SegmentResult(r.text, actions: actions, source: 'ollama'));
            continue;
          }
        } catch (_) {/* cai para o próximo fallback */}
      }
      out.add(r);
    }
    return out;
  }

  /// Interpreta, executa e monta a resposta.
  Future<ExecutionReport> execute(String text) async {
    final details = <String>[];
    final said = <String>[];
    var failures = 0, successes = 0;
    final rb = ResponseBuilder(_entities);

    List<SegmentResult> results;
    try {
      results = await interpret(text);
    } catch (e) {
      return ExecutionReport(
          reply: 'Não consegui falar com o Home Assistant.', ok: false, details: ['$e']);
    }

    for (final r in results) {
      if (r.ok) {
        for (final a in r.actions) {
          try {
            await _ha!.callService(a);
            details.add('✔ ${r.source}: $a');
            said.add(rb.describe(a));
            successes++;
          } catch (e) {
            details.add('✖ $a -> $e');
            said.add('não consegui ${rb.describe(a).replaceFirst(RegExp(r'^\S+'), 'executar:')}');
            failures++;
          }
        }
      } else if (config.useHaAssist) {
        String? resp;
        try {
          resp = await _ha!.assist(r.text);
        } catch (_) {}
        if (resp != null) {
          details.add('✔ assist HA: "${r.text}" -> $resp');
          said.add(resp.replaceAll(RegExp(r'[.!]+$'), ''));
          successes++;
        } else {
          details.add('✖ "${r.text}": ${r.error}');
          said.add('não entendi "${r.text}"');
          failures++;
        }
      } else {
        details.add('✖ "${r.text}": ${r.error}');
        said.add('não entendi "${r.text}"');
        failures++;
      }
    }

    final reply = said.isEmpty ? 'Não entendi o comando.' : ResponseBuilder.sentence(said);
    return ExecutionReport(reply: reply, ok: successes > 0 && failures == 0, details: details);
  }
}
