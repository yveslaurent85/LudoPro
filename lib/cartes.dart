import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:screen_protector/screen_protector.dart';

import 'accounts.dart';
import 'bonus_pick.dart';
import 'backdrop.dart';
import 'online_players.dart';
import 'balance_dialog.dart';
import 'geo_guard.dart';
import 'local_alerts.dart';
import 'lang.dart';
import 'share_menu.dart';
import 'lobby_widgets.dart';
import 'main.dart' show firebaseReady, Sfx, JoinBell;
import 'online_screen.dart';
import 'rules.dart';
import 'stake_field.dart';
import 'game_hub.dart';
import 'tournaments_screen.dart';

// ======================================================================
// Cartes : TIAH, BOUBAYAH, TCHEK GAMES (Tiah et Tchek Games)
// ======================================================================

const Color _gold = Color(0xFFFFC21A);
const Color _goldSoft = Color(0xFFFFE082);
const BoxDecoration _felt = BoxDecoration(
  gradient: LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFF0E7A4B), Color(0xFF085C37), Color(0xFF04331F)],
  ),
);
const List<Color> _seatColors = [
  Color(0xFFFFC21A),
  Color(0xFF7CD4FF),
  Color(0xFFFF8A80),
  Color(0xFFB9F6CA),
  Color(0xFFE1BEE7),
  Color(0xFFFFCC80),
];

/// Identifiant court de la partie (les 6 premiers caractères) : à donner à l'admin.
String _gid(Map<String, dynamic> v) {
  final id = '${v['id']}';
  return id.length > 6 ? id.substring(0, 6) : id;
}

String _fcfa(int n) {
  final s = n.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(' ');
    b.write(s[i]);
  }
  return '${b.toString()} FCFA';
}

// ----------------------------------------------------------------------
// Cartes
// ----------------------------------------------------------------------

class _Card {
  const _Card(this.v, this.suit);

  /// Valeur : 3 à 10, 11 = As.
  final int v;

  /// 0 ♠, 1 ♥, 2 ♦, 3 ♣
  final int suit;

  String get label => v == 11 ? 'A' : '$v';
  int get code => v * 4 + suit; // même codage que le serveur
  String get symbol => const ['♠', '♥', '♦', '♣'][suit];
  bool get red => suit == 1 || suit == 2;

  /// Nom de la famille : Pique = Black, Cœur = Koubi, Carreau = Zing, Trèfle = Tchaka.
  String get family => const ['Black', 'Koubi', 'Zing', 'Tchaka'][suit];
}

List<_Card> _newDeck({required bool withAce}) {
  final d = <_Card>[];
  for (var s = 0; s < 4; s++) {
    for (var v = 3; v <= (withAce ? 11 : 10); v++) {
      if (withAce && v == 11 && s == 2) continue; // TIAH : pas d'as de carreau (3 as seulement)
      d.add(_Card(v, s));
    }
  }
  d.shuffle(Random.secure());
  return d;
}

/// Positions (x, y entre 0 et 1) des symboles d'une carte de 3 à 10, comme sur une vraie carte.
const Map<int, List<List<double>>> _pipLayout = {
  3: [[0.5, 0], [0.5, 0.5], [0.5, 1]],
  4: [[0, 0], [1, 0], [0, 1], [1, 1]],
  5: [[0, 0], [1, 0], [0.5, 0.5], [0, 1], [1, 1]],
  6: [[0, 0], [1, 0], [0, 0.5], [1, 0.5], [0, 1], [1, 1]],
  7: [[0, 0], [1, 0], [0.5, 0.25], [0, 0.5], [1, 0.5], [0, 1], [1, 1]],
  8: [[0, 0], [1, 0], [0.5, 0.25], [0, 0.5], [1, 0.5], [0.5, 0.75], [0, 1], [1, 1]],
  9: [[0, 0], [1, 0], [0, 1 / 3], [1, 1 / 3], [0.5, 0.5], [0, 2 / 3], [1, 2 / 3], [0, 1], [1, 1]],
  10: [[0, 0], [1, 0], [0.5, 1 / 6], [0, 1 / 3], [1, 1 / 3], [0, 2 / 3], [1, 2 / 3], [0.5, 5 / 6], [0, 1], [1, 1]],
};

List<Widget> _pips(_Card c, double w, Color col) {
  final pts = _pipLayout[c.v];
  if (pts == null) {
    // As : un seul grand symbole au centre.
    return [
      Positioned(
        left: w * 0.34,
        top: w * 0.36,
        child: Text(c.symbol, style: TextStyle(color: col, fontSize: w * 0.62, height: 1)),
      ),
    ];
  }
  final ps = w * 0.17; // taille d'un symbole
  final left = w * 0.38; // zone visible même quand les cartes se chevauchent dans la main
  final areaW = w * 0.34 - ps;
  final top = w * 0.12;
  final areaH = w * 0.98 - ps;
  return [
    for (final p in pts)
      Positioned(
        left: left + p[0] * areaW,
        top: top + p[1] * areaH,
        width: ps,
        height: ps,
        child: Center(
          child: Text(c.symbol, style: TextStyle(color: col, fontSize: ps * 0.95, height: 1)),
        ),
      ),
  ];
}

class _CardView extends StatelessWidget {
  const _CardView({required this.card, this.up = true, this.w = 54});

  final _Card? card;
  final bool up;
  final double w;

  @override
  Widget build(BuildContext context) {
    final h = w * 1.42;
    if (!up || card == null) {
      return Container(
        width: w,
        height: h,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(w * 0.14),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF1F5BFF), Color(0xFF0B2FA6)],
          ),
          border: Border.all(color: Colors.white, width: 2),
          boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 5, offset: Offset(0, 3))],
        ),
        child: Center(
          child: Text('K',
              style: TextStyle(color: _gold, fontWeight: FontWeight.w900, fontSize: w * 0.5)),
        ),
      );
    }
    final c = card!;
    final col = c.red ? const Color(0xFFD32F2F) : const Color(0xFF111111);
    final big = w >= 60;
    Widget index() => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(c.label, style: TextStyle(color: col, fontWeight: FontWeight.w900, fontSize: w * 0.34, height: 1)),
            Text(c.symbol, style: TextStyle(color: col, fontSize: w * 0.27, height: 1.05)),
          ],
        );
    return Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(w * 0.12),
        border: Border.all(color: const Color(0xFFB0B0B0), width: 1.2),
        boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 5, offset: Offset(0, 3))],
      ),
      child: Stack(
        children: [
          Positioned(left: w * 0.07, top: w * 0.04, child: index()),
          // Un seul grand symbole : il matérialise la famille.
          Positioned.fill(
            child: Align(
              alignment: const Alignment(0.25, 0.1),
              child: Text(c.symbol, style: TextStyle(color: col, fontSize: w * 0.58, height: 1)),
            ),
          ),
          if (big)
            Positioned(right: w * 0.07, bottom: w * 0.04, child: Transform.rotate(angle: pi, child: index())),
        ],
      ),
    );
  }
}


/// Ouvre [page] seulement si le joueur est connecté ; sinon écran de connexion d'abord.
void _pushLoggedIn(BuildContext context, Widget Function(BuildContext) page) {
  final loggedIn = !firebaseReady || FirebaseAuth.instance.currentUser != null;
  Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (c) => loggedIn ? page(c) : OnlineScreen(onSignedIn: page),
  ));
}

/// Une carte qui apparaît (prise, distribuée) : elle grossit et se fond.
class _PopIn extends StatelessWidget {
  const _PopIn({super.key, required this.child, this.delayMs = 0});

  final Widget child;
  final int delayMs;

  @override
  Widget build(BuildContext context) {
    final total = 320 + delayMs;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Interval(delayMs / total, 1, curve: Curves.easeOutBack),
      builder: (context, v, ch) => Opacity(
        opacity: v.clamp(0.0, 1.0),
        child: Transform.translate(
          offset: Offset(0, (1 - v) * -40),
          child: Transform.scale(scale: 0.6 + 0.4 * v, child: ch),
        ),
      ),
      child: child,
    );
  }
}

/// Temps pendant lequel la dernière carte et son score restent affichés avant de déclarer le vainqueur.
const int _kRevealMs = 1300;

/// Retient quand la fin de manche est vue pour la première fois et dit si les 2 s sont écoulées.
class _Reveal {
  String _key = '';
  bool _done = false;
  Timer? _t;

  bool check(Map<String, dynamic> v, VoidCallback rebuild) {
    if (v['over'] != true) return true;
    final k = '${v['id']}-${v['pile']}-${((v['winnerUids'] as List?) ?? const []).join()}-${v['trickNo']}';
    if (k != _key) {
      _key = k;
      _done = false;
      _t?.cancel();
      _t = Timer(const Duration(milliseconds: _kRevealMs), () {
        _done = true;
        rebuild();
      });
    }
    return _done;
  }

  void dispose() => _t?.cancel();
}

/// Son de fin de manche : victoire pour le gagnant, son de détresse pour le perdant (rien si égalité / spectateur).
/// Il part 2 s après la fin, en même temps que l'annonce du vainqueur.
void _playResultSound(Sfx sfx, Map<String, dynamic> v, String me) {
  Future<void>.delayed(const Duration(milliseconds: _kRevealMs), () => _playResultSoundNow(sfx, v, me));
}

void _playResultSoundNow(Sfx sfx, Map<String, dynamic> v, String me) {
  final winners = [for (final w in (v['winnerUids'] as List? ?? const [])) '$w'];
  final players = [for (final p in (v['players'] as List? ?? const [])) '${(p as Map)['uid']}'];
  if (winners.isEmpty || winners.length == players.length || !players.contains(me)) return;
  if (winners.contains(me)) {
    sfx.win();
  } else {
    sfx.lose();
  }
}

/// Animation de fin de manche : confettis, nom du gagnant et montant total des gains qui défile.
class _WinBurst extends StatefulWidget {
  const _WinBurst({
    super.key,
    required this.title,
    required this.amount,
    this.subtitle = '',
    this.lost = false,
    this.balance,
    this.onReplay,
    this.replayNeed = 0,
    this.onBack,
    this.rows = const [],
    this.nextOpened = false,
    this.revealDelayMs = 0,
  });

  final int revealDelayMs; // > 0 : la fenêtre n'apparaît qu'après ce délai (dernière carte et score visibles)
  final String title;
  final String subtitle;
  final int amount; // gagnant : gains ; perdant : mise perdue ; 0 : partie gratuite, pas de montant
  final bool lost; // écran du perdant : « Vous avez perdu, réessayez »
  final int? balance; // nouveau solde du joueur
  // Rejouer : bouton + décompte de 1 min 30 + « Solde insuffisant » (null = pas de proposition).
  final Future<void> Function()? onReplay;
  final int replayNeed; // montant à avoir pour rejouer (mise bloquée)
  final VoidCallback? onBack;
  final List<_RpRow> rows;
  final bool nextOpened; // quelqu'un a déjà relancé la manche suivante

  @override
  State<_WinBurst> createState() => _WinBurstState();
}

/// Une ligne de la liste « Rejouer ? » (nom du joueur, c'est moi ou non).
class _RpRow {
  const _RpRow(this.name, this.me);
  final String name;
  final bool me;
}

/// Durée pour rejouer après la fin d'une partie.
const int _kReplaySeconds = 90;

String _mmss(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

class _WinBurstState extends State<_WinBurst> with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  Timer? _auto;
  Timer? _cd;
  int _left = _kReplaySeconds;
  bool _replayBusy = false;
  bool _visible = true;
  bool _ready = true;
  Timer? _wait;
  late final List<List<double>> _bits; // x, vitesse, phase, taille, couleur, rotation

  @override
  void initState() {
    super.initState();
    final rnd = Random();
    _bits = [
      for (var i = 0; i < 70; i++)
        [rnd.nextDouble(), 0.5 + rnd.nextDouble() * 0.9, rnd.nextDouble() * 6.28, 6 + rnd.nextDouble() * 8,
          rnd.nextInt(5).toDouble(), rnd.nextDouble() * 6.28]
    ];
    _c = AnimationController(vsync: this, duration: const Duration(seconds: 4))..repeat();
    if (widget.revealDelayMs > 0) {
      _ready = false;
      _wait = Timer(Duration(milliseconds: widget.revealDelayMs), () {
        if (mounted) setState(() => _ready = true);
      });
    }
    if (widget.onReplay == null) {
      _auto = Timer(const Duration(seconds: 10), () {
        if (mounted) setState(() => _visible = false);
      });
    } else {
      _cd = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        if (_left > 0) setState(() => _left--);
      });
    }
  }

  Future<void> _doReplay() async {
    if (_replayBusy || _left <= 0 || widget.onReplay == null) return;
    setState(() => _replayBusy = true);
    try {
      await widget.onReplay!();
    } finally {
      if (mounted) setState(() => _replayBusy = false);
    }
  }

  @override
  void dispose() {
    _wait?.cancel();
    _auto?.cancel();
    _cd?.cancel();
    _c.dispose();
    super.dispose();
  }

  Widget _replaySection() {
    final low = widget.replayNeed > 0 && widget.balance != null && widget.balance! < widget.replayNeed;
    final over = _left <= 0;
    final canReplay = !low && !over && !_replayBusy;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Colors.white.withOpacity(0.95), borderRadius: BorderRadius.circular(16)),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(tr('Rejouer ?', 'Play again?'),
                style: const TextStyle(color: Color(0xFF1B1B1B), fontSize: 18, fontWeight: FontWeight.w900)),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: over ? const Color(0xFFB3261E) : (_left <= 15 ? const Color(0xFFEF6C00) : const Color(0xFF1E6BFF)),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text('⏱ ${_mmss(_left)}',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 14)),
          ),
        ]),
        const SizedBox(height: 8),
        for (final r in widget.rows)
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFFF4F6F8),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE0E4E8)),
            ),
            child: Row(children: [
              Expanded(
                child: Text(r.me ? tr('Vous', 'You') : r.name,
                    style: const TextStyle(color: Color(0xFF1B1B1B), fontSize: 15, fontWeight: FontWeight.w800)),
              ),
              Text(
                r.me ? (low ? tr('Solde insuffisant', 'Insufficient balance') : (over ? '—' : tr('Prêt', 'Ready'))) : (over ? '—' : '…'),
                style: TextStyle(
                  color: r.me && low ? const Color(0xFFB3261E) : const Color(0xFF6B7280),
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ]),
          ),
        if (widget.nextOpened && !over)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(tr('La manche suivante est lancée : rejoins-la !', 'The next round has started: join it!'),
                style: const TextStyle(color: Color(0xFF1B8A3A), fontWeight: FontWeight.w800, fontSize: 13)),
          ),
        if (low)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              tr('Il te faut ${_fcfa(widget.replayNeed)} pour rejouer. Recharge ton compte.',
                  'You need ${_fcfa(widget.replayNeed)} to play again. Top up your account.'),
              style: const TextStyle(color: Color(0xFFB3261E), fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ),
        if (over)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(tr('Temps écoulé : le délai pour rejouer est terminé.', 'Time is up: the replay window has closed.'),
                style: const TextStyle(color: Color(0xFFB3261E), fontSize: 12, fontWeight: FontWeight.w700)),
          ),
        SizedBox(
          width: double.infinity,
          height: 48,
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF1B8A3A),
              disabledBackgroundColor: const Color(0xFFB0B7BF),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: canReplay ? _doReplay : null,
            child: Text(
              _replayBusy
                  ? tr('Patiente…', 'Please wait…')
                  : (widget.nextOpened ? tr('Je rejoins', 'I join') : tr('Je rejoue', 'I play again')) +
                      (widget.replayNeed > 0 ? ' · ${_fcfa(widget.replayNeed)}' : ''),
              style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
            ),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          height: 48,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFD64545),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: widget.onBack,
            icon: const Icon(Icons.close),
            label: Text(tr('Je ne rejoue pas', "I'm not playing again"), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
          ),
        ),
        Center(
          child: TextButton(
            onPressed: () => setState(() => _visible = false),
            child: Text(tr('Voir la table', 'View the table'), style: const TextStyle(color: Color(0xFF6B7280))),
          ),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible || !_ready) return const SizedBox.shrink();
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onReplay == null ? () => setState(() => _visible = false) : null,
      child: Container(
        color: Colors.black.withOpacity(0.72),
        child: Stack(children: [
          if (!widget.lost)
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _c,
                  builder: (context, _) => CustomPaint(painter: _ConfettiPainter(_bits, _c.value)),
                ),
              ),
            ),
          Center(
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0.3, end: 1),
              duration: const Duration(milliseconds: 700),
              curve: Curves.elasticOut,
              builder: (context, v, child) => Transform.scale(scale: v, child: child),
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 28),
                padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(26),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: widget.lost
                        ? const [Color(0xFFB3261E), Color(0xFF5E100B)]
                        : const [Color(0xFF1B8A3A), Color(0xFF0B5A25)],
                  ),
                  border: Border.all(color: widget.lost ? Colors.white38 : _gold, width: 3),
                  boxShadow: [BoxShadow(color: (widget.lost ? Colors.black : _gold).withOpacity(0.45), blurRadius: 30, spreadRadius: 2)],
                ),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(widget.lost ? '😢' : '🏆', style: const TextStyle(fontSize: 58)),
                  const SizedBox(height: 4),
                  if (!widget.lost)
                    Text(tr('🎉 Félicitations ! 🎉', '🎉 Congratulations! 🎉'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: _goldSoft, fontSize: 18, fontWeight: FontWeight.w900)),
                  Text(widget.title,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900)),
                  if (widget.lost)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(tr('Réessayez, la prochaine sera la bonne !', 'Try again, the next one is yours!'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white70, fontSize: 14, fontWeight: FontWeight.w700)),
                    ),
                  if (widget.lost && widget.amount > 0) ...[
                    const SizedBox(height: 10),
                    Text(tr('Mise perdue', 'Stake lost'),
                        style: const TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w700)),
                    Text('− ${_fcfa(widget.amount)}',
                        style: const TextStyle(color: Colors.white, fontSize: 34, fontWeight: FontWeight.w900)),
                  ],
                  if (!widget.lost && widget.amount > 0) ...[
                    const SizedBox(height: 10),
                    Text(tr('Total des gains', 'Total winnings'),
                        style: const TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w700)),
                    TweenAnimationBuilder<double>(
                      tween: Tween<double>(begin: 0, end: widget.amount.toDouble()),
                      duration: const Duration(milliseconds: 2200),
                      curve: Curves.easeOutCubic,
                      builder: (context, v, _) => Text(_fcfa(v.round()),
                          style: const TextStyle(
                              color: _gold, fontSize: 40, fontWeight: FontWeight.w900, letterSpacing: 1)),
                    ),
                  ],
                  if (widget.balance != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(14)),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(tr('Nouveau solde', 'New balance'),
                            style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w700)),
                        Text(_fcfa(widget.balance!),
                            style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900)),
                      ]),
                    ),
                  ] else if (widget.subtitle.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(widget.subtitle,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white70, fontSize: 12)),
                  ],
                  const SizedBox(height: 14),
                  if (widget.onReplay == null)
                    Text(tr('Touche pour continuer', 'Tap to continue'),
                        style: const TextStyle(color: Colors.white54, fontSize: 12))
                  else
                    _replaySection(),
                ]),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.bits, this.t);

  final List<List<double>> bits;
  final double t;

  static const _colors = [Color(0xFFFFC21A), Color(0xFFE5262B), Color(0xFF22B14C), Color(0xFF1E6BFF), Color(0xFFFFFFFF)];

  @override
  void paint(Canvas canvas, Size size) {
    for (final b in bits) {
      final y = ((b[2] / 6.28 + t * b[1]) % 1.15) * (size.height + 40) - 30;
      final x = b[0] * size.width + sin(t * 6.28 * 2 + b[2]) * 18;
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(b[5] + t * 6.28 * 2 * b[1]);
      canvas.drawRect(
        Rect.fromCenter(center: Offset.zero, width: b[3], height: b[3] * 0.55),
        Paint()..color = _colors[b[4].toInt() % _colors.length],
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ConfettiPainter old) => old.t != t;
}

/// Cartes du milieu, classées dans l'ordre : la 1re est celle du dessus.
/// Main en éventail (comme une vraie main) : la carte choisie s'envole vers la table.
class _FanHand extends StatelessWidget {
  const _FanHand({
    required this.cards,
    required this.legal,
    required this.canPlay,
    required this.fly,
    required this.hidden,
    required this.onPlay,
    this.w = 80,
  });

  final List<_Card> cards;
  final Set<int> legal;
  final bool canPlay; // c'est mon tour et je peux jouer
  final int fly; // code de la carte en train de partir (-1 : aucune)
  final bool hidden;
  final void Function(_Card c) onPlay;
  final double w;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final n = cards.length;
      if (n == 0) return const SizedBox(height: 10);
      final avail = box.maxWidth.isFinite ? box.maxWidth : 320.0;
      var step = w * 0.7;
      if (n > 1 && w + (n - 1) * step > avail) step = (avail - w) / (n - 1);
      final total = w + (n - 1) * step;
      final h = w * 1.42;
      final mid = (n - 1) / 2;
      return SizedBox(
        width: avail,
        height: h + 34,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            for (var i = 0; i < n; i++)
              Positioned(
                left: (avail - total) / 2 + i * step,
                top: 22 + (i - mid).abs() * (i - mid).abs() * 1.6,
                child: _one(cards[i], (i - mid) * 0.075),
              ),
          ],
        ),
      );
    });
  }

  Widget _one(_Card c, double angle) {
    final ok = canPlay && legal.contains(c.code);
    final flying = fly == c.code;
    Widget card = _CardView(card: c, w: w, up: !hidden);
    if (!canPlay || legal.contains(c.code)) {
      // pleine opacité
    } else {
      card = Opacity(opacity: 0.4, child: card);
    }
    if (flying) {
      card = TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: 1),
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeIn,
        builder: (context, v, ch) => Opacity(
          opacity: (1 - v).clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, -150 * v),
            child: Transform.scale(scale: 1 + 0.25 * v, child: ch),
          ),
        ),
        child: card,
      );
    } else if (ok) {
      card = Transform.translate(offset: const Offset(0, -12), child: card);
    }
    return Transform.rotate(
      angle: angle,
      alignment: Alignment.bottomCenter,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: ok && !flying ? () => onPlay(c) : null,
        child: card,
      ),
    );
  }
}

class _MiddleStrip extends StatelessWidget {
  const _MiddleStrip({required this.cards, this.w = 56});

  final List<_Card> cards; // la 1re = dessus du paquet
  final double w;

  @override
  Widget build(BuildContext context) {
    if (cards.isEmpty) {
      return Text(tr('Plus de carte au milieu.', 'No more cards in the middle.'),
          style: const TextStyle(color: Colors.white54, fontSize: 12));
    }
    return Wrap(alignment: WrapAlignment.center, spacing: 5, runSpacing: 6, children: [
      for (var i = 0; i < cards.length; i++)
        Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            decoration: i == 0
                ? BoxDecoration(
                    borderRadius: BorderRadius.circular(w * 0.18),
                    boxShadow: const [BoxShadow(color: _gold, blurRadius: 10, spreadRadius: 1)],
                  )
                : null,
            // Les cartes s'ouvrent l'une après l'autre quand le milieu apparaît.
            child: _PopIn(
              key: ValueKey('mid-${cards[i].v}-${cards[i].suit}'),
              delayMs: i * 70,
              child: _CardView(card: cards[i], w: w),
            ),
          ),
          Text('${i + 1}',
              style: TextStyle(color: i == 0 ? _gold : Colors.white38, fontSize: 10, fontWeight: FontWeight.w800)),
        ]),
    ]);
  }
}

/// Sabot : boîte de distribution avec la pile de cartes et la fente de sortie.
class _Shoe extends StatelessWidget {
  const _Shoe({this.left});

  final int? left; // cartes restantes (null = pas de compteur)

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 92,
      height: 110,
      child: Stack(clipBehavior: Clip.none, children: [
        // corps du sabot
        Positioned(
          left: 0,
          top: 18,
          child: Container(
            width: 80,
            height: 84,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF3A2A1A), Color(0xFF14100B)],
              ),
              border: Border.all(color: _gold, width: 2),
              boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 12, offset: Offset(0, 6))],
            ),
          ),
        ),
        // pile de cartes dans le sabot
        for (var k = 3; k >= 0; k--)
          Positioned(
            left: 12 + k * 1.5,
            top: 4 + k * 1.2,
            child: const _CardView(card: null, up: false, w: 40),
          ),
        // lèvre avant + fente
        Positioned(
          left: 0,
          top: 44,
          child: Container(
            width: 80,
            height: 58,
            decoration: BoxDecoration(
              borderRadius: const BorderRadius.vertical(bottom: Radius.circular(14), top: Radius.circular(6)),
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF4A3622), Color(0xFF1B140D)],
              ),
              border: Border.all(color: _goldSoft, width: 1.2),
            ),
            alignment: Alignment.bottomCenter,
            padding: const EdgeInsets.only(bottom: 6),
            child: Container(
              width: 56,
              height: 5,
              decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(3)),
            ),
          ),
        ),
        if (left != null)
          Positioned(
            right: -2,
            top: 22,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(color: _gold, borderRadius: BorderRadius.circular(10)),
              child: Text('$left',
                  style: const TextStyle(color: Color(0xFF1A1200), fontSize: 11, fontWeight: FontWeight.w900)),
            ),
          ),
      ]),
    );
  }
}

// ----------------------------------------------------------------------
// Animation de distribution : les cartes sortent du sabot vers chaque joueur
// ----------------------------------------------------------------------

class _DealOverlay extends StatefulWidget {
  const _DealOverlay({
    required this.names,
    required this.batches,
    required this.labels,
    required this.onDone,
    this.sfx,
    this.grouped = false,
    this.deckSize = 0,
    this.fast = false,
    this.turbo = false,
  });

  /// Distribution très rapide (Tchek Games).
  final bool turbo;

  /// false : 1 carte par joueur à chaque tour de table (TIAH).
  /// true : chaque joueur reçoit d'un coup son lot de cartes (BOUBAYAH : 3 par 3, puis 2 par 2).
  final bool grouped;

  /// Nombre de cartes dans le sabot au départ (compteur affiché).
  final int deckSize;

  /// Distribution rapide (jeux à 7 s par carte).
  final bool fast;

  /// Joueurs, dans l'ordre de distribution.
  final List<String> names;

  /// Nombre de cartes données à chacun à chaque tour de table (ex. [2] ou [3, 2]).
  final List<int> batches;
  final List<String> labels;
  final VoidCallback onDone;
  final Sfx? sfx;

  @override
  State<_DealOverlay> createState() => _DealOverlayState();
}

class _DealOverlayState extends State<_DealOverlay> with SingleTickerProviderStateMixin {
  int get _gap => widget.turbo ? 75 : widget.fast ? 260 : 340; // ms entre deux cartes (distribution lente, on voit chaque carte)
  int get _fly => widget.turbo ? 320 : widget.fast ? 750 : 900; // durée d'un vol
  late final AnimationController _c;
  final List<List<int>> _deals = []; // [siège, lot]
  late final int _totalMs;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    for (var b = 0; b < widget.batches.length; b++) {
      if (widget.grouped) {
        for (var s = 0; s < widget.names.length; s++) {
          for (var r = 0; r < widget.batches[b]; r++) {
            _deals.add([s, b]);
          }
        }
      } else {
        for (var r = 0; r < widget.batches[b]; r++) {
          for (var s = 0; s < widget.names.length; s++) {
            _deals.add([s, b]);
          }
        }
      }
    }
    _totalMs = _deals.length * _gap + _fly + (widget.turbo ? 120 : 500);
    _c = AnimationController(vsync: this, duration: Duration(milliseconds: _totalMs))
      ..addStatusListener((st) {
        if (st == AnimationStatus.completed) _finish();
      })
      ..forward();
    for (var k = 0; k < _deals.length; k++) {
      Future<void>.delayed(Duration(milliseconds: k * _gap + 60), () {
        if (mounted && !_done) widget.sfx?.step();
      });
    }
  }

  void _finish() {
    if (_done) return;
    _done = true;
    widget.onDone();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.names.length;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _finish,
      child: Container(
        color: const Color(0xD9021A0E),
        child: AnimatedBuilder(animation: _c, builder: (context, _) => LayoutBuilder(builder: (context, box) {
          final w = box.maxWidth;
          final h = box.maxHeight;
          final center = Offset(w / 2, h * 0.44);
          final rx = w * 0.36;
          final ry = h * 0.27;
          Offset seatPos(int i) {
            final a = pi / 2 + 2 * pi * i / n;
            return Offset(center.dx + rx * cos(a), center.dy + ry * sin(a));
          }

          final elapsed = _c.value * _totalMs;
          final cur = (elapsed / _gap).floor().clamp(0, _deals.length - 1);
          final label = widget.labels[min(_deals[cur][1], widget.labels.length - 1)];
          final children = <Widget>[];
          // joueurs
          for (var i = 0; i < n; i++) {
            final p = seatPos(i);
            children.add(Positioned(
              left: p.dx - 40,
              top: p.dy - 34,
              width: 80,
              child: Column(children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: _seatColors[i % 6],
                  child: Text(widget.names[i].isEmpty ? '?' : widget.names[i].substring(0, 1).toUpperCase(),
                      style: const TextStyle(color: Color(0xFF1A1200), fontWeight: FontWeight.w900)),
                ),
                Text(widget.names[i],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
              ]),
            ));
          }
          // cartes en vol / arrivées (elles sortent de la fente du sabot)
          final slot = Offset(center.dx, center.dy + 36);
          final seatCount = List.filled(n, 0);
          var dealt = 0;
          final flying = <Widget>[];
          for (var k = 0; k < _deals.length; k++) {
            final seat = _deals[k][0];
            final m = seatCount[seat]++;
            final t = ((elapsed - k * _gap) / _fly).clamp(0.0, 1.0);
            if (t <= 0) continue;
            dealt++;
            final e = Curves.easeOutCubic.transform(t);
            final target = seatPos(seat) + Offset((m - 2) * 11.0, 46 + (m % 2) * 3.0);
            final pos = Offset.lerp(slot, target, e)!;
            flying.add(Positioned(
              left: pos.dx - 17,
              top: pos.dy - 24,
              child: Transform.rotate(
                angle: (1 - e) * (k.isEven ? 0.5 : -0.5),
                child: _CardView(card: null, up: false, w: 34),
              ),
            ));
          }
          // un petit recul du sabot à chaque carte tirée
          final phase = (elapsed % _gap) / _gap;
          final kick = dealt > 0 && dealt <= _deals.length ? (1 - phase).clamp(0.0, 1.0) * 3 : 0.0;
          children.add(Positioned(
            left: center.dx - 40 + kick,
            top: center.dy - 52,
            child: _Shoe(left: widget.deckSize > 0 ? max(0, widget.deckSize - dealt) : null),
          ));
          children.addAll(flying);
          children.add(Positioned(
            left: 0,
            right: 0,
            bottom: h * 0.08,
            child: Column(children: [
              Text(label,
                  style: const TextStyle(color: _goldSoft, fontSize: 20, fontWeight: FontWeight.w900, letterSpacing: 1)),
              const SizedBox(height: 4),
              Text(tr('Touche pour passer', 'Tap to skip'),
                  style: const TextStyle(color: Colors.white38, fontSize: 11)),
            ]),
          ));
          return Stack(children: children);
        })),
      ),
    );
  }
}

// ----------------------------------------------------------------------
// Pioche lente : les cartes sortent de la pioche une à une vers celui qui les prend
// ----------------------------------------------------------------------

class _DrawFlight extends StatefulWidget {
  const _DrawFlight({super.key, required this.jobs, required this.me, required this.order, required this.onDone, this.sfx, this.turbo = false});

  /// Pioche accélérée (Tchek Games).
  final bool turbo;

  /// [uid, nombre de cartes prises]
  final List<MapEntry<String, int>> jobs;
  final String me;

  /// Joueurs adverses, dans l'ordre d'affichage (haut de l'écran).
  final List<String> order;
  final VoidCallback onDone;
  final Sfx? sfx;

  @override
  State<_DrawFlight> createState() => _DrawFlightState();
}

class _DrawFlightState extends State<_DrawFlight> with SingleTickerProviderStateMixin {
  int get _gap => widget.turbo ? 90 : 340; // ms entre deux cartes
  int get _fly => widget.turbo ? 340 : 900; // durée d'un vol
  late final AnimationController _c;
  final List<String> _cards = []; // uid de chaque carte, dans l'ordre de pioche
  late final int _totalMs;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    for (final j in widget.jobs) {
      for (var i = 0; i < j.value.clamp(1, 12); i++) {
        _cards.add(j.key);
      }
    }
    _totalMs = _cards.length * _gap + _fly + (widget.turbo ? 40 : 150);
    _c = AnimationController(vsync: this, duration: Duration(milliseconds: _totalMs))
      ..addStatusListener((st) {
        if (st == AnimationStatus.completed && !_done) {
          _done = true;
          widget.onDone();
        }
      })
      ..forward();
    for (var k = 0; k < _cards.length; k++) {
      Future<void>.delayed(Duration(milliseconds: k * _gap + 40), () {
        if (mounted && !_done) widget.sfx?.step();
      });
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) => LayoutBuilder(builder: (context, box) {
          final w = box.maxWidth;
          final h = box.maxHeight;
          final start = Offset(w * 0.30, h * 0.44); // la pioche
          Offset target(String uid, int m) {
            if (uid == widget.me) return Offset(w * 0.5 + (m % 5 - 2) * 14.0, h * 0.86);
            final i = widget.order.indexOf(uid).clamp(0, 99);
            final cnt = widget.order.isEmpty ? 1 : widget.order.length;
            return Offset(w * (i + 1) / (cnt + 1), h * 0.17);
          }

          final elapsed = _c.value * _totalMs;
          final per = <String, int>{};
          final kids = <Widget>[];
          for (var k = 0; k < _cards.length; k++) {
            final uid = _cards[k];
            final m = per[uid] = (per[uid] ?? 0) + 1;
            final t = ((elapsed - k * _gap) / _fly).clamp(0.0, 1.0);
            if (t <= 0 || t >= 1) continue;
            final e = Curves.easeInOutCubic.transform(t);
            final pos = Offset.lerp(start, target(uid, m), e)!;
            kids.add(Positioned(
              left: pos.dx - 21,
              top: pos.dy - 30,
              child: Opacity(
                opacity: (1 - (t > 0.85 ? (t - 0.85) / 0.15 : 0.0)).clamp(0.0, 1.0),
                child: Transform.rotate(
                  angle: (1 - e) * (k.isEven ? 0.35 : -0.35),
                  child: _CardView(card: null, up: false, w: 42),
                ),
              ),
            ));
          }
          return Stack(children: kids);
        }),
      ),
    );
  }
}

// ----------------------------------------------------------------------
// Page « Cartes »
// ----------------------------------------------------------------------

class CartesPage extends StatelessWidget {
  const CartesPage({super.key});

  void _go(BuildContext c, Widget p) =>
      Navigator.of(c).push(MaterialPageRoute<void>(builder: (_) => p));

  Widget _card(String title, String sub, IconData icon, Color color, VoidCallback? onTap, {String? badge, String? info}) {
    final off = onTap == null;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: LinearGradient(
            colors: off
                ? [Colors.white.withOpacity(0.16), Colors.white.withOpacity(0.06)]
                : [color, Color.lerp(color, Colors.black, 0.28)!],
          ),
          border: Border.all(color: off ? Colors.white24 : Colors.white54, width: 2),
        ),
        child: Row(
          children: [
            Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withOpacity(0.2)),
              child: Icon(icon, color: Colors.white, size: 30),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(title,
                            style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900)),
                      ),
                      if (badge != null) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(color: _gold, borderRadius: BorderRadius.circular(8)),
                          child: Text(badge,
                              style: const TextStyle(
                                  color: Color(0xFF1A1200), fontSize: 9, fontWeight: FontWeight.w900)),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(sub, style: const TextStyle(color: Colors.white70, fontSize: 12)),
                ],
              ),
            ),
            if (info != null) GameInfoButton(gameKey: info),
            if (!off) const Icon(Icons.chevron_right, color: Colors.white),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: _felt,
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 12, 0),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: const Icon(Icons.arrow_back, color: Colors.white),
                    ),
                    Text(tr('Cartes', 'Cards'),
                        style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900)),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
                  children: [
                    Text('TIAH ET TCHEK GAMES',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: _goldSoft, fontWeight: FontWeight.w900, letterSpacing: 2, fontSize: 13)),
                    const SizedBox(height: 14),
                    _card('TIAH', tr('Atteins 21 sans dépasser · 2 à 6 joueurs', 'Reach 21 without going over · 2-6 players'),
                        Icons.style, const Color(0xFFE5262B),
                        () => _pushLoggedIn(context, (_) => const _CardModePage(game: 'tiah')), badge: tr('NOUVEAU', 'NEW'), info: 'tiah'),
                    const SizedBox(height: 14),
                    _card('BOUBAYAH', tr('Le plus gros total gagne · 2 à 6 joueurs', 'Highest total wins · 2-6 players'),
                        Icons.filter_5, const Color(0xFF7B1FA2),
                        () => _pushLoggedIn(context, (_) => const _CardModePage(game: 'boubayah')), badge: tr('NOUVEAU', 'NEW'), info: 'boubayah'),
                    const SizedBox(height: 14),
                    _card('FAP-FAP', tr('En ligne uniquement · plis et Corat · 2 à 4 joueurs', 'Online only · tricks and Corat · 2-4 players'),
                        Icons.style, const Color(0xFFEF6C00),
                        () => _pushLoggedIn(context, (_) => const _CardModePage(game: 'fapfap')), badge: tr('NOUVEAU', 'NEW'), info: 'fapfap'),
                    const SizedBox(height: 14),
                    _card('ANTI-COTE', tr('En ligne uniquement · cagnotte et Corat · 2 à 5 joueurs', 'Online only · jackpot and Corat · 2-5 players'),
                        Icons.casino, const Color(0xFF00897B),
                        () => _pushLoggedIn(context, (_) => const _CardModePage(game: 'anticote')), badge: tr('NOUVEAU', 'NEW'), info: 'anticote'),
                    const SizedBox(height: 14),
                    _card('TCHEK GAMES', tr('En ligne uniquement · défausse-toi de tes cartes · 2 à 4 joueurs', 'Online only · shed all your cards · 2-4 players'),
                        Icons.location_on, const Color(0xFF0277BD),
                        () => _pushLoggedIn(context, (_) => const _CardModePage(game: 'tchek')), badge: tr('NOUVEAU', 'NEW'), info: 'tchek'),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TchekPage extends StatelessWidget {
  const _TchekPage();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: _felt,
        child: SafeArea(
          child: Column(
            children: [
              Row(children: [
                IconButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.arrow_back, color: Colors.white),
                ),
                const Text('TCHEK GAMES',
                    style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900)),
              ]),
              Expanded(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.location_on, color: _gold, size: 64),
                        const SizedBox(height: 12),
                        Text(tr('Bientôt disponible', 'Coming soon'),
                            style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900)),
                        const SizedBox(height: 10),
                        Text(
                          tr('Jeu 100 % en ligne, avec vérification de position (GPS) : deux joueurs à moins de 100 m ne peuvent pas jouer ensemble.',
                              'Online-only game with GPS verification: two players within 100 m cannot play together.'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white70),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Choix du mode d'un jeu de cartes.
/// Entrée publique d'un jeu de cartes (tiah, boubayah, fapfap, anticote, tchek),
/// utilisée par les tuiles de l'accueil.
class CardGamePage extends StatelessWidget {
  const CardGamePage({super.key, required this.game});

  final String game;

  @override
  Widget build(BuildContext context) => _CardModePage(game: game);
}

class _CardModePage extends StatelessWidget {
  const _CardModePage({required this.game});

  final String game;

  @override
  Widget build(BuildContext context) {
    final localOk = game == 'tiah' || game == 'boubayah';
    final color = game == 'tiah'
        ? const Color(0xFFE5262B)
        : game == 'boubayah'
            ? const Color(0xFF7B1FA2)
            : game == 'fapfap'
                ? const Color(0xFFEF6C00)
                : game == 'anticote'
                    ? const Color(0xFF00897B)
                    : const Color(0xFF0277BD);
    return GameHubPage(
      title: _gameTitle(game),
      subtitle: localOk
          ? tr('Présentiel ou en ligne', 'Face to face or online')
          : tr('En ligne uniquement', 'Online only'),
      icon: game == 'anticote' ? Icons.casino : Icons.style,
      accent: color,
      infoKey: game,
      onPresentiel: localOk
          ? () => _pushLoggedIn(
                context,
                (_) => game == 'tiah' ? const TiahLocalPage() : const BoubayahLocalPage(),
              )
          : null,
      onOnline: (mode) => _pushLoggedIn(context, (_) => CardsOnlineHub(game: game, startMode: mode)),
      onTournois: () => _pushLoggedIn(context, (_) => const TournamentsScreen()),
      onJoin: (g) => _pushLoggedIn(context, (_) => CardsOnlineHub(game: game, joinId: g.id, joinStake: g.stake)),
      source: () async* {
        while (true) {
          try {
            final r = await Wallet.cardsList(game, light: true);
            final open = r['open'];
            yield [
              if (open is List)
                for (final x in open)
                  HubGame(
                    id: '${(x as Map)['id']}',
                    host: '${x['hostName'] ?? ''}',
                    stake: (x['stake'] as num?)?.toInt() ?? 0,
                    players: '${x['count'] ?? 1}/${x['maxPlayers'] ?? 2}',
                  ),
            ];
          } catch (_) {}
          await Future<void>.delayed(const Duration(seconds: 10));
        }
      },
    );
  }
}

// ----------------------------------------------------------------------
// Table : joueurs, comptes, mises (présentiel)
// ----------------------------------------------------------------------

class _Table {
  _Table({required this.game, required this.stake, required this.accounts, required this.names});

  final String game; // 'tiah' | 'boubayah'
  final int stake;
  final List<PlayerAccount?> accounts;
  final List<String> names;
  String? localId;
  bool settled = false;
  final List<String> betLog = []; // paris de la manche en cours

  int get n => names.length;
  bool get staked => stake > 0 && firebaseReady;

  /// Débite les mises d'une manche (partie payante).
  Future<void> begin() async {
    settled = false;
    localId = null;
    betLog.clear();
    if (!staked) return;
    final tokens = <String>[];
    for (final a in accounts) {
      if (a!.uid == FirebaseAuth.instance.currentUser?.uid) {
        tokens.add((await FirebaseAuth.instance.currentUser?.getIdToken(true)) ?? '');
      } else {
        tokens.add(a.idToken ?? '');
      }
    }
    localId = await Wallet.startLocalGame(stake: stake, tokens: tokens, names: names, game: game);
  }

  /// Verse la cagnotte. Égalité générale / à 2 : remboursement sans commission
  /// (géré par le serveur). Renvoie le jackpot éventuel.
  Future<int> settle(List<int> winSeats, {List<int>? scores, List<int>? fscores, bool corat = false}) async {
    final id = localId;
    if (id == null || settled || !staked) return 0;
    settled = true;
    try {
      final res = await Wallet.settleLocalFull(
        id,
        [for (final s in winSeats) accounts[s]!.uid],
        scores ?? [for (var i = 0; i < n; i++) winSeats.contains(i) ? 1 : 0],
        fscores: fscores,
        corat: corat,
      );
      return (res['jackpot'] as num?)?.toInt() ?? 0;
    } catch (_) {
      settled = false;
      rethrow;
    }
  }

  /// Jeton de connexion du joueur (le serveur vérifie que c'est bien lui).
  Future<String> tokenOf(int seat) async {
    final a = accounts[seat]!;
    if (a.uid == FirebaseAuth.instance.currentUser?.uid) {
      return (await FirebaseAuth.instance.currentUser?.getIdToken(true)) ?? '';
    }
    return a.idToken ?? '';
  }

  /// Gain de chaque gagnant, 0 si gratuit ; en cas d'égalité générale : remboursement.
  int payPerWinner(List<int> winSeats) {
    if (stake <= 0) return 0;
    if (winSeats.length == n) return stake; // remboursement
    return Wallet.prize(stake * n, local: true) ~/ winSeats.length;
  }
}

/// Paris en présentiel : Duel (TIAH, BOUBAYAH) et Défi Fétiche 13 (BOUBAYAH).
/// Possible avant la manche ou pendant, entre des joueurs qui n'ont pas encore ouvert leurs cartes.
Future<void> _showLocalBets(
  BuildContext context, {
  required _Table table,
  required Set<int> played,
  required bool boubayah,
}) {
  final seats = [for (var s = 0; s < table.n; s++) if (!played.contains(s)) s];
  String type = 'duel';
  int? pSeat = seats.isNotEmpty ? seats.first : null;
  int? oSeat = seats.length > 1 ? seats[1] : null;
  bool over = true;
  bool busy = false;
  final amountCtrl = TextEditingController(text: '${table.stake}');
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xFF062E1C),
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
      Future<void> submit() async {
        final amount = int.tryParse(amountCtrl.text.trim()) ?? 0;
        if (pSeat == null || oSeat == null || pSeat == oSeat) return;
        if (amount < Wallet.minStake) {
          ScaffoldMessenger.of(ctx).showSnackBar(
              SnackBar(content: Text(tr('Mise minimum : ${_fcfa(Wallet.minStake)}', 'Minimum: ${_fcfa(Wallet.minStake)}'))));
          return;
        }
        if (type == 'duel') {
          // Le parieur propose : chaque autre joueur reçoit une alerte devant lui.
          const pal = [Color(0xFFE53935), Color(0xFF22B14C), Color(0xFFFFC21A), Color(0xFF1F5BFF), Color(0xFFAB47BC), Color(0xFF00ACC1)];
          final prize = Wallet.prize(amount * 2, local: true);
          final acc = await askLocalBet(
            ctx,
            seats: [
              for (var s = 0; s < table.n; s++)
                AlertSeat(table.names[s], pal[s % pal.length], top: s < table.n ~/ 2),
            ],
            proposer: pSeat!,
            audience: [for (final s in seats) if (s != pSeat) s],
            title: 'Duel',
            lines: [
              boubayah
                  ? tr('Le plus gros score gagne', 'Highest score wins')
                  : tr('Le meilleur total gagne', 'Best total wins'),
              '${tr('Gain', 'Win')} : ${_fcfa(prize)} (${tr('commission', 'fee')} ${_fcfa(amount * 2 - prize)})',
              tr('Égalité : mises rendues', 'Tie: stakes refunded'),
            ],
            amount: amount,
          );
          if (acc == null || !ctx.mounted) return;
          oSeat = acc;
        }
        setS(() => busy = true);
        try {
          await Wallet.localBet(
            id: table.localId!,
            type: type,
            amount: amount,
            proposerToken: await table.tokenOf(pSeat!),
            opponentToken: await table.tokenOf(oSeat!),
            over7: over,
          );
          final pn = table.names[pSeat!];
          final on = table.names[oSeat!];
          table.betLog.add(type == 'duel'
              ? '$pn ⚔ $on · ${_fcfa(amount)}'
              : '$pn ${over ? tr('plus', 'over') : tr('moins', 'under')} ${tr('de', 'than')} 13 ${tr('contre', 'vs')} $on · ${_fcfa(amount)}');
          if (ctx.mounted) Navigator.of(ctx).pop();
        } catch (e) {
          if (ctx.mounted) {
            setS(() => busy = false);
            ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text(Wallet.errorText(e))));
          }
        }
      }

      Widget seatPicker(String label, int? value, void Function(int?) on, {int? exclude}) {
        return Row(children: [
          SizedBox(width: 100, child: Text(label, style: const TextStyle(color: Colors.white70))),
          Expanded(
            child: DropdownButton<int>(
              isExpanded: true,
              dropdownColor: const Color(0xFF0B4A2C),
              value: value,
              items: [
                for (final s in seats)
                  if (s != exclude)
                    DropdownMenuItem<int>(
                      value: s,
                      child: Text(table.names[s], style: const TextStyle(color: Colors.white)),
                    ),
              ],
              onChanged: busy ? null : (v) => setS(() => on(v)),
            ),
          ),
        ]);
      }

      return Padding(
        padding: EdgeInsets.fromLTRB(18, 16, 18, 16 + MediaQuery.of(ctx).viewInsets.bottom),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('Paris entre joueurs', 'Bets between players'),
                style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w900)),
            const SizedBox(height: 4),
            Text(
              tr('Possible tant que les joueurs concernés n\'ont pas ouvert leurs cartes. Les deux mises sont débitées tout de suite.',
                  'Possible until the players involved have opened their cards. Both stakes are charged right away.'),
              style: const TextStyle(color: Colors.white60, fontSize: 12),
            ),
            if (seats.length < 2)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  tr('Il faut au moins 2 joueurs qui n\'ont pas encore ouvert leurs cartes.',
                      'At least 2 players who have not opened their cards yet are needed.'),
                  style: const TextStyle(color: Color(0xFFFFCC80), fontWeight: FontWeight.w700),
                ),
              )
            else ...[
              const SizedBox(height: 10),
              Wrap(spacing: 8, children: [
                ChoiceChip(
                  label: Text(tr('Défier un adversaire', 'Challenge a rival')),
                  selected: type == 'duel',
                  selectedColor: _gold,
                  onSelected: (_) => setS(() => type = 'duel'),
                ),
                if (boubayah)
                  ChoiceChip(
                    label: Text(tr('Défi Fétiche (13)', 'Fetish challenge (13)')),
                    selected: type == 'fetiche',
                    selectedColor: _gold,
                    onSelected: (_) => setS(() => type = 'fetiche'),
                  ),
              ]),
              const SizedBox(height: 6),
              Text(
                type == 'duel'
                    ? tr(boubayah ? 'Le plus gros score gagne (MILLION bat tout). Égalité : mises rendues.' : 'Le meilleur total (21 max) gagne. Égalité : mises rendues.',
                        boubayah ? 'Highest score wins (MILLION beats all). Tie: stakes refunded.' : 'Best total (21 max) wins. Tie: stakes refunded.')
                    : tr('Le total BOUBAYAH du parieur est comparé à 13. MILLION compte 6 (donc « moins de 13 »). 13 pile : mises rendues.',
                        "The bettor's BOUBAYAH total is compared with 13. MILLION counts as 6 (so under 13). Exactly 13: stakes refunded."),
                style: const TextStyle(color: Colors.white60, fontSize: 12),
              ),
              const SizedBox(height: 8),
              seatPicker(tr('Parieur', 'Bettor'), pSeat, (v) {
                pSeat = v;
                if (oSeat == pSeat) oSeat = seats.firstWhere((s) => s != pSeat, orElse: () => seats.first);
              }),
              if (type != 'duel')
                seatPicker(tr('Adversaire', 'Opponent'), oSeat, (v) => oSeat = v, exclude: pSeat),
              if (type == 'fetiche')
                Row(children: [
                  SizedBox(width: 100, child: Text(tr('Le parieur dit', 'Bettor says'), style: const TextStyle(color: Colors.white70))),
                  ChoiceChip(
                    label: Text(tr('Plus de 13', 'Over 13')),
                    selected: over,
                    selectedColor: _gold,
                    onSelected: (_) => setS(() => over = true),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: Text(tr('Moins de 13', 'Under 13')),
                    selected: !over,
                    selectedColor: _gold,
                    onSelected: (_) => setS(() => over = false),
                  ),
                ]),
              const SizedBox(height: 8),
              TextField(
                controller: amountCtrl,
                keyboardType: TextInputType.number,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
                decoration: InputDecoration(
                  labelText: tr('Mise du pari (FCFA)', 'Bet amount (FCFA)'),
                  labelStyle: const TextStyle(color: Colors.white60),
                  filled: true,
                  fillColor: Colors.white.withOpacity(0.1),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFE5262B),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  onPressed: busy || pSeat == null || oSeat == null || pSeat == oSeat ? null : submit,
                  child: Text(busy ? tr('Mise en cours...', 'Placing...') : tr('Valider le pari', 'Place the bet'),
                      style: const TextStyle(fontWeight: FontWeight.w900)),
                ),
              ),
            ],
            if (table.betLog.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text(tr('Paris de cette manche', "This round's bets"),
                  style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w800)),
              for (final l in table.betLog)
                Padding(padding: const EdgeInsets.only(top: 4), child: Text(l, style: const TextStyle(color: Colors.white))),
            ],
          ]),
        ),
      );
    }),
  ).whenComplete(amountCtrl.dispose);
}

class _CardsSetup extends StatefulWidget {
  const _CardsSetup({required this.title, required this.game, required this.onStart});

  final String title;
  final String game;
  final Future<void> Function(_Table t) onStart;

  @override
  State<_CardsSetup> createState() => _CardsSetupState();
}

class _CardsSetupState extends State<_CardsSetup> {
  int _n = 2;
  int _stake = Wallet.minStake;
  bool _starting = false;
  final Map<int, PlayerAccount> _acc = {};
  final List<TextEditingController> _c = List.generate(6, (_) => TextEditingController());

  @override
  void initState() {
    super.initState();
    if (firebaseReady) {
      final u = FirebaseAuth.instance.currentUser;
      if (u != null) _loadHost(u);
    }
  }

  @override
  void dispose() {
    for (final c in _c) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadHost(User u) async {
    int bal = 0;
    String? token;
    try {
      bal = await Wallet.ensure(FirebaseFirestore.instance, u);
      token = await u.getIdToken();
    } catch (_) {}
    if (!mounted) return;
    final n = (u.displayName != null && u.displayName!.isNotEmpty) ? u.displayName! : (u.email ?? 'Joueur');
    setState(() {
      _acc[0] = PlayerAccount(idToken: token, uid: u.uid, name: n, email: u.email ?? '', balance: bal);
    });
  }

  void _snack(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _connect(int seat) async {
    final acc = await showPlayerLogin(
      context,
      colorName: tr('Joueur ${seat + 1}', 'Player ${seat + 1}'),
      color: _seatColors[seat],
    );
    if (acc == null || !mounted) return;
    if (_acc.entries.any((e) => e.key != seat && e.value.uid == acc.uid)) {
      _snack(tr('Ce compte joue déjà dans la partie.', 'This account is already in the game.'));
      return;
    }
    setState(() => _acc[seat] = acc);
  }

  bool get _paid => _stake > 0 && firebaseReady;

  String? get _broke {
    if (!_paid) return null;
    for (var s = 0; s < _n; s++) {
      final a = _acc[s];
      if (a != null && a.balance < _stake * (widget.game == 'fapfap' ? 2 : 1)) return a.name;
    }
    return null;
  }

  bool get _ready {
    if (_starting) return false;
    if (_stake == 0 || !firebaseReady) return true;
    if (_stake < Wallet.minStake) return false;
    for (var s = 0; s < _n; s++) {
      if (_acc[s] == null) return false;
    }
    return _broke == null;
  }

  Widget _row(int seat) {
    final acc = _acc[seat];
    final color = _seatColors[seat];
    Widget field;
    if (!_paid) {
      field = TextField(
        controller: _c[seat],
        maxLength: 14,
        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
        decoration: InputDecoration(
          counterText: '',
          isDense: true,
          hintText: tr('Joueur ${seat + 1}', 'Player ${seat + 1}'),
          hintStyle: const TextStyle(color: Colors.white54),
          filled: true,
          fillColor: Colors.white.withOpacity(0.12),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
        ),
      );
    } else if (acc != null) {
      field = Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: Colors.white.withOpacity(0.12),
          border: Border.all(color: color, width: 1.5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(acc.name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
            Text('💰 ${_fcfa(acc.balance)}', style: const TextStyle(color: _goldSoft, fontSize: 12)),
          ],
        ),
      );
    } else {
      field = OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          foregroundColor: Colors.white,
          side: BorderSide(color: color, width: 2),
          padding: const EdgeInsets.symmetric(vertical: 14),
        ),
        onPressed: () => _connect(seat),
        icon: const Icon(Icons.login),
        label: Text(tr('Joueur ${seat + 1} : se connecter', 'Player ${seat + 1}: sign in')),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          CircleAvatar(radius: 14, backgroundColor: color),
          const SizedBox(width: 12),
          Expanded(child: field),
          if (_paid && acc != null && seat != 0)
            IconButton(
              onPressed: () => setState(() => _acc.remove(seat)),
              icon: const Icon(Icons.logout, color: Colors.white70),
            ),
        ],
      ),
    );
  }

  Future<void> _start() async {
    final names = <String>[
      for (var i = 0; i < _n; i++)
        _paid
            ? _acc[i]!.name
            : (_c[i].text.trim().isNotEmpty ? _c[i].text.trim() : tr('Joueur ${i + 1}', 'Player ${i + 1}')),
    ];
    final t = _Table(
      game: widget.game,
      stake: firebaseReady ? _stake : 0,
      accounts: [for (var i = 0; i < _n; i++) _acc[i]],
      names: names,
    );
    setState(() => _starting = true);
    try {
      await t.begin();
    } catch (e) {
      if (mounted) {
        setState(() => _starting = false);
        _snack(Wallet.errorText(e));
      }
      return;
    }
    if (!mounted) return;
    setState(() => _starting = false);
    await widget.onStart(t);
  }

  @override
  Widget build(BuildContext context) {
    final broke = _broke;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        Row(children: [
          IconButton(
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.arrow_back, color: Colors.white),
          ),
          Expanded(
            child: Text(widget.title,
                style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900)),
          ),
        ]),
        const SizedBox(height: 6),
        Text(tr('Nombre de joueurs', 'Number of players'),
            style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          children: [
            for (var k = 2; k <= (widget.game == 'fapfap' ? 4 : 6); k++)
              ChoiceChip(
                label: Text('$k'),
                selected: _n == k,
                selectedColor: _gold,
                onSelected: (_) => setState(() => _n = k),
              ),
          ],
        ),
        const SizedBox(height: 14),
        if (firebaseReady) ...[
          Text(tr('Mise de chaque joueur (0 = partie gratuite)', "Each player's stake (0 = free game)"),
              style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          StakeField(stake: _stake, players: _n, local: true, onChanged: (v) => setState(() => _stake = v)),
        ],
        Text(
          _paid
              ? tr('Joueurs (chacun se connecte à son compte)', 'Players (each one signs in)')
              : tr('Joueurs', 'Players'),
          style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        for (var i = 0; i < _n; i++) _row(i),
        if (broke != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(tr('Solde insuffisant : $broke', 'Insufficient balance: $broke'),
                style: const TextStyle(color: Color(0xFFFF8A80), fontWeight: FontWeight.w700)),
          ),
        if (_paid && widget.game == 'fapfap')
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              tr('Chaque joueur bloque ${_fcfa(_stake * 2)} (2 × la mise). Victoire normale : chacun récupère sa mise et le vainqueur gagne les mises adverses. Corat : gain doublé, les perdants ne récupèrent rien.',
                  'Each player locks ${_fcfa(_stake * 2)} (2 × stake). Normal win: everyone gets one stake back and the winner takes the others. Corat: double win, losers get nothing back.'),
              style: const TextStyle(color: Color(0xFFFFE082), fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ),
        if (_paid)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              tr('Cagnotte ${_fcfa(_stake * _n)} · commission Ludo Prestige 7,5 %',
                  'Pot ${_fcfa(_stake * _n)} · Ludo Prestige fee 7.5 %'),
              style: const TextStyle(color: Color(0xFF7CFFB0), fontWeight: FontWeight.w800),
            ),
          ),
        SizedBox(
          height: 54,
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFE5262B),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            ),
            onPressed: _ready ? _start : null,
            child: Text(
              _starting
                  ? tr('Mise en cours...', 'Placing stakes...')
                  : (_stake <= 0 || !firebaseReady
                      ? tr('Lancer · partie gratuite', 'Start · free game')
                      : tr('Lancer · mise ${_fcfa(_stake)}', 'Start · stake ${_fcfa(_stake)}')),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
            ),
          ),
        ),
      ],
    );
  }
}

// ======================================================================
// TIAH — présentiel
// ======================================================================

class TiahLocalPage extends StatefulWidget {
  const TiahLocalPage({super.key});

  @override
  State<TiahLocalPage> createState() => _TiahLocalPageState();
}

class _TiahLocalPageState extends State<TiahLocalPage> {
  final Sfx _sfx = Sfx();
  _Table? _t;
  int _round = 0;

  // manche
  List<List<_Card>> _hands = [];
  List<_Card> _pile = [];
  List<int> _order = []; // ordre de passage (sièges)
  int _cur = 0; // index dans _order
  int _phase = 0; // 0 passer le téléphone, 1 cartes ouvertes, 2 résultat
  bool _dealing = false;
  bool _turnDone = false;
  bool _autoTaking = false; // les cartes du milieu partent toutes seules vers le joueur
  int _left = 30; // secondes restantes pour ouvrir ses cartes
  Timer? _timer;
  List<int> _winners = [];
  int _jackpot = 0;
  String? _settleError;
  final List<int> _wins = List.filled(6, 0);

  int get _n => _t!.n;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _t == null || _dealing || _phase != 0 || _autoTaking) return;
      if (_left > 0) setState(() => _left--);
      if (_left <= 0) _open();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  /// Joueurs qui ont déjà ouvert leurs cartes (pas de pari possible avec eux).
  Set<int> get _played {
    final s = <int>{};
    if (_phase == 2) return {for (var i = 0; i < _n; i++) i};
    for (var k = 0; k < _cur; k++) {
      s.add(_order[k]);
    }
    if (_phase == 1) s.add(_order[_cur]);
    return s;
  }

  int _total(List<_Card> h) => h.fold(0, (a, c) => a + c.v);

  /// TOUCX : deux as en main (22) ; bat tout, même 21.
  bool _toucx(List<_Card> h) => h.length == 2 && h.every((c) => c.v == 11);

  void _deal() {
    final deck = _newDeck(withAce: true);
    final n = _n;
    final start = _round % n; // le 1er joueur change à chaque manche (sens horaire)
    _hands = List.generate(n, (_) => <_Card>[]);
    for (var k = 0; k < 2 * n; k++) {
      _hands[(start + k) % n].add(deck.removeLast());
    }
    // 10 cartes ouvertes au milieu, visibles de tous avant que quiconque ouvre (la 1re = le dessus).
    final mid = <_Card>[for (var k = 0; k < 10 && deck.isNotEmpty; k++) deck.removeLast()];
    _pile = mid.reversed.toList();
    _order = [for (var k = 0; k < n; k++) (start + k) % n];
    _cur = 0;
    _phase = 0;
    _turnDone = false;
    _autoTaking = false;
    _left = 30;
    _winners = [];
    _jackpot = 0;
    _settleError = null;
    _dealing = true;
  }

  /// Le joueur ouvre ses cartes : les cartes du milieu qui lui conviennent partent toutes seules,
  /// dans l'ordre (la 1re d'abord), tant que son total ne dépasse pas 21.
  Future<void> _open() async {
    if (_phase != 0 || _autoTaking) return;
    final seat = _order[_cur];
    setState(() {
      _phase = 1;
      _turnDone = false;
      _autoTaking = true;
    });
    await Future<void>.delayed(const Duration(milliseconds: 700));
    while (mounted && _pile.isNotEmpty && _total(_hands[seat]) + _pile.last.v <= 21) {
      setState(() => _hands[seat].add(_pile.removeLast()));
      _sfx.cardDraw();
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    if (!mounted) return;
    if (_total(_hands[seat]) == 21 || _toucx(_hands[seat])) _sfx.win();
    setState(() {
      _autoTaking = false;
      _turnDone = true;
    });
  }

  Future<void> _next() async {
    if (_cur + 1 < _n) {
      setState(() {
        _cur++;
        _phase = 0;
        _turnDone = false;
        _left = 30;
      });
      return;
    }
    // Fin de manche
    final totals = [for (final h in _hands) _total(h)];
    var best = -1;
    for (final x in totals) {
      if (x <= 21 && x > best) best = x;
    }
    final tx = [for (var i = 0; i < _n; i++) if (_toucx(_hands[i])) i];
    final w = tx.isNotEmpty
        ? <int>[tx.first]
        : <int>[
            for (var i = 0; i < _n; i++)
              if (best < 0 || totals[i] == best) i,
          ];
    setState(() {
      _winners = w;
      _phase = 2;
      for (final s in w) {
        if (w.length < _n) _wins[s]++;
      }
    });
    try {
      final jp = await _t!.settle(w, scores: _scores());
      if (mounted && jp > 0) setState(() => _jackpot = jp);
    } catch (e) {
      if (mounted) setState(() => _settleError = Wallet.errorText(e));
    }
  }

  List<int> _scores() => [for (final h in _hands) _toucx(h) ? 100 : (_total(h) > 21 ? -1 : _total(h))];

  Future<void> _retrySettle() async {
    try {
      final jp = await _t!.settle(_winners, scores: _scores());
      if (mounted) {
        setState(() {
          _settleError = null;
          if (jp > 0) _jackpot = jp;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _settleError = Wallet.errorText(e));
    }
  }

  Future<void> _rematch() async {
    try {
      await _t!.begin();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(Wallet.errorText(e))));
      setState(() => _t = null);
      return;
    }
    setState(() {
      _round++;
      _deal();
    });
  }

  Widget _scaffold(Widget child) => Scaffold(
        body: Stack(children: [
          Container(
            width: double.infinity,
            height: double.infinity,
            decoration: _felt,
            child: SafeArea(child: child),
          ),
          if (_phase == 2 && !_dealing && _t != null && _winners.isNotEmpty && _winners.length < _n)
            Positioned.fill(
              child: _WinBurst(
                revealDelayMs: _kRevealMs,
                key: ValueKey('burst-$_round'),
                title: _winners.length == 1
                    ? tr('${_t!.names[_winners.first]} gagne !', '${_t!.names[_winners.first]} wins!')
                    : tr('Manche gagnée !', 'Round won!'),
                amount: _t!.staked ? _t!.payPerWinner(_winners) * _winners.length : 0,
              ),
            ),
          if (_dealing && _t != null)
            Positioned.fill(
              child: _DealOverlay(
                names: [for (final s in _order) _t!.names[s]],
                batches: const [2],
                deckSize: 35,
                labels: [tr('Distribution… une carte à la fois', 'Dealing… one card at a time')],
                sfx: _sfx,
                onDone: () {
                  if (mounted) setState(() => _dealing = false);
                },
              ),
            ),
        ]),
      );

  Widget _topBar() => Row(children: [
        IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back, color: Colors.white),
        ),
        Expanded(
          child: Text(
            'TIAH · ${tr('manche', 'round')} ${_round + 1}${_t!.staked ? ' · ${_fcfa(_t!.stake)}' : ''}',
            style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900),
          ),
        ),
        if (_t!.staked && _phase != 2 && !_autoTaking)
          TextButton.icon(
            onPressed: () => _showLocalBets(context, table: _t!, played: _played, boubayah: false),
            icon: const Icon(Icons.casino, color: _goldSoft, size: 18),
            label: Text(tr('Paris', 'Bets'), style: const TextStyle(color: _goldSoft, fontWeight: FontWeight.w800)),
          ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(14)),
          child: Row(children: [
            const Icon(Icons.layers, color: _goldSoft, size: 16),
            const SizedBox(width: 4),
            Text('${_pile.length}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
          ]),
        ),
        const SizedBox(width: 8),
      ]);

  @override
  Widget build(BuildContext context) {
    if (_t == null) {
      return _scaffold(_CardsSetup(
        title: 'TIAH · ${tr('présentiel', 'face to face')}',
        game: 'tiah',
        onStart: (t) async {
          setState(() {
            _t = t;
            _round = 0;
            _deal();
          });
        },
      ));
    }
    if (_phase == 2) return _scaffold(_results());
    final seat = _order[_cur];
    final name = _t!.names[seat];
    if (_phase == 0) {
      return _scaffold(Column(children: [
        _topBar(),
        Expanded(
          child: Center(
            child: SingleChildScrollView(
             child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    margin: const EdgeInsets.only(bottom: 16),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(16)),
                    child: Column(children: [
                      Text(tr('10 cartes ouvertes au milieu (dans l\'ordre)', '10 open cards in the middle (in order)'),
                          style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700, fontSize: 12)),
                      const SizedBox(height: 8),
                      _MiddleStrip(cards: _pile.reversed.toList(), w: 34),
                    ]),
                  ),
                  CircleAvatar(radius: 38, backgroundColor: _seatColors[seat],
                      child: Text((name.isEmpty ? '?' : name.substring(0, 1).toUpperCase()),
                          style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w900, color: Color(0xFF1A1200)))),
                  const SizedBox(height: 14),
                  Text(tr('Au tour de', 'Next up'),
                      style: const TextStyle(color: Colors.white70, fontSize: 14)),
                  Text(name,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 8),
                  Text(
                    tr('Passe-lui le téléphone : personne d\'autre ne doit voir ses cartes.',
                        'Hand over the phone: nobody else should see these cards.'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white70),
                  ),
                  const SizedBox(height: 22),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (var i = 0; i < _n; i++)
                        Chip(
                          visualDensity: VisualDensity.compact,
                          backgroundColor: i == seat ? _gold : Colors.white24,
                          label: Text(_t!.names[_order[i]],
                              style: TextStyle(
                                  color: i == _cur ? const Color(0xFF1A1200) : Colors.white70, fontSize: 11)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text('⏱ $_left s',
                      style: TextStyle(
                          color: _left <= 10 ? const Color(0xFFFF8A80) : _goldSoft,
                          fontSize: 22,
                          fontWeight: FontWeight.w900)),
                  Text(tr('À 0, tes cartes s\'ouvrent toutes seules.', 'At 0 your cards open by themselves.'),
                      style: const TextStyle(color: Colors.white54, fontSize: 11)),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    height: 56,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFE5262B),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                      ),
                      onPressed: _open,
                      child: Text(tr('Ouvrir mes cartes', 'Open my cards'),
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                    ),
                  ),
                ],
              ),
             ),
            ),
          ),
        ),
      ]));
    }
    // phase 1 : cartes ouvertes + cartes du milieu à taper
    final hand = _hands[seat];
    final total = _total(hand);
    final tx = _toucx(hand);
    final bust = total > 21 && !tx;
    return _scaffold(Column(children: [
      _topBar(),
      Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text(name, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900)),
      ),
      Expanded(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
          children: [
            Center(
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var i = 0; i < hand.length; i++)
                    _PopIn(
                      key: ValueKey('$seat-${hand[i].v}-${hand[i].suit}'),
                      delayMs: i >= 2 ? 0 : i * 250,
                      child: _CardView(card: hand[i], w: 56),
                    ),
                ],
              ),
            ),
            Center(
              child: Text('$total',
                  style: TextStyle(
                      color: total == 21 || tx ? _gold : (bust ? const Color(0xFFFF8A80) : Colors.white),
                      fontSize: 54,
                      fontWeight: FontWeight.w900)),
            ),
            if (total == 21)
              const Center(
                child: Text('TIAH !',
                    style: TextStyle(color: _gold, fontSize: 30, fontWeight: FontWeight.w900, letterSpacing: 4)),
              ),
            if (tx)
              const Center(
                child: Text('TOUCX !',
                    style: TextStyle(color: _gold, fontSize: 32, fontWeight: FontWeight.w900, letterSpacing: 4)),
              ),
            if (tx)
              Center(
                child: Text(tr('Deux as : tu gagnes la manche, rien ne bat TOUCX.', 'Two aces: you win the round, nothing beats TOUCX.'),
                    textAlign: TextAlign.center, style: const TextStyle(color: _goldSoft, fontWeight: FontWeight.w700)),
              ),
            if (bust)
              Center(
                child: Text(tr('Plus de 21 : pas de score', 'Over 21: no score'),
                    style: const TextStyle(color: Color(0xFFFF8A80), fontWeight: FontWeight.w800)),
              ),
            const SizedBox(height: 8),
            Text(
              _autoTaking
                  ? tr('Les cartes du milieu qui te conviennent arrivent, dans l\'ordre…',
                      'Matching middle cards are coming to you, in order…')
                  : (_turnDone
                      ? tr('Ton score est affiché. Passe le téléphone au suivant.',
                          'Your score is shown. Pass the phone on.')
                      : ''),
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 10),
            Text(tr('10 cartes ouvertes au milieu (dans l\'ordre)', '10 open cards in the middle (in order)'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white54, fontSize: 12)),
            const SizedBox(height: 6),
            _MiddleStrip(cards: _pile.reversed.toList(), w: 36),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: SizedBox(
          width: double.infinity,
          height: 54,
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF22B14C),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            ),
            onPressed: _turnDone ? _next : null,
            child: Text(
              _cur + 1 < _n
                  ? tr('Joueur suivant · passer le téléphone', 'Next player · pass the phone')
                  : tr('Voir le résultat de la manche', 'See the round result'),
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
            ),
          ),
        ),
      ),
    ]));
  }

  Widget _results() {
    final t = _t!;
    final totals = [for (final h in _hands) _total(h)];
    final idx = List<int>.generate(_n, (i) => i)
      ..sort((a, b) {
        final ta = _toucx(_hands[a]) ? 100 : (totals[a] > 21 ? -1 : totals[a]);
        final tb = _toucx(_hands[b]) ? 100 : (totals[b] > 21 ? -1 : totals[b]);
        return tb.compareTo(ta);
      });
    final pay = t.payPerWinner(_winners);
    final refund = _winners.length == _n;
    return Column(children: [
      _topBar(),
      Expanded(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), color: const Color(0xFF1B8A3A)),
              child: Column(children: [
                Text(
                  refund
                      ? tr('Égalité générale', 'General tie')
                      : (_winners.length == 1
                          ? tr('${t.names[_winners.first]} gagne !', '${t.names[_winners.first]} wins!')
                          : tr('Victoire partagée : ${_winners.map((s) => t.names[s]).join(', ')}',
                              'Shared win: ${_winners.map((s) => t.names[s]).join(', ')}')),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900),
                ),
                if (t.staked)
                  Text(
                    refund
                        ? tr('Chaque joueur récupère sa mise (${_fcfa(t.stake)}), sans commission.',
                            'Everyone gets their stake back (${_fcfa(t.stake)}), no fee.')
                        : tr('+ ${_fcfa(pay)} par gagnant (commission Ludo Prestige 7,5 % déduite)',
                            '+ ${_fcfa(pay)} per winner (7.5 % Katika fee deducted)'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                  ),
                if (_jackpot > 0)
                  Text(tr('🎰 Jackpot : ${_fcfa(_jackpot)} !', '🎰 Jackpot: ${_fcfa(_jackpot)}!'),
                      style: const TextStyle(color: _goldSoft, fontWeight: FontWeight.w900)),
              ]),
            ),
            if (_settleError != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(children: [
                  Expanded(
                    child: Text(_settleError!, style: const TextStyle(color: Color(0xFFFF8A80))),
                  ),
                  TextButton(onPressed: _retrySettle, child: Text(tr('Réessayer', 'Retry'))),
                ]),
              ),
            const SizedBox(height: 12),
            for (var r = 0; r < idx.length; r++) _resultRow(idx[r], r, totals),
            if (_remainingPileNote() != null) _remainingPileNote()!,
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
        child: Column(children: [
          SizedBox(
            width: double.infinity,
            height: 52,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFE5262B),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              ),
              onPressed: _settleError != null ? null : _rematch,
              child: Text(
                t.staked
                    ? tr('Manche suivante · mise ${_fcfa(t.stake)}', 'Next round · stake ${_fcfa(t.stake)}')
                    : tr('Manche suivante', 'Next round'),
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
              ),
            ),
          ),
          TextButton(
            onPressed: () => setState(() => _t = null),
            child: Text(tr('Changer la mise ou les joueurs', 'Change stake or players'),
                style: const TextStyle(color: Colors.white70)),
          ),
        ]),
      ),
    ]);
  }

  Widget? _remainingPileNote() => null;

  Widget _resultRow(int seat, int rank, List<int> totals) {
    final t = _t!;
    final win = _winners.contains(seat) && _winners.length < _n;
    final tx = _toucx(_hands[seat]);
    final bust = totals[seat] > 21 && !tx;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: win ? const Color(0x2E7CFFB0) : Colors.white.withOpacity(0.1),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: win ? const Color(0xFF7CFFB0) : Colors.white24, width: 1.5),
      ),
      child: Row(children: [
        CircleAvatar(radius: 14, backgroundColor: _seatColors[seat],
            child: Text('${rank + 1}', style: const TextStyle(color: Color(0xFF1A1200), fontWeight: FontWeight.w900))),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${t.names[seat]}${_wins[seat] > 0 ? '  🏆${_wins[seat]}' : ''}',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Wrap(spacing: 3, children: [for (final c in _hands[seat]) _CardView(card: c, w: 26)]),
          ]),
        ),
        Column(children: [
          Text('${totals[seat]}',
              style: TextStyle(
                  color: totals[seat] == 21 || tx ? _gold : (bust ? const Color(0xFFFF8A80) : Colors.white),
                  fontSize: 26,
                  fontWeight: FontWeight.w900)),
          if (tx) const Text('TOUCX', style: TextStyle(color: _gold, fontWeight: FontWeight.w900, fontSize: 11)),
          if (totals[seat] == 21)
            const Text('TIAH', style: TextStyle(color: _gold, fontWeight: FontWeight.w900, fontSize: 11)),
          if (bust) Text(tr('dépasse', 'bust'), style: const TextStyle(color: Color(0xFFFF8A80), fontSize: 11)),
        ]),
      ]),
    );
  }
}

// ======================================================================
// BOUBAYAH — présentiel
// ======================================================================

class BoubayahLocalPage extends StatefulWidget {
  const BoubayahLocalPage({super.key});

  @override
  State<BoubayahLocalPage> createState() => _BoubayahLocalPageState();
}

class _BoubayahLocalPageState extends State<BoubayahLocalPage> {
  final Sfx _sfx = Sfx();
  _Table? _t;
  int _round = 0;
  int _dealer = 0;

  List<List<_Card>> _plain = []; // 3 cartes ordinaires
  List<List<_Card>> _bouba = []; // 2 cartes BOUBAYAH
  final List<int> _revealed = []; // ordre de révélation (sièges)
  final Set<int> _peek = {};
  bool _over = false;
  List<int> _winners = [];
  bool _fomekou = false;
  int _nextDealer = 0;
  int _jackpot = 0;
  String? _settleError;
  final List<int> _wins = List.filled(6, 0);
  final List<String> _history = [];
  bool _dealing = false;
  int _left = 30; // secondes pour ouvrir son BOUBAYAH
  int _leftSeat = -1;
  Timer? _timer;

  int get _n => _t!.n;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _t == null || _dealing || _over) return;
      final s = _toReveal;
      if (s < 0) return;
      if (s != _leftSeat) {
        setState(() {
          _leftSeat = s;
          _left = 30;
        });
        return;
      }
      if (_left > 0) setState(() => _left--);
      if (_left <= 0) _reveal(s);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  List<int> _scores() => [for (var s = 0; s < _n; s++) _isFomekou(s) ? 100 : _total(s)];
  List<int> _fscores() => [for (var s = 0; s < _n; s++) _isFomekou(s) ? 6 : _total(s)];

  int _total(int s) => _bouba[s][0].v + _bouba[s][1].v;
  bool _isFomekou(int s) => _bouba[s][0].v == 3 && _bouba[s][1].v == 3;

  /// Ordre de révélation : à partir du joueur qui suit le distributeur.
  int get _toReveal {
    final order = [for (var k = 1; k <= _n; k++) (_dealer + k) % _n];
    for (final s in order) {
      if (!_revealed.contains(s)) return s;
    }
    return -1;
  }

  void _deal() {
    final deck = _newDeck(withAce: false); // 32 cartes : 3 à 10, 4 couleurs
    final n = _n;
    // 1re distribution : 3 cartes ordinaires ; 2e : 2 cartes BOUBAYAH
    _plain = List.generate(n, (_) => <_Card>[]);
    _bouba = List.generate(n, (_) => <_Card>[]);
    for (var k = 0; k < 3; k++) {
      for (var i = 0; i < n; i++) {
        _plain[(_dealer + 1 + i) % n].add(deck.removeLast());
      }
    }
    for (var k = 0; k < 2; k++) {
      for (var i = 0; i < n; i++) {
        _bouba[(_dealer + 1 + i) % n].add(deck.removeLast());
      }
    }
    _dealing = true;
    _left = 30;
    _leftSeat = -1;
    _revealed.clear();
    _peek.clear();
    _over = false;
    _winners = [];
    _fomekou = false;
    _jackpot = 0;
    _settleError = null;
  }

  Future<void> _reveal(int seat) async {
    if (_revealed.contains(seat) || _over) return;
    setState(() {
      _revealed.add(seat);
      _left = 30;
      _leftSeat = -1;
    });
    _sfx.cardPlay();
    if (_isFomekou(seat)) _sfx.win();
    if (_revealed.length < _n) return;
    // Le résultat du dernier joueur reste visible quelques secondes avant
    // l'annonce du vainqueur.
    await Future<void>.delayed(const Duration(milliseconds: 1800));
    if (!mounted || _over) return;
    // Calcul du résultat
    final fom = [for (final s in _revealed) if (_isFomekou(s)) s]; // dans l'ordre de révélation
    List<int> w;
    int nd;
    if (fom.isNotEmpty) {
      w = fom;
      nd = fom.first;
    } else {
      var best = 0;
      for (var s = 0; s < _n; s++) {
        if (_total(s) > best) best = _total(s);
      }
      w = [for (final s in _revealed) if (_total(s) == best) s];
      nd = w.first;
    }
    setState(() {
      _over = true;
      _fomekou = fom.isNotEmpty;
      _winners = w;
      _nextDealer = nd;
      if (w.length < _n) {
        for (final s in w) {
          _wins[s]++;
        }
      }
      _history.insert(
          0,
          '${tr('Manche', 'Round')} ${_round + 1} : ${w.map((s) => _t!.names[s]).join(', ')}'
          '${_fomekou ? ' (MILLION)' : ' (${_total(w.first)})'}');
    });
    try {
      final jp = await _t!.settle(w, scores: _scores(), fscores: _fscores());
      if (mounted && jp > 0) setState(() => _jackpot = jp);
    } catch (e) {
      if (mounted) setState(() => _settleError = Wallet.errorText(e));
    }
  }

  Future<void> _retrySettle() async {
    try {
      final jp = await _t!.settle(_winners, scores: _scores(), fscores: _fscores());
      if (mounted) {
        setState(() {
          _settleError = null;
          if (jp > 0) _jackpot = jp;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _settleError = Wallet.errorText(e));
    }
  }

  Future<void> _nextRound() async {
    try {
      await _t!.begin();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(Wallet.errorText(e))));
      setState(() => _t = null);
      return;
    }
    setState(() {
      _round++;
      _dealer = _nextDealer; // le gagnant devient distributeur
      _deal();
    });
  }

  Widget _seatTile(int seat) {
    final t = _t!;
    final open = _revealed.contains(seat);
    final mine = _toReveal == seat && !_over;
    final win = _over && _winners.contains(seat) && _winners.length < _n;
    final peek = _peek.contains(seat);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: win ? const Color(0x2E7CFFB0) : Colors.white.withOpacity(0.1),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
            color: win ? const Color(0xFF7CFFB0) : (mine ? _gold : Colors.white24), width: mine || win ? 2 : 1.2),
      ),
      child: Column(children: [
        Row(children: [
          CircleAvatar(radius: 12, backgroundColor: _seatColors[seat]),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${t.names[seat]}${seat == _dealer ? '  🃏' : ''}${_wins[seat] > 0 ? '  🏆${_wins[seat]}' : ''}',
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
            ),
          ),
          if (mine && !_dealing)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Text('⏱ $_left s',
                  style: TextStyle(
                      color: _left <= 10 ? const Color(0xFFFF8A80) : _goldSoft,
                      fontWeight: FontWeight.w900)),
            ),
          if (open)
            Text('${_total(seat)}',
                style: TextStyle(
                    color: _isFomekou(seat) ? _gold : Colors.white, fontSize: 24, fontWeight: FontWeight.w900)),
        ]),
        const SizedBox(height: 8),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          GestureDetector(
            onTap: () => setState(() => peek ? _peek.remove(seat) : _peek.add(seat)),
            child: Row(children: [
              for (final c in _plain[seat])
                Padding(padding: const EdgeInsets.only(right: 3), child: _CardView(card: c, up: peek || _over, w: 28)),
            ]),
          ),
          const Spacer(),
          for (final c in _bouba[seat])
            Padding(padding: const EdgeInsets.only(left: 6), child: _CardView(card: c, up: open, w: 52)),
        ]),
        if (open && _isFomekou(seat))
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text('MILLION !',
                style: TextStyle(color: _gold, fontWeight: FontWeight.w900, letterSpacing: 3, fontSize: 18)),
          ),
        if (mine)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: SizedBox(
              width: double.infinity,
              height: 44,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF7B1FA2),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: () => _reveal(seat),
                child: Text(tr('OUVRIR MON BOUBAYAH', 'OPEN MY BOUBAYAH'),
                    style: const TextStyle(fontWeight: FontWeight.w900)),
              ),
            ),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget wrap(Widget c) => Scaffold(
          body: Stack(children: [
            Container(
              width: double.infinity,
              height: double.infinity,
              decoration: _felt,
              child: SafeArea(child: c),
            ),
            if (_over && !_dealing && _t != null && _winners.isNotEmpty && _winners.length < _n)
              Positioned.fill(
                child: _WinBurst(
                  revealDelayMs: _kRevealMs,
                  key: ValueKey('burst-$_round'),
                  title: _winners.length == 1
                      ? tr('${_t!.names[_winners.first]} gagne !', '${_t!.names[_winners.first]} wins!')
                      : tr('Manche gagnée !', 'Round won!'),
                  amount: _t!.staked ? _t!.payPerWinner(_winners) * _winners.length : 0,
                ),
              ),
            if (_dealing && _t != null)
              Positioned.fill(
                child: _DealOverlay(
                  names: [for (var k = 1; k <= _n; k++) _t!.names[(_dealer + k) % _n]],
                  batches: const [3, 2],
                  grouped: true,
                  deckSize: 32,
                  labels: [tr('Cartes ordinaires · 3 par 3', 'Ordinary cards · 3 by 3'), tr('Cartes BOUBAYAH · 2 par 2', 'BOUBAYAH cards · 2 by 2')],
                  sfx: _sfx,
                  onDone: () {
                    if (mounted) setState(() => _dealing = false);
                  },
                ),
              ),
          ]),
        );
    if (_t == null) {
      return wrap(_CardsSetup(
        title: 'BOUBAYAH · ${tr('présentiel', 'face to face')}',
        game: 'boubayah',
        onStart: (t) async {
          setState(() {
            _t = t;
            _round = 0;
            _dealer = 0;
            _wins.fillRange(0, 6, 0);
            _history.clear();
            _deal();
          });
        },
      ));
    }
    final t = _t!;
    final pay = t.payPerWinner(_winners);
    final refund = _over && _winners.length == _n;
    return wrap(Column(children: [
      Row(children: [
        IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back, color: Colors.white),
        ),
        Expanded(
          child: Text(
            'BOUBAYAH · ${tr('manche', 'round')} ${_round + 1}${t.staked ? ' · ${_fcfa(t.stake)}' : ''}',
            style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900),
          ),
        ),
        if (t.staked && !_over && !_dealing)
          TextButton.icon(
            onPressed: () =>
                _showLocalBets(context, table: t, played: _revealed.toSet(), boubayah: true),
            icon: const Icon(Icons.casino, color: _goldSoft, size: 18),
            label: Text(tr('Paris', 'Bets'), style: const TextStyle(color: _goldSoft, fontWeight: FontWeight.w800)),
          ),
      ]),
      Expanded(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                _over
                    ? ''
                    : tr('🃏 Distributeur : ${t.names[_dealer]} · touche les petites cartes pour les voir',
                        '🃏 Dealer: ${t.names[_dealer]} · tap the small cards to peek'),
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
            ),
            if (_over)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), color: const Color(0xFF1B8A3A)),
                child: Column(children: [
                  if (_fomekou)
                    const Text('MILLION !',
                        style: TextStyle(color: _gold, fontSize: 26, fontWeight: FontWeight.w900, letterSpacing: 4)),
                  Text(
                    refund
                        ? tr('Égalité générale', 'General tie')
                        : (_winners.length == 1
                            ? tr('${t.names[_winners.first]} gagne !', '${t.names[_winners.first]} wins!')
                            : tr('Victoire partagée : ${_winners.map((s) => t.names[s]).join(', ')}',
                                'Shared win: ${_winners.map((s) => t.names[s]).join(', ')}')),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w900),
                  ),
                  if (t.staked)
                    Text(
                      refund
                          ? tr('Chaque joueur récupère sa mise, sans commission.',
                              'Everyone gets their stake back, no fee.')
                          : tr('+ ${_fcfa(pay)} par gagnant (commission 7,5 % déduite)',
                              '+ ${_fcfa(pay)} per winner (7.5 % fee deducted)'),
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                    ),
                  Text(tr('Prochain distributeur : ${t.names[_nextDealer]}', 'Next dealer: ${t.names[_nextDealer]}'),
                      style: const TextStyle(color: _goldSoft, fontWeight: FontWeight.w800)),
                  if (_jackpot > 0)
                    Text(tr('🎰 Jackpot : ${_fcfa(_jackpot)} !', '🎰 Jackpot: ${_fcfa(_jackpot)}!'),
                        style: const TextStyle(color: _goldSoft, fontWeight: FontWeight.w900)),
                ]),
              ),
            if (_settleError != null)
              Row(children: [
                Expanded(child: Text(_settleError!, style: const TextStyle(color: Color(0xFFFF8A80)))),
                TextButton(onPressed: _retrySettle, child: Text(tr('Réessayer', 'Retry'))),
              ]),
            for (var k = 1; k <= _n; k++) _seatTile((_dealer + k) % _n),
            if (_history.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(tr('Historique', 'History'),
                  style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
              for (final h in _history.take(8))
                Text(h, style: const TextStyle(color: Colors.white60, fontSize: 12)),
            ],
          ],
        ),
      ),
      if (_over)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Column(children: [
            SizedBox(
              width: double.infinity,
              height: 52,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF7B1FA2),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                ),
                onPressed: _settleError != null ? null : _nextRound,
                child: Text(
                  tr('${t.names[_nextDealer]} distribue la manche suivante${t.staked ? ' · ${_fcfa(t.stake)}' : ''}',
                      '${t.names[_nextDealer]} deals the next round${t.staked ? ' · ${_fcfa(t.stake)}' : ''}'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
                ),
              ),
            ),
            TextButton(
              onPressed: () => setState(() => _t = null),
              child: Text(tr('Changer la mise ou les joueurs', 'Change stake or players'),
                  style: const TextStyle(color: Colors.white70)),
            ),
          ]),
        ),
    ]));
  }
}


// ======================================================================
// En ligne : salon (liste des salles) et salle de jeu
// ======================================================================

_Card _decode(int c) => _Card(c ~/ 4, c % 4);

List<_Card> _cardsOf(dynamic l) =>
    l is List ? [for (final x in l) _decode((x as num).toInt())] : <_Card>[];

String? _firstOf(Iterable<String> i) => i.isEmpty ? null : i.first;

String _gameTitle(String g) => g == 'tiah' ? 'TIAH' : (g == 'fapfap' ? 'FAP-FAP' : (g == 'anticote' ? 'ANTI-COTE' : (g == 'tchek' ? 'TCHEK GAMES' : 'BOUBAYAH')));

class CardsOnlineHub extends StatefulWidget {
  const CardsOnlineHub({super.key, required this.game, this.joinId, this.joinStake = 0, this.startMode});

  final String game;
  final String? startMode;

  /// Partie à rejoindre dès l'ouverture (depuis la liste de la page du jeu).
  final String? joinId;
  final int joinStake;

  @override
  State<CardsOnlineHub> createState() => _CardsOnlineHubState();
}

class _CardsOnlineHubState extends State<CardsOnlineHub> {
  Timer? _timer;
  List<Map<String, dynamic>> _open = [];
  List<Map<String, dynamic>> _mine = [];
  int _stake = Wallet.minStake;
  int _max = 4;
  bool _public = true;
  bool _busy = false;
  bool _creating = false; // vrai : options de création affichées
  final _betCtrl = TextEditingController(); // défi lancé dès la création (facultatif)
  final _chatCtrl = TextEditingController(); // pari CHAT placé dès la création (TIAH, ANTI-COTE)
  int _chatN = 0;
  String _betType = 'duel';
  bool _betOver = true;
  final _code = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 10), (_) => _load(light: true));
    if (widget.startMode == 'create') _creating = true;
    final j = widget.joinId;
    if (j != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _join(id: j, stake: widget.joinStake);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _code.dispose();
    _betCtrl.dispose();
    _chatCtrl.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _list(dynamic l) =>
      l is List ? [for (final x in l) Map<String, dynamic>.from(x as Map)] : [];

  Future<void> _load({bool light = false}) async {
    try {
      final r = await Wallet.cardsList(widget.game, light: light);
      if (!mounted) return;
      setState(() {
        _open = _list(r['open']);
        if (r['mine'] != null) _mine = _list(r['mine']);
      });
    } catch (_) {}
  }

  void _snack(Object e) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(Wallet.errorText(e))));

  Future<void> _enter(String id, {Map<String, dynamic>? initial}) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => widget.game == 'fapfap' ? FapFapOnlineRoom(gameId: id, initial: initial) : widget.game == 'anticote' ? AntiCoteOnlineRoom(gameId: id, initial: initial) : widget.game == 'tchek' ? TchekOnlineRoom(gameId: id, initial: initial) : CardsOnlineRoom(gameId: id, initial: initial)));
    if (mounted) _load();
  }

  Future<void> _create() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (_stake > 0 && const ['tchek', 'tiah', 'fapfap', 'anticote'].contains(widget.game)) {
        final b = await pickStakeSource(context, _stake * (widget.game == 'fapfap' || widget.game == 'anticote' ? 2 : 1));
        if (b == null) {
          if (mounted) setState(() => _busy = false);
          return;
        }
      }
      final v = await Wallet.cardsCreate(
        game: widget.game,
        stake: _stake,
        maxPlayers: _max,
        isPublic: _public,
      );
      var shown = v;
      final betAmt = int.tryParse(_betCtrl.text.trim()) ?? 0;
      if (betAmt > 0 && _stake > 0) {
        // Défi / pari placé dès la création de la partie.
        try {
          shown = await Wallet.cardsBetPropose(
              gameId: v['id'] as String, type: _betType, amount: betAmt, over: _betOver);
        } catch (e) {
          if (mounted) _snack(e);
        }
      }
      final chatAmt = int.tryParse(_chatCtrl.text.trim()) ?? 0;
      if (_chatN > 0 && chatAmt > 0 && _stake > 0 && (widget.game == 'tiah' || widget.game == 'anticote')) {
        // Pari CHAT placé dès la création de la partie.
        try {
          shown = await Wallet.cardsChatJoin(gameId: v['id'] as String, n: _chatN, amount: chatAmt);
        } catch (e) {
          if (mounted) _snack(e);
        }
      }
      if (!mounted) return;
      setState(() => _busy = false);
      await _enter(v['id'] as String, initial: shown);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        _snack(e);
      }
    }
  }

  Future<void> _join({String? id, String? code, int stake = 0}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (stake > 0 && const ['tchek', 'tiah', 'fapfap', 'anticote'].contains(widget.game)) {
        final b = await pickStakeSource(context, stake * (widget.game == 'fapfap' || widget.game == 'anticote' ? 2 : 1));
        if (b == null) {
          if (mounted) setState(() => _busy = false);
          return;
        }
      }
      final v = await Wallet.cardsJoin(gameId: id, code: code);
      if (!mounted) return;
      setState(() => _busy = false);
      await _enter(v['id'] as String, initial: v);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        if (Wallet.errorText(e).contains('Solde insuffisant')) {
          final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
          int bal = 0;
          try {
            bal = await Wallet.watch(uid).first;
          } catch (_) {}
          final need = stake * ((widget.game == 'fapfap' || widget.game == 'anticote') ? 2 : 1);
          if (mounted && need > 0) {
            await showInsufficientBalance(
              context,
              balance: bal,
              stake: need,
              game: widget.game == 'fapfap'
                  ? 'FAP-FAP'
                  : widget.game == 'anticote'
                      ? 'ANTI-COTE'
                      : widget.game == 'tchek'
                          ? 'TCHEK GAMES'
                          : widget.game == 'boubayah'
                              ? 'BOUBAYAH'
                              : 'TIAH',
              lines: [
                if (widget.game == 'fapfap' || widget.game == 'anticote')
                  tr('Ce jeu bloque 2 mises (rejouées en cas d\'égalité).', 'This game locks 2 stakes (replayed on a tie).'),
              ],
            );
            return;
          }
        }
        _snack(e);
      }
    }
  }

  Widget _roomTile(Map<String, dynamic> r, String action, VoidCallback f) {
    final stake = (r['stake'] as num?)?.toInt() ?? 0;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Colors.white.withOpacity(0.12), borderRadius: BorderRadius.circular(16)),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${r['hostName'] ?? ''}',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
            Text(
              '${stake > 0 ? _fcfa(stake) : tr('Gratuit', 'Free')} · ${r['count']}/${r['maxPlayers']} ${tr('joueurs', 'players')}'
              '${((r['round'] as num?)?.toInt() ?? 1) > 1 ? ' · ${tr('manche', 'round')} ${r['round']}' : ''}',
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ]),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: _gold, foregroundColor: const Color(0xFF1A1200)),
          onPressed: _busy ? null : f,
          child: Text(action, style: const TextStyle(fontWeight: FontWeight.w900)),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: _felt,
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: [
              Row(children: [
                IconButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.arrow_back, color: Colors.white),
                ),
                Expanded(
                  child: Text('${_gameTitle(widget.game)} · ${tr('en ligne', 'online')}',
                      style: const TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w900)),
                ),
                if (uid != null)
                  StreamBuilder<int>(
                    stream: Wallet.watch(uid),
                    builder: (context, s) => Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.black26,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: _gold, width: 1.5),
                      ),
                      child: Text(Wallet.format(s.data ?? 0),
                          style: const TextStyle(color: _gold, fontWeight: FontWeight.w800, fontSize: 12)),
                    ),
                  ),
              ]),
              if (!_creating)
                lobbyHeader(context,
                    emoji: '🃏', title: _gameTitle(widget.game), codeCtrl: _code, onJoinCode: () {
                  if (!_busy && _code.text.trim().length >= 4) _join(code: _code.text.trim());
                }),
              if (!_creating) OnlineNowStrip(game: widget.game),
              if (!_creating) ...[
                const SizedBox(height: 8),
                lobbyCreateButton(() => setState(() => _creating = true)),
              const SizedBox(height: 18),
              Text(tr('Parties ouvertes', 'Open games'),
                  style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900)),
              const SizedBox(height: 6),
              if (_open.isEmpty)
                Text(tr('Aucune salle pour le moment : crée la tienne !', 'No room yet: create yours!'),
                    style: const TextStyle(color: Colors.white60)),
              for (final r in _open) _roomTile(r, tr('Rejoindre', 'Join'), () => _join(id: r['id'] as String, stake: (r['stake'] as num?)?.toInt() ?? 0)),
              if (_mine.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(tr('Parties en cours', 'Games in progress'),
                    style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                for (final r in _mine) _roomTile(r, tr('Reprendre', 'Resume'), () => _enter(r['id'] as String)),
              ],
              ] else ...[
                lobbyBackButton(() => setState(() => _creating = false)),
              const SizedBox(height: 10),
              Text(tr('Créer une salle', 'Create a room'),
                  style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900)),
              const SizedBox(height: 6),
              Text(tr('Mise de chaque joueur (0 = gratuit)', "Each player's stake (0 = free)"),
                  style: const TextStyle(color: Colors.white70, fontSize: 12)),
              StakeField(stake: _stake, players: _max, min: (widget.game == 'fapfap' || widget.game == 'anticote') ? 25 : 0, onChanged: (v) => setState(() => _stake = v)),
              if (widget.game == 'fapfap' || widget.game == 'anticote' || widget.game == 'tchek')
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    tr('À 2 joueurs : pas de géolocalisation (on peut jouer côte à côte). À 3 joueurs ou plus : localisation obligatoire et 150 m minimum entre les joueurs.',
                        '2 players: no geolocation (side by side is fine). 3+ players: location required and 150 m minimum between players.'),
                    style: const TextStyle(color: _goldSoft, fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              if ((widget.game == 'fapfap' || widget.game == 'anticote') && _stake > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    tr('Chaque joueur doit avoir ${_fcfa(_stake * 2)} (2 × la mise) : bloqués pendant la manche, rendus selon le résultat.',
                        'Each player needs ${_fcfa(_stake * 2)} (2 × stake): locked during the round, returned according to the result.'),
                    style: const TextStyle(color: _goldSoft, fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              Text(tr('Nombre de joueurs maximum', 'Maximum players'),
                  style: const TextStyle(color: Colors.white70, fontSize: 12)),
              Wrap(spacing: 8, children: [
                for (var k = 2; k <= (widget.game == 'fapfap' || widget.game == 'tchek' ? 4 : widget.game == 'anticote' ? 5 : 6); k++)
                  ChoiceChip(
                    label: Text('$k'),
                    selected: _max == k,
                    selectedColor: _gold,
                    onSelected: (_) => setState(() => _max = k),
                  ),
              ]),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                activeColor: _gold,
                title: Text(tr('Salle publique', 'Public room'), style: const TextStyle(color: Colors.white)),
                subtitle: Text(
                    tr('Sinon, on y entre avec le code seulement', 'Otherwise, join with the code only'),
                    style: const TextStyle(color: Colors.white54, fontSize: 11)),
                value: _public,
                onChanged: (v) => setState(() => _public = v),
              ),
              if (_stake > 0 && (widget.game == 'tiah' || widget.game == 'anticote')) ...[
                Text(tr('Pari CHAT à la création (facultatif)', 'CHAT bet on creation (optional)'),
                    style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w800)),
                Text(
                  tr('Choisis le rang de la carte du milieu (1er CHAT, 2ÈME CHAT…). Les autres joueurs rejoignent avec la même mise et leur propre CHAT : la carte de plus grande valeur gagne la cagnotte.',
                      'Pick the rank of the middle card (1st CHAT, 2nd CHAT…). Other players join with the same stake and their own CHAT: the highest card value wins the pot.'),
                  style: const TextStyle(color: Colors.white54, fontSize: 11),
                ),
                Wrap(spacing: 6, runSpacing: 0, children: [
                  for (var i = 1; i <= (widget.game == 'tiah' ? 10 : _max + 1); i++)
                    ChoiceChip(
                      label: Text(_chatLabel(i)),
                      selected: _chatN == i,
                      selectedColor: _gold,
                      onSelected: (_) => setState(() => _chatN = _chatN == i ? 0 : i),
                    ),
                ]),
                TextField(
                  controller: _chatCtrl,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    hintText: tr('Mise du pari CHAT en FCFA (vide = aucun)', 'CHAT bet stake in FCFA (empty = none)'),
                    hintStyle: const TextStyle(color: Colors.white38),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              if (_stake > 0 && widget.game != 'fapfap') ...[
                Text(tr('Défi à la création (facultatif)', 'Challenge on creation (optional)'),
                    style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w800)),
                if (widget.game == 'boubayah')
                  Wrap(spacing: 8, children: [
                    ChoiceChip(
                      label: Text(tr('Défier les adversaires', 'Challenge rivals')),
                      selected: _betType == 'duel',
                      selectedColor: _gold,
                      onSelected: (_) => setState(() => _betType = 'duel'),
                    ),
                    ChoiceChip(
                      label: Text(tr('Défi Fétiche (13)', 'Fetish challenge (13)')),
                      selected: _betType == 'fetiche',
                      selectedColor: _gold,
                      onSelected: (_) => setState(() => _betType = 'fetiche'),
                    ),
                  ]),
                if (widget.game == 'boubayah' && _betType == 'fetiche')
                  Wrap(spacing: 8, children: [
                    ChoiceChip(
                      label: Text(tr('Plus de 13', 'Over 13')),
                      selected: _betOver,
                      selectedColor: _gold,
                      onSelected: (_) => setState(() => _betOver = true),
                    ),
                    ChoiceChip(
                      label: Text(tr('Moins de 13', 'Under 13')),
                      selected: !_betOver,
                      selectedColor: _gold,
                      onSelected: (_) => setState(() => _betOver = false),
                    ),
                  ]),
                TextField(
                  controller: _betCtrl,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    hintText: tr('Mise du défi en FCFA (vide = aucun)', 'Challenge stake in FCFA (empty = none)'),
                    hintStyle: const TextStyle(color: Colors.white38),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              SizedBox(
                height: 50,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFE5262B),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  onPressed: _busy ? null : _create,
                  child: Text(
                    _stake > 0
                        ? tr('Créer · mise ${_fcfa(_stake)}', 'Create · stake ${_fcfa(_stake)}')
                        : tr('Créer · salle gratuite', 'Create · free room'),
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                ),
              ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Salle de jeu en ligne (TIAH ou BOUBAYAH) : le serveur est l'arbitre.
class CardsOnlineRoom extends StatefulWidget {
  const CardsOnlineRoom({super.key, required this.gameId, this.initial});

  final String gameId;

  /// Vue déjà reçue à la création / à l'entrée : la salle s'affiche tout de suite.
  final Map<String, dynamic>? initial;

  @override
  State<CardsOnlineRoom> createState() => _CardsOnlineRoomState();
}

class _CardsOnlineRoomState extends State<CardsOnlineRoom> {
  final _Reveal _rev = _Reveal();
  bool _revealed(Map<String, dynamic> v) => _rev.check(v, () {
        if (mounted) setState(() {});
      });
  final Sfx _sfx = Sfx();
  String _tbSig = '';
  Timer? _timer;
  Map<String, dynamic>? _v;
  DateTime _rx = DateTime.now();
  bool _busy = false;
  String? _err;
  final Set<String> _announced = {};
  String? _dealtFor;
  final String _me = FirebaseAuth.instance.currentUser?.uid ?? '';

  @override
  void initState() {
    super.initState();
    if (widget.initial != null) {
      _v = widget.initial;
      _rx = DateTime.now();
    }
    _poll();
    _timer = Timer.periodic(const Duration(milliseconds: 800), (_) => _smartPoll());
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _v != null && _v!['over'] != true) setState(() {});
    });
  }

  Timer? _tick;
  final Set<String> _resSound = {};

  // Rafraîchissement adapté : rapide quand on attend le coup d'un adversaire, lent à son propre tour.
  int _pollTick = 0;
  void _smartPoll() {
    _pollTick++;
    final v = _v;
    final playing = v != null && v['status'] == 'playing' && v['over'] != true;
    final mine = playing && '${v['turnUid']}' == _me;
    final every = mine ? 5 : (playing ? 1 : 2);
    if (_pollTick % every == 0) _poll();
  }

  @override
  void dispose() {
    _rev.dispose();
    _holdTimer?.cancel();
    _tick?.cancel();
    _timer?.cancel();
    super.dispose();
  }

  // Fin de manche : le résultat du dernier joueur s'affiche d'abord, puis le
  // vainqueur est annoncé quelques secondes plus tard.
  static const Duration _verdictDelay = Duration(milliseconds: 1300);
  final Set<String> _overShown = {};
  String? _holdId;
  DateTime? _holdUntil;
  Timer? _holdTimer;
  Map<String, dynamic>? _fullV;

  Map<String, dynamic> _heldCopy(Map<String, dynamic> v) => Map<String, dynamic>.from(v)
    ..['over'] = false
    ..['status'] = 'playing'
    ..['winnerUids'] = <dynamic>[]
    ..['prize'] = 0
    ..['turnUid'] = ''
    ..['turnLeftMs'] = 0;

  bool _redirected = false;

  void _set(Map<String, dynamic> v) {
    if (!mounted) return;
    if (v['game'] == 'fapfap' || v['game'] == 'anticote' || v['game'] == 'tchek') {
      if (!_redirected) {
        _redirected = true;
        _timer?.cancel();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          Navigator.of(context).pushReplacement(
              MaterialPageRoute<void>(builder: (_) => v['game'] == 'anticote' ? AntiCoteOnlineRoom(gameId: widget.gameId) : v['game'] == 'tchek' ? TchekOnlineRoom(gameId: widget.gameId) : FapFapOnlineRoom(gameId: widget.gameId)));
        });
      }
      return;
    }
    _fullV = v;
    if (v['over'] == true) {
      final oid = '${v['id']}';
      if (_holdId == oid) {
        if (_holdUntil != null && DateTime.now().isBefore(_holdUntil!)) {
          v = _heldCopy(v);
        } else {
          _holdId = null;
          _overShown.add(oid);
        }
      } else if (!_overShown.contains(oid)) {
        if (_v != null && _v!['over'] != true) {
          _holdId = oid;
          _holdUntil = DateTime.now().add(_verdictDelay);
          _holdTimer?.cancel();
          _holdTimer = Timer(_verdictDelay, () {
            if (!mounted) return;
            _holdId = null;
            _overShown.add(oid);
            final full = _fullV;
            if (full != null) _set(full);
          });
          v = _heldCopy(v);
        } else {
          _overShown.add(oid);
        }
      }
    }
    // Un son quand une main ou le tour change (carte prise, ouverture, révélation…)
    {
      final sig = [
        for (final p in (v['players'] as List? ?? [])) '${(p as Map)['total']}/${p['opened']}/${p['count']}/${p['revealed']}',
        '${v['turnUid']}',
      ].join('|');
      if (_v != null && sig != _tbSig && v['status'] == 'playing') _sfx.cardDraw();
      _tbSig = sig;
    }
    // « TIAH ! » / « MILLION ! » : son dès qu'une main spéciale apparaît
    final pl = v['players'] as List? ?? [];
    for (final p in pl) {
      final m = Map<String, dynamic>.from(p as Map);
      final key = '${v['id']}-${m['uid']}';
      final special = v['game'] == 'tiah' ? (m['total'] == 21 || m['toucx'] == true) : m['fomekou'] == true;
      if (special && !_announced.contains(key)) {
        _announced.add(key);
        if (_v != null) _sfx.win();
      }
    }
    // Distribution déjà passée si la manche est déjà entamée à l'arrivée
    // (en salle d'attente, elle n'est PAS passée : elle jouera au lancement)
    if (_v == null &&
        v['status'] != 'waiting' &&
        (v['status'] != 'playing' || pl.any((p) => (p as Map)['opened'] == true))) {
      _dealtFor = '${v['id']}';
    }
    if (v['over'] == true && _overShown.contains('${v['id']}') && _resSound.add('${v['id']}') && _v != null) {
      _playResultSound(_sfx, v, _me);
    }
    setState(() {
      _v = v;
      _rx = DateTime.now();
      _err = null;
    });
  }

  Future<void> _poll() async {
    if (_busy) return;
    try {
      _set(await Wallet.cardsGet(widget.gameId));
    } catch (e) {
      if (mounted && _v == null) setState(() => _err = Wallet.errorText(e));
    }
  }

  Future<void> _do(Future<Map<String, dynamic>> Function() f) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      _set(await f());
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(Wallet.errorText(e))));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _goNext(Future<Map<String, dynamic>> Function() f) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final r = await f();
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => CardsOnlineRoom(gameId: r['id'] as String)),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(Wallet.errorText(e))));
      }
    }
  }

  Future<void> _leave() async {
    final v = _v;
    if (v != null && v['status'] == 'waiting') {
      try {
        await Wallet.cardsLeave(widget.gameId);
      } catch (_) {}
    }
    if (mounted) Navigator.of(context).pop();
  }

  Widget _shell(Widget child, {Widget? overlay}) => Scaffold(
        body: Stack(children: [
          Container(
            width: double.infinity,
            height: double.infinity,
            decoration: _felt,
            child: SafeArea(child: child),
          ),
          if (overlay != null) Positioned.fill(child: overlay),
        ]),
      );

  Widget _bar(Map<String, dynamic> v) {
    final stake = (v['stake'] as num?)?.toInt() ?? 0;
    return Row(children: [
      IconButton(
        // Sortir de l'écran ne supprime PAS la partie : elle reste ouverte.
        // Pour la supprimer, utiliser le bouton « Supprimer la partie ».
        onPressed: () => Navigator.of(context).maybePop(),
        icon: const Icon(Icons.arrow_back, color: Colors.white),
      ),
      Expanded(
        child: Text(
          '${_gameTitle('${v['game']}')} · ${tr('manche', 'round')} ${v['round']}'
          '${stake > 0 ? ' · ${_fcfa(stake)}' : ''}',
          style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900),
        ),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final v = _v;
    if (v == null) {
      return _shell(Center(
        child: _err != null
            ? Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(_err!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
                  TextButton(onPressed: _poll, child: Text(tr('Réessayer', 'Retry'))),
                ]),
              )
            : const CircularProgressIndicator(color: _gold),
      ));
    }
    final status = '${v['status']}';
    if (status == 'cancelled') {
      return _shell(Center(child: Text(tr('Salle fermée', 'Room closed'), style: const TextStyle(color: Colors.white))));
    }
    if (status == 'waiting') {
      final pl = (v['players'] as List?)?.length ?? 0;
      return _shell(JoinBell(count: pl, isHost: v['hostUid'] == _me, child: _lobby(v)));
    }
    final id = '${v['id']}';
    final needDeal = status == 'playing' && _dealtFor != id;
    Widget? overlay;
    if (needDeal) {
      final plv = [for (final p in v['players'] as List) Map<String, dynamic>.from(p as Map)];
      final seq = [for (final u in (v['seq'] as List? ?? [])) '$u'];
      final names = [
        for (final u in seq) _firstOf(plv.where((p) => p['uid'] == u).map((p) => '${p['name']}')) ?? '?',
      ];
      final tiahGame = v['game'] == 'tiah';
      overlay = _DealOverlay(
        names: names.isEmpty ? [for (final p in plv) '${p['name']}'] : names,
        batches: tiahGame ? const [2] : const [3, 2],
        grouped: !tiahGame,
        deckSize: tiahGame ? 35 : 32,
        labels: tiahGame
            ? [tr('Distribution… une carte à la fois', 'Dealing… one card at a time')]
            : [tr('Cartes ordinaires · 3 par 3', 'Ordinary cards · 3 by 3'), tr('Cartes BOUBAYAH · 2 par 2', 'BOUBAYAH cards · 2 by 2')],
        sfx: _sfx,
        onDone: () {
          if (mounted) setState(() => _dealtFor = id);
        },
      );
    }
    return _shell(_table(v), overlay: overlay);
  }

  // ---------------------------------------------------------------- salle d'attente

  Widget _lobby(Map<String, dynamic> v) =>
      KatikaBackdrop(vivid: true, child: _lobbyBody(v));

  Widget _lobbyBody(Map<String, dynamic> v) {
    final players = [for (final p in v['players'] as List) Map<String, dynamic>.from(p as Map)];
    final stake = (v['stake'] as num?)?.toInt() ?? 0;
    final max = (v['maxPlayers'] as num?)?.toInt() ?? 6;
    final dealer = '${v['dealerUid']}';
    final canStart = v['canStart'] == true;
    final dealerName = _firstOf(players.where((p) => p['uid'] == dealer).map((p) => '${p['name']}'));
    return Column(children: [
      _bar(v),
      Expanded(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          children: [
            WaitingHero(
              since: null,
              count: players.length,
              max: max,
              names: [for (final p in players) '${p['name']}'],
              colors: _seatColors,
              meName: [for (final p in players) if (p['uid'] == _me) '${p['name']}'].isEmpty
                  ? null
                  : [for (final p in players) if (p['uid'] == _me) '${p['name']}'].first,
            ),
            const SizedBox(height: 12),
            _betsPanel(v, [for (final p in v['players'] as List) Map<String, dynamic>.from(p as Map)], v['game'] == 'tiah'),
            if (v['game'] == 'tiah') _ChatPanel(gameId: widget.gameId, view: v, me: _me, onChanged: _poll),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(18)),
              child: Column(children: [
                Text(tr('Code de la salle', 'Room code'), style: const TextStyle(color: Colors.white70, fontSize: 12)),
                GestureDetector(
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: '${v['code']}'));
                    ScaffoldMessenger.of(context)
                        .showSnackBar(SnackBar(content: Text(tr('Code copié', 'Code copied'))));
                  },
                  child: Text('${v['code']}',
                      style: const TextStyle(color: _gold, fontSize: 36, fontWeight: FontWeight.w900, letterSpacing: 6)),
                ),
                Text(tr('Touche le code pour le copier et invite tes amis', 'Tap the code to copy it and invite friends'),
                    style: const TextStyle(color: Colors.white54, fontSize: 11)),
                const SizedBox(height: 6),
                Text(
                  '${stake > 0 ? '${tr('Mise', 'Stake')} ${_fcfa(stake)} · ${tr('cagnotte', 'pot')} ${_fcfa((v['pot'] as num).toInt())}' : tr('Partie gratuite', 'Free game')}',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                ),
              ]),
            ),
            ShareMenuButton(collection: 'cards', gameId: widget.gameId),
            const SizedBox(height: 8),
            if (players.length < 2)
              Text(tr('En attente d\'autres joueurs…', 'Waiting for more players…'),
                  textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
            if (players.length >= 2 && !canStart)
              Text(
                tr('${dealerName ?? 'Le distributeur'} lance la manche.', '${dealerName ?? 'The dealer'} starts the round.'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70),
              ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
        child: Column(children: [
          SizedBox(
            width: double.infinity,
            height: 52,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFE5262B),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              ),
              onPressed: canStart && !_busy ? () => _do(() => Wallet.cardsStart(widget.gameId)) : null,
              child: Text(
                tr('Lancer la manche (${players.length} joueurs)', 'Start the round (${players.length} players)'),
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
            ),
          ),
          TextButton(
            onPressed: _leave,
            child: Text(
                _v?['hostUid'] == _me
                    ? tr('Supprimer la partie (mise remboursée)', 'Delete game (stake refunded)')
                    : tr('Quitter (mise remboursée)', 'Leave (stake refunded)'),
                style: const TextStyle(color: Colors.white70)),
          ),
        ]),
      ),
    ]);
  }

  // ---------------------------------------------------------------- table de jeu

  int get _secLeft {
    final v = _v!;
    final ms = (v['turnLeftMs'] as num?)?.toInt() ?? 0;
    final left = ms - DateTime.now().difference(_rx).inMilliseconds;
    return left <= 0 ? 0 : (left / 1000).ceil();
  }

  /// Table + animation de fin de manche avec gains et solde du joueur.
  Widget _table(Map<String, dynamic> v) {
    final body = _tableBody(v);
    if (v['over'] != true) return body;
    final players = [for (final p in v['players'] as List) Map<String, dynamic>.from(p as Map)];
    final winners = [for (final w in (v['winnerUids'] as List? ?? [])) '$w'];
    if (winners.isEmpty || winners.length == players.length) return body;
    if (!_revealed(v)) return body;
    final stake = (v['stake'] as num?)?.toInt() ?? 0;
    final prize = (v['prize'] as num?)?.toInt() ?? 0;
    final won = winners.contains(_me);
    final lost = !won && players.any((p) => p['uid'] == _me);
    final nid = ('${v['nextId'] ?? ''}' == 'null') ? '' : '${v['nextId'] ?? ''}';
    final lostAmt = v['corat'] == true ? 0 : stake;
    String nm = '?';
    for (final p in players) {
      if (p['uid'] == winners.first) nm = '${p['name']}';
    }
    final title = won
        ? tr('Tu as gagné !', 'You won!')
        : (winners.length == 1 ? tr('$nm gagne !', '$nm wins!') : tr('Manche terminée', 'Round over'));
    return Stack(children: [
      body,
      Positioned.fill(
        child: StreamBuilder<int>(
          stream: Wallet.watch(_me),
          builder: (c, s) => _WinBurst(
            key: ValueKey('burst-${v['id']}-${v['pile']}-${winners.join()}'),
            title: lost ? tr('Vous avez perdu', 'You lost') : title,
            lost: lost,
            amount: lost ? lostAmt : (stake > 0 ? prize * winners.length : 0),
            balance: s.hasData ? s.data : null,
            onReplay: !players.any((p) => p['uid'] == _me) ? null : () => _goNext(() => nid.isEmpty ? Wallet.cardsRematch(widget.gameId) : Wallet.cardsJoin(gameId: nid)),
            replayNeed: stake * ((v['game'] == 'fapfap' || v['game'] == 'anticote') ? 2 : 1),
            onBack: () => Navigator.of(context).maybePop(),
            rows: [for (final p in players) _RpRow('${p['name']}', p['uid'] == _me)],
            nextOpened: nid.isNotEmpty,
          ),
        ),
      ),
    ]);
  }

  Widget _tableBody(Map<String, dynamic> v) {
    final tiah = v['game'] == 'tiah';
    final players = [for (final p in v['players'] as List) Map<String, dynamic>.from(p as Map)];
    final over = v['over'] == true;
    final turn = '${v['turnUid']}';
    final myTurn = !over && turn == _me;
    final winners = _revealed(v) ? [for (final w in (v['winnerUids'] as List? ?? [])) '$w'] : <String>[];
    String nameOf(String uid) => _firstOf(players.where((p) => p['uid'] == uid).map((p) => '${p['name']}')) ?? '?';
    final stake = (v['stake'] as num?)?.toInt() ?? 0;
    final refund = over && winners.length == players.length;
    final iWon = winners.contains(_me) && !refund;
    final nextId = '${v['nextId']}';

    return Column(children: [
      _bar(v),
      Expanded(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
          children: [
            if (!over)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(children: [
                  Expanded(
                    child: Text(
                      myTurn
                          ? tr('C\'est ton tour !', "It's your turn!")
                          : tr('Au tour de ${nameOf(turn)}', "${nameOf(turn)}'s turn"),
                      style: TextStyle(
                          color: myTurn ? _gold : Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 17),
                    ),
                  ),
                  if (tiah)
                    Text('🂠 ${v['pile']}', style: const TextStyle(color: Colors.white70)),
                  const SizedBox(width: 10),
                  Text('⏱ $_secLeft s', style: const TextStyle(color: Colors.white70)),
                ]),
              ),
            if (tiah && !over) _middlePile(v, players, myTurn),
            _betsPanel(v, players, tiah),
            if (tiah) _ChatPanel(gameId: widget.gameId, view: v, me: _me, onChanged: _poll),
            if (over && _revealed(v))
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  color: iWon ? const Color(0xFF1B8A3A) : (refund ? const Color(0xFF546E7A) : const Color(0xFF8E2A22)),
                ),
                child: Column(children: [
                  if (tiah && v['toucx'] == true)
                    const Text('TOUCX !',
                        style: TextStyle(color: _gold, fontSize: 26, fontWeight: FontWeight.w900, letterSpacing: 4)),
                  if (v['fomekou'] == true)
                    const Text('MILLION !',
                        style: TextStyle(color: _gold, fontSize: 26, fontWeight: FontWeight.w900, letterSpacing: 4)),
                  Text(
                    refund
                        ? tr('Égalité générale', 'General tie')
                        : (iWon
                            ? tr('Tu as gagné !', 'You won!')
                            : (winners.length == 1
                                ? tr('${nameOf(winners.first)} gagne', '${nameOf(winners.first)} wins')
                                : tr('Victoire de ${winners.map(nameOf).join(', ')}',
                                    'Won by ${winners.map(nameOf).join(', ')}'))),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w900),
                  ),
                  if (stake > 0 && (iWon || refund))
                    Text(
                      refund
                          ? tr('Mise remboursée : ${_fcfa(stake)}', 'Stake refunded: ${_fcfa(stake)}')
                          : tr('+ ${_fcfa((v['prize'] as num).toInt())} sur ton compte',
                              '+ ${_fcfa((v['prize'] as num).toInt())} to your account'),
                      style: const TextStyle(color: Colors.white),
                    ),
                  if (!tiah && '${v['nextDealerUid']}'.isNotEmpty)
                    Text(tr('Prochain distributeur : ${nameOf('${v['nextDealerUid']}')}',
                            'Next dealer: ${nameOf('${v['nextDealerUid']}')}'),
                        style: const TextStyle(color: _goldSoft, fontWeight: FontWeight.w800)),
                ]),
              ),
            for (final p in players) _playerCard(v, p, turn, winners, over, tiah),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
        child: over
            ? Column(children: [
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFE5262B),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                    ),
                    onPressed: _busy
                        ? null
                        : () => _goNext(() => nextId.isEmpty
                            ? Wallet.cardsRematch(widget.gameId)
                            : Wallet.cardsJoin(gameId: nextId)),
                    child: Text(
                      nextId.isEmpty
                          ? tr('Manche suivante${stake > 0 ? ' · ${_fcfa(stake)}' : ''}',
                              'Next round${stake > 0 ? ' · ${_fcfa(stake)}' : ''}')
                          : tr('Rejoindre la manche suivante${stake > 0 ? ' · ${_fcfa(stake)}' : ''}',
                              'Join the next round${stake > 0 ? ' · ${_fcfa(stake)}' : ''}'),
                      style: const TextStyle(fontWeight: FontWeight.w900),
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  child: Text(tr('Quitter la table', 'Leave the table'), style: const TextStyle(color: Colors.white70)),
                ),
              ])
            : SizedBox(
                width: double.infinity,
                height: 54,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF7B1FA2),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                  ),
                  onPressed: !myTurn || _busy ? null : () => _do(() => Wallet.cardsOpen(widget.gameId)),
                  child: Text(
                    tiah ? tr('OUVRIR MES CARTES', 'OPEN MY CARDS') : tr('OUVRIR MON BOUBAYAH', 'OPEN MY BOUBAYAH'),
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                  ),
                ),
              ),
      ),
    ]);
  }

  Widget _playerCard(Map<String, dynamic> v, Map<String, dynamic> p, String turn, List<String> winners, bool over, bool tiah) {
    final uid = '${p['uid']}';
    final mine = uid == _me;
    final isTurn = !over && uid == turn;
    final win = over && winners.contains(uid) && winners.length < (v['players'] as List).length;
    final opened = p['opened'] == true;
    final total = (p['total'] as num?)?.toInt();
    final toucx = tiah && p['toucx'] == true;
    final special = tiah ? (total == 21 || toucx) : p['fomekou'] == true;
    final dealer = uid == '${v['dealerUid']}';
    final idx = (v['players'] as List).indexWhere((x) => (x as Map)['uid'] == uid);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: win ? const Color(0x2E7CFFB0) : Colors.white.withOpacity(0.1),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
            color: win ? const Color(0xFF7CFFB0) : (isTurn ? _gold : Colors.white24), width: isTurn || win ? 2 : 1.2),
      ),
      child: Column(children: [
        Row(children: [
          CircleAvatar(radius: 12, backgroundColor: _seatColors[idx % 6]),
          const SizedBox(width: 8),
          Expanded(
            child: Text('${p['name']}${mine ? ' (${tr('toi', 'you')})' : ''}${dealer ? '  🃏' : ''}',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
          ),
          if (total != null)
            Text('$total',
                style: TextStyle(color: special ? _gold : Colors.white, fontSize: 24, fontWeight: FontWeight.w900)),
        ]),
        const SizedBox(height: 8),
        if (tiah) _tiahCards(p, opened || over) else _boubaCards(p, opened || over),
        if (special)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(tiah ? (toucx ? 'TOUCX !' : 'TIAH !') : 'MILLION !',
                style: const TextStyle(color: _gold, fontWeight: FontWeight.w900, letterSpacing: 3, fontSize: 18)),
          ),
        if (tiah && total != null && total > 21 && !toucx)
          Text(tr('dépasse 21', 'over 21'), style: const TextStyle(color: Color(0xFFFF8A80), fontSize: 12)),
      ]),
    );
  }

  /// Cartes du milieu, classées dans l'ordre : elles partent toutes seules vers le joueur qui ouvre.
  Widget _middlePile(Map<String, dynamic> v, List<Map<String, dynamic>> players, bool myTurn) {
    final cards = [for (final x in (v['pileCards'] as List? ?? [])) _decode((x as num).toInt())];
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
          tr('10 cartes ouvertes au milieu, dans l\'ordre (${cards.length})', '10 open cards in the middle, in order (${cards.length})'),
          style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700, fontSize: 12),
        ),
        const SizedBox(height: 2),
        Text(
          tr('Dès qu\'un joueur ouvre ses cartes, celles qui lui conviennent (sans dépasser 21) partent vers lui, une par une.',
              'As soon as a player opens, the cards that fit (without going over 21) go to him, one by one.'),
          style: const TextStyle(color: Colors.white54, fontSize: 11),
        ),
        const SizedBox(height: 8),
        _MiddleStrip(cards: cards, w: 36),
      ]),
    );
  }

  // ---------------------------------------------------------------- paris

  Widget _betsPanel(Map<String, dynamic> v, List<Map<String, dynamic>> players, bool tiah) {
    final bets = [for (final b in (v['bets'] as List? ?? [])) Map<String, dynamic>.from(b as Map)];
    final over = v['over'] == true;
    final stake = (v['stake'] as num?)?.toInt() ?? 0;
    if (stake <= 0 && bets.isEmpty) return const SizedBox.shrink();
    final myP = players.where((p) => p['uid'] == _me).toList();
    final iOpened = myP.isNotEmpty && myP.first['opened'] == true;
    String nameOf(String u) => _firstOf(players.where((p) => p['uid'] == u).map((p) => '${p['name']}')) ?? '?';
    String label(Map<String, dynamic> b) {
      final amt = _fcfa((b['amount'] as num).toInt());
      final who = '${b['proposerName']}';
      if (b['type'] == 'fetiche') {
        final side = b['side'] == 'under' ? tr('moins', 'under') : tr('plus', 'over');
        return '$who : $side ${tr('de', 'than')} 13 · $amt';
      }
      final tgt = '${b['targetName']}'.isEmpty ? tr('tous ses adversaires', 'all rivals') : '${b['targetName']}';
      return '$who ⚔ $tgt · $amt';
    }

    String status(Map<String, dynamic> b) {
      switch ('${b['status']}') {
        case 'open':
          return tr('en attente', 'waiting');
        case 'accepted':
          return '${tr('accepté par', 'accepted by')} ${b['opponentName']}';
        case 'cancelled':
          return tr('annulé', 'cancelled');
        case 'declined':
          return tr('refusé', 'declined');
        case 'expired':
          return tr('expiré · remboursé', 'expired · refunded');
        case 'settled':
          final w = '${b['winnerUid']}';
          if (b['result'] == 'refund' || w.isEmpty) return tr('égalité · remboursé', 'tie · refunded');
          return '${tr('gagné par', 'won by')} ${nameOf(w)}';
        default:
          return '${b['status']}';
      }
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.casino, color: _goldSoft, size: 18),
          const SizedBox(width: 6),
          Expanded(
            child: Text(tr('Paris entre joueurs', 'Bets between players'),
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
          ),
          if (!over && stake > 0 && !iOpened)
            TextButton(
              onPressed: _busy ? null : () => _newBet(v, players, tiah),
              child: Text(tr('+ Parier', '+ Bet'), style: const TextStyle(color: _gold, fontWeight: FontWeight.w900)),
            ),
        ]),
        if (bets.isEmpty)
          Text(
            iOpened
                ? tr('Tu as ouvert tes cartes : plus de nouveau pari pour toi.', 'You opened your cards: no new bets for you.')
                : tr('Défie un adversaire avant qu\'il ouvre ses cartes.', 'Challenge a rival before he opens his cards.'),
            style: const TextStyle(color: Colors.white54, fontSize: 12),
          ),
        for (final b in bets)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label(b), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13)),
                  Text(status(b), style: const TextStyle(color: Colors.white54, fontSize: 11)),
                ]),
              ),
              if ('${b['status']}' == 'open' && !over) ...[
                if (b['proposerUid'] == _me)
                  TextButton(
                    onPressed: _busy ? null : () => _do(() => Wallet.cardsBetCancel(widget.gameId, '${b['id']}')),
                    child: Text(tr('Annuler', 'Cancel')),
                  )
                else if (!iOpened && ('${b['targetUid']}'.isEmpty || b['targetUid'] == _me)) ...[
                  TextButton(
                    onPressed: _busy ? null : () => _do(() => Wallet.cardsBetAccept(widget.gameId, '${b['id']}')),
                    child: Text(tr('Relever', 'Accept'),
                        style: const TextStyle(color: Color(0xFF7CFFB0), fontWeight: FontWeight.w900)),
                  ),
                  if ('${b['targetUid']}' == _me)
                    TextButton(
                      onPressed: _busy ? null : () => _do(() => Wallet.cardsBetCancel(widget.gameId, '${b['id']}')),
                      child: Text(tr('Refuser', 'Decline')),
                    ),
                ],
              ],
            ]),
          ),
      ]),
    );
  }

  Future<void> _newBet(Map<String, dynamic> v, List<Map<String, dynamic>> players, bool tiah) async {
    final stake = (v['stake'] as num?)?.toInt() ?? 0;
    final amountCtrl = TextEditingController(text: '${stake > Wallet.minStake ? stake : Wallet.minStake}');
    final targets = [
      for (final p in players)
        if (p['uid'] != _me && p['opened'] != true) p,
    ];
    String type = 'duel';
    String target = ''; // '' = tous
    bool over = true;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF062E1C),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
        return Padding(
          padding: EdgeInsets.fromLTRB(18, 16, 18, 16 + MediaQuery.of(ctx).viewInsets.bottom),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('Nouveau pari', 'New bet'),
                  style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w900)),
              const SizedBox(height: 8),
              Wrap(spacing: 8, children: [
                ChoiceChip(
                  label: Text(tr('Défier ses adversaires', 'Challenge rivals')),
                  selected: type == 'duel',
                  selectedColor: _gold,
                  onSelected: (_) => setS(() => type = 'duel'),
                ),
                if (!tiah)
                  ChoiceChip(
                    label: Text(tr('Défi Fétiche (13)', 'Fetish challenge (13)')),
                    selected: type == 'fetiche',
                    selectedColor: _gold,
                    onSelected: (_) => setS(() => type = 'fetiche'),
                  ),
              ]),
              const SizedBox(height: 6),
              Text(
                type == 'duel'
                    ? tr(tiah ? 'Le meilleur total (21 max) gagne. Égalité : mises rendues.' : 'Le plus gros score gagne (MILLION bat tout). Égalité : mises rendues.',
                        tiah ? 'Best total (21 max) wins. Tie: stakes refunded.' : 'Highest score wins (MILLION beats all). Tie: stakes refunded.')
                    : tr('Ton total BOUBAYAH est comparé à 13. MILLION compte 6 (donc « moins de 13 »). 13 pile : mises rendues.',
                        'Your BOUBAYAH total is compared with 13. MILLION counts as 6 (so under 13). Exactly 13: stakes refunded.'),
                style: const TextStyle(color: Colors.white60, fontSize: 12),
              ),
              if (type == 'duel') ...[
                const SizedBox(height: 8),
                DropdownButton<String>(
                  isExpanded: true,
                  dropdownColor: const Color(0xFF0B4A2C),
                  value: target,
                  items: [
                    DropdownMenuItem<String>(
                        value: '',
                        child: Text(tr('Tous mes adversaires', 'All my rivals'), style: const TextStyle(color: Colors.white))),
                    for (final p in targets)
                      DropdownMenuItem<String>(
                          value: '${p['uid']}', child: Text('${p['name']}', style: const TextStyle(color: Colors.white))),
                  ],
                  onChanged: (x) => setS(() => target = x ?? ''),
                ),
              ] else ...[
                const SizedBox(height: 8),
                Row(children: [
                  ChoiceChip(
                    label: Text(tr('Plus de 13', 'Over 13')),
                    selected: over,
                    selectedColor: _gold,
                    onSelected: (_) => setS(() => over = true),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: Text(tr('Moins de 13', 'Under 13')),
                    selected: !over,
                    selectedColor: _gold,
                    onSelected: (_) => setS(() => over = false),
                  ),
                ]),
              ],
              const SizedBox(height: 8),
              TextField(
                controller: amountCtrl,
                keyboardType: TextInputType.number,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
                decoration: InputDecoration(
                  labelText: tr('Mise du pari (FCFA)', 'Bet amount (FCFA)'),
                  labelStyle: const TextStyle(color: Colors.white60),
                  filled: true,
                  fillColor: Colors.white.withOpacity(0.1),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFE5262B),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  onPressed: () {
                    final amount = int.tryParse(amountCtrl.text.trim()) ?? 0;
                    if (amount < Wallet.minStake) {
                      ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(
                          content: Text(tr('Mise minimum : ${_fcfa(Wallet.minStake)}', 'Minimum: ${_fcfa(Wallet.minStake)}'))));
                      return;
                    }
                    Navigator.of(ctx).pop();
                    _do(() => Wallet.cardsBetPropose(
                          gameId: widget.gameId,
                          type: type,
                          amount: amount,
                          targetUid: type == 'duel' && target.isNotEmpty ? target : null,
                          over: over,
                        ));
                  },
                  child: Text(tr('Proposer le pari', 'Offer the bet'), style: const TextStyle(fontWeight: FontWeight.w900)),
                ),
              ),
            ]),
          ),
        );
      }),
    );
    amountCtrl.dispose();
  }

  Widget _tiahCards(Map<String, dynamic> p, bool show) {
    final cards = _cardsOf(p['cards']);
    if (show && cards.isNotEmpty) {
      return Wrap(spacing: 5, runSpacing: 5, children: [
        for (var i = 0; i < cards.length; i++)
          _PopIn(
            key: ValueKey('${p['uid']}-${cards[i].v}-${cards[i].suit}'),
            delayMs: i >= 2 ? i * 450 - 900 : 0,
            child: _CardView(card: cards[i], w: 40),
          ),
      ]);
    }
    final n = (p['count'] as num?)?.toInt() ?? 2;
    return Row(children: [for (var i = 0; i < n; i++) Padding(padding: const EdgeInsets.only(right: 5), child: _CardView(card: null, up: false, w: 40))]);
  }

  Widget _boubaCards(Map<String, dynamic> p, bool open) {
    final plain = _cardsOf(p['plain']);
    final bouba = _cardsOf(p['bouba']);
    final mine = '${p['uid']}' == _me;
    return Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
      for (var i = 0; i < ((p['count'] as num?)?.toInt() ?? 3); i++)
        Padding(
          padding: const EdgeInsets.only(right: 3),
          child: _CardView(card: i < plain.length ? plain[i] : null, up: i < plain.length, w: 28),
        ),
      const Spacer(),
      for (var i = 0; i < 2; i++)
        Padding(
          padding: const EdgeInsets.only(left: 6),
          child: Opacity(
            opacity: mine && !open ? 0.8 : 1,
            child: _CardView(card: i < bouba.length ? bouba[i] : null, up: i < bouba.length, w: 50),
          ),
        ),
    ]);
  }
}


// ======================================================================
// FAP-FAP : 2 à 4 joueurs, 31 cartes (3 à 10, sans le 10 de pique), 5 plis
// ======================================================================
// Chaque joueur reçoit 5 cartes (3 puis 2). Le 1er après le distributeur entame ;
// il faut fournir la famille demandée si on en a. Le plus haut de la famille
// demandée gagne le pli et entame le suivant. Les cartes jouées restent étalées
// devant leur propriétaire. Mise bloquée : 2 × M. Victoire normale : le vainqueur
// gagne M de chaque adversaire. Corat : gain doublé (2 × M de chaque adversaire).
// En ligne, le serveur est l'arbitre (il garde les mains secrètes).

String _fapRuleText(String r) {
  switch (r) {
    case 'four7':
      return tr('Les 4 cartes de 7', 'The four 7s');
    case 'sum16':
      return tr('Total 16 (quatre 3 et un 4)', 'Total 16 (four 3s and a 4)');
    case 'four':
      return tr('4 cartes du même numéro', 'Four of a kind');
    case 'three7':
      return tr('3 cartes de 7', 'Three 7s');
    case 'le21':
      return tr('Total de 21 ou moins', 'Total of 21 or less');
    case 'last3':
      return tr('Dernier pli gagné avec un 3', 'Last trick won with a 3');
    case 'last':
      return tr('Dernier pli gagné', 'Last trick won');
  }
  return '';
}

class _FapPlay {
  const _FapPlay(this.seat, this.card);

  final int seat;
  final _Card card;
}

class _FapCombo {
  const _FapCombo(this.corat, this.rule, this.rank);

  final bool corat;
  final String rule;

  /// Plus petit = plus fort (4 identiques : par numéro, puis 3 sept, puis total <= 21).
  final int rank;
}

/// Combinaison gagnante d'une main de 5 cartes, ou null.
_FapCombo? _fapCombo(List<_Card> hand) {
  if (hand.length != 5) return null;
  final cnt = <int, int>{};
  var total = 0;
  for (final c in hand) {
    total += c.v;
    cnt[c.v] = (cnt[c.v] ?? 0) + 1;
  }
  if ((cnt[7] ?? 0) >= 4) return const _FapCombo(true, 'four7', 0);
  if (total == 16 && cnt[3] == 4 && cnt[4] == 1) return const _FapCombo(true, 'sum16', 1);
  var four = 0;
  cnt.forEach((v, k) {
    if (k >= 4 && (four == 0 || v < four)) four = v;
  });
  if ((cnt[7] ?? 0) >= 3) return const _FapCombo(false, 'three7', 2);
  if (four > 0) return _FapCombo(false, 'four', 10 + four);
  if (total <= 21) return const _FapCombo(false, 'le21', 200);
  return null;
}

bool _fapBetter(_FapCombo a, _FapCombo b) {
  if (a.corat != b.corat) return a.corat;
  return a.rank < b.rank;
}

/// Cartes jouables : la famille demandée si on en possède, sinon toute la main.
List<_Card> _fapLegal(List<_Card> hand, List<_FapPlay> trick) {
  if (trick.isEmpty) return List<_Card>.of(hand);
  final lead = trick.first.card.suit;
  final same = hand.where((c) => c.suit == lead).toList();
  return same.isEmpty ? List<_Card>.of(hand) : same;
}

Widget _fapPlayed(List<_Card> cards, {double w = 50}) => Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [for (final c in cards) _CardView(card: c, w: w)],
    );

/// Ordre des sièges : moi en bas, puis dans le sens des aiguilles d'une montre.
List<int> _feltOrder(List players, String me) {
  final n = players.length;
  var start = players.indexWhere((p) => '${(p as Map)['uid']}' == me);
  if (start < 0) start = 0;
  return [for (var k = 0; k < n; k++) (start + k) % n];
}

/// Cartes posées devant un joueur, légèrement chevauchées.
Widget _fanPlayed(List<_Card> cards, {double w = 30}) {
  if (cards.isEmpty) return SizedBox(height: w * 1.42);
  final step = w * 0.5;
  return SizedBox(
    width: w + step * (cards.length - 1),
    height: w * 1.42,
    child: Stack(children: [
      for (var i = 0; i < cards.length; i++)
        Positioned(left: i * step, child: _CardView(card: cards[i], w: w)),
    ]),
  );
}

/// Un siège autour de la table : pastille (avatar + nom) et cartes jouées devant le joueur.
Widget _feltSeat({
  required String name,
  required Color color,
  required bool mine,
  required bool isTurn,
  required bool win,
  List<Widget> badges = const [],
  List<_Card> played = const [],
  List<_Card> hand = const [],
  _Card? early,
  bool dim = false,
}) {
  final cw = mine ? 36.0 : 28.0;
  final pill = Container(
    padding: const EdgeInsets.fromLTRB(3, 3, 10, 3),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(22),
      gradient: LinearGradient(colors: [color, Color.lerp(color, Colors.black, 0.45)!]),
      border: Border.all(color: win ? _gold : (isTurn ? Colors.white : Colors.white24), width: isTurn || win ? 2.5 : 1.5),
      boxShadow: isTurn ? const [BoxShadow(color: Colors.white54, blurRadius: 10)] : null,
    ),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      const CircleAvatar(
          radius: 12, backgroundColor: Colors.white, child: Icon(Icons.person, size: 18, color: Color(0xFF333333))),
      const SizedBox(width: 6),
      Flexible(
        child: Text(mine ? '$name (${tr('toi', 'you')})' : name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
      ),
      ...badges,
    ]),
  );
  final cards = Column(mainAxisSize: MainAxisSize.min, children: [
    _fanPlayed(played, w: cw),
    if (early != null)
      Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(tr('d\'avance ', 'ahead '), style: const TextStyle(color: _goldSoft, fontSize: 10, fontWeight: FontWeight.w800)),
          _CardView(card: early, w: 22),
        ]),
      ),
    if (hand.isNotEmpty)
      Padding(
        padding: const EdgeInsets.only(top: 4),
        child: _fanPlayed(hand, w: 22),
      ),
  ]);
  return Opacity(
    opacity: dim ? 0.45 : 1,
    child: Column(mainAxisSize: MainAxisSize.min, children: mine ? [cards, const SizedBox(height: 4), pill] : [pill, const SizedBox(height: 4), cards]),
  );
}

/// Table de jeu en tapis vert : moi en bas, les autres autour (gauche, haut, droite).
class _FeltTable extends StatelessWidget {
  const _FeltTable({required this.seats, this.center});

  final List<Widget> seats; // seats[0] = moi
  final Widget? center;

  @override
  Widget build(BuildContext context) {
    if (seats.isEmpty) return const SizedBox.shrink();
    final others = seats.sublist(1);
    Widget? left, right;
    var top = <Widget>[];
    if (others.length == 1) {
      top = [others[0]];
    } else if (others.length == 2) {
      left = others[0];
      right = others[1];
    } else if (others.length == 3) {
      left = others[0];
      top = [others[1]];
      right = others[2];
    } else if (others.length >= 4) {
      left = others.first;
      right = others.last;
      top = others.sublist(1, others.length - 1);
    }
    final mid = center ?? const SizedBox(width: 8);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(60),
        gradient: const RadialGradient(colors: [Color(0xFF23B070), Color(0xFF127C4B)], radius: 0.9),
        border: Border.all(color: const Color(0xFF8A5A2B), width: 7),
        boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 10, offset: Offset(0, 4))],
      ),
      child: Column(children: [
        if (top.isNotEmpty)
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final t in top) Expanded(child: Center(child: t)),
          ]),
        if (left != null || right != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
              Expanded(child: Center(child: left ?? const SizedBox.shrink())),
              mid,
              Expanded(child: Center(child: right ?? const SizedBox.shrink())),
            ]),
          )
        else
          Padding(padding: const EdgeInsets.symmetric(vertical: 14), child: Center(child: mid)),
        seats.first,
      ]),
    );
  }
}


// ----------------------------------------------------------------------
// FAP-FAP : en ligne
// ----------------------------------------------------------------------

String _acRuleText(String r) {
  switch (r) {
    case 'three7':
      return tr('Trois 7 à la distribution', 'Three 7s on the deal');
    case 'three7p':
      return tr('Trois 7 (un 7 pris au milieu)', 'Three 7s (a 7 taken from the middle)');
    case 'king':
      return tr('THREE OF KING : trois cartes du même numéro', 'THREE OF KING: three of a kind');
    case 'ten':
      return tr('Total de 10 à la distribution', 'Total of 10 on the deal');
    case 'eleven':
      return tr('Total de 11 à la distribution', 'Total of 11 on the deal');
    case 'corat3':
      return tr('CORAT du 3 : seul de la famille', 'CORAT with the 3: only card of the suit');
    case 'thoux':
      return tr('THOUX : deux as restants', 'THOUX: two aces left');
    case 'thiah':
      return tr('THIAH : 21 points', 'THIAH: 21 points');
    case 'total':
      return tr('Meilleur total', 'Best total');
    case 'forfeit':
      return tr('Les autres joueurs ont abandonné', 'The other players quit');
  }
  return '';
}

// ----------------------------------------------------------------------
// ANTI-COTE : en ligne
// ----------------------------------------------------------------------

class AntiCoteOnlineRoom extends StatefulWidget {
  const AntiCoteOnlineRoom({super.key, required this.gameId, this.initial});

  final String gameId;

  /// Vue déjà reçue à la création / à l'entrée : la salle s'affiche tout de suite.
  final Map<String, dynamic>? initial;

  @override
  State<AntiCoteOnlineRoom> createState() => _AntiCoteOnlineRoomState();
}

class _AntiCoteOnlineRoomState extends State<AntiCoteOnlineRoom> with WidgetsBindingObserver {
  final _Reveal _rev = _Reveal();
  bool _revealed(Map<String, dynamic> v) => _rev.check(v, () {
        if (mounted) setState(() {});
      });
  final Sfx _sfx = Sfx();
  Timer? _pollT;
  Timer? _tickT;
  Map<String, dynamic>? _v;
  DateTime _rx = DateTime.now();
  bool _busy = false;
  String? _err;
  String? _dealtFor;
  int _lastCount = 0;
  final Set<String> _sounded = {};
  final String _me = FirebaseAuth.instance.currentUser?.uid ?? '';
  Timer? _geoT;
  String? _geoWarn; // problème de localisation à afficher
  int _geoTick = 0;
  bool _hidden = false; // appli en arrière-plan / onglet masqué : la main est cachée

  /// Anti-triche : sur Android, la capture d'écran et l'enregistrement sont bloqués
  /// tant que la salle est ouverte. (Sur le web, le navigateur ne le permet pas.)
  Future<void> _protect(bool on) async {
    try {
      if (on) {
        await ScreenProtector.preventScreenshotOn();
      } else {
        await ScreenProtector.preventScreenshotOff();
      }
    } catch (_) {}
  }

  /// Position à jour : toutes les 30 s dans la salle d'attente, toutes les 60 s en manche.
  Future<void> _geoRefresh() async {
    final v = _v;
    if (v == null || v['over'] == true) return;
    if (((v['maxPlayers'] as num?)?.toInt() ?? 4) < 3) return; // à 2 joueurs : pas de géolocalisation
    final st = '${v['status']}';
    if (st == 'playing') {
      _geoTick++;
      if (_geoTick % 2 != 0) return;
    } else if (st != 'waiting') {
      return;
    }
    try {
      final loc = await GeoGuard.position();
      await Wallet.cardsLoc(widget.gameId, loc);
      if (mounted && _geoWarn != null) setState(() => _geoWarn = null);
    } on GeoException catch (e) {
      if (mounted) setState(() => _geoWarn = e.message);
    } on WalletException catch (e) {
      if (mounted && !e.message.contains('GEO_REQUIRED')) setState(() => _geoWarn = e.message);
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final hide = state != AppLifecycleState.resumed;
    if (hide != _hidden && mounted) setState(() => _hidden = hide);
  }

  String get _myName {
    for (final p in (_v?['players'] as List? ?? [])) {
      final m = p as Map;
      if (m['uid'] == _me) return '${m['name']}';
    }
    return FirebaseAuth.instance.currentUser?.displayName ?? 'Katika';
  }

  /// Filigrane : ton nom sur tout l'écran, pour décourager le partage de captures.
  Widget _watermark() {
    final tag = '$_myName · ANTI-COTE · ${_me.length > 6 ? _me.substring(0, 6) : _me}   ';
    return IgnorePointer(
      child: ClipRect(
        child: Stack(children: [
          for (var i = 0; i < 9; i++)
            Positioned(
              left: -60,
              right: -60,
              top: 10.0 + i * 100,
              child: Transform.rotate(
                angle: -0.35,
                child: Center(
                  child: Text(tag * 2,
                      style: TextStyle(
                          color: Colors.white.withOpacity(0.10), fontSize: 15, fontWeight: FontWeight.w900)),
                ),
              ),
            ),
        ]),
      ),
    );
  }

  Widget _geoBanner() => _geoWarn == null
      ? const SizedBox.shrink()
      : Container(
          width: double.infinity,
          margin: const EdgeInsets.fromLTRB(14, 0, 14, 8),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: const Color(0xFF8E2A22), borderRadius: BorderRadius.circular(12)),
          child: Text('📍 $_geoWarn', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12)),
        );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _protect(true);
    _geoT = Timer.periodic(const Duration(seconds: 30), (_) => _geoRefresh());
    if (widget.initial != null) {
      _v = widget.initial;
      _rx = DateTime.now();
    }
    _fetch();
    _pollT = Timer.periodic(const Duration(milliseconds: 800), (_) => _smartPoll());
    _tickT = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _v != null && _v!['over'] != true) setState(() {});
    });
  }

  @override
  void dispose() {
    _rev.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _protect(false);
    _geoT?.cancel();
    _pollT?.cancel();
    _tickT?.cancel();
    super.dispose();
  }

  int _tableCount(Map<String, dynamic> v) {
    var n = 0;
    for (final p in (v['players'] as List? ?? [])) {
      n += ((p as Map)['table'] as List?)?.length ?? 0;
    }
    return n;
  }

  String _holdId = '';
  DateTime _holdUntil = DateTime(2000);

  void _set(Map<String, dynamic> v) {
    if (!mounted) return;
    final cnt = _tableCount(v);
    final id = '${v['id']}';
    if (_v == null && v['status'] != 'waiting' && (cnt > 0 || v['over'] == true)) _dealtFor = id;
    if (_v != null && cnt > _lastCount) _sfx.cardPlay();
    final firstOver = v['over'] == true && _sounded.add(id) && _v != null;
    if (firstOver) {
      // Le dernier total reste affiché 2 s avant le résultat final.
      _holdId = id;
      _holdUntil = DateTime.now().add(const Duration(seconds: 1));
      Timer(const Duration(seconds: 1), () {
        if (!mounted) return;
        setState(() {});
        _playResultSound(_sfx, v, _me);
      });
    }
    _lastCount = cnt;
    setState(() {
      _v = v;
      _rx = DateTime.now();
      _err = null;
    });
  }

  // Rafraîchissement adapté : rapide quand on attend le coup d'un adversaire, lent à son propre tour.
  int _pollTick = 0;
  void _smartPoll() {
    _pollTick++;
    final v = _v;
    final playing = v != null && v['status'] == 'playing' && v['over'] != true;
    final mine = playing && '${v['turnUid']}' == _me;
    final every = mine ? 5 : (playing ? 1 : 2);
    if (_pollTick % every == 0) _fetch();
  }

  Future<void> _fetch() async {
    if (_busy) return;
    try {
      _set(await Wallet.cardsGet(widget.gameId));
    } catch (e) {
      if (mounted && _v == null) setState(() => _err = Wallet.errorText(e));
    }
  }

  int _flyCode = -1; // carte en train de partir vers la table (réponse instantanée)

  void _playCard(_Card c) {
    if (_busy) return;
    _sfx.cardPlay();
    setState(() => _flyCode = c.code);
    _do(() => Wallet.cardsPlay(widget.gameId, c.code)).whenComplete(() {
      if (mounted) setState(() => _flyCode = -1);
    });
  }

  Future<void> _do(Future<Map<String, dynamic>> Function() f) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      _set(await f());
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(Wallet.errorText(e))));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _goNext(Future<Map<String, dynamic>> Function() f) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final r = await f();
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => AntiCoteOnlineRoom(gameId: r['id'] as String)),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(Wallet.errorText(e))));
      }
    }
  }

  Future<void> _leave() async {
    final v = _v;
    if (v != null && v['status'] == 'waiting') {
      try {
        await Wallet.cardsLeave(widget.gameId);
      } catch (_) {}
    }
    if (mounted) Navigator.of(context).pop();
  }

  Widget _shell(Widget child, {Widget? overlay}) => Scaffold(
        body: Stack(children: [
          Container(
            width: double.infinity,
            height: double.infinity,
            decoration: _felt,
            child: SafeArea(child: child),
          ),
          if (_v != null && _v!['status'] != 'waiting') Positioned.fill(child: _watermark()),
          if (overlay != null) Positioned.fill(child: overlay),
        ]),
      );

  Widget _bar(Map<String, dynamic> v) {
    final stake = (v['stake'] as num?)?.toInt() ?? 0;
    return Row(children: [
      IconButton(
        // Sortir de l'écran ne supprime PAS la partie : elle reste ouverte.
        // Pour la supprimer, utiliser le bouton « Supprimer la partie ».
        onPressed: () => Navigator.of(context).maybePop(),
        icon: const Icon(Icons.arrow_back, color: Colors.white),
      ),
      const GameInfoButton(gameKey: 'anticote'),
      Expanded(
        child: Text(
          'ANTI-COTE · ${tr('manche', 'round')} ${v['round']}${stake > 0 ? ' · ${_fcfa(stake)}' : ''} · ID ${_gid(v)}',
          style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900),
        ),
      ),
    ]);
  }

  int get _secLeft {
    final ms = (_v!['turnLeftMs'] as num?)?.toInt() ?? 0;
    final left = ms - DateTime.now().difference(_rx).inMilliseconds;
    return left <= 0 ? 0 : (left / 1000).ceil();
  }

  @override
  Widget build(BuildContext context) {
    final v = _v;
    if (v == null) {
      return _shell(Center(
        child: _err != null
            ? Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(_err!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
                  TextButton(onPressed: _fetch, child: Text(tr('Réessayer', 'Retry'))),
                ]),
              )
            : const CircularProgressIndicator(color: _gold),
      ));
    }
    final status = '${v['status']}';
    if (status == 'cancelled') {
      return _shell(Center(child: Text(tr('Salle fermée', 'Room closed'), style: const TextStyle(color: Colors.white))));
    }
    if (status == 'waiting') {
      final pl = (v['players'] as List?)?.length ?? 0;
      return _shell(JoinBell(count: pl, isHost: v['hostUid'] == _me, child: _lobby(v)));
    }
    final id = '${v['id']}';
    Widget? overlay;
    if (_dealtFor != id) {
      final plv = [for (final p in v['players'] as List) Map<String, dynamic>.from(p as Map)];
      final seq = [for (final u in (v['seq'] as List? ?? [])) '$u'];
      final names = [
        for (final u in seq) _firstOf(plv.where((p) => p['uid'] == u).map((p) => '${p['name']}')) ?? '?',
      ];
      overlay = _DealOverlay(
        names: names.isEmpty ? [for (final p in plv) '${p['name']}'] : names,
        batches: const [3],
        grouped: true,
        deckSize: 35,
        fast: true,
        labels: [tr('Distribution · 3 cartes chacun', 'Deal · 3 cards each')],
        sfx: _sfx,
        onDone: () {
          if (mounted) setState(() => _dealtFor = id);
        },
      );
    }
    final holding = v['over'] == true && _holdId == id && DateTime.now().isBefore(_holdUntil);
    final shown = holding ? <String, dynamic>{...v, 'over': false, 'winnerUids': <dynamic>[]} : v;
    return _shell(_tableWithBurst(shown), overlay: overlay);
  }

  // ------------------------------------------------------------ salle d'attente

  Widget _lobby(Map<String, dynamic> v) =>
      KatikaBackdrop(vivid: true, child: _lobbyBody(v));

  Widget _lobbyBody(Map<String, dynamic> v) {
    final players = [for (final p in v['players'] as List) Map<String, dynamic>.from(p as Map)];
    final stake = (v['stake'] as num?)?.toInt() ?? 0;
    final max = (v['maxPlayers'] as num?)?.toInt() ?? 4;
    final dealer = '${v['dealerUid']}';
    final canStart = v['canStart'] == true;
    final dealerName = _firstOf(players.where((p) => p['uid'] == dealer).map((p) => '${p['name']}'));
    return Column(children: [
      _bar(v),
      _geoBanner(),
      Expanded(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          children: [
            WaitingHero(
              since: null,
              count: players.length,
              max: max,
              names: [for (final p in players) '${p['name']}'],
              colors: _seatColors,
              meName: [for (final p in players) if (p['uid'] == _me) '${p['name']}'].isEmpty
                  ? null
                  : [for (final p in players) if (p['uid'] == _me) '${p['name']}'].first,
            ),
            const SizedBox(height: 12),
            _DuelPanel(gameId: widget.gameId, view: v, me: _me, tchek: false, onChanged: _fetch),
            _ChatPanel(gameId: widget.gameId, view: v, me: _me, onChanged: _fetch),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(18)),
              child: Column(children: [
                Text(tr('Code de la salle', 'Room code'), style: const TextStyle(color: Colors.white70, fontSize: 12)),
                GestureDetector(
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: '${v['code']}'));
                    ScaffoldMessenger.of(context)
                        .showSnackBar(SnackBar(content: Text(tr('Code copié', 'Code copied'))));
                  },
                  child: Text('${v['code']}',
                      style: const TextStyle(color: _gold, fontSize: 36, fontWeight: FontWeight.w900, letterSpacing: 6)),
                ),
                Text(tr('Touche le code pour le copier et invite tes amis', 'Tap the code to copy it and invite friends'),
                    style: const TextStyle(color: Colors.white54, fontSize: 11)),
                const SizedBox(height: 6),
                if (max >= 3) ...[
                  Text(
                    tr('📍 Localisation obligatoire · 150 m minimum entre deux joueurs', '📍 Location required · at least 150 m between players'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: _goldSoft, fontSize: 11, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                ],
                Text(
                  stake > 0
                      ? tr('Mise ${_fcfa(stake)} · bloqué ${_fcfa(stake * 2)} par joueur',
                          'Stake ${_fcfa(stake)} · ${_fcfa(stake * 2)} locked per player')
                      : tr('Partie gratuite', 'Free game'),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                ),
                if (stake > 0)
                  Text(
                    tr('Le vainqueur prend la cagnotte. CORAT : chaque adversaire paie 2 mises. Égalité : tous rejouent, les Koratés (moins de 18) doublent.',
                        'Winner takes the jackpot. CORAT: each opponent pays 2 stakes. Tie: all replay, Koraté players (under 18) double.'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: _goldSoft, fontSize: 11),
                  ),
              ]),
            ),
            ShareMenuButton(collection: 'cards', gameId: widget.gameId),
            const SizedBox(height: 8),
            if (players.length < 2)
              Text(tr('En attente d\'autres joueurs…', 'Waiting for more players…'),
                  textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
            if (players.length >= 2 && !canStart)
              Text(
                tr('${dealerName ?? 'Le distributeur'} lance la manche.', '${dealerName ?? 'The dealer'} starts the round.'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70),
              ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
        child: Column(children: [
          SizedBox(
            width: double.infinity,
            height: 52,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFEF6C00),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              ),
              onPressed: canStart && !_busy ? () => _do(() => Wallet.cardsStart(widget.gameId)) : null,
              child: Text(
                tr('Lancer la manche (${players.length} joueurs)', 'Start the round (${players.length} players)'),
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
            ),
          ),
          TextButton(
            onPressed: _leave,
            child: Text(
                _v?['hostUid'] == _me
                    ? tr('Supprimer la partie (mise remboursée)', 'Delete game (stake refunded)')
                    : tr('Quitter (mise remboursée)', 'Leave (stake refunded)'),
                style: const TextStyle(color: Colors.white70)),
          ),
        ]),
      ),
    ]);
  }

  // ------------------------------------------------------------ table

  Widget _tableWithBurst(Map<String, dynamic> v) {
    final body = _tableBody(v);
    if (v['over'] != true || _dealtFor != '${v['id']}') return body;
    final players = [for (final p in v['players'] as List) Map<String, dynamic>.from(p as Map)];
    final winners = [for (final w in (v['winnerUids'] as List? ?? [])) '$w'];
    if (winners.isEmpty || winners.length == players.length) return body;
    if (!_revealed(v)) return body;
    final stake = (v['stake'] as num?)?.toInt() ?? 0;
    final prize = (v['prize'] as num?)?.toInt() ?? 0;
    final won = winners.contains(_me);
    final lost = !won && players.any((p) => p['uid'] == _me);
    final nid = ('${v['nextId'] ?? ''}' == 'null') ? '' : '${v['nextId'] ?? ''}';
    final lostAmt = v['corat'] == true ? 0 : stake;
    String nm = '?';
    for (final p in players) {
      if (p['uid'] == winners.first) nm = '${p['name']}';
    }
    final corat = v['corat'] == true;
    final title = won
        ? (corat ? tr('CORAT ! Tu as gagné !', 'CORAT! You won!') : tr('Tu as gagné !', 'You won!'))
        : (corat ? tr('CORAT pour $nm !', 'CORAT for $nm!') : tr('$nm gagne !', '$nm wins!'));
    return Stack(children: [
      body,
      Positioned.fill(
        child: StreamBuilder<int>(
          stream: Wallet.watch(_me),
          builder: (c, s) => _WinBurst(
            key: ValueKey('acburst-${v['id']}'),
            title: lost ? tr('Vous avez perdu', 'You lost') : title,
            lost: lost,
            amount: lost ? lostAmt : (stake > 0 ? prize * winners.length : 0),
            balance: s.hasData ? s.data : null,
            onReplay: !players.any((p) => p['uid'] == _me) ? null : () => _goNext(() => nid.isEmpty ? Wallet.cardsRematch(widget.gameId) : Wallet.cardsJoin(gameId: nid)),
            replayNeed: stake * ((v['game'] == 'fapfap' || v['game'] == 'anticote') ? 2 : 1),
            onBack: () => Navigator.of(context).maybePop(),
            rows: [for (final p in players) _RpRow('${p['name']}', p['uid'] == _me)],
            nextOpened: nid.isNotEmpty,
          ),
        ),
      ),
    ]);
  }

  Widget _tableBody(Map<String, dynamic> v) {
    final players = [for (final p in v['players'] as List) Map<String, dynamic>.from(p as Map)];
    final over = v['over'] == true;
    final turn = '${v['turnUid']}';
    final myTurn = !over && turn == _me;
    final winners = _revealed(v) ? [for (final w in (v['winnerUids'] as List? ?? [])) '$w'] : <String>[];
    String nameOf(String uid) => _firstOf(players.where((p) => p['uid'] == uid).map((p) => '${p['name']}')) ?? '?';
    final stake = (v['stake'] as num?)?.toInt() ?? 0;
    final pot = (v['pot'] as num?)?.toInt() ?? 0;
    final iWon = over && winners.contains(_me);
    final corat = v['corat'] == true;
    final nextId = '${v['nextId']}';
    final phase = '${v['phase']}';
    final fam = (v['fam'] as num?)?.toInt() ?? 0;
    final famSym = const ['♠', '♥', '♦', '♣'][fam % 4];
    final myHand = _cardsOf(v['myHand']);
    final legal = {for (final x in (v['legal'] as List? ?? [])) (x as num).toInt()};
    final trick = [for (final t in (v['trick'] as List? ?? [])) Map<String, dynamic>.from(t as Map)];
    final pile = _cardsOf(v['pileCards']);
    final prize = (v['prize'] as num?)?.toInt() ?? 0;
    final rep = (v['rep'] as num?)?.toInt() ?? 0;
    final tie = v['tieNote'] is Map ? Map<String, dynamic>.from(v['tieNote'] as Map) : null;
    final kor = [for (final k in (v['acKorate'] as List? ?? [])) '$k'];
    final n = players.length;
    Map<String, dynamic>? me;
    for (final p in players) {
      if (p['uid'] == _me) me = p;
    }
    final myLoss = (me?['contrib'] as num?)?.toInt() ?? 0;

    return Column(children: [
      _bar(v),
      _geoBanner(),
      Expanded(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
          children: [
            if (!over)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(children: [
                  Expanded(
                    child: Text(
                      myTurn
                          ? (phase == 'play'
                              ? tr('À toi : joue une carte $famSym', 'Your turn: play a $famSym card')
                              : tr('À toi : ouvre tes cartes', 'Your turn: open your cards'))
                          : tr('Au tour de ${nameOf(turn)}', "${nameOf(turn)}'s turn"),
                      style: TextStyle(color: myTurn ? _gold : Colors.white, fontWeight: FontWeight.w900, fontSize: 17),
                    ),
                  ),
                  Text('⏱ $_secLeft s', style: const TextStyle(color: Colors.white70)),
                ]),
              ),
            if (!over) ...[
              _DuelPanel(gameId: widget.gameId, view: v, me: _me, tchek: false, onChanged: _fetch),
              const SizedBox(height: 8),
            ],
            _ChatPanel(gameId: widget.gameId, view: v, me: _me, onChanged: _fetch),
            if (stake > 0)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(14)),
                child: Row(children: [
                  const Text('💰', style: TextStyle(fontSize: 20)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(tr('Cagnotte : ${_fcfa(pot)}', 'Jackpot: ${_fcfa(pot)}'),
                        style: const TextStyle(color: _gold, fontWeight: FontWeight.w900, fontSize: 16)),
                  ),
                  if (rep > 0)
                    Text(tr('Reprise n°$rep', 'Replay #$rep'),
                        style: const TextStyle(color: _goldSoft, fontWeight: FontWeight.w800)),
                ]),
              ),
            if (rep > 0 && tie != null && !over)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: const Color(0xFF8E2A22), borderRadius: BorderRadius.circular(14)),
                child: Text(
                  tr(
                    'ÉGALITÉ à ${tie['best']} : tout le monde rejoue et remet sa mise'
                        '${((tie['doubled'] as List?) ?? const []).isNotEmpty ? ' — Koratés (moins de 18) : double (${((tie['doubled'] as List).map((u) => nameOf('$u')).join(', '))})' : ''}.'
                        '${((tie['quit'] as List?) ?? const []).isNotEmpty ? ' Abandon (solde insuffisant) : ${((tie['quit'] as List).map((u) => nameOf('$u')).join(', '))}.' : ''}',
                    'TIE at ${tie['best']}: everyone plays again and re-stakes'
                        '${((tie['doubled'] as List?) ?? const []).isNotEmpty ? ' — Koraté (under 18): double (${((tie['doubled'] as List).map((u) => nameOf('$u')).join(', '))})' : ''}.'
                        '${((tie['quit'] as List?) ?? const []).isNotEmpty ? ' Quit (low balance): ${((tie['quit'] as List).map((u) => nameOf('$u')).join(', '))}.' : ''}',
                  ),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12),
                ),
              ),
            if (over && _revealed(v))
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  color: iWon ? const Color(0xFF1B8A3A) : const Color(0xFF8E2A22),
                ),
                child: Column(children: [
                  if (corat)
                    const Text('CORAT !',
                        style: TextStyle(color: _gold, fontSize: 28, fontWeight: FontWeight.w900, letterSpacing: 4)),
                  Text(
                    iWon
                        ? tr('Tu as gagné !', 'You won!')
                        : tr('${winners.isEmpty ? '?' : nameOf(winners.first)} gagne',
                            '${winners.isEmpty ? '?' : nameOf(winners.first)} wins'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w900),
                  ),
                  if (_acRuleText('${v['acRule']}').isNotEmpty)
                    Text(_acRuleText('${v['acRule']}'),
                        textAlign: TextAlign.center, style: const TextStyle(color: _goldSoft, fontWeight: FontWeight.w800)),
                  if (kor.isNotEmpty)
                    Text(
                        tr('Koratés (moins de 18) : ${kor.map(nameOf).join(', ')} paient le CORAT',
                            'Koraté (under 18): ${kor.map(nameOf).join(', ')} pay the CORAT'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white, fontSize: 12)),
                  if (stake > 0 && iWon)
                    Text(tr('+ ${_fcfa(prize)} sur ton compte (cagnotte ${_fcfa(pot)})', '+ ${_fcfa(prize)} to your account (jackpot ${_fcfa(pot)})'),
                        textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
                  if (stake > 0 && !iWon)
                    Text(tr('Perdu : − ${_fcfa(myLoss)} (le reste de ton blocage est rendu)', 'Lost: − ${_fcfa(myLoss)} (the rest of your lock is returned)'),
                        textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
                  Text(tr('Prochain distributeur : ${nameOf('${v['nextDealerUid']}')}', 'Next dealer: ${nameOf('${v['nextDealerUid']}')}'),
                      style: const TextStyle(color: _goldSoft, fontWeight: FontWeight.w800)),
                ]),
              ),
            // cartes du milieu
            if (!over || pile.isNotEmpty)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(16)),
                child: Column(children: [
                  Text(tr('Cartes du milieu · famille demandée $famSym', 'Middle cards · led suit $famSym'),
                      style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  _MiddleStrip(cards: pile),
                ]),
              ),
            // cartes jouées du tour
            if (!over && phase == 'play' && trick.isNotEmpty)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(16)),
                child: Wrap(spacing: 10, runSpacing: 6, children: [
                  for (final t in trick)
                    Column(mainAxisSize: MainAxisSize.min, children: [
                      _PopIn(key: ValueKey('tr-${t['card']}'), child: _CardView(card: _decode((t['card'] as num).toInt()), w: 60)),
                      Text(nameOf('${t['uid']}'), style: const TextStyle(color: Colors.white70, fontSize: 11)),
                    ]),
                ]),
              ),
            _FeltTable(
              center: const _CardView(card: null, up: false, w: 34),
              seats: [for (final i in _feltOrder(players, _me)) _seat(v, players[i], i, turn, winners, over)],
            ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
        child: over
            ? Column(children: [
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFEF6C00),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                    ),
                    onPressed: _busy
                        ? null
                        : () => _goNext(() => nextId.isEmpty
                            ? Wallet.cardsRematch(widget.gameId)
                            : Wallet.cardsJoin(gameId: nextId)),
                    child: Text(
                      nextId.isEmpty
                          ? tr('Manche suivante${stake > 0 ? ' · ${_fcfa(stake * 2)} bloqués' : ''}',
                              'Next round${stake > 0 ? ' · ${_fcfa(stake * 2)} locked' : ''}')
                          : tr('Rejoindre la manche suivante${stake > 0 ? ' · ${_fcfa(stake * 2)} bloqués' : ''}',
                              'Join the next round${stake > 0 ? ' · ${_fcfa(stake * 2)} locked' : ''}'),
                      style: const TextStyle(fontWeight: FontWeight.w900),
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  child: Text(tr('Quitter la table', 'Leave the table'), style: const TextStyle(color: Colors.white70)),
                ),
              ])
            : Column(mainAxisSize: MainAxisSize.min, children: [
                Text(
                  phase == 'play'
                      ? (myTurn
                          ? (legal.length < myHand.length
                              ? tr('Tu dois jouer une carte $famSym', 'You must play a $famSym card')
                              : tr('Pas de $famSym : joue la carte que tu veux', 'No $famSym: play any card'))
                          : tr('Ta main', 'Your hand'))
                      : tr('Ta main (2 cartes restantes)', 'Your hand (2 cards left)'),
                  style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                _FanHand(
                  cards: myHand,
                  legal: legal,
                  canPlay: phase == 'play' && myTurn && !_busy,
                  fly: _flyCode,
                  hidden: _hidden,
                  onPlay: _playCard,
                ),
                if (phase == 'open' && myTurn)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFEF6C00),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                        ),
                        onPressed: _busy ? null : () => _do(() => Wallet.cardsOpen(widget.gameId)),
                        child: Text(tr('Ouvrir mes cartes', 'Open my cards'), style: const TextStyle(fontWeight: FontWeight.w900)),
                      ),
                    ),
                  ),
              ]),
      ),
    ]);
  }

  Widget _seat(Map<String, dynamic> v, Map<String, dynamic> p, int idx, String turn, List<String> winners, bool over) {
    final uid = '${p['uid']}';
    final mine = uid == _me;
    final isTurn = !over && uid == turn;
    final win = over && winners.contains(uid);
    final left = (p['count'] as num?)?.toInt() ?? 0;
    final total = (p['total'] as num?)?.toInt();
    final out = p['out'] == true;
    return _feltSeat(
      name: '${p['name']}${out ? ' · ${tr('abandon', 'out')}' : ''}',
      color: _seatColors[idx % 6],
      mine: mine,
      isTurn: isTurn,
      win: win,
      dim: out,
      badges: [
        if (isTurn) const Text(' ⏳', style: TextStyle(fontSize: 14)),
        if (win) const Text(' 🏆', style: TextStyle(fontSize: 16)),
        if (total != null)
          Text('  $total${total < 18 ? ' · Korate' : ''}',
              style: TextStyle(color: total < 18 ? _goldSoft : Colors.white, fontWeight: FontWeight.w900, fontSize: 12)),
        if (!over && total == null) Text('  🂠$left', style: const TextStyle(color: Colors.white70, fontSize: 11)),
      ],
      played: _cardsOf(p['table']),
      hand: _cardsOf(p['cards']),
    );
  }
}

class TchekOnlineRoom extends StatefulWidget {
  const TchekOnlineRoom({super.key, required this.gameId, this.initial});

  final String gameId;

  /// Vue déjà reçue à la création / à l'entrée : la salle s'affiche tout de suite.
  final Map<String, dynamic>? initial;

  @override
  State<TchekOnlineRoom> createState() => _TchekOnlineRoomState();
}

class _TchekOnlineRoomState extends State<TchekOnlineRoom> with WidgetsBindingObserver {
  final _Reveal _rev = _Reveal();
  bool _revealed(Map<String, dynamic> v) => _rev.check(v, () {
        if (mounted) setState(() {});
      });
  final Sfx _sfx = Sfx();
  Timer? _pollT;
  Timer? _tickT;
  Map<String, dynamic>? _v;
  DateTime _rx = DateTime.now();
  bool _busy = false;
  String? _err;
  String? _dealtFor;
  // Pioche lente : nombre de cartes de chaque joueur à la dernière image, et envols en cours.
  final Map<String, int> _prevCnt = {};
  String _cntFor = '';
  List<MapEntry<String, int>> _drawJobs = [];
  int _drawSeq = 0;
  int _lastCount = 0;
  String _lastSig = '';
  bool _selfSound = false; // son déjà joué pour mon propre coup

  String _evSig(Map<String, dynamic> v) {
    final e = v['evt'] as List?;
    if (e == null || e.isEmpty) return '';
    final m = e.last as Map;
    return '${e.length}|${m['k']}|${m['u']}|${m['c']}|${m['n']}';
  }

  /// Un son par action : carte posée, pioche, TCHEK, pénalité.
  void _eventSound(Map<String, dynamic> v) {
    final e = v['evt'] as List?;
    if (e == null || e.isEmpty) return;
    final m = e.last as Map;
    if (_selfSound && '${m['u']}' == _me) {
      _selfSound = false;
      return;
    }
    switch ('${m['k']}') {
      case 'play':
        _sfx.cardPlay();
        break;
      case 'draw':
      case 'aceDraw':
        _sfx.cardDraw();
        break;
      case 'tchek':
        _sfx.tchek();
        break;
      case 'pen':
      case 'late':
      case 'out':
        _sfx.penalty();
        break;
      default:
        _sfx.land();
    }
  }
  final Set<String> _sounded = {};
  final String _me = FirebaseAuth.instance.currentUser?.uid ?? '';
  Timer? _geoT;
  String? _geoWarn; // problème de localisation à afficher
  int _geoTick = 0;
  bool _hidden = false; // appli en arrière-plan / onglet masqué : la main est cachée

  /// Anti-triche : sur Android, la capture d'écran et l'enregistrement sont bloqués
  /// tant que la salle est ouverte. (Sur le web, le navigateur ne le permet pas.)
  Future<void> _protect(bool on) async {
    try {
      if (on) {
        await ScreenProtector.preventScreenshotOn();
      } else {
        await ScreenProtector.preventScreenshotOff();
      }
    } catch (_) {}
  }

  /// Position à jour : toutes les 30 s dans la salle d'attente, toutes les 60 s en manche.
  Future<void> _geoRefresh() async {
    final v = _v;
    if (v == null || v['over'] == true) return;
    if (((v['maxPlayers'] as num?)?.toInt() ?? 4) < 3) return; // à 2 joueurs : pas de géolocalisation
    final st = '${v['status']}';
    if (st == 'playing') {
      _geoTick++;
      if (_geoTick % 2 != 0) return;
    } else if (st != 'waiting') {
      return;
    }
    try {
      final loc = await GeoGuard.position();
      await Wallet.cardsLoc(widget.gameId, loc);
      if (mounted && _geoWarn != null) setState(() => _geoWarn = null);
    } on GeoException catch (e) {
      if (mounted) setState(() => _geoWarn = e.message);
    } on WalletException catch (e) {
      if (mounted && !e.message.contains('GEO_REQUIRED')) setState(() => _geoWarn = e.message);
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final hide = state != AppLifecycleState.resumed;
    if (hide != _hidden && mounted) setState(() => _hidden = hide);
  }

  String get _myName {
    for (final p in (_v?['players'] as List? ?? [])) {
      final m = p as Map;
      if (m['uid'] == _me) return '${m['name']}';
    }
    return FirebaseAuth.instance.currentUser?.displayName ?? 'Katika';
  }

  /// Filigrane : ton nom sur tout l'écran, pour décourager le partage de captures.
  Widget _watermark() {
    final tag = '$_myName · TCHEK GAMES · ${_me.length > 6 ? _me.substring(0, 6) : _me}   ';
    return IgnorePointer(
      child: ClipRect(
        child: Stack(children: [
          for (var i = 0; i < 9; i++)
            Positioned(
              left: -60,
              right: -60,
              top: 10.0 + i * 100,
              child: Transform.rotate(
                angle: -0.35,
                child: Center(
                  child: Text(tag * 2,
                      style: TextStyle(
                          color: Colors.white.withOpacity(0.10), fontSize: 15, fontWeight: FontWeight.w900)),
                ),
              ),
            ),
        ]),
      ),
    );
  }

  Widget _geoBanner() => _geoWarn == null
      ? const SizedBox.shrink()
      : Container(
          width: double.infinity,
          margin: const EdgeInsets.fromLTRB(14, 0, 14, 8),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: const Color(0xFF8E2A22), borderRadius: BorderRadius.circular(12)),
          child: Text('📍 $_geoWarn', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12)),
        );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _protect(true);
    _geoT = Timer.periodic(const Duration(seconds: 30), (_) => _geoRefresh());
    if (widget.initial != null) {
      _v = widget.initial;
      _rx = DateTime.now();
    }
    _fetch();
    _pollT = Timer.periodic(const Duration(milliseconds: 300), (_) => _smartPoll());
    _tickT = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _v != null && _v!['over'] != true) setState(() {});
    });
  }

  @override
  void dispose() {
    _rev.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _protect(false);
    _geoT?.cancel();
    _pollT?.cancel();
    _tickT?.cancel();
    super.dispose();
  }

  int _tableCount(Map<String, dynamic> v) => (v['evt'] as List?)?.length ?? 0;

  void _set(Map<String, dynamic> v) {
    if (!mounted) return;
    final cnt = _tableCount(v);
    final id = '${v['id']}';
    if (_v == null && v['status'] != 'waiting' && (cnt > 0 || v['over'] == true)) _dealtFor = id;
    if (_v != null && (cnt > _lastCount || _evSig(v) != _lastSig)) _eventSound(v);
    _lastSig = _evSig(v);
    if (v['over'] == true && _sounded.add(id) && _v != null) {
      _playResultSound(_sfx, v, _me);
    }
    _lastCount = cnt;
    setState(() {
      _v = v;
      _rx = DateTime.now();
      _err = null;
    });
  }

  // Rafraîchissement adapté : rapide quand on attend le coup d'un adversaire, lent à son propre tour.
  int _pollTick = 0;
  void _smartPoll() {
    _pollTick++;
    final v = _v;
    final playing = v != null && v['status'] == 'playing' && v['over'] != true;
    final mine = playing && '${v['turnUid']}' == _me;
    // Tour adverse : toutes les 300 ms ; à mon tour : toutes les 3 s.
    final every = mine ? 10 : (playing ? 1 : 4);
    if (_pollTick % every == 0) _fetch();
  }

  Future<void> _fetch() async {
    if (_busy) return;
    try {
      _set(await Wallet.cardsGet(widget.gameId));
    } catch (e) {
      if (mounted && _v == null) setState(() => _err = Wallet.errorText(e));
    }
  }

  Future<void> _do(Future<Map<String, dynamic>> Function() f) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      _set(await f());
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(Wallet.errorText(e))));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _goNext(Future<Map<String, dynamic>> Function() f) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final r = await f();
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => TchekOnlineRoom(gameId: r['id'] as String)),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(Wallet.errorText(e))));
      }
    }
  }

  Future<void> _leave() async {
    final v = _v;
    if (v != null && v['status'] == 'waiting') {
      try {
        await Wallet.cardsLeave(widget.gameId);
      } catch (_) {}
    }
    if (mounted) Navigator.of(context).pop();
  }

  Widget _shell(Widget child, {Widget? overlay}) => Scaffold(
        body: Stack(children: [
          Container(
            width: double.infinity,
            height: double.infinity,
            decoration: _felt,
            child: SafeArea(child: child),
          ),
          if (_v != null && _v!['status'] != 'waiting') Positioned.fill(child: _watermark()),
          if (overlay != null) Positioned.fill(child: overlay),
        ]),
      );

  Widget _bar(Map<String, dynamic> v) {
    final stake = (v['stake'] as num?)?.toInt() ?? 0;
    return Row(children: [
      IconButton(
        // Sortir de l'écran ne supprime PAS la partie : elle reste ouverte.
        // Pour la supprimer, utiliser le bouton « Supprimer la partie ».
        onPressed: () => Navigator.of(context).maybePop(),
        icon: const Icon(Icons.arrow_back, color: Colors.white),
      ),
      const GameInfoButton(gameKey: 'tchek'),
      Expanded(
        child: Text(
          'TCHEK GAMES · ${tr('manche', 'round')} ${v['round']}${stake > 0 ? ' · ${_fcfa(stake)}' : ''} · ID ${_gid(v)}',
          style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900),
        ),
      ),
    ]);
  }

  int get _secLeft {
    final ms = (_v!['turnLeftMs'] as num?)?.toInt() ?? 0;
    final left = ms - DateTime.now().difference(_rx).inMilliseconds;
    return left <= 0 ? 0 : (left / 1000).ceil();
  }

  @override
  Widget build(BuildContext context) {
    final v = _v;
    if (v == null) {
      return _shell(Center(
        child: _err != null
            ? Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(_err!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
                  TextButton(onPressed: _fetch, child: Text(tr('Réessayer', 'Retry'))),
                ]),
              )
            : const CircularProgressIndicator(color: _gold),
      ));
    }
    final status = '${v['status']}';
    if (status == 'cancelled') {
      return _shell(Center(child: Text(tr('Salle fermée', 'Room closed'), style: const TextStyle(color: Colors.white))));
    }
    if (status == 'waiting') {
      final pl = (v['players'] as List?)?.length ?? 0;
      return _shell(JoinBell(count: pl, isHost: v['hostUid'] == _me, child: _lobby(v)));
    }
    final id = '${v['id']}';
    Widget? overlay;
    if (_dealtFor != id) {
      final plv = [for (final p in v['players'] as List) Map<String, dynamic>.from(p as Map)];
      final seq = [for (final u in (v['seq'] as List? ?? [])) '$u'];
      final names = [
        for (final u in seq) _firstOf(plv.where((p) => p['uid'] == u).map((p) => '${p['name']}')) ?? '?',
      ];
      overlay = _DealOverlay(
        names: names.isEmpty ? [for (final p in plv) '${p['name']}'] : names,
        batches: const [4],
        grouped: true,
        deckSize: 54,
        fast: true,
        turbo: true,
        labels: [tr('Distribution · 4 cartes chacun', 'Deal · 4 cards each')],
        sfx: _sfx,
        onDone: () {
          if (mounted) setState(() => _dealtFor = id);
        },
      );
    }
    if (overlay == null) {
      final plv = [for (final p in v['players'] as List) Map<String, dynamic>.from(p as Map)];
      if (_cntFor != id) {
        _cntFor = id;
        _prevCnt.clear();
        _drawJobs = [];
        for (final p in plv) {
          _prevCnt['${p['uid']}'] = (p['count'] as num?)?.toInt() ?? 0;
        }
      } else {
        final jobs = <MapEntry<String, int>>[];
        for (final p in plv) {
          final u = '${p['uid']}';
          final c = (p['count'] as num?)?.toInt() ?? 0;
          final pc = _prevCnt[u] ?? c;
          if (c > pc && v['over'] != true) jobs.add(MapEntry(u, c - pc));
          _prevCnt[u] = c;
        }
        if (jobs.isNotEmpty && _drawJobs.isEmpty) {
          _drawJobs = jobs;
          _drawSeq++;
        }
      }
      if (_drawJobs.isNotEmpty) {
        overlay = _DrawFlight(
          key: ValueKey('draw-$id-$_drawSeq'),
          turbo: true,
          jobs: _drawJobs,
          me: _me,
          order: [for (final p in plv) if ('${p['uid']}' != _me) '${p['uid']}'],
          sfx: _sfx,
          onDone: () {
            if (mounted) setState(() => _drawJobs = []);
          },
        );
      }
    }
    return _shell(_tableWithBurst(v), overlay: overlay);
  }

  // ------------------------------------------------------------ salle d'attente

  Widget _lobby(Map<String, dynamic> v) =>
      KatikaBackdrop(vivid: true, child: _lobbyBody(v));

  Widget _lobbyBody(Map<String, dynamic> v) {
    final players = [for (final p in v['players'] as List) Map<String, dynamic>.from(p as Map)];
    final stake = (v['stake'] as num?)?.toInt() ?? 0;
    final max = (v['maxPlayers'] as num?)?.toInt() ?? 4;
    final dealer = '${v['dealerUid']}';
    final canStart = v['canStart'] == true;
    final dealerName = _firstOf(players.where((p) => p['uid'] == dealer).map((p) => '${p['name']}'));
    return Column(children: [
      _bar(v),
      _geoBanner(),
      Expanded(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          children: [
            WaitingHero(
              since: null,
              count: players.length,
              max: max,
              names: [for (final p in players) '${p['name']}'],
              colors: _seatColors,
              meName: [for (final p in players) if (p['uid'] == _me) '${p['name']}'].isEmpty
                  ? null
                  : [for (final p in players) if (p['uid'] == _me) '${p['name']}'].first,
            ),
            const SizedBox(height: 12),
            _DuelPanel(gameId: widget.gameId, view: v, me: _me, tchek: true, onChanged: _fetch),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(18)),
              child: Column(children: [
                Text(tr('Code de la salle', 'Room code'), style: const TextStyle(color: Colors.white70, fontSize: 12)),
                GestureDetector(
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: '${v['code']}'));
                    ScaffoldMessenger.of(context)
                        .showSnackBar(SnackBar(content: Text(tr('Code copié', 'Code copied'))));
                  },
                  child: Text('${v['code']}',
                      style: const TextStyle(color: _gold, fontSize: 36, fontWeight: FontWeight.w900, letterSpacing: 6)),
                ),
                Text(tr('Touche le code pour le copier et invite tes amis', 'Tap the code to copy it and invite friends'),
                    style: const TextStyle(color: Colors.white54, fontSize: 11)),
                const SizedBox(height: 6),
                if (max >= 3) ...[
                  Text(
                    tr('📍 Localisation obligatoire · 150 m minimum entre deux joueurs', '📍 Location required · at least 150 m between players'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: _goldSoft, fontSize: 11, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                ],
                Text(
                  stake > 0
                      ? tr('Mise ${_fcfa(stake)} par joueur · le vainqueur gagne les mises des autres',
                          'Stake ${_fcfa(stake)} per player · the winner takes the others\' stakes')
                      : tr('Partie gratuite', 'Free game'),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                ),
                if (stake > 0)
                  Text(
                    tr('Premier à poser toutes ses cartes. As : saut · 7 : +2 · Joker : +4 · J : choix de famille · annonce TCHEK à l\'avant-dernière carte.',
                        'First to shed all cards. Ace: skip · 7: +2 · Joker: +4 · J: pick suit · call TCHEK on your second-to-last card.'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: _goldSoft, fontSize: 11),
                  ),
              ]),
            ),
            ShareMenuButton(collection: 'cards', gameId: widget.gameId),
            const SizedBox(height: 8),
            if (players.length < 2)
              Text(tr('En attente d\'autres joueurs…', 'Waiting for more players…'),
                  textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
            if (players.length >= 2 && !canStart)
              Text(
                tr('${dealerName ?? 'Le distributeur'} lance la manche.', '${dealerName ?? 'The dealer'} starts the round.'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70),
              ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
        child: Column(children: [
          SizedBox(
            width: double.infinity,
            height: 52,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFEF6C00),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              ),
              onPressed: canStart && !_busy ? () => _do(() => Wallet.cardsStart(widget.gameId)) : null,
              child: Text(
                tr('Lancer la manche (${players.length} joueurs)', 'Start the round (${players.length} players)'),
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
            ),
          ),
          TextButton(
            onPressed: _leave,
            child: Text(
                _v?['hostUid'] == _me
                    ? tr('Supprimer la partie (mise remboursée)', 'Delete game (stake refunded)')
                    : tr('Quitter (mise remboursée)', 'Leave (stake refunded)'),
                style: const TextStyle(color: Colors.white70)),
          ),
        ]),
      ),
    ]);
  }

  // ------------------------------------------------------------ table

  Widget _tableWithBurst(Map<String, dynamic> v) {
    final body = _tableBody(v);
    if (v['over'] != true || _dealtFor != '${v['id']}') return body;
    final players = [for (final p in v['players'] as List) Map<String, dynamic>.from(p as Map)];
    final winners = [for (final w in (v['winnerUids'] as List? ?? [])) '$w'];
    if (winners.isEmpty || winners.length == players.length) return body;
    if (!_revealed(v)) return body;
    final stake = (v['stake'] as num?)?.toInt() ?? 0;
    final prize = (v['prize'] as num?)?.toInt() ?? 0;
    final won = winners.contains(_me);
    final lost = !won && players.any((p) => p['uid'] == _me);
    final nid = ('${v['nextId'] ?? ''}' == 'null') ? '' : '${v['nextId'] ?? ''}';
    final lostAmt = v['corat'] == true ? 0 : stake;
    String nm = '?';
    for (final p in players) {
      if (p['uid'] == winners.first) nm = '${p['name']}';
    }
    final corat = v['corat'] == true;
    final title = won
        ? (corat ? tr('CORAT ! Tu as gagné !', 'CORAT! You won!') : tr('Tu as gagné !', 'You won!'))
        : (corat ? tr('CORAT pour $nm !', 'CORAT for $nm!') : tr('$nm gagne !', '$nm wins!'));
    return Stack(children: [
      body,
      Positioned.fill(
        child: StreamBuilder<int>(
          stream: Wallet.watch(_me),
          builder: (c, s) => _WinBurst(
            key: ValueKey('acburst-${v['id']}'),
            title: lost ? tr('Vous avez perdu', 'You lost') : title,
            lost: lost,
            amount: lost ? lostAmt : (stake > 0 ? prize * winners.length : 0),
            balance: s.hasData ? s.data : null,
            onReplay: !players.any((p) => p['uid'] == _me) ? null : () => _goNext(() => nid.isEmpty ? Wallet.cardsRematch(widget.gameId) : Wallet.cardsJoin(gameId: nid)),
            replayNeed: stake * ((v['game'] == 'fapfap' || v['game'] == 'anticote') ? 2 : 1),
            onBack: () => Navigator.of(context).maybePop(),
            rows: [for (final p in players) _RpRow('${p['name']}', p['uid'] == _me)],
            nextOpened: nid.isNotEmpty,
          ),
        ),
      ),
    ]);
  }

  Widget _tableBody(Map<String, dynamic> v) {
    final players = [for (final p in v['players'] as List) Map<String, dynamic>.from(p as Map)];
    final over = v['over'] == true;
    final turn = '${v['turnUid']}';
    final myTurn = !over && turn == _me;
    final winners = _revealed(v) ? [for (final w in (v['winnerUids'] as List? ?? [])) '$w'] : <String>[];
    String nameOf(String uid) => _firstOf(players.where((p) => p['uid'] == uid).map((p) => '${p['name']}')) ?? '?';
    final stake = (v['stake'] as num?)?.toInt() ?? 0;
    final iWon = over && winners.contains(_me);
    final nextId = '${v['nextId']}';
    final prize = (v['prize'] as num?)?.toInt() ?? 0;
    final myHand = [for (final x in (v['myHand'] as List? ?? [])) (x as num).toInt()];
    final legal = {for (final x in (v['legal'] as List? ?? [])) (x as num).toInt()};
    final top = (v['top'] as num?)?.toInt() ?? -1;
    final curSuit = (v['curSuit'] as num?)?.toInt() ?? -1;
    final curColor = '${v['curColor']}';
    final pen = (v['pen'] as num?)?.toInt() ?? 0;
    final drawCount = (v['drawCount'] as num?)?.toInt() ?? 0;
    final evt = [for (final e in (v['evt'] as List? ?? [])) Map<String, dynamic>.from(e as Map)];
    final n = players.length;
    const needTchek = false; // « TCHEK ! » est automatique

    String evText(Map<String, dynamic> e) {
      final who = nameOf('${e['u']}');
      switch ('${e['k']}') {
        case 'play':
          return tr('$who a posé ${_tcLabel((e['c'] as num).toInt())}', '$who played ${_tcLabel((e['c'] as num).toInt())}');
        case 'pen':
          return tr('$who prend ${e['n']} cartes et passe son tour', '$who takes ${e['n']} cards and loses the turn');
        case 'draw':
          return tr('$who a pioché', '$who drew');
        case 'tchek':
          return tr('$who : TCHEK !', '$who: TCHEK!');
        case 'aceDraw':
          return tr('$who finit sur un As : il repioche 1 carte', '$who ends on an Ace: draws 1 card');
        case 'late':
          return tr('$who a dépassé le temps (${e['n']}/3)', '$who ran out of time (${e['n']}/3)');
        case 'out':
          return tr('$who perd la partie (3 retards)', '$who loses the game (3 delays)');
        case 'skip':
          return tr('$who passe son tour (As)', '$who skips (Ace)');
      }
      return '';
    }

    // La dernière carte reste sur la table pendant 2 s avant l'écran de résultat.
    if (!over || !_revealed(v)) {
      return _tcPlay(v, players, turn, myTurn, myHand, legal, top, curSuit, curColor, pen, drawCount, n,
          evText: (e) => evText(e), evt: evt, nameOf: nameOf);
    }
    return Column(children: [
      _bar(v),
      _geoBanner(),
      Expanded(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
          children: [
            if (!over)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(children: [
                  Expanded(
                    child: Text(
                      myTurn ? tr('C\'est ton tour !', "It's your turn!") : tr('Au tour de ${nameOf(turn)}', "${nameOf(turn)}'s turn"),
                      style: TextStyle(color: myTurn ? _gold : Colors.white, fontWeight: FontWeight.w900, fontSize: 17),
                    ),
                  ),
                  Text('⏱ $_secLeft s', style: const TextStyle(color: Colors.white70)),
                ]),
              ),
            if (!over) ...[
              _DuelPanel(gameId: widget.gameId, view: v, me: _me, tchek: true, onChanged: _fetch),
              const SizedBox(height: 8),
            ],
            if (over && _revealed(v))
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  color: iWon ? const Color(0xFF1B8A3A) : const Color(0xFF8E2A22),
                ),
                child: Column(children: [
                  Text(
                    iWon
                        ? tr('Tu as gagné !', 'You won!')
                        : tr('${winners.isEmpty ? '?' : nameOf(winners.first)} gagne', '${winners.isEmpty ? '?' : nameOf(winners.first)} wins'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w900),
                  ),
                  if (stake > 0 && iWon)
                    Text(tr('+ ${_fcfa(prize)} sur ton compte', '+ ${_fcfa(prize)} to your account'),
                        style: const TextStyle(color: Colors.white)),
                  if (stake > 0 && !iWon)
                    Text(tr('Perdu : − ${_fcfa(stake)}', 'Lost: − ${_fcfa(stake)}'), style: const TextStyle(color: Colors.white)),
                  const SizedBox(height: 4),
                  Text(tr('Classement', 'Ranking'), style: const TextStyle(color: _goldSoft, fontWeight: FontWeight.w800)),
                  for (final p in ([...players]..sort((a, b) => ((a['count'] as num?) ?? 0).compareTo((b['count'] as num?) ?? 0))))
                    Text('${p['name']} · ${p['count']} ${tr('carte(s)', 'card(s)')}',
                        style: const TextStyle(color: Colors.white, fontSize: 12)),
                  Text(tr('Prochain distributeur : ${nameOf('${v['nextDealerUid']}')}', 'Next dealer: ${nameOf('${v['nextDealerUid']}')}'),
                      style: const TextStyle(color: _goldSoft, fontWeight: FontWeight.w800)),
                ]),
              ),
            if (!over && pen > 0)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: const Color(0xFF8E2A22), borderRadius: BorderRadius.circular(14)),
                child: Text(
                  tr('PÉNALITÉ : +$pen cartes ! Réplique avec un 7 ou un joker, sinon ${nameOf(turn)} pioche $pen cartes et perd son tour.',
                      'PENALTY: +$pen cards! Reply with a 7 or a joker, otherwise ${nameOf(turn)} draws $pen cards and loses the turn.'),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12),
                ),
              ),
            // table : pioche + carte centrale
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(16)),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                Column(mainAxisSize: MainAxisSize.min, children: [
                  _TcCard(code: -1, w: 62, back: true),
                  const SizedBox(height: 4),
                  Text('${tr('Pioche', 'Draw')} · $drawCount', style: const TextStyle(color: Colors.white70, fontSize: 11)),
                ]),
                Column(mainAxisSize: MainAxisSize.min, children: [
                  if (top >= 0) _TcCard(code: top, w: 62),
                  const SizedBox(height: 4),
                  Text(
                    curSuit >= 0
                        ? '${tr('Famille', 'Suit')} ${const ['♠', '♥', '♦', '♣'][curSuit % 4]}'
                        : (curColor == 'r' ? tr('Couleur rouge', 'Red colour') : tr('Couleur noire', 'Black colour')),
                    style: TextStyle(
                        color: curColor == 'r' ? const Color(0xFFFF8A80) : Colors.white, fontWeight: FontWeight.w900, fontSize: 13),
                  ),
                ]),
              ]),
            ),
            if (evt.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (final e in evt.reversed.take(3))
                    if (evText(e).isNotEmpty) Text('• ${evText(e)}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                ]),
              ),
            for (var i = 0; i < n; i++) _seat(v, players[i], i, turn, winners, over),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
        child: over
            ? Column(children: [
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFEF6C00),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                    ),
                    onPressed: _busy
                        ? null
                        : () => _goNext(() => nextId.isEmpty
                            ? Wallet.cardsRematch(widget.gameId)
                            : Wallet.cardsJoin(gameId: nextId)),
                    child: Text(
                      nextId.isEmpty
                          ? tr('Manche suivante${stake > 0 ? ' · mise ${_fcfa(stake)}' : ''}', 'Next round${stake > 0 ? ' · stake ${_fcfa(stake)}' : ''}')
                          : tr('Rejoindre la manche suivante${stake > 0 ? ' · mise ${_fcfa(stake)}' : ''}',
                              'Join the next round${stake > 0 ? ' · stake ${_fcfa(stake)}' : ''}'),
                      style: const TextStyle(fontWeight: FontWeight.w900),
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  child: Text(tr('Quitter la table', 'Leave the table'), style: const TextStyle(color: Colors.white70)),
                ),
              ])
            : Column(mainAxisSize: MainAxisSize.min, children: [
                if (myTurn)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(children: [
                      Expanded(
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(side: const BorderSide(color: Colors.white54)),
                          onPressed: _busy ? null : () => _do(() => Wallet.cardsDraw(widget.gameId)),
                          child: Text(
                            pen > 0
                                ? tr('Prendre la pénalité (+$pen)', 'Take the penalty (+$pen)')
                                : tr('Piocher 1 carte', 'Draw 1 card'),
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                      if (needTchek) ...[
                        const SizedBox(width: 8),
                        FilterChip(
                          label: Text('TCHEK !', style: TextStyle(fontWeight: FontWeight.w900, color: _tchek ? Colors.black : Colors.white)),
                          selected: _tchek,
                          selectedColor: _gold,
                          backgroundColor: const Color(0xFF8E2A22),
                          onSelected: (x) => setState(() => _tchek = x),
                        ),
                      ],
                    ]),
                  ),
                Text(
                  myTurn
                      ? (legal.isEmpty
                          ? tr('Aucune carte jouable : pioche', 'No playable card: draw')
                          : (needTchek
                              ? tr('Active TCHEK avant de poser ton avant-dernière carte', 'Turn TCHEK on before playing your second-to-last card')
                              : tr('Pose une carte', 'Play a card')))
                      : tr('Ta main (${myHand.length})', 'Your hand (${myHand.length})'),
                  style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Wrap(alignment: WrapAlignment.center, spacing: 6, runSpacing: 6, children: [
                  for (final c in myHand)
                    GestureDetector(
                      onTap: myTurn && !_busy && legal.contains(c) ? () => _playCard(c) : null,
                      child: Opacity(
                        opacity: !myTurn || legal.contains(c) ? 1 : 0.35,
                        child: Transform.translate(
                          offset: Offset(0, myTurn && legal.contains(c) ? -6 : 0),
                          child: _TcCard(code: _hidden ? -1 : c, w: 54, back: _hidden),
                        ),
                      ),
                    ),
                ]),
              ]),
      ),
    ]);
  }


  // ------------------------------------------------------------------
  // Table de jeu (manche en cours) : adversaires en haut, tapis vert au milieu, ma main en bas.
  // ------------------------------------------------------------------
  Widget _tcAvatar(Map<String, dynamic> p, int idx, {required bool isTurn, double r = 24, int? pen}) {
    final name = '${p['name']}';
    final ini = name.isEmpty ? '?' : String.fromCharCode(name.runes.first).toUpperCase();
    final count = (p['count'] as num?)?.toInt() ?? 0;
    final out = p['out'] == true;
    return Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
      Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: isTurn ? const Color(0xFF2EE59D) : Colors.transparent, width: 3),
          boxShadow: isTurn ? const [BoxShadow(color: Color(0xAA2EE59D), blurRadius: 16, spreadRadius: 1)] : null,
        ),
        child: CircleAvatar(
          radius: r,
          backgroundColor: out ? Colors.grey : _seatColors[idx % 6],
          child: Text(ini, style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: r * 0.85)),
        ),
      ),
      Positioned(
        right: -6,
        top: -4,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 3)]),
          child: Text('$count 🂠', style: const TextStyle(color: Color(0xFF14202B), fontWeight: FontWeight.w900, fontSize: 11)),
        ),
      ),
      if (pen != null && pen > 0)
        Positioned(
          left: -12,
          top: -10,
          child: Transform.rotate(
            angle: -0.2,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFE53935), width: 2),
                boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 5)],
              ),
              child: Text('+$pen', style: const TextStyle(color: Color(0xFFE53935), fontWeight: FontWeight.w900, fontSize: 17)),
            ),
          ),
        ),
    ]);
  }

  Widget _tcNamePill(Map<String, dynamic> p, {required bool isTurn, bool mine = false}) {
    final miss = (p['miss'] as num?)?.toInt() ?? 0;
    final out = p['out'] == true;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Container(
        constraints: const BoxConstraints(maxWidth: 96),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(color: const Color(0xCC3A4250), borderRadius: BorderRadius.circular(12)),
        child: Text(mine ? tr('Toi', 'You') : '${p['name']}',
            maxLines: 1, overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
      ),
      if (isTurn)
        Container(
          margin: const EdgeInsets.only(top: 2),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
          decoration: BoxDecoration(color: const Color(0xFF2EE59D), borderRadius: BorderRadius.circular(8)),
          child: Text(tr('JOUE', 'TURN'), style: const TextStyle(color: Color(0xFF053B22), fontWeight: FontWeight.w900, fontSize: 9)),
        ),
      if (out)
        Text(tr('éliminé', 'out'), style: const TextStyle(color: Colors.white54, fontSize: 10, fontWeight: FontWeight.w800)),
      if (miss > 0 && !out)
        Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (var k = 0; k < 3; k++)
              Container(
                width: 7,
                height: 7,
                margin: const EdgeInsets.symmetric(horizontal: 1.5),
                decoration: BoxDecoration(shape: BoxShape.circle, color: k < miss ? const Color(0xFFFF5252) : Colors.white24),
              ),
          ]),
        ),
    ]);
  }

  Widget _tcOpp(Map<String, dynamic> p, int idx, String turn, int pen) {
    final isTurn = '${p['uid']}' == turn;
    final count = (p['count'] as num?)?.toInt() ?? 0;
    final shown = count.clamp(0, 7);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      _tcAvatar(p, idx, isTurn: isTurn, pen: isTurn ? pen : null),
      const SizedBox(height: 4),
      _tcNamePill(p, isTurn: isTurn),
      const SizedBox(height: 6),
      SizedBox(
        height: 40,
        width: 26.0 + (shown > 0 ? shown - 1 : 0) * 12,
        child: Stack(children: [
          for (var k = 0; k < shown; k++)
            Positioned(left: k * 12.0, top: 0, child: Transform.rotate(angle: (k - shown / 2) * 0.05, child: const _TcCard(code: -1, w: 26, back: true))),
        ]),
      ),
    ]);
  }

  Widget _tcPlay(
    Map<String, dynamic> v,
    List<Map<String, dynamic>> players,
    String turn,
    bool myTurn,
    List<int> myHand,
    Set<int> legal,
    int top,
    int curSuit,
    String curColor,
    int pen,
    int drawCount,
    int n, {
    required String Function(Map<String, dynamic>) evText,
    required List<Map<String, dynamic>> evt,
    required String Function(String) nameOf,
  }) {
    final meIdx = players.indexWhere((p) => p['uid'] == _me);
    final me = meIdx >= 0 ? players[meIdx] : null;
    final opps = <MapEntry<int, Map<String, dynamic>>>[
      for (var i = 0; i < players.length; i++)
        if (players[i]['uid'] != _me) MapEntry(i, players[i]),
    ];
    final last = evt.isEmpty ? '' : evText(evt.last);
    final red = curColor == 'r';
    final suitSym = curSuit >= 0 ? const ['♠', '♥', '♦', '♣'][curSuit % 4] : '';
    final suitRed = curSuit >= 0 ? (curSuit % 4 == 1 || curSuit % 4 == 2) : red;
    return Column(children: [
      _bar(v),
      _geoBanner(),
      // adversaires
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [for (final o in opps) _tcOpp(o.value, o.key, turn, pen)],
        ),
      ),
      const SizedBox(height: 8),
      if (last.isNotEmpty)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
          decoration: BoxDecoration(color: const Color(0xDD2A303B), borderRadius: BorderRadius.circular(14)),
          child: Text(last, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12.5)),
        ),
      const SizedBox(height: 8),
      // table ronde (bois + tapis vert) : pioche à gauche, défausse à droite, famille en cours en haut
      LayoutBuilder(builder: (context, cons) {
        final d = min(cons.maxWidth - 24, 330.0);
        final cardW = d * 0.27;
        return SizedBox(
          width: d,
          height: d + 22,
          child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
            Positioned(
              top: 22,
              child: Container(
                width: d,
                height: d,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF8A5A2B),
                  boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 14, offset: Offset(0, 6))],
                ),
                padding: const EdgeInsets.all(7),
                child: Container(
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(colors: [Color(0xFF23B070), Color(0xFF127C4B)], radius: 0.85),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 22 + d * 0.22,
              left: d * 0.1,
              right: d * 0.1,
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Stack(clipBehavior: Clip.none, children: [
                  _TcCard(code: -1, w: cardW, back: true),
                  Positioned(
                    right: -8,
                    top: -8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                      decoration: const BoxDecoration(color: Color(0xFF14202B), shape: BoxShape.circle),
                      child: Text('$drawCount', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 12)),
                    ),
                  ),
                ]),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 260),
                  switchInCurve: Curves.easeOutBack,
                  transitionBuilder: (child, anim) => FadeTransition(
                    opacity: anim,
                    child: ScaleTransition(scale: Tween<double>(begin: 1.35, end: 1).animate(anim), child: child),
                  ),
                  child: top >= 0
                      ? Transform.rotate(angle: 0.07, key: ValueKey('top$top'), child: _TcCard(code: top, w: cardW * 1.08))
                      : SizedBox(key: const ValueKey('none'), width: cardW, height: cardW * 1.4),
                ),
              ]),
            ),
            // famille en cours
            Positioned(
              top: 0,
              child: Container(
                width: 46,
                height: 46,
                alignment: Alignment.center,
                decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: [BoxShadow(color: Colors.black38, blurRadius: 5)]),
                child: curSuit >= 0
                    ? Text(suitSym, style: TextStyle(color: suitRed ? const Color(0xFFD32F2F) : Colors.black, fontSize: 28, fontWeight: FontWeight.w900, height: 1))
                    : Icon(Icons.circle, color: suitRed ? const Color(0xFFD32F2F) : Colors.black, size: 24),
              ),
            ),
            if (pen > 0)
              Positioned(
                top: 22 + d * 0.12,
                right: d * 0.08,
                child: Container(
                  width: 42,
                  height: 42,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: const Color(0xFFE53935),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                    boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 5)],
                  ),
                  child: Text('+$pen', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16)),
                ),
              ),
            Positioned(bottom: d * 0.14, child: const Icon(Icons.rotate_right, color: Colors.white54, size: 22)),
          ]),
        );
      }),
      const Spacer(),
      // état du tour
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(children: [
          Expanded(
            child: Text(
              myTurn ? tr('C\'est ton tour !', "It's your turn!") : tr('Au tour de ${nameOf(turn)}', "${nameOf(turn)}'s turn"),
              style: TextStyle(color: myTurn ? _gold : Colors.white, fontWeight: FontWeight.w900, fontSize: 16),
            ),
          ),
          Text('⏱ $_secLeft s', style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w800)),
        ]),
      ),
      const SizedBox(height: 6),
      // ma main en éventail
      if (me != null)
        LayoutBuilder(builder: (context, c) {
          final cw = 66.0;
          final cnt = myHand.length;
          final avail = c.maxWidth - 24 - cw;
          final step = cnt <= 1 ? 0.0 : (avail / (cnt - 1)).clamp(18.0, 44.0);
          final total = cw + step * (cnt <= 1 ? 0 : cnt - 1);
          return SizedBox(
            height: cw * 1.4 + 26,
            child: Center(
              child: SizedBox(
                width: total,
                height: cw * 1.4 + 26,
                child: Stack(children: [
                  for (var i = 0; i < cnt; i++)
                    Positioned(
                      left: i * step,
                      bottom: 0,
                      child: GestureDetector(
                        onTap: myTurn && !_busy && legal.contains(myHand[i]) ? () => _playCard(myHand[i]) : null,
                        child: Opacity(
                          opacity: !myTurn || legal.contains(myHand[i]) ? 1 : 0.4,
                          child: Transform.translate(
                            offset: Offset(0, myTurn && legal.contains(myHand[i]) ? -18 : 0),
                            child: Transform.rotate(
                              angle: cnt <= 1 ? 0 : (i - (cnt - 1) / 2) * 0.035,
                              child: _TcCard(code: _hidden ? -1 : myHand[i], w: cw, back: _hidden),
                            ),
                          ),
                        ),
                      ),
                    ),
                ]),
              ),
            ),
          );
        })
      else
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Text(tr('Tu regardes la partie : les cartes des joueurs restent cachées.', 'You are watching: players\' cards stay hidden.'),
              textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
        ),
      // barre du bas : avatar, pioche, défis
      Container(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
        child: Row(children: [
          if (me != null) ...[
            _tcAvatar(me, meIdx, isTurn: myTurn, r: 20),
            const SizedBox(width: 10),
            _tcNamePill(me, isTurn: myTurn, mine: true),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: SizedBox(
              height: 46,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: myTurn ? (pen > 0 ? const Color(0xFFE53935) : const Color(0xFF3A6FF2)) : Colors.white24,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(23)),
                ),
                onPressed: myTurn && !_busy
                    ? () {
                        _selfSound = true;
                        _sfx.cardDraw();
                        _do(() => Wallet.cardsDraw(widget.gameId));
                      }
                    : null,
                child: Text(
                  pen > 0 ? tr('Prendre +$pen', 'Take +$pen') : tr('Piocher', 'Draw'),
                  style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: tr('Défis', 'Challenges'),
            style: IconButton.styleFrom(backgroundColor: Colors.white24),
            icon: const Icon(Icons.sports_kabaddi, color: Colors.white),
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              backgroundColor: const Color(0xFF14202B),
              builder: (_) => Padding(
                padding: const EdgeInsets.all(14),
                child: SingleChildScrollView(
                  child: _DuelPanel(gameId: widget.gameId, view: v, me: _me, tchek: true, onChanged: _fetch),
                ),
              ),
            ),
          ),
        ]),
      ),
    ]);
  }

  bool _tchek = false;

  Future<void> _playCard(int c) async {
    var suit = -1;
    if (c >> 2 == 11 && c > 3) {
      final s = await showModalBottomSheet<int>(
        context: context,
        backgroundColor: const Color(0xFF14301F),
        builder: (ctx) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(tr('Choisis la famille', 'Pick a suit'),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 17)),
              const SizedBox(height: 12),
              Wrap(spacing: 14, children: [
                for (var k = 0; k < 4; k++)
                  GestureDetector(
                    onTap: () => Navigator.of(ctx).pop(k),
                    child: Container(
                      width: 64,
                      height: 64,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
                      child: Text(const ['♠', '♥', '♦', '♣'][k],
                          style: TextStyle(fontSize: 34, color: (k == 1 || k == 2) ? const Color(0xFFD32F2F) : Colors.black)),
                    ),
                  ),
              ]),
            ]),
          ),
        ),
      );
      if (s == null) return;
      suit = s;
    }
    final announce = _tchek;
    _tchek = false;
    _selfSound = true;
    _sfx.cardPlay();
    await _do(() => Wallet.cardsPlay(widget.gameId, c, suit: suit, tchek: announce));
  }

  Widget _seat(Map<String, dynamic> v, Map<String, dynamic> p, int idx, String turn, List<String> winners, bool over) {
    final uid = '${p['uid']}';
    final mine = uid == _me;
    final isTurn = !over && uid == turn;
    final win = over && winners.contains(uid);
    final left = (p['count'] as num?)?.toInt() ?? 0;
    final revealed = [for (final x in (p['cards'] as List? ?? [])) (x as num).toInt()];
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.12),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: win ? _gold : (isTurn ? Colors.white : Colors.transparent), width: 2),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          CircleAvatar(radius: 11, backgroundColor: _seatColors[idx % 6]),
          const SizedBox(width: 8),
          Expanded(
            child: Text('${p['name']}${mine ? ' (${tr('toi', 'you')})' : ''}',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
          ),
          if (isTurn) const Text('⏳', style: TextStyle(fontSize: 16)),
          if (win) const Text('🏆', style: TextStyle(fontSize: 18)),
          if (!over && left == 1)
            const Text('TCHEK ', style: TextStyle(color: _gold, fontWeight: FontWeight.w900)),
          Text('🂠 $left', style: const TextStyle(color: Colors.white60, fontSize: 12)),
        ]),
        if (over && revealed.isNotEmpty) ...[
          const SizedBox(height: 6),
          Wrap(spacing: 4, runSpacing: 4, children: [for (final c in revealed) _TcCard(code: c, w: 34)]),
        ],
      ]),
    );
  }
}

String _tcLabel(int c) {
  if (c == 0) return tr('le joker rouge', 'the red joker');
  if (c == 1) return tr('le joker noir', 'the black joker');
  final r = c >> 2;
  final l = r == 1 ? 'A' : (r == 11 ? 'J' : (r == 12 ? 'Q' : (r == 13 ? 'K' : '$r')));
  return '$l${const ['♠', '♥', '♦', '♣'][c & 3]}';
}

/// Carte de TCHEK GAMES (code = rang * 4 + famille ; 0 = joker rouge, 1 = joker noir ; -1 = dos).
class _TcStripePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0x22FFFFFF)
      ..strokeWidth = 3;
    for (double x = -size.height; x < size.width + size.height; x += 9) {
      canvas.drawLine(Offset(x, size.height), Offset(x + size.height, 0), p);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _TcCard extends StatelessWidget {
  const _TcCard({required this.code, this.w = 48, this.back = false});

  final int code;
  final double w;
  final bool back;

  @override
  Widget build(BuildContext context) {
    final h = w * 1.4;
    if (back || code < 0) {
      return Container(
        width: w,
        height: h,
        decoration: BoxDecoration(
          gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF2A4FD6), Color(0xFF16318F)]),
          borderRadius: BorderRadius.circular(w * 0.14),
          border: Border.all(color: Colors.white, width: 2),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 3, offset: Offset(0, 1))],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(w * 0.1),
          child: CustomPaint(painter: _TcStripePainter()),
        ),
      );
    }
    final joker = code <= 1;
    final r = code >> 2;
    final s = code & 3;
    final red = joker ? code == 0 : (s == 1 || s == 2);
    final col = red ? const Color(0xFFD32F2F) : const Color(0xFF111111);
    final label = joker ? '' : (r == 1 ? 'A' : (r == 11 ? 'J' : (r == 12 ? 'Q' : (r == 13 ? 'K' : '$r'))));
    final sym = joker ? '' : const ['♠', '♥', '♦', '♣'][s];
    Widget corner() => Column(mainAxisSize: MainAxisSize.min, children: [
          Text(label, style: TextStyle(color: col, fontSize: w * (label.length > 1 ? 0.27 : 0.32), fontWeight: FontWeight.w900, height: 1)),
          Text(sym, style: TextStyle(color: col, fontSize: w * 0.22, height: 1)),
        ]);
    return Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(w * 0.12),
        border: Border.all(color: const Color(0xFFB0B0B0), width: 1),
        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 3, offset: Offset(0, 1))],
      ),
      child: joker
          ? Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('🃏', style: TextStyle(fontSize: w * 0.5, height: 1)),
                Text(code == 0 ? 'ROUGE' : 'NOIR', style: TextStyle(color: col, fontSize: w * 0.16, fontWeight: FontWeight.w900)),
              ]),
            )
          : Stack(children: [
              Positioned(left: w * 0.08, top: w * 0.06, child: corner()),
              Positioned(right: w * 0.08, bottom: w * 0.06, child: Transform.rotate(angle: pi, child: corner())),
              Center(child: Text(sym, style: TextStyle(color: col, fontSize: w * 0.62, height: 1))),
            ]),
    );
  }
}

class FapFapOnlineRoom extends StatefulWidget {
  const FapFapOnlineRoom({super.key, required this.gameId, this.initial});

  final String gameId;

  /// Vue déjà reçue à la création / à l'entrée : la salle s'affiche tout de suite.
  final Map<String, dynamic>? initial;

  @override
  State<FapFapOnlineRoom> createState() => _FapFapOnlineRoomState();
}

class _FapFapOnlineRoomState extends State<FapFapOnlineRoom> with WidgetsBindingObserver {
  final _Reveal _rev = _Reveal();
  bool _revealed(Map<String, dynamic> v) => _rev.check(v, () {
        if (mounted) setState(() {});
      });
  final Sfx _sfx = Sfx();
  Timer? _pollT;
  Timer? _tickT;
  Map<String, dynamic>? _v;
  DateTime _rx = DateTime.now();
  bool _busy = false;
  String? _err;
  String? _dealtFor;
  int _lastCount = 0;
  final Set<String> _sounded = {};
  final String _me = FirebaseAuth.instance.currentUser?.uid ?? '';
  Timer? _geoT;
  String? _geoWarn; // problème de localisation à afficher
  int _geoTick = 0;
  bool _hidden = false; // appli en arrière-plan / onglet masqué : la main est cachée
  // Victoire par combinaison : le résultat reste affiché 3 s avant l'écran de fin.
  Timer? _holdT;
  String? _holdDone;

  /// Anti-triche : sur Android, la capture d'écran et l'enregistrement sont bloqués
  /// tant que la salle est ouverte. (Sur le web, le navigateur ne le permet pas.)
  Future<void> _protect(bool on) async {
    try {
      if (on) {
        await ScreenProtector.preventScreenshotOn();
      } else {
        await ScreenProtector.preventScreenshotOff();
      }
    } catch (_) {}
  }

  /// Position à jour : toutes les 30 s dans la salle d'attente, toutes les 60 s en manche.
  Future<void> _geoRefresh() async {
    final v = _v;
    if (v == null || v['over'] == true) return;
    if (((v['maxPlayers'] as num?)?.toInt() ?? 4) < 3) return; // à 2 joueurs : pas de géolocalisation
    final st = '${v['status']}';
    if (st == 'playing') {
      _geoTick++;
      if (_geoTick % 2 != 0) return;
    } else if (st != 'waiting') {
      return;
    }
    try {
      final loc = await GeoGuard.position();
      await Wallet.cardsLoc(widget.gameId, loc);
      if (mounted && _geoWarn != null) setState(() => _geoWarn = null);
    } on GeoException catch (e) {
      if (mounted) setState(() => _geoWarn = e.message);
    } on WalletException catch (e) {
      if (mounted && !e.message.contains('GEO_REQUIRED')) setState(() => _geoWarn = e.message);
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final hide = state != AppLifecycleState.resumed;
    if (hide != _hidden && mounted) setState(() => _hidden = hide);
  }

  String get _myName {
    for (final p in (_v?['players'] as List? ?? [])) {
      final m = p as Map;
      if (m['uid'] == _me) return '${m['name']}';
    }
    return FirebaseAuth.instance.currentUser?.displayName ?? 'Katika';
  }

  /// Filigrane : ton nom sur tout l'écran, pour décourager le partage de captures.
  Widget _watermark() {
    final tag = '$_myName · FAP-FAP · ${_me.length > 6 ? _me.substring(0, 6) : _me}   ';
    return IgnorePointer(
      child: ClipRect(
        child: Stack(children: [
          for (var i = 0; i < 9; i++)
            Positioned(
              left: -60,
              right: -60,
              top: 10.0 + i * 100,
              child: Transform.rotate(
                angle: -0.35,
                child: Center(
                  child: Text(tag * 2,
                      style: TextStyle(
                          color: Colors.white.withOpacity(0.10), fontSize: 15, fontWeight: FontWeight.w900)),
                ),
              ),
            ),
        ]),
      ),
    );
  }

  Widget _geoBanner() => _geoWarn == null
      ? const SizedBox.shrink()
      : Container(
          width: double.infinity,
          margin: const EdgeInsets.fromLTRB(14, 0, 14, 8),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: const Color(0xFF8E2A22), borderRadius: BorderRadius.circular(12)),
          child: Text('📍 $_geoWarn', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12)),
        );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _protect(true);
    _geoT = Timer.periodic(const Duration(seconds: 30), (_) => _geoRefresh());
    if (widget.initial != null) {
      _v = widget.initial;
      _rx = DateTime.now();
    }
    _fetch();
    _pollT = Timer.periodic(const Duration(milliseconds: 800), (_) => _smartPoll());
    _tickT = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _v != null && _v!['over'] != true) setState(() {});
    });
  }

  @override
  void dispose() {
    _holdT?.cancel();
    _rev.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _protect(false);
    _geoT?.cancel();
    _pollT?.cancel();
    _tickT?.cancel();
    super.dispose();
  }

  int _tableCount(Map<String, dynamic> v) {
    var n = 0;
    for (final p in (v['players'] as List? ?? [])) {
      n += ((p as Map)['table'] as List?)?.length ?? 0;
    }
    return n;
  }

  void _set(Map<String, dynamic> v) {
    if (!mounted) return;
    final cnt = _tableCount(v);
    final id = '${v['id']}';
    if (_v == null && v['status'] != 'waiting' && (cnt > 0 || v['over'] == true)) _dealtFor = id;
    if (_v != null && cnt > _lastCount) _sfx.cardPlay();
    if (v['over'] == true && _sounded.add(id) && _v != null) {
      _playResultSound(_sfx, v, _me);
    }
    _lastCount = cnt;
    setState(() {
      _v = v;
      _rx = DateTime.now();
      _err = null;
    });
  }

  // Rafraîchissement adapté : rapide quand on attend le coup d'un adversaire, lent à son propre tour.
  int _pollTick = 0;
  void _smartPoll() {
    _pollTick++;
    final v = _v;
    final playing = v != null && v['status'] == 'playing' && v['over'] != true;
    final mine = playing && '${v['turnUid']}' == _me;
    final every = mine ? 5 : (playing ? 1 : 2);
    if (_pollTick % every == 0) _fetch();
  }

  Future<void> _fetch() async {
    if (_busy) return;
    try {
      _set(await Wallet.cardsGet(widget.gameId));
    } catch (e) {
      if (mounted && _v == null) setState(() => _err = Wallet.errorText(e));
    }
  }

  int _flyCode = -1; // carte en train de partir vers la table (réponse instantanée)

  void _playCard(_Card c, {bool early = false}) {
    if (_busy) return;
    _sfx.cardPlay();
    setState(() => _flyCode = c.code);
    _do(() => Wallet.cardsPlay(widget.gameId, c.code, early: early)).whenComplete(() {
      if (mounted) setState(() => _flyCode = -1);
    });
  }

  /// « Passe » au 4e pli : le serveur joue la carte qui ne peut pas gagner.
  void _passTurn() {
    if (_busy) return;
    _sfx.cardDraw();
    _do(() => Wallet.cardsPlay(widget.gameId, 0, pass: true));
  }

  Future<void> _do(Future<Map<String, dynamic>> Function() f) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      _set(await f());
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(Wallet.errorText(e))));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _goNext(Future<Map<String, dynamic>> Function() f) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final r = await f();
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => FapFapOnlineRoom(gameId: r['id'] as String)),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(Wallet.errorText(e))));
      }
    }
  }

  Future<void> _leave() async {
    final v = _v;
    if (v != null && v['status'] == 'waiting') {
      try {
        await Wallet.cardsLeave(widget.gameId);
      } catch (_) {}
    }
    if (mounted) Navigator.of(context).pop();
  }

  Widget _shell(Widget child, {Widget? overlay}) => Scaffold(
        body: Stack(children: [
          Container(
            width: double.infinity,
            height: double.infinity,
            decoration: _felt,
            child: SafeArea(child: child),
          ),
          if (_v != null && _v!['status'] != 'waiting') Positioned.fill(child: _watermark()),
          if (overlay != null) Positioned.fill(child: overlay),
        ]),
      );

  Widget _bar(Map<String, dynamic> v) {
    final stake = (v['stake'] as num?)?.toInt() ?? 0;
    return Row(children: [
      IconButton(
        // Sortir de l'écran ne supprime PAS la partie : elle reste ouverte.
        // Pour la supprimer, utiliser le bouton « Supprimer la partie ».
        onPressed: () => Navigator.of(context).maybePop(),
        icon: const Icon(Icons.arrow_back, color: Colors.white),
      ),
      const GameInfoButton(gameKey: 'fapfap'),
      Expanded(
        child: Text(
          'FAP-FAP · ${tr('manche', 'round')} ${v['round']}${stake > 0 ? ' · ${_fcfa(stake)}' : ''} · ID ${_gid(v)}',
          style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900),
        ),
      ),
    ]);
  }

  int get _secLeft {
    final ms = (_v!['turnLeftMs'] as num?)?.toInt() ?? 0;
    final left = ms - DateTime.now().difference(_rx).inMilliseconds;
    return left <= 0 ? 0 : (left / 1000).ceil();
  }

  @override
  Widget build(BuildContext context) {
    final v = _v;
    if (v == null) {
      return _shell(Center(
        child: _err != null
            ? Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(_err!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
                  TextButton(onPressed: _fetch, child: Text(tr('Réessayer', 'Retry'))),
                ]),
              )
            : const CircularProgressIndicator(color: _gold),
      ));
    }
    final status = '${v['status']}';
    if (status == 'cancelled') {
      return _shell(Center(child: Text(tr('Salle fermée', 'Room closed'), style: const TextStyle(color: Colors.white))));
    }
    if (status == 'waiting') {
      final pl = (v['players'] as List?)?.length ?? 0;
      return _shell(JoinBell(count: pl, isHost: v['hostUid'] == _me, child: _lobby(v)));
    }
    final id = '${v['id']}';
    Widget? overlay;
    if (_dealtFor != id) {
      final plv = [for (final p in v['players'] as List) Map<String, dynamic>.from(p as Map)];
      final seq = [for (final u in (v['seq'] as List? ?? [])) '$u'];
      final names = [
        for (final u in seq) _firstOf(plv.where((p) => p['uid'] == u).map((p) => '${p['name']}')) ?? '?',
      ];
      overlay = _DealOverlay(
        names: names.isEmpty ? [for (final p in plv) '${p['name']}'] : names,
        batches: const [3, 2],
        grouped: true,
        deckSize: 31,
        fast: true,
        labels: [tr('Première distribution · 3 cartes', 'First deal · 3 cards'), tr('Deuxième distribution · 2 cartes', 'Second deal · 2 cards')],
        sfx: _sfx,
        onDone: () {
          if (mounted) setState(() => _dealtFor = id);
        },
      );
    }
    return _shell(_tableWithBurst(v), overlay: overlay);
  }

  // ------------------------------------------------------------ salle d'attente

  Widget _lobby(Map<String, dynamic> v) =>
      KatikaBackdrop(vivid: true, child: _lobbyBody(v));

  Widget _lobbyBody(Map<String, dynamic> v) {
    final players = [for (final p in v['players'] as List) Map<String, dynamic>.from(p as Map)];
    final stake = (v['stake'] as num?)?.toInt() ?? 0;
    final max = (v['maxPlayers'] as num?)?.toInt() ?? 4;
    final dealer = '${v['dealerUid']}';
    final canStart = v['canStart'] == true;
    final dealerName = _firstOf(players.where((p) => p['uid'] == dealer).map((p) => '${p['name']}'));
    return Column(children: [
      _bar(v),
      _geoBanner(),
      Expanded(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          children: [
            WaitingHero(
              since: null,
              count: players.length,
              max: max,
              names: [for (final p in players) '${p['name']}'],
              colors: _seatColors,
              meName: [for (final p in players) if (p['uid'] == _me) '${p['name']}'].isEmpty
                  ? null
                  : [for (final p in players) if (p['uid'] == _me) '${p['name']}'].first,
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(18)),
              child: Column(children: [
                Text(tr('Code de la salle', 'Room code'), style: const TextStyle(color: Colors.white70, fontSize: 12)),
                GestureDetector(
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: '${v['code']}'));
                    ScaffoldMessenger.of(context)
                        .showSnackBar(SnackBar(content: Text(tr('Code copié', 'Code copied'))));
                  },
                  child: Text('${v['code']}',
                      style: const TextStyle(color: _gold, fontSize: 36, fontWeight: FontWeight.w900, letterSpacing: 6)),
                ),
                Text(tr('Touche le code pour le copier et invite tes amis', 'Tap the code to copy it and invite friends'),
                    style: const TextStyle(color: Colors.white54, fontSize: 11)),
                const SizedBox(height: 6),
                if (max >= 3) ...[
                  Text(
                    tr('📍 Localisation obligatoire · 150 m minimum entre deux joueurs', '📍 Location required · at least 150 m between players'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: _goldSoft, fontSize: 11, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                ],
                Text(
                  stake > 0
                      ? tr('Mise ${_fcfa(stake)} · bloqué ${_fcfa(stake * 2)} par joueur',
                          'Stake ${_fcfa(stake)} · ${_fcfa(stake * 2)} locked per player')
                      : tr('Partie gratuite', 'Free game'),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                ),
                if (stake > 0)
                  Text(
                    tr('Victoire normale : tu récupères ta mise et le vainqueur gagne les mises adverses. Corat : gain doublé.',
                        'Normal win: stakes come back and the winner takes the others. Corat: double win.'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: _goldSoft, fontSize: 11),
                  ),
              ]),
            ),
            ShareMenuButton(collection: 'cards', gameId: widget.gameId),
            const SizedBox(height: 8),
            if (players.length < 2)
              Text(tr('En attente d\'autres joueurs…', 'Waiting for more players…'),
                  textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
            if (players.length >= 2 && !canStart)
              Text(
                tr('${dealerName ?? 'Le distributeur'} lance la manche.', '${dealerName ?? 'The dealer'} starts the round.'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70),
              ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
        child: Column(children: [
          SizedBox(
            width: double.infinity,
            height: 52,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFEF6C00),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              ),
              onPressed: canStart && !_busy ? () => _do(() => Wallet.cardsStart(widget.gameId)) : null,
              child: Text(
                tr('Lancer la manche (${players.length} joueurs)', 'Start the round (${players.length} players)'),
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
            ),
          ),
          TextButton(
            onPressed: _leave,
            child: Text(
                _v?['hostUid'] == _me
                    ? tr('Supprimer la partie (mise remboursée)', 'Delete game (stake refunded)')
                    : tr('Quitter (mise remboursée)', 'Leave (stake refunded)'),
                style: const TextStyle(color: Colors.white70)),
          ),
        ]),
      ),
    ]);
  }

  // ------------------------------------------------------------ table

  Widget _tableWithBurst(Map<String, dynamic> v) {
    final body = _tableBody(v);
    if (v['over'] != true || _dealtFor != '${v['id']}') return body;
    final players = [for (final p in v['players'] as List) Map<String, dynamic>.from(p as Map)];
    final winners = [for (final w in (v['winnerUids'] as List? ?? [])) '$w'];
    if (winners.isEmpty || winners.length == players.length) return body;
    if (!_revealed(v)) return body;
    // Fin de manche (dernier pli ou combinaison) : on laisse les dernières cartes
    // à l'écran pendant 3 secondes avant d'annoncer le vainqueur.
    final holdId = '${v['id']}';
    if (_holdDone != holdId) {
      _holdT ??= Timer(const Duration(seconds: 3), () {
        _holdT = null;
        if (mounted) setState(() => _holdDone = holdId);
      });
      return body;
    }
    final stake = (v['stake'] as num?)?.toInt() ?? 0;
    final prize = (v['prize'] as num?)?.toInt() ?? 0;
    final won = winners.contains(_me);
    final lost = !won && players.any((p) => p['uid'] == _me);
    final nid = ('${v['nextId'] ?? ''}' == 'null') ? '' : '${v['nextId'] ?? ''}';
    final lostAmt = v['corat'] == true ? 0 : stake;
    String nm = '?';
    for (final p in players) {
      if (p['uid'] == winners.first) nm = '${p['name']}';
    }
    final corat = v['corat'] == true;
    final title = won
        ? (corat ? tr('COURAT ! Tu as gagné !', 'COURAT! You won!') : tr('Tu as gagné !', 'You won!'))
        : (corat ? tr('COURAT pour $nm !', 'COURAT for $nm!') : tr('$nm gagne !', '$nm wins!'));
    return Stack(children: [
      body,
      Positioned.fill(
        child: StreamBuilder<int>(
          stream: Wallet.watch(_me),
          builder: (c, s) => _WinBurst(
            key: ValueKey('fapburst-${v['id']}'),
            title: lost ? tr('Vous avez perdu', 'You lost') : title,
            lost: lost,
            amount: lost ? lostAmt : (stake > 0 ? prize * winners.length : 0),
            balance: s.hasData ? s.data : null,
            onReplay: !players.any((p) => p['uid'] == _me) ? null : () => _goNext(() => nid.isEmpty ? Wallet.cardsRematch(widget.gameId) : Wallet.cardsJoin(gameId: nid)),
            replayNeed: stake * ((v['game'] == 'fapfap' || v['game'] == 'anticote') ? 2 : 1),
            onBack: () => Navigator.of(context).maybePop(),
            rows: [for (final p in players) _RpRow('${p['name']}', p['uid'] == _me)],
            nextOpened: nid.isNotEmpty,
          ),
        ),
      ),
    ]);
  }

  Widget _tableBody(Map<String, dynamic> v) {
    final players = [for (final p in v['players'] as List) Map<String, dynamic>.from(p as Map)];
    final over = v['over'] == true;
    final turn = '${v['turnUid']}';
    final myTurn = !over && turn == _me;
    final winners = _revealed(v) ? [for (final w in (v['winnerUids'] as List? ?? [])) '$w'] : <String>[];
    String nameOf(String uid) => _firstOf(players.where((p) => p['uid'] == uid).map((p) => '${p['name']}')) ?? '?';
    final stake = (v['stake'] as num?)?.toInt() ?? 0;
    final iWon = over && winners.contains(_me);
    final corat = v['corat'] == true;
    final nextId = '${v['nextId']}';
    final myHand = _cardsOf(v['myHand']);
    final legal = {for (final x in (v['legal'] as List? ?? [])) (x as num).toInt()};
    final earlyOk = {for (final x in (v['earlyOk'] as List? ?? [])) (x as num).toInt()};
    final canPass = v['canPass'] == true && myTurn;
    final showPass = (v['showPass'] == true || canPass) && myTurn;
    final trick = [for (final t in (v['trick'] as List? ?? [])) Map<String, dynamic>.from(t as Map)];
    final prev = v['prevTrick'] is Map ? Map<String, dynamic>.from(v['prevTrick'] as Map) : null;
    final n = players.length;
    final prize = (v['prize'] as num?)?.toInt() ?? 0;

    return Column(children: [
      _bar(v),
      _geoBanner(),
      Expanded(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
          children: [
            if (!over)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(children: [
                  Expanded(
                    child: Text(
                      myTurn
                          ? tr('C\'est ton tour !', "It's your turn!")
                          : tr('Au tour de ${nameOf(turn)}', "${nameOf(turn)}'s turn"),
                      style: TextStyle(
                          color: myTurn ? _gold : Colors.white, fontWeight: FontWeight.w900, fontSize: 17),
                    ),
                  ),
                  Text('${tr('Pli', 'Trick')} ${((v['trickNo'] as num?)?.toInt() ?? 0) + 1}/5',
                      style: const TextStyle(color: Colors.white70)),
                  const SizedBox(width: 10),
                  Text('⏱ $_secLeft s', style: const TextStyle(color: Colors.white70)),
                ]),
              ),
            if (over && _revealed(v))
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  color: iWon ? const Color(0xFF1B8A3A) : const Color(0xFF8E2A22),
                ),
                child: Column(children: [
                  if (corat)
                    const Text('COURAT !',
                        style: TextStyle(color: _gold, fontSize: 28, fontWeight: FontWeight.w900, letterSpacing: 4)),
                  Text(
                    iWon
                        ? tr('Tu as gagné !', 'You won!')
                        : tr('${winners.isEmpty ? '?' : nameOf(winners.first)} gagne',
                            '${winners.isEmpty ? '?' : nameOf(winners.first)} wins'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w900),
                  ),
                  if (_fapRuleText('${v['fapRule']}').isNotEmpty)
                    Text(_fapRuleText('${v['fapRule']}'),
                        textAlign: TextAlign.center, style: const TextStyle(color: _goldSoft, fontWeight: FontWeight.w800)),
                  if (stake > 0 && iWon)
                    Text(tr('+ ${_fcfa(prize)} sur ton compte', '+ ${_fcfa(prize)} to your account'),
                        style: const TextStyle(color: Colors.white)),
                  if (stake > 0 && !iWon)
                    Text(
                      corat
                          ? tr('Perdu : − ${_fcfa(stake * 2)}', 'Lost: − ${_fcfa(stake * 2)}')
                          : tr('Perdu : − ${_fcfa(stake)} (ta 2e mise est rendue)',
                              'Lost: − ${_fcfa(stake)} (your 2nd stake is returned)'),
                      style: const TextStyle(color: Colors.white),
                    ),
                  Text(tr('Prochain distributeur : ${nameOf('${v['nextDealerUid']}')}',
                          'Next dealer: ${nameOf('${v['nextDealerUid']}')}'),
                      style: const TextStyle(color: _goldSoft, fontWeight: FontWeight.w800)),
                ]),
              ),
            // Fin de manche : le dernier pli (toutes les cartes, dont celle du dernier joueur) reste affiché.
            if (over && prev != null)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(16)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr('Dernier pli', 'Last trick'),
                      style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Wrap(spacing: 10, runSpacing: 6, children: [
                    for (final t in (prev['plays'] as List? ?? const []))
                      Column(mainAxisSize: MainAxisSize.min, children: [
                        _PopIn(
                            key: ValueKey('lt-${(t as Map)['card']}'),
                            child: _CardView(card: _decode((t['card'] as num).toInt()), w: 60)),
                        Text(nameOf('${t['uid']}'), style: const TextStyle(color: Colors.white70, fontSize: 11)),
                      ]),
                  ]),
                ]),
              ),
            // pli en cours
            if (!over)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(16)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr('Pli en cours', 'Current trick'),
                      style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  if (trick.isEmpty)
                    Text(
                      prev != null
                          ? tr('${nameOf('${prev['winner']}')} a gagné le pli précédent et entame.',
                              '${nameOf('${prev['winner']}')} won the previous trick and leads.')
                          : tr('${nameOf(turn)} entame et choisit la famille.', '${nameOf(turn)} leads and picks the suit.'),
                      style: const TextStyle(color: Colors.white54, fontSize: 12),
                    )
                  else
                    Wrap(spacing: 10, runSpacing: 6, children: [
                      for (final t in trick)
                        Column(mainAxisSize: MainAxisSize.min, children: [
                          _PopIn(key: ValueKey('tr-${t['card']}'), child: _CardView(card: _decode((t['card'] as num).toInt()), w: 60)),
                          Text(nameOf('${t['uid']}'), style: const TextStyle(color: Colors.white70, fontSize: 11)),
                        ]),
                    ]),
                ]),
              ),
            _FeltTable(
              center: const _CardView(card: null, up: false, w: 34),
              seats: [for (final i in _feltOrder(players, _me)) _seat(v, players[i], i, turn, winners, over)],
            ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
        child: over
            ? Column(children: [
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFEF6C00),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                    ),
                    onPressed: _busy
                        ? null
                        : () => _goNext(() => nextId.isEmpty
                            ? Wallet.cardsRematch(widget.gameId)
                            : Wallet.cardsJoin(gameId: nextId)),
                    child: Text(
                      nextId.isEmpty
                          ? tr('Manche suivante${stake > 0 ? ' · ${_fcfa(stake * 2)} bloqués' : ''}',
                              'Next round${stake > 0 ? ' · ${_fcfa(stake * 2)} locked' : ''}')
                          : tr('Rejoindre la manche suivante${stake > 0 ? ' · ${_fcfa(stake * 2)} bloqués' : ''}',
                              'Join the next round${stake > 0 ? ' · ${_fcfa(stake * 2)} locked' : ''}'),
                      style: const TextStyle(fontWeight: FontWeight.w900),
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  child: Text(tr('Quitter la table', 'Leave the table'), style: const TextStyle(color: Colors.white70)),
                ),
              ])
            : Column(mainAxisSize: MainAxisSize.min, children: [
                if (((v['passedUids'] as List?) ?? const []).contains(_me))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      tr('⏭ Tu es en passe : tes 2 cartes sont gardées, elles seront jouées à la fin.',
                          '⏭ You passed: your 2 cards are kept and will be played at the end.'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: _goldSoft, fontSize: 12, fontWeight: FontWeight.w800),
                    ),
                  ),
                Text(
                  myTurn
                      ? (trick.isEmpty
                          ? tr('Choisis une carte pour entamer', 'Pick a card to lead')
                          : (legal.length < myHand.length
                              ? tr('Tu dois fournir la famille demandée', 'You must follow the led suit')
                              : tr('Tu n\'as pas la famille : joue ce que tu veux', 'No card of that suit: play anything')))
                      : tr('Ta main', 'Your hand'),
                  style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                if (showPass)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: SizedBox(
                      width: double.infinity,
                      height: 44,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: canPass ? _gold : Colors.white38,
                          side: BorderSide(color: canPass ? _gold : Colors.white24, width: 2),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        onPressed: _busy
                            ? null
                            : (canPass
                                ? _passTurn
                                : () => ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                                    content: Text(tr(
                                        'Tu ne peux pas passer : il te faut un 3 ou une carte plus petite que la famille demandée.',
                                        'You cannot pass: you need a 3 or a card lower than the led suit.'))))),
                        icon: const Icon(Icons.skip_next),
                        label: Text(tr('Passe (je laisse jouer la dernière carte)', 'Pass (let the last card be played)'),
                            style: const TextStyle(fontWeight: FontWeight.w900)),
                      ),
                    ),
                  ),
                if (!myTurn && earlyOk.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      tr('Tu as joué un 10 (ou le 9 de pique) : tu peux déjà jouer ta prochaine carte de la même famille.',
                          'You played a 10 (or the 9 of spades): you may already play your next card of the same suit.'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: _goldSoft, fontSize: 12, fontWeight: FontWeight.w800),
                    ),
                  ),
                _FanHand(
                  cards: myHand,
                  legal: (!myTurn && earlyOk.isNotEmpty) ? earlyOk : legal,
                  canPlay: (myTurn || earlyOk.isNotEmpty) && !_busy,
                  fly: _flyCode,
                  hidden: _hidden,
                  onPlay: (cd) => _playCard(cd, early: !myTurn && earlyOk.isNotEmpty),
                ),
              ]),
      ),
    ]);
  }

  Widget _seat(Map<String, dynamic> v, Map<String, dynamic> p, int idx, String turn, List<String> winners, bool over) {
    final uid = '${p['uid']}';
    final mine = uid == _me;
    final isTurn = !over && uid == turn;
    final win = over && winners.contains(uid);
    final left = (p['count'] as num?)?.toInt() ?? 0;
    final passed = ((v['passedUids'] as List?) ?? const []).contains(uid);
    final early = v['early'] is Map && '${(v['early'] as Map)['uid']}' == uid;
    return _feltSeat(
      name: '${p['name']}',
      color: _seatColors[idx % 6],
      mine: mine,
      isTurn: isTurn,
      win: win,
      badges: [
        if (passed)
          Container(
            margin: const EdgeInsets.only(left: 4),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(color: const Color(0xFFEF6C00), borderRadius: BorderRadius.circular(8)),
            child: Text(tr('PASSE', 'PASS'),
                style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)),
          ),
        if (isTurn) const Text(' ⏳', style: TextStyle(fontSize: 14)),
        if (win) const Text(' 🏆', style: TextStyle(fontSize: 16)),
        if (!over) Text('  🂠$left', style: const TextStyle(color: Colors.white70, fontSize: 11)),
      ],
      played: _cardsOf(p['table']),
      early: early ? _decode(((v['early'] as Map)['card'] as num).toInt()) : null,
      hand: over ? _cardsOf(p['cards']) : const [],
    );
  }
}


/// Défis entre joueurs pendant la création de la table (Anti-Cote / Tchek).
/// Le défi est envoyé au joueur ciblé comme une invitation : il accepte ou refuse.
class _DuelPanel extends StatefulWidget {
  const _DuelPanel({
    required this.gameId,
    required this.view,
    required this.me,
    required this.tchek,
    required this.onChanged,
  });

  final String gameId;
  final Map<String, dynamic> view;
  final String me;
  final bool tchek;
  final Future<void> Function() onChanged;

  @override
  State<_DuelPanel> createState() => _DuelPanelState();
}

class _DuelPanelState extends State<_DuelPanel> {
  bool _busy = false;

  Future<void> _run(Future<Map<String, dynamic>> Function() f) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await f();
      await widget.onChanged();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(Wallet.errorText(e))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _newDuel(List<Map<String, dynamic>> rivals) async {
    final amountCtrl = TextEditingController(text: '${Wallet.minStake}');
    var target = '';
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF14202B),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Padding(
          padding: EdgeInsets.fromLTRB(18, 18, 18, 18 + MediaQuery.of(ctx).viewInsets.bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('Défier un joueur', 'Challenge a player'),
                style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
            const SizedBox(height: 6),
            Text(
              widget.tchek
                  ? tr('Si un autre joueur gagne la manche, celui qui a le moins de cartes à la fin gagne le défi.',
                      'If a third player wins the round, whoever has the fewest cards left wins the challenge.')
                  : tr('Le meilleur total de la manche gagne le défi. Égalité : remboursé.',
                      'The best total of the round wins the challenge. Tie: refunded.'),
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: target,
              dropdownColor: const Color(0xFF14202B),
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(labelText: tr('Adversaire', 'Rival')),
              items: [
                DropdownMenuItem(value: '', child: Text(tr('Tous les adversaires', 'All rivals'))),
                for (final p in rivals) DropdownMenuItem(value: '${p['uid']}', child: Text('${p['name']}')),
              ],
              onChanged: (x) => setS(() => target = x ?? ''),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: amountCtrl,
              keyboardType: TextInputType.number,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(labelText: tr('Mise du défi (FCFA)', 'Challenge stake (FCFA)')),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton(
                onPressed: () {
                  final amount = int.tryParse(amountCtrl.text.trim()) ?? 0;
                  if (amount < Wallet.minStake) {
                    ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(
                        content: Text(tr('Mise minimum : ${_fcfa(Wallet.minStake)}', 'Minimum: ${_fcfa(Wallet.minStake)}'))));
                    return;
                  }
                  Navigator.of(ctx).pop();
                  _run(() => Wallet.cardsBetPropose(
                        gameId: widget.gameId,
                        type: 'duel',
                        amount: amount,
                        targetUid: target.isEmpty ? null : target,
                      ));
                },
                child: Text(tr('Envoyer le défi', 'Send the challenge'), style: const TextStyle(fontWeight: FontWeight.w900)),
              ),
            ),
          ]),
        ),
      ),
    );
    amountCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.view;
    // Défis possibles à la création (salle d'attente) ET pendant la manche.
    final waiting = (v['status'] == 'waiting' || v['status'] == 'playing') && v['over'] != true;
    final bets = [for (final b in (v['bets'] as List? ?? [])) Map<String, dynamic>.from(b as Map)];
    final players = [for (final p in (v['players'] as List? ?? [])) Map<String, dynamic>.from(p as Map)];
    final rivals = players.where((p) => p['uid'] != widget.me).toList();
    final iAmIn = players.any((p) => p['uid'] == widget.me);
    final stake = (v['stake'] as num?)?.toInt() ?? 0;
    if (stake <= 0 && bets.isEmpty) return const SizedBox.shrink();
    String nameOf(String u) => _firstOf(players.where((p) => p['uid'] == u).map((p) => '${p['name']}')) ?? '?';
    String status(Map<String, dynamic> b) {
      switch ('${b['status']}') {
        case 'open':
          return tr('en attente de réponse', 'waiting for an answer');
        case 'accepted':
          return '${tr('accepté par', 'accepted by')} ${b['opponentName']}';
        case 'cancelled':
          return tr('annulé · remboursé', 'cancelled · refunded');
        case 'declined':
          return tr('refusé', 'declined');
        case 'expired':
          return tr('expiré · remboursé', 'expired · refunded');
        case 'settled':
          final w = '${b['winnerUid']}';
          if (b['result'] == 'refund' || w.isEmpty) return tr('égalité · remboursé', 'tie · refunded');
          return '${tr('gagné par', 'won by')} ${nameOf(w)}';
        default:
          return '${b['status']}';
      }
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.sports_mma, color: Color(0xFFFFD54F), size: 18),
          const SizedBox(width: 6),
          Expanded(
            child: Text(tr('Défis entre joueurs', 'Player challenges'),
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
          ),
          if (waiting && iAmIn && rivals.isNotEmpty && stake > 0)
            TextButton(
              onPressed: _busy ? null : () => _newDuel(rivals),
              child: Text(tr('+ Défier', '+ Challenge'), style: const TextStyle(fontWeight: FontWeight.w900)),
            ),
        ]),
        if (bets.isEmpty)
          Text(
            tr('Défie un joueur : il reçoit une invitation et accepte ou refuse.',
                'Challenge a player: he gets an invitation and accepts or declines.'),
            style: const TextStyle(color: Colors.white54, fontSize: 12),
          ),
        for (final b in bets)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    '${b['proposerName']} ⚔ ${'${b['targetName']}'.isEmpty ? tr('tous ses adversaires', 'all rivals') : b['targetName']} · ${_fcfa((b['amount'] as num).toInt())}',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                  Text(
                    '${tr('Gain du vainqueur', 'Winner prize')} ${_fcfa(((b['prize'] ?? (b['amount'] as num) * 2) as num).toInt())}'
                    ' · ${tr('mise de chacun', 'stake each')} ${_fcfa((b['amount'] as num).toInt())}',
                    style: const TextStyle(color: Color(0xFFFFE082), fontSize: 11),
                  ),
                  Text(status(b), style: const TextStyle(color: Colors.white54, fontSize: 11)),
                  if ('${b['status']}' == 'open' && '${b['targetUid']}' == widget.me)
                    Container(
                      margin: const EdgeInsets.only(top: 2),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                      decoration: BoxDecoration(color: const Color(0xFFFFC21A), borderRadius: BorderRadius.circular(8)),
                      child: Text(tr('DÉFI POUR TOI', 'CHALLENGE FOR YOU'),
                          style: const TextStyle(color: Colors.black, fontSize: 10, fontWeight: FontWeight.w900)),
                    ),
                ]),
              ),
              if ('${b['status']}' == 'open' && waiting) ...[
                if (b['proposerUid'] == widget.me)
                  TextButton(
                    onPressed: _busy ? null : () => _run(() => Wallet.cardsBetCancel(widget.gameId, '${b['id']}')),
                    child: Text(tr('Annuler', 'Cancel')),
                  )
                else if (iAmIn && ('${b['targetUid']}'.isEmpty || b['targetUid'] == widget.me)) ...[
                  TextButton(
                    onPressed: _busy ? null : () => _run(() => Wallet.cardsBetAccept(widget.gameId, '${b['id']}')),
                    child: Text(tr('Accepter', 'Accept'),
                        style: const TextStyle(color: Color(0xFF7CFFB0), fontWeight: FontWeight.w900)),
                  ),
                  if ('${b['targetUid']}' == widget.me)
                    TextButton(
                      onPressed: _busy ? null : () => _run(() => Wallet.cardsBetCancel(widget.gameId, '${b['id']}')),
                      child: Text(tr('Refuser', 'Decline')),
                    ),
                ],
              ],
            ]),
          ),
      ]),
    );
  }
}

// ---------------------------------------------------------------- pari CHAT

String _chatLabel(int n) {
  if (n == 1) return tr('1ER CHAT', '1ST CHAT');
  final en = n == 2 ? 'ND' : n == 3 ? 'RD' : 'TH';
  return tr('${n}ÈME CHAT', '$n$en CHAT');
}

/// Pari CHAT (TIAH et ANTI-COTE) : on parie sur le rang d'une carte du milieu (1er CHAT, 2ÈME CHAT…).
/// Placé avant le départ ; réglé dès la distribution : la carte de plus grande valeur gagne.
class _ChatPanel extends StatefulWidget {
  const _ChatPanel({required this.gameId, required this.view, required this.me, required this.onChanged});

  final String gameId;
  final Map<String, dynamic> view;
  final String me;
  final Future<void> Function() onChanged;

  @override
  State<_ChatPanel> createState() => _ChatPanelState();
}

class _ChatPanelState extends State<_ChatPanel> {
  bool _busy = false;

  Future<void> _run(Future<Map<String, dynamic>> Function() f) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await f();
      await widget.onChanged();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(Wallet.errorText(e))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pick({required int amount, required int max, Set<int> taken = const <int>{}}) async {
    final amountCtrl = TextEditingController(text: '${amount > 0 ? amount : Wallet.minStake}');
    var n = 0;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF14202B),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Padding(
          padding: EdgeInsets.fromLTRB(18, 18, 18, 18 + MediaQuery.of(ctx).viewInsets.bottom),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(amount > 0 ? tr('Rejoindre le pari CHAT', 'Join the CHAT bet') : tr('Lancer un pari CHAT', 'Start a CHAT bet'),
                  style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
              const SizedBox(height: 6),
              Text(
                tr('Choisis le rang de la carte du milieu sur laquelle tu paries. La carte de plus grande valeur gagne la cagnotte. Égalité : la cagnotte est partagée. Commission : 5 %.',
                    'Pick the rank of the middle card you bet on. The highest card value wins the pot. Tie: the pot is shared. Commission: 5%.'),
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 4, children: [
                for (var i = 1; i <= max; i++)
                  ChoiceChip(
                    label: Text(_chatLabel(i)),
                    selected: n == i,
                    selectedColor: _gold,
                    disabledColor: Colors.white12,
                    tooltip: taken.contains(i) ? tr('Déjà pris', 'Already taken') : null,
                    onSelected: taken.contains(i) ? null : (_) => setS(() => n = i),
                  ),
              ]),
              const SizedBox(height: 10),
              if (amount > 0)
                Text('${tr('Mise du pari', 'Bet stake')} : ${_fcfa(amount)}',
                    style: const TextStyle(color: _goldSoft, fontWeight: FontWeight.w900))
              else
                TextField(
                  controller: amountCtrl,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(labelText: tr('Mise du pari CHAT (FCFA)', 'CHAT bet stake (FCFA)')),
                ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton(
                  onPressed: () {
                    if (n == 0) {
                      ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text(tr('Choisis un CHAT.', 'Pick a CHAT.'))));
                      return;
                    }
                    final a = amount > 0 ? amount : (int.tryParse(amountCtrl.text.trim()) ?? 0);
                    if (a < Wallet.minStake) {
                      ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(
                          content: Text(tr('Mise minimum : ${_fcfa(Wallet.minStake)}', 'Minimum: ${_fcfa(Wallet.minStake)}'))));
                      return;
                    }
                    amountCtrl.text = '$a';
                    Navigator.of(ctx).pop(true);
                  },
                  child: Text(tr('Confirmer', 'Confirm'), style: const TextStyle(fontWeight: FontWeight.w900)),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
    final a = amount > 0 ? amount : (int.tryParse(amountCtrl.text.trim()) ?? 0);
    amountCtrl.dispose();
    if (ok == true && n > 0) {
      await _run(() => Wallet.cardsChatJoin(gameId: widget.gameId, n: n, amount: a));
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.view;
    final game = '${v['game']}';
    if (game != 'tiah' && game != 'anticote') return const SizedBox.shrink();
    final chat = v['chat'] is Map ? Map<String, dynamic>.from(v['chat'] as Map) : null;
    final waiting = v['status'] == 'waiting';
    final stake = (v['stake'] as num?)?.toInt() ?? 0;
    final players = [for (final p in (v['players'] as List? ?? [])) Map<String, dynamic>.from(p as Map)];
    final iAmIn = players.any((p) => p['uid'] == widget.me);
    final canBet = waiting && stake > 0 && iAmIn;
    final maxN = game == 'tiah' ? 10 : ((v['maxPlayers'] as num?)?.toInt() ?? 4) + 1;
    if (chat == null && !canBet) return const SizedBox.shrink();

    final status = chat == null ? 'none' : '${chat['status']}';
    final amount = (chat?['amount'] as num?)?.toInt() ?? 0;
    final entries = [for (final e in (chat?['entries'] as List? ?? [])) Map<String, dynamic>.from(e as Map)];
    final winners = [for (final w in (chat?['winners'] as List? ?? [])) '$w'];
    final voidUids = [for (final w in (chat?['voidUids'] as List? ?? [])) '$w'];
    final cards = [for (final c in (chat?['cards'] as List? ?? [])) (c as num).toInt()];
    final mine = entries.any((e) => e['uid'] == widget.me);
    final settled = status == 'settled' || status == 'void';

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.black26,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: settled && status == 'settled' ? _gold.withOpacity(0.6) : Colors.white12),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Text('🐱', style: TextStyle(fontSize: 18)),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              amount > 0 ? '${tr('Pari CHAT', 'CHAT bet')} · ${_fcfa(amount)}' : tr('Pari CHAT', 'CHAT bet'),
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900),
            ),
          ),
          if (waiting && stake > 0 && iAmIn && !mine && (chat == null || status == 'open'))
            TextButton(
              onPressed: _busy ? null : () => _pick(amount: amount, max: maxN, taken: {for (final e in entries) (e['n'] as num).toInt()}),
              child: Text(chat == null ? tr('+ Lancer', '+ Start') : tr('+ Rejoindre', '+ Join'),
                  style: const TextStyle(color: _gold, fontWeight: FontWeight.w900)),
            ),
          if (waiting && mine)
            TextButton(
              onPressed: _busy ? null : () => _run(() => Wallet.cardsChatLeave(widget.gameId)),
              child: Text(tr('Retirer ma mise', 'Withdraw'), style: const TextStyle(color: Colors.white70)),
            ),
        ]),
        if (chat == null)
          Text(
            tr('Parie sur le rang d\'une carte du milieu (1er CHAT, 2ÈME CHAT…) : la carte de plus grande valeur gagne la cagnotte. À placer avant le départ.',
                'Bet on the rank of a middle card (1st CHAT, 2nd CHAT…): the highest card value wins the pot. Place it before the start.'),
            style: const TextStyle(color: Colors.white54, fontSize: 12),
          )
        else ...[
          for (final e in entries)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(children: [
                Expanded(
                  child: Text(
                    '${e['name']}${e['uid'] == widget.me ? ' (${tr('toi', 'you')})' : ''} · ${_chatLabel((e['n'] as num).toInt())}',
                    style: TextStyle(
                        color: winners.contains(e['uid']) ? _gold : Colors.white,
                        fontWeight: winners.contains(e['uid']) ? FontWeight.w900 : FontWeight.w600,
                        fontSize: 13),
                  ),
                ),
                if (settled && e['value'] != null)
                  Text('${e['value']}${winners.contains(e['uid']) ? '  🏆' : ''}${voidUids.contains(e['uid']) ? '  ↩' : ''}',
                      style: TextStyle(color: winners.contains(e['uid']) ? _gold : Colors.white70, fontWeight: FontWeight.w900)),
              ]),
            ),
          if (!settled)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '${tr('Cagnotte', 'Pot')} : ${_fcfa(amount * entries.length)} · ${tr('commission', 'commission')} 5 %',
                style: const TextStyle(color: Colors.white54, fontSize: 11),
              ),
            ),
          if (settled && cards.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(alignment: WrapAlignment.center, spacing: 4, runSpacing: 6, children: [
              for (var i = 0; i < cards.length; i++)
                Column(mainAxisSize: MainAxisSize.min, children: [
                  _CardView(card: _decode(cards[i]), w: 30),
                  Text('${i + 1}', style: const TextStyle(color: Colors.white54, fontSize: 10, fontWeight: FontWeight.w800)),
                ]),
            ]),
          ],
          if (status == 'settled')
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                winners.length == 1
                    ? '${tr('Gagnant', 'Winner')} : ${entries.where((e) => e['uid'] == winners.first).map((e) => '${e['name']}').join()} · ${_fcfa((chat?['each'] as num?)?.toInt() ?? 0)}'
                    : '${tr('Égalité : partage', 'Tie: shared')} ${_fcfa((chat?['each'] as num?)?.toInt() ?? 0)} ${tr('chacun', 'each')}',
                style: const TextStyle(color: _gold, fontWeight: FontWeight.w900),
              ),
            ),
          if (status == 'void' || ('${chat?['note']}').isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('${chat?['note']}', style: const TextStyle(color: Colors.white54, fontSize: 11)),
            ),
        ],
      ]),
    );
  }
}
