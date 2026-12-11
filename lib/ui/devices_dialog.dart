import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../config.dart';
import '../ha/ha_client.dart';
import '../nlu/models.dart';
import 'gaia_theme.dart';

/// Pop-up com os dispositivos/entidades que o assistente consegue controlar,
/// lidos agora do Home Assistant (mesmo filtro usado pelos comandos de voz).
Future<void> showDevicesDialog(BuildContext context, AppConfig config) => showDialog(
      context: context,
      builder: (_) => _DevicesDialog(config),
    );

const _domainInfo = <String, (IconData, String)>{
  'light': (Icons.lightbulb_outline_rounded, 'Luz'),
  'switch': (Icons.power_settings_new_rounded, 'Interruptor'),
  'scene': (Icons.auto_awesome_outlined, 'Cenário'),
  'script': (Icons.play_circle_outline_rounded, 'Rotina'),
  'fan': (Icons.mode_fan_off_outlined, 'Ventilador'),
  'cover': (Icons.blinds_outlined, 'Persiana/cortina'),
  'climate': (Icons.ac_unit_rounded, 'Ar-condicionado'),
  'media_player': (Icons.speaker_outlined, 'Mídia'),
  'input_boolean': (Icons.toggle_on_outlined, 'Chave virtual'),
};

class _DevicesDialog extends StatefulWidget {
  const _DevicesDialog(this.config);
  final AppConfig config;

  @override
  State<_DevicesDialog> createState() => _DevicesDialogState();
}

class _DevicesDialogState extends State<_DevicesDialog> {
  late Future<List<HaEntity>> _future = _load();
  String _filter = '';

  Future<List<HaEntity>> _load() async {
    final c = widget.config;
    final list = await HaClient(c.haUrl, c.haToken).fetchEntities();
    list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  bool _matches(HaEntity e) {
    if (_filter.isEmpty) return true;
    final f = _filter.toLowerCase();
    return e.name.toLowerCase().contains(f) ||
        e.id.toLowerCase().contains(f) ||
        (e.area ?? '').toLowerCase().contains(f);
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return Dialog(
      backgroundColor: GaiaColors.card,
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: GaiaColors.cardBorder),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 560, maxHeight: size.height * 0.85),
        child: FutureBuilder<List<HaEntity>>(
          future: _future,
          builder: (context, snap) {
            final all = snap.data ?? const <HaEntity>[];
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _title(snap.hasData ? all.length : null),
                if (snap.hasData)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: TextField(
                      onChanged: (v) => setState(() => _filter = v.trim()),
                      style: const TextStyle(color: GaiaColors.text),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: 'Buscar por nome, cômodo ou ID',
                        hintStyle: const TextStyle(color: GaiaColors.textDim),
                        prefixIcon: const Icon(Icons.search_rounded, color: GaiaColors.textDim),
                        filled: true,
                        fillColor: GaiaColors.bgTop,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: GaiaColors.cardBorder),
                        ),
                      ),
                    ),
                  ),
                Flexible(child: _body(snap, all)),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 8, 8),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text('Toque para copiar o ID (útil nos Apelidos).',
                            style: TextStyle(fontSize: 12, color: GaiaColors.textDim)),
                      ),
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Fechar', style: TextStyle(color: GaiaColors.cyan)),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _title(int? count) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 8, 8),
        child: Row(
          children: [
            const Icon(Icons.devices_other_rounded, color: GaiaColors.cyan),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                count == null ? 'Dispositivos do Home Assistant' : 'Dispositivos ($count)',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w500, color: GaiaColors.text),
              ),
            ),
            IconButton(
              tooltip: 'Recarregar',
              icon: const Icon(Icons.refresh_rounded, color: GaiaColors.textDim),
              onPressed: () => setState(() => _future = _load()),
            ),
          ],
        ),
      );

  Widget _body(AsyncSnapshot<List<HaEntity>> snap, List<HaEntity> all) {
    if (snap.connectionState != ConnectionState.done) {
      return const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: CircularProgressIndicator(color: GaiaColors.cyan)),
      );
    }
    if (snap.hasError) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Text('Não consegui buscar no Home Assistant:\n${snap.error}',
            style: const TextStyle(color: GaiaColors.error)),
      );
    }
    final items = all.where(_matches).toList();
    if (items.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: Text('Nenhum dispositivo encontrado.', style: TextStyle(color: GaiaColors.textDim)),
      );
    }

    // Agrupa por cômodo; sem cômodo vai para o fim.
    final groups = <String, List<HaEntity>>{};
    for (final e in items) {
      groups.putIfAbsent(e.area ?? '', () => []).add(e);
    }
    final areas = groups.keys.toList()
      ..sort((a, b) {
        if (a.isEmpty) return 1;
        if (b.isEmpty) return -1;
        return a.toLowerCase().compareTo(b.toLowerCase());
      });
    final aliases = widget.config.aliasMap;

    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.only(bottom: 8),
      children: [
        for (final area in areas) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
            child: Text(
              area.isEmpty ? 'SEM CÔMODO' : area.toUpperCase(),
              style: const TextStyle(
                  fontSize: 12, letterSpacing: 1.2, color: GaiaColors.cyan, fontWeight: FontWeight.w600),
            ),
          ),
          for (final e in groups[area]!) _tile(e, aliases[e.id]),
        ],
      ],
    );
  }

  Widget _tile(HaEntity e, List<String>? alias) {
    final (icon, kind) = _domainInfo[e.domain] ?? (Icons.device_unknown_outlined, e.domain);
    final sub = [kind, e.id, if (alias != null && alias.isNotEmpty) 'apelido: ${alias.join(', ')}'];
    return ListTile(
      dense: true,
      leading: Icon(icon, color: GaiaColors.text),
      title: Text(e.name, style: const TextStyle(color: GaiaColors.text, fontSize: 15)),
      subtitle: Text(sub.join(' · '), style: const TextStyle(color: GaiaColors.textDim, fontSize: 12)),
      onTap: () {
        Clipboard.setData(ClipboardData(text: e.id));
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text('Copiado: ${e.id}'), duration: const Duration(seconds: 1)),
        );
      },
    );
  }
}
