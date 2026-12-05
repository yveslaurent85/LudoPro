import 'dart:math' as math;

import 'package:flutter/material.dart' hide Text;

import 'accounts.dart';
import 'lang.dart';

/// Une place autour de la table (présentiel).
class TableSeat {
  final int key; // identifiant de la place (couleur ou numéro)
  final String label; // « ROUGE », « 3 »…
  final Color color;
  final PlayerAccount? account;
  final bool host; // organisateur : déjà connecté, ne peut pas être changé
  const TableSeat({
    required this.key,
    required this.label,
    required this.color,
    this.account,
    this.host = false,
  });
}

/// Table de présentiel façon « Ludo Gold » : le plateau (ou l'emblème du jeu) au centre,
/// une place par joueur autour, avec « Se connecter » / « Créer un compte ».
/// Les places du haut sont retournées (lisibles par le joueur assis en face).
/// L'organisateur est déjà connecté ; les autres places lui sont proposées à rejoindre.
class PresentielTable extends StatelessWidget {
  final List<TableSeat> seats; // dans le sens des aiguilles d'une montre depuis en haut à gauche
  final Widget center;
  final void Function(TableSeat seat) onSignIn;
  final void Function(TableSeat seat) onSignUp;
  final void Function(TableSeat seat) onLeave;
  const PresentielTable({
    super.key,
    required this.seats,
    required this.center,
    required this.onSignIn,
    required this.onSignUp,
    required this.onLeave,
  });

  @override
  Widget build(BuildContext context) {
    final n = seats.length;
    final topCount = n ~/ 2; // 2→1, 3→1, 4→2, 5→2, 6→3…
    final top = seats.sublist(0, topCount);
    final bottom = seats.sublist(topCount).reversed.toList();
    final free = seats.where((s) => s.account == null).length;
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        color: Colors.black.withOpacity(0.18),
        border: Border.all(color: Colors.white24),
      ),
      child: Column(children: [
        if (top.isNotEmpty) _row(top, flip: true),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(children: [
            center,
            if (free > 0)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  tr('$free place${free > 1 ? 's' : ''} à rejoindre : chaque joueur se connecte ou crée son compte à sa place.',
                      '$free seat${free > 1 ? 's' : ''} to join: each player signs in or creates an account at their seat.'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Color(0xFFFFE082), fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
          ]),
        ),
        _row(bottom, flip: false),
      ]),
    );
  }

  Widget _row(List<TableSeat> list, {required bool flip}) {
    final cells = [
      for (final s in list)
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: flip
                ? Transform.rotate(angle: math.pi, child: _panel(s))
                : _panel(s),
          ),
        ),
    ];
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: cells);
  }

  Widget _avatar(TableSeat s) {
    final a = s.account;
    return Container(
      width: 46,
      height: 46,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: s.color,
        border: Border.all(color: Colors.white, width: 2.5),
        boxShadow: [BoxShadow(color: s.color.withOpacity(0.6), blurRadius: 10)],
      ),
      child: a == null
          ? const Icon(Icons.person_add_alt_1, color: Colors.white, size: 22)
          : Text(
              a.name.isEmpty ? '?' : a.name.substring(0, 1).toUpperCase(),
              style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900),
            ),
    );
  }

  Widget _btn(String text, {required bool filled, required VoidCallback onTap}) {
    return SizedBox(
      width: double.infinity,
      height: 34,
      child: filled
          ? DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(17),
                gradient: const LinearGradient(colors: [Color(0xFFFFA726), Color(0xFFFF6F00)]),
              ),
              child: TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: Colors.white,
                  padding: EdgeInsets.zero,
                  shape: const StadiumBorder(),
                ),
                onPressed: onTap,
                child: FittedBox(
                  child: Text(text, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900)),
                ),
              ),
            )
          : TextButton(
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFF8A4A00),
                backgroundColor: const Color(0xFFFFF0D2),
                padding: EdgeInsets.zero,
                shape: const StadiumBorder(),
              ),
              onPressed: onTap,
              child: FittedBox(
                child: Text(text, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900)),
              ),
            ),
    );
  }

  Widget _panel(TableSeat s) {
    final a = s.account;
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: Colors.white.withOpacity(0.10),
        border: Border.all(color: s.color.withOpacity(0.9), width: 1.5),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        _avatar(s),
        const SizedBox(height: 6),
        Text(
          '${tr('PLACE', 'SEAT')} ${s.label}',
          style: const TextStyle(color: Colors.white70, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1),
        ),
        const SizedBox(height: 6),
        if (a != null) ...[
          Text(
            a.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w900),
          ),
          Text('💰 ${Wallet.format(a.balance)}',
              style: const TextStyle(color: Color(0xFFFFE082), fontSize: 11, fontWeight: FontWeight.w700)),
          if (s.host)
            Container(
              margin: const EdgeInsets.only(top: 4),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
              decoration: BoxDecoration(color: const Color(0xFFFFC21A), borderRadius: BorderRadius.circular(8)),
              child: Text(tr('ORGANISATEUR', 'HOST'),
                  style: const TextStyle(color: Colors.black, fontSize: 9, fontWeight: FontWeight.w900)),
            )
          else
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: Colors.white70,
                padding: EdgeInsets.zero,
                minimumSize: const Size(0, 26),
              ),
              onPressed: () => onLeave(s),
              child: Text(tr('Changer de joueur', 'Switch player'), style: const TextStyle(fontSize: 11)),
            ),
        ] else ...[
          Text(tr('Place libre', 'Free seat'),
              style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          _btn(tr('Se connecter', 'Sign in'), filled: true, onTap: () => onSignIn(s)),
          const SizedBox(height: 5),
          _btn(tr('Créer un compte', 'Create account'), filled: false, onTap: () => onSignUp(s)),
        ],
      ]),
    );
  }
}

/// Mini plateau de Ludo : 4 quadrants, ceux sans joueur sont atténués.
class LudoMiniBoard extends StatelessWidget {
  final List<Color> quadrants; // haut-gauche, haut-droite, bas-droite, bas-gauche
  final List<bool> used;
  final double size;
  const LudoMiniBoard({super.key, required this.quadrants, required this.used, this.size = 150});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _MiniBoardPainter(quadrants, used)),
    );
  }
}

class _MiniBoardPainter extends CustomPainter {
  final List<Color> q;
  final List<bool> used;
  _MiniBoardPainter(this.q, this.used);

  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width;
    final h = s.height;
    final r = RRect.fromRectAndRadius(Offset.zero & s, const Radius.circular(10));
    canvas.save();
    canvas.clipRRect(r);
    canvas.drawRect(Offset.zero & s, Paint()..color = Colors.white);
    final cells = [
      Rect.fromLTWH(0, 0, w * 0.4, h * 0.4),
      Rect.fromLTWH(w * 0.6, 0, w * 0.4, h * 0.4),
      Rect.fromLTWH(w * 0.6, h * 0.6, w * 0.4, h * 0.4),
      Rect.fromLTWH(0, h * 0.6, w * 0.4, h * 0.4),
    ];
    for (int i = 0; i < 4; i++) {
      final base = i < q.length ? q[i] : Colors.grey;
      final on = i < used.length ? used[i] : true;
      canvas.drawRect(cells[i], Paint()..color = on ? base : base.withOpacity(0.28));
      // la « cour » blanche et les 4 pions
      final yard = cells[i].deflate(w * 0.06);
      canvas.drawRRect(
          RRect.fromRectAndRadius(yard, const Radius.circular(6)), Paint()..color = Colors.white.withOpacity(0.92));
      for (int k = 0; k < 4; k++) {
        final c = Offset(
          yard.left + yard.width * (k % 2 == 0 ? 0.27 : 0.73),
          yard.top + yard.height * (k < 2 ? 0.27 : 0.73),
        );
        canvas.drawCircle(c, w * 0.03, Paint()..color = on ? base : base.withOpacity(0.3));
      }
    }
    // couloirs colorés
    final lane = w * 0.2;
    canvas.drawRect(Rect.fromLTWH(w * 0.4 + lane * 0.5 - lane * 0.25, h * 0.02, lane * 0.5, h * 0.36),
        Paint()..color = (q.length > 1 ? q[1] : Colors.red).withOpacity(0.85));
    canvas.drawRect(Rect.fromLTWH(w * 0.62, h * 0.4 + lane * 0.25, w * 0.36, lane * 0.5),
        Paint()..color = (q.length > 2 ? q[2] : Colors.green).withOpacity(0.85));
    canvas.drawRect(Rect.fromLTWH(w * 0.4 + lane * 0.25, h * 0.62, lane * 0.5, h * 0.36),
        Paint()..color = (q.length > 3 ? q[3] : Colors.yellow).withOpacity(0.85));
    canvas.drawRect(Rect.fromLTWH(w * 0.02, h * 0.4 + lane * 0.25, w * 0.36, lane * 0.5),
        Paint()..color = (q.isNotEmpty ? q[0] : Colors.blue).withOpacity(0.85));
    // centre
    final c = Offset(w / 2, h / 2);
    final tri = w * 0.1;
    final cols = [q.isNotEmpty ? q[0] : Colors.blue, q.length > 1 ? q[1] : Colors.red, q.length > 2 ? q[2] : Colors.green, q.length > 3 ? q[3] : Colors.yellow];
    final pts = [Offset(c.dx - tri, c.dy - tri), Offset(c.dx + tri, c.dy - tri), Offset(c.dx + tri, c.dy + tri), Offset(c.dx - tri, c.dy + tri)];
    for (int i = 0; i < 4; i++) {
      final p = Path()
        ..moveTo(c.dx, c.dy)
        ..lineTo(pts[i].dx, pts[i].dy)
        ..lineTo(pts[(i + 1) % 4].dx, pts[(i + 1) % 4].dy)
        ..close();
      canvas.drawPath(p, Paint()..color = cols[i]);
    }
    canvas.restore();
    canvas.drawRRect(r, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = Colors.black26);
  }

  @override
  bool shouldRepaint(covariant _MiniBoardPainter old) => true;
}
