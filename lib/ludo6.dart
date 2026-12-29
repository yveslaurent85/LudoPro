import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import 'lang.dart' show tr;

// ======================================================================
// Ludo Prestige à 6 joueurs (présentiel, sans mise).
// Plateau hexagonal : 6 bras de 3 cases de large et 6 cases de long.
// Mêmes règles que le Ludo à 4 : un 6 pour sortir, capture, cases sûres
// (portes et étoiles), blocs, arrivée exacte, on rejoue après un 6, une
// capture ou une arrivée. Circuit de 78 cases (13 par bras).
// ======================================================================

const Color _navy = Color(0xFF0B2A7A);
const Color _gold = Color(0xFFFFC21A);

const List<Color> kL6Colors = [
  Color(0xFFE53935), // Rouge
  Color(0xFF22B14C), // Vert
  Color(0xFFFFC21A), // Jaune
  Color(0xFF1F5BFF), // Bleu
  Color(0xFFFF7A00), // Orange
  Color(0xFF8E3FD1), // Violet
];
const List<String> kL6Names = ['Rouge', 'Vert', 'Jaune', 'Bleu', 'Orange', 'Violet'];

/// Places occupées selon le nombre de joueurs (symétriques : les binômes sont en face).
const Map<int, List<int>> kL6Seats = {
  2: [0, 3],
  3: [0, 2, 4],
  4: [0, 1, 3, 4],
  5: [0, 1, 2, 3, 4],
  6: [0, 1, 2, 3, 4, 5],
};

/// Géométrie du plateau (unités = une case, origine au centre).
class L6Geo {
  static const double r0 = 2.6; // distance centre → début d'un bras
  static const int ring = 78; // cases du circuit commun
  static const int lastTrack = 76; // dernière position sur le circuit (0..76)
  static const int lane0 = 77; // 1re case du couloir final (77..81)
  static const int done = 82; // arrivée

  static Offset polar(double deg, double r) {
    final a = deg * pi / 180;
    return Offset(r * cos(a), r * sin(a));
  }

  /// Point (u = distance le long du bras, v = décalage latéral) du bras [arm].
  static Offset pt(int arm, double u, double v) {
    final a = (arm * 60 - 90) * pi / 180;
    return Offset(u * cos(a) - v * sin(a), u * sin(a) + v * cos(a));
  }

  static Offset cell(int arm, int r, int v) => pt(arm, r0 + r + 0.5, v.toDouble());

  /// Circuit commun : l'indice 13*c est la case de départ (« porte ») de la couleur c.
  static final List<Offset> track = _build();

  static List<Offset> _build() {
    final out = <Offset>[];
    for (int j = 0; j < 6; j++) {
      final nx = (j + 1) % 6;
      for (int r = 4; r >= 0; r--) {
        out.add(cell(j, r, 1));
      }
      for (int r = 0; r <= 5; r++) {
        out.add(cell(nx, r, -1));
      }
      out.add(cell(nx, 5, 0));
      out.add(cell(nx, 5, 1));
    }
    return out;
  }

  static Offset laneCell(int c, int k) => cell(c, 4 - k, 0);

  static Offset baseCenter(int c) => polar(c * 60.0 - 60, 9.3);

  static const List<Offset> slots = [Offset(-1, -1), Offset(1, -1), Offset(-1, 1), Offset(1, 1)];

  /// Point d'un pion arrivé (dans le triangle de sa couleur).
  static Offset donePoint(int c, int k, int n) {
    final a = (c * 60 - 90) * pi / 180;
    final dir = Offset(cos(a), sin(a));
    final perp = Offset(-sin(a), cos(a));
    final off = (k - (n - 1) / 2) * 0.5;
    return dir * 2.3 + perp * off;
  }
}

class _PawnDraw {
  _PawnDraw(this.c, this.i, this.p, this.r, this.movable);
  final int c;
  final int i;
  final Offset p;
  final double r;
  final bool movable;
}

// ----------------------------------------------------------------------
// Réglages avant la partie
// ----------------------------------------------------------------------

class Ludo6Page extends StatefulWidget {
  const Ludo6Page({super.key});

  @override
  State<Ludo6Page> createState() => _Ludo6PageState();
}

class _Ludo6PageState extends State<Ludo6Page> {
  int n = 6;
  int pawns = 4;
  bool doorSafe = true;
  bool starSafe = true;
  bool forced = true;
  bool team = false;
  final List<TextEditingController> ctrl = [for (int i = 0; i < 6; i++) TextEditingController()];

  @override
  void dispose() {
    for (final c in ctrl) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _canTeam => n == 4 || n == 6;

  void _start() {
    final seats = kL6Seats[n]!;
    final names = [
      for (int i = 0; i < 6; i++) ctrl[i].text.trim().isEmpty ? kL6Names[i] : ctrl[i].text.trim(),
    ];
    Navigator.of(context).pushReplacement(MaterialPageRoute<void>(
      builder: (_) => Ludo6Game(
        seats: seats,
        names: names,
        pawnCount: pawns,
        doorSafe: doorSafe,
        starSafe: starSafe,
        forcedCapture: forced,
        team: team && _canTeam,
      ),
    ));
  }

  Widget _switch(String label, bool v, ValueChanged<bool> f, {bool enabled = true}) {
    return SwitchListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      activeColor: _gold,
      title: Text(label, style: TextStyle(color: enabled ? Colors.white : Colors.white38, fontSize: 14)),
      value: v,
      onChanged: enabled ? f : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final seats = kL6Seats[n]!;
    return Scaffold(
      backgroundColor: const Color(0xFF071A55),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Row(children: [
              IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.arrow_back, color: Colors.white)),
              Text(tr('Ludo Prestige – 6 joueurs', 'Ludo Prestige – 6 players'),
                  style: const TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w800)),
            ]),
            const SizedBox(height: 4),
            Text(
              tr('Partie en présentiel, sans mise : tout le monde joue sur le même écran.',
                  'Same-screen game, no stake: everybody plays on this screen.'),
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
            const SizedBox(height: 14),
            Text(tr('Nombre de joueurs', 'Players'),
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Wrap(spacing: 8, children: [
              for (final k in const [2, 3, 4, 5, 6])
                ChoiceChip(
                  label: Text('$k'),
                  selected: n == k,
                  selectedColor: _gold,
                  onSelected: (_) => setState(() {
                    n = k;
                    if (!_canTeam) team = false;
                  }),
                ),
            ]),
            const SizedBox(height: 14),
            Text(tr('Pions par joueur', 'Pawns per player'),
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Wrap(spacing: 8, children: [
              for (final k in const [1, 2, 3, 4])
                ChoiceChip(
                  label: Text('$k'),
                  selected: pawns == k,
                  selectedColor: _gold,
                  onSelected: (_) => setState(() => pawns = k),
                ),
            ]),
            const SizedBox(height: 14),
            Text(tr('Noms (facultatif)', 'Names (optional)'),
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            for (final s in seats)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(children: [
                  Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                          color: kL6Colors[s],
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2))),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: ctrl[s],
                      maxLength: 10,
                      style: const TextStyle(color: Colors.white),
                      decoration: InputDecoration(
                        counterText: '',
                        isDense: true,
                        hintText: kL6Names[s],
                        hintStyle: const TextStyle(color: Colors.white38),
                        enabledBorder: const UnderlineInputBorder(borderSide: BorderSide(color: Colors.white38)),
                        focusedBorder: const UnderlineInputBorder(borderSide: BorderSide(color: _gold)),
                      ),
                    ),
                  ),
                ]),
              ),
            const SizedBox(height: 8),
            _switch(tr('Capture obligatoire', 'Capture is compulsory'), forced, (v) => setState(() => forced = v)),
            _switch(tr('Portes (cases de départ) protégées', 'Start squares are safe'), doorSafe,
                (v) => setState(() => doorSafe = v)),
            _switch(tr('Étoiles protégées', 'Star squares are safe'), starSafe, (v) => setState(() => starSafe = v)),
            _switch(
                tr('Par équipes (binômes face à face)', 'Teams (partners face to face)'),
                team && _canTeam,
                (v) => setState(() => team = v),
                enabled: _canTeam),
            if (!_canTeam)
              Text(tr('Les équipes sont possibles à 4 ou 6 joueurs.', 'Teams need 4 or 6 players.'),
                  style: const TextStyle(color: Colors.white54, fontSize: 12)),
            const SizedBox(height: 16),
            SizedBox(
              height: 52,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _gold,
                  foregroundColor: _navy,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: _start,
                child: Text(tr('Commencer la partie', 'Start the game'),
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ----------------------------------------------------------------------
// La partie
// ----------------------------------------------------------------------

class Ludo6Game extends StatefulWidget {
  const Ludo6Game({
    super.key,
    required this.seats,
    required this.names,
    this.pawnCount = 4,
    this.doorSafe = true,
    this.starSafe = true,
    this.forcedCapture = true,
    this.team = false,
  });

  final List<int> seats; // couleurs en jeu (0..5), dans l'ordre des tours
  final List<String> names; // 6 noms indexés par couleur
  final int pawnCount;
  final bool doorSafe;
  final bool starSafe;
  final bool forcedCapture;
  final bool team;

  @override
  State<Ludo6Game> createState() => _Ludo6GameState();
}

class _Ludo6GameState extends State<Ludo6Game> with SingleTickerProviderStateMixin {
  final Random _rnd = Random.secure();
  late final AnimationController _pulse;

  late List<List<int>> pawns;
  late int current;
  int dice = 1;
  bool hasRolled = false;
  bool rolling = false;
  bool moving = false;
  bool over = false;
  int winner = -1;
  String msg = '';
  int _gen = 0;

  List<int> get seats => widget.seats;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))
      ..repeat(reverse: true);
    _init(seats.first);
  }

  @override
  void dispose() {
    _gen++;
    _pulse.dispose();
    super.dispose();
  }

  void _init(int first) {
    pawns = [
      for (int c = 0; c < 6; c++) seats.contains(c) ? List<int>.filled(widget.pawnCount, -1) : <int>[],
    ];
    current = first;
    dice = 1;
    hasRolled = false;
    rolling = false;
    moving = false;
    over = false;
    winner = -1;
    msg = tr('Touche le dé pour lancer !', 'Tap the die to roll!');
  }

  // ----- règles -----

  int _mate(int c) => widget.team ? (c + 3) % 6 : -1;
  bool _isMate(int a, int b) => widget.team && a != b && _mate(a) == b;
  bool _safe(int abs) =>
      (widget.doorSafe && abs % 13 == 0) || (widget.starSafe && abs % 13 == 8);

  bool _canMove(int pos, int d) {
    if (pos == -1) return d == 6;
    return pos + d <= L6Geo.done;
  }

  /// Deux pions (ou plus) de la même équipe sur la même case : protégés.
  bool _isBlock(int owner, int pos) {
    if (pos < 0 || pos > L6Geo.lastTrack) return false;
    final abs = (13 * owner + pos) % L6Geo.ring;
    var n = 0;
    for (final q in seats) {
      if (q != owner && !_isMate(owner, q)) continue;
      for (final x in pawns[q]) {
        if (x >= 0 && x <= L6Geo.lastTrack && (13 * q + x) % L6Geo.ring == abs) n++;
      }
    }
    return n >= 2;
  }

  bool _captureWith(int i, int d) {
    final c = current;
    final from = pawns[c][i];
    if (!_canMove(from, d)) return false;
    final target = from == -1 ? 0 : from + d;
    if (target > L6Geo.lastTrack) return false;
    final abs = (13 * c + target) % L6Geo.ring;
    if (_safe(abs)) return false;
    for (final p in seats) {
      if (p == c || _isMate(p, c)) continue;
      for (final pos in pawns[p]) {
        if (pos >= 0 &&
            pos <= L6Geo.lastTrack &&
            (13 * p + pos) % L6Geo.ring == abs &&
            !_isBlock(p, pos)) {
          return true;
        }
      }
    }
    return false;
  }

  List<int> _legal() {
    final c = current;
    final all = <int>[
      for (int i = 0; i < pawns[c].length; i++)
        if (_canMove(pawns[c][i], dice)) i,
    ];
    final caps = all.where((i) => _captureWith(i, dice)).toList();
    return (widget.forcedCapture && caps.isNotEmpty) ? caps : all;
  }

  List<int> _distinct(List<int> legal) {
    final seen = <int>{};
    final out = <int>[];
    for (final i in legal) {
      if (seen.add(pawns[current][i])) out.add(i);
    }
    return out;
  }

  void _advance() {
    var k = seats.indexOf(current);
    k = (k + 1) % seats.length;
    setState(() {
      current = seats[k];
      hasRolled = false;
      msg = tr('Touche le dé pour lancer !', 'Tap the die to roll!');
    });
  }

  String _nameOf(int c) => widget.names[c];

  String _teamLabel(int c) {
    if (!widget.team) return _nameOf(c);
    return '${_nameOf(c)} & ${_nameOf(_mate(c))}';
  }

  // ----- actions -----

  Future<void> _roll() async {
    if (over || rolling || moving || hasRolled) return;
    final g = _gen;
    setState(() {
      rolling = true;
    });
    for (int k = 0; k < 9; k++) {
      await Future<void>.delayed(const Duration(milliseconds: 70));
      if (!mounted || g != _gen) return;
      setState(() => dice = _rnd.nextInt(6) + 1);
    }
    final v = _rnd.nextInt(6) + 1;
    setState(() {
      dice = v;
      rolling = false;
      hasRolled = true;
    });
    HapticFeedback.lightImpact();
    final legal = _legal();
    if (legal.isEmpty) {
      setState(() => msg = v == 6 || pawns[current].any((p) => p >= 0)
          ? tr('Aucun coup possible.', 'No move possible.')
          : tr('Il faut un 6 pour sortir un pion.', 'You need a 6 to leave the base.'));
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      if (!mounted || g != _gen) return;
      _advance();
      return;
    }
    final dist = _distinct(legal);
    if (dist.length == 1) {
      setState(() => msg = tr('Un seul coup : joué automatiquement.', 'Only one move: played for you.'));
      await Future<void>.delayed(const Duration(milliseconds: 600));
      if (!mounted || g != _gen) return;
      await _move(dist.first);
      return;
    }
    setState(() => msg = tr('Touche le pion à jouer.', 'Tap the pawn to move.'));
  }

  Future<void> _move(int i) async {
    if (!hasRolled || moving || rolling || over) return;
    final c = current;
    final legal = _legal();
    final old = pawns[c][i];
    if (!legal.contains(i)) {
      String reason;
      if (old == -1 && dice != 6) {
        reason = tr('Il faut un 6 pour sortir ce pion.', 'You need a 6 to leave the base.');
      } else if (old >= 0 && old + dice > L6Geo.done) {
        reason = tr('Ce pion ne peut pas finir avec ce lancer.', 'This pawn cannot finish with this roll.');
      } else {
        reason = tr('Capture obligatoire : prends un pion adverse !', 'Capture is compulsory!');
      }
      setState(() => msg = reason);
      return;
    }
    final g = _gen;
    setState(() => moving = true);
    if (old == -1) {
      setState(() => pawns[c][i] = 0);
      await Future<void>.delayed(const Duration(milliseconds: 240));
      if (!mounted || g != _gen) return;
    } else {
      for (int s = 1; s <= dice; s++) {
        setState(() => pawns[c][i] = old + s);
        await Future<void>.delayed(const Duration(milliseconds: 175));
        if (!mounted || g != _gen) return;
      }
    }
    final np = pawns[c][i];
    var captured = false;
    if (np <= L6Geo.lastTrack) {
      final abs = (13 * c + np) % L6Geo.ring;
      if (!_safe(abs)) {
        for (final p in seats) {
          if (p == c || _isMate(p, c)) continue;
          for (int k = 0; k < pawns[p].length; k++) {
            final op = pawns[p][k];
            if (op >= 0 && op <= L6Geo.lastTrack && (13 * p + op) % L6Geo.ring == abs && !_isBlock(p, op)) {
              pawns[p][k] = -1;
              captured = true;
            }
          }
        }
      }
    }
    final selfDone = pawns[c].every((p) => p == L6Geo.done);
    setState(() {
      moving = false;
      if (selfDone) {
        over = true;
        winner = c;
        msg = '🏆 ${_teamLabel(c)} ${widget.team ? tr('remportent', 'win') : tr('remporte', 'wins')} !';
      } else if (dice == 6 || captured || np == L6Geo.done) {
        hasRolled = false;
        msg = captured
            ? tr('Capture ! Tu rejoues.', 'Capture! Roll again.')
            : np == L6Geo.done
                ? tr('Un pion est arrivé ! Tu rejoues.', 'A pawn is home! Roll again.')
                : tr('Un 6 ! Tu rejoues.', 'A six! Roll again.');
      }
    });
    if (over) {
      HapticFeedback.heavyImpact();
      return;
    }
    if (!(dice == 6 || captured || np == L6Geo.done)) _advance();
  }

  void _tap(Offset local, double side) {
    if (!hasRolled || moving || rolling || over) return;
    final s = side / 28.0;
    final u = Offset((local.dx - side / 2) / s, (local.dy - side / 2) / s);
    _PawnDraw? best;
    var bd = 1.0;
    for (final d in _draws()) {
      if (!d.movable) continue;
      final dist = (d.p - u).distance;
      if (dist < bd) {
        bd = dist;
        best = d;
      }
    }
    if (best != null) _move(best.i);
  }

  Future<void> _quit() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Quitter la partie ?', 'Leave the game?')),
        content: Text(tr('La partie en cours sera perdue.', 'The current game will be lost.')),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(tr('Continuer', 'Stay'))),
          TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(tr('Quitter', 'Leave'))),
        ],
      ),
    );
    if (ok == true && mounted) Navigator.of(context).pop();
  }

  void _replay() {
    _gen++;
    setState(() => _init(winner >= 0 ? winner : seats.first));
  }

  // ----- dessin des pions -----

  List<_PawnDraw> _draws() {
    final out = <_PawnDraw>[];
    final legal = (hasRolled && !moving && !rolling && !over) ? _legal() : <int>[];
    final groups = <String, List<int>>{}; // clé de case -> index dans out
    for (final c in seats) {
      final n = pawns[c].length;
      var doneCount = 0;
      for (final x in pawns[c]) {
        if (x == L6Geo.done) doneCount++;
      }
      var doneK = 0;
      for (int i = 0; i < n; i++) {
        final pos = pawns[c][i];
        final mv = c == current && legal.contains(i);
        Offset p;
        var key = '';
        if (pos == -1) {
          p = L6Geo.baseCenter(c) + L6Geo.slots[i % 4];
        } else if (pos == L6Geo.done) {
          p = L6Geo.donePoint(c, doneK, doneCount);
          doneK++;
        } else if (pos >= L6Geo.lane0) {
          p = L6Geo.laneCell(c, pos - L6Geo.lane0);
          key = 'l$c-$pos';
        } else {
          final abs = (13 * c + pos) % L6Geo.ring;
          p = L6Geo.track[abs];
          key = 't$abs';
        }
        final r = pos == L6Geo.done ? 0.26 : 0.4;
        out.add(_PawnDraw(c, i, p, r, mv));
        if (key.isNotEmpty) groups.putIfAbsent(key, () => <int>[]).add(out.length - 1);
      }
    }
    // Pions empilés : on les écarte légèrement.
    for (final g in groups.values) {
      if (g.length < 2) continue;
      for (int k = 0; k < g.length; k++) {
        final d = out[g[k]];
        final a = 2 * pi * k / g.length - pi / 2;
        out[g[k]] = _PawnDraw(d.c, d.i, d.p + Offset(cos(a), sin(a)) * 0.24, 0.3, d.movable);
      }
    }
    return out;
  }

  // ----- interface -----

  Widget _die(Color col) {
    final can = !over && !rolling && !moving && !hasRolled;
    return GestureDetector(
      onTap: can ? _roll : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        width: 78,
        height: 78,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: can ? col : Colors.white24, width: can ? 4 : 2),
          boxShadow: can ? [BoxShadow(color: col.withOpacity(0.7), blurRadius: 16, spreadRadius: 1)] : null,
        ),
        child: CustomPaint(painter: _DiePainter(dice, can ? col : Colors.black87)),
      ),
    );
  }

  Widget _chips() {
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      alignment: WrapAlignment.center,
      children: [
        for (final c in seats)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: c == current && !over ? kL6Colors[c].withOpacity(0.35) : Colors.white10,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: c == current && !over ? kL6Colors[c] : Colors.white24, width: 1.5),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 10, height: 10, decoration: BoxDecoration(color: kL6Colors[c], shape: BoxShape.circle)),
              const SizedBox(width: 5),
              Text('${_nameOf(c)} ${pawns[c].where((p) => p == L6Geo.done).length}/${pawns[c].length}',
                  style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700)),
            ]),
          ),
      ],
    );
  }

  Widget _panel() {
    final col = kL6Colors[current];
    if (over) {
      final wc = kL6Colors[winner];
      return Container(
        margin: const EdgeInsets.fromLTRB(12, 6, 12, 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white10,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: wc, width: 2.5),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(msg,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w900)),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: _gold, foregroundColor: _navy),
                onPressed: _replay,
                child: Text(tr('Rejouer', 'Play again'), style: const TextStyle(fontWeight: FontWeight.w900)),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(foregroundColor: Colors.white),
                onPressed: () => Navigator.of(context).pop(),
                child: Text(tr('Quitter', 'Leave')),
              ),
            ),
          ]),
        ]),
      );
    }
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white10,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: col, width: 2),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          _die(col),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(width: 14, height: 14, decoration: BoxDecoration(color: col, shape: BoxShape.circle)),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(tr('Au tour de ${_nameOf(current)}', '${_nameOf(current)} to play'),
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900)),
                ),
              ]),
              const SizedBox(height: 4),
              Text(msg, style: const TextStyle(color: Colors.white70, fontSize: 13)),
            ]),
          ),
        ]),
        const SizedBox(height: 8),
        _chips(),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF071A55),
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(children: [
              IconButton(onPressed: _quit, icon: const Icon(Icons.arrow_back, color: Colors.white)),
              Expanded(
                child: Text(tr('Ludo Prestige – ${seats.length} joueurs', 'Ludo Prestige – ${seats.length} players'),
                    style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
              ),
              if (widget.team)
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Text(tr('Équipes', 'Teams'), style: const TextStyle(color: _gold, fontWeight: FontWeight.w800)),
                ),
            ]),
          ),
          Expanded(
            child: LayoutBuilder(builder: (ctx, b) {
              final side = min(b.maxWidth, b.maxHeight);
              return Center(
                child: SizedBox(
                  width: side,
                  height: side,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (d) => _tap(d.localPosition, side),
                    child: CustomPaint(
                      size: Size(side, side),
                      painter: _L6Painter(
                        seats: seats,
                        names: widget.names,
                        draws: _draws(),
                        current: over ? -1 : current,
                        doorSafe: widget.doorSafe,
                        starSafe: widget.starSafe,
                        pulse: _pulse,
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
          _panel(),
        ]),
      ),
    );
  }
}

// ----------------------------------------------------------------------
// Dessin
// ----------------------------------------------------------------------

class _DiePainter extends CustomPainter {
  _DiePainter(this.v, this.color);
  final int v;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const spots = <int, List<Offset>>{
      1: [Offset(1, 1)],
      2: [Offset(0, 0), Offset(2, 2)],
      3: [Offset(0, 0), Offset(1, 1), Offset(2, 2)],
      4: [Offset(0, 0), Offset(2, 0), Offset(0, 2), Offset(2, 2)],
      5: [Offset(0, 0), Offset(2, 0), Offset(1, 1), Offset(0, 2), Offset(2, 2)],
      6: [Offset(0, 0), Offset(2, 0), Offset(0, 1), Offset(2, 1), Offset(0, 2), Offset(2, 2)],
    };
    final p = Paint()..color = color;
    final m = size.width * 0.24;
    final step = (size.width - 2 * m) / 2;
    for (final o in spots[v.clamp(1, 6)]!) {
      canvas.drawCircle(Offset(m + o.dx * step, m + o.dy * step), size.width * 0.085, p);
    }
  }

  @override
  bool shouldRepaint(covariant _DiePainter old) => old.v != v || old.color != color;
}

class _L6Painter extends CustomPainter {
  _L6Painter({
    required this.seats,
    required this.names,
    required this.draws,
    required this.current,
    required this.doorSafe,
    required this.starSafe,
    required this.pulse,
  }) : super(repaint: pulse);

  final List<int> seats;
  final List<String> names;
  final List<_PawnDraw> draws;
  final int current;
  final bool doorSafe;
  final bool starSafe;
  final Animation<double> pulse;

  void _text(Canvas c, String s, Offset o, double size, Color col, {double spacing = 0, Color? stroke}) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(color: col, fontSize: size, fontWeight: FontWeight.w900, letterSpacing: spacing),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(c, o - Offset(tp.width / 2, tp.height / 2));
  }

  void _quad(Canvas c, int arm, double u0, double u1, double v0, double v1, Color fill) {
    final path = Path()
      ..moveTo(L6Geo.pt(arm, u0, v0).dx, L6Geo.pt(arm, u0, v0).dy)
      ..lineTo(L6Geo.pt(arm, u1, v0).dx, L6Geo.pt(arm, u1, v0).dy)
      ..lineTo(L6Geo.pt(arm, u1, v1).dx, L6Geo.pt(arm, u1, v1).dy)
      ..lineTo(L6Geo.pt(arm, u0, v1).dx, L6Geo.pt(arm, u0, v1).dy)
      ..close();
    c.drawPath(path, Paint()..color = fill);
    c.drawPath(
        path,
        Paint()
          ..color = _navy
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.05);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 28.0;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(s, s);

    // Plateau
    canvas.drawCircle(Offset.zero, 13.85, Paint()..color = const Color(0xFFFFF8E6));
    canvas.drawCircle(
        Offset.zero,
        13.85,
        Paint()
          ..color = _navy
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.16);

    // Bases
    for (int c = 0; c < 6; c++) {
      final on = seats.contains(c);
      final col = kL6Colors[c];
      final bc = L6Geo.baseCenter(c);
      canvas.drawCircle(bc, 3.1, Paint()..color = on ? col : col.withOpacity(0.3));
      canvas.drawCircle(
          bc,
          3.1,
          Paint()
            ..color = _navy
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.1);
      canvas.drawCircle(bc, 2.45, Paint()..color = Colors.white.withOpacity(on ? 0.92 : 0.6));
      if (on) {
        for (final sl in L6Geo.slots) {
          canvas.drawCircle(bc + sl, 0.58, Paint()..color = col.withOpacity(0.22));
          canvas.drawCircle(
              bc + sl,
              0.58,
              Paint()
                ..color = col.withOpacity(0.6)
                ..style = PaintingStyle.stroke
                ..strokeWidth = 0.05);
        }
        final nm = names[c].length > 9 ? names[c].substring(0, 9) : names[c];
        _text(canvas, nm.toUpperCase(), bc, 0.62, col, spacing: 0.02);
      }
    }

    // Bras
    for (int arm = 0; arm < 6; arm++) {
      final col = kL6Colors[arm];
      for (int r = 0; r < 6; r++) {
        for (int v = -1; v <= 1; v++) {
          final u0 = L6Geo.r0 + r;
          var fill = Colors.white;
          if (v == 0 && r < 5) fill = col;
          if (v == 1 && r == 4) fill = col;
          _quad(canvas, arm, u0, u0 + 1, v - 0.5, v + 0.5, fill);
        }
      }
    }

    // Étoiles
    for (int j = 0; j < 6; j++) {
      _text(canvas, '★', L6Geo.track[13 * j + 8], 0.85, starSafe ? _navy : _navy.withOpacity(0.3));
    }

    // Triangles d'arrivée
    for (int c = 0; c < 6; c++) {
      final a1 = c * 60.0 - 90 - 30;
      final a2 = c * 60.0 - 90 + 30;
      final path = Path()
        ..moveTo(0, 0)
        ..lineTo(L6Geo.polar(a1, 3).dx, L6Geo.polar(a1, 3).dy)
        ..lineTo(L6Geo.polar(a2, 3).dx, L6Geo.polar(a2, 3).dy)
        ..close();
      canvas.drawPath(path, Paint()..color = kL6Colors[c]);
      canvas.drawPath(
          path,
          Paint()
            ..color = _navy
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.05);
    }

    // Médaillon central
    canvas.drawCircle(Offset.zero, 1.9, Paint()..color = _navy);
    canvas.drawCircle(
        Offset.zero,
        1.9,
        Paint()
          ..color = _gold
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.13);
    canvas.drawCircle(
        Offset.zero,
        1.72,
        Paint()
          ..color = _gold
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.04);
    _text(canvas, '★', const Offset(0, -0.95), 0.5, _gold);
    _text(canvas, 'LUDO', const Offset(0, -0.12), 0.95, Colors.white, spacing: 0.08);
    _text(canvas, 'PRESTIGE', const Offset(0, 0.68), 0.5, _gold, spacing: 0.04);

    // Pions
    final t = pulse.value;
    for (final d in draws) {
      final col = kL6Colors[d.c];
      if (d.movable) {
        canvas.drawCircle(
            d.p,
            d.r * (1.45 + 0.25 * t),
            Paint()
              ..color = _gold.withOpacity(0.55 + 0.4 * t)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 0.14);
      }
      canvas.drawCircle(d.p + const Offset(0.04, 0.08), d.r, Paint()..color = Colors.black.withOpacity(0.28));
      canvas.drawCircle(d.p, d.r, Paint()..color = col);
      canvas.drawCircle(
          d.p,
          d.r,
          Paint()
            ..color = _navy
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.08);
      canvas.drawCircle(d.p + Offset(-d.r * 0.3, -d.r * 0.3), d.r * 0.27, Paint()..color = Colors.white.withOpacity(0.6));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _L6Painter old) => true;
}
