import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/scheduler.dart';

import 'lang.dart';

// ---------------------------------------------------------------------------
// Dé Katika : face 2D grise sur une tuile de la couleur du joueur, et cube 3D
// blanc qui roule sur place (même rendu que la référence).
// ---------------------------------------------------------------------------

const List<List<Offset>> _pips = [
  [],
  [Offset(0, 0)],
  [Offset(-1, -1), Offset(1, 1)],
  [Offset(-1, -1), Offset(0, 0), Offset(1, 1)],
  [Offset(-1, -1), Offset(1, -1), Offset(-1, 1), Offset(1, 1)],
  [Offset(-1, -1), Offset(1, -1), Offset(0, 0), Offset(-1, 1), Offset(1, 1)],
  [Offset(-1, -1), Offset(1, -1), Offset(-1, 0), Offset(1, 0), Offset(-1, 1), Offset(1, 1)],
];

Color _tintBase(Color? tint) => tint == null ? Colors.white : Color.lerp(Colors.white, tint, 0.8)!;

/// Dessine une face carrée (de -1 à 1) : fond arrondi dégradé + points noirs.
void _paintFace(Canvas c, int v, Color top, Color bottom, {double radius = 0.3}) {
  final rr = RRect.fromRectAndRadius(const Rect.fromLTRB(-1, -1, 1, 1), Radius.circular(radius));
  c.drawRRect(
      rr,
      Paint()
        ..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [top, bottom])
            .createShader(const Rect.fromLTRB(-1, -1, 1, 1)));
  final dot = Paint()..color = const Color(0xFF111111);
  for (final p in _pips[v < 1 ? 1 : (v > 6 ? 6 : v)]) {
    c.drawCircle(Offset(p.dx * 0.5, p.dy * 0.5), 0.2, dot);
  }
}

class _Face2DPainter extends CustomPainter {
  final int value;
  final Color? tint;
  final bool pop;
  _Face2DPainter(this.value, this.tint, this.pop);
  @override
  void paint(Canvas c, Size s) {
    c.translate(s.width / 2, s.height / 2);
    c.scale(s.width / 2);
    final base = _tintBase(tint);
    _paintFace(c, value, pop ? Colors.white : Color.lerp(base, Colors.white, 0.6)!,
        pop ? Colors.white : Color.lerp(base, const Color(0xFF9E9E9E), 0.55)!);
  }

  @override
  bool shouldRepaint(covariant _Face2DPainter o) => o.value != value || o.tint != tint || o.pop != pop;
}

/// Face de dé 2D (au repos).
class DieFace2D extends StatelessWidget {
  final int value;
  final double size;
  final Color? tint;
  final bool pop;
  const DieFace2D({super.key, required this.value, required this.size, this.tint, this.pop = false});
  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size(size, size), painter: _Face2DPainter(value, tint, pop));
}

/// Tuile du dé d'un joueur : carré arrondi de sa couleur, face grise, derniers lancers en pastilles.
class DiceTile extends StatelessWidget {
  final int value;
  final Color color;
  final Color? tint;
  final bool active;
  final bool pop;
  final List<int> history;
  final double size;
  const DiceTile({
    super.key,
    required this.value,
    required this.color,
    required this.active,
    required this.history,
    this.tint,
    this.pop = false,
    this.size = 74,
  });

  @override
  Widget build(BuildContext context) {
    final shown = history.length > 4 ? history.sublist(history.length - 4) : history;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: active ? color : Color.lerp(color, Colors.white, 0.45)!.withOpacity(0.75),
        borderRadius: BorderRadius.circular(size * 0.22),
        border: Border.all(color: Colors.white.withOpacity(active ? 0.75 : 0.45), width: 2),
        boxShadow: active
            ? [BoxShadow(color: color.withOpacity(0.55), blurRadius: 10, offset: const Offset(0, 3))]
            : null,
      ),
      child: Stack(
        children: [
          Positioned(
            left: size * 0.17,
            top: size * 0.1,
            child: AnimatedScale(
              scale: pop ? 1.18 : 1.0,
              duration: const Duration(milliseconds: 140),
              child: Opacity(
                opacity: active ? 1 : 0.8,
                child: DieFace2D(value: value, size: size * 0.5, tint: tint, pop: pop),
              ),
            ),
          ),
          if (shown.isNotEmpty)
            Positioned(
              right: 5,
              bottom: 5,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final h in shown)
                    Container(
                      margin: const EdgeInsets.only(left: 2),
                      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
                      decoration: BoxDecoration(
                        color: Color.lerp(color, Colors.black, 0.45),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text('$h',
                          style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w900, height: 1.1)),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

// --- Cube 3D qui roule ----------------------------------------------------

class _V3 {
  final double x, y, z;
  const _V3(this.x, this.y, this.z);
}

class _Face3 {
  final int v;
  final _V3 n, u, w;
  const _Face3(this.v, this.n, this.u, this.w);
}

const List<_Face3> _faces = [
  _Face3(1, _V3(0, 0, 1), _V3(1, 0, 0), _V3(0, 1, 0)),
  _Face3(6, _V3(0, 0, -1), _V3(-1, 0, 0), _V3(0, 1, 0)),
  _Face3(2, _V3(0, 1, 0), _V3(1, 0, 0), _V3(0, 0, -1)),
  _Face3(5, _V3(0, -1, 0), _V3(1, 0, 0), _V3(0, 0, 1)),
  _Face3(3, _V3(1, 0, 0), _V3(0, 0, -1), _V3(0, 1, 0)),
  _Face3(4, _V3(-1, 0, 0), _V3(0, 0, 1), _V3(0, 1, 0)),
];

typedef _M = List<double>; // matrice 3x3, ligne par ligne

_M _rx(double a) => [1, 0, 0, 0, cos(a), -sin(a), 0, sin(a), cos(a)];
_M _ry(double a) => [cos(a), 0, sin(a), 0, 1, 0, -sin(a), 0, cos(a)];
_M _rz(double a) => [cos(a), -sin(a), 0, sin(a), cos(a), 0, 0, 0, 1];
_M _mul(_M a, _M b) {
  final r = List<double>.filled(9, 0);
  for (int i = 0; i < 3; i++) {
    for (int j = 0; j < 3; j++) {
      double s = 0;
      for (int k = 0; k < 3; k++) {
        s += a[i * 3 + k] * b[k * 3 + j];
      }
      r[i * 3 + j] = s;
    }
  }
  return r;
}

_V3 _app(_M m, _V3 v) => _V3(
      m[0] * v.x + m[1] * v.y + m[2] * v.z,
      m[3] * v.x + m[4] * v.y + m[5] * v.z,
      m[6] * v.x + m[7] * v.y + m[8] * v.z,
    );

/// Rotation qui amène la face [v] face à l'écran.
_M _finalRot(int v) {
  switch (v) {
    case 2:
      return _rx(pi / 2);
    case 5:
      return _rx(-pi / 2);
    case 3:
      return _ry(-pi / 2);
    case 4:
      return _ry(pi / 2);
    case 6:
      return _ry(pi);
    default:
      return _rx(0);
  }
}

class _CubePainter extends CustomPainter {
  final _M m;
  final double fade; // 0..1 : fin de roulade (ombre)
  final Color? tint;
  _CubePainter(this.m, this.fade, this.tint);

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.width / 2 / 1.75; // demi-arête en pixels
    final cx = size.width / 2, cy = size.height / 2;
    final base = _tintBase(tint);

    final vis = <MapEntry<double, _Face3>>[];
    for (final f in _faces) {
      final n = _app(m, f.n);
      if (n.z > 0.001) vis.add(MapEntry(n.z, f));
    }
    vis.sort((a, b) => a.key.compareTo(b.key));

    canvas.drawOval(
        Rect.fromCenter(center: Offset(cx, cy + unit * 1.55), width: unit * 2.4, height: unit * 0.5),
        Paint()..color = Colors.black.withOpacity(0.18 * (1 - 0.5 * fade)));

    for (final en in vis) {
      final f = en.value;
      final n = _app(m, f.n);
      final u = _app(m, f.u);
      final w = _app(m, f.w);
      final pc = 1 / (1 - n.z * 0.12);
      final ox = cx + n.x * unit * pc;
      final oy = cy + n.y * unit * pc;
      final light = (0.62 + 0.38 * (-n.x * 0.35 - n.y * 0.55 + n.z * 0.75)).clamp(0.5, 1.0);
      final top = Color.lerp(const Color(0xFF8E8E8E), Color.lerp(base, Colors.white, 0.5)!, light)!;
      final bot = Color.lerp(const Color(0xFF6E6E6E), base, light * 0.95)!;
      canvas.save();
      canvas.transform(Float64List.fromList([
        u.x * unit * pc, u.y * unit * pc, 0, 0,
        w.x * unit * pc, w.y * unit * pc, 0, 0,
        0, 0, 1, 0,
        ox, oy, 0, 1,
      ]));
      _paintFace(canvas, f.v, top, bot, radius: 0.28);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _CubePainter o) => true;
}

_M _rodrigues(_V3 a, double ang) {
  final c = cos(ang), s = sin(ang), t = 1 - c;
  return [
    t * a.x * a.x + c, t * a.x * a.y - s * a.z, t * a.x * a.z + s * a.y,
    t * a.x * a.y + s * a.z, t * a.y * a.y + c, t * a.y * a.z - s * a.x,
    t * a.x * a.z - s * a.y, t * a.y * a.z + s * a.x, t * a.z * a.z + c,
  ];
}

_M _transpose(_M a) => [a[0], a[3], a[6], a[1], a[4], a[7], a[2], a[5], a[8]];

/// Cube 3D blanc qui roule sur place dès le toucher (rotation libre), puis
/// ralentit en douceur et s'arrête sur la face [value] dès qu'elle est connue.
class RollCube extends StatefulWidget {
  final int? value; // null = résultat pas encore connu : le cube continue de tourner
  final double size;
  final Color? tint;
  final VoidCallback? onSettled;
  const RollCube({super.key, required this.value, required this.size, this.tint, this.onSettled});
  @override
  State<RollCube> createState() => _RollCubeState();
}

class _RollCubeState extends State<RollCube> with SingleTickerProviderStateMixin {
  static const double _omega = 46.0; // rad/s en rotation libre
  static const double _settleSec = 0.30; // le dé culbute puis se pose vite
  late final Ticker _tick;
  final Random _rnd = Random();
  late final _M _m0;
  late final _V3 _axis;
  double _now = 0; // secondes écoulées
  double? _settleAt;
  _M _ms = [1, 0, 0, 0, 1, 0, 0, 0, 1];
  _V3 _sAxis = const _V3(0, 1, 0);
  double _sTotal = 0;
  bool _done = false;
  _M _cur = [1, 0, 0, 0, 1, 0, 0, 0, 1];

  @override
  void initState() {
    super.initState();
    _m0 = _mul(_rx(_rnd.nextDouble() * 6.28), _ry(_rnd.nextDouble() * 6.28));
    var x = _rnd.nextDouble() - 0.5, y = _rnd.nextDouble() + 0.3, z = _rnd.nextDouble() - 0.5;
    final l = sqrt(x * x + y * y + z * z);
    _axis = _V3(x / l, y / l, z / l);
    _cur = _m0;
    _tick = createTicker((el) {
      _now = el.inMicroseconds / 1e6;
      _update();
    })..start();
    if (widget.value != null) _beginSettle(widget.value!);
  }

  @override
  void didUpdateWidget(covariant RollCube old) {
    super.didUpdateWidget(old);
    if (_settleAt == null && widget.value != null) _beginSettle(widget.value!);
  }

  _M _free(double t) => _mul(_rodrigues(_axis, _omega * t), _m0);

  void _beginSettle(int v) {
    _settleAt = _now;
    _ms = _free(_now);
    final mf = _finalRot(v);
    final dm = _mul(mf, _transpose(_ms));
    final tr = dm[0] + dm[4] + dm[8];
    final th = acos(((tr - 1) / 2).clamp(-1.0, 1.0));
    _V3 ax;
    if (th < 1e-4) {
      ax = const _V3(0, 1, 0);
    } else if (pi - th < 1e-3) {
      final dx = (dm[0] + 1) / 2, dy = (dm[4] + 1) / 2, dz = (dm[8] + 1) / 2;
      if (dx >= dy && dx >= dz) {
        final s = sqrt(max(dx, 1e-9));
        ax = _V3(s, (dm[1] + dm[3]) / (4 * s), (dm[2] + dm[6]) / (4 * s));
      } else if (dy >= dz) {
        final s = sqrt(max(dy, 1e-9));
        ax = _V3((dm[1] + dm[3]) / (4 * s), s, (dm[5] + dm[7]) / (4 * s));
      } else {
        final s = sqrt(max(dz, 1e-9));
        ax = _V3((dm[2] + dm[6]) / (4 * s), (dm[5] + dm[7]) / (4 * s), s);
      }
    } else {
      final sn = 2 * sin(th);
      ax = _V3((dm[7] - dm[5]) / sn, (dm[2] - dm[6]) / sn, (dm[3] - dm[1]) / sn);
    }
    final len = sqrt(ax.x * ax.x + ax.y * ax.y + ax.z * ax.z);
    _sAxis = len < 1e-9 ? const _V3(0, 1, 0) : _V3(ax.x / len, ax.y / len, ax.z / len);
    _sTotal = th + 2 * pi * 0.5 * 2; // un tour de plus pour un arrêt vivant
  }

  void _update() {
    if (_settleAt == null) {
      _cur = _free(_now);
    } else {
      final u = ((_now - _settleAt!) / _settleSec).clamp(0.0, 1.0);
      final e = Curves.easeOutCubic.transform(u);
      _cur = _mul(_rodrigues(_sAxis, _sTotal * e), _ms);
      if (u >= 1.0 && !_done) {
        _done = true;
        widget.onSettled?.call();
      }
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _tick.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
        size: Size(widget.size, widget.size),
        painter: _CubePainter(_cur, _done ? 1 : 0, widget.tint),
      );
}
