import 'dart:math';

import 'package:flutter/material.dart' hide Text;

import 'accounts.dart';
import 'lang.dart';
import 'main.dart' show Sfx;

/// VIDEO POKER PRESTIGE — « Valet ou mieux » (Jacks or Better), seul contre la maison.
/// On reçoit 5 cartes, on garde celles que l'on veut, les autres sont remplacées une seule fois.
/// Équité vérifiable : empreinte SHA-256 de la graine publiée avant la donne, paquet entier mélangé à la donne
/// (les cartes de remplacement sont déjà fixées), graine révélée ensuite.
const String kVideoPokerName = 'Video Poker Prestige';
const Color _gold = Color(0xFFFFC21A);
const Color _gold2 = Color(0xFFB8860B);
const Color _bg = Color(0xFF0A1A4D);
const Color _panel = Color(0xFF101F66);

const List<String> _rankTxt = ['2', '3', '4', '5', '6', '7', '8', '9', '10', 'J', 'Q', 'K', 'A'];
const List<String> _suitTxt = ['♣', '♦', '♥', '♠'];

const List<List<String>> _hands = [
  ['royal', 'QUINTE FLUSH ROYALE', 'ROYAL FLUSH'],
  ['sf', 'QUINTE FLUSH', 'STRAIGHT FLUSH'],
  ['4k', 'CARRÉ', 'FOUR OF A KIND'],
  ['fh', 'FULL', 'FULL HOUSE'],
  ['flush', 'COULEUR', 'FLUSH'],
  ['straight', 'SUITE', 'STRAIGHT'],
  ['3k', 'BRELAN', 'THREE OF A KIND'],
  ['2p', 'DOUBLE PAIRE', 'TWO PAIR'],
  ['jb', 'VALETS OU MIEUX', 'JACKS OR BETTER'],
];

int _i(dynamic v, [int def = 0]) => v is num ? v.toInt() : def;
double _d(dynamic v) => v is num ? v.toDouble() : 0;

String _f(int n) {
  final s = n.abs().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(' ');
    b.write(s[i]);
  }
  return '${n < 0 ? '-' : ''}$b FCFA';
}

String _mult(double v) => v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(2);

class VideoPokerPage extends StatefulWidget {
  const VideoPokerPage({super.key});
  @override
  State<VideoPokerPage> createState() => _VideoPokerPageState();
}

class _VideoPokerPageState extends State<VideoPokerPage> {
  final Sfx _sfx = Sfx();
  Map<String, dynamic>? _s;
  String? _err;
  String? _msg;
  Color _msgColor = _gold;
  bool _busy = false;
  int _stake = 0;

  // donne en cours
  String? _handId;
  List<int> _cards = const [];
  List<bool> _holds = List<bool>.filled(5, false);
  String _phase = 'bet'; // bet | hold | result
  String? _rank;
  int _payout = 0;
  Map<String, dynamic>? _last; // dernière donne terminée (pour vérifier)
  final Set<int> _fresh = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Wallet.vpState();
      if (!mounted) return;
      setState(() {
        _s = r;
        _err = null;
        final chips = _chips;
        if (_stake == 0 && chips.isNotEmpty) _stake = chips.first;
        final h = r['hand'];
        if (h is Map) {
          _handId = '${h['id']}';
          _cards = [for (final c in (h['cards'] as List)) _i(c)];
          _holds = List<bool>.filled(5, false);
          _stake = _i(h['stake']);
          _phase = 'hold';
          _msg = tr('Donne reprise : choisis les cartes à garder.', 'Hand resumed: choose the cards to hold.');
        }
      });
    } catch (e) {
      if (mounted) setState(() => _err = Wallet.errorText(e));
    }
  }

  List<int> get _chips {
    final c = ((_s?['cfg'] as Map?)?['chips'] as List?) ?? const [25, 100, 500, 1000, 5000];
    return [for (final x in c) _i(x)];
  }

  int get _min => _i((_s?['cfg'] as Map?)?['minBet'], 25);
  int get _max => _i((_s?['cfg'] as Map?)?['maxBet'], 5000);
  double _pay(String k) => _d((_s?['pay'] as Map?)?[k]);

  void _say(String m, Color c) => setState(() {
        _msg = m;
        _msgColor = c;
      });

  String _seed() {
    final r = Random.secure();
    return List<String>.generate(16, (_) => r.nextInt(16).toRadixString(16)).join();
  }

  Future<void> _deal() async {
    if (_busy) return;
    if (_s?['suspended'] == true) {
      _say(tr('$kVideoPokerName est temporairement suspendu.', '$kVideoPokerName is temporarily suspended.'), const Color(0xFFFF8A80));
      return;
    }
    if (_stake < _min || _stake > _max) {
      _say(tr('Mise entre $_min et $_max FCFA.', 'Bet between $_min and $_max FCFA.'), const Color(0xFFFF8A80));
      return;
    }
    setState(() => _busy = true);
    try {
      final r = await Wallet.vpDeal(_stake, _seed());
      if (!mounted) return;
      final h = Map<String, dynamic>.from(r['hand'] as Map);
      _sfx.cardDraw();
      setState(() {
        _handId = '${h['id']}';
        _cards = [for (final c in (h['cards'] as List)) _i(c)];
        _holds = List<bool>.filled(5, false);
        _fresh
          ..clear()
          ..addAll([0, 1, 2, 3, 4]);
        _phase = 'hold';
        _rank = null;
        _payout = 0;
        _stake = _i(h['stake']);
        if (r['balance'] != null) _s!['balance'] = r['balance'];
        _msg = tr('Touche les cartes à GARDER, puis CHANGER.', 'Tap the cards to HOLD, then DRAW.');
        _msgColor = _gold;
      });
    } catch (e) {
      if (mounted) _say(Wallet.errorText(e), const Color(0xFFFF8A80));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _draw() async {
    if (_busy || _handId == null) return;
    setState(() => _busy = true);
    try {
      final r = await Wallet.vpDraw(_handId!, _holds);
      if (!mounted) return;
      final fin = [for (final c in (r['final'] as List)) _i(c)];
      final rank = '${r['rank']}';
      final pay = _i(r['payout']);
      setState(() {
        _fresh
          ..clear()
          ..addAll([for (var i = 0; i < 5; i++) if (!_holds[i]) i]);
        _cards = fin;
        _rank = rank;
        _payout = pay;
        _phase = 'result';
        _s!['balance'] = r['balance'];
        _s!['commit'] = r['nextCommit'];
        _last = {'handId': _handId, ...r};
      });
      _handId = null;
      if (pay > 0) {
        _sfx.win();
        final name = _hands.firstWhere((x) => x[0] == rank, orElse: () => ['', '', ''])[1];
        _say('$name · +${_f(pay)}', const Color(0xFF69F0AE));
      } else {
        _sfx.lose();
        _say(tr('Pas de gain. Nouvelle donne ?', 'No win. New hand?'), Colors.white70);
      }
    } catch (e) {
      if (mounted) _say(Wallet.errorText(e), const Color(0xFFFF8A80));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: s == null
            ? Center(
                child: _err != null
                    ? Column(mainAxisSize: MainAxisSize.min, children: [
                        Padding(padding: const EdgeInsets.all(24), child: Text(_err!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white))),
                        TextButton(onPressed: _load, child: Text(tr('Réessayer', 'Retry'))),
                      ])
                    : const CircularProgressIndicator(color: _gold),
              )
            : Column(children: [
                _top(s),
                Expanded(
                  child: ListView(padding: const EdgeInsets.fromLTRB(12, 4, 12, 20), children: [
                    if (s['suspended'] == true)
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(color: const Color(0xFF5A1E1E), borderRadius: BorderRadius.circular(10)),
                        child: Text(tr('$kVideoPokerName est temporairement suspendu.', '$kVideoPokerName is temporarily suspended.'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                      ),
                    _payTable(),
                    const SizedBox(height: 10),
                    _cardRow(),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 30,
                      child: Center(child: Text(_msg ?? tr('Choisis ta mise puis DISTRIBUER.', 'Pick your bet then DEAL.'), textAlign: TextAlign.center, style: TextStyle(color: _msgColor, fontWeight: FontWeight.w900, fontSize: 15))),
                    ),
                    const SizedBox(height: 8),
                    _controls(),
                  ]),
                ),
              ]),
      ),
    );
  }

  Widget _top(Map<String, dynamic> s) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 8, 0),
      child: Row(children: [
        IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: const Icon(Icons.arrow_back, color: Colors.white)),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text(kVideoPokerName, maxLines: 1, style: TextStyle(color: _gold, fontSize: 17, fontWeight: FontWeight.w900, letterSpacing: 1)),
            Text('Jacks or Better · Provably Fair', style: const TextStyle(color: Colors.white54, fontSize: 10)),
          ]),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(20), border: Border.all(color: _gold2)),
          child: Text(_f(_i(s['balance'])), style: const TextStyle(color: _gold, fontWeight: FontWeight.w900, fontSize: 13)),
        ),
        IconButton(onPressed: _historySheet, icon: const Icon(Icons.history_rounded, color: Colors.white70)),
        IconButton(onPressed: _rulesSheet, icon: const Icon(Icons.menu_book_rounded, color: Colors.white70)),
      ]),
    );
  }

  Widget _payTable() {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: BoxDecoration(color: const Color(0xFF0C1470), borderRadius: BorderRadius.circular(12), border: Border.all(color: _gold2, width: 2)),
      child: Column(children: [
        for (final h in _hands)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 2.5, horizontal: 6),
            decoration: BoxDecoration(color: _rank == h[0] && _phase == 'result' ? _gold.withOpacity(0.28) : null, borderRadius: BorderRadius.circular(6)),
            child: Row(children: [
              Expanded(child: Text(tr(h[1], h[2]), style: TextStyle(color: _rank == h[0] && _phase == 'result' ? Colors.white : const Color(0xFFFFE08A), fontWeight: FontWeight.w800, fontSize: 12.5))),
              Text('×${_mult(_pay(h[0]))}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13)),
              SizedBox(
                width: 92,
                child: Text(_stake > 0 ? _f((_stake * _pay(h[0])).floor()).replaceAll(' FCFA', '') : '', textAlign: TextAlign.right, style: const TextStyle(color: _gold, fontWeight: FontWeight.w800, fontSize: 12)),
              ),
            ]),
          ),
      ]),
    );
  }

  Widget _cardRow() {
    return Row(children: [
      for (var i = 0; i < 5; i++)
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: _cardWidget(i),
          ),
        ),
    ]);
  }

  Widget _cardWidget(int i) {
    final has = _cards.length == 5;
    final held = _phase == 'hold' && _holds[i];
    final canTap = _phase == 'hold' && !_busy;
    return GestureDetector(
      onTap: canTap
          ? () {
              _sfx.ui();
              setState(() => _holds[i] = !_holds[i]);
            }
          : null,
      child: Column(children: [
        SizedBox(
          height: 18,
          child: held ? const Text('GARDÉE', style: TextStyle(color: _gold, fontWeight: FontWeight.w900, fontSize: 11)) : const SizedBox(),
        ),
        AspectRatio(
          aspectRatio: 0.7,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 380),
            transitionBuilder: (child, anim) => ScaleTransition(scale: Tween<double>(begin: 0.85, end: 1).animate(anim), child: FadeTransition(opacity: anim, child: child)),
            child: Container(
              key: ValueKey<String>('${has ? _cards[i] : -1}_${_fresh.contains(i)}_$_phase'),
              decoration: BoxDecoration(
                color: has ? Colors.white : const Color(0xFF1B2A8C),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: held ? _gold : Colors.black26, width: held ? 4 : 1.5),
                boxShadow: held ? [BoxShadow(color: _gold.withOpacity(0.6), blurRadius: 10)] : null,
              ),
              child: has ? _face(_cards[i]) : const Center(child: Icon(Icons.style, color: Colors.white24, size: 34)),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _face(int c) {
    final r = c % 13, su = c ~/ 13;
    final red = su == 1 || su == 2;
    final col = red ? const Color(0xFFD32F2F) : const Color(0xFF111111);
    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth;
      return Stack(children: [
        Positioned(
          left: 4,
          top: 3,
          child: Column(children: [
            Text(_rankTxt[r], style: TextStyle(color: col, fontWeight: FontWeight.w900, fontSize: w * 0.30, height: 1)),
            Text(_suitTxt[su], style: TextStyle(color: col, fontSize: w * 0.26, height: 1)),
          ]),
        ),
        Center(child: Padding(padding: EdgeInsets.only(top: w * 0.2), child: Text(_suitTxt[su], style: TextStyle(color: col, fontSize: w * 0.62)))),
      ]);
    });
  }

  Widget _controls() {
    final chips = _chips;
    final betting = _phase != 'hold';
    String label;
    VoidCallback? onTap;
    if (_phase == 'hold') {
      label = tr('CHANGER', 'DRAW');
      onTap = _busy ? null : _draw;
    } else {
      label = _phase == 'result' ? tr('NOUVELLE DONNE', 'NEW HAND') : tr('DISTRIBUER', 'DEAL');
      onTap = _busy ? null : _deal;
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        Text('${tr('MISE', 'BET')} : ', style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w800)),
        Text(_f(_stake), style: const TextStyle(color: _gold, fontWeight: FontWeight.w900, fontSize: 18)),
      ]),
      const SizedBox(height: 8),
      SizedBox(
        height: 46,
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (final c in chips)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: GestureDetector(
                onTap: betting && !_busy
                    ? () {
                        _sfx.ui();
                        setState(() => _stake = c);
                      }
                    : null,
                child: Container(
                  width: 52,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _stake == c ? _gold : _panel,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: _stake == c ? Colors.white : _gold2, width: _stake == c ? 2.5 : 1),
                  ),
                  child: Text('$c', style: TextStyle(color: _stake == c ? Colors.black : (betting ? Colors.white : Colors.white38), fontWeight: FontWeight.w900, fontSize: 12)),
                ),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 12),
      SizedBox(
        height: 56,
        child: ElevatedButton(
          onPressed: onTap,
          style: ElevatedButton.styleFrom(
            backgroundColor: _phase == 'hold' ? const Color(0xFFE53935) : _gold,
            foregroundColor: _phase == 'hold' ? Colors.white : Colors.black,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          child: Text(label, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
        ),
      ),
      if (_phase == 'result' && _last != null)
        Align(
          alignment: Alignment.center,
          child: TextButton(onPressed: _verify, child: Text(tr('Vérifier cette donne', 'Verify this hand'), style: const TextStyle(color: Colors.white60, fontSize: 12))),
        ),
    ]);
  }

  void _rulesSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: _panel,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.8,
        builder: (c, sc) => ListView(controller: sc, padding: const EdgeInsets.all(18), children: [
          Text(
            'VIDEO POKER PRESTIGE — RÈGLES\n\n'
            'Jeu : « Valet ou mieux » (Jacks or Better), seul contre la maison, avec un jeu de 52 cartes.\n\n'
            '1. Choisis ta mise et touche DISTRIBUER : tu reçois 5 cartes.\n'
            '2. Touche les cartes que tu veux GARDER.\n'
            '3. Touche CHANGER : les autres sont remplacées, une seule fois.\n'
            '4. Ta main finale est payée selon le tableau (gain = mise × multiple). Il faut au minimum une paire de valets (J) pour gagner.\n\n'
            'Mains payées, de la plus forte à la plus faible : quinte flush royale, quinte flush, carré, full, couleur, suite, brelan, double paire, valets ou mieux. Les multiples affichés sont ceux en vigueur : ils peuvent être modifiés par la maison pour les prochaines donnes.\n\n'
            'ÉQUITÉ : l\'empreinte (SHA-256) de la graine du serveur est publiée avant chaque donne. Le paquet entier est mélangé à la donne avec ta graine : les cartes de remplacement sont donc déjà fixées et ton choix de cartes gardées ne les change pas. À la fin de la donne la graine est révélée : touche « Vérifier cette donne ».\n\n'
            'Jeu d\'argent réservé aux personnes majeures (18 ans et plus). Joue avec modération et ne mise que ce que tu peux perdre.',
            style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.45),
          ),
        ]),
      ),
    );
  }

  void _historySheet() {
    final f = Wallet.vpMyHistory();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: _panel,
      isScrollControlled: true,
      builder: (ctx) => SizedBox(
        height: MediaQuery.of(ctx).size.height * 0.7,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FutureBuilder<Map<String, dynamic>>(
            future: f,
            builder: (c, snap) {
              if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator(color: _gold));
              if (snap.hasError) return Text(Wallet.errorText(snap.error!), style: const TextStyle(color: Colors.white70));
              final items = (snap.data!['items'] as List?) ?? const [];
              if (items.isEmpty) return Text(tr('Aucune donne jouée.', 'No hands played.'), style: const TextStyle(color: Colors.white54));
              return ListView(children: [
                for (final it in items)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    onTap: () => _verifyId('${(it as Map)['id']}'),
                    title: Text(
                      _hands.firstWhere((x) => x[0] == '${(it)['rank']}', orElse: () => ['', tr('RIEN', 'NOTHING'), ''])[1],
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13),
                    ),
                    subtitle: Text(_f(_i(it['stake'])), style: const TextStyle(color: Colors.white54, fontSize: 11)),
                    trailing: Text(
                      _i(it['payout']) > 0 ? '+${_f(_i(it['payout']) - _i(it['stake']))}' : '-${_f(_i(it['stake']))}',
                      style: TextStyle(color: _i(it['payout']) > _i(it['stake']) ? const Color(0xFF69F0AE) : (_i(it['payout']) == _i(it['stake']) ? Colors.white70 : const Color(0xFFFF8A80)), fontWeight: FontWeight.w800, fontSize: 12),
                    ),
                  ),
              ]);
            },
          ),
        ),
      ),
    );
  }

  void _verify() {
    final id = _last?['handId'];
    if (id != null) _verifyId('$id');
  }

  void _verifyId(String id) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _panel,
        title: Text(tr('Vérification de la donne', 'Hand verification'), style: const TextStyle(color: _gold, fontWeight: FontWeight.w900)),
        content: FutureBuilder<Map<String, dynamic>>(
          future: Wallet.vpVerify(id),
          builder: (c, snap) {
            if (snap.connectionState != ConnectionState.done) return const SizedBox(height: 60, child: Center(child: CircularProgressIndicator(color: _gold)));
            if (snap.hasError) return Text(Wallet.errorText(snap.error!), style: const TextStyle(color: Colors.white70));
            final v = snap.data!;
            Widget row(String a, String b) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(a, style: const TextStyle(color: Colors.white54, fontSize: 11)),
                    SelectableText(b, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                  ]),
                );
            return SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                row(tr('Empreinte publiée avant la donne', 'Commitment published before the hand'), '${v['commit']}'),
                row(tr('Graine serveur (révélée)', 'Server seed (revealed)'), '${v['serverSeed']}'),
                row(tr('Ta graine', 'Your seed'), '${v['clientSeed']}'),
                row('Nonce', '${v['nonce']}'),
                row(tr('Formule', 'Formula'), '${v['formula']}'),
              ]),
            );
          },
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Fermer', 'Close')))],
      ),
    );
  }
}
