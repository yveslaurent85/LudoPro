import 'dart:math';

import 'package:flutter/material.dart' hide Text;

import 'lang.dart';

/// Fond Katika : bleu avec vague claire, pièces à couronne, pions, dé et damier.
/// [vivid] = pions colorés (salle de recherche) ; sinon pions bleutés, plus
/// discrets (plateau de jeu), pour que le texte blanc reste lisible.
class KatikaBackdrop extends StatelessWidget {
  final bool vivid;
  final Widget? child;
  const KatikaBackdrop({super.key, this.vivid = false, this.child});

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: CustomPaint(painter: _BackdropPainter(vivid), size: Size.infinite),
        ),
        if (child != null) child!,
      ],
    );
  }
}

class _BackdropPainter extends CustomPainter {
  final bool vivid;
  _BackdropPainter(this.vivid);

  void _coin(Canvas c, Offset p, double r, {double a = 1}) {
    final rect = Rect.fromCircle(center: p, radius: r);
    final lo = vivid ? const Color(0xFFB86E00) : const Color(0xFF1F418F);
    // ombre + tranche (épaisseur du jeton)
    c.drawOval(Rect.fromCenter(center: p.translate(0, r * 0.3), width: r * 2.1, height: r * 0.7),
        Paint()..color = Colors.black.withOpacity(0.18 * a));
    c.drawCircle(p.translate(0, r * 0.16), r, Paint()..color = lo.withOpacity(a));
    final body = Paint()
      ..shader = (vivid
              ? const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFFFFF7C2), Color(0xFFFFC21A), Color(0xFFD98300)])
              : const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFFB4CFFF), Color(0xFF4C80E6), Color(0xFF2A55B8)]))
          .createShader(rect);
    c.drawCircle(p, r, body);
    c.drawCircle(p, r, Paint()..style = PaintingStyle.stroke..strokeWidth = r * 0.08..color = lo.withOpacity(0.9 * a));
    c.drawCircle(
        p,
        r * 0.76,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * 0.1
          ..color = Colors.white.withOpacity(0.4));
    // reflet
    c.drawArc(Rect.fromCircle(center: p, radius: r * 0.88), pi * 1.05, pi * 0.5, false,
        Paint()..style = PaintingStyle.stroke..strokeWidth = r * 0.14..strokeCap = StrokeCap.round..color = Colors.white.withOpacity(0.7 * a));
    final tp = TextPainter(
      text: TextSpan(text: '♛', style: TextStyle(fontSize: r * 1.0, color: Colors.white.withOpacity(0.85))),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(c, p - Offset(tp.width / 2, tp.height / 2));
  }

  void _pawn(Canvas c, Offset base, double h, Color col, {double a = 1}) {
    final w = h * 0.62;
    final hi = Color.lerp(col, Colors.white, 0.55)!.withOpacity(a);
    final mid = col.withOpacity(a);
    final lo = Color.lerp(col, Colors.black, 0.45)!.withOpacity(a);
    // ombre au sol
    c.drawOval(Rect.fromCenter(center: base.translate(w * 0.08, 3), width: w * 1.5, height: h * 0.14),
        Paint()..color = Colors.black.withOpacity(0.22 * a));
    // socle
    final foot = Rect.fromCenter(center: base.translate(0, -h * 0.03), width: w * 1.05, height: h * 0.12);
    c.drawOval(foot, Paint()..shader = LinearGradient(colors: [hi, mid, lo]).createShader(foot));
    // corps conique (dégradé horizontal = volume)
    final body = Path()
      ..moveTo(base.dx - w * 0.5, base.dy - h * 0.04)
      ..quadraticBezierTo(base.dx - w * 0.38, base.dy - h * 0.2, base.dx - w * 0.17, base.dy - h * 0.46)
      ..lineTo(base.dx + w * 0.17, base.dy - h * 0.46)
      ..quadraticBezierTo(base.dx + w * 0.38, base.dy - h * 0.2, base.dx + w * 0.5, base.dy - h * 0.04)
      ..close();
    final bb = Rect.fromLTWH(base.dx - w / 2, base.dy - h * 0.5, w, h * 0.5);
    c.drawPath(
        body,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [lo, mid, hi, mid, lo],
            stops: const [0.0, 0.3, 0.45, 0.7, 1.0],
          ).createShader(bb));
    // collerette
    final ring = Rect.fromCenter(center: base.translate(0, -h * 0.47), width: w * 0.62, height: h * 0.1);
    c.drawOval(ring, Paint()..shader = LinearGradient(colors: [lo, hi, lo]).createShader(ring));
    // tête sphérique
    final hc = base.translate(0, -h * 0.66);
    final hr = h * 0.2;
    c.drawCircle(
        hc,
        hr,
        Paint()
          ..shader = RadialGradient(center: const Alignment(-0.4, -0.45), radius: 1.0, colors: [hi, mid, lo])
              .createShader(Rect.fromCircle(center: hc, radius: hr)));
    c.drawCircle(hc.translate(-hr * 0.38, -hr * 0.42), hr * 0.2, Paint()..color = Colors.white.withOpacity(0.85 * a));
  }

  void _dice(Canvas c, Offset p, double s, double rot) {
    c.save();
    c.translate(p.dx, p.dy);
    c.rotate(rot);
    final f = s * 0.8; // face avant
    final dx = s * 0.3, dy = s * 0.26; // profondeur
    final x0 = -f / 2 - dx / 2, y0 = -f / 2 + dy / 2;
    c.drawOval(Rect.fromCenter(center: Offset(dx * 0.4, f / 2 + dy * 0.6), width: f * 1.5, height: s * 0.22),
        Paint()..color = Colors.black.withOpacity(0.2));
    final front = RRect.fromRectAndRadius(Rect.fromLTWH(x0, y0, f, f), Radius.circular(s * 0.12));
    final top = Path()
      ..moveTo(x0 + s * 0.06, y0)
      ..lineTo(x0 + dx + s * 0.06, y0 - dy)
      ..lineTo(x0 + f + dx - s * 0.06, y0 - dy)
      ..lineTo(x0 + f - s * 0.06, y0)
      ..close();
    final side = Path()
      ..moveTo(x0 + f, y0 + s * 0.06)
      ..lineTo(x0 + f + dx, y0 - dy + s * 0.06)
      ..lineTo(x0 + f + dx, y0 + f - dy - s * 0.06)
      ..lineTo(x0 + f, y0 + f - s * 0.06)
      ..close();
    c.drawPath(side, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFC3D2F2), Color(0xFF8FA6D8)]).createShader(Rect.fromLTWH(x0 + f, y0 - dy, dx, f)));
    c.drawPath(top, Paint()..color = Colors.white);
    c.drawRRect(front, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.white, Color(0xFFD3DEF5)]).createShader(Rect.fromLTWH(x0, y0, f, f)));
    final edge = Paint()..style = PaintingStyle.stroke..strokeWidth = 1.2..color = const Color(0xFF8FA6D8);
    c.drawRRect(front, edge);
    c.drawPath(top, edge);
    c.drawPath(side, edge);
    final dot = Paint()..color = const Color(0xFF1B3C94);
    for (final o in const [Offset(-1, -1), Offset(1, -1), Offset(0, 0), Offset(-1, 1), Offset(1, 1)]) {
      final q = Offset(x0 + f / 2 + o.dx * f * 0.26, y0 + f / 2 + o.dy * f * 0.26);
      c.drawCircle(q, f * 0.075, dot);
      c.drawCircle(q.translate(-f * 0.02, -f * 0.025), f * 0.025, Paint()..color = Colors.white.withOpacity(0.5));
    }
    c.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final rect = Offset.zero & size;
    canvas.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: vivid
                ? const [Color(0xFF1F5BFF), Color(0xFF4F8CFF), Color(0xFF9CC3FF)]
                : const [Color(0xFF1B4FE0), Color(0xFF3B73F0), Color(0xFF7FAAFF)],
          ).createShader(rect));
    // grande vague claire
    final wave = Path()
      ..moveTo(w * 0.35, 0)
      ..cubicTo(w * 0.1, h * 0.18, w * 0.75, h * 0.28, w * 0.55, h * 0.5)
      ..cubicTo(w * 0.4, h * 0.68, w * 1.05, h * 0.62, w * 1.1, h * 0.8)
      ..lineTo(w * 1.1, 0)
      ..close();
    canvas.drawPath(wave, Paint()..color = Colors.white.withOpacity(0.13));
    final wave2 = Path()
      ..moveTo(0, h * 0.55)
      ..cubicTo(w * 0.25, h * 0.5, w * 0.2, h * 0.75, w * 0.5, h * 0.82)
      ..cubicTo(w * 0.8, h * 0.9, w * 0.9, h * 0.95, w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(wave2, Paint()..color = Colors.white.withOpacity(0.10));

    // damier en bas à droite
    canvas.save();
    canvas.translate(w * 0.62, h * 0.8);
    canvas.rotate(-0.42);
    final cell = w * 0.085;
    for (int i = 0; i < 9; i++) {
      for (int j = 0; j < 4; j++) {
        if ((i + j) % 2 == 0) {
          canvas.drawRect(Rect.fromLTWH(i * cell, j * cell, cell, cell),
              Paint()..color = Colors.white.withOpacity(0.2));
        }
      }
    }
    canvas.restore();

    final u = min(w, h);
    // pièces
    _coin(canvas, Offset(w * 0.12, h * 0.34), u * 0.075);
    _coin(canvas, Offset(w * 0.9, h * 0.1), u * 0.065);
    _coin(canvas, Offset(w * 0.06, h * 0.72), u * 0.06);
    _coin(canvas, Offset(w * 0.3, h * 0.9), u * 0.055);
    // pions
    final pc = vivid
        ? const [Color(0xFFE53935), Color(0xFF2EA84F), Color(0xFF1E6BFF), Color(0xFFFFC21A)]
        : const [Color(0xFF2F5FD0), Color(0xFF2A55B8), Color(0xFF3A6BE0), Color(0xFF2A55B8)];
    _pawn(canvas, Offset(w * 0.93, h * 0.3), u * 0.2, pc[0]);
    _pawn(canvas, Offset(w * 0.04, h * 0.55), u * 0.16, pc[1]);
    _pawn(canvas, Offset(w * 0.07, h * 0.93), u * 0.2, pc[2]);
    _pawn(canvas, Offset(w * 0.85, h * 0.96), u * 0.24, pc[3]);
    _pawn(canvas, Offset(w * 0.7, h * 0.99), u * 0.2, pc[0]);
    _dice(canvas, Offset(w * 0.2, h * 0.95), u * 0.17, -0.3);
  }

  @override
  bool shouldRepaint(covariant _BackdropPainter old) => old.vivid != vivid;
}

/// Coffre de cagnotte : belle caisse ornée, à demi ouverte, pleine de jetons d'or.
class PotChest extends StatelessWidget {
  final double size;
  const PotChest({super.key, this.size = 150});
  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size(size, size * 0.92), painter: _ChestPainter());
}

class _ChestPainter extends CustomPainter {
  static const _goldHi = Color(0xFFFFF3B0);
  static const _gold = Color(0xFFFFC21A);
  static const _goldLo = Color(0xFFB86E00);

  Paint _g(Rect r, List<Color> cs, {Alignment b = Alignment.topCenter, Alignment e = Alignment.bottomCenter}) =>
      Paint()..shader = LinearGradient(begin: b, end: e, colors: cs).createShader(r);

  void _coin(Canvas c, Offset p, double r) {
    final rx = r, ry = r * 0.72;
    // tranche
    c.drawOval(Rect.fromCenter(center: p.translate(0, r * 0.16), width: rx * 2, height: ry * 2),
        Paint()..color = const Color(0xFF8A4F00));
    final face = Rect.fromCenter(center: p, width: rx * 2, height: ry * 2);
    c.drawOval(face, _g(face, const [_goldHi, _gold, _goldLo], b: Alignment.topLeft, e: Alignment.bottomRight));
    c.drawOval(face.deflate(r * 0.2),
        Paint()..style = PaintingStyle.stroke..strokeWidth = r * 0.12..color = const Color(0xFFD98300).withOpacity(0.8));
    c.drawOval(face, Paint()..style = PaintingStyle.stroke..strokeWidth = r * 0.07..color = const Color(0xFF9A5A00));
    c.drawCircle(p.translate(-rx * 0.35, -ry * 0.35), r * 0.12, Paint()..color = Colors.white.withOpacity(0.8));
  }

  void _spark(Canvas c, Offset p, double r) {
    final path = Path()
      ..moveTo(p.dx, p.dy - r)
      ..quadraticBezierTo(p.dx, p.dy, p.dx + r, p.dy)
      ..quadraticBezierTo(p.dx, p.dy, p.dx, p.dy + r)
      ..quadraticBezierTo(p.dx, p.dy, p.dx - r, p.dy)
      ..quadraticBezierTo(p.dx, p.dy, p.dx, p.dy - r);
    c.drawPath(path, Paint()..color = Colors.white.withOpacity(0.95));
  }

  @override
  void paint(Canvas c, Size s) {
    final w = s.width, h = s.height;
    // halo doré
    c.drawCircle(Offset(w * 0.5, h * 0.42), w * 0.55,
        Paint()..shader = RadialGradient(colors: [_gold.withOpacity(0.45), _gold.withOpacity(0)]).createShader(Rect.fromCircle(center: Offset(w * 0.5, h * 0.42), radius: w * 0.55)));
    // ombre au sol
    c.drawOval(Rect.fromLTWH(w * 0.02, h * 0.9, w * 0.96, h * 0.1), Paint()..color = Colors.black.withOpacity(0.25));

    // --- Couvercle ouvert (vu de l'intérieur : doublure rouge) ---
    final lid = Path()
      ..moveTo(w * 0.10, h * 0.45)
      ..lineTo(w * 0.17, h * 0.12)
      ..quadraticBezierTo(w * 0.5, -h * 0.02, w * 0.83, h * 0.12)
      ..lineTo(w * 0.90, h * 0.45)
      ..close();
    c.drawPath(lid, _g(Rect.fromLTWH(0, 0, w, h * 0.45), const [Color(0xFF5A3410), Color(0xFF8B5A2B)]));
    final inner = Path()
      ..moveTo(w * 0.15, h * 0.43)
      ..lineTo(w * 0.21, h * 0.15)
      ..quadraticBezierTo(w * 0.5, h * 0.03, w * 0.79, h * 0.15)
      ..lineTo(w * 0.85, h * 0.43)
      ..close();
    c.drawPath(inner, _g(Rect.fromLTWH(0, 0, w, h * 0.45), const [Color(0xFFB3122A), Color(0xFF6E0B1B)]));
    // capitonnage : losanges
    c.save();
    c.clipPath(inner);
    final q = Paint()..color = Colors.black.withOpacity(0.16)..strokeWidth = 1.2;
    for (double x = -w * 0.2; x < w * 1.2; x += w * 0.11) {
      c.drawLine(Offset(x, h * 0.04), Offset(x + w * 0.2, h * 0.46), q);
      c.drawLine(Offset(x + w * 0.2, h * 0.04), Offset(x, h * 0.46), q);
    }
    c.restore();
    c.drawPath(inner, Paint()..style = PaintingStyle.stroke..strokeWidth = w * 0.022..color = _gold);
    c.drawPath(lid, Paint()..style = PaintingStyle.stroke..strokeWidth = w * 0.014..color = const Color(0xFF3A200A));
    // ferrures dorées du couvercle
    for (final x in [0.3, 0.7]) {
      final t = (x - 0.5);
      c.drawLine(Offset(w * (0.5 + t * 0.78), h * 0.1), Offset(w * (0.5 + t * 0.90), h * 0.44),
          Paint()..color = _gold.withOpacity(0.9)..strokeWidth = w * 0.03);
    }

    // --- Intérieur du coffre + tas de jetons ---
    final mouth = Rect.fromLTWH(w * 0.12, h * 0.40, w * 0.76, h * 0.12);
    c.drawOval(mouth, Paint()..color = const Color(0xFF2A1405));
    final rnd = Random(11);
    final rows = [
      [0.30, 0.16, 3],
      [0.35, 0.22, 4],
      [0.40, 0.28, 5],
      [0.45, 0.30, 6],
      [0.50, 0.30, 6],
    ];
    for (final r in rows) {
      final y = h * (r[0] as double);
      final span = w * (r[1] as double) * 2.0;
      final n = r[2] as int;
      for (int i = 0; i < n; i++) {
        final t = n == 1 ? 0.5 : i / (n - 1);
        final x = w * 0.5 - span / 2 + span * t + (rnd.nextDouble() - 0.5) * w * 0.03;
        _coin(c, Offset(x, y + (rnd.nextDouble() - 0.5) * h * 0.012), w * 0.085);
      }
    }
    _coin(c, Offset(w * 0.5, h * 0.255), w * 0.085);
    _coin(c, Offset(w * 0.44, h * 0.22), w * 0.075);

    // --- Corps du coffre ---
    final body = RRect.fromRectAndCorners(Rect.fromLTWH(w * 0.06, h * 0.50, w * 0.88, h * 0.41),
        bottomLeft: Radius.circular(w * 0.05), bottomRight: Radius.circular(w * 0.05),
        topLeft: Radius.circular(w * 0.02), topRight: Radius.circular(w * 0.02));
    c.drawRRect(body, _g(body.outerRect, const [Color(0xFF9A6330), Color(0xFF6B4018), Color(0xFF4A2A0E)]));
    // planches
    final pl = Paint()..color = Colors.black.withOpacity(0.28)..strokeWidth = 1.6;
    for (final y in [0.62, 0.75]) {
      c.drawLine(Offset(w * 0.07, h * y), Offset(w * 0.93, h * y), pl);
    }
    // liseré doré du haut et du bas
    c.drawRect(Rect.fromLTWH(w * 0.05, h * 0.495, w * 0.9, h * 0.04), _g(Rect.fromLTWH(0, h * 0.495, w, h * 0.04), const [_goldHi, _gold, _goldLo]));
    c.drawRect(Rect.fromLTWH(w * 0.05, h * 0.87, w * 0.9, h * 0.04), _g(Rect.fromLTWH(0, h * 0.87, w, h * 0.04), const [_gold, _goldLo]));
    // bandes verticales + rivets
    for (final x in [0.16, 0.84]) {
      final r = Rect.fromLTWH(w * (x - 0.04), h * 0.50, w * 0.08, h * 0.41);
      c.drawRect(r, _g(r, const [_goldHi, _gold, _goldLo], b: Alignment.centerLeft, e: Alignment.centerRight));
      for (final y in [0.57, 0.67, 0.77, 0.85]) {
        c.drawCircle(Offset(w * x, h * y), w * 0.014, Paint()..color = const Color(0xFF8A4F00));
        c.drawCircle(Offset(w * x - 1, h * y - 1), w * 0.007, Paint()..color = _goldHi);
      }
    }
    c.drawRRect(body, Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = const Color(0xFF2E1706));

    // serrure ornée
    final plate = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(w * 0.5, h * 0.67), width: w * 0.3, height: h * 0.25), Radius.circular(w * 0.05));
    c.drawRRect(plate, _g(plate.outerRect, const [_goldHi, _gold, _goldLo], b: Alignment.topLeft, e: Alignment.bottomRight));
    c.drawRRect(plate, Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = const Color(0xFF7A4600));
    c.drawCircle(Offset(w * 0.5, h * 0.62), w * 0.035,
        Paint()..shader = const RadialGradient(colors: [Color(0xFFFF6B7A), Color(0xFFB3122A)]).createShader(Rect.fromCircle(center: Offset(w * 0.5, h * 0.62), radius: w * 0.035)));
    final tp = TextPainter(
      text: TextSpan(text: 'XAF', style: TextStyle(fontSize: w * 0.085, fontWeight: FontWeight.w900, color: const Color(0xFF5A2E00))),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(c, Offset(w * 0.5 - tp.width / 2, h * 0.705 - tp.height / 2));

    // jetons posés devant + éclats
    _coin(c, Offset(w * 0.17, h * 0.935), w * 0.07);
    _coin(c, Offset(w * 0.27, h * 0.955), w * 0.06);
    _coin(c, Offset(w * 0.83, h * 0.94), w * 0.07);
    _spark(c, Offset(w * 0.27, h * 0.2), w * 0.035);
    _spark(c, Offset(w * 0.72, h * 0.26), w * 0.028);
    _spark(c, Offset(w * 0.5, h * 0.1), w * 0.022);
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

/// Pastille « POT 200 XAF ».
class PotBadge extends StatelessWidget {
  final String amount;
  const PotBadge({super.key, required this.amount});
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 6, 18, 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: const Color(0xFF14267A), width: 3),
        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 8, offset: Offset(0, 3))],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(colors: [Color(0xFFFFF1A0), Color(0xFFD98300)]),
            ),
            alignment: Alignment.center,
            child: const Text('♛', style: TextStyle(color: Colors.white, fontSize: 18)),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('POT',
                  style: TextStyle(color: Color(0xFF2A55B8), fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1.5)),
              Text(amount,
                  style: const TextStyle(color: Color(0xFF14267A), fontSize: 20, fontWeight: FontWeight.w900, height: 1)),
            ],
          ),
        ],
      ),
    );
  }
}

/// Anneau animé avec compte à rebours (recherche de joueurs).
class SearchRing extends StatefulWidget {
  final DateTime? since;
  final int cycleSec;
  const SearchRing({super.key, this.since, this.cycleSec = 60});
  @override
  State<SearchRing> createState() => _SearchRingState();
}

class _SearchRingState extends State<SearchRing> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(seconds: 2))..repeat();
  late final DateTime _t0 = widget.since ?? DateTime.now();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final el = DateTime.now().difference(_t0).inSeconds;
        final left = widget.cycleSec - (el % widget.cycleSec);
        return SizedBox(
          width: 150,
          height: 150,
          child: Stack(
            alignment: Alignment.center,
            children: [
              CustomPaint(
                size: const Size(150, 150),
                painter: _RingPainter(left / widget.cycleSec, _c.value),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('$left',
                      style: const TextStyle(
                          color: Color(0xFFFFC21A),
                          fontSize: 54,
                          fontWeight: FontWeight.w900,
                          height: 1,
                          shadows: [Shadow(color: Colors.black38, blurRadius: 6, offset: Offset(0, 2))])),
                  Text(tr('secondes', 'seconds'),
                      style: const TextStyle(color: Colors.white70, fontSize: 12)),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _RingPainter extends CustomPainter {
  final double frac;
  final double spin;
  _RingPainter(this.frac, this.spin);
  @override
  void paint(Canvas c, Size s) {
    final ctr = s.center(Offset.zero);
    final R = s.width / 2 - 6;
    // ombre portée
    c.drawCircle(ctr.translate(0, 6), R, Paint()..color = Colors.black.withOpacity(0.25)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8));
    // lunette métallique dorée
    final outer = Rect.fromCircle(center: ctr, radius: R);
    c.drawCircle(ctr, R, Paint()..shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFFF3B0), Color(0xFFFFC21A), Color(0xFFB86E00)]).createShader(outer));
    // cuvette intérieure (verre bleu)
    final inner = Rect.fromCircle(center: ctr, radius: R - 9);
    c.drawCircle(ctr, R - 9, Paint()..shader = const RadialGradient(center: Alignment(-0.3, -0.5), radius: 1.1, colors: [Color(0xFF5E8FFF), Color(0xFF2347C0), Color(0xFF142A80)]).createShader(inner));
    c.drawCircle(ctr, R - 9, Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = const Color(0xFF7A4600).withOpacity(0.7));
    // progression
    final arc = Rect.fromCircle(center: ctr, radius: R - 17);
    c.drawArc(arc, -pi / 2, 2 * pi, false, Paint()..style = PaintingStyle.stroke..strokeWidth = 6..color = Colors.white.withOpacity(0.15));
    c.drawArc(arc, -pi / 2, 2 * pi * frac, false,
        Paint()..style = PaintingStyle.stroke..strokeWidth = 7..strokeCap = StrokeCap.round..color = const Color(0xFFFFD34D)..maskFilter = const MaskFilter.blur(BlurStyle.solid, 2));
    // reflet de verre
    c.drawArc(Rect.fromCircle(center: ctr, radius: R - 13), pi * 1.1, pi * 0.45, false,
        Paint()..style = PaintingStyle.stroke..strokeWidth = 5..strokeCap = StrokeCap.round..color = Colors.white.withOpacity(0.45));
    // petite perle qui tourne sur la lunette
    final a = spin * 2 * pi;
    final pp = ctr + Offset(cos(a), sin(a)) * (R - 4.5);
    c.drawCircle(pp, 4, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) => true;
}

/// Un joueur (ou une place vide en recherche) dans la salle d'attente.
class SeatAvatar extends StatefulWidget {
  final String? name;
  final Color color;
  final bool me;
  final bool bot;
  const SeatAvatar({required this.name, required this.color, required this.me, required this.bot});
  @override
  State<SeatAvatar> createState() => SeatAvatarState();
}

class SeatAvatarState extends State<SeatAvatar> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))..repeat(reverse: true);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final filled = widget.name != null;
    final n = (widget.name ?? '').trim();
    return SizedBox(
      width: 84,
      child: Column(
        children: [
          Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              AnimatedBuilder(
                animation: _c,
                builder: (context, _) => Container(
                  width: 70,
                  height: 70,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: filled
                        ? RadialGradient(
                            center: const Alignment(-0.4, -0.5),
                            radius: 1.0,
                            colors: [
                              Color.lerp(widget.color, Colors.white, 0.5)!,
                              widget.color,
                              Color.lerp(widget.color, Colors.black, 0.4)!,
                            ],
                          )
                        : RadialGradient(
                            center: const Alignment(-0.4, -0.5),
                            radius: 1.0,
                            colors: [
                              Colors.white.withOpacity(0.7 + 0.2 * _c.value),
                              Colors.white.withOpacity(0.35 + 0.3 * _c.value),
                              const Color(0xFF7FA0E8).withOpacity(0.6),
                            ],
                          ),
                    border: Border.all(color: const Color(0xFFFFC21A), width: 3.5),
                    boxShadow: const [
                      BoxShadow(color: Colors.black38, blurRadius: 8, offset: Offset(0, 5)),
                      BoxShadow(color: Color(0x66FFE082), blurRadius: 4, spreadRadius: -1),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: filled
                      ? Text(n.isEmpty ? '?' : n.substring(0, 1).toUpperCase(),
                          style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900))
                      : const Icon(Icons.person_search, color: Colors.white, size: 34),
                ),
              ),
              if (widget.me)
                Positioned(
                  bottom: -6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFC21A),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(tr('TOI', 'YOU'),
                        style: const TextStyle(color: Colors.black, fontSize: 10, fontWeight: FontWeight.w900)),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            filled ? n : '...',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}


/// En-tête commun de toutes les salles d'attente : « RECHERCHE des joueurs... »,
/// anneau animé, compteur et pastilles des joueurs (même design que le Ludo).
class WaitingHero extends StatelessWidget {
  final DateTime? since;
  final int count;
  final int max;
  final List<String> names; // noms des joueurs présents, dans l'ordre des places
  final List<Color> colors; // couleur de chaque place
  final String? meName;
  const WaitingHero({
    super.key,
    required this.since,
    required this.count,
    required this.max,
    required this.names,
    required this.colors,
    this.meName,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        children: [
          Text(
            tr('RECHERCHE', 'SEARCHING'),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 30,
              fontWeight: FontWeight.w900,
              letterSpacing: 3,
              shadows: [Shadow(color: Colors.black38, blurRadius: 6, offset: Offset(0, 2))],
            ),
          ),
          Text(tr('des joueurs...', 'for players...'),
              style: const TextStyle(color: Colors.white70, fontSize: 16)),
          const SizedBox(height: 14),
          SearchRing(since: since),
          const SizedBox(height: 10),
          Text(tr('$count / $max joueurs', '$count / $max players'),
              style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 14,
            runSpacing: 10,
            children: [
              for (int i = 0; i < max; i++)
                SeatAvatar(
                  name: i < names.length ? names[i] : null,
                  color: colors[i % colors.length],
                  me: i < names.length && meName != null && names[i] == meName,
                  bot: false,
                ),
            ],
          ),
        ],
      ),
    );
  }
}
