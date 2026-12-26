import 'package:flutter/material.dart' hide Text;

import 'accounts.dart';
import 'lang.dart';

/// Administrateur : VIDEO POKER PRESTIGE — RTP, limites, jetons, suspension, statistiques, journal.
/// Aucun réglage ne permet de choisir une carte : le paquet est mélangé de façon vérifiable (engagement SHA-256).
/// Le RTP règle les multiples des mains au-dessus de « Valet ou mieux » (qui reste payé 1 pour 1) pour les prochaines donnes.
class AdminVideoPokerScreen extends StatefulWidget {
  const AdminVideoPokerScreen({super.key});

  @override
  State<AdminVideoPokerScreen> createState() => _AdminVideoPokerScreenState();
}

class _AdminVideoPokerScreenState extends State<AdminVideoPokerScreen> {
  Map<String, dynamic> _o = {};
  bool _loading = true;
  bool _saving = false;
  bool _susp = false;
  final _rtpC = TextEditingController();
  final _minC = TextEditingController();
  final _maxC = TextEditingController();
  final _chipsC = TextEditingController();
  final _reasonC = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_rtpC, _minC, _maxC, _chipsC, _reasonC]) {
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
      _o = await Wallet.adminVpOverview();
      final c = Map<String, dynamic>.from((_o['cfg'] as Map?) ?? const {});
      final rtp = c['rtp'] is num ? (c['rtp'] as num).toDouble() : 92.0;
      _rtpC.text = rtp == rtp.roundToDouble() ? '${rtp.round()}' : '$rtp';
      _minC.text = '${_i(c['minBet'])}';
      _maxC.text = '${_i(c['maxBet'])}';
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
      final r = await Wallet.adminVpConfig(<String, dynamic>{
        'rtp': double.tryParse(_rtpC.text.trim().replaceAll(',', '.')),
        'minBet': int.tryParse(_minC.text.trim()),
        'maxBet': int.tryParse(_maxC.text.trim()),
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
        child: TextField(controller: c, decoration: InputDecoration(labelText: label, border: const OutlineInputBorder())),
      );

  String _fc(int n) => '$n FCFA';

  Widget _stat(String t, Map<String, dynamic> m) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Text('$t : ${_i(m['hands'])} donnes · misé ${_fc(_i(m['staked']))} · payé ${_fc(_i(m['paid']))} · marge ${_fc(_i(m['ggr']))}${m['rtpObs'] != null ? ' · retour ${m['rtpObs']} %' : ''}'),
      );

  @override
  Widget build(BuildContext context) {
    final total = Map<String, dynamic>.from((_o['total'] as Map?) ?? const {});
    final daily = (_o['daily'] as List?) ?? const [];
    final alerts = (_o['alerts'] as List?) ?? const [];
    final audit = (_o['audit'] as List?) ?? const [];
    final pay = Map<String, dynamic>.from((_o['pay'] as Map?) ?? const {});
    const names = {'royal': 'Quinte flush royale', 'sf': 'Quinte flush', '4k': 'Carré', 'fh': 'Full', 'flush': 'Couleur', 'straight': 'Suite', '3k': 'Brelan', '2p': 'Double paire', 'jb': 'Valets ou mieux'};
    return Scaffold(
      appBar: AppBar(title: Text('Video Poker Prestige')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              for (final a in alerts) Container(margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(10), color: const Color(0xFFFFE9B0), child: Text('$a')),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr('Jeu suspendu', 'Game suspended')),
                subtitle: Text(tr('Plus aucune nouvelle donne (les donnes en cours peuvent être terminées).', 'No new hands (running hands can be finished).')),
                value: _susp,
                onChanged: (v) => setState(() => _susp = v),
              ),
              Text(
                  tr('RTP visé de 75 % à ${_o['rtpMax'] ?? 98.2} % (jeu optimal du joueur). ${_o['rtpMax'] ?? 98.2} % = tableau standard (250 / 50 / 25 / 9 / 6 / 4 / 3 / 2 / 1). En dessous, les mains au-dessus de « Valet ou mieux » paient moins ; « Valet ou mieux » reste 1 pour 1. Le tirage des cartes n\'est jamais modifié. S\'applique aux nouvelles donnes.',
                      'Target RTP 75 % to ${_o['rtpMax'] ?? 98.2} % (optimal play). Lower values reduce hands above Jacks or Better; Jacks or Better stays 1:1. Cards are never altered. Applies to new hands.'),
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              _f(tr('RTP en % (75 à 98,2)', 'RTP % (75 to 98.2)'), _rtpC),
              _f(tr('Mise minimale (FCFA)', 'Min bet'), _minC),
              _f(tr('Mise maximale (FCFA)', 'Max bet'), _maxC),
              _f(tr('Mises rapides (virgules, 8 max)', 'Quick bets'), _chipsC),
              _f(tr('Motif de la modification (obligatoire)', 'Reason (required)'), _reasonC),
              SizedBox(height: 48, child: ElevatedButton(onPressed: _saving ? null : _save, child: Text(_saving ? '…' : tr('Enregistrer', 'Save')))),
              const SizedBox(height: 16),
              Text(tr('Multiples payés actuellement', 'Current multiples'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
              for (final k in names.keys) Text('${names[k]} : ×${pay[k]}'),
              const SizedBox(height: 16),
              Text(tr('Statistiques', 'Statistics'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
              _stat(tr('Total', 'Total'), total),
              for (final d in daily) _stat('${(d as Map)['day']}', Map<String, dynamic>.from(d)),
              const SizedBox(height: 16),
              Text(tr('Journal des modifications', 'Change log'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
              for (final a in audit) Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Text('${(a as Map)['key']} : ${a['old']} → ${a['new']} · ${a['reason']}')),
            ]),
    );
  }
}
