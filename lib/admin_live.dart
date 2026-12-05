import 'package:flutter/material.dart';

import 'accounts.dart';

/// Administrateur : parties Ludo en cours. Terminer une partie : le joueur absent est déclaré forfait.
class AdminLiveGamesScreen extends StatefulWidget {
  const AdminLiveGamesScreen({super.key});

  @override
  State<AdminLiveGamesScreen> createState() => _AdminLiveGamesScreenState();
}

class _AdminLiveGamesScreenState extends State<AdminLiveGamesScreen> {
  static const Color _ink = Color(0xFF12183A);
  static const Color _muted = Color(0xFF56608A);
  static const Color _red = Color(0xFFD93025);
  static const Color _green = Color(0xFF17A34A);

  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _items = [];
  String? _busy;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await Wallet.adminLiveGames();
      final l = r['items'];
      _items = l is List ? [for (final x in l) Map<String, dynamic>.from(x as Map)] : [];
    } catch (e) {
      _error = Wallet.errorText(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  void _toast(String s) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(s)));
  }

  Future<void> _end(Map<String, dynamic> g, {String? playerUid, String? playerName}) async {
    final id = g['id'] as String;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Terminer la partie ?'),
        content: Text(playerUid == null
            ? 'Les joueurs absents sont déclarés forfait et la partie est réglée.'
            : '$playerName est déclaré forfait et la partie est réglée.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Terminer')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = id);
    try {
      final r = await Wallet.adminEndGame(id, playerUid: playerUid);
      final f = r['forfeited'];
      _toast('Partie terminée. Forfait : ${f is List ? f.join(', ') : ''}');
    } catch (e) {
      _toast(Wallet.errorText(e));
    }
    if (mounted) setState(() => _busy = null);
    _load();
  }

  String _dur(int s) => s >= 60 ? '${s ~/ 60} min ${s % 60} s' : '$s s';

  Widget _card(Map<String, dynamic> g) {
    final players = [for (final p in (g['players'] as List? ?? [])) Map<String, dynamic>.from(p as Map)];
    final stake = (g['stake'] as num?)?.toInt() ?? 0;
    final srv = g['srv'] == true;
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 6, 14, 6),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 6, offset: Offset(0, 2))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Ludo · ${stake > 0 ? Wallet.format(stake) : 'gratuit'} · ${g['variant']}',
            style: const TextStyle(color: _ink, fontWeight: FontWeight.w900, fontSize: 15)),
        const SizedBox(height: 6),
        for (final p in players)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(children: [
              Text(p['bot'] == true ? '🤖' : '👤'),
              const SizedBox(width: 6),
              Expanded(
                child: Text(p['name'] as String,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: _ink, fontWeight: FontWeight.w700)),
              ),
              if (p['bot'] != true)
                Text(
                  (p['awaySec'] as num? ?? 0) > 20 ? 'absent ${_dur((p['awaySec'] as num).toInt())}' : 'en ligne',
                  style: TextStyle(
                      color: (p['awaySec'] as num? ?? 0) > 20 ? _red : _green,
                      fontWeight: FontWeight.w800,
                      fontSize: 12),
                ),
              if (p['bot'] != true && srv)
                TextButton(
                  onPressed: _busy != null
                      ? null
                      : () => _end(g, playerUid: p['uid'] as String, playerName: p['name'] as String),
                  child: const Text('Forfait', style: TextStyle(color: _red, fontWeight: FontWeight.w900)),
                ),
            ]),
          ),
        const SizedBox(height: 6),
        if (!srv)
          const Text('Partie non gérée par le serveur : impossible de la terminer d\'ici.',
              style: TextStyle(color: _muted, fontSize: 12))
        else
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: _red),
              onPressed: _busy != null ? null : () => _end(g),
              icon: _busy == g['id']
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.flag),
              label: const Text('Terminer : les absents sont forfait'),
            ),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF2F5FF),
      appBar: AppBar(
        title: const Text('Parties en cours'),
        actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh))],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(20), child: Text(_error!)))
              : _items.isEmpty
                  ? const Center(child: Text('Aucune partie Ludo en cours.'))
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView(children: [for (final g in _items) _card(g)]),
                    ),
    );
  }
}
