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
    final body = Paint()
      ..shader = (vivid
              ? const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFFFFF1A0), Color(0xFFFFC21A), Color(0xFFD98300)])
              : const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF8EB6FF), Color(0xFF4C80E6), Color(0xFF2A55B8)]))
          .createShader(rect);
    c.drawCircle(p.translate(0, r * 0.12), r, Paint()..color = Colors.black.withOpacity(0.16 * a));
    c.drawCircle(p, r, body);
    c.drawCircle(
        p,
        r * 0.78,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * 0.1
          ..color = Colors.white.withOpacity(0.35));
    final tp = TextPainter(
      text: TextSpan(text: '♛', style: TextStyle(fontSize: r * 1.0, color: Colors.white.withOpacity(0.75))),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(c, p - Offset(tp.width / 2, tp.height / 2));
  }

  void _pawn(Canvas c, Offset base, double h, Color col, {double a = 1}) {
    final w = h * 0.62;
    c.drawOval(Rect.fromCenter(center: base.translate(0, 2), width: w * 1.2, height: h * 0.12),
        Paint()..color = Colors.black.withOpacity(0.18 * a));
    final body = Path()
      ..moveTo(base.dx - w / 2, base.dy)
      ..quadraticBezierTo(base.dx - w * 0.42, base.dy - h * 0.18, base.dx - w * 0.2, base.dy - h * 0.34)
      ..quadraticBezierTo(base.dx - w * 0.12, base.dy - h * 0.55, base.dx - w * 0.2, base.dy - h * 0.62)
      ..lineTo(base.dx + w * 0.2, base.dy - h * 0.62)
      ..quadraticBezierTo(base.dx + w * 0.12, base.dy - h * 0.55, base.dx + w * 0.2, base.dy - h * 0.34)
      ..quadraticBezierTo(base.dx + w * 0.42, base.dy - h * 0.18, base.dx + w / 2, base.dy)
      ..close();
    final shade = Paint()
      ..shader = LinearGradient(colors: [
        Color.lerp(col, Colors.white, 0.35)!.withOpacity(a),
        col.withOpacity(a),
        Color.lerp(col, Colors.black, 0.35)!.withOpacity(a),
      ]).createShader(Rect.fromLTWH(base.dx - w / 2, base.dy - h, w, h));
    c.drawPath(body, shade);
    final head = Offset(base.dx, base.dy - h * 0.78);
    c.drawCircle(head, h * 0.2, shade);
    c.drawCircle(head.translate(-h * 0.06, -h * 0.07), h * 0.05, Paint()..color = Colors.white.withOpacity(0.55 * a));
  }

  void _dice(Canvas c, Offset p, double s, double rot) {
    c.save();
    c.translate(p.dx, p.dy);
    c.rotate(rot);
    final r = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: s, height: s), Radius.circular(s * 0.2));
    c.drawRRect(r.shift(Offset(0, s * 0.08)), Paint()..color = Colors.black.withOpacity(0.2));
    c.drawRRect(
        r,
        Paint()
          ..shader = const LinearGradient(colors: [Colors.white, Color(0xFFD7E1F7)])
              .createShader(Rect.fromCenter(center: Offset.zero, width: s, height: s)));
    final dot = Paint()..color = const Color(0xFF2A55B8);
    for (final o in const [Offset(-1, -1), Offset(1, -1), Offset(0, 0), Offset(-1, 1), Offset(1, 1)]) {
      c.drawCircle(Offset(o.dx * s * 0.26, o.dy * s * 0.26), s * 0.07, dot);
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

/// Coffre de cagnotte (pièces d'or dans un coffre violet).
class PotChest extends StatelessWidget {
  final double size;
  const PotChest({super.key, this.size = 150});
  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size(size, size * 0.85), painter: _ChestPainter());
}

class _ChestPainter extends CustomPainter {
  @override
  void paint(Canvas c, Size s) {
    final w = s.width, h = s.height;
    // pièces qui débordent
    final gold = Paint()
      ..shader = const LinearGradient(colors: [Color(0xFFFFF1A0), Color(0xFFFFC21A), Color(0xFFD98300)])
          .createShader(Rect.fromLTWH(0, 0, w, h));
    final rnd = Random(7);
    for (int i = 0; i < 16; i++) {
      final cx = w * (0.18 + 0.64 * rnd.nextDouble());
      final cy = h * (0.2 + 0.22 * rnd.nextDouble());
      c.drawCircle(Offset(cx, cy), w * 0.07, gold);
      c.drawCircle(Offset(cx, cy), w * 0.07,
          Paint()..style = PaintingStyle.stroke..strokeWidth = 1.5..color = const Color(0xFF9A5A00));
    }
    // couvercle ouvert
    final lid = RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.08, h * 0.08, w * 0.84, h * 0.3), Radius.circular(w * 0.1));
    c.drawRRect(lid, Paint()..color = const Color(0xFF5B2FD0));
    c.drawRRect(lid, Paint()..style = PaintingStyle.stroke..strokeWidth = 3..color = const Color(0xFF3A1B9A));
    // corps
    final body = RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.06, h * 0.38, w * 0.88, h * 0.55), Radius.circular(w * 0.07));
    c.drawRRect(body, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF7A4BFF), Color(0xFF4A22B8)]).createShader(Rect.fromLTWH(0, h * 0.38, w, h * 0.55)));
    c.drawRRect(body, Paint()..style = PaintingStyle.stroke..strokeWidth = 3..color = const Color(0xFF3A1B9A));
    // bandes dorées
    for (final x in [0.2, 0.8]) {
      c.drawRect(Rect.fromLTWH(w * (x - 0.04), h * 0.38, w * 0.08, h * 0.55), gold);
    }
    // plaque XAF
    final plate = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(w * 0.5, h * 0.64), width: w * 0.36, height: h * 0.2), Radius.circular(8));
    c.drawRRect(plate, gold);
    final tp = TextPainter(
      text: TextSpan(text: 'XAF', style: TextStyle(fontSize: w * 0.12, fontWeight: FontWeight.w900, color: const Color(0xFF5B2FD0))),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(c, Offset(w * 0.5 - tp.width / 2, h * 0.64 - tp.height / 2));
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
    final r = Rect.fromCircle(center: s.center(Offset.zero), radius: s.width / 2 - 6);
    c.drawCircle(r.center, r.width / 2, Paint()..color = Colors.white.withOpacity(0.14));
    c.drawCircle(r.center, r.width / 2,
        Paint()..style = PaintingStyle.stroke..strokeWidth = 3..color = Colors.white.withOpacity(0.25));
    c.drawArc(r, -pi / 2, 2 * pi * frac, false,
        Paint()..style = PaintingStyle.stroke..strokeWidth = 6..strokeCap = StrokeCap.round..color = const Color(0xFFFFC21A));
    // petit point qui tourne
    final a = spin * 2 * pi;
    c.drawCircle(r.center + Offset(cos(a), sin(a)) * (r.width / 2 + 0), 4, Paint()..color = Colors.white);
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
                    color: filled ? widget.color : Colors.white.withOpacity(0.35 + 0.3 * _c.value),
                    border: Border.all(color: const Color(0xFFFFC21A), width: 3),
                    boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6, offset: Offset(0, 3))],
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
