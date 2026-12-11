import 'dart:io';

import 'package:flutter/material.dart';

import 'config.dart';
import 'platform/android_background.dart';
import 'ui/gaia_theme.dart';
import 'voice/vocabulary.dart';
import 'voice/voice_engine.dart' show WakeProfile;

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.config});
  final AppConfig config;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final c = widget.config;
  late final _haUrl = TextEditingController(text: c.haUrl);
  late final _haToken = TextEditingController(text: c.haToken);
  late final _name = TextEditingController(text: c.assistantName);
  late final _wakePh = TextEditingController(text: c.wakePhrases);
  late final _area = TextEditingController(text: c.defaultArea);
  late final _aliases = TextEditingController(text: c.aliases);
  late final _ollamaUrl = TextEditingController(text: c.ollamaUrl);
  late final _ollamaModel = TextEditingController(text: c.ollamaModel);
  late final _voskUrl = TextEditingController(text: c.voskUrl);
  late bool _useAssist = c.useHaAssist;
  late bool _useOllama = c.useOllama;
  late bool _background = c.backgroundMode;
  late bool _speak = c.speakReplies;
  late bool _focused = c.focusedCommands;
  late double _seconds = c.overlaySeconds.toDouble();
  late double _sensitivity = c.sensitivity.toDouble();
  bool? _overlayOk;
  bool? _batteryOk;
  Vocabulary? _vocab;

  @override
  void initState() {
    super.initState();
    _checkAndroid();
    _wakePh.addListener(() => setState(() {}));
    Vocabulary.forAsset(c.voskAsset).then((v) {
      if (mounted) setState(() => _vocab = v);
    });
  }

  List<String> get _phrases => _wakePh.text
      .split(',')
      .map((s) => s.trim().toLowerCase())
      .where((s) => s.isNotEmpty)
      .toList();

  void _suggestPhrases() {
    final n = _name.text.trim().toLowerCase();
    if (n.isEmpty) return;
    _wakePh.text = 'ei $n, olá $n, oi $n';
  }

  Widget _phraseCheck() {
    final v = _vocab;
    final phrases = _phrases;
    if (phrases.isEmpty) {
      return const Padding(
        padding: EdgeInsets.only(bottom: 12),
        child: Text('Informe pelo menos uma frase.', style: TextStyle(color: GaiaColors.error)),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final p in phrases)
            Builder(builder: (_) {
              final unknown = v?.unknownWords(p) ?? const <String>[];
              final single = !p.contains(' ');
              final (icon, color, msg) = v == null
                  ? (Icons.hourglass_empty, GaiaColors.textDim, 'verificando...')
                  : unknown.isNotEmpty
                      ? (Icons.close_rounded, GaiaColors.error,
                          'o modelo não conhece: ${unknown.join(', ')} (será ignorada)')
                      : single
                          ? (Icons.warning_amber_rounded, GaiaColors.orange,
                              'palavra única: ativa com mais facilidade (falsos alarmes)')
                          : (Icons.check_rounded, GaiaColors.ok, 'ok');
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(children: [
                  Icon(icon, size: 18, color: color),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text.rich(TextSpan(children: [
                      TextSpan(text: '"$p"  ', style: const TextStyle(fontWeight: FontWeight.w600)),
                      TextSpan(text: msg, style: TextStyle(color: color)),
                    ])),
                  ),
                ]),
              );
            }),
        ],
      ),
    );
  }

  Future<void> _checkAndroid() async {
    if (!Platform.isAndroid) return;
    final o = await AndroidService.hasOverlayPermission;
    final b = await AndroidService.ignoringBatteryOptimizations;
    if (mounted) {
      setState(() {
        _overlayOk = o;
        _batteryOk = b;
      });
    }
  }

  Future<void> _save() async {
    c
      ..haUrl = _haUrl.text.trim()
      ..haToken = _haToken.text.trim()
      ..assistantName = _name.text.trim().isEmpty ? 'Gaia' : _name.text.trim()
      ..wakePhrases = _phrases.join(', ')
      ..sensitivity = _sensitivity.round()
      ..defaultArea = _area.text.trim()
      ..aliases = _aliases.text
      ..backgroundMode = _background
      ..speakReplies = _speak
      ..focusedCommands = _focused
      ..overlaySeconds = _seconds.round()
      ..useHaAssist = _useAssist
      ..useOllama = _useOllama
      ..ollamaUrl = _ollamaUrl.text.trim()
      ..ollamaModel = _ollamaModel.text.trim()
      ..voskUrl = _voskUrl.text.trim();
    await c.save();
    if (mounted) Navigator.pop(context, true);
  }

  Widget _field(TextEditingController ctrl, String label,
          {String? hint, bool obscure = false, int lines = 1}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: ctrl,
          obscureText: obscure,
          minLines: lines,
          maxLines: obscure ? 1 : lines,
          decoration: InputDecoration(
              labelText: label, helperText: hint, helperMaxLines: 3, border: const OutlineInputBorder()),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Configurações'),
          actions: [IconButton(icon: const Icon(Icons.save), onPressed: _save)],
        ),
        body: GaiaBackground(child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('Home Assistant', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            _field(_haUrl, 'URL', hint: 'Ex.: http://192.168.0.50:8123'),
            _field(_haToken, 'Token de acesso de longa duração',
                hint: 'HA -> Perfil -> Segurança -> Criar token', obscure: true),
            _field(_area, 'Cômodo deste aparelho (opcional)',
                hint: 'Usado quando você diz só "apague a luz". Ex.: Sala'),
            _field(_aliases, 'Apelidos (opcional)',
                hint: 'Um por linha: apelido = entity_id\nEx.: luz do sofá = light.sala_abajur',
                lines: 3),
            const Divider(),
            Text('Assistente', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            _field(_name, 'Nome do assistente',
                hint: 'Aparece na tela, na notificação e nas respostas. Ex.: Gaia, José'),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _suggestPhrases,
                icon: const Icon(Icons.auto_fix_high_rounded),
                label: const Text('Usar o nome nas frases de ativação'),
              ),
            ),
            _field(_wakePh, 'Frases de ativação (separadas por vírgula)',
                hint: 'Qualquer uma delas ativa o assistente. Prefira 2 palavras (ex.: "olá josé").\n'
                    '"hey" não existe no modelo em português: use "ei".'),
            _phraseCheck(),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('Sensibilidade: ${WakeProfile.of(_sensitivity.round()).label}'),
              subtitle: Slider(
                value: _sensitivity,
                min: 1,
                max: 5,
                divisions: 4,
                label: '${_sensitivity.round()}',
                onChanged: (v) => setState(() => _sensitivity = v),
              ),
              trailing: Text('${_sensitivity.round()}/5'),
            ),
            const Text(
              'Ativando sozinho à toa? Diminua. Não está ouvindo você? Aumente.',
              style: TextStyle(color: GaiaColors.textDim, fontSize: 13),
            ),
            const SizedBox(height: 12),
            _field(_voskUrl, 'URL do modelo Vosk (usada só se não estiver embutido)'),
            const Divider(),
            Text('Segundo plano e resposta', style: Theme.of(context).textTheme.titleMedium),
            SwitchListTile(
              title: const Text('Funcionar em segundo plano'),
              subtitle: Text(Platform.isAndroid
                  ? 'Continua ouvindo mesmo com o app fechado e aparece por cima dos outros apps.'
                  : 'Fechar a janela só esconde (ícone na bandeja). Ao ouvir a frase de ativação aparece um painel.'),
              value: _background,
              onChanged: (v) => setState(() => _background = v),
            ),
            if (Platform.isAndroid && _background) ...[
              ListTile(
                leading: Icon(_overlayOk == true ? Icons.check_circle : Icons.warning_amber_rounded,
                    color: _overlayOk == true ? Colors.greenAccent : Colors.orangeAccent),
                title: const Text('Aparecer sobre outros apps'),
                subtitle: Text(_overlayOk == true ? 'Permitido' : 'Necessário para a tela do assistente'),
                trailing: _overlayOk == true
                    ? null
                    : FilledButton.tonal(
                        onPressed: () async {
                          await AndroidService.requestOverlayPermission();
                          await _checkAndroid();
                        },
                        child: const Text('Permitir')),
              ),
              ListTile(
                leading: Icon(_batteryOk == true ? Icons.check_circle : Icons.battery_alert_rounded,
                    color: _batteryOk == true ? Colors.greenAccent : Colors.orangeAccent),
                title: const Text('Sem restrição de bateria'),
                subtitle: Text(_batteryOk == true
                    ? 'Liberado'
                    : 'Evita que o Android desligue o assistente em segundo plano'),
                trailing: _batteryOk == true
                    ? null
                    : FilledButton.tonal(
                        onPressed: () async {
                          await AndroidService.requestIgnoreBatteryOptimization();
                          await _checkAndroid();
                        },
                        child: const Text('Liberar')),
              ),
            ],
            SwitchListTile(
              title: const Text('Falar a resposta'),
              subtitle: Text(Platform.isLinux
                  ? 'No Linux a resposta aparece só em texto.'
                  : 'Usa a voz do sistema em português (offline).'),
              value: _speak,
              onChanged: (v) => setState(() => _speak = v),
            ),
            SwitchListTile(
              title: const Text('Ouvir só palavras de comandos da casa'),
              subtitle: const Text('Reconhece só verbos, cores, números e os nomes dos seus '
                  'dispositivos e cômodos: erra bem menos. Desligue se quiser falar frases '
                  'livres para o Assist do Home Assistant.'),
              value: _focused,
              onChanged: (v) => setState(() => _focused = v),
            ),
            ListTile(
              title: const Text('Tempo da resposta na tela'),
              subtitle: Slider(
                value: _seconds,
                min: 1,
                max: 10,
                divisions: 9,
                label: '${_seconds.round()} s',
                onChanged: (v) => setState(() => _seconds = v),
              ),
              trailing: Text('${_seconds.round()} s'),
            ),
            const Divider(),
            Text('Fallbacks quando as regras não entendem',
                style: Theme.of(context).textTheme.titleMedium),
            SwitchListTile(
              title: const Text('Usar o Assist do Home Assistant'),
              subtitle: const Text('Offline, roda no próprio HA. Não precisa de hardware extra.'),
              value: _useAssist,
              onChanged: (v) => setState(() => _useAssist = v),
            ),
            SwitchListTile(
              title: const Text('Usar LLM local (Ollama)'),
              subtitle: const Text('Opcional: precisa de um PC com Ollama ligado na rede.'),
              value: _useOllama,
              onChanged: (v) => setState(() => _useOllama = v),
            ),
            if (_useOllama) ...[
              _field(_ollamaUrl, 'URL do Ollama', hint: 'Ex.: http://192.168.0.10:11434'),
              _field(_ollamaModel, 'Modelo', hint: 'Ex.: qwen2.5:3b ou llama3.2:3b'),
            ],
            const SizedBox(height: 16),
            FilledButton.icon(onPressed: _save, icon: const Icon(Icons.save), label: const Text('Salvar')),
          ],
        )),
      );
}
