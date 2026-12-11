import 'package:flutter/material.dart' hide Text;

import 'accounts.dart';
import 'lang.dart';

/// Administrateur : PRESTIGE HIGH & LOW — RTP, limites, modes, statistiques et journal d'audit.
class AdminHiLoScreen extends StatefulWidget {
  const AdminHiLoScreen({super.key});

  @override
  State<AdminHiLoScreen> createState() => _AdminHiLoScreenState();
}

class _AdminHiLoScreenState extends State<AdminHiLoScreen> {
  static const Color _ink = Color(0xFF12183A);
  static const Color _muted = Color(0xFF56608A);
  static const List<double> _rtps = [60, 65, 70, 75, 80, 85, 90, 95, 97];

  Map<String, dynamic> _o = {};
  bool _loading = true;
  bool _saving = false;
  double _rtp = 90;
  bool _real = false;
  bool _demo = true;
  bool _susp = false;
  final _rtpC = TextEditingController();
  final _minC = TextEditingController();
  final _maxC = TextEditingController();
  final _winC = TextEditingController();
  final _oddsC = TextEditingController();
  final _quickC = TextEditingController();
  final _reasonC = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_rtpC, _minC, _maxC, _winC, _oddsC, _quickC, _reasonC]) {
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
      _o = await Wallet.adminHiloOverview();
      final c = Map<String, dynamic>.from((_o['cfg'] as Map?) ?? const {});
      _rtp = _d(c['rtp']);
      _rtpC.text = _rtp == _rtp.roundToDouble() ? '${_rtp.round()}' : '$_rtp';
      _minC.text = '${_i(c['minStake'])}';
      _maxC.text = '${_i(c['maxStake'])}';
      _winC.text = '${_i(c['maxWin'])}';
      _oddsC.text = '${_d(c['minOdds'])}';
      _quickC.text = [for (final q in (c['quick'] as List? ?? const [])) _i(q)].join(', ');
      _real = c['realEnabled'] == true;
      _demo = c['demoEnabled'] != false;
      _susp = c['suspended'] == true;
    } catch (e) {
      _toast('$e');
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
      final r = await Wallet.adminHiloConfig(<String, dynamic>{
        if (rtp != null) 'rtp': rtp,
        'minStake': int.tryParse(_minC.text) ?? 100,
        'maxStake': int.tryParse(_maxC.text) ?? 50000,
        'maxWin': int.tryParse(_winC.text) ?? 500000,
        'minOdds': double.tryParse(_oddsC.text.replaceAll(',', '.')) ?? 1.05,
        'quick': quick,
        'realEnabled': _real,
        'demoEnabled': _demo,
        'suspended': _susp,
        'reason': reason,
      });
      _toast(_i(r['changed']) == 0
          ? tr('Aucun changement.', 'No change.')
          : tr('${_i(r['changed'])} paramètre(s) enregistré(s). Appliqué aux nouvelles parties.',
              '${_i(r['changed'])} setting(s) saved. Applies to new games.'));
      _reasonC.clear();
      await _load();
    } catch (e) {
      _toast('$e');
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

  Widget _stats(String label, Map<String, dynamic> s) {
    String pct(dynamic v) => v == null ? '—' : '$v %';
    return _card(label, [
      _kv(tr('Joueurs', 'Players'), '${_i(s['players'])}'),
      _kv(tr('Parties', 'Games'), '${_i(s['games'])}  (${_i(s['won'])} ${tr('gagnantes', 'won')} · ${_i(s['lost'])} ${tr('perdantes', 'lost')})'),
      _kv(tr('Total des mises', 'Total staked'), Wallet.format(_i(s['staked']))),
      _kv(tr('Total des gains', 'Total paid'), Wallet.format(_i(s['paid']))),
      _kv(tr('Résultat financier observé', 'Observed result'), Wallet.format(_i(s['result']))),
      _kv(tr('Marge théorique', 'Theoretical margin'), Wallet.format(_i(s['margin']))),
      _kv(tr('RTP théorique', 'Theoretical RTP'), pct(s['rtpTheo'])),
      _kv(tr('RTP observé', 'Observed RTP'), pct(s['rtpObs'])),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final alerts = [for (final a in (_o['alerts'] as List? ?? const [])) '$a'];
    final daily = [for (final d in (_o['daily'] as List? ?? const [])) Map<String, dynamic>.from(d as Map)];
    final audit = [for (final a in (_o['audit'] as List? ?? const [])) Map<String, dynamic>.from(a as Map)];
    return Scaffold(
      backgroundColor: const Color(0xFFF3F6FD),
      appBar: AppBar(
        title: const Text('PRESTIGE HIGH & LOW'),
        backgroundColor: Colors.white,
        foregroundColor: _ink,
        elevation: 0,
        actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh))],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(14), children: [
              for (final a in alerts)
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: const Color(0xFFFFF1D6), borderRadius: BorderRadius.circular(12)),
                  child: Row(children: [
                    const Icon(Icons.warning_amber_rounded, color: Color(0xFFB36B00)),
                    const SizedBox(width: 8),
                    Expanded(child: Text(a, style: const TextStyle(color: Color(0xFF6B4200), fontWeight: FontWeight.w700))),
                  ]),
                ),
              _card(tr('Configuration financière', 'Financial settings'), [
                Text(tr('RTP cible (60 % à 97 %)', 'Target RTP (60% to 97%)'), style: const TextStyle(color: _muted, fontSize: 12)),
                if (_o['rtpRange'] is Map)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                        tr('Retour joueur réel avec ces réglages (une prédiction, égalité gagnante) : ${_d((_o['rtpRange'] as Map)['low'])} % à ${_d((_o['rtpRange'] as Map)['high'])} %. Il baisse quand le joueur enchaîne les gains. Les choix dont la cote serait sous la cote minimale ne sont pas proposés.',
                            'Actual player return with these settings (single prediction, ties win): ${_d((_o['rtpRange'] as Map)['low'])}% to ${_d((_o['rtpRange'] as Map)['high'])}%. It drops as the player chains wins. Choices whose odds would fall below the minimum are not offered.'),
                        style: const TextStyle(color: _ink, fontSize: 12, fontWeight: FontWeight.w800)),
                  ),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final r in _rtps)
                    ChoiceChip(
                      label: Text('${r.round()} %'),
                      selected: _rtp == r,
                      onSelected: (_) => setState(() {
                        _rtp = r;
                        _rtpC.text = '${r.round()}';
                      }),
                    ),
                ]),
                const SizedBox(height: 8),
                _field(_rtpC, tr('RTP personnalisé (%)', 'Custom RTP (%)'), decimal: true, onChanged: (v) {
                  final d = double.tryParse(v.replaceAll(',', '.'));
                  if (d != null) setState(() => _rtp = d);
                }),
                Row(children: [
                  Expanded(child: _field(_minC, tr('Mise minimale', 'Min stake'))),
                  const SizedBox(width: 10),
                  Expanded(child: _field(_maxC, tr('Mise maximale', 'Max stake'))),
                ]),
                _field(_winC, tr('Gain maximal par partie', 'Max win per game')),
                _field(_oddsC, tr('Cote minimale par prédiction (ex. 1,05)', 'Minimum odds per prediction (e.g. 1.05)'), decimal: true),
                _field(_quickC, tr('Montants rapides (séparés par des virgules)', 'Quick amounts (comma separated)')),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('Mode argent réel', 'Real-money mode')),
                  subtitle: Text(tr('Désactivé par défaut : à n\'activer qu\'après validation réglementaire.',
                      'Off by default: only enable after regulatory approval.')),
                  value: _real,
                  onChanged: (v) => setState(() => _real = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('Mode démonstration', 'Demo mode')),
                  value: _demo,
                  onChanged: (v) => setState(() => _demo = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('Suspendre le jeu', 'Suspend the game')),
                  subtitle: Text(tr('Aucune nouvelle partie ; les parties en cours peuvent se terminer.',
                      'No new game; games in progress can finish.')),
                  value: _susp,
                  onChanged: (v) => setState(() => _susp = v),
                ),
                _field(_reasonC, tr('Motif de la modification (obligatoire)', 'Reason for the change (required)')),
                const SizedBox(height: 4),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _saving ? null : _save,
                    child: Text(_saving ? '…' : tr('Enregistrer', 'Save')),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                    tr('Un changement de RTP ne s\'applique qu\'aux nouvelles parties. Si le RTP est bas (< 90 %), les choix sous la cote minimale ne sont pas proposés : le RTP réel des paris très probables peut dépasser la cible, le RTP théorique ci-dessous en tient compte.',
                        'An RTP change only applies to new games. With a low RTP (< 90%), each prediction pays at least the minimum odds, so very likely predictions can exceed the target; the theoretical RTP below accounts for it.'),
                    style: const TextStyle(color: _muted, fontSize: 11)),
              ]),
              _stats(tr('Statistiques · argent réel', 'Statistics · real money'), Map<String, dynamic>.from((_o['real'] as Map?) ?? const {})),
              _stats(tr('Statistiques · démo', 'Statistics · demo'), Map<String, dynamic>.from((_o['demo'] as Map?) ?? const {})),
              _card(tr('Variations journalières (argent réel)', 'Daily variations (real money)'), [
                if (daily.isEmpty) Text(tr('Aucune donnée.', 'No data.'), style: const TextStyle(color: _muted)),
                for (final d in daily)
                  _kv('${d['day']}',
                      '${Wallet.format(_i((d['real'] as Map)['staked']))} → ${Wallet.format(_i((d['real'] as Map)['paid']))}  ·  ${(d['real'] as Map)['rtpObs'] ?? '—'} %'),
              ]),
              _card(tr('Journal d\'audit', 'Audit log'), [
                if (audit.isEmpty) Text(tr('Aucune modification.', 'No change yet.'), style: const TextStyle(color: _muted)),
                for (final a in audit)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${a['key']} : ${a['old']} → ${a['new']}', style: const TextStyle(color: _ink, fontWeight: FontWeight.w800, fontSize: 13)),
                      Text('${a['at'] ?? ''} · ${a['by']} · ${a['reason']}', style: const TextStyle(color: _muted, fontSize: 11)),
                    ]),
                  ),
              ]),
            ]),
    );
  }

  Widget _field(TextEditingController c, String label, {bool decimal = false, ValueChanged<String>? onChanged}) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextField(
          controller: c,
          onChanged: onChanged,
          keyboardType: decimal ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
          decoration: InputDecoration(labelText: label, border: const OutlineInputBorder(), isDense: true),
        ),
      );
}
