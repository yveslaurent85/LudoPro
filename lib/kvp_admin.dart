import 'package:flutter/material.dart' hide Text;

import 'accounts.dart';
import 'lang.dart';

/// Administrateur : joueurs virtuels (🤖 Bot) — réglages, parties, victoires et bilan Katika.
class AdminKvpScreen extends StatefulWidget {
  const AdminKvpScreen({super.key});

  @override
  State<AdminKvpScreen> createState() => _AdminKvpScreenState();
}

class _AdminKvpScreenState extends State<AdminKvpScreen> {
  static const Color _ink = Color(0xFF12183A);
  static const Color _muted = Color(0xFF56608A);
  static const Color _green = Color(0xFF17A34A);
  static const Color _red = Color(0xFFD93025);

  bool _loading = true;
  bool _saving = false;
  String? _error;
  Map<String, dynamic> _cfg = {};
  List<Map<String, dynamic>> _bots = [];
  final _wait = TextEditingController();
  final _waitMax = TextEditingController();
  final _step = TextEditingController();
  final _maxStake = TextEditingController();
  final _blunder = TextEditingController();
  bool _enabled = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _wait.dispose();
    _waitMax.dispose();
    _step.dispose();
    _maxStake.dispose();
    _blunder.dispose();
    super.dispose();
  }

  int _n(dynamic v) => (v is num) ? v.toInt() : int.tryParse('$v') ?? 0;
  String _f(int v) {
    final s = v.abs().toString();
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write(' ');
      b.write(s[i]);
    }
    return '${v < 0 ? '-' : ''}$b';
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await Wallet.kvpAdminGet();
      _cfg = Map<String, dynamic>.from(r['config'] as Map? ?? {});
      _bots = [for (final p in (r['profiles'] as List? ?? const [])) Map<String, dynamic>.from(p as Map)];
      _enabled = _cfg['enabled'] != false;
      _wait.text = '${_n(_cfg['waitSec'])}';
      _waitMax.text = '${_n(_cfg['waitMaxSec'])}';
      _step.text = '${_n(_cfg['stepSec'])}';
      _maxStake.text = '${_n(_cfg['maxStake'])}';
      _blunder.text = '${_n(_cfg['blunderPct'])}';
    } catch (e) {
      _error = '$e';
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await Wallet.kvpAdminSet({
        'enabled': _enabled,
        'waitSec': int.tryParse(_wait.text) ?? 30,
        'waitMaxSec': int.tryParse(_waitMax.text) ?? 55,
        'stepSec': int.tryParse(_step.text) ?? 20,
        'maxStake': int.tryParse(_maxStake.text) ?? 1000,
        'blunderPct': int.tryParse(_blunder.text) ?? 35,
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Réglages enregistrés', 'Settings saved'))));
      }
      await _load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
    if (mounted) setState(() => _saving = false);
  }

  Widget _field(String label, TextEditingController c) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          controller: c,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: label, border: const OutlineInputBorder(), isDense: true),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final played = _bots.fold<int>(0, (a, b) => a + _n(b['played']));
    final won = _bots.fold<int>(0, (a, b) => a + _n(b['won']));
    final net = _bots.fold<int>(0, (a, b) => a + _n(b['net']));
    final rate = played > 0 ? (won * 100 / played) : 0.0;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Joueurs virtuels', 'Virtual players')),
        actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh))],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(20), child: Text(_error!)))
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(tr('Total des joueurs virtuels', 'All virtual players'),
                                style: const TextStyle(fontWeight: FontWeight.w900, color: _ink, fontSize: 16)),
                            const SizedBox(height: 8),
                            Text(tr('Parties jouées : $played', 'Games played: $played')),
                            Text(tr('Victoires : $won (${rate.toStringAsFixed(1)} %)', 'Wins: $won (${rate.toStringAsFixed(1)} %)')),
                            Text(
                              tr('Bilan Katika : ${_f(net)} FCFA', 'Katika result: ${_f(net)} FCFA'),
                              style: TextStyle(fontWeight: FontWeight.w900, color: net >= 0 ? _green : _red),
                            ),
                            Text(tr('Bilan positif = les bots ont gagné de l\'argent aux joueurs.', 'Positive = bots won money from players.'),
                                style: const TextStyle(color: _muted, fontSize: 12)),
                          ],
                        ),
                      ),
                    ),
                    for (final b in _bots)
                      Card(
                        child: ListTile(
                          leading: const Text('🤖', style: TextStyle(fontSize: 26)),
                          title: Text('${b['pseudo']} · ${b['style'] ?? ''}',
                              style: const TextStyle(fontWeight: FontWeight.w800, color: _ink)),
                          subtitle: Text(tr(
                            'Parties ${_n(b['played'])} · victoires ${_n(b['won'])} (${b['winRate']} %)\nMises financées ${_f(_n(b['staked']))} · bilan ${_f(_n(b['net']))} FCFA',
                            'Games ${_n(b['played'])} · wins ${_n(b['won'])} (${b['winRate']} %)\nStakes funded ${_f(_n(b['staked']))} · result ${_f(_n(b['net']))} FCFA',
                          )),
                          isThreeLine: true,
                        ),
                      ),
                    const SizedBox(height: 8),
                    Text(tr('Réglages', 'Settings'),
                        style: const TextStyle(fontWeight: FontWeight.w900, color: _ink, fontSize: 16)),
                    SwitchListTile(
                      value: _enabled,
                      onChanged: (v) => setState(() => _enabled = v),
                      title: Text(tr('Joueurs virtuels activés', 'Virtual players enabled')),
                      contentPadding: EdgeInsets.zero,
                    ),
                    _field(tr('1er bot : attente minimale (secondes)', '1st bot: min wait (s)'), _wait),
                    _field(tr('1er bot : attente maximale (secondes)', '1st bot: max wait (s)'), _waitMax),
                    _field(tr('Délai entre deux bots (secondes)', 'Delay between bots (s)'), _step),
                    _field(tr('Mise maximale avec bots (FCFA)', 'Max stake with bots (FCFA)'), _maxStake),
                    _field(tr('Erreurs volontaires du bot (%) — plus haut = bot plus faible', 'Bot blunders (%) — higher = weaker bot'), _blunder),
                    FilledButton(
                      onPressed: _saving ? null : _save,
                      child: Text(_saving ? tr('Enregistrement...', 'Saving...') : tr('Enregistrer', 'Save')),
                    ),
                  ],
                ),
    );
  }
}
