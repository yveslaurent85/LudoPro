import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Plateau de Ludo « 3D » : cases en relief, couloirs d'arrivée dans la couleur
/// (foncée) de chaque joueur, bases avec ronds, triangles d'arrivée au centre.
/// Même interface que l'ancien BoardPainter ; le plateau est dessiné à plat
/// (le côté 3D vient du relief des cases et de l'inclinaison dans main.dart).
class Board3DPainter extends CustomPainter {
  Board3DPainter({
    required this.colors,
    required this.lights,
    required this.track,
    required this.lanes,
    required this.starts,
    required this.safeStars,
    required this.showDoorStars,
    required this.pawnCounts,
  });

  final List<Color> colors;
  final List<Color> lights;
  final List<List<int>> track;
  final List<List<List<int>>> lanes;
  final List<int> starts;
  final Set<int> safeStars;
  final bool showDoorStars;
  final List<int> pawnCounts;

  static Color _mix(Color a, Color b, double t) => Color.lerp(a, b, t)!;
  static Color _deep(Color c) => _mix(c, const Color(0xFF000000), 0.22);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.width / 15;
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFFEFF3FF));

    void bevel(Rect rect, Color base, double radius, {double depth = 0.07}) {
      final rr = RRect.fromRectAndRadius(rect, Radius.circular(radius));
      canvas.drawRRect(rr.shift(Offset(0, c * depth)), Paint()..color = _mix(base, const Color(0xFF000000), 0.42));
      canvas.drawRRect(
        rr,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [_mix(base, Colors.white, 0.32), base, _mix(base, const Color(0xFF000000), 0.14)],
            stops: const [0.0, 0.45, 1.0],
          ).createShader(rect),
      );
      canvas.drawRRect(
        rr.deflate(c * 0.02),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = c * 0.035
          ..color = Colors.white.withOpacity(0.45),
      );
    }

    // --- Bases (coins) ---
    for (int p = 0; p < 4; p++) {
      final r0 = p < 2 ? 0 : 9;
      final c0 = (p == 0 || p == 3) ? 0 : 9;
      final col = _deep(colors[p]);
      bevel(Rect.fromLTWH(c0 * c + c * 0.1, r0 * c + c * 0.1, c * 5.8, c * 5.8), col, c * 0.45, depth: 0.12);
      bevel(Rect.fromLTWH((c0 + 0.8) * c, (r0 + 0.8) * c, c * 4.4, c * 4.4), const Color(0xFFF7F9FF), c * 0.35,
          depth: 0.06);
      final n = pawnCounts[p];
      final spots = <Offset>[];
      if (n <= 1) {
        spots.add(Offset(3.0, 3.0));
      } else if (n == 2) {
        spots.addAll(const [Offset(2.0, 3.0), Offset(4.0, 3.0)]);
      } else {
        spots.addAll(const [Offset(2.0, 2.0), Offset(4.0, 2.0), Offset(2.0, 4.0), Offset(4.0, 4.0)]);
      }
      for (final s in spots) {
        final ctr = Offset((c0 + s.dx) * c, (r0 + s.dy) * c);
        canvas.drawCircle(ctr.translate(0, c * 0.07), c * 0.62, Paint()..color = _mix(col, const Color(0xFF000000), 0.4));
        canvas.drawCircle(
          ctr,
          c * 0.62,
          Paint()
            ..shader = RadialGradient(
              center: const Alignment(-0.3, -0.4),
              colors: [_mix(col, Colors.white, 0.35), col],
            ).createShader(Rect.fromCircle(center: ctr, radius: c * 0.62)),
        );
      }
    }

    // --- Cases du chemin ---
    final laneCells = <int>{};
    final laneColor = <int, Color>{};
    for (int p = 0; p < lanes.length; p++) {
      for (final cell in lanes[p]) {
        laneCells.add(cell[0] * 15 + cell[1]);
        laneColor[cell[0] * 15 + cell[1]] = _deep(colors[p]);
      }
    }
    final startColor = <int, Color>{};
    for (int p = 0; p < starts.length; p++) {
      final cell = track[starts[p] % track.length];
      startColor[cell[0] * 15 + cell[1]] = _deep(colors[p]);
    }
    final cells = <int>{...laneCells};
    for (final t in track) {
      cells.add(t[0] * 15 + t[1]);
    }
    final sorted = cells.toList()..sort();
    for (final k in sorted) {
      final r = k ~/ 15, cc = k % 15;
      final base = laneColor[k] ?? startColor[k] ?? const Color(0xFFFFFFFF);
      bevel(Rect.fromLTWH(cc * c + c * 0.04, r * c + c * 0.04, c * 0.92, c * 0.92), base, c * 0.12, depth: 0.06);
    }

    // --- Étoiles (cases sûres / portes) ---
    void star(Offset ctr, double rad, Color col) {
      final path = Path();
      for (int i = 0; i < 10; i++) {
        final a = -math.pi / 2 + i * math.pi / 5;
        final rr = i.isEven ? rad : rad * 0.45;
        final pt = ctr + Offset(math.cos(a) * rr, math.sin(a) * rr);
        i == 0 ? path.moveTo(pt.dx, pt.dy) : path.lineTo(pt.dx, pt.dy);
      }
      path.close();
      canvas.drawPath(path.shift(Offset(0, c * 0.03)), Paint()..color = Colors.black.withOpacity(0.35));
      canvas.drawPath(path, Paint()..color = col);
    }

    for (final i in safeStars) {
      final cell = track[i % track.length];
      star(Offset((cell[1] + 0.5) * c, (cell[0] + 0.5) * c), c * 0.34, const Color(0xFFB0B8C8));
    }
    if (showDoorStars) {
      for (int p = 0; p < starts.length; p++) {
        final cell = track[starts[p] % track.length];
        star(Offset((cell[1] + 0.5) * c, (cell[0] + 0.5) * c), c * 0.34, Colors.white);
      }
    }

    // --- Centre : 4 triangles d'arrivée ---
    final mid = Offset(7.5 * c, 7.5 * c);
    final tl = Offset(6 * c, 6 * c), tr = Offset(9 * c, 6 * c);
    final br = Offset(9 * c, 9 * c), bl = Offset(6 * c, 9 * c);
    final tris = <List<Offset>>[
      [tl, bl, mid], // joueur 0 (gauche)
      [tl, tr, mid], // joueur 1 (haut)
      [tr, br, mid], // joueur 2 (droite)
      [bl, br, mid], // joueur 3 (bas)
    ];
    for (int p = 0; p < 4; p++) {
      final col = _deep(colors[p]);
      final path = Path()
        ..moveTo(tris[p][0].dx, tris[p][0].dy)
        ..lineTo(tris[p][1].dx, tris[p][1].dy)
        ..lineTo(tris[p][2].dx, tris[p][2].dy)
        ..close();
      canvas.drawPath(
        path,
        Paint()
          ..shader = RadialGradient(
            center: Alignment.center,
            radius: 1.0,
            colors: [_mix(col, Colors.white, 0.3), col],
          ).createShader(Rect.fromLTWH(6 * c, 6 * c, 3 * c, 3 * c)),
      );
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = c * 0.05
          ..color = Colors.white.withOpacity(0.7),
      );
    }
  }

  @override
  bool shouldRepaint(covariant Board3DPainter old) => true;
}
