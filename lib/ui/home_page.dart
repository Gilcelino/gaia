import 'package:flutter/material.dart';

import '../assistant/assistant_state.dart';
import '../gaia_core.dart';
import '../settings_page.dart';
import '../voice/voice_engine.dart';
import 'assistant_view.dart';
import 'devices_dialog.dart';
import 'gaia_theme.dart';
import 'glow_ring.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.core});
  final GaiaCore core;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _input = TextEditingController();
  GaiaCore get core => widget.core;

  Future<void> _openSettings() async {
    final changed = await Navigator.push<bool>(
        context, MaterialPageRoute(builder: (_) => SettingsPage(config: core.config!)));
    if (changed == true) await core.reloadConfig();
  }

  void _send() {
    final t = _input.text.trim();
    if (t.isEmpty) return;
    _input.clear();
    core.runCommand(t);
  }

  String get _ringLabel => switch (core.voiceState) {
        VoiceState.waitingWake => 'Sempre ouvindo',
        VoiceState.listening => 'Ouvindo...',
        VoiceState.loading => 'Carregando...',
        VoiceState.error => 'Toque para tentar',
        VoiceState.stopped => 'Pausado',
      };

  @override
  Widget build(BuildContext context) {
    final wake = core.config?.mainPhrase ?? 'Olá Gaia';
    return Scaffold(
      body: GaiaBackground(
        child: Stack(
          children: [
            SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: LayoutBuilder(builder: (context, box) {
                    final ring = (box.maxWidth * 0.62).clamp(200.0, 320.0);
                    return CustomScrollView(
                      slivers: [
                        SliverToBoxAdapter(child: _header()),
                        SliverToBoxAdapter(
                          child: SizedBox(
                            height: ring,
                            child: Stack(alignment: Alignment.center, children: [
                              SideWaves(height: ring * 0.55, ringRadius: ring * 0.36),
                              GestureDetector(
                                onTap: core.toggleListening,
                                child: GlowRing(
                                  size: ring,
                                  active: core.voiceState == VoiceState.listening,
                                  child: Text(_ringLabel,
                                      style: TextStyle(
                                          fontSize: ring * 0.075,
                                          fontWeight: FontWeight.w300,
                                          color: GaiaColors.cyan.withValues(alpha: 0.9))),
                                ),
                              ),
                            ]),
                          ),
                        ),
                        SliverToBoxAdapter(child: _brand(wake)),
                        SliverToBoxAdapter(child: _inputBox()),
                        if (core.voiceDetail.isNotEmpty && core.voiceState != VoiceState.waitingWake)
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                              child: Text(core.voiceDetail,
                                  style: const TextStyle(color: GaiaColors.textDim, fontSize: 13)),
                            ),
                          ),
                        SliverToBoxAdapter(child: _chat()),
                        SliverToBoxAdapter(child: _features()),
                        const SliverToBoxAdapter(child: _Footer()),
                      ],
                    );
                  }),
                ),
              ),
            ),
            // Tela do assistente dentro do app ("Hey Gaia" com o app aberto).
            if (core.presentation == Presentation.inApp && core.assistant.phase != AssistantPhase.hidden)
              Positioned.fill(
                child: AssistantView(state: core.assistant, onDismiss: core.dismissAssistant),
              ),
          ],
        ),
      ),
    );
  }

  Widget _header() => Padding(
        padding: const EdgeInsets.fromLTRB(24, 12, 12, 0),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(core.name, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w500)),
                  const Text('Seu assistente pessoal',
                      style: TextStyle(fontSize: 15, color: GaiaColors.textDim)),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Dispositivos conectados',
              icon: const Icon(Icons.devices_other_rounded, size: 28),
              onPressed: core.configured && core.config != null
                  ? () => showDevicesDialog(context, core.config!)
                  : null,
            ),
            IconButton(
              tooltip: 'Recarregar dispositivos',
              icon: const Icon(Icons.refresh_rounded, size: 28),
              onPressed: core.configured ? core.refreshEntities : null,
            ),
            IconButton(
              tooltip: 'Configurações',
              icon: const Icon(Icons.settings_rounded, size: 28),
              onPressed: core.config == null ? null : _openSettings,
            ),
          ],
        ),
      );

  Widget _brand(String wake) => Column(
        children: [
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: GradientText(core.name.toUpperCase().split('').join(' '),
                  style: const TextStyle(fontSize: 52, fontWeight: FontWeight.w300, letterSpacing: 10)),
            ),
          ),
          const SizedBox(height: 4),
          const Text('Sua voz conecta possibilidades',
              style: TextStyle(fontSize: 19, color: GaiaColors.textDim, fontWeight: FontWeight.w300)),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 14),
            decoration: BoxDecoration(
              color: GaiaColors.card.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(40),
              border: Border.all(color: GaiaColors.cardBorder),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.mic_none_rounded, color: GaiaColors.text),
              const SizedBox(width: 12),
              Text('Diga "$wake"', style: const TextStyle(fontSize: 18)),
            ]),
          ),
          const SizedBox(height: 22),
        ],
      );

  Widget _inputBox() => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: GaiaColors.cyan.withValues(alpha: 0.55), width: 1.2),
            boxShadow: [
              BoxShadow(color: GaiaColors.cyan.withValues(alpha: 0.18), blurRadius: 18),
            ],
            gradient: LinearGradient(colors: [
              GaiaColors.card.withValues(alpha: 0.95),
              const Color(0xFF0B1A2E).withValues(alpha: 0.95),
            ]),
          ),
          padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
          child: Row(children: [
            const Icon(Icons.graphic_eq_rounded, color: GaiaColors.cyan),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: _input,
                onSubmitted: (_) => _send(),
                decoration: const InputDecoration(
                  hintText: 'Testar comando digitado...',
                  hintStyle: TextStyle(color: GaiaColors.textDim),
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                ),
              ),
            ),
            InkWell(
              onTap: _send,
              customBorder: const CircleBorder(),
              child: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: GaiaColors.cyan, width: 1.5),
                  boxShadow: [BoxShadow(color: GaiaColors.cyan.withValues(alpha: 0.35), blurRadius: 12)],
                ),
                child: const Icon(Icons.send_rounded, color: GaiaColors.cyan),
              ),
            ),
          ]),
        ),
      );

  Widget _chat() {
    final items = core.messages.take(12).toList();
    if (items.isEmpty) return const SizedBox(height: 16);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Container(
        decoration: BoxDecoration(
          color: GaiaColors.card.withValues(alpha: 0.75),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: GaiaColors.cardBorder.withValues(alpha: 0.8)),
        ),
        child: Column(
          children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) Divider(height: 1, color: GaiaColors.cardBorder.withValues(alpha: 0.6), indent: 16, endIndent: 16),
              _MessageTile(items[i], core.name),
            ],
          ],
        ),
      ),
    );
  }

  Widget _features() => const Padding(
        padding: EdgeInsets.fromLTRB(8, 24, 8, 8),
        child: Row(
          children: [
            _Feature(Icons.shield_outlined, 'Privado e seguro', 'Seus dados, seu controle'),
            _Feature(Icons.bolt_outlined, 'Resposta rápida', 'Quando você precisa'),
            _Feature(Icons.settings_outlined, 'Funciona em segundo plano', 'Sempre pronto'),
          ],
        ),
      );
}

class _MessageTile extends StatelessWidget {
  const _MessageTile(this.m, this.assistantName);
  final ChatMessage m;
  final String assistantName;

  @override
  Widget build(BuildContext context) {
    final time = '${m.time.hour.toString().padLeft(2, '0')}:${m.time.minute.toString().padLeft(2, '0')}';
    final (name, nameColor) = switch (m.sender) {
      Sender.user => ('Você', GaiaColors.text),
      Sender.gaia => (assistantName, GaiaColors.cyan),
      Sender.system => ('Sistema', GaiaColors.textDim),
    };
    final avatar = m.sender == Sender.user
        ? const CircleAvatar(
            radius: 18,
            backgroundColor: Color(0xFF1B2638),
            child: Icon(Icons.person, color: GaiaColors.textDim, size: 22))
        : SizedBox.square(
            dimension: 36,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(width: 3, color: Colors.transparent),
                gradient: const SweepGradient(colors: GaiaColors.ring),
              ),
              child: Container(
                margin: const EdgeInsets.all(3),
                decoration: const BoxDecoration(shape: BoxShape.circle, color: GaiaColors.card),
              ),
            ),
          );
    return Tooltip(
      message: m.details.join('\n'),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            avatar,
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, style: TextStyle(color: nameColor, fontSize: 15)),
                  const SizedBox(height: 2),
                  Text.rich(TextSpan(children: [
                    TextSpan(text: m.text),
                    if (m.sender == Sender.gaia)
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: Icon(m.ok ? Icons.check_box_rounded : Icons.error_rounded,
                              size: 18, color: m.ok ? GaiaColors.ok : GaiaColors.error),
                        ),
                      ),
                  ]), style: TextStyle(fontSize: 15, color: m.ok ? GaiaColors.text : GaiaColors.error)),
                ],
              ),
            ),
            Text(time, style: const TextStyle(color: GaiaColors.textDim, fontSize: 13)),
          ],
        ),
      ),
    );
  }
}

class _Feature extends StatelessWidget {
  const _Feature(this.icon, this.title, this.subtitle);
  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(children: [
          Icon(icon, size: 34, color: const Color(0xFF8FA6D9)),
          const SizedBox(height: 10),
          Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 14)),
          const SizedBox(height: 4),
          Text(subtitle,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: GaiaColors.textDim)),
        ]),
      );
}

class _Footer extends StatelessWidget {
  const _Footer();

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
        child: Row(children: [
          Expanded(child: Divider(color: GaiaColors.blue.withValues(alpha: 0.35))),
          const Flexible(
            flex: 4,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: Text('Mais do que comandos. Uma casa que te entende.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: GaiaColors.textDim, fontSize: 13)),
            ),
          ),
          Expanded(child: Divider(color: GaiaColors.blue.withValues(alpha: 0.35))),
        ]),
      );
}
