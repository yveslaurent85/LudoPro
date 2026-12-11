import 'dart:async';
import 'dart:math';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';

import 'accounts.dart';
import 'lang.dart';

/// PRESTIGE HIGH & LOW — jeu de prédiction de cartes (LUDO PRESTIGE / KATIKAGAMES).
/// Tous les tirages, cotes et gains sont calculés par le serveur ; l'écran ne fait qu'afficher.
const Color _kGold = Color(0xFFFFC21A);
const Color _kGold2 = Color(0xFFB8860B);
const Color _kBlack = Color(0xFF0A0A0C);
const Color _kPanel = Color(0xFF17171C);

const List<String> _kRanks = ['2', '3', '4', '5', '6', '7', '8', '9', '10', 'J', 'Q', 'K', 'A'];
const List<String> _kSuits = ['♠', '♥', '♦', '♣'];

String _rankOf(int id) => _kRanks[id % 13];
String _suitOf(int id) => _kSuits[(id ~/ 13) % 4];
bool _isRed(int id) => ((id ~/ 13) % 4) == 1 || ((id ~/ 13) % 4) == 2;

int _int(dynamic v, [int def = 0]) => v is num ? v.toInt() : def;
double _dbl(dynamic v, [double def = 0]) => v is num ? v.toDouble() : def;
String _x(double m) => '${m.toStringAsFixed(2)}x';

String _newOp() {
  final r = Random.secure();
  final a = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  final b = List.generate(8, (_) => r.nextInt(36).toRadixString(36)).join();
  return '$a$b';
}

class HiLoPage extends StatefulWidget {
  const HiLoPage({super.key});

  @override
  State<HiLoPage> createState() => _HiLoPageState();
}

class _HiLoPageState extends State<HiLoPage> with SingleTickerProviderStateMixin {
  Map<String, dynamic> _cfg = const {};
  Map<String, dynamic>? _game;
  int _real = 0;
  int _demo = 0;
  String _mode = 'demo';
  int _stake = 100;
  bool _loading = true;
  bool _busy = false;
  int? _drawn; // carte révélée à droite pendant l'animation
  String? _banner;
  int? _keep; // carte conservée d'une partie à l'autre
  Color _bannerColor = _kGold;
  Timer? _bannerTimer;
  StreamSubscription<int>? _sub;
  late final AnimationController _flip;

  @override
  void initState() {
    super.initState();
    _flip = AnimationController(vsync: this, duration: const Duration(milliseconds: 650));
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null) {
      _sub = Wallet.watch(uid).listen((b) {
        if (mounted) setState(() => _real = b);
      });
    }
    _load();
  }

  @override
  void dispose() {
    _sub?.cancel();
    _bannerTimer?.cancel();
    _flip.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------------ données

  Future<void> _load() async {
    try {
      final r = await Wallet.hiloStatus();
      _cfg = Map<String, dynamic>.from((r['cfg'] as Map?) ?? const {});
      _real = _int(r['real'], _real);
      _demo = _int(r['demo']);
      _keep = r['keep'] == null ? null : _int(r['keep']);
      final g = r['game'];
      _game = g is Map ? Map<String, dynamic>.from(g) : null;
      if (_game != null) {
        _mode = '${_game!['mode']}';
        _stake = _int(_game!['stake'], _stake);
      } else {
        final q = _quick;
        if (q.isNotEmpty && !q.contains(_stake)) _stake = max(_int(_cfg['minStake'], 100), q.first);
        if (_cfg['demoEnabled'] != true && _cfg['realEnabled'] == true) _mode = 'real';
      }
    } catch (e) {
      _toast('$e');
    }
    if (mounted) setState(() => _loading = false);
  }

  List<int> get _quick => [for (final v in (_cfg['quick'] as List? ?? const [])) _int(v)];
  int get _min => _int(_cfg['minStake'], 100);
  int get _max => _int(_cfg['maxStake'], 50000);
  bool get _active => _game != null && _game!['status'] == 'active';
  int get _balance => _mode == 'real' ? _real : _demo;
  List<int> get _cards => [for (final c in (_game?['cards'] as List? ?? const [])) _int(c)];

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  /// Appel avec le même identifiant d'opération rejoué en cas de coupure réseau
  /// (le serveur renvoie alors exactement le même résultat, sans double débit ni double gain).
  Future<Map<String, dynamic>> _retry(Future<Map<String, dynamic>> Function() f) async {
    for (var i = 0;; i++) {
      try {
        return await f();
      } on WalletException catch (e) {
        if (i < 2 && e.message.startsWith('Pas de connexion')) {
          await Future<void>.delayed(const Duration(milliseconds: 900));
          continue;
        }
        rethrow;
      }
    }
  }

  void _applyBalances(Map<String, dynamic> v) {
    final b = v['balance'];
    if (b is Map) {
      _real = _int(b['real'], _real);
      _demo = _int(b['demo'], _demo);
    }
  }

  void _showBanner(String text, Color c) {
    _bannerTimer?.cancel();
    setState(() {
      _banner = text;
      _bannerColor = c;
    });
    _bannerTimer = Timer(const Duration(milliseconds: 2600), () {
      if (mounted) setState(() => _banner = null);
    });
  }

  // ------------------------------------------------------------------ actions

  Future<void> _start() async {
    if (_busy || _active) return;
    if (_stake < _min || _stake > _max) {
      _toast(tr('La mise doit être entre $_min et $_max FCFA.', 'Stake must be between $_min and $_max FCFA.'));
      return;
    }
    if (_balance < _stake) {
      _toast(_mode == 'demo'
          ? tr('Solde démo insuffisant : remets-le à zéro.', 'Demo balance too low: reset it.')
          : tr('Solde insuffisant.', 'Insufficient balance.'));
      return;
    }
    HapticFeedback.mediumImpact();
    setState(() => _busy = true);
    try {
      final op = _newOp();
      final seed = _newOp();
      final v = await _retry(() => Wallet.hiloCreate(_mode, _stake, seed, op));
      _applyBalances(v);
      if (v['keep'] != null) _keep = _int(v['keep']);
      if (v['resumed'] == true) _toast(tr('Partie en cours reprise.', 'Resumed your game in progress.'));
      _flip.value = 0;
      setState(() {
        _game = v;
        _mode = '${v['mode']}';
        _stake = _int(v['stake'], _stake);
        _drawn = null;
        _banner = null;
      });
    } catch (e) {
      _toast('$e');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _predict(String choice) async {
    final g = _game;
    if (_busy || g == null || !_active) return;
    HapticFeedback.selectionClick();
    setState(() => _busy = true);
    try {
      final v = await _retry(() => Wallet.hiloPredict('${g['id']}', choice, _newOp()));
      final drawn = _int(v['drawn'], -1);
      // 1) on retourne la carte tirée, 2) on affiche le résultat.
      setState(() => _drawn = drawn);
      await _flip.forward(from: 0);
      await Future<void>.delayed(const Duration(milliseconds: 650));
      if (!mounted) return;
      _applyBalances(v);
      if (v['keep'] != null) _keep = _int(v['keep']);
      final ev = '${v['event']}';
      setState(() {
        _game = v;
        _drawn = null;
      });
      _flip.value = 0;
      final status = '${v['status']}';
      if (ev == 'lose') {
        HapticFeedback.heavyImpact();
        _showBanner('${tr('PERDU', 'LOST')}  −${Wallet.format(_int(v['stake']))}', const Color(0xFFE5484D));
      } else if (status == 'won') {
        HapticFeedback.heavyImpact();
        _showBanner('${tr('ENCAISSÉ', 'CASHED OUT')}  +${Wallet.format(_int(v['won']))}', const Color(0xFF35C759));
      } else {
        _showBanner(
            '${v['tie'] == true ? tr('ÉGALITÉ = GAGNÉ', 'TIE = WIN') : tr('GAGNÉ', 'WIN')}  ${_x(_dbl(v['mult']))}',
            const Color(0xFF35C759));
      }
    } catch (e) {
      _toast('$e');
      _drawn = null;
      _flip.value = 0;
      _load();
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _reroll() async {
    if (_busy || _active) return;
    HapticFeedback.selectionClick();
    setState(() => _busy = true);
    try {
      final r = await _retry(() => Wallet.hiloReroll());
      _keep = _int(r['keep']);
    } catch (e) {
      _toast('$e');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _cash() async {
    final g = _game;
    if (_busy || g == null || g['canCash'] != true) return;
    HapticFeedback.mediumImpact();
    setState(() => _busy = true);
    try {
      final v = await _retry(() => Wallet.hiloCashout('${g['id']}', _newOp()));
      _applyBalances(v);
      setState(() => _game = v);
      _showBanner('${tr('ENCAISSÉ', 'CASHED OUT')}  +${Wallet.format(_int(v['won']))}', const Color(0xFF35C759));
    } catch (e) {
      _toast('$e');
      _load();
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _resetDemo() async {
    try {
      final r = await Wallet.hiloDemoReset();
      setState(() => _demo = _int(r['demo']));
    } catch (e) {
      _toast('$e');
    }
  }

  void _setStake(int v) {
    if (_active || _busy) return;
    setState(() => _stake = v.clamp(_min, _max));
  }

  void _step(int dir) {
    final q = _quick..sort();
    if (q.isEmpty) return _setStake(_stake + dir * _min);
    if (dir > 0) {
      _setStake(q.firstWhere((v) => v > _stake, orElse: () => _stake + _min));
    } else {
      _setStake(q.lastWhere((v) => v < _stake, orElse: () => _stake - _min));
    }
  }

  // ------------------------------------------------------------------ interface

  @override
  Widget build(BuildContext context) {
    final realOn = _cfg['realEnabled'] == true;
    final demoOn = _cfg['demoEnabled'] != false;
    final suspended = _cfg['suspended'] == true;
    return Scaffold(
      backgroundColor: _kBlack,
      body: Container(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0, -0.2),
            radius: 1.1,
            colors: [Color(0xFF3A2A06), Color(0xFF14100A), _kBlack],
            stops: [0, 0.55, 1],
          ),
        ),
        child: SafeArea(
          child: _loading
              ? const Center(child: CircularProgressIndicator(color: _kGold))
              : Column(
                  children: [
                    _header(realOn, demoOn),
                    if (suspended)
                      Container(
                        width: double.infinity,
                        color: const Color(0xFF7A1F1F),
                        padding: const EdgeInsets.all(8),
                        child: Text(tr('Jeu temporairement suspendu.', 'Game temporarily suspended.'),
                            textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                      ),
                    _topStrip(),
                    Expanded(child: _table()),
                    _choices(),
                    _cashButton(),
                    _betPanel(suspended),
                    _footer(),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _header(bool realOn, bool demoOn) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 8, 0),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.arrow_back, color: Colors.white),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('PRESTIGE',
                    style: TextStyle(color: _kGold, fontSize: 11, letterSpacing: 4, fontWeight: FontWeight.w900, height: 1)),
                const Text('HIGH & LOW',
                    style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900, height: 1.1)),
              ],
            ),
          ),
          _modeChip(realOn, demoOn),
          IconButton(
            tooltip: tr('Historique', 'History'),
            onPressed: _showHistory,
            icon: const Icon(Icons.history, color: Colors.white),
          ),
          IconButton(
            tooltip: tr('Règles et équité', 'Rules and fairness'),
            onPressed: _showRules,
            icon: const Icon(Icons.help_outline, color: Colors.white),
          ),
        ],
      ),
    );
  }

  Widget _modeChip(bool realOn, bool demoOn) {
    Widget chip(String m, String label, bool enabled) {
      final sel = _mode == m;
      return GestureDetector(
        onTap: (!enabled || _active || _busy)
            ? (enabled ? null : () => _toast(tr('Ce mode n\'est pas activé pour le moment.', 'This mode is not enabled yet.')))
            : () => setState(() => _mode = m),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: sel ? _kGold : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Text(label,
              style: TextStyle(
                color: sel ? Colors.black : (enabled ? Colors.white : Colors.white30),
                fontSize: 12,
                fontWeight: FontWeight.w900,
              )),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _kGold2),
      ),
      child: Row(children: [
        chip('demo', tr('DÉMO', 'DEMO'), demoOn),
        chip('real', tr('RÉEL', 'REAL'), realOn),
      ]),
    );
  }

  Widget _topStrip() {
    final g = _game;
    final cards = _cards;
    final shown = cards.length > 1 ? cards.sublist(0, cards.length - 1) : <int>[];
    final visible = shown.length > 8 ? shown.sublist(shown.length - 8) : shown;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Row(
        children: [
          Expanded(
            child: Container(
              height: 50,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(color: _kPanel, borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.white12)),
              child: visible.isEmpty
                  ? Align(
                      alignment: Alignment.centerLeft,
                      child: Text(tr('Cartes jouées', 'Cards played'), style: const TextStyle(color: Colors.white38, fontSize: 12)),
                    )
                  : ListView(
                      scrollDirection: Axis.horizontal,
                      reverse: true,
                      children: [for (final c in visible.reversed) Padding(padding: const EdgeInsets.only(right: 4, top: 6, bottom: 6), child: _miniCard(c))],
                    ),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            height: 50,
            width: 92,
            decoration: BoxDecoration(color: _kPanel, borderRadius: BorderRadius.circular(12), border: Border.all(color: _kGold2)),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('${tr('Étape', 'Step')} ${_int(g?['steps'])}', style: const TextStyle(color: Colors.white60, fontSize: 11)),
                Text(_x(_dbl(g?['mult'], 0)),
                    style: const TextStyle(color: _kGold, fontSize: 17, fontWeight: FontWeight.w900)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _miniCard(int id) => Container(
        width: 26,
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(5)),
        alignment: Alignment.center,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_rankOf(id),
                style: TextStyle(color: _isRed(id) ? const Color(0xFFC62828) : Colors.black, fontSize: 11, fontWeight: FontWeight.w900, height: 1)),
            Text(_suitOf(id),
                style: TextStyle(color: _isRed(id) ? const Color(0xFFC62828) : Colors.black, fontSize: 11, height: 1)),
          ],
        ),
      );

  Widget _table() {
    final g = _game;
    // Partie terminée : la table garde la carte conservée (pas la carte tirée) pour la suivante.
    int? current = g == null ? null : _int(g['current'], -1);
    if (!_active) current = _keep ?? (g?['keep'] != null ? _int(g!['keep']) : current);
    return LayoutBuilder(builder: (context, box) {
      var h = min(box.maxHeight - 30, 230.0);
      final availW = (box.maxWidth - 30 - 28 - 20) / 2;
      final w = min(h * 0.70, availW);
      h = w / 0.70;
      return Stack(
        alignment: Alignment.center,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _ruler(h),
              const SizedBox(width: 14),
              // carte courante
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 350),
                transitionBuilder: (c, a) => ScaleTransition(scale: a, child: FadeTransition(opacity: a, child: c)),
                child: current != null && current >= 0
                    ? _bigCard(current, w, h, key: ValueKey('cur$current-${_cards.length}'))
                    : _emptyCard(w, h),
              ),
              const SizedBox(width: 14),
              // carte à venir (face cachée, retournée après la prédiction)
              AnimatedBuilder(
                animation: _flip,
                builder: (context, _) {
                  final showFace = _drawn != null && _flip.value > 0.5;
                  final angle = _drawn == null ? 0.0 : _flip.value * pi;
                  return Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.identity()
                      ..setEntry(3, 2, 0.001)
                      ..rotateY(showFace ? angle - pi : angle),
                    child: showFace
                        ? _bigCard(_drawn!, w, h)
                        : _backCard(w, h),
                  );
                },
              ),
            ],
          ),
          if (!_active && !_busy && _banner == null && _keep != null)
            Positioned(
              bottom: 0,
              child: GestureDetector(
                onTap: _reroll,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(18), border: Border.all(color: _kGold2)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.autorenew, color: _kGold, size: 16),
                    const SizedBox(width: 6),
                    Text(tr('Changer de carte', 'New card'), style: const TextStyle(color: _kGold, fontSize: 12, fontWeight: FontWeight.w800)),
                  ]),
                ),
              ),
            ),
          if (_banner != null)
            Positioned(
              bottom: 6,
              child: AnimatedOpacity(
                opacity: 1,
                duration: const Duration(milliseconds: 200),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.black87,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: _bannerColor, width: 2),
                  ),
                  child: Text(_banner!, style: TextStyle(color: _bannerColor, fontSize: 18, fontWeight: FontWeight.w900)),
                ),
              ),
            ),
        ],
      );
    });
  }

  Widget _ruler(double h) => SizedBox(
        height: h,
        width: 30,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: const [
            Text('A', style: TextStyle(color: _kGold, fontSize: 18, fontWeight: FontWeight.w900)),
            Icon(Icons.keyboard_arrow_up, color: Colors.white38, size: 20),
            Text('HIGH', style: TextStyle(color: Colors.white24, fontSize: 8, fontWeight: FontWeight.w900)),
            Text('LOW', style: TextStyle(color: Colors.white24, fontSize: 8, fontWeight: FontWeight.w900)),
            Icon(Icons.keyboard_arrow_down, color: Colors.white38, size: 20),
            Text('2', style: TextStyle(color: _kGold, fontSize: 18, fontWeight: FontWeight.w900)),
          ],
        ),
      );

  Widget _bigCard(int id, double w, double h, {Key? key}) {
    final red = _isRed(id);
    final c = red ? const Color(0xFFC62828) : const Color(0xFF111111);
    return Container(
      key: key,
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: const Color(0xFFFFFDF6),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _kGold, width: 2.5),
        boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 12, offset: Offset(0, 6))],
      ),
      child: Stack(
        children: [
          Positioned(
            top: 6,
            left: 8,
            child: Column(children: [
              Text(_rankOf(id), style: TextStyle(color: c, fontSize: h * 0.17, fontWeight: FontWeight.w900, height: 1)),
              Text(_suitOf(id), style: TextStyle(color: c, fontSize: h * 0.14, height: 1)),
            ]),
          ),
          Center(child: Text(_suitOf(id), style: TextStyle(color: c, fontSize: h * 0.42))),
          Positioned(
            bottom: 6,
            right: 8,
            child: Transform.rotate(
              angle: pi,
              child: Column(children: [
                Text(_rankOf(id), style: TextStyle(color: c, fontSize: h * 0.17, fontWeight: FontWeight.w900, height: 1)),
                Text(_suitOf(id), style: TextStyle(color: c, fontSize: h * 0.14, height: 1)),
              ]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _backCard(double w, double h) => Container(
        width: w,
        height: h,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: _kGold, width: 2.5),
          gradient: const LinearGradient(colors: [Color(0xFF1B1B20), Color(0xFF050506)], begin: Alignment.topLeft, end: Alignment.bottomRight),
          boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 12, offset: Offset(0, 6))],
        ),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: _kGold2.withOpacity(0.7)),
            ),
            alignment: Alignment.center,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('LP', style: TextStyle(color: _kGold, fontSize: h * 0.26, fontWeight: FontWeight.w900, letterSpacing: 2)),
                Text('PRESTIGE', style: TextStyle(color: _kGold2, fontSize: h * 0.06, letterSpacing: 3, fontWeight: FontWeight.w800)),
              ],
            ),
          ),
        ),
      );

  Widget _emptyCard(double w, double h) => Container(
        key: const ValueKey('empty'),
        width: w,
        height: h,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white24, width: 2),
        ),
        alignment: Alignment.center,
        child: Text('?', style: TextStyle(color: Colors.white24, fontSize: h * 0.4, fontWeight: FontWeight.w900)),
      );

  Widget _choices() {
    final o = _active ? (_game!['options'] as Map?) : null;
    Widget btn(String key, String label0, IconData icon0, Color bg, Color fg) {
      final opt = o == null ? null : o[key] as Map?;
      final avail = opt != null && opt['avail'] == true;
      final same = avail && opt!['same'] == true;
      final strict = avail && opt!['strict'] == true;
      final label = same ? tr('ÉGAL', 'SAME') : label0;
      final icon = same ? Icons.drag_handle : icon0;
      final sub = same ? tr('égalité', 'tie') : strict ? tr('strict', 'strict') : tr('ou égal', 'or same');
      final enabled = avail && !_busy;
      return Expanded(
        child: Column(
          children: [
            SizedBox(
              height: 54,
              width: double.infinity,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: bg,
                  foregroundColor: fg,
                  disabledBackgroundColor: Colors.white10,
                  disabledForegroundColor: Colors.white30,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                ),
                onPressed: enabled ? () => _predict(key) : null,
                icon: Icon(icon, size: 26),
                label: Text(label, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              avail ? '$sub · ${_x(_dbl(opt!['mult']))} · ${(100 * _dbl(opt['p'])).toStringAsFixed(0)} %' : '—',
              style: TextStyle(color: avail ? Colors.white : Colors.white30, fontSize: 13, fontWeight: FontWeight.w800),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      child: Row(children: [
        btn('low', 'LOW', Icons.keyboard_double_arrow_down, const Color(0xFF2A2A31), Colors.white),
        const SizedBox(width: 12),
        btn('high', 'HIGH', Icons.keyboard_double_arrow_up, _kGold, Colors.black),
      ]),
    );
  }

  Widget _cashButton() {
    final can = _game?['canCash'] == true && _active;
    final payout = _int(_game?['payout']);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      child: SizedBox(
        width: double.infinity,
        height: 50,
        child: ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF1FA84F),
            foregroundColor: Colors.white,
            disabledBackgroundColor: Colors.white10,
            disabledForegroundColor: Colors.white30,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          ),
          onPressed: can && !_busy ? _cash : null,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(tr('ENCAISSER', 'CASH OUT'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900, height: 1.1)),
              Text(can ? Wallet.format(payout) : '0 ${Wallet.currency}', style: const TextStyle(fontSize: 12, height: 1.1)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _betPanel(bool suspended) {
    final locked = _active || _busy;
    final q = _quick;
    return Container(
      margin: const EdgeInsets.fromLTRB(10, 0, 10, 4),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: _kPanel, borderRadius: BorderRadius.circular(18), border: Border.all(color: Colors.white12)),
      child: Column(
        children: [
          if (q.isNotEmpty)
            SizedBox(
              height: 32,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final v in q)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: GestureDetector(
                        onTap: locked ? null : () => _setStake(v),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: _stake == v ? _kGold : Colors.white10,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Text('$v',
                              style: TextStyle(
                                color: _stake == v ? Colors.black : (locked ? Colors.white30 : Colors.white),
                                fontWeight: FontWeight.w800,
                                fontSize: 13,
                              )),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          Row(
            children: [
              _round(Icons.remove, locked ? null : () => _step(-1)),
              Expanded(
                child: Column(
                  children: [
                    Text(tr('Mise', 'Stake'), style: const TextStyle(color: Colors.white54, fontSize: 11)),
                    Text(Wallet.format(_stake),
                        style: TextStyle(color: locked ? Colors.white54 : _kGold, fontSize: 20, fontWeight: FontWeight.w900)),
                  ],
                ),
              ),
              _round(Icons.add, locked ? null : () => _step(1)),
              const SizedBox(width: 10),
              SizedBox(
                height: 48,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1FA84F),
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: Colors.white10,
                    disabledForegroundColor: Colors.white30,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: (_active || _busy || suspended) ? null : _start,
                  icon: const Icon(Icons.play_arrow),
                  label: Text(_game != null && !_active ? tr('NOUVELLE PARTIE', 'NEW GAME') : tr('JOUER', 'PLAY'),
                      style: const TextStyle(fontWeight: FontWeight.w900)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _round(IconData i, VoidCallback? onTap) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Material(
          color: Colors.white10,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: Padding(padding: const EdgeInsets.all(9), child: Icon(i, color: onTap == null ? Colors.white30 : Colors.white, size: 20)),
          ),
        ),
      );

  Widget _footer() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 2, 14, 8),
      child: Row(
        children: [
          Text(_mode == 'demo' ? tr('MODE DÉMO · crédits virtuels', 'DEMO MODE · virtual credits') : tr('ARGENT RÉEL', 'REAL MONEY'),
              style: TextStyle(color: _mode == 'demo' ? Colors.white54 : const Color(0xFF35C759), fontSize: 11, fontWeight: FontWeight.w800)),
          if (_mode == 'demo' && !_active)
            TextButton(
              onPressed: _resetDemo,
              style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8), minimumSize: const Size(0, 28)),
              child: Text(tr('Remettre à 10 000', 'Reset to 10,000'), style: const TextStyle(color: _kGold, fontSize: 11)),
            ),
          const Spacer(),
          Text(Wallet.format(_balance), style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900)),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ feuilles

  void _showRules() {
    final rtp = _dbl(_cfg['rtp'], 90);
    final g = _game;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _kPanel,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (c) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.8,
        maxChildSize: 0.95,
        builder: (c, sc) => ListView(
          controller: sc,
          padding: const EdgeInsets.all(18),
          children: [
            Text(tr('PRESTIGE HIGH & LOW', 'PRESTIGE HIGH & LOW'),
                style: const TextStyle(color: _kGold, fontSize: 20, fontWeight: FontWeight.w900)),
            const SizedBox(height: 10),
            _rule(tr('Choisis ta mise puis lance la partie : une première carte est montrée.',
                'Pick your stake and start: a first card is shown.')),
            _rule(tr('La dernière carte reste sur la table pour la partie suivante (encaissement ou perte). « Changer de carte » en tire une nouvelle.',
                'The last card stays on the table for the next game (cash-out or loss). “New card” draws another one.')),
            _rule(tr('Prédis si la prochaine carte sera HIGH ou égale (plus forte ou de même valeur) ou LOW ou égale (plus faible ou de même valeur). Ordre : 2 la plus faible … As la plus forte.',
                'Predict whether the next card is HIGH or same (higher or equal value) or LOW or same (lower or equal). Order: 2 lowest … Ace highest.')),
            _rule(tr('Bonne prédiction : ton multiplicateur augmente, tu peux ENCAISSER ou continuer. Mauvaise prédiction : la mise est perdue.',
                'Right call: your multiplier grows, you can CASH OUT or continue. Wrong call: the stake is lost.')),
            _rule(tr('Égalité (même valeur) : la prédiction est gagnée, que tu aies choisi HIGH ou LOW.',
                'Tie (same value): the prediction is won, whether you picked HIGH or LOW.')),
            _rule(tr('Sabot de 104 cartes (2 jeux de 52), tirage sans remise. Les cotes sont recalculées après chaque carte d\'après les cartes restantes.',
                '104-card shoe (2 decks of 52), drawn without replacement. Odds are recalculated after every card from the remaining cards.')),
            _rule(tr('Retour au joueur (RTP) : ${_rtpText(rtp)}. Il agit sur les multiplicateurs, jamais sur les tirages. Le multiplicateur affiché est toujours celui qui sera payé.',
                'Return to player (RTP): ${_rtpText(rtp)}. It shapes the multipliers, never the draws. The shown multiplier is always the one paid.')),
            _rule(tr('Cote = RTP ÷ probabilité de gagner (calculée sur les cartes restantes). Un choix trop probable (cote sous ${_dbl(_cfg['minOdds'], 1.05).toStringAsFixed(2)}x) ou certain n\'est pas proposé. Plus tu enchaînes de gains avant d\'encaisser, plus le retour moyen baisse.',
                'Odds = RTP ÷ win probability (from the remaining cards). A choice that is too likely (odds below ${_dbl(_cfg['minOdds'], 1.05).toStringAsFixed(2)}x) or certain is not offered. The more wins you chain before cashing out, the lower the average return.')),
            _rule(tr('Gain maximal par partie : ${Wallet.format(_int(_cfg['maxWin']))}. Mises : ${Wallet.format(_min)} à ${Wallet.format(_max)}.',
                'Maximum win per game: ${Wallet.format(_int(_cfg['maxWin']))}. Stakes: ${Wallet.format(_min)} to ${Wallet.format(_max)}.')),
            const Divider(color: Colors.white12, height: 28),
            Text(tr('Équité vérifiable', 'Provably fair'), style: const TextStyle(color: _kGold, fontSize: 16, fontWeight: FontWeight.w900)),
            const SizedBox(height: 6),
            _rule(tr('Avant ta première carte, le serveur s\'engage sur le paquet mélangé en publiant l\'empreinte SHA-256 de sa graine secrète. À la fin de la partie, la graine est révélée : tu peux recalculer le mélange (HMAC-SHA256 de graine serveur, graine client et identifiant de partie, mélange de Fisher-Yates).',
                'Before your first card, the server commits to the shuffled deck by publishing the SHA-256 hash of its secret seed. When the game ends the seed is revealed so you can recompute the shuffle.')),
            if (g != null) ...[
              const SizedBox(height: 6),
              _copyLine(tr('Empreinte (engagement)', 'Commitment hash'), '${g['commit']}'),
              _copyLine(tr('Graine client', 'Client seed'), '${g['clientSeed']}'),
              _copyLine(tr('Identifiant de partie', 'Game id'), '${g['id']}'),
              if (g['forced'] != null)
                _copyLine(tr('Carte de départ conservée (0–51)', 'Carried-over start card (0–51)'), '${g['forced']}'),
              if (g['reveal'] is Map) ...[
                _copyLine(tr('Graine serveur (révélée)', 'Server seed (revealed)'), '${(g['reveal'] as Map)['serverSeed']}'),
                _copyLine(tr('Sabot (ordre de tirage, 0–103)', 'Shoe (draw order, 0–103)'), ((g['reveal'] as Map)['deck'] as List).join(',')),
              ],
            ],
            const SizedBox(height: 14),
            Text(
              tr('Jouer comporte des risques : ne mise que ce que tu peux te permettre de perdre.',
                  'Playing involves risk: only stake what you can afford to lose.'),
              style: const TextStyle(color: Colors.white38, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }

  /// « de 69 % à 92 % » (selon la prudence du joueur) ; cible du paramétrage entre parenthèses.
  String _rtpText(double rtp) {
    String f(double v) => v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1);
    final r = _cfg['rtpRange'];
    if (r is Map && (_dbl(r['high']) - _dbl(r['low'])).abs() < 1.5) {
      return tr('${f(rtp)} % sur une prédiction (il baisse si tu enchaînes les gains avant d\'encaisser)',
          '${f(rtp)}% on a single prediction (it drops as you chain wins before cashing out)');
    }
    if (r is Map) {
      return tr('de ${f(_dbl(r['low']))} % à ${f(_dbl(r['high']))} % sur une prédiction, selon que tu choisis l\'option risquée ou la plus probable (cible ${f(rtp)} %)',
          'from ${f(_dbl(r['low']))}% to ${f(_dbl(r['high']))}% on a single prediction, depending on whether you pick the risky or the likeliest option (target ${f(rtp)}%)');
    }
    return '${f(rtp)} %';
  }

  Widget _rule(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Padding(padding: EdgeInsets.only(top: 2, right: 8), child: Icon(Icons.diamond, color: _kGold, size: 12)),
          Expanded(child: Text(t, style: const TextStyle(color: Colors.white, fontSize: 13.5, height: 1.35))),
        ]),
      );

  Widget _copyLine(String label, String value) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: InkWell(
          onTap: () {
            Clipboard.setData(ClipboardData(text: value));
            _toast(tr('Copié', 'Copied'));
          },
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: Colors.black38, borderRadius: BorderRadius.circular(8)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: const TextStyle(color: Colors.white54, fontSize: 11)),
              Text(value, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 11.5)),
            ]),
          ),
        ),
      );

  Future<void> _showHistory() async {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _kPanel,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (c) => FutureBuilder<Map<String, dynamic>>(
        future: Wallet.hiloHistory(),
        builder: (c, s) {
          final items = [for (final i in (s.data?['items'] as List? ?? const [])) Map<String, dynamic>.from(i as Map)];
          return SizedBox(
            height: MediaQuery.of(c).size.height * 0.7,
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(tr('Mes dernières parties', 'My recent games'),
                    style: const TextStyle(color: _kGold, fontSize: 18, fontWeight: FontWeight.w900)),
              ),
              Expanded(
                child: s.connectionState != ConnectionState.done
                    ? const Center(child: CircularProgressIndicator(color: _kGold))
                    : items.isEmpty
                        ? Center(child: Text(tr('Aucune partie terminée.', 'No finished game.'), style: const TextStyle(color: Colors.white54)))
                        : ListView(children: [
                            for (final i in items)
                              ListTile(
                                dense: true,
                                leading: Icon(i['status'] == 'won' ? Icons.check_circle : Icons.cancel,
                                    color: i['status'] == 'won' ? const Color(0xFF35C759) : const Color(0xFFE5484D)),
                                title: Text(
                                    '${Wallet.format(_int(i['stake']))}  →  ${i['status'] == 'won' ? '+${Wallet.format(_int(i['payout']))}' : '0'}',
                                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                                subtitle: Text(
                                    '${i['mode'] == 'real' ? tr('Réel', 'Real') : tr('Démo', 'Demo')} · ${_x(_dbl(i['mult'], 1))} · ${_int(i['steps'])} ${tr('gain(s)', 'win(s)')}',
                                    style: const TextStyle(color: Colors.white54)),
                              ),
                          ]),
              ),
            ]),
          );
        },
      ),
    );
  }
}
