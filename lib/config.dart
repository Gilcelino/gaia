import 'package:shared_preferences/shared_preferences.dart';

class AppConfig {
  String haUrl = 'http://homeassistant.local:8123';
  String haToken = '';

  /// Nome do assistente mostrado no app, na notificação e nas respostas.
  String assistantName = 'Gaia';

  /// Frases que ativam o assistente, separadas por vírgula.
  /// Obs.: "hey" não existe no modelo em português; "ei gaia" soa igual.
  String wakePhrases = 'ei gaia, olá gaia, oi gaia';

  /// 1 = só ativa com a frase bem clara ... 5 = ativa com qualquer som parecido.
  int sensitivity = 3;

  /// Cômodo deste aparelho, usado em "apague a luz" sem dizer o cômodo.
  String defaultArea = '';

  /// Apelidos locais: uma linha por apelido, "apelido = entity_id".
  String aliases = '';

  /// Continua ouvindo com o app fechado/minimizado e abre a tela do assistente
  /// por cima de tudo ao ouvir a palavra de ativação.
  bool backgroundMode = true;

  /// Fala a resposta (voz do sistema, offline). Linux: só texto.
  bool speakReplies = true;

  /// Reconhece só as palavras dos comandos da casa (verbos, cores, números,
  /// nomes dos dispositivos e cômodos). Erra muito menos ("abajur" não vira
  /// "a baio"), mas frases livres para o Assist do HA deixam de funcionar.
  bool focusedCommands = true;

  /// Segundos que a resposta fica na tela antes de sumir.
  int overlaySeconds = 3;

  bool useHaAssist = true;
  bool useOllama = false;
  String ollamaUrl = 'http://192.168.0.10:11434';
  String ollamaModel = 'qwen2.5:3b';

  /// Modelo Vosk: primeiro tenta o asset embutido; se não existir, baixa
  /// uma única vez desta URL e guarda no aparelho.
  String voskAsset = 'assets/models/vosk-model-small-pt-0.3.zip';
  String voskUrl = 'https://alphacephei.com/vosk/models/vosk-model-small-pt-0.3.zip';

  List<String> get wakePhraseList =>
      wakePhrases.split(',').map((s) => s.trim().toLowerCase()).where((s) => s.isNotEmpty).toList();

  /// Frase mostrada na tela ("Diga ...").
  String get mainPhrase {
    final l = wakePhraseList;
    if (l.isEmpty) return assistantName;
    final p = l.first;
    return p[0].toUpperCase() + p.substring(1);
  }

  Map<String, List<String>> get aliasMap {
    final m = <String, List<String>>{};
    for (final line in aliases.split('\n')) {
      final p = line.split('=');
      if (p.length != 2) continue;
      final alias = p[0].trim(), id = p[1].trim();
      if (alias.isEmpty || id.isEmpty) continue;
      (m[id] ??= []).add(alias);
    }
    return m;
  }

  static Future<AppConfig> load() async {
    final p = await SharedPreferences.getInstance();
    // App e serviço Android rodam em isolates diferentes: relê do disco.
    await p.reload();
    final c = AppConfig();
    c.haUrl = p.getString('haUrl') ?? c.haUrl;
    c.haToken = p.getString('haToken') ?? c.haToken;
    c.assistantName = p.getString('assistantName') ?? c.assistantName;
    // 'wakePhrases2': a versão antiga incluía "gaia" sozinho (sensível demais).
    c.wakePhrases = p.getString('wakePhrases2') ?? c.wakePhrases;
    c.sensitivity = p.getInt('sensitivity') ?? c.sensitivity;
    c.defaultArea = p.getString('defaultArea') ?? c.defaultArea;
    c.aliases = p.getString('aliases') ?? c.aliases;
    c.backgroundMode = p.getBool('backgroundMode') ?? c.backgroundMode;
    c.speakReplies = p.getBool('speakReplies') ?? c.speakReplies;
    c.focusedCommands = p.getBool('focusedCommands') ?? c.focusedCommands;
    c.overlaySeconds = p.getInt('overlaySeconds') ?? c.overlaySeconds;
    c.useHaAssist = p.getBool('useHaAssist') ?? c.useHaAssist;
    c.useOllama = p.getBool('useOllama') ?? c.useOllama;
    c.ollamaUrl = p.getString('ollamaUrl') ?? c.ollamaUrl;
    c.ollamaModel = p.getString('ollamaModel') ?? c.ollamaModel;
    c.voskUrl = p.getString('voskUrl') ?? c.voskUrl;
    return c;
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('haUrl', haUrl);
    await p.setString('haToken', haToken);
    await p.setString('assistantName', assistantName);
    await p.setString('wakePhrases2', wakePhrases);
    await p.setInt('sensitivity', sensitivity);
    await p.setString('defaultArea', defaultArea);
    await p.setString('aliases', aliases);
    await p.setBool('backgroundMode', backgroundMode);
    await p.setBool('speakReplies', speakReplies);
    await p.setBool('focusedCommands', focusedCommands);
    await p.setInt('overlaySeconds', overlaySeconds);
    await p.setBool('useHaAssist', useHaAssist);
    await p.setBool('useOllama', useOllama);
    await p.setString('ollamaUrl', ollamaUrl);
    await p.setString('ollamaModel', ollamaModel);
    await p.setString('voskUrl', voskUrl);
  }
}
