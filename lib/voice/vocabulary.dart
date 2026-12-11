import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:vosk_flutter/vosk_flutter.dart';

import '../nlu/text_utils.dart';

/// Vocabulário do modelo Vosk (as ~99 mil palavras que ele consegue
/// reconhecer), lido da tabela de símbolos do OpenFst embutida em Gr.fst.
///
/// Serve para avisar quando uma frase de ativação usa uma palavra que o
/// modelo não conhece. Ex.: "hey" não existe no modelo em português: o Vosk a
/// descarta em silêncio, e "hey gaia" vira só "gaia" (sensível demais).
class Vocabulary {
  Vocabulary(this.words);
  final Set<String> words;

  static final Map<String, Vocabulary> _cache = {};

  /// Carrega de uma pasta de modelo já extraída. Null se não der para ler
  /// (modelos maiores usam outro formato): aí não há verificação.
  static Future<Vocabulary?> fromModelDir(String dir) async {
    final cached = _cache[dir];
    if (cached != null) return cached;
    final f = File('$dir/Gr.fst');
    if (!await f.exists()) return null;
    final words = await compute(_parseFile, f.path);
    if (words == null) return null;
    return _cache[dir] = Vocabulary(words);
  }

  /// Vocabulário do modelo embutido no app (extrai o modelo se preciso).
  static Future<Vocabulary?> forAsset(String asset) async {
    try {
      final dir = await ModelLoader().loadFromAssets(asset);
      return await fromModelDir(dir);
    } catch (_) {
      return null;
    }
  }

  bool contains(String w) => words.contains(w.toLowerCase());

  Map<String, List<String>>? _byNormalized;

  /// Palavras do modelo que correspondem às palavras normalizadas (sem
  /// acento) dadas: "lampada" -> "lâmpada", "ola" -> "olá" e "ola".
  /// Palavras que o modelo não conhece ficam de fora.
  Set<String> modelWordsFor(Iterable<String> normalized) {
    final idx = _byNormalized ??= () {
      final m = <String, List<String>>{};
      for (final w in words) {
        (m[normalize(w)] ??= []).add(w);
      }
      return m;
    }();
    return {for (final n in normalized) ...?idx[n]};
  }

  /// Palavras da frase que o modelo não conhece.
  List<String> unknownWords(String phrase) => phrase
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty && !words.contains(w))
      .toList();
}

Set<String>? _parseFile(String path) => parseSymbolTable(File(path).readAsBytesSync());

/// Lê a primeira tabela de símbolos OpenFst encontrada nos bytes.
/// Formato: magic(int32) nome(str) available_key(int64) tamanho(int64) e
/// então [str(int32 len + bytes) + chave(int64)] * tamanho.
@visibleForTesting
Set<String>? parseSymbolTable(Uint8List b) {
  const magic = 2125658996;
  final bd = ByteData.sublistView(b);
  final limit = b.length < 4096 ? b.length - 4 : 4096; // fica no cabeçalho
  for (var i = 0; i < limit; i++) {
    if (bd.getInt32(i, Endian.little) != magic) continue;
    try {
      var p = i + 4;
      final nameLen = bd.getInt32(p, Endian.little);
      p += 4 + nameLen + 8; // nome + available_key
      final size = bd.getInt64(p, Endian.little);
      p += 8;
      if (size <= 0 || size > 5000000) continue;
      final out = <String>{};
      for (var k = 0; k < size; k++) {
        final len = bd.getInt32(p, Endian.little);
        p += 4;
        out.add(utf8.decode(Uint8List.sublistView(b, p, p + len), allowMalformed: true));
        p += len + 8;
      }
      return out;
    } catch (_) {
      continue;
    }
  }
  return null;
}
