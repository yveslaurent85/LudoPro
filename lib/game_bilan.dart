import 'package:flutter/material.dart' hide Text;

import 'accounts.dart';
import 'lang.dart';

/// Bilan d'une partie : mise principale + paris entre joueurs (victoire finale, couloir final,
/// Tape Répond) avec le gain ou la perte de chacun. Utilisé à la fin d'un match, dans l'historique
/// (revue de la partie) et dans l'administration.
Future<void> showGameBilan(BuildContext context, String gameId) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xFF0A1B66),
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (c) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.95,
      builder: (c, sc) => _BilanBody(gameId: gameId, controller: sc),
    ),
  );
}

/// Petit bouton « Bilan » à poser n'importe où.
class BilanButton extends StatelessWidget {
  const BilanButton({super.key, required this.gameId, this.compact = false});
  final String gameId;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      onPressed: () => showGameBilan(context, gameId),
      style: TextButton.styleFrom(
        foregroundColor: const Color(0xFFFFE082),
        backgroundColor: compact ? Colors.black45 : null,
        padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 8, vertical: compact ? 6 : 4),
      ),
      icon: const Icon(Icons.receipt_long, size: 18),
      label: Text(tr('Bilan de la partie', 'Game summary'), style: const TextStyle(fontWeight: FontWeight.w800)),
    );
  }
}

class _BilanBody extends StatefulWidget {
  const _BilanBody({required this.gameId, required this.controller});
  final String gameId;
  final ScrollController controller;

  @override
  State<_BilanBody> createState() => _BilanBodyState();
}

class _BilanBodyState extends State<_BilanBody> {
  Map<String, dynamic>? _d;
  String? _err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Wallet.gameBilan(widget.gameId);
      if (mounted) setState(() => _d = r);
    } catch (e) {
      if (mounted) setState(() => _err = Wallet.errorText(e));
    }
  }

  static int _i(dynamic v) => v is num ? v.toInt() : 0;
  static String _net(int n) => '${n > 0 ? '+' : ''}${Wallet.format(n)}';
  static Color _col(int n) => n > 0 ? const Color(0xFF55E05A) : (n < 0 ? const Color(0xFFFF8A80) : Colors.white70);

  String _result(String r) {
    switch (r) {
      case 'won':
        return tr('Gagné', 'Won');
      case 'lost':
        return tr('Perdu', 'Lost');
      case 'refund':
        return tr('Remboursé', 'Refunded');
      case 'playing':
        return tr('En cours', 'In progress');
      default:
        return tr('En attente', 'Pending');
    }
  }

  Widget _title(String t) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 6),
        child: Text(t, style: const TextStyle(color: Color(0xFFFFE082), fontWeight: FontWeight.w900, fontSize: 15)),
      );

  Widget _card(List<Widget> kids) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.10),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: kids),
      );

  Widget _line(String left, String right, {Color? color, bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Expanded(
              child: Text(left,
                  style: TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: bold ? FontWeight.w800 : FontWeight.w500))),
          Text(right, style: TextStyle(color: color ?? Colors.white70, fontSize: 13.5, fontWeight: FontWeight.w800)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final d = _d;
    return SafeArea(
      child: ListView(
        controller: widget.controller,
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
        children: [
          Text(tr('Bilan de la partie', 'Game summary'),
              style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900)),
          if (_err != null)
            Padding(
              padding: const EdgeInsets.only(top: 20),
              child: Text(_err!, style: const TextStyle(color: Color(0xFFFF8A80))),
            )
          else if (d == null)
            const Padding(padding: EdgeInsets.only(top: 30), child: Center(child: CircularProgressIndicator()))
          else ...[
            if (d['over'] != true)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(tr('La partie n\'est pas terminée : le bilan sera complet à la fin.', 'The game is not over: the summary will be complete at the end.'),
                    style: const TextStyle(color: Colors.white60, fontSize: 12)),
              ),
            _title(tr('Mise de la partie', 'Game stake')),
            _card([
              _line(tr('Mise par joueur', 'Stake per player'), _i(d['stake']) > 0 ? Wallet.format(_i(d['stake'])) : tr('gratuite', 'free')),
              if (_i(d['pot']) > 0) _line(tr('Cagnotte', 'Pot'), Wallet.format(_i(d['pot']))),
              if (_i(d['commission']) > 0) _line(tr('Commission', 'Commission'), Wallet.format(_i(d['commission']))),
              const Divider(color: Colors.white24),
              for (final p in (d['main'] as List? ?? const []))
                _line(
                  '${(p as Map)['name']}${p['bot'] == true ? ' 🤖' : ''}',
                  p['net'] == null ? _result('${p['result']}') : '${_result('${p['result']}')}  ${_net(_i(p['net']))}',
                  color: p['net'] == null ? Colors.white70 : _col(_i(p['net'])),
                ),
            ]),
            if ((d['bets'] as List? ?? const []).isNotEmpty) ...[
              _title(tr('Paris entre joueurs', 'Side bets')),
              for (final b in (d['bets'] as List))
                _card([
                  Text('${(b as Map)['label']} · ${Wallet.format(_i(b['amount']))}',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 14)),
                  Text('${b['a']}${'${b['b']}'.isNotEmpty ? '  ⚔  ${b['b']}' : ''}',
                      style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
                  const SizedBox(height: 4),
                  if ((b['nets'] as List? ?? const []).isEmpty)
                    Text(
                      b['status'] == 'settled'
                          ? tr('Remboursé (personne ne gagne)', 'Refunded (no winner)')
                          : b['status'] == 'expired'
                              ? tr('Expiré : mise rendue', 'Expired: stake returned')
                              : b['status'] == 'open'
                                  ? tr('Non accepté', 'Not accepted')
                                  : b['status'] == 'accepted'
                                      ? tr('En cours', 'In progress')
                                      : '${b['status']}',
                      style: const TextStyle(color: Colors.white60, fontSize: 12.5),
                    )
                  else
                    for (final n in (b['nets'] as List))
                      _line('${(n as Map)['name']}${n['wins'] != null ? ' · ${n['wins']} ${tr('manche(s)', 'round(s)')}' : ''}', _net(_i(n['net'])),
                          color: _col(_i(n['net']))),
                ]),
            ],
            _title(tr('Résultat total', 'Overall result')),
            _card([
              for (final t in (d['totals'] as List? ?? const []))
                _line('${(t as Map)['name']}${t['uid'] == d['me'] ? ' (${tr('moi', 'me')})' : ''}', _net(_i(t['net'])),
                    color: _col(_i(t['net'])), bold: t['uid'] == d['me']),
            ]),
          ],
        ],
      ),
    );
  }
}
