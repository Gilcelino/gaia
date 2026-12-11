import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gaia_voz/nlu/rule_parser.dart';
import 'package:gaia_voz/nlu/models.dart';
import 'package:gaia_voz/nlu/wake_matcher.dart';
import 'package:gaia_voz/voice/vocabulary.dart';

/// Monta uma tabela de símbolos OpenFst mínima (como a do Gr.fst do Vosk).
Uint8List fakeSymbolTable(List<String> words) {
  final b = BytesBuilder();
  void i32(int v) => b.add((ByteData(4)..setInt32(0, v, Endian.little)).buffer.asUint8List());
  void i64(int v) => b.add((ByteData(8)..setInt64(0, v, Endian.little)).buffer.asUint8List());
  void str(String s) {
    final u = utf8.encode(s);
    i32(u.length);
    b.add(u);
  }

  b.add(List.filled(65, 0)); // "cabeçalho" do FST
  i32(2125658996); // magic da tabela de símbolos
  str('words');
  i64(words.length); // available_key
  i64(words.length); // tamanho
  for (var k = 0; k < words.length; k++) {
    str(words[k]);
    i64(k);
  }
  return b.toBytes();
}

void main() {
  group('frases de ativação', () {
    final m = WakeMatcher(['olá gaia', 'ei gaia', 'oi josé']);

    test('precisa da frase inteira, não só do nome', () {
      expect(m.matches('olá gaia'), isTrue);
      expect(m.matches('ola gaia acende a luz'), isTrue); // sem acento
      expect(m.matches('gaia'), isFalse);
      expect(m.matches('a gaia é bonita'), isFalse);
      expect(m.matches('oi jose'), isTrue);
    });

    test('remove a frase do começo do comando', () {
      expect(m.strip('olá gaia acende a luz da sala'), 'acende a luz da sala');
      expect(m.strip('é ei gaia desliga tudo'), 'desliga tudo');
      expect(m.strip('acende a luz'), 'acende a luz');
    });

    test('posição da frase (para conferir a confiança)', () {
      expect(m.find(['bom', 'dia', 'ola', 'gaia', 'liga']), (2, 4));
      expect(m.find(['gaia']), isNull);
    });

    test('nome personalizado no interpretador', () {
      final p = RuleParser([HaEntity(id: 'light.sala', name: 'Luz Sala', area: 'Sala')], ['Sala'],
          config: const RuleParserConfig(wakePhrases: ['olá josé', 'josé']));
      final r = p.parse('olá josé acende a luz da sala');
      expect(r.single.actions.single.toString(), 'light.turn_on(light.sala)');
    });
  });

  group('vocabulário do modelo', () {
    test('lê a tabela de símbolos', () {
      final words = parseSymbolTable(fakeSymbolTable(['<eps>', 'gaia', 'olá', 'josé', '[unk]']));
      expect(words, containsAll(['gaia', 'olá', 'josé']));
      final v = Vocabulary(words!);
      expect(v.unknownWords('hey gaia'), ['hey']);
      expect(v.unknownWords('olá josé'), isEmpty);
    });

    test('arquivo sem tabela', () {
      expect(parseSymbolTable(Uint8List(200)), isNull);
    });
  });

  group('stripLoose (restos da ativação no comando)', () {
    final m = WakeMatcher(['ei gaia', 'olá gaia', 'oi gaia']);
    test('só a ativação, mal reconhecida, vira vazio', () {
      expect(m.stripLoose('olá gaia'), '');
      expect(m.stripLoose('olha gaia'), '');
      expect(m.stripLoose('olha caia'), '');
      expect(m.stripLoose('gaia'), '');
      expect(m.stripLoose('ei'), '');
    });
    test('mantém o comando depois da ativação', () {
      expect(m.stripLoose('olha caia acende a luz da sala'), 'acende a luz da sala');
      expect(m.stripLoose('acende a luz da sala'), 'acende a luz da sala');
      expect(m.stripLoose('apague todas as luzes'), 'apague todas as luzes');
      expect(m.stripLoose('abre a persiana'), 'abre a persiana');
    });
  });
}
