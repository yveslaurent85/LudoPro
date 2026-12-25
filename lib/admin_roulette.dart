import 'package:flutter/material.dart' hide Text;

import 'accounts.dart';
import 'lang.dart';

/// Administrateur : PRESTIGE ROULETTE — limites, durées, jetons, suspension, statistiques, audit.
/// Aucun réglage ne permet de choisir un numéro : le tirage est cryptographique et publié (engagement SHA-256).
/// Les changements s'appliquent aux manches créées après l'enregistrement.
class AdminRouletteScreen extends StatefulWidget {
  const AdminRouletteScreen({super.key});

  @override
  State<AdminRouletteScreen> createState() => _AdminRouletteScreenState();
}

class _AdminRouletteScreenState extends State<AdminRouletteScreen> {
  Map<String, dynamic> _o = {};
  bool _loading = true;
  bool _saving = false;
  bool _susp = false;
  final _minC = TextEditingController();
  final _maxC = TextEditingController();
  final _totC = TextEditingController();
  final _betMsC = TextEditingController();
  final _spinMsC = TextEditingController();
  final _resMsC = TextEditingController();
  final _chipsC = TextEditingController();
  final _reasonC = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_minC, _maxC, _totC, _betMsC, _spinMsC, _resMsC, _chipsC, _reasonC]) {
      c.dispose();
    }
    super.dispose();
  }

  int _i(dynamic v) => v is num ? v.toInt() : 0;
  void _toast(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _load() async {
    try {
      _o = await Wallet.adminRouOverview();
      final c = Map<String, dynamic>.from((_o['cfg'] as Map?) ?? const {});
      _minC.text = '${_i(c['minBet'])}';
      _maxC.text = '${_i(c['maxBet'])}';
      _totC.text = '${_i(c['maxTotal'])}';
      _betMsC.text = '${_i(c['bettingMs'])}';
      _spinMsC.text = '${_i(c['spinMs'])}';
      _resMsC.text = '${_i(c['resultMs'])}';
      _chipsC.text = [for (final q in (c['chips'] as List? ?? const [])) _i(q)].join(', ');
      _susp = c['suspended'] == true;
    } catch (e) {
      _toast(Wallet.errorText(e));
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _save() async {
    final reason = _reasonC.text.trim();
    if (reason.length < 3) {
      _toast(tr('Indique le motif de la modification.', 'Enter the reason for the change.'));
      return;
    }
    final chips = _chipsC.text.split(RegExp(r'[ ,;]+')).where((x) => x.isNotEmpty).map(int.tryParse).whereType<int>().toList();
    setState(() => _saving = true);
    try {
      final r = await Wallet.adminRouConfig(<String, dynamic>{
        'minBet': int.tryParse(_minC.text.trim()),
        'maxBet': int.tryParse(_maxC.text.trim()),
        'maxTotal': int.tryParse(_totC.text.trim()),
        'bettingMs': int.tryParse(_betMsC.text.trim()),
        'spinMs': int.tryParse(_spinMsC.text.trim()),
        'resultMs': int.tryParse(_resMsC.text.trim()),
        'chips': chips,
        'suspended': _susp,
        'reason': reason,
      });
      _toast(_i(r['changed']) == 0 ? tr('Aucun changement.', 'No change.') : tr('Enregistré. ', 'Saved. ') + '${r['note'] ?? ''}');
      _reasonC.clear();
      await _load();
    } catch (e) {
      _toast(Wallet.errorText(e));
    }
    if (mounted) setState(() => _saving = false);
  }

  Widget _f(String label, TextEditingController c) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(controller: c, keyboardType: TextInputType.text, decoration: InputDecoration(labelText: label, border: const OutlineInputBorder())),
      );

  String _fc(int n) => '$n FCFA';

  Widget _stat(String t, Map<String, dynamic> m) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Text('$t : ${_i(m['rounds'])} manches · ${_i(m['players'])} joueurs · misé ${_fc(_i(m['staked']))} · payé ${_fc(_i(m['paid']))} · marge ${_fc(_i(m['ggr']))}${m['rtpObs'] != null ? ' · retour ${m['rtpObs']} %' : ''}'),
      );

  @override
  Widget build(BuildContext context) {
    final total = Map<String, dynamic>.from((_o['total'] as Map?) ?? const {});
    final daily = (_o['daily'] as List?) ?? const [];
    final alerts = (_o['alerts'] as List?) ?? const [];
    final audit = (_o['audit'] as List?) ?? const [];
    final hist = (_o['history'] as List?) ?? const [];
    return Scaffold(
      appBar: AppBar(title: Text('Prestige Roulette')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              for (final a in alerts)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(10),
                  color: const Color(0xFFFFE9B0),
                  child: Text('$a'),
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr('Jeu suspendu', 'Game suspended')),
                subtitle: Text(tr('Plus aucune nouvelle mise (les manches en cours se terminent).', 'No new bets (running rounds finish).')),
                value: _susp,
                onChanged: (v) => setState(() => _susp = v),
              ),
              Text(tr('Retour théorique : 97,3 % (roulette européenne, 36/37) — fixe, non modifiable.', 'Theoretical return: 97.3 % (European roulette, 36/37) — fixed.'),
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              _f(tr('Mise minimale par case (FCFA)', 'Min bet per spot'), _minC),
              _f(tr('Mise maximale par case (FCFA)', 'Max bet per spot'), _maxC),
              _f(tr('Mise totale maximale par manche (FCFA)', 'Max total per round'), _totC),
              _f(tr('Durée des paris (ms, 8000–90000)', 'Betting time (ms)'), _betMsC),
              _f(tr('Durée de l\'animation (ms, 6000–20000)', 'Spin time (ms)'), _spinMsC),
              _f(tr('Affichage du résultat (ms, 3000–20000)', 'Result time (ms)'), _resMsC),
              _f(tr('Valeurs des jetons (séparées par des virgules, 8 max)', 'Chip values'), _chipsC),
              _f(tr('Motif de la modification (obligatoire)', 'Reason (required)'), _reasonC),
              SizedBox(
                height: 48,
                child: ElevatedButton(onPressed: _saving ? null : _save, child: Text(_saving ? '…' : tr('Enregistrer', 'Save'))),
              ),
              const SizedBox(height: 20),
              Text(tr('Statistiques', 'Statistics'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
              _stat(tr('Total', 'Total'), total),
              for (final d in daily) _stat('${(d as Map)['day']}', Map<String, dynamic>.from(d)),
              const SizedBox(height: 16),
              Text(tr('Derniers numéros', 'Last numbers'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
              const SizedBox(height: 6),
              Text([for (final h in hist) '${(h as Map)['n']}'].join(' · ')),
              const SizedBox(height: 16),
              Text(tr('Journal des modifications', 'Change log'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
              for (final a in audit)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Text('${(a as Map)['key']} : ${a['old']} → ${a['new']} · ${a['reason']}'),
                ),
            ]),
    );
  }
}
