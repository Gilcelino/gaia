import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:record/record.dart';
import 'package:vosk_flutter/vosk_flutter.dart';

import '../nlu/text_utils.dart';
import '../nlu/wake_matcher.dart';
import 'vocabulary.dart';

enum VoiceState { stopped, loading, waitingWake, listening, error }

/// Como cada nível de sensibilidade (1 = mais rígido, 5 = mais sensível)
/// detecta a frase de ativação.
class WakeProfile {
  const WakeProfile({required this.grammar, required this.onPartial, required this.minConf, required this.label});

  /// true: reconhecedor restrito às frases de ativação (rápido, pega mais,
  /// mas confunde sons parecidos). false: reconhecimento livre em português
  /// (só ativa se a frase for realmente reconhecida no meio da fala).
  final bool grammar;

  /// true: ativa já no meio da fala (mais rápido e mais sensível).
  /// false: espera a pessoa terminar a frase e confere a confiança.
  final bool onPartial;

  /// Confiança mínima (0..1) de cada palavra da frase de ativação.
  final double minConf;
  final String label;

  static const levels = {
    1: WakeProfile(grammar: false, onPartial: false, minConf: 0.85, label: 'Muito baixa: só ativa com a frase bem clara'),
    2: WakeProfile(grammar: false, onPartial: false, minConf: 0.65, label: 'Baixa: poucos falsos alarmes'),
    3: WakeProfile(grammar: true, onPartial: false, minConf: 0.80, label: 'Média (recomendado)'),
    4: WakeProfile(grammar: true, onPartial: false, minConf: 0.55, label: 'Alta: pega até falando baixo'),
    5: WakeProfile(grammar: true, onPartial: true, minConf: 0.0, label: 'Muito alta: ativa com qualquer som parecido'),
  };

  static WakeProfile of(int level) => levels[level.clamp(1, 5)]!;
}

/// Escuta o microfone o tempo todo:
///  1. um reconhecedor Vosk detecta a frase de ativação ("olá gaia");
///  2. ao detectar, o áudio vai para o reconhecedor completo em português até
///     o fim da fala (silêncio) e o texto é entregue em [onCommand].
/// Os dois reconhecedores compartilham o mesmo modelo e só um processa áudio
/// por vez, então o custo é o de um reconhecedor.
class VoiceEngine {
  VoiceEngine({
    required this.wakePhrases,
    required this.sensitivity,
    required this.modelAsset,
    required this.modelUrl,
    required this.onCommand,
    Set<String> commandWords = const {},
    this.onState,
    this.onPartial,
    this.onWarning,
    this.commandTimeout = const Duration(seconds: 8),
    this.endSilence = const Duration(milliseconds: 1200),
    this.maxCommand = const Duration(seconds: 20),
  }) : _commandWords = commandWords;

  final List<String> wakePhrases;
  final int sensitivity;
  final String modelAsset;
  final String modelUrl;

  /// Tempo máximo esperando o comando começar depois da ativação.
  final Duration commandTimeout;

  /// Silêncio depois da última palavra para considerar o comando completo.
  /// Assim "olá gaia ... acende a luz da sala ... e desliga a cozinha" vira
  /// um comando só, em vez de executar cada pedaço (ou só a ativação).
  final Duration endSilence;

  /// Limite de duração de um comando.
  final Duration maxCommand;
  final void Function(String text) onCommand;

  /// Palavras (normalizadas) dos comandos da casa. Se não vazio, o
  /// reconhecedor de comandos só reconhece essas palavras (bem mais preciso).
  Set<String> _commandWords;
  Model? _model;
  String? _modelDir;
  final void Function(VoiceState state, [String? detail])? onState;
  final void Function(String partial)? onPartial;
  final void Function(String warning)? onWarning;

  static const _sampleRate = 16000;
  static const _bytesPerSec = _sampleRate * 2;
  static const _maxUtteranceBytes = _bytesPerSec * 8; // até 8 s de fala guardados
  static const _preRollBytes = _bytesPerSec * 3 ~/ 2; // 1,5 s (modo parcial)

  // O modelo (~31 MB) é carregado uma vez por processo e reaproveitado
  // quando as configurações mudam.
  static final Map<String, Model> _models = {};
  static final Map<String, String> _modelDirs = {};

  final _vosk = VoskFlutterPlugin.instance();
  final _recorder = AudioRecorder();
  late final WakeProfile _profile = WakeProfile.of(sensitivity);
  late WakeMatcher _matcher;
  Recognizer? _wakeRec;
  Recognizer? _cmdRec;
  StreamSubscription<Uint8List>? _sub;

  VoiceState _state = VoiceState.stopped;
  VoiceState get state => _state;

  final List<Uint8List> _buffer = []; // áudio da fala atual
  int _bufferSize = 0;
  DateTime _commandStarted = DateTime.now();
  DateTime _lastSpeech = DateTime.now();
  String _lastPartial = '';
  final StringBuffer _pendingCommand = StringBuffer();
  Future<void> _chain = Future.value();
  int _pending = 0;
  bool _disposed = false;

  // Vigia do microfone: no Android, quando outro app (ex.: áudio do WhatsApp)
  // usa o microfone, o nosso passa a receber silêncio absoluto ou a gravação
  // é encerrada. O vigia percebe e reabre o microfone quando ele é liberado.
  bool _running = false;
  bool _restarting = false;
  Timer? _watchdog;
  DateTime _lastChunkAt = DateTime.now();
  DateTime? _silentSince;
  DateTime _lastRestart = DateTime.now();
  Duration _restartBackoff = const Duration(seconds: 3);
  bool _micBlocked = false;
  static const _deadAfter = Duration(seconds: 2);

  /// Ignora o microfone (ex.: enquanto a resposta é falada).
  bool _muted = false;
  bool get muted => _muted;
  set muted(bool v) {
    if (_muted == v) return;
    _muted = v;
    if (!v) _enqueue(() async {
      _clearBuffer();
      await _wakeRec?.reset();
    });
  }

  void _set(VoiceState s, [String? detail]) {
    _state = s;
    onState?.call(s, detail);
  }

  /// Carrega (ou reaproveita) o modelo. Retorna a pasta dele.
  static Future<(Model, String)> _loadModel(VoskFlutterPlugin vosk, String asset, String url,
      void Function(String) progress) async {
    final key = '$asset|$url';
    final m = _models[key];
    if (m != null) return (m, _modelDirs[key]!);
    String path;
    try {
      path = await ModelLoader().loadFromAssets(asset);
    } catch (_) {
      progress('baixando modelo de voz (só na 1ª vez)...');
      path = await ModelLoader().loadFromNetwork(url);
    }
    final model = await vosk.createModel(path);
    _models[key] = model;
    _modelDirs[key] = path;
    return (model, path);
  }

  Future<void> start() async {
    if (_state != VoiceState.stopped && _state != VoiceState.error) return;
    try {
      _set(VoiceState.loading, 'carregando modelo de voz...');
      final (model, dir) = await _loadModel(_vosk, modelAsset, modelUrl, (d) => _set(VoiceState.loading, d));

      // Confere se o modelo conhece as palavras das frases de ativação.
      final phrases = await _validPhrases(dir);
      if (phrases.isEmpty) {
        _set(VoiceState.error, 'nenhuma frase de ativação válida');
        return;
      }
      _matcher = WakeMatcher(phrases);

      _wakeRec = _profile.grammar
          ? await _vosk.createRecognizer(
              model: model, sampleRate: _sampleRate, grammar: [...phrases, '[unk]'])
          : await _vosk.createRecognizer(model: model, sampleRate: _sampleRate);
      await _wakeRec!.setWords(words: true); // traz a confiança de cada palavra
      _model = model;
      _modelDir = dir;
      _cmdRec = await _createCmdRec();

      if (!await _recorder.hasPermission()) {
        _set(VoiceState.error, 'sem permissão de microfone');
        return;
      }
      await _startRecording();
      _running = true;
      _watchdog = Timer.periodic(const Duration(seconds: 1), (_) => _watch());
      _set(VoiceState.waitingWake);
    } catch (e) {
      _set(VoiceState.error, '$e');
    }
  }

  Future<void> _startRecording() async {
    final stream = await _recorder.startStream(const RecordConfig(
      encoder: AudioEncoder.pcm16bits,
      sampleRate: _sampleRate,
      numChannels: 1,
      noiseSuppress: true,
      autoGain: true,
      // Não pede o foco de áudio do Android nem pausa quando outro app o
      // pega. O padrão do plugin (pause) fazia a Gaia parecer "áudio
      // tocando": o Gemini Live encerrava a conversa por isso, e a escuta
      // parava de vez depois de um áudio do WhatsApp.
      audioInterruption: AudioInterruptionMode.none,
      // Fone/Bluetooth conectado ou desconectado: segue no novo microfone.
      audioRouteChange: AudioRouteChangeMode.follow,
    ));
    _lastChunkAt = DateTime.now();
    _silentSince = null;
    _sub = stream.listen(
      _onChunk,
      // Gravação encerrada pelo sistema: o vigia reabre o microfone.
      onError: (_) => _lastChunkAt = DateTime.fromMillisecondsSinceEpoch(0),
      onDone: () => _lastChunkAt = DateTime.fromMillisecondsSinceEpoch(0),
      cancelOnError: false,
    );
  }

  void _onChunk(Uint8List chunk) {
    final now = DateTime.now();
    _lastChunkAt = now;
    if (_isDigitalSilence(chunk)) {
      _silentSince ??= now;
    } else {
      _silentSince = null;
      _restartBackoff = const Duration(seconds: 3);
      if (_micBlocked) {
        _micBlocked = false;
        if (_state == VoiceState.waitingWake) _set(VoiceState.waitingWake);
      }
    }
    if (_muted) return; // falando a resposta: não ouvir a própria voz
    // Aparelho lento acumulando atraso: descarta áudio velho enquanto
    // só espera a frase de ativação.
    if (_pending > 25 && _state == VoiceState.waitingWake) return;
    _enqueue(() => _process(chunk));
  }

  /// Microfone "mudo" pelo sistema: todas as amostras zeradas. Um microfone
  /// de verdade sempre tem algum ruído, mesmo num quarto silencioso.
  static bool _isDigitalSilence(Uint8List chunk) {
    final data = ByteData.sublistView(chunk);
    for (var i = 0; i + 1 < chunk.length; i += 16) {
      if (data.getInt16(i, Endian.little).abs() > 2) return false;
    }
    return true;
  }

  void _watch() {
    if (!_running || _disposed) return;
    final now = DateTime.now();
    final stalled = now.difference(_lastChunkAt) > _deadAfter;
    final silentFor = _silentSince == null ? Duration.zero : now.difference(_silentSince!);
    // Silêncio absoluto = outro app usando o microfone (Gemini, ligação,
    // áudio do WhatsApp). O Android devolve o áudio sozinho quando ele
    // termina, então só avisa na tela; reabrir o microfone nessa hora
    // atrapalhava o outro app. Reabre só se a gravação parou de vez, ou
    // como último recurso depois de 1 minuto mudo.
    if (silentFor > _deadAfter && !_micBlocked) {
      _micBlocked = true;
      if (_state == VoiceState.waitingWake) {
        _set(VoiceState.waitingWake, 'microfone em uso por outro app, aguardando...');
      }
    }
    final dead = stalled || silentFor > const Duration(minutes: 1);
    if (dead && !_restarting && now.difference(_lastRestart) >= _restartBackoff) {
      _restartRecording();
    }
    // O tempo do comando também é conferido aqui, caso o áudio pare de chegar.
    if (_state == VoiceState.listening) _enqueue(_checkCommandEnd);
  }

  Future<void> _restartRecording() async {
    _restarting = true;
    _lastRestart = DateTime.now();
    // Tenta de novo a cada 3 s, depois com mais calma (até 30 s).
    final next = _restartBackoff * 2;
    _restartBackoff = next > const Duration(seconds: 30) ? const Duration(seconds: 30) : next;
    _silentSince = null; // conta 1 minuto de novo a partir daqui
    if (!_micBlocked) {
      _micBlocked = true;
      if (_state == VoiceState.waitingWake) {
        _set(VoiceState.waitingWake, 'microfone em uso por outro app, aguardando...');
      }
    }
    try {
      await _sub?.cancel();
      _sub = null;
      try {
        await _recorder.stop();
      } catch (_) {}
      if (!_running) return;
      _enqueue(() async {
        _clearBuffer();
        await _wakeRec?.reset();
      });
      await _startRecording();
    } catch (_) {
      // Microfone ainda ocupado: o vigia tenta de novo depois.
      _lastChunkAt = DateTime.now();
    } finally {
      _restarting = false;
    }
  }

  /// Executa em fila. Um erro numa etapa NÃO trava as próximas.
  void _enqueue(Future<void> Function() job) {
    _pending++;
    _chain = _chain.then((_) async {
      try {
        if (!_disposed) await job();
      } catch (_) {
        // ignora o pedaço de áudio com problema e segue ouvindo
      } finally {
        _pending--;
      }
    });
  }

  Future<List<String>> _validPhrases(String dir) async {
    final cleaned = wakePhrases
        .map((p) => p.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ').trim())
        .map((p) => p.replaceAll(RegExp(r'\s+'), ' '))
        .where((p) => p.isNotEmpty)
        .toSet()
        .toList();
    Vocabulary? vocab;
    try {
      vocab = await Vocabulary.fromModelDir(dir);
    } catch (_) {}
    if (vocab == null) return cleaned;
    final ok = <String>[];
    for (final p in cleaned) {
      final unknown = vocab.unknownWords(p);
      if (unknown.isEmpty) {
        ok.add(p);
      } else {
        onWarning?.call('A frase "$p" foi ignorada: o modelo de voz não conhece '
            '${unknown.map((w) => '"$w"').join(', ')}.');
      }
    }
    return ok;
  }

  /// Reconhecedor de comandos. Com [_commandWords], usa uma gramática só
  /// com as palavras da casa (convertidas para a grafia do modelo, com
  /// acento) mais as da frase de ativação; o resto vira "[unk]".
  Future<Recognizer> _createCmdRec() async {
    final model = _model!;
    if (_commandWords.isNotEmpty && _modelDir != null) {
      Vocabulary? vocab;
      try {
        vocab = await Vocabulary.fromModelDir(_modelDir!);
      } catch (_) {}
      if (vocab != null) {
        final grammar = vocab.modelWordsFor({..._commandWords, ..._matcher.words}).toList()..sort();
        if (grammar.length >= 20) {
          return _vosk.createRecognizer(
              model: model, sampleRate: _sampleRate, grammar: [...grammar, '[unk]']);
        }
      }
    }
    return _vosk.createRecognizer(model: model, sampleRate: _sampleRate);
  }

  /// Troca as palavras dos comandos (ex.: depois de recarregar os
  /// dispositivos do Home Assistant). Não mexe num comando em andamento.
  void updateCommandWords(Set<String> words) {
    if (words.length == _commandWords.length && words.containsAll(_commandWords)) return;
    _commandWords = words;
    if (_model == null) return; // start() ainda vai criar
    _swapCmdRec();
  }

  void _swapCmdRec() {
    _enqueue(() async {
      if (_state == VoiceState.listening) {
        // Comando em andamento: tenta de novo depois (sem travar a fila).
        Timer(const Duration(seconds: 1), _swapCmdRec);
        return;
      }
      final old = _cmdRec;
      _cmdRec = await _createCmdRec();
      await old?.dispose();
    });
  }

  Future<void> stop() async {
    _running = false;
    _watchdog?.cancel();
    _watchdog = null;
    await _sub?.cancel();
    _sub = null;
    try {
      await _recorder.stop();
    } catch (_) {}
    _set(VoiceState.stopped);
  }

  Future<void> dispose() async {
    await stop();
    _disposed = true;
    await _chain;
    try {
      await _wakeRec?.dispose();
      await _cmdRec?.dispose();
    } catch (_) {}
    await _recorder.dispose();
  }

  // ------------------------------------------------------------------ áudio

  void _clearBuffer() {
    _buffer.clear();
    _bufferSize = 0;
  }

  void _remember(Uint8List chunk, int maxBytes) {
    _buffer.add(chunk);
    _bufferSize += chunk.length;
    while (_bufferSize > maxBytes && _buffer.length > 1) {
      _bufferSize -= _buffer.removeAt(0).length;
    }
  }

  Map<String, dynamic> _json(String s) {
    try {
      final j = jsonDecode(s);
      return j is Map<String, dynamic> ? j : const {};
    } catch (_) {
      return const {};
    }
  }

  /// A frase de ativação está no resultado, com confiança suficiente?
  bool _wakeIn(Map<String, dynamic> result) {
    final text = (result['text'] as String?) ?? '';
    final words = (result['result'] as List?)?.whereType<Map>().toList() ?? const [];
    if (words.isEmpty) return _profile.minConf <= 0 && _matcher.matches(text);
    final tokens = words.map((w) => normalize('${w['word']}')).toList();
    final found = _matcher.find(tokens);
    if (found == null) return false;
    // Confere a confiança das palavras da frase encontrada.
    for (var i = found.$1; i < found.$2; i++) {
      final conf = (words[i]['conf'] as num?)?.toDouble() ?? 1.0;
      if (conf < _profile.minConf) return false;
    }
    return true;
  }

  /// Texto do reconhecedor de comandos sem a frase de ativação (nem restos
  /// dela reconhecidos com erro, como "olha caia").
  String _clean(String json, String field) =>
      _matcher.stripLoose(((_json(json)[field] as String?) ?? '').replaceAll('[unk]', ' ').trim());

  void _addSpeech(String text) {
    if (text.isEmpty) return;
    _pendingCommand.write(' $text');
    _lastSpeech = DateTime.now();
  }

  Future<void> _process(Uint8List chunk) async {
    if (!_running) return;
    if (_state == VoiceState.waitingWake) {
      _remember(chunk, _profile.onPartial ? _preRollBytes : _maxUtteranceBytes);
      final ready = await _wakeRec!.acceptWaveformBytes(chunk);
      if (ready) {
        final r = _json(await _wakeRec!.getResult());
        if (_wakeIn(r)) {
          await _beginCommand(replayUtterance: true);
        } else {
          _clearBuffer(); // fala terminou sem ativação: começa outra
        }
      } else if (_profile.onPartial) {
        final partial = (_json(await _wakeRec!.getPartialResult())['partial'] as String?) ?? '';
        if (_matcher.matches(partial)) await _beginCommand(replayUtterance: true);
      }
      return;
    }

    if (_state == VoiceState.listening) {
      final ready = await _cmdRec!.acceptWaveformBytes(chunk);
      if (ready) {
        // Fim de um trecho de fala: guarda e espera para ver se vem mais.
        _addSpeech(_clean(await _cmdRec!.getResult(), 'text'));
        _lastPartial = '';
      } else {
        final partial = _clean(await _cmdRec!.getPartialResult(), 'partial');
        if (partial.isNotEmpty && partial != _lastPartial) {
          _lastPartial = partial;
          _lastSpeech = DateTime.now(); // ainda falando
          onPartial?.call('${_pendingCommand.toString().trim()} $partial'.trim());
        }
      }
      await _checkCommandEnd();
    }
  }

  /// Decide se o comando terminou: houve fala e depois [endSilence] de
  /// silêncio; ou acabou o tempo.
  Future<void> _checkCommandEnd() async {
    if (_state != VoiceState.listening) return;
    final now = DateTime.now();
    final hasCommand = _pendingCommand.toString().trim().isNotEmpty;
    final talking = _lastPartial.isNotEmpty;
    if (hasCommand && !talking && now.difference(_lastSpeech) >= endSilence) {
      _finishCommand();
      return;
    }
    final elapsed = now.difference(_commandStarted);
    final noSpeechYet = !hasCommand && !talking && elapsed > commandTimeout;
    if (noSpeechYet || elapsed > maxCommand) {
      _addSpeech(_clean(await _cmdRec!.getFinalResult(), 'text'));
      _lastPartial = '';
      if (_pendingCommand.toString().trim().isNotEmpty) {
        _finishCommand();
      } else {
        await _cmdRec!.reset();
        _set(VoiceState.waitingWake, 'tempo esgotado');
      }
    }
  }

  /// Ativou: passa para o reconhecedor de comandos, reenviando o áudio da
  /// fala atual. Assim "olá gaia acende a luz" dito de uma vez, sem pausa,
  /// não perde o comando.
  Future<void> _beginCommand({required bool replayUtterance}) async {
    await _wakeRec!.reset();
    await _cmdRec!.reset();
    _pendingCommand.clear();
    _lastPartial = '';
    _commandStarted = DateTime.now();
    _lastSpeech = _commandStarted;
    _set(VoiceState.listening);
    if (replayUtterance) {
      final audio = List.of(_buffer);
      _clearBuffer();
      for (final c in audio) {
        if (await _cmdRec!.acceptWaveformBytes(c)) {
          _addSpeech(_clean(await _cmdRec!.getResult(), 'text'));
        }
      }
      // A fala original já terminou (modo "espera a frase acabar"): guarda o
      // que veio junto com a ativação. Não executa ainda: espera o silêncio
      // de [endSilence] para juntar o resto do comando, se houver.
      if (!_profile.onPartial) {
        _addSpeech(_clean(await _cmdRec!.getFinalResult(), 'text'));
        await _cmdRec!.reset();
        if (_pendingCommand.toString().trim().isNotEmpty) {
          onPartial?.call(_pendingCommand.toString().trim());
        }
      }
    }
  }

  void _finishCommand() {
    final text = _pendingCommand.toString().trim();
    _pendingCommand.clear();
    _lastPartial = '';
    _set(VoiceState.waitingWake);
    _enqueue(() async => _cmdRec?.reset());
    onCommand(text);
  }
}
