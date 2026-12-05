import 'package:flutter/material.dart' hide Text;

import 'accounts.dart';
import 'lang.dart';

/// Une place autour du téléphone (présentiel). `top` : place en haut, alerte retournée.
class AlertSeat {
  final String name;
  final Color color;
  final bool top;
  const AlertSeat(this.name, this.color, {this.top = false});
}

/// Présentiel : un joueur propose un pari, chaque autre joueur reçoit DEVANT LUI une alerte
/// (avec les détails) à accepter ou à refuser. Le premier qui accepte devient l'adversaire.
/// Renvoie l'indice (dans [seats]) de celui qui accepte, ou null (tous refusent / annulé).
Future<int?> askLocalBet(
  BuildContext context, {
  required List<AlertSeat> seats,
  required int proposer,
  required List<int> audience,
  required String title,
  required List<String> lines,
  required int amount,
}) {
  return showGeneralDialog<int?>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black.withOpacity(0.78),
    pageBuilder: (ctx, _, __) => _AlertBoard(
      seats: seats,
      proposer: proposer,
      audience: audience,
      title: title,
      lines: lines,
      amount: amount,
    ),
  );
}

class _AlertBoard extends StatefulWidget {
  final List<AlertSeat> seats;
  final int proposer;
  final List<int> audience;
  final String title;
  final List<String> lines;
  final int amount;
  const _AlertBoard({
    required this.seats,
    required this.proposer,
    required this.audience,
    required this.title,
    required this.lines,
    required this.amount,
  });

  @override
  State<_AlertBoard> createState() => _AlertBoardState();
}

class _AlertBoardState extends State<_AlertBoard> {
  final Set<int> _refused = {};

  void _refuse(int s) {
    setState(() => _refused.add(s));
    if (_refused.length >= widget.audience.length) {
      Future.delayed(const Duration(milliseconds: 700), () {
        if (mounted) Navigator.of(context).pop(null);
      });
    }
  }

  Widget _card(int s) {
    final seat = widget.seats[s];
    final refused = _refused.contains(s);
    final p = widget.seats[widget.proposer];
    final card = Container(
      width: 170,
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
      decoration: BoxDecoration(
        color: const Color(0xFF14213D),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: seat.color, width: 2.5),
        boxShadow: [BoxShadow(color: seat.color.withOpacity(0.5), blurRadius: 14)],
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(seat.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: seat.color, fontSize: 13, fontWeight: FontWeight.w900)),
        const SizedBox(height: 2),
        Text('🔔 ${widget.title}',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFFFFC21A), fontSize: 13, fontWeight: FontWeight.w900)),
        const SizedBox(height: 4),
        Text('${p.name} ${tr('te propose', 'offers you')}',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70, fontSize: 11)),
        Text(Wallet.format(widget.amount),
            style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900)),
        for (final l in widget.lines)
          Text(l, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white60, fontSize: 10.5)),
        const SizedBox(height: 8),
        if (refused)
          Text(tr('Refusé', 'Declined'),
              style: const TextStyle(color: Color(0xFFFF8A80), fontWeight: FontWeight.w900))
        else
          Row(children: [
            Expanded(
              child: SizedBox(
                height: 36,
                child: TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white,
                    backgroundColor: const Color(0xFF2E7D32),
                    padding: EdgeInsets.zero,
                    shape: const StadiumBorder(),
                  ),
                  onPressed: () => Navigator.of(context).pop(s),
                  child: FittedBox(
                    child: Text(tr('Accepter', 'Accept'), style: const TextStyle(fontWeight: FontWeight.w900)),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: SizedBox(
                height: 36,
                child: TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white,
                    backgroundColor: const Color(0xFFC62828),
                    padding: EdgeInsets.zero,
                    shape: const StadiumBorder(),
                  ),
                  onPressed: () => _refuse(s),
                  child: FittedBox(
                    child: Text(tr('Refuser', 'Decline'), style: const TextStyle(fontWeight: FontWeight.w900)),
                  ),
                ),
              ),
            ),
          ]),
      ]),
    );
    return Opacity(opacity: refused ? 0.45 : 1, child: card);
  }

  @override
  Widget build(BuildContext context) {
    final top = [for (final s in widget.audience) if (widget.seats[s].top) s];
    final bottom = [for (final s in widget.audience) if (!widget.seats[s].top) s];
    final p = widget.seats[widget.proposer];
    return Material(
      color: Colors.transparent,
      child: SafeArea(
        child: Stack(children: [
          if (top.isNotEmpty)
            Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: RotatedBox(
                  quarterTurns: 2,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    for (final s in top.reversed)
                      Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: _card(s)),
                  ]),
                ),
              ),
            ),
          if (bottom.isNotEmpty)
            Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  for (final s in bottom)
                    Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: _card(s)),
                ]),
              ),
            ),
          Center(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 24),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.55),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: p.color, width: 2),
              ),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(widget.title,
                    style: const TextStyle(color: Color(0xFFFFC21A), fontSize: 16, fontWeight: FontWeight.w900)),
                const SizedBox(height: 4),
                Text('${p.name} · ${Wallet.format(widget.amount)}',
                    style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text(tr('En attente d\'un adversaire…', 'Waiting for a challenger…'),
                    style: const TextStyle(color: Colors.white70, fontSize: 12)),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(null),
                  child: Text(tr('Annuler le pari', 'Cancel bet'),
                      style: const TextStyle(color: Color(0xFFFF8A80), fontWeight: FontWeight.w800)),
                ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}
