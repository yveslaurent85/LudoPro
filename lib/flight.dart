import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'accounts.dart';
import 'lang.dart';
import 'main.dart' show Sfx;

/// AVIATOR PRESTIGE — jeu Crash (KATIKAGAMES). Le serveur décide de tout : point de crash fixé avant la manche
/// (Provably Fair), encaissements horodatés côté serveur, gains crédités par le serveur.
/// L'écran ne fait qu'afficher et envoyer les demandes de mise / d'encaissement.
const String kFlightName = 'Aviator Prestige';
const Color _gold = Color(0xFFFFC21A);
const Color _gold2 = Color(0xFFB8860B);
const Color _black = Color(0xFF07070A);
const Color _panel = Color(0xFF15151B);
const Color _green = Color(0xFF2EBD6B);
const Color _red = Color(0xFFE5484D);

String _f(int n) {
  final s = n.abs().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(' ');
    b.write(s[i]);
  }
  return '${n < 0 ? '-' : ''}$b FCFA';
}

int _i(dynamic v, [int def = 0]) => v is num ? v.toInt() : def;
double _d(dynamic v, [double def = 0]) => v is num ? v.toDouble() : def;
String _x(double m) => '${m.toStringAsFixed(2)}x';

Color _chipColor(double c) => c < 2 ? const Color(0xFF8E9AAF) : (c < 10 ? _gold : const Color(0xFFB388FF));

const String kFlightRules = 'AVIATOR PRESTIGE — RÈGLES\n\n'
    '1. Une fusée décolle et le multiplicateur monte. Encaisse avant qu\'elle disparaisse : tu reçois ta mise × le multiplicateur atteint. Si elle disparaît avant, la mise est perdue.\n\n'
    '2. Mises : 8 secondes avant chaque décollage. Tu disposes de deux emplacements, A et B, indépendants (montant, encaissement manuel ou automatique).\n\n'
    '3. Encaissement automatique : choisis un multiplicateur (ex. 2,00x). Le serveur encaisse pour toi dès qu\'il est atteint, même si ton téléphone se déconnecte.\n\n'
    '4. L\'encaissement est traité par le serveur, à l\'heure du serveur. Si ta demande arrive après le crash, la mise est perdue. Un double clic ne paie qu\'une fois.\n\n'
    '5. Équité (Provably Fair) : avant la manche, le serveur publie une empreinte SHA-256 de sa graine secrète. Le point de crash est calculé avec cette graine et ne dépend jamais des mises, du nombre de joueurs, des soldes, des gains passés ni de l\'identité des joueurs. Après le crash, la graine est révélée : touche un résultat de l\'historique pour la vérifier.\n\n'
    '6. Le retour théorique aux joueurs (RTP) est un réglage global de l\'administration. Il ne change jamais pendant une manche, ne dépend d\'aucun joueur ni d\'aucune mise, et chaque modification est enregistrée. Il est publié dans la vérification de chaque manche terminée. Aucune commission supplémentaire n\'est prélevée.\n\n'
    '7. Gain maximal par mise et multiplicateur maximal : voir l\'onglet Équité. L\'historique ne permet pas de prévoir le prochain crash.\n\n'
    '8. Panne : si le jeu est suspendu, la manche en cours se termine et aucune nouvelle manche ne démarre.\n\n'
    'Jeu d\'argent réservé aux personnes majeures (18 ans et plus). Joue avec modération et ne mise que ce que tu peux perdre.';

class FlightPage extends StatefulWidget {
  const FlightPage({super.key, this.board = false});

  /// Écran de la salle (shop) : une seule fusée et 4 places A–D, la caissière joue pour chaque place.
  final bool board;

  @override
  State<FlightPage> createState() => _FlightPageState();
}

class _FlightPageState extends State<FlightPage> with SingleTickerProviderStateMixin {
  final Sfx _sfx = Sfx();
  Map<String, dynamic>? _s;
  int _off = 0; // heure serveur - heure locale (ms)
  int _bestRtt = 100000; // meilleur aller-retour mesuré (ms) : sert à filtrer les mesures d'horloge
  int _lagMs = 120; // retard d'affichage = trajet réseau aller simple + marge (réglé à chaque mesure)
  String _watchRound = ''; // manche suivie par la connexion d'attente du crash
  Map<String, dynamic>? _pushCrash; // crash annoncé par le serveur : {id, crash, crashAt}
  Timer? _pollT;
  int _pollN = 0;
  bool _polling = false;
  late final Ticker _ticker;
  final ValueNotifier<int> _tick = ValueNotifier<int>(0);
  String _roundId = '';
  bool _crashSeen = false;
  bool _launchSnd = false;
  String? _err;
  int _tab = 0;
  String? _banner;
  Color _bannerColor = _gold;
  Timer? _bannerT;
  final Map<String, TextEditingController> _stake = {
    'A': TextEditingController(text: '500'),
    'B': TextEditingController(text: '1000'),
    'C': TextEditingController(text: '500'),
    'D': TextEditingController(text: '500'),
  };
  final Map<String, TextEditingController> _auto = {
    'A': TextEditingController(),
    'B': TextEditingController(),
    'C': TextEditingController(),
    'D': TextEditingController(),
  };
  final Set<String> _busy = {};
  List<dynamic> _hist = const [];
  final List<_Chute> _chutes = []; // parachutistes : un par encaissement
  final Set<String> _seenWon = {};
  String _seenRound = '';
  bool _histLoading = false;
  int _turns = _initTurns();

  static int _initTurns() {
    try {
      return (int.tryParse(Uri.base.queryParameters['rot'] ?? '') ?? _lastTurns) % 4;
    } catch (_) {
      return _lastTurns;
    }
  }

  static int _lastTurns = 0;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((_) {
      if (mounted) _tick.value++;
    })
      ..start();
    _poll();
    _pollT = Timer.periodic(const Duration(milliseconds: 450), (_) {
      _pollN++;
      final ph = _phase();
      final fast = ph == 'betting' || ph == 'flying';
      if (fast || _pollN % 2 == 0) _poll();
    });
  }

  @override
  void dispose() {
    _pollT?.cancel();
    _bannerT?.cancel();
    _ticker.dispose();
    _tick.dispose();
    for (final c in _stake.values) {
      c.dispose();
    }
    for (final c in _auto.values) {
      c.dispose();
    }
    super.dispose();
  }

  // ---------------------------------------------------------------- horloge et phases

  int get _nowS => DateTime.now().millisecondsSinceEpoch + _off - _lagMs;
  Map<String, dynamic> get _round => Map<String, dynamic>.from((_s?['round'] as Map?) ?? const {});
  double get _k => _d((_s?['cfg'] as Map?)?['k'], 0.07);

  String _phase() {
    final s = _s;
    if (s == null || s['round'] == null) return 'idle';
    if (s['phase'] == 'crashed') return 'crashed';
    final r = _round;
    final n = _nowS;
    if (n < _i(r['bettingEnd'])) return 'betting';
    return 'flying';
  }

  /// Multiplicateur affiché (calculé avec l'heure serveur estimée ; le crash réel vient du serveur).
  double _mult() {
    final s = _s;
    if (s == null) return 1;
    final ph = _phase();
    if (ph == 'crashed') return _d(s['crash'], 1);
    if (ph != 'flying') return 1;
    final ms = _nowS - _i(_round['launchAt']);
    return max(1.0, (100 * exp(_k * ms / 1000)).floorToDouble() / 100);
  }

  Future<void> _poll() async {
    if (_polling) return;
    _polling = true;
    try {
      final t0 = DateTime.now().millisecondsSinceEpoch;
      final r = widget.board ? await Wallet.shopBoardState() : await Wallet.flightState();
      final t1 = DateTime.now().millisecondsSinceEpoch;
      final rtt = t1 - t0;
      _bestRtt = min(_bestRtt + 3, rtt);
      if (rtt <= _bestRtt + 40) {
        // Horloge serveur au moment de la réception = heure d'envoi serveur + trajet retour (≈ rtt/2).
        _lagMs = ((_bestRtt ~/ 2) + 45).clamp(60, 350).toInt();
        final sample = _i(r['serverNow']) + (rtt ~/ 2) - t1;
        _off = _off == 0 ? sample : ((_off + sample) / 2).round();
      }
      if (!mounted) return;
      final rid = '${(r['round'] as Map?)?['id'] ?? ''}';
      if (rid != _roundId) {
        _roundId = rid;
        _crashSeen = false;
        _launchSnd = false;
      }
      // Si le serveur a déjà annoncé le crash de cette manche, une lecture plus ancienne ne le défait pas.
      final pc = _pushCrash;
      if (pc != null && pc['id'] == rid && r['phase'] != 'crashed') {
        r['phase'] = 'crashed';
        r['crash'] = pc['crash'];
        r['crashAt'] = pc['crashAt'];
      }
      final wasCrashSeen = _crashSeen;
      setState(() {
        _s = r;
        _err = null;
      });
      _spawnChutes(r);
      if (r['phase'] == 'betting' || r['phase'] == 'flying') _startWatch(rid);
      if (r['phase'] == 'crashed' && !wasCrashSeen) {
        _crashSeen = true;
        _afterCrash(r);
      }
      if (r['phase'] == 'flying' && !_launchSnd) {
        _launchSnd = true;
        _sfx.warn();
      }
    } catch (e) {
      if (mounted && _s == null) setState(() => _err = Wallet.errorText(e));
    } finally {
      _polling = false;
    }
  }

  /// Chaque encaissement (le tien, celui des autres, les automatiques) devient un parachutiste
  /// qui quitte la fusée au point de la courbe où le joueur a encaissé, avec sa cote sur lui.
  void _spawnChutes(Map<String, dynamic> r) {
    final rid = '${(r['round'] as Map?)?['id'] ?? ''}';
    final silent = _seenRound != rid; // première lecture de la manche : pas de pluie d'anciens encaissements
    _seenRound = rid;
    final ph = _phase();
    final mCur = _mult();
    final tCur = ph == 'crashed' ? 1000 * log(max(1.0, mCur)) / _k : max(0, _nowS - _i(_round['launchAt'])).toDouble();
    final nowL = DateTime.now().millisecondsSinceEpoch;
    var n = 0;
    for (final p in (r['players'] as List? ?? const [])) {
      final mp = p as Map;
      if (mp['st'] != 'won') continue;
      final key = '$rid|${mp['n']}|${mp['s']}';
      if (!_seenWon.add(key) || silent) continue;
      final mp2 = max(1.0, _d(mp['m'], 1));
      final tP = min(tCur, 1000 * log(mp2) / _k);
      _chutes.add(_Chute('${mp['n']}', mp2, tCur, mCur, tP, nowL + n * 140, (key.hashCode % 100) / 10.0));
      n++;
    }
    _chutes.removeWhere((c) => nowL - c.born > 4200);
    if (_chutes.length > 14) _chutes.removeRange(0, _chutes.length - 14);
    if (_seenWon.length > 400) _seenWon.clear();
  }

  /// Connexion d'attente : le serveur répond à l'instant du crash. L'affichage passe alors tout de suite
  /// à la cote exacte de disparition (au lieu d'attendre la prochaine lecture).
  void _startWatch(String rid) {
    if (rid.isEmpty || _watchRound == rid) return;
    _watchRound = rid;
    _watchLoop(rid);
  }

  Future<void> _watchLoop(String rid) async {
    while (mounted && _watchRound == rid) {
      try {
        final r = await Wallet.flightWatch(rid);
        if (!mounted || _watchRound != rid) return;
        if (r['ended'] == true) return;
        if (r['crashed'] == true) {
          _pushCrash = <String, dynamic>{'id': rid, 'crash': _d(r['crash'], 1), 'crashAt': _i(r['crashAt'])};
          final s = Map<String, dynamic>.from(_s ?? const {});
          s['phase'] = 'crashed';
          s['crash'] = _d(r['crash'], 1);
          s['crashAt'] = _i(r['crashAt']);
          setState(() => _s = s);
          _poll(); // récupère les résultats réglés (mes mises, joueurs, historique)
          return;
        }
      } catch (_) {
        await Future<void>.delayed(const Duration(seconds: 2));
      }
    }
  }

  void _afterCrash(Map<String, dynamic> r) {
    if (widget.board) {
      _sfx.lose();
      return;
    }
    final m = Map<String, dynamic>.from((r['mine'] as Map?) ?? const {});
    var lost = false;
    var won = 0;
    for (final k in ['A', 'B']) {
      final b = m[k];
      if (b is Map) {
        if (b['status'] == 'lost' || b['status'] == 'open') lost = true;
        if (b['status'] == 'won') won += _i(b['payout']);
      }
    }
    if (lost) {
      _sfx.lose();
    } else {
      _sfx.penalty();
    }
    if (won > 0 && !lost) _say('+${_f(won)}', _green);
  }

  void _say(String msg, Color c) {
    _bannerT?.cancel();
    setState(() {
      _banner = msg;
      _bannerColor = c;
    });
    _bannerT = Timer(const Duration(milliseconds: 2800), () {
      if (mounted) setState(() => _banner = null);
    });
  }

  // ---------------------------------------------------------------- actions

  Map<String, dynamic>? _mine(String slot) {
    if (widget.board) {
      final seats = _s?['seats'];
      final one = seats is Map ? seats[slot] : null;
      final bm = one is Map ? one['mine'] : null;
      if (bm is Map && bm['A'] is Map) return Map<String, dynamic>.from(bm['A'] as Map);
      return null;
    }
    final m = _s?['mine'];
    if (m is Map && m[slot] is Map) return Map<String, dynamic>.from(m[slot] as Map);
    return null;
  }

  void _setBal(String slot, dynamic bal) {
    if (widget.board) {
      final seats = Map<String, dynamic>.from((_s!['seats'] as Map?) ?? const {});
      final one = Map<String, dynamic>.from((seats[slot] as Map?) ?? const {});
      one['balance'] = bal;
      seats[slot] = one;
      _s!['seats'] = seats;
    } else {
      _s!['balance'] = bal;
    }
  }

  void _setMine(String slot, Map<String, dynamic>? bet) {
    if (widget.board) {
      final seats = Map<String, dynamic>.from((_s?['seats'] as Map?) ?? const {});
      final one = Map<String, dynamic>.from((seats[slot] as Map?) ?? const {});
      one['mine'] = <String, dynamic>{'A': bet};
      seats[slot] = one;
      _s = <String, dynamic>{...?_s, 'seats': seats};
      return;
    }
    final s = Map<String, dynamic>.from(_s ?? const {});
    final m = Map<String, dynamic>.from((s['mine'] as Map?) ?? const {});
    m[slot] = bet;
    s['mine'] = m;
    _s = s;
  }

  Future<void> _bet(String slot) async {
    if (_busy.contains(slot)) return;
    final stake = int.tryParse(_stake[slot]!.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
    final autoTxt = _auto[slot]!.text.trim().replaceAll(',', '.');
    final auto = autoTxt.isEmpty ? 0.0 : (double.tryParse(autoTxt) ?? 0);
    if (stake <= 0) {
      _say(tr('Entre une mise.', 'Enter a stake.'), _red);
      return;
    }
    setState(() => _busy.add(slot));
    try {
      final r = widget.board ? await Wallet.shopBoardAct(slot, 'bet', stake: stake, auto: auto) : await Wallet.flightBet(slot, stake, auto);
      _sfx.ui();
      if (!mounted) return;
      setState(() {
        _setMine(slot, Map<String, dynamic>.from(r['bet'] as Map));
        _setBal(slot, r['balance']);
      });
    } catch (e) {
      if (mounted) _say(Wallet.errorText(e), _red);
    }
    if (mounted) setState(() => _busy.remove(slot));
  }

  Future<void> _cancel(String slot) async {
    if (_busy.contains(slot)) return;
    setState(() => _busy.add(slot));
    try {
      final r = widget.board ? await Wallet.shopBoardAct(slot, 'cancel', roundId: _roundId) : await Wallet.flightCancel(_roundId, slot);
      if (!mounted) return;
      setState(() {
        _setMine(slot, null);
        _setBal(slot, r['balance']);
      });
    } catch (e) {
      if (mounted) _say(Wallet.errorText(e), _red);
    }
    if (mounted) setState(() => _busy.remove(slot));
  }

  Future<void> _cash(String slot) async {
    if (_busy.contains(slot)) return;
    HapticFeedback.mediumImpact();
    setState(() => _busy.add(slot));
    try {
      final r = widget.board ? await Wallet.shopBoardAct(slot, 'cash', roundId: _roundId) : await Wallet.flightCashout(_roundId, slot);
      if (!mounted) return;
      final b = _mine(slot) ?? <String, dynamic>{};
      if (r['status'] == 'won') {
        b['status'] = 'won';
        b['mult'] = r['mult'];
        b['payout'] = r['payout'];
        _sfx.win();
        _say('+${_f(_i(r['payout']))} · ${_x(_d(r['mult']))}', _green);
      } else {
        b['status'] = 'lost';
        b['payout'] = 0;
        _say(tr('Trop tard : la fusée a disparu à ${_x(_d(r['crash'], 1))}', 'Too late: crashed at ${_x(_d(r['crash'], 1))}'), _red);
      }
      setState(() {
        _setMine(slot, b);
        _setBal(slot, r['balance']);
      });
    } catch (e) {
      if (mounted) _say(Wallet.errorText(e), _red);
    }
    if (mounted) setState(() => _busy.remove(slot));
  }

  Future<void> _loadHist() async {
    if (_histLoading) return;
    setState(() => _histLoading = true);
    try {
      final r = await Wallet.flightMyHistory();
      if (mounted) setState(() => _hist = (r['items'] as List?) ?? const []);
    } catch (_) {}
    if (mounted) setState(() => _histLoading = false);
  }

  void _verify(int no) {
    final id = 'fl_${no.toString().padLeft(8, '0')}';
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _panel,
        title: Text('${tr('Manche', 'Round')} #$no', style: const TextStyle(color: _gold, fontWeight: FontWeight.w900)),
        content: FutureBuilder<Map<String, dynamic>>(
          future: Wallet.flightVerify(id),
          builder: (c, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const SizedBox(height: 60, child: Center(child: CircularProgressIndicator(color: _gold)));
            }
            if (snap.hasError) {
              return Text(Wallet.errorText(snap.error!), style: const TextStyle(color: Colors.white70));
            }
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
                row(tr('Résultat', 'Result'), _x(_d(v['crash']))),
                row(tr('Empreinte publiée avant la manche (SHA-256 de la graine)', 'Commitment published before the round'), '${v['commit']}'),
                row(tr('Graine serveur (révélée)', 'Server seed (revealed)'), '${v['serverSeed']}'),
                row(tr('Graine publique', 'Public seed'), '${v['clientSeed']}'),
                row('RTP', '${v['rtp']} %'),
                row(tr('Formule', 'Formula'), '${v['formula']}'),
              ]),
            );
          },
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Fermer', 'Close')))],
      ),
    );
  }

  void _rules() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: _panel,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.85,
        builder: (c, sc) => ListView(
          controller: sc,
          padding: const EdgeInsets.all(18),
          children: [
            Text(kFlightRules, style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.45)),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- interface

  @override
  Widget build(BuildContext context) {
    final page = _page();
    // Écran de salle : l'écran peut être posé à la verticale ou à l'envers, on le fait pivoter.
    return widget.board && _turns % 4 != 0 ? RotatedBox(quarterTurns: _turns % 4, child: page) : page;
  }

  Widget _page() {
    final s = _s;
    return Scaffold(
      backgroundColor: _black,
      body: SafeArea(
        child: s == null
            ? Center(
                child: _err != null
                    ? Column(mainAxisSize: MainAxisSize.min, children: [
                        Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(_err!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
                        ),
                        TextButton(onPressed: _poll, child: Text(tr('Réessayer', 'Retry'))),
                      ])
                    : const CircularProgressIndicator(color: _gold),
              )
            : Stack(children: [
                Column(children: [
                  _top(s),
                  _history(s),
                  if (widget.board) Expanded(flex: 5, child: _sky(fill: true)) else _sky(),
                  _strip(s),
                  if (widget.board)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(6, 6, 6, 8),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        for (final k in const ['A', 'B', 'C', 'D'])
                          Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 2), child: _slotPanel(k, s, compact: true))),
                      ]),
                    )
                  else
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(10, 6, 10, 16),
                      children: [
                        if (s['suspended'] == true)
                          Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(color: const Color(0xFF5A1E1E), borderRadius: BorderRadius.circular(10)),
                            child: Text(tr('$kFlightName est temporairement suspendu.', '$kFlightName is temporarily suspended.'),
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                          ),
                        ...[
                          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Expanded(child: _slotPanel('A', s)),
                            const SizedBox(width: 8),
                            Expanded(child: _slotPanel('B', s)),
                          ]),
                          const SizedBox(height: 10),
                          _tabs(s),
                        ],
                      ],
                    ),
                  ),
                ]),
                if (_banner != null)
                  Positioned(
                    top: 120,
                    left: 24,
                    right: 24,
                    child: IgnorePointer(
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
                        decoration: BoxDecoration(color: _bannerColor, borderRadius: BorderRadius.circular(12)),
                        child: Text(_banner!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w900, fontSize: 16)),
                      ),
                    ),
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
            const Text(kFlightName,
                maxLines: 1,
                style: TextStyle(color: _gold, fontSize: 17, fontWeight: FontWeight.w900, letterSpacing: 1)),
            const Text('Provably Fair', style: TextStyle(color: Colors.white54, fontSize: 10)),
          ]),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(20), border: Border.all(color: _gold2)),
          child: Text(widget.board ? '${s['shopName'] ?? ''}' : _f(_i(s['balance'])), style: const TextStyle(color: _gold, fontWeight: FontWeight.w900, fontSize: 13)),
        ),
        if (widget.board)
          IconButton(
            tooltip: tr('Pivoter l\'écran', 'Rotate screen'),
            onPressed: () => setState(() {
              _turns = (_turns + 1) % 4;
              _lastTurns = _turns;
            }),
            icon: const Icon(Icons.screen_rotation, color: Colors.white70),
          ),
        IconButton(onPressed: _rules, icon: const Icon(Icons.menu_book_rounded, color: Colors.white70)),
      ]),
    );
  }

  Widget _history(Map<String, dynamic> s) {
    final h = (s['history'] as List?) ?? const [];
    return SizedBox(
      height: 34,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        itemCount: h.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (c, i) {
          final m = h[i] as Map;
          final v = _d(m['c'], 1);
          return GestureDetector(
            onTap: () => _verify(_i(m['no'])),
            child: Container(
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: _chipColor(v).withOpacity(0.16),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: _chipColor(v), width: 1),
              ),
              child: Text(_x(v), style: TextStyle(color: _chipColor(v), fontWeight: FontWeight.w800, fontSize: 12)),
            ),
          );
        },
      ),
    );
  }

  Widget _sky({bool fill = false}) {
    Widget box(Widget c) => fill ? SizedBox.expand(child: c) : AspectRatio(aspectRatio: 1.7, child: c);
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
      child: box(
        ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: ValueListenableBuilder<int>(
            valueListenable: _tick,
            builder: (context, _, __) {
              final ph = _phase();
              final r = _round;
              final m = _mult();
              final t = ph == 'crashed'
                  ? 1000 * log(max(1.0, m)) / _k
                  : max(0, _nowS - _i(r['launchAt'])).toDouble();
              final crashElapsed = ph == 'crashed' ? (_nowS - _i(_s?['crashAt'])).toDouble() : 0.0;
              final left = max(0, _i(r['bettingEnd']) - _nowS);
              return Stack(children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: _SkyPainter(
                      phase: ph,
                      tMs: t,
                      k: _k,
                      mult: m,
                      crashMs: crashElapsed,
                      clock: _nowS,
                      chutes: _chutes,
                    ),
                  ),
                ),
                Center(child: _centerText(ph, m, left)),
                if (ph == 'betting')
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: LinearProgressIndicator(
                      minHeight: 4,
                      value: (left / max(1.0, _d((_s?['cfg'] as Map?)?['bettingMs'], 8000))).clamp(0.0, 1.0),
                      backgroundColor: Colors.white10,
                      color: _gold,
                    ),
                  ),
              ]);
            },
          ),
        ),
      ),
    );
  }

  /// Bandeau « qui joue » : tous les joueurs de la manche avec leur mise et leur état en direct.
  Widget _strip(Map<String, dynamic> s) {
    final pl = (s['players'] as List?) ?? const [];
    var total = 0;
    for (final p in pl) {
      total += _i((p as Map)['k']);
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
      child: Row(children: [
        Text('${pl.length} ${tr('joueur(s)', 'player(s)')}${pl.isEmpty ? '' : ' · ${_f(total)}'}',
            style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w800)),
        const SizedBox(width: 8),
        Expanded(
          child: SizedBox(
            height: 26,
            child: pl.isEmpty
                ? Align(
                    alignment: Alignment.centerLeft,
                    child: Text(tr('Personne n\'a encore misé', 'No bets yet'), style: const TextStyle(color: Colors.white38, fontSize: 11)),
                  )
                : ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: pl.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 5),
                    itemBuilder: (c, i) {
                      final p = pl[i] as Map;
                      final st = '${p['st']}';
                      final col = st == 'won' ? _green : (st == 'lost' ? _red : Colors.white70);
                      final extra = st == 'won' ? ' ${_x(_d(p['m']))}' : '';
                      return Container(
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        decoration: BoxDecoration(
                          color: col.withOpacity(0.12),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: col.withOpacity(0.7)),
                        ),
                        child: Text('${p['n']} · ${_f(_i(p['k']))}$extra',
                            style: TextStyle(color: col, fontSize: 10.5, fontWeight: FontWeight.w800)),
                      );
                    },
                  ),
          ),
        ),
      ]),
    );
  }

  Widget _centerText(String ph, double m, int leftMs) {
    if (ph == 'betting') {
      return Column(mainAxisSize: MainAxisSize.min, children: [
        Text(tr('DÉCOLLAGE DANS', 'TAKE-OFF IN'),
            style: const TextStyle(color: Colors.white60, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 2)),
        Text('${(leftMs / 1000).ceil()} s', style: const TextStyle(color: _gold, fontSize: 44, fontWeight: FontWeight.w900)),
        Text(tr('Place tes mises', 'Place your bets'), style: const TextStyle(color: Colors.white70, fontSize: 12)),
      ]);
    }
    if (ph == 'flying') {
      return Text(_x(m),
          style: const TextStyle(
              color: Colors.white, fontSize: 54, fontWeight: FontWeight.w900, shadows: [Shadow(color: _gold, blurRadius: 24)]));
    }
    if (ph == 'crashed') {
      return Column(mainAxisSize: MainAxisSize.min, children: [
        Text(tr('LA FUSÉE A DISPARU', 'THE ROCKET IS GONE'),
            style: const TextStyle(color: _red, fontSize: 13, fontWeight: FontWeight.w900, letterSpacing: 2)),
        Text(_x(m), style: const TextStyle(color: _red, fontSize: 52, fontWeight: FontWeight.w900)),
        Text(tr('Prochaine manche dans un instant…', 'Next round shortly…'), style: const TextStyle(color: Colors.white54, fontSize: 11)),
      ]);
    }
    return Text(tr('En attente…', 'Waiting…'), style: const TextStyle(color: Colors.white54));
  }

  Widget _slotPanel(String slot, Map<String, dynamic> s, {bool compact = false}) {
    final cfg = Map<String, dynamic>.from((s['cfg'] as Map?) ?? const {});
    final quick = [for (final q in (cfg['quick'] as List? ?? const [])) _i(q)].take(compact ? 2 : 4).toList();
    final b = _mine(slot);
    final ph = _phase();
    final busy = _busy.contains(slot);
    final locked = b != null;
    final suspended = s['suspended'] == true;
    Widget action;
    if (b == null) {
      final canBet = ph == 'betting' && !suspended;
      action = _btn(
        canBet ? tr('MISER', 'BET') : tr('Manche suivante…', 'Next round…'),
        canBet && !busy ? () => _bet(slot) : null,
        _gold,
        Colors.black,
      );
    } else if (b['status'] == 'open') {
      if (ph == 'betting') {
        action = _btn(tr('ANNULER', 'CANCEL'), busy ? null : () => _cancel(slot), const Color(0xFF3A3A44), Colors.white);
      } else if (ph == 'flying') {
        action = ValueListenableBuilder<int>(
          valueListenable: _tick,
          builder: (context, _, __) {
            var mm = _mult();
            final a = _d(b['auto']) / 100;
            if (_i(b['auto']) > 0 && a <= mm) mm = a;
            final pay = min((_i(b['stake']) * mm).floor(), _i(cfg['maxWin'], 1 << 40));
            return _btn('${tr('ENCAISSER', 'CASH OUT')}\n${_f(pay)}', busy ? null : () => _cash(slot), _green, Colors.black);
          },
        );
      } else {
        action = _btn('…', null, const Color(0xFF3A3A44), Colors.white);
      }
    } else if (b['status'] == 'won') {
      action = _result(true, '+${_f(_i(b['payout']))}', _x(_d(b['mult'])));
    } else {
      action = _result(false, '-${_f(_i(b['stake']))}', tr('Perdu', 'Lost'));
    }
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (widget.board)
          Row(children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(color: _gold, borderRadius: BorderRadius.circular(8)),
              child: Text(slot, style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w900, fontSize: 14)),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(_f(_i(((s['seats'] as Map?)?[slot] as Map?)?['balance'])),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13)),
            ),
          ])
        else
          Text('${tr('Emplacement', 'Slot')} $slot',
              style: const TextStyle(color: _gold, fontWeight: FontWeight.w900, fontSize: 12, letterSpacing: 1)),
        const SizedBox(height: 4),
        TextField(
          controller: _stake[slot],
          enabled: !locked,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
          decoration: _dec(tr('Mise (FCFA)', 'Stake')),
        ),
        const SizedBox(height: 4),
        Wrap(spacing: 4, runSpacing: 4, children: [
          for (final q in quick)
            GestureDetector(
              onTap: locked ? null : () => setState(() => _stake[slot]!.text = '$q'),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                decoration: BoxDecoration(color: Colors.white10, borderRadius: BorderRadius.circular(8)),
                child: Text('$q', style: TextStyle(color: locked ? Colors.white30 : Colors.white70, fontSize: 11, fontWeight: FontWeight.w700)),
              ),
            ),
        ]),
        const SizedBox(height: 6),
        TextField(
          controller: _auto[slot],
          enabled: !locked,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
          decoration: _dec(tr('Encaisser auto à (x)', 'Auto cash-out at (x)')),
        ),
        const SizedBox(height: 8),
        action,
      ]),
    );
  }

  InputDecoration _dec(String hint) => InputDecoration(
        isDense: true,
        hintText: hint,
        hintStyle: const TextStyle(color: Colors.white38, fontSize: 12),
        filled: true,
        fillColor: Colors.black,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
      );

  Widget _btn(String label, VoidCallback? onTap, Color bg, Color fg) => SizedBox(
        height: 54,
        child: ElevatedButton(
          onPressed: onTap,
          style: ElevatedButton.styleFrom(
            backgroundColor: bg,
            foregroundColor: fg,
            disabledBackgroundColor: const Color(0xFF26262E),
            disabledForegroundColor: Colors.white38,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            padding: const EdgeInsets.symmetric(horizontal: 4),
          ),
          child: Text(label, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
        ),
      );

  Widget _result(bool won, String a, String b) => Container(
        height: 54,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: (won ? _green : _red).withOpacity(0.16),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: won ? _green : _red),
        ),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text(a, style: TextStyle(color: won ? _green : _red, fontWeight: FontWeight.w900, fontSize: 14)),
          Text(b, style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w700)),
        ]),
      );

  Widget _tabs(Map<String, dynamic> s) {
    Widget tab(int i, String t) => Expanded(
          child: GestureDetector(
            onTap: () {
              setState(() => _tab = i);
              if (i == 1) _loadHist();
            },
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 9),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: _tab == i ? _gold : _panel,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(t, style: TextStyle(color: _tab == i ? Colors.black : Colors.white70, fontWeight: FontWeight.w800, fontSize: 12)),
            ),
          ),
        );
    Widget body;
    if (_tab == 0) {
      final pl = (s['players'] as List?) ?? const [];
      body = pl.isEmpty
          ? Padding(padding: const EdgeInsets.all(14), child: Text(tr('Aucune mise pour l\'instant.', 'No bets yet.'), style: const TextStyle(color: Colors.white54)))
          : Column(children: [
              for (final p in pl)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 6),
                  child: Row(children: [
                    Expanded(child: Text('${(p as Map)['n']} · ${p['s']}', style: const TextStyle(color: Colors.white, fontSize: 12))),
                    Text(_f(_i(p['k'])), style: const TextStyle(color: Colors.white70, fontSize: 12)),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 64,
                      child: Text(
                        p['st'] == 'won' ? _x(_d(p['m'])) : (p['st'] == 'lost' ? tr('perdu', 'lost') : '…'),
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          color: p['st'] == 'won' ? _green : (p['st'] == 'lost' ? _red : Colors.white38),
                          fontWeight: FontWeight.w800,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ]),
                ),
            ]);
    } else if (_tab == 1) {
      body = _histLoading
          ? const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator(color: _gold)))
          : _hist.isEmpty
              ? Padding(padding: const EdgeInsets.all(14), child: Text(tr('Aucune mise terminée.', 'No finished bets.'), style: const TextStyle(color: Colors.white54)))
              : Column(children: [
                  for (final h in _hist)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 6),
                      child: Row(children: [
                        Text('#${(h as Map)['no']} ${h['slot']}', style: const TextStyle(color: Colors.white54, fontSize: 12)),
                        const SizedBox(width: 10),
                        Expanded(child: Text(_f(_i(h['stake'])), style: const TextStyle(color: Colors.white70, fontSize: 12))),
                        Text(
                          h['status'] == 'won' ? '+${_f(_i(h['payout']))} · ${_x(_d(h['mult']))}' : tr('perdu', 'lost'),
                          style: TextStyle(color: h['status'] == 'won' ? _green : _red, fontWeight: FontWeight.w800, fontSize: 12),
                        ),
                      ]),
                    ),
                ]);
    } else {
      final cfg = Map<String, dynamic>.from((s['cfg'] as Map?) ?? const {});
      final r = _round;
      Widget line(String a, String b) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 120, child: Text(a, style: const TextStyle(color: Colors.white54, fontSize: 11))),
              Expanded(child: SelectableText(b, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700))),
            ]),
          );
      body = Column(children: [
        line(tr('Mise min / max', 'Min / max stake'), '${_f(_i(cfg['minStake']))} / ${_f(_i(cfg['maxStake']))}'),
        line(tr('Gain max par mise', 'Max win per bet'), _f(_i(cfg['maxWin']))),
        line(tr('Multiplicateur max', 'Max multiplier'), '${cfg['maxMult']}x'),
        line(tr('Manche', 'Round'), '#${r['no'] ?? ''}'),
        line(tr('Empreinte (SHA-256)', 'Commitment (SHA-256)'), '${r['commit'] ?? ''}'),
        line(tr('Graine publique', 'Public seed'), '${r['clientSeed'] ?? ''}'),
        Padding(
          padding: const EdgeInsets.all(8),
          child: Text(
            tr('Touche un résultat de l\'historique pour vérifier une manche terminée. L\'historique ne permet pas de prévoir le prochain crash.',
                'Tap a result in the history to verify a finished round. History cannot predict the next crash.'),
            style: const TextStyle(color: Colors.white54, fontSize: 11),
          ),
        ),
      ]);
    }
    return Column(children: [
      Row(children: [
        tab(0, tr('Joueurs', 'Players')),
        const SizedBox(width: 6),
        tab(1, tr('Mes mises', 'My bets')),
        const SizedBox(width: 6),
        tab(2, tr('Équité', 'Fairness')),
      ]),
      const SizedBox(height: 8),
      Container(
        width: double.infinity,
        decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(12)),
        padding: const EdgeInsets.all(6),
        child: body,
      ),
      const SizedBox(height: 10),
      Text(tr('Jeu d\'argent réservé aux 18 ans et plus. Joue avec modération.', 'Real-money game for adults (18+). Play responsibly.'),
          textAlign: TextAlign.center, style: const TextStyle(color: Colors.white38, fontSize: 10)),
    ]);
  }
}

/// Ciel étoilé, courbe du multiplicateur, fusée et explosion.
class _SkyPainter extends CustomPainter {
  _SkyPainter({required this.phase, required this.tMs, required this.k, required this.mult, required this.crashMs, required this.clock, required this.chutes});

  final List<_Chute> chutes;

  final String phase;
  final double tMs;
  final double k;
  final double mult;
  final double crashMs;
  final int clock;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final bg = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF020208), Color(0xFF14102A)],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, bg);

    // étoiles (positions fixes, léger défilement pendant le vol)
    final rnd = Random(7);
    final drift = phase == 'flying' ? (clock / 60.0) : 0.0;
    final star = Paint()..color = Colors.white;
    for (var i = 0; i < 46; i++) {
      final x = ((rnd.nextDouble() * w) - drift * (0.2 + (i % 3) * 0.15)) % w;
      final y = rnd.nextDouble() * h;
      star.color = Colors.white.withOpacity(0.25 + (i % 4) * 0.15);
      canvas.drawCircle(Offset(x < 0 ? x + w : x, y), 0.6 + (i % 3) * 0.4, star);
    }

    const pad = 22.0;
    final horizon = max(8000.0, tMs * 1.1);
    final ymax = max(2.0, mult * 1.25);
    Offset at(double t) {
      final m = exp(k * t / 1000);
      final x = pad + (w - 2 * pad) * (t / horizon);
      final y = h - pad - (h - 2 * pad) * (log(max(1.0, m)) / log(ymax));
      return Offset(x, y);
    }

    // quadrillage
    final grid = Paint()
      ..color = Colors.white10
      ..strokeWidth = 1;
    for (var i = 1; i < 4; i++) {
      canvas.drawLine(Offset(pad, h - pad - (h - 2 * pad) * i / 4), Offset(w - pad, h - pad - (h - 2 * pad) * i / 4), grid);
    }

    final path = Path()..moveTo(at(0).dx, at(0).dy);
    const n = 48;
    for (var i = 1; i <= n; i++) {
      final p = at(tMs * i / n);
      path.lineTo(p.dx, p.dy);
    }
    final tip = at(tMs);
    if (phase == 'flying' || phase == 'crashed') {
      final fill = Path.from(path)
        ..lineTo(tip.dx, h - pad)
        ..lineTo(at(0).dx, h - pad)
        ..close();
      canvas.drawPath(
        fill,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [(phase == 'crashed' ? const Color(0xFFE5484D) : const Color(0xFFFFC21A)).withOpacity(0.28), Colors.transparent],
          ).createShader(Offset.zero & size),
      );
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.2
          ..strokeCap = StrokeCap.round
          ..color = phase == 'crashed' ? const Color(0xFFE5484D) : const Color(0xFFFFC21A),
      );
    }

    if (phase == 'crashed') {
      _explosion(canvas, tip, crashMs.clamp(0, 1400).toDouble());
    } else {
      final before = at(max(0, tMs - 120));
      var ang = atan2(tip.dy - before.dy, tip.dx - before.dx);
      if (phase != 'flying') ang = -pi / 5;
      _rocket(canvas, phase == 'flying' ? tip : at(0), ang, (clock % 200) / 200.0, phase == 'flying' ? 1.0 : 0.45);
    }
    _drawChutes(canvas, size);
  }

  /// Point de la courbe (échelle de l'écran au moment du saut) où le joueur a encaissé.
  static Offset _pointOn(Size size, double scaleT, double scaleM, double k, double pointT) {
    const pad = 22.0;
    final horizon = max(8000.0, scaleT * 1.1);
    final ymax = max(2.0, scaleM * 1.25);
    final m = exp(k * pointT / 1000);
    return Offset(
      pad + (size.width - 2 * pad) * (pointT / horizon),
      size.height - pad - (size.height - 2 * pad) * (log(max(1.0, m)) / log(ymax)),
    );
  }

  void _drawChutes(Canvas c, Size size) {
    final nowL = DateTime.now().millisecondsSinceEpoch;
    for (final ch in chutes) {
      final age = nowL - ch.born;
      if (age < 0 || age > 4000) continue;
      if (ch.fx == null) {
        final p = _pointOn(size, ch.scaleT, ch.scaleM, k, ch.pointT);
        ch.fx = p.dx / size.width;
        ch.fy = p.dy / size.height;
      }
      final dir = ch.seed > 5 ? 1.0 : -1.0;
      final x = ch.fx! * size.width + sin(age / 430 + ch.seed) * 8 + age * 0.011 * dir;
      final y = ch.fy! * size.height + 6 + age * 0.03;
      final op = age > 3200 ? (1 - (age - 3200) / 800).clamp(0.0, 1.0) : 1.0;
      final col = ch.mult < 2 ? const Color(0xFF8E9AAF) : (ch.mult < 10 ? const Color(0xFFFFC21A) : const Color(0xFFB388FF));
      // voilure
      final canopy = Rect.fromCircle(center: Offset(x, y), radius: 13);
      c.drawArc(canopy, pi, pi, true, Paint()..color = col.withOpacity(0.92 * op));
      c.drawArc(canopy, pi, pi, true, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = Colors.white.withOpacity(0.8 * op));
      // suspentes et parachutiste
      final line = Paint()
        ..color = Colors.white.withOpacity(0.75 * op)
        ..strokeWidth = 0.9;
      c.drawLine(Offset(x - 13, y), Offset(x, y + 20), line);
      c.drawLine(Offset(x + 13, y), Offset(x, y + 20), line);
      c.drawLine(Offset(x, y), Offset(x, y + 20), line);
      c.drawCircle(Offset(x, y + 22), 3.2, Paint()..color = Colors.white.withOpacity(op));
      c.drawLine(Offset(x, y + 25), Offset(x, y + 31), Paint()
        ..color = Colors.white.withOpacity(op)
        ..strokeWidth = 1.6);
      // étiquette : pseudo + cote
      final nm = ch.name.length > 9 ? ch.name.substring(0, 9) : ch.name;
      final tp = TextPainter(
        text: TextSpan(children: [
          TextSpan(text: '$nm ', style: TextStyle(color: Colors.white.withOpacity(op), fontSize: 10, fontWeight: FontWeight.w700)),
          TextSpan(text: '${ch.mult.toStringAsFixed(2)}x', style: TextStyle(color: col.withOpacity(op), fontSize: 11, fontWeight: FontWeight.w900)),
        ]),
        textDirection: TextDirection.ltr,
      )..layout();
      final lx = (x - tp.width / 2).clamp(2.0, size.width - tp.width - 2);
      final ly = y + 34;
      c.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(lx - 4, ly - 1, tp.width + 8, tp.height + 2), const Radius.circular(8)),
        Paint()..color = Colors.black.withOpacity(0.6 * op),
      );
      tp.paint(c, Offset(lx, ly));
    }
  }

  void _rocket(Canvas c, Offset p, double ang, double flick, double power) {
    c.save();
    c.translate(p.dx, p.dy);
    c.rotate(ang);
    final f = 0.7 + 0.3 * sin(flick * pi * 2);
    final flame = Path()
      ..moveTo(-16, -5)
      ..quadraticBezierTo(-30 * f * power - 6, -6, -48 * f * power - 8, 0)
      ..quadraticBezierTo(-30 * f * power - 6, 6, -16, 5)
      ..close();
    c.drawPath(flame, Paint()..color = const Color(0xFFFF8A1F));
    final inner = Path()
      ..moveTo(-16, -3)
      ..quadraticBezierTo(-24 * f * power - 4, -3, -32 * f * power - 6, 0)
      ..quadraticBezierTo(-24 * f * power - 4, 3, -16, 3)
      ..close();
    c.drawPath(inner, Paint()..color = const Color(0xFFFFE27A));
    // ailerons
    final fin = Paint()..color = const Color(0xFFB8860B);
    c.drawPath(
        Path()
          ..moveTo(-14, -6)
          ..lineTo(-24, -16)
          ..lineTo(-4, -6)
          ..close(),
        fin);
    c.drawPath(
        Path()
          ..moveTo(-14, 6)
          ..lineTo(-24, 16)
          ..lineTo(-4, 6)
          ..close(),
        fin);
    // corps
    final body = Path()
      ..moveTo(-16, -7)
      ..lineTo(8, -7)
      ..quadraticBezierTo(24, -4, 28, 0)
      ..quadraticBezierTo(24, 4, 8, 7)
      ..lineTo(-16, 7)
      ..close();
    c.drawPath(
      body,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFFFFFF), Color(0xFFBFC5D2)],
        ).createShader(const Rect.fromLTWH(-16, -7, 44, 14)),
    );
    c.drawPath(
        Path()
          ..moveTo(8, -7)
          ..quadraticBezierTo(24, -4, 28, 0)
          ..quadraticBezierTo(24, 4, 8, 7)
          ..close(),
        Paint()..color = const Color(0xFFFFC21A));
    c.drawCircle(const Offset(-2, 0), 3.4, Paint()..color = const Color(0xFF0A1A33));
    c.drawCircle(const Offset(-2, 0), 3.4, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = const Color(0xFFFFC21A));
    c.restore();
  }

  void _explosion(Canvas c, Offset p, double ms) {
    final t = (ms / 1100).clamp(0.0, 1.0);
    final r = 10 + 46 * Curves.easeOut.transform(t);
    c.drawCircle(p, r, Paint()..color = const Color(0xFFFF8A1F).withOpacity((1 - t) * 0.65));
    c.drawCircle(p, r * 0.62, Paint()..color = const Color(0xFFFFE27A).withOpacity((1 - t) * 0.9));
    c.drawCircle(p, r * 0.28, Paint()..color = Colors.white.withOpacity(1 - t));
    final sp = Paint()..color = const Color(0xFFFFC21A).withOpacity(1 - t);
    for (var i = 0; i < 14; i++) {
      final a = i * 2 * pi / 14 + 0.3;
      final d = (14 + (i % 3) * 9) + 72 * Curves.easeOut.transform(t);
      c.drawCircle(p + Offset(cos(a) * d, sin(a) * d), 2.4 * (1 - t) + 0.4, sp);
    }
  }

  @override
  bool shouldRepaint(covariant _SkyPainter old) => true;
}

/// Un parachutiste = un encaissement. Il part du point de la courbe où le joueur a encaissé.
class _Chute {
  _Chute(this.name, this.mult, this.scaleT, this.scaleM, this.pointT, this.born, this.seed);

  final String name;
  final double mult;
  final double scaleT; // échelle de l'écran au moment du saut
  final double scaleM;
  final double pointT; // instant de vol (ms) de l'encaissement
  final int born;
  final double seed;
  double? fx; // position de départ (fraction de l'écran), calculée à la première image
  double? fy;
}
