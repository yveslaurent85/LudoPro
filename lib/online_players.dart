import 'dart:async';

import 'package:flutter/material.dart' hide Text;

import 'accounts.dart';
import 'lang.dart';

/// Joueurs connectés en ce moment (pseudos seulement). Les joueurs virtuels (🤖 Bot) sont
/// toujours en ligne et affichés à part, avec leur propre compteur.
class OnlinePlayersScreen extends StatefulWidget {
  const OnlinePlayersScreen({super.key});

  @override
  State<OnlinePlayersScreen> createState() => _OnlinePlayersScreenState();
}

class _OnlinePlayersScreenState extends State<OnlinePlayersScreen> {
  static const Color _ink = Color(0xFF12183A);
  static const Color _muted = Color(0xFF56608A);
  static const Color _green = Color(0xFF17A34A);

  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _humans = [];
  List<Map<String, dynamic>> _bots = [];
  int _humansCount = 0;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _load();
    _t = Timer.periodic(const Duration(seconds: 20), (_) => _load(silent: true));
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) setState(() => _loading = true);
    try {
      final r = await Wallet.onlinePlayers();
      _humans = [for (final p in (r['humans'] as List? ?? const [])) Map<String, dynamic>.from(p as Map)];
      _bots = [for (final p in (r['bots'] as List? ?? const [])) Map<String, dynamic>.from(p as Map)];
      _humansCount = (r['humansCount'] as num?)?.toInt() ?? _humans.length;
      _error = null;
    } catch (e) {
      if (!silent) _error = '$e';
    }
    if (mounted) setState(() => _loading = false);
  }

  Widget _row(String name, {required bool bot, bool me = false}) => ListTile(
        dense: true,
        leading: Stack(
          clipBehavior: Clip.none,
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: const Color(0xFFE3EAFF),
              child: bot
                  ? const Text('🤖')
                  : Text(name.isEmpty ? '?' : name.characters.first.toUpperCase(),
                      style: const TextStyle(fontWeight: FontWeight.w900, color: _ink)),
            ),
            Positioned(
              right: -1,
              bottom: -1,
              child: Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  color: _green,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2),
                ),
              ),
            ),
          ],
        ),
        title: Text(
          bot ? '$name 🤖 Bot' : (me ? '$name (${tr('toi', 'you')})' : name),
          style: const TextStyle(fontWeight: FontWeight.w700, color: _ink),
        ),
        subtitle: Text(
          bot ? tr('Joueur virtuel · toujours en ligne', 'Virtual player · always online') : tr('En ligne', 'Online'),
          style: const TextStyle(color: _muted, fontSize: 12),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Joueurs en ligne', 'Players online')),
        actions: [IconButton(onPressed: () => _load(), icon: const Icon(Icons.refresh))],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(20), child: Text(_error!)))
              : ListView(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                      child: Text(
                        tr('$_humansCount joueur${_humansCount > 1 ? 's' : ''} en ligne', '$_humansCount player${_humansCount == 1 ? '' : 's'} online'),
                        style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18, color: _ink),
                      ),
                    ),
                    for (final p in _humans) _row('${p['name']}', bot: false, me: p['me'] == true),
                    if (_humans.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(tr('Aucun autre joueur en ligne pour le moment.', 'No other players online right now.'),
                            style: const TextStyle(color: _muted)),
                      ),
                    if (_bots.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 18, 16, 4),
                        child: Text(
                          tr('${_bots.length} joueurs virtuels', '${_bots.length} virtual players'),
                          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: _ink),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                        child: Text(
                          tr('Ils complètent les tables et sont toujours signalés « Bot ».', 'They fill tables and are always labelled "Bot".'),
                          style: const TextStyle(color: _muted, fontSize: 12),
                        ),
                      ),
                      for (final b in _bots) _row('${b['name']}', bot: true),
                    ],
                    const SizedBox(height: 24),
                  ],
                ),
    );
  }
}
