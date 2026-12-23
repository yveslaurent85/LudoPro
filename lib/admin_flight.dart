import 'package:flutter/material.dart' hide Text;

import 'accounts.dart';
import 'lang.dart';

/// Administrateur : AVIATOR PRESTIGE — RTP, limites, durées, suspension, statistiques et journal d'audit.
/// Le RTP s'applique aux manches créées APRÈS l'enregistrement ; chaque manche publie son RTP.
/// Aucun réglage ne permet de choisir le multiplicateur d'une manche.
class AdminFlightScreen extends StatefulWidget {
  const AdminFlightScreen({super.key});

  @override
  State<AdminFlightScreen> createState() => _AdminFlightScreenState();
}

class _AdminFlightScreenState extends State<AdminFlightScreen> {
  static const Color _ink = Color(0xFF12183A);
  static const Color _muted = Color(0xFF56608A);

  Map<String, dynamic> _o = {};
  bool _loading = true;
  bool _saving = false;
  bool _susp = false;
  final _rtpC = TextEditingController();
  final _minC = TextEditingController();
  final _maxC = TextEditingController();
  final _winC = TextEditingController();
  final _multC = TextEditingController();
  final _betMsC = TextEditingController();
  final _coolMsC = TextEditingController();
  final _quickC = TextEditingController();
  final _reasonC = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_rtpC, _minC, _maxC, _winC, _multC, _betMsC, _coolMsC, _quickC, _reasonC]) {
      c.dispose();
    }
    super.dispose();
  }

  int _i(dynamic v) => v is num ? v.toInt() : 0;
  double _d(dynamic v) => v is num ? v.toDouble() : 0;
  void _toast(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _load() async {
    try {
      _o = await Wallet.adminFlightOverview();
      final c = Map<String, dynamic>.from((_o['cfg'] as Map?) ?? const {});
      final rtp = _d(c['rtp']);
      _rtpC.text = rtp == rtp.roundToDouble() ? '${rtp.round()}' : '$rtp';
      _minC.text = '${_i(c['minStake'])}';
      _maxC.text = '${_i(c['maxStake'])}';
      _winC.text = '${_i(c['maxWin'])}';
      _multC.text = '${_i(c['maxMult'])}';
      _betMsC.text = '${_i(c['bettingMs'])}';
      _coolMsC.text = '${_i(c['cooldownMs'])}';
      _quickC.text = [for (final q in (c['quick'] as List? ?? const [])) _i(q)].join(', ');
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
    final rtp = double.tryParse(_rtpC.text.replaceAll(',', '.'));
    final quick = [
      for (final p in _quickC.text.split(RegExp(r'[,\s;]+')))
        if (int.tryParse(p) != null) int.parse(p)
    ];
    setState(() => _saving = true);
    try {
      final r = await Wallet.adminFlightConfig(<String, dynamic>{
        if (rtp != null) 'rtp': rtp,
        'minStake': int.tryParse(_minC.text) ?? 100,
        'maxStake': int.tryParse(_maxC.text) ?? 50000,
        'maxWin': int.tryParse(_winC.text) ?? 1000000,
        'maxMult': int.tryParse(_multC.text) ?? 1000,
        'bettingMs': int.tryParse(_betMsC.text) ?? 8000,
        'cooldownMs': int.tryParse(_coolMsC.text) ?? 4000,
        'quick': quick,
        'suspended': _susp,
        'reason': reason,
      });
      _toast(_i(r['changed']) == 0
          ? tr('Aucun changement.', 'No change.')
          : tr('${_i(r['changed'])} paramètre(s) enregistré(s). Appliqué à partir de la prochaine manche.',
              '${_i(r['changed'])} setting(s) saved. Applies from the next round.'));
      _reasonC.clear();
      await _load();
    } catch (e) {
      _toast(Wallet.errorText(e));
    }
    if (mounted) setState(() => _saving = false);
  }

  Widget _card(String title, List<Widget> children) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFD6DEF3))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(color: _ink, fontSize: 16, fontWeight: FontWeight.w900)),
          const SizedBox(height: 8),
          ...children,
        ]),
      );

  Widget _kv(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Expanded(child: Text(k, style: const TextStyle(color: _muted, fontSize: 13))),
          Text(v, style: const TextStyle(color: _ink, fontSize: 13, fontWeight: FontWeight.w800)),
        ]),
      );

  Widget _field(String label, TextEditingController c, {bool decimal = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextField(
          controller: c,
          keyboardType: TextInputType.numberWithOptions(decimal: decimal),
          decoration: InputDecoration(labelText: label, isDense: true, border: const OutlineInputBorder()),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final t = Map<String, dynamic>.from((_o['total'] as Map?) ?? const {});
    final alerts = [for (final a in (_o['alerts'] as List? ?? const [])) '$a'];
    final daily = (_o['daily'] as List? ?? const []);
    final audit = (_o['audit'] as List? ?? const []);
    final hist = (_o['history'] as List? ?? const []);
    return Scaffold(
      appBar: AppBar(title: const Text('AVIATOR PRESTIGE · administration')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(14), children: [
              for (final a in alerts)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: const Color(0xFFFFF1D6), borderRadius: BorderRadius.circular(10)),
                  child: Text(a, style: const TextStyle(color: _ink, fontWeight: FontWeight.w700)),
                ),
              _card(tr('Réglages', 'Settings'), [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('Jeu suspendu', 'Game suspended')),
                  subtitle: Text(tr('La manche en cours se termine, aucune nouvelle ne démarre.', 'Current round finishes, no new one starts.')),
                  value: _susp,
                  onChanged: (v) => setState(() => _susp = v),
                ),
                _field(tr('RTP (%) — retour théorique aux joueurs', 'RTP (%)'), _rtpC, decimal: true),
                _field(tr('Mise minimale (FCFA)', 'Minimum stake'), _minC),
                _field(tr('Mise maximale (FCFA)', 'Maximum stake'), _maxC),
                _field(tr('Gain maximal par mise (FCFA)', 'Max win per bet'), _winC),
                _field(tr('Multiplicateur maximal (x)', 'Max multiplier'), _multC),
                _field(tr('Durée des mises (ms, 4000 à 30000)', 'Betting time (ms)'), _betMsC),
                _field(tr('Pause après le crash (ms, 2000 à 15000)', 'Pause after crash (ms)'), _coolMsC),
                _field(tr('Montants rapides (séparés par des virgules)', 'Quick amounts'), _quickC),
                _field(tr('Motif de la modification (obligatoire)', 'Reason (required)'), _reasonC),
                Text(
                  tr('Le RTP s\'applique aux manches créées après l\'enregistrement. Chaque manche publie son RTP, et chaque changement est inscrit au journal. Le résultat d\'une manche ne peut jamais être choisi.',
                      'RTP applies to rounds created after saving. Every round publishes its RTP and every change is logged. A round result can never be chosen.'),
                  style: const TextStyle(color: _muted, fontSize: 12),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: _saving ? null : _save,
                    child: Text(_saving ? '…' : tr('Enregistrer', 'Save')),
                  ),
                ),
              ]),
              _card(tr('Résultats financiers', 'Financial results'), [
                _kv(tr('Manches', 'Rounds'), '${_i(t['rounds'])}'),
                _kv(tr('Mises', 'Bets'), '${_i(t['bets'])}'),
                _kv(tr('Crashs immédiats (1,00x)', 'Instant crashes'), '${_i(t['instant'])}'),
                _kv(tr('Total des mises', 'Total staked'), Wallet.format(_i(t['staked']))),
                _kv(tr('Total des gains', 'Total paid'), Wallet.format(_i(t['paid']))),
                _kv(tr('Résultat brut du jeu', 'Gross result'), Wallet.format(_i(t['result']))),
                _kv(tr('RTP observé', 'Observed RTP'), t['rtpObs'] == null ? '—' : '${t['rtpObs']} %'),
              ]),
              _card(tr('Derniers jours', 'Recent days'), [
                if (daily.isEmpty) Text(tr('Aucune donnée.', 'No data.'), style: const TextStyle(color: _muted)),
                for (final d in daily)
                  _kv('${(d as Map)['day']} · ${_i(d['bets'])} ${tr('mises', 'bets')}',
                      '${Wallet.format(_i(d['staked']))} → ${Wallet.format(_i(d['result']))}'),
              ]),
              _card(tr('Derniers crashs', 'Latest crashes'), [
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final h in hist) Text('${(h as Map)['c']}x', style: const TextStyle(color: _ink, fontWeight: FontWeight.w700)),
                ]),
              ]),
              _card(tr('Journal des modifications', 'Change log'), [
                if (audit.isEmpty) Text(tr('Aucune modification.', 'No changes.'), style: const TextStyle(color: _muted)),
                for (final a in audit)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Text('${(a as Map)['key']} : ${a['old']} → ${a['new']}\n${a['reason']}',
                        style: const TextStyle(color: _ink, fontSize: 12)),
                  ),
              ]),
            ]),
    );
  }
}
