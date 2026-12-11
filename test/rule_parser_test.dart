import 'package:flutter_test/flutter_test.dart';
import 'package:gaia_voz/nlu/llm_parser.dart';
import 'package:gaia_voz/nlu/models.dart';
import 'package:gaia_voz/nlu/response_builder.dart';
import 'package:gaia_voz/nlu/rule_parser.dart';
import 'package:gaia_voz/nlu/text_utils.dart';

final entities = [
  HaEntity(id: 'light.cozinha_1', name: 'Lâmpada Cozinha 1', area: 'Cozinha'),
  HaEntity(id: 'light.cozinha_2', name: 'Lâmpada Cozinha 2', area: 'Cozinha'),
  HaEntity(id: 'light.sala_teto', name: 'Luz do Teto', area: 'Sala'),
  HaEntity(id: 'light.sala_abajur', name: 'Abajur', area: 'Sala'),
  HaEntity(id: 'light.quarto', name: 'Luz Quarto', area: 'Quarto'),
  HaEntity(id: 'switch.cafeteira', name: 'Cafeteira', area: 'Cozinha'),
  HaEntity(id: 'switch.luz_varanda', name: 'Luz Varanda', area: 'Varanda'),
  HaEntity(id: 'scene.festa_sala', name: 'Festa Sala'),
  HaEntity(id: 'scene.festa_cozinha', name: 'Festa Cozinha'),
  HaEntity(id: 'scene.cinema', name: 'Cinema', area: 'Sala'),
  HaEntity(id: 'cover.persiana_quarto', name: 'Persiana', area: 'Quarto'),
  HaEntity(id: 'climate.ar_quarto', name: 'Ar Condicionado', area: 'Quarto'),
  HaEntity(id: 'fan.ventilador_sala', name: 'Ventilador', area: 'Sala'),
];
const areas = ['Cozinha', 'Sala', 'Quarto', 'Varanda'];

List<String> run(String text, {String? defaultArea}) {
  final p = RuleParser(entities, areas, config: RuleParserConfig(defaultArea: defaultArea));
  return p.parse(text).expand((r) => r.ok ? r.actions.map((a) => a.toString()) : ['ERRO: ${r.text}']).toList();
}

void main() {
  test('números por extenso', () {
    expect(wordsToNumbers('coloque em vinte e cinco por cento'), 'coloque em 25 por cento');
    expect(wordsToNumbers('acenda uma luz e cinco'), 'acenda uma luz e 5');
    expect(wordsToNumbers('cem por cento'), '100 por cento');
  });

  test('exemplo principal com dois comandos', () {
    expect(run('hey gaia acenda ativa o cenário festa para a sala, e desligue as lâmpadas da cozinha'), [
      'scene.turn_on(scene.festa_sala)',
      'light.turn_off(light.cozinha_1, light.cozinha_2)',
    ]);
  });

  test('sem vírgula (como o Vosk entrega)', () {
    expect(run('ativa o cenário festa para a sala e desligue as lâmpadas da cozinha'), [
      'scene.turn_on(scene.festa_sala)',
      'light.turn_off(light.cozinha_1, light.cozinha_2)',
    ]);
  });

  test('herda o verbo', () {
    expect(run('acenda a luz da sala e da cozinha'), [
      'light.turn_on(light.sala_teto, light.sala_abajur)',
      'light.turn_on(light.cozinha_1, light.cozinha_2)',
    ]);
  });

  test('nome específico com área', () {
    expect(run('apague o abajur da sala'), ['light.turn_off(light.sala_abajur)']);
    expect(run('liga a luz do teto'), ['light.turn_on(light.sala_teto)']);
  });

  test('brilho e cor', () {
    expect(run('coloque a luz do quarto em cinquenta por cento'),
        ['light.turn_on(light.quarto, {brightness_pct: 50})']);
    expect(run('deixa o abajur azul'), ['light.turn_on(light.sala_abajur, {color_name: blue})']);
    expect(run('diminui a luz da sala'),
        ['light.turn_on(light.sala_teto, light.sala_abajur, {brightness_step_pct: -20})']);
  });

  test('tons de branco (nomes compostos e erros de reconhecimento)', () {
    const frio = ['light.turn_on(light.sala_abajur, {color_temp_kelvin: 6000})'];
    const quente = ['light.turn_on(light.sala_abajur, {color_temp_kelvin: 2700})'];
    expect(run('troque o abajur para branco frio'), frio);
    expect(run('troca o abajur para braco frio'), frio);
    expect(run('deixa o abajur frio branco'), frio);
    expect(run('coloque o abajur em branco quente'), quente);
    expect(run('deixa o abajur amarelado'), quente);
    expect(run('troque o abajur para banco'), ['light.turn_on(light.sala_abajur, {color_name: white})']);
    expect(run('troque o abajur para branco neutro'),
        ['light.turn_on(light.sala_abajur, {color_temp_kelvin: 4000})']);
  });

  test('switch e luz em relé', () {
    expect(run('liga a cafeteira'), ['switch.turn_on(switch.cafeteira)']);
    expect(run('acende a luz da varanda'), ['switch.turn_on(switch.luz_varanda)']);
  });

  test('cena sem área e erro de reconhecimento', () {
    expect(run('ativa o cinema'), ['scene.turn_on(scene.cinema)']);
    expect(run('ativa o cenario sinema'), ['scene.turn_on(scene.cinema)']);
  });

  test('persiana, ar e ventilador', () {
    expect(run('feche a persiana do quarto'), ['cover.close_cover(cover.persiana_quarto)']);
    expect(run('coloque o ar condicionado em vinte e dois graus'),
        ['climate.set_temperature(climate.ar_quarto, {temperature: 22})']);
    expect(run('desliga o ventilador'), ['fan.turn_off(fan.ventilador_sala)']);
  });

  test('três comandos', () {
    expect(run('desligue a luz do quarto feche a persiana e ligue o ventilador'), [
      'light.turn_off(light.quarto)',
      'cover.close_cover(cover.persiana_quarto)',
      'fan.turn_on(fan.ventilador_sala)',
    ]);
  });

  test('todas as luzes', () {
    expect(run('apague todas as luzes').single, startsWith('light.turn_off(light.cozinha_1'));
  });

  test('área padrão do aparelho', () {
    expect(run('apague a luz', defaultArea: 'Quarto'), ['light.turn_off(light.quarto)']);
    expect(run('apague a luz'), ['ERRO: apague a luz']);
  });

  test('não entendido', () {
    expect(run('qual a previsão do tempo'), ['ERRO: qual a previsao do tempo']);
  });

  test('frase de resposta', () {
    final p = RuleParser(entities, areas);
    final rb = ResponseBuilder(entities);
    final actions = p
        .parse('ativa o cenário festa para a sala e desligue as lâmpadas da cozinha')
        .expand((r) => r.actions)
        .map(rb.describe)
        .toList();
    expect(ResponseBuilder.sentence(actions),
        'Ativei o cenário Festa Sala e desliguei Lâmpada Cozinha 1 e Lâmpada Cozinha 2.');
    final b = p.parse('coloque a luz do quarto em 30 por cento').single.actions.single;
    expect(rb.describe(b), 'deixei Luz Quarto em 30%');
  });

  test('validação da resposta do LLM', () {
    final a = LlmParser.validate(
        '{"actions":[{"service":"light.turn_off","entity_id":["light.quarto","light.inexistente"]},'
        '{"service":"lock.unlock","entity_id":"lock.porta"}]}',
        entities);
    expect(a.map((x) => x.toString()), ['light.turn_off(light.quarto)']);
  });

  group('frases naturais (sala com "Luz Sala" e "Abajur Sala")', () {
    final p = RuleParser([
      HaEntity(id: 'light.abajur_sala', name: 'Abajur Sala', area: 'Sala'),
      HaEntity(id: 'light.luz_sala', name: 'Luz Sala', area: 'Sala'),
      HaEntity(id: 'light.luz_cozinha', name: 'Luz Cozinha', area: 'Cozinha'),
    ], ['Sala', 'Cozinha'], config: const RuleParserConfig(wakePhrases: ['ei gaia']));
    List<String> r(String t) => p.parse(t).expand((s) => s.actions).map((a) => a.toString()).toList();

    test('brilho e cor numa frase só, em qualquer ordem', () {
      const esperado = ['light.turn_on(light.abajur_sala, {brightness_pct: 40, color_name: red})'];
      expect(r('ei gaia ligue o abajur da sala em quarenta por cento na cor vermelha'), esperado);
      expect(r('ei gaia ligue o abajur da sala na cor vermelha em quarenta por cento'), esperado);
      expect(r('coloca o abajur da sala vermelho com quarenta por cento de brilho'), esperado);
    });
    test('"a luz da sala" é a Luz Sala, não o abajur', () {
      expect(r('apaga a luz da sala'), ['light.turn_off(light.luz_sala)']);
      expect(r('apaga as luzes da sala'), ['light.turn_off(light.abajur_sala, light.luz_sala)']);
    });
    test('segunda parte com valor próprio não herda a cor', () {
      expect(r('deixa o abajur da sala em branco quente e a luz da cozinha em cinquenta por cento'), [
        'light.turn_on(light.abajur_sala, {color_temp_kelvin: 2700})',
        'light.turn_on(light.luz_cozinha, {brightness_pct: 50})',
      ]);
      expect(r('acende o abajur e a luz da cozinha em vermelho').length, 2);
    });
  });
}
