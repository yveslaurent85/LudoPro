import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'accounts.dart';
import 'lang.dart';
import 'cashier_screen.dart' show StaffRole;
import 'main.dart' show Sfx;
import 'thermal_roulette.dart';

/// PRESTIGE ROULETTE — roulette européenne (37 numéros), manches partagées entre tous les joueurs.
/// Le serveur tire le numéro avant la manche (engagement SHA-256 publié) et le révèle à la fermeture des paris ;
/// l'animation (roue, bille, zoom) ne fait que représenter ce résultat. Les gains sont crédités par le serveur
/// à la fin de l'animation.
const String kRouletteName = 'Prestige Roulette';
const Color _gold = Color(0xFFFFC21A);
const Color _gold2 = Color(0xFFB8860B);
const Color _black = Color(0xFF07070A);
const Color _panel = Color(0xFF15151B);
const Color _felt = Color(0xFF0D5C3A);
const Color _feltDark = Color(0xFF083D27);
const Color _red = Color(0xFFC62828);
const Color _blk = Color(0xFF17171B);
const Color _grn = Color(0xFF1E8E4E);

/// Ordre des numéros sur la roue européenne (sens horaire).
const List<int> kWheel = [
  0, 32, 15, 19, 4, 21, 2, 25, 17, 34, 6, 27, 13, 36, 11, 30, 8, 23, 10, 5, 24, 16, 33, 1, 20, 14, 31, 9, 22, 18, 29, 7, 28, 12, 35, 3, 26
];
const Set<int> kRed = {1, 3, 5, 7, 9, 12, 14, 16, 18, 19, 21, 23, 25, 27, 30, 32, 34, 36};

/// Secteur A–F (1..6) d'un numéro : 6 numéros consécutifs sur la roue après le zéro ; 0 n'appartient à aucun secteur.
int sectorOf(int n) {
  final i = kWheel.indexOf(n);
  return i <= 0 ? 0 : (i - 1) ~/ 6 + 1;
}

const List<String> kSecL = ['A', 'B', 'C', 'D', 'E', 'F'];

Color numColor(int n) => n == 0 ? _grn : (kRed.contains(n) ? _red : _blk);

int _i(dynamic v, [int def = 0]) => v is num ? v.toInt() : def;
double _smooth(double a, double b, double x) {
  final t = ((x - a) / (b - a)).clamp(0.0, 1.0).toDouble();
  return t * t * (3 - 2 * t);
}

String _f(int n) {
  final s = n.abs().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(' ');
    b.write(s[i]);
  }
  return '${n < 0 ? '-' : ''}$b FCFA';
}

String _abbr(int v) {
  if (v >= 1000000) return '${(v / 1000000).toStringAsFixed(v % 1000000 == 0 ? 0 : 1)}M';
  if (v >= 1000) return '${(v / 1000).toStringAsFixed(v % 1000 == 0 ? 0 : 1)}K';
  return '$v';
}

class _Cover {
  _Cover(this.nums, this.odds);
  final List<int> nums;
  final int odds;
}

/// Numéros couverts et cote (paiement N:1) d'une clé de mise (même grammaire que le serveur).
_Cover? _cover(String key) {
  final parts = key.split(':');
  final t = parts[0];
  final a = parts.length > 1 ? parts[1].split(',').map(int.parse).toList() : <int>[];
  List<int> r(int x, int y) => [for (var i = x; i <= y; i++) i];
  final all = r(1, 36);
  switch (t) {
    case 'n':
      return _Cover([a[0]], 35);
    case 's':
      return _Cover(a, 17);
    case 'st':
      return _Cover(r(3 * a[0] - 2, 3 * a[0]), 11);
    case 'c':
      return _Cover([a[0], a[0] + 1, a[0] + 3, a[0] + 4], 8);
    case 'sx':
      return _Cover(r(3 * a[0] - 2, 3 * a[0] + 3), 5);
    case 'sec':
      return _Cover(kWheel.sublist(1 + 6 * (a[0] - 1), 1 + 6 * a[0]), 5);
    case 'dz':
      return _Cover(r(12 * a[0] - 11, 12 * a[0]), 2);
    case 'col':
      return _Cover(all.where((x) => x % 3 == a[0] % 3).toList(), 2);
    case 'red':
      return _Cover(all.where((x) => kRed.contains(x)).toList(), 1);
    case 'black':
      return _Cover(all.where((x) => !kRed.contains(x)).toList(), 1);
    case 'odd':
      return _Cover(all.where((x) => x % 2 == 1).toList(), 1);
    case 'even':
      return _Cover(all.where((x) => x % 2 == 0).toList(), 1);
    case 'low':
      return _Cover(r(1, 18), 1);
    case 'high':
      return _Cover(r(19, 36), 1);
  }
  return null;
}

String _describe(int n) {
  if (n == 0) return tr('ZÉRO · tous les paris extérieurs perdent', 'ZERO · all outside bets lose');
  final c = kRed.contains(n) ? tr('ROUGE', 'RED') : tr('NOIR', 'BLACK');
  final p = n % 2 == 0 ? tr('PAIR', 'EVEN') : tr('IMPAIR', 'ODD');
  final m = n <= 18 ? tr('MANQUE', 'LOW') : tr('PASSE', 'HIGH');
  return '$c · $p · $m';
}

String _describe2(int n) {
  if (n == 0) return '';
  final dz = (n - 1) ~/ 12 + 1;
  final col = n % 3 == 0 ? 3 : n % 3;
  return tr('${dz}e douzaine · ${col}e colonne · Secteur ${kSecL[sectorOf(n) - 1]}', 'Dozen $dz · Column $col · Sector ${kSecL[sectorOf(n) - 1]}');
}

const String kRouletteRules = 'PRESTIGE ROULETTE — RÈGLES\n\n'
    'Roulette européenne : 37 numéros (0 à 36), un seul zéro.\n\n'
    'PAIEMENTS STANDARD (gain net, ta mise t\'est rendue en plus ; les paiements réellement appliqués à la manche en cours sont affichés en haut de cette feuille et peuvent être inférieurs) :\n'
    '• Numéro plein : 35 pour 1\n'
    '• Cheval (2 numéros) : 17 pour 1\n'
    '• Transversale (3 numéros) : 11 pour 1\n'
    '• Carré (4 numéros) : 8 pour 1\n'
    '• Sixain (6 numéros) : 5 pour 1\n'
    '• Secteur A à F (6 numéros voisins sur la roue) : 6 pour 1 — le zéro n\'appartient à aucun secteur\n'
    '• Douzaine : 2 pour 1\n'
    '• Colonne : 2 pour 1\n'
    '• Rouge / Noir : 1 pour 1\n'
    '• Pair / Impair : 1 pour 1\n'
    '• Manque (1-18) / Passe (19-36) : 1 pour 1\n\n'
    'Le zéro fait perdre tous les paris extérieurs (rouge, noir, pair, impair, manque, passe, douzaines, colonnes).\n\n'
    'COMMENT MISER : choisis un jeton, puis touche le tapis. Touche le centre d\'un numéro pour un numéro plein, le bord entre deux numéros pour un cheval, un coin pour un carré, le bord gauche d\'une ligne pour une transversale (ou entre deux lignes pour un sixain). Appuie sur VALIDER avant la fermeture des paris : tes mises sont alors débitées et verrouillées à la fermeture.\n\n'
    'DÉROULEMENT : paris ouverts, compte à rebours, fermeture automatique, animation de la roue et de la bille, numéro gagnant, paiement, nouvelle manche.\n\n'
    'ÉQUITÉ : le numéro est tiré par le serveur AVANT la manche, avec un générateur cryptographique, avec une probabilité égale pour les 37 numéros. Une empreinte SHA-256 de la graine secrète est publiée avant la manche ; la graine est révélée ensuite : touche un numéro de l\'historique pour vérifier. L\'animation ne décide jamais du résultat. Les gains sont crédités à la fin de l\'animation.\n\n'
    'Jeu d\'argent réservé aux personnes majeures (18 ans et plus). Joue avec modération et ne mise que ce que tu peux perdre.';

// ---------------------------------------------------------------- géométrie du tapis

class _Geo {
  _Geo(this.w);

  final double w;
  static const double h = 36;
  double get dzW => w * 0.17;
  double get cw => (w - dzW) / 3;
  double get totalH => h * 17;

  Rect zeroRect() => Rect.fromLTWH(dzW, 0, 3 * cw, h);
  Rect numRect(int n) {
    final i = (n - 1) ~/ 3;
    final j = (n - 1) % 3;
    return Rect.fromLTWH(dzW + j * cw, h * (1 + i), cw, h);
  }

  Rect dzRect(int k) => Rect.fromLTWH(0, h * (1 + 4 * (k - 1)), dzW, 4 * h);
  Rect colRect(int k) => Rect.fromLTWH(dzW + (k - 1) * cw, h * 13, cw, h);
  static const List<String> outKeys = ['low', 'even', 'red', 'black', 'odd', 'high'];
  Rect outRect(String key) {
    final idx = outKeys.indexOf(key);
    return Rect.fromLTWH((idx % 3) * (w / 3), h * (14 + idx ~/ 3), w / 3, h);
  }

  Rect secRect(int k) => Rect.fromLTWH((k - 1) * (w / 6), h * 16, w / 6, h);

  Offset cellCenter(int n) => n == 0 ? zeroRect().center : numRect(n).center;

  /// Où dessiner le jeton d'une mise.
  Offset anchor(String key) {
    final parts = key.split(':');
    final t = parts[0];
    final a = parts.length > 1 ? parts[1].split(',').map(int.parse).toList() : <int>[];
    switch (t) {
      case 'n':
        return cellCenter(a[0]);
      case 's':
        if (a[0] == 0) return Offset(numRect(a[1]).center.dx, h);
        final p = cellCenter(a[0]);
        final q = cellCenter(a[1]);
        return Offset((p.dx + q.dx) / 2, (p.dy + q.dy) / 2);
      case 'st':
        return Offset(dzW, h * (1 + a[0] - 1) + h / 2);
      case 'c':
        final r = numRect(a[0]);
        return Offset(r.right, r.bottom);
      case 'sx':
        return Offset(dzW, h * (1 + a[0]));
      case 'sec':
        return secRect(a[0]).center;
      case 'dz':
        return dzRect(a[0]).center;
      case 'col':
        return colRect(a[0]).center;
      default:
        return outRect(t).center;
    }
  }

  /// Quelle mise correspond à un point touché du tapis (null si hors tapis).
  String? hit(Offset p) {
    final x = p.dx, y = p.dy;
    if (x < 0 || y < 0 || x > w || y > totalH) return null;
    // zéro
    if (y < h) {
      if (x < dzW) return null;
      final j = ((x - dzW) ~/ cw).clamp(0, 2);
      if (y > h * 0.72) return 's:0,${j + 1}';
      return 'n:0';
    }
    // numéros
    if (y < h * 13) {
      if (x < dzW) {
        final k = ((y - h) ~/ (4 * h)).clamp(0, 2) + 1;
        return 'dz:$k';
      }
      final i = ((y - h) ~/ h).clamp(0, 11);
      final j = ((x - dzW) ~/ cw).clamp(0, 2);
      final fx = (x - dzW - j * cw) / cw;
      final fy = (y - h - i * h) / h;
      const ex = 0.2, ey = 0.27;
      final nearL = fx < ex, nearR = fx > 1 - ex, nearT = fy < ey, nearB = fy > 1 - ey;
      final n = 3 * i + j + 1;
      final hor = nearL || nearR;
      final ver = nearT || nearB;
      final jj = j + (nearR ? 1 : -1);
      final ii = i + (nearB ? 1 : -1);
      final jjOk = hor && jj >= 0 && jj <= 2;
      final iiOk = ver && ii >= 0 && ii <= 11;
      if (hor && ver) {
        if (jjOk && iiOk) return 'c:${3 * min(i, ii) + min(j, jj) + 1}';
        if (hor && j == 0 && nearL) {
          if (iiOk) return 'sx:${min(i, ii) + 1}';
          return 'st:${i + 1}';
        }
        if (jjOk) return 's:${min(n, 3 * i + jj + 1)},${max(n, 3 * i + jj + 1)}';
        if (iiOk) return 's:${min(n, 3 * ii + j + 1)},${max(n, 3 * ii + j + 1)}';
        if (ver && i == 0 && nearT) return 's:0,${j + 1}';
        return 'n:$n';
      }
      if (hor) {
        if (jjOk) {
          final m = 3 * i + jj + 1;
          return 's:${min(n, m)},${max(n, m)}';
        }
        if (j == 0 && nearL) return 'st:${i + 1}';
        return 'n:$n';
      }
      if (ver) {
        if (iiOk) {
          final m = 3 * ii + j + 1;
          return 's:${min(n, m)},${max(n, m)}';
        }
        if (i == 0 && nearT) return 's:0,${j + 1}';
        return 'n:$n';
      }
      return 'n:$n';
    }
    // 2 pour 1 (colonnes)
    if (y < h * 14) {
      if (x < dzW) return null;
      final j = ((x - dzW) ~/ cw).clamp(0, 2);
      return 'col:${j + 1}';
    }
    // secteurs A–F
    if (y >= h * 16) return 'sec:${(x ~/ (w / 6)).clamp(0, 5) + 1}';
    // paris extérieurs
    final row = ((y - h * 14) ~/ h).clamp(0, 1);
    final col = (x ~/ (w / 3)).clamp(0, 2);
    return outKeys[row * 3 + col];
  }
}

class _Anim {
  const _Anim(this.tw, this.bt, this.br, this.zoom, this.showBall);
  final double tw; // angle de la roue
  final double bt; // angle de la bille à l'écran
  final double br; // rayon de la bille (fraction du rayon de la roue)
  final double zoom;
  final bool showBall;
}

/// Entrée de l'écran « salle de jeux » : code d'activation (donné par la caissière), sans compte.
class RouletteDisplayEntry extends StatefulWidget {
  const RouletteDisplayEntry({super.key, this.code = ''});
  final String code;
  @override
  State<RouletteDisplayEntry> createState() => _RouletteDisplayEntryState();
}

class _RouletteDisplayEntryState extends State<RouletteDisplayEntry> {
  late final TextEditingController _c = TextEditingController(text: widget.code);
  bool _go = false;

  @override
  void initState() {
    super.initState();
    _go = RegExp(r'^[0-9]{4,12}$').hasMatch(widget.code);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_go) return RoulettePage(display: _c.text.trim());
    return Scaffold(
      backgroundColor: _black,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Image.asset('assets/roulette_logo.png', width: 130, height: 130, errorBuilder: (_, __, ___) => const Icon(Icons.casino_rounded, color: _gold, size: 90)),
                const SizedBox(height: 14),
                const Text(kRouletteName, style: TextStyle(color: _gold, fontSize: 24, fontWeight: FontWeight.w900)),
                const SizedBox(height: 6),
                Text(tr('Écran de salle de jeux', 'Game room screen'), style: const TextStyle(color: Colors.white70)),
                const SizedBox(height: 20),
                TextField(
                  controller: _c,
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 28, letterSpacing: 6, fontWeight: FontWeight.w900),
                  decoration: InputDecoration(
                    hintText: tr('Code d\'activation', 'Activation code'),
                    hintStyle: const TextStyle(color: Colors.white38, fontSize: 16, letterSpacing: 0),
                    enabledBorder: OutlineInputBorder(borderSide: const BorderSide(color: _gold2), borderRadius: BorderRadius.circular(14)),
                    focusedBorder: OutlineInputBorder(borderSide: const BorderSide(color: _gold), borderRadius: BorderRadius.circular(14)),
                  ),
                  onSubmitted: (_) => _open(),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton(
                    onPressed: _open,
                    style: ElevatedButton.styleFrom(backgroundColor: _gold, foregroundColor: Colors.black),
                    child: Text(tr('AFFICHER LA ROUE', 'SHOW THE WHEEL'), style: const TextStyle(fontWeight: FontWeight.w900)),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  void _open() {
    final v = _c.text.trim();
    if (RegExp(r'^[0-9]{4,12}$').hasMatch(v)) setState(() => _go = true);
  }
}

class RoulettePage extends StatefulWidget {
  /// [display] : code d'activation d'une caisse → mode « écran de salle de jeux » (seulement la roue, sans compte).
  const RoulettePage({super.key, this.display});
  final String? display;

  @override
  State<RoulettePage> createState() => _RoulettePageState();
}

class _RoulettePageState extends State<RoulettePage> with SingleTickerProviderStateMixin {
  final Sfx _sfx = Sfx();
  bool get _display => widget.display != null;
  Map<String, dynamic>? _s;
  int _off = 0;
  int _bestRtt = 100000;
  Timer? _pollT;
  bool _polling = false;
  late final Ticker _ticker;
  final ValueNotifier<int> _tick = ValueNotifier<int>(0);
  final ScrollController _scroll = ScrollController();
  String? _err;
  String? _banner;
  Color _bannerColor = _gold;
  Timer? _bannerT;

  // mises
  final Map<String, int> _local = {};
  final List<MapEntry<String, int>> _undo = [];
  Map<String, int> _confirmed = {};
  Map<String, int> _prevBets = {};
  String _betRound = '';
  int _sel = 2;
  bool _submitting = false;

  // suivi des phases
  String _watchRound = '';
  String _lastRound = '';
  bool _pollSpinEnd = false;
  bool _pollNext = false;
  bool _spinSnd = false;
  bool _resSnd = false;
  int _lastTickSec = -1;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((_) {
      if (!mounted) return;
      _tick.value++;
      _onFrame();
    })
      ..start();
    _poll();
    _pollT = Timer.periodic(const Duration(milliseconds: 1500), (_) => _poll());
  }

  @override
  void dispose() {
    _pollT?.cancel();
    _bannerT?.cancel();
    _ticker.dispose();
    _tick.dispose();
    _scroll.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------- temps et phases

  int get _nowS => DateTime.now().millisecondsSinceEpoch + _off;
  Map<String, dynamic> get _round => Map<String, dynamic>.from((_s?['round'] as Map?) ?? const {});
  Map<String, dynamic> get _cfg => Map<String, dynamic>.from((_s?['cfg'] as Map?) ?? const {});

  String _phase() {
    final s = _s;
    if (s == null || s['round'] == null) return 'idle';
    final r = _round;
    final n = _nowS;
    if (n < _i(r['bettingEnd'])) return 'betting';
    if (n < _i(r['spinEnd'])) return 'spin';
    return 'result';
  }

  int? get _result => _s?['result'] is num ? (_s!['result'] as num).toInt() : null;

  Future<void> _poll() async {
    if (_polling) return;
    _polling = true;
    try {
      final t0 = DateTime.now().millisecondsSinceEpoch;
      final r = _display ? await Wallet.rouScreenState(widget.display!) : await Wallet.rouState();
      final t1 = DateTime.now().millisecondsSinceEpoch;
      final rtt = t1 - t0;
      _bestRtt = min(_bestRtt + 3, rtt);
      if (rtt <= _bestRtt + 40) {
        final sample = _i(r['serverNow']) + (rtt ~/ 2) - t1;
        _off = _off == 0 ? sample : ((_off + sample) / 2).round();
      }
      if (!mounted) return;
      final rid = '${(r['round'] as Map?)?['id'] ?? ''}';
      // un résultat déjà connu par l'attente ne disparaît pas si cette lecture est plus ancienne
      if (r['result'] == null && _s != null && '${(_s!['round'] as Map?)?['id']}' == rid && _s!['result'] != null) {
        r['result'] = _s!['result'];
      }
      setState(() {
        _s = r;
        _err = null;
      });
      _syncRound(r, rid);
      if (r['phase'] == 'betting') _startWatch(rid);
    } catch (e) {
      if (mounted && _s == null) setState(() => _err = Wallet.errorText(e));
    } finally {
      _polling = false;
    }
  }

  void _syncRound(Map<String, dynamic> r, String rid) {
    if (rid != _lastRound) {
      // nouvelle manche : les mises confirmées de la précédente servent au bouton « Répéter »
      if (_confirmed.isNotEmpty) _prevBets = Map<String, int>.from(_confirmed);
      _lastRound = rid;
      _pollSpinEnd = false;
      _pollNext = false;
      _spinSnd = false;
      _resSnd = false;
      _lastTickSec = -1;
    }
    if (_betRound != rid) {
      _betRound = rid;
      _local.clear();
      _undo.clear();
      _confirmed = {};
      final mine = r['mine'];
      if (!StaffRole.cashier && mine is Map && mine['status'] == 'open') {
        for (final b in (mine['bets'] as List? ?? const [])) {
          final m = b as Map;
          _local['${m['k']}'] = _i(m['stake']);
        }
        _confirmed = Map<String, int>.from(_local);
      }
    }
  }

  /// Attente de la fermeture des paris : le serveur répond à cet instant avec le numéro (animation immédiate).
  void _startWatch(String rid) {
    if (rid.isEmpty || _watchRound == rid) return;
    _watchRound = rid;
    _watchLoop(rid);
  }

  Future<void> _watchLoop(String rid) async {
    while (mounted && _watchRound == rid) {
      try {
        final r = _display ? await Wallet.rouScreenWatch(widget.display!, rid) : await Wallet.rouWatch(rid);
        if (!mounted || _watchRound != rid) return;
        if (r['ended'] == true) return;
        if (r['closed'] == true) {
          final s = Map<String, dynamic>.from(_s ?? const {});
          s['result'] = _i(r['result']);
          setState(() => _s = s);
          _poll();
          return;
        }
      } catch (_) {
        await Future<void>.delayed(const Duration(seconds: 2));
      }
    }
  }

  void _onFrame() {
    final s = _s;
    if (s == null || s['round'] == null) return;
    final r = _round;
    final now = _nowS;
    final ph = _phase();
    if (ph == 'betting') {
      final left = _i(r['bettingEnd']) - now;
      final sec = (left / 1000).ceil();
      if (sec <= 5 && sec >= 1 && sec != _lastTickSec) {
        _lastTickSec = sec;
        _sfx.tick();
      }
      // validation automatique des mises en attente juste avant la fermeture
      if (!StaffRole.cashier && left < 2500 && left > 250 && _dirty && !_submitting && _localTotal > 0) _submit(auto: true);
    }
    if (ph == 'spin' && !_spinSnd) {
      _spinSnd = true;
      _sfx.warn();
      if (_scroll.hasClients) _scroll.animateTo(0, duration: const Duration(milliseconds: 350), curve: Curves.easeOut);
    }
    if (!_pollSpinEnd && now >= _i(r['spinEnd']) + 350) {
      _pollSpinEnd = true;
      _poll();
    }
    if (ph == 'result' && !_resSnd) {
      _resSnd = true;
      final mine = s['mine'];
      if (mine is Map && _i(mine['total']) > 0) {
        // le résultat financier arrive avec la lecture suivante
      }
    }
    if (!_pollNext && now >= _i(r['nextAt']) + 250) {
      _pollNext = true;
      _poll();
    }
  }

  void _say(String msg, Color c) {
    _bannerT?.cancel();
    setState(() {
      _banner = msg;
      _bannerColor = c;
    });
    _bannerT = Timer(const Duration(milliseconds: 2600), () {
      if (mounted) setState(() => _banner = null);
    });
  }

  // ---------------------------------------------------------------- mises

  int get _localTotal => _local.values.fold(0, (a, b) => a + b);
  int get _confirmedTotal => _confirmed.values.fold(0, (a, b) => a + b);
  bool get _dirty {
    if (_local.length != _confirmed.length) return true;
    for (final e in _local.entries) {
      if (_confirmed[e.key] != e.value) return true;
    }
    return false;
  }

  List<int> get _chips {
    final c = (_cfg['chips'] as List?) ?? const [25, 50, 100, 500, 1000, 5000];
    return [for (final x in c) _i(x)];
  }

  Color _chipColor(int idx) {
    const cols = [Color(0xFF29B6F6), Color(0xFF66BB6A), Color(0xFFFFCA28), Color(0xFFEF5350), Color(0xFFAB47BC), Color(0xFF26A69A), Color(0xFFFF7043), Color(0xFF8D6E63)];
    return cols[idx % cols.length];
  }

  void _addChip(String key) {
    if (_phase() != 'betting' || _s?['suspended'] == true) return;
    final chips = _chips;
    if (chips.isEmpty) return;
    final v = chips[_sel.clamp(0, chips.length - 1)];
    final cfg = _cfg;
    final newTotal = _localTotal + v;
    if (newTotal > _i(cfg['maxTotal'], 1 << 40)) {
      _say(tr('Mise totale maximale atteinte.', 'Maximum total bet reached.'), const Color(0xFFE5484D));
      return;
    }
    if ((_local[key] ?? 0) + v > _i(cfg['maxBet'], 1 << 40)) {
      _say(tr('Maximum par case atteint.', 'Maximum per spot reached.'), const Color(0xFFE5484D));
      return;
    }
    if (_i(_s?['balance']) + _confirmedTotal < newTotal) {
      _say(tr('Solde insuffisant.', 'Insufficient balance.'), const Color(0xFFE5484D));
      return;
    }
    setState(() {
      _local[key] = (_local[key] ?? 0) + v;
      _undo.add(MapEntry<String, int>(key, v));
    });
  }

  void _undoLast() {
    if (_undo.isEmpty || _phase() != 'betting') return;
    final e = _undo.removeLast();
    setState(() {
      final left = (_local[e.key] ?? 0) - e.value;
      if (left <= 0) {
        _local.remove(e.key);
      } else {
        _local[e.key] = left;
      }
    });
  }

  void _clearAll() {
    if (_phase() != 'betting') return;
    setState(() {
      _local.clear();
      _undo.clear();
    });
    if (_confirmed.isNotEmpty) _submit();
  }

  void _repeat() {
    if (_phase() != 'betting' || _prevBets.isEmpty) return;
    final total = _prevBets.values.fold(0, (a, b) => a + b);
    if (_i(_s?['balance']) + _confirmedTotal < total) {
      _say(tr('Solde insuffisant pour répéter.', 'Not enough balance to repeat.'), const Color(0xFFE5484D));
      return;
    }
    setState(() {
      _local
        ..clear()
        ..addAll(_prevBets);
      _undo.clear();
    });
  }

  Future<void> _submit({bool auto = false}) async {
    if (_submitting || _phase() != 'betting') return;
    final rid = _betRound;
    final snapshot = Map<String, int>.from(_local);
    setState(() => _submitting = true);
    if (StaffRole.cashier) {
      // Caissière : chaque validation = un ticket client imprimé ; les mises s'ajoutent à la manche.
      try {
        final r = await Wallet.rouBet(rid, [for (final e in snapshot.entries) <String, dynamic>{'k': e.key, 'stake': e.value}], append: true);
        if (!mounted) return;
        final t = Map<String, dynamic>.from(r['ticket'] as Map);
        t['at'] = DateTime.now().millisecondsSinceEpoch;
        CashierTickets.items.insert(0, t);
        setState(() {
          _local.clear();
          _undo.clear();
          _s!['balance'] = r['balance'];
        });
        final ok = await RouletteTickets.printBet(t);
        _say(ok ? tr('Ticket ${t['ref']} imprimé ✓', 'Ticket ${t['ref']} printed ✓') : tr('Ticket validé. Impression impossible : installe RawBT.', 'Ticket placed. Cannot print: install RawBT.'),
            ok ? const Color(0xFF2E9E5B) : const Color(0xFFE5484D));
      } catch (e) {
        if (mounted) _say(Wallet.errorText(e), const Color(0xFFE5484D));
      }
      if (mounted) setState(() => _submitting = false);
      return;
    }
    try {
      final r = await Wallet.rouBet(rid, [for (final e in snapshot.entries) <String, dynamic>{'k': e.key, 'stake': e.value}]);
      if (!mounted) return;
      setState(() {
        if (_betRound == rid) _confirmed = snapshot;
        _s!['balance'] = r['balance'];
      });
      if (!auto) _say(snapshot.isEmpty ? tr('Mises annulées.', 'Bets cancelled.') : tr('Mises validées ✓', 'Bets placed ✓'), const Color(0xFF2E9E5B));
    } catch (e) {
      if (mounted) _say(Wallet.errorText(e), const Color(0xFFE5484D));
    }
    if (mounted) setState(() => _submitting = false);
  }

  /// Cote nette réellement payée (dépend du RTP de la manche, annoncée par le serveur).
  double _effOdds(int odds) {
    final p = _round['pay'];
    if (p is Map) {
      final v = p['$odds'];
      if (v is num) return v.toDouble();
    }
    return odds.toDouble();
  }

  String _oddsTxt(int odds) {
    final v = _effOdds(odds);
    return v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(2);
  }

  int _maxReturn() {
    var best = 0;
    for (var n = 0; n <= 36; n++) {
      var r = 0;
      for (final e in _local.entries) {
        final c = _cover(e.key);
        if (c != null && c.nums.contains(n)) r += (e.value * (1 + _effOdds(c.odds))).floor();
      }
      if (r > best) best = r;
    }
    return best;
  }

  // ---------------------------------------------------------------- interface

  Widget _displayBuild() {
    final s = _s;
    return Scaffold(
      backgroundColor: _black,
      body: SafeArea(
        child: s == null
            ? Center(
                child: _err != null
                    ? Column(mainAxisSize: MainAxisSize.min, children: [
                        Padding(padding: const EdgeInsets.all(24), child: Text(_err!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 18))),
                        TextButton(onPressed: _poll, child: Text(tr('Réessayer', 'Retry'))),
                        TextButton(onPressed: () => Navigator.of(context).maybePop(), child: Text(tr('Changer de code', 'Change code'))),
                      ])
                    : const CircularProgressIndicator(color: _gold),
              )
            : Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                  child: Row(children: [
                    GestureDetector(
                      onLongPress: () => Navigator.of(context).maybePop(),
                      child: Image.asset('assets/roulette_logo.png', width: 44, height: 44, errorBuilder: (_, __, ___) => const Icon(Icons.casino_rounded, color: _gold, size: 36)),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(child: Text(kRouletteName, style: TextStyle(color: _gold, fontSize: 22, fontWeight: FontWeight.w900, letterSpacing: 1))),
                    if (s['round'] != null)
                      Text('${tr('Manche', 'Round')} #${_round['no']}', style: const TextStyle(color: Colors.white70, fontSize: 18, fontWeight: FontWeight.w800)),
                  ]),
                ),
                _historyStrip(s),
                Expanded(
                  child: LayoutBuilder(builder: (c, box) => Center(child: _wheelArea(maxH: box.maxHeight, maxW: box.maxWidth))),
                ),
                _tillBar(s),
              ]),
      ),
    );
  }

  Widget _tillBar(Map<String, dynamic> s) {
    final t = Map<String, dynamic>.from((s['till'] as Map?) ?? const {});
    final ph = _phase();
    final pay = _i(t['payout']);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: _gold2)),
      child: Wrap(alignment: WrapAlignment.spaceBetween, runSpacing: 4, children: [
        Text('${tr('Caisse', 'Till')} : ${t['name'] ?? ''}', style: const TextStyle(color: _gold, fontWeight: FontWeight.w900, fontSize: 15)),
        Text('${tr('Tickets', 'Tickets')} : ${_i(t['tickets'])} · ${tr('Mises', 'Bets')} : ${_f(_i(t['total']))}', style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700, fontSize: 14)),
        if (ph == 'result' && _i(t['total']) > 0)
          Text(pay > 0 ? '${tr('Gains de la caisse', 'Till winnings')} : ${_f(pay)}' : tr('Aucun gain pour cette caisse', 'No winnings for this till'),
              style: TextStyle(color: pay > 0 ? const Color(0xFF3DDC84) : Colors.white54, fontWeight: FontWeight.w900, fontSize: 14)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_display) return _displayBuild();
    final s = _s;
    return Scaffold(
      backgroundColor: _black,
      body: SafeArea(
        child: s == null
            ? Center(
                child: _err != null
                    ? Column(mainAxisSize: MainAxisSize.min, children: [
                        Padding(padding: const EdgeInsets.all(24), child: Text(_err!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white))),
                        TextButton(onPressed: _poll, child: Text(tr('Réessayer', 'Retry'))),
                      ])
                    : Column(mainAxisSize: MainAxisSize.min, children: [
                        Image.asset('assets/roulette_logo.png', width: 120, height: 120, errorBuilder: (_, __, ___) => const SizedBox()),
                        const SizedBox(height: 16),
                        const CircularProgressIndicator(color: _gold),
                      ]),
              )
            : Stack(children: [
                Column(children: [
                  _top(s),
                  _historyStrip(s),
                  Expanded(
                    child: ListView(
                      controller: _scroll,
                      padding: const EdgeInsets.fromLTRB(10, 6, 10, 24),
                      children: [
                        if (s['suspended'] == true)
                          Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(color: const Color(0xFF5A1E1E), borderRadius: BorderRadius.circular(10)),
                            child: Text(tr('$kRouletteName est temporairement suspendue.', '$kRouletteName is temporarily suspended.'),
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                          ),
                        _wheelArea(),
                        const SizedBox(height: 10),
                        _tableArea(),
                        const SizedBox(height: 10),
                        _controls(),
                        const SizedBox(height: 8),
                        Text(
                          tr('Touche le bord entre deux numéros pour un cheval, un coin pour un carré, le bord gauche d\'une ligne pour une transversale ou un sixain. Jeu d\'argent réservé aux 18 ans et plus : joue avec modération.',
                              'Tap the edge between two numbers for a split, a corner for a corner bet, the left edge of a row for a street or six-line. Real-money game, 18+: play responsibly.'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white38, fontSize: 10),
                        ),
                      ],
                    ),
                  ),
                ]),
                if (_banner != null)
                  Positioned(
                    top: 110,
                    left: 24,
                    right: 24,
                    child: IgnorePointer(
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
                        decoration: BoxDecoration(color: _bannerColor, borderRadius: BorderRadius.circular(12)),
                        child: Text(_banner!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w900, fontSize: 15)),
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
        Image.asset('assets/roulette_logo.png', width: 38, height: 38, errorBuilder: (_, __, ___) => const Icon(Icons.casino_rounded, color: _gold, size: 32)),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text(kRouletteName, maxLines: 1, style: TextStyle(color: _gold, fontSize: 17, fontWeight: FontWeight.w900, letterSpacing: 1)),
            Text(tr('Roulette européenne · Provably Fair', 'European roulette · Provably Fair'), style: const TextStyle(color: Colors.white54, fontSize: 10)),
          ]),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(20), border: Border.all(color: _gold2)),
          child: Text(_f(_i(s['balance'])), style: const TextStyle(color: _gold, fontWeight: FontWeight.w900, fontSize: 13)),
        ),
        if (StaffRole.cashier) IconButton(onPressed: _cashierSheet, icon: const Icon(Icons.print_rounded, color: _gold)),
        IconButton(onPressed: _historySheet, icon: const Icon(Icons.history_rounded, color: Colors.white70)),
        IconButton(onPressed: _rulesSheet, icon: const Icon(Icons.menu_book_rounded, color: Colors.white70)),
      ]),
    );
  }

  Widget _historyStrip(Map<String, dynamic> s) {
    final h = (s['history'] as List?) ?? const [];
    return SizedBox(
      height: 34,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        itemCount: min(h.length, 20),
        separatorBuilder: (_, __) => const SizedBox(width: 5),
        itemBuilder: (c, i) {
          final m = h[i] as Map;
          final n = _i(m['n']);
          return GestureDetector(
            onTap: () => _verify(_i(m['no'])),
            child: Container(
              width: 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: numColor(n), shape: BoxShape.circle, border: Border.all(color: i == 0 ? _gold : Colors.white24, width: i == 0 ? 2 : 1)),
              child: Text('$n', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
            ),
          );
        },
      ),
    );
  }

  // ---------------------------------------------------------------- roue, bille, zoom

  _Anim _animFor(String ph, int now) {
    const seg = 2 * pi / 37;
    final r = _round;
    final res = _result;
    if (ph == 'betting' || ph == 'idle') {
      // la roue reste immobile, calée sur le dernier numéro sorti (rien ne bouge entre deux manches)
      final h = (_s?['history'] as List?) ?? const [];
      final last = h.isNotEmpty ? _i((h.first as Map)['n']) : 0;
      return _Anim(-pi / 2 - kWheel.indexOf(last) * seg, 0, 0.865, 1, false);
    }
    if (res == null && ph == 'spin') {
      // numéro pas encore reçu : la roue tourne vite en attendant (quelques dizaines de ms)
      return _Anim((now % 2400) / 2400 * 2 * pi, -(now % 700) / 700 * 2 * pi, 0.865, 1, true);
    }
    final idx = kWheel.indexOf(res ?? 0);
    final pI = idx * seg;
    final aF = -pi / 2 - pI;
    final spinMs = max(1, _i(r['spinEnd']) - _i(r['bettingEnd']));
    final u = ((now - _i(r['bettingEnd'])) / spinMs).clamp(0.0, 1.0).toDouble();
    if (ph == 'result' || u >= 1) return _Anim(aF, -pi / 2, 0.69, 1, true);
    final e1 = 1 - pow(1 - u, 3).toDouble();
    final tw = aF - 4 * 2 * pi * (1 - e1);
    final v = (u / 0.86).clamp(0.0, 1.0).toDouble();
    final e2 = 1 - pow(1 - v, 3).toDouble();
    var phi = pI + 7 * 2 * pi * (1 - e2);
    if (u > 0.68 && u < 0.86) phi += 0.06 * sin(u * 110) * ((0.86 - u) / 0.18);
    final sm = _smooth(0.55, 0.86, u);
    var br = 0.865 + (0.69 - 0.865) * sm;
    if (u > 0.72 && u < 0.86) br += 0.012 * sin(u * 150) * ((0.86 - u) / 0.14);
    final zoom = 1 + 1.3 * _smooth(0.10, 0.22, u) - 1.3 * _smooth(0.86, 0.97, u);
    return _Anim(tw, tw + phi, br, zoom, true);
  }

  Widget _wheelArea({double? maxH, double? maxW}) {
    return LayoutBuilder(builder: (context, box) {
      var w = maxW != null ? min(maxW, box.maxWidth) : box.maxWidth;
      if (maxH != null && maxH.isFinite) w = min(w, maxH / 0.98);
      return SizedBox(
        width: w,
        height: w * 0.98,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: ValueListenableBuilder<int>(
            valueListenable: _tick,
            builder: (context, _, __) {
              final ph = _phase();
              final now = _nowS;
              final a = _animFor(ph, now);
              final r = _round;
              final res = _result;
              String centerTxt;
              Color centerCol = Colors.white;
              if (ph == 'betting') {
                centerTxt = '${max(0, (_i(r['bettingEnd']) - now) / 1000).ceil()}';
                centerCol = _gold;
              } else if (ph == 'idle') {
                centerTxt = '…';
              } else if (ph == 'result' || (res != null && a.zoom <= 1.001 && now - _i(r['bettingEnd']) > 0.86 * max(1, _i(r['spinEnd']) - _i(r['bettingEnd'])))) {
                centerTxt = '${res ?? ''}';
                centerCol = res == null ? Colors.white : Colors.white;
              } else {
                const seg = 2 * pi / 37;
                final idx = (((-pi / 2 - a.tw) / seg).round() % 37 + 37) % 37;
                centerTxt = '${kWheel[idx]}';
              }
              final showOverlay = ph == 'result' && res != null;
              return Stack(children: [
                Positioned.fill(
                  child: Container(
                    decoration: const BoxDecoration(
                      gradient: RadialGradient(colors: [Color(0xFF0F6B43), Color(0xFF062B1B)], radius: 0.85),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: CustomPaint(
                    painter: _WheelPainter(
                      tw: a.tw,
                      ballTheta: a.bt,
                      ballR: a.br,
                      zoom: a.zoom,
                      showBall: a.showBall,
                      centerText: centerTxt,
                      centerColor: res != null && (ph == 'result') ? numColor(res).withOpacity(1) : centerCol,
                      resultMode: ph == 'result' && res != null,
                      resultNum: ph == 'result' ? res : null,
                    ),
                  ),
                ),
                if (ph == 'betting')
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 10,
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                        decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(14)),
                        child: Text(tr('Place tes mises', 'Place your bets'), style: const TextStyle(color: _gold, fontWeight: FontWeight.w900, fontSize: 13, letterSpacing: 1)),
                      ),
                    ),
                  ),
                if (ph == 'spin')
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 8,
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                        decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(12)),
                        child: Text(tr('RIEN NE VA PLUS', 'NO MORE BETS'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 12, letterSpacing: 2)),
                      ),
                    ),
                  ),
                if (showOverlay) Positioned.fill(child: _resultOverlay(res)),
              ]);
            },
          ),
        ),
      );
    });
  }

  Widget _resultOverlay(int n) {
    final mine = _display ? null : _s?['mine'];
    final settled = mine is Map && mine['status'] == 'settled';
    final total = mine is Map ? _i(mine['total']) : 0;
    final payout = mine is Map ? _i(mine['payout']) : 0;
    Widget line;
    if (total <= 0) {
      line = _display ? const SizedBox() : Text(tr('Tu n\'as pas misé sur cette manche.', 'You did not bet this round.'), style: const TextStyle(color: Colors.white60, fontSize: 12));
    } else if (!settled) {
      line = Text(tr('Calcul des gains…', 'Calculating winnings…'), style: const TextStyle(color: Colors.white70, fontSize: 13));
    } else if (payout > 0) {
      final net = payout - total;
      line = Text(net >= 0 ? '+${_f(net)}' : tr('Récupéré : ${_f(payout)}', 'Returned: ${_f(payout)}'),
          style: const TextStyle(color: Color(0xFF3DDC84), fontWeight: FontWeight.w900, fontSize: 20));
    } else {
      line = Text('-${_f(total)}', style: const TextStyle(color: Color(0xFFFF6B6B), fontWeight: FontWeight.w900, fontSize: 20));
    }
    return Container(
      color: Colors.black.withOpacity(0.74),
      child: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(tr('LE NUMÉRO GAGNANT EST', 'THE WINNING NUMBER IS'), style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 2)),
          const SizedBox(height: 10),
          Container(
            width: 112,
            height: 112,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: numColor(n), shape: BoxShape.circle, border: Border.all(color: _gold, width: 4), boxShadow: const [BoxShadow(color: _gold, blurRadius: 24)]),
            child: Text('$n', style: const TextStyle(color: Colors.white, fontSize: 54, fontWeight: FontWeight.w900)),
          ),
          const SizedBox(height: 10),
          Text(_describe(n), style: const TextStyle(color: _gold, fontWeight: FontWeight.w900, fontSize: 14)),
          if (_describe2(n).isNotEmpty) Text(_describe2(n), style: const TextStyle(color: Colors.white70, fontSize: 12)),
          const SizedBox(height: 10),
          line,
        ]),
      ),
    );
  }

  // ---------------------------------------------------------------- tapis

  Widget _tableArea() {
    return LayoutBuilder(builder: (context, box) {
      final geo = _Geo(box.maxWidth);
      final ph = _phase();
      final win = ph == 'result' ? _result : null;
      return SizedBox(
        width: box.maxWidth,
        height: geo.totalH,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) {
              final k = geo.hit(d.localPosition);
              if (k != null) _addChip(k);
            },
            child: CustomPaint(
              size: Size(box.maxWidth, geo.totalH),
              painter: _TablePainter(geo: geo, bets: Map<String, int>.from(_local), chipColors: [for (var i = 0; i < _chips.length; i++) _chipColor(i)], chips: _chips, winNum: win),
            ),
          ),
        ),
      );
    });
  }

  Widget _controls() {
    final chips = _chips;
    final ph = _phase();
    final betting = ph == 'betting' && _s?['suspended'] != true;
    final total = _localTotal;
    final dirty = _dirty;
    String label;
    VoidCallback? onTap;
    Color bg = _gold;
    if (!betting) {
      label = ph == 'spin' ? tr('Rien ne va plus…', 'No more bets…') : tr('Prochaine manche…', 'Next round…');
      bg = const Color(0xFF26262E);
    } else if (total == 0 && _confirmed.isEmpty) {
      label = tr('Choisis un jeton et touche le tapis', 'Pick a chip and tap the table');
      bg = const Color(0xFF26262E);
    } else if (dirty) {
      label = total == 0
          ? tr('ANNULER MES MISES', 'CANCEL MY BETS')
          : (StaffRole.cashier ? '${tr('VALIDER ET IMPRIMER', 'CONFIRM & PRINT')} ${_f(total)}' : '${tr('VALIDER', 'CONFIRM')} ${_f(total)}');
      onTap = _submitting ? null : _submit;
    } else {
      label = '${tr('Mises validées', 'Bets placed')} ✓ ${_f(total)}';
      bg = const Color(0xFF2E9E5B);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(
        height: 52,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: chips.length,
          separatorBuilder: (_, __) => const SizedBox(width: 10),
          itemBuilder: (c, i) {
            final sel = i == _sel;
            return GestureDetector(
              onTap: () => setState(() => _sel = i),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                width: sel ? 52 : 44,
                height: sel ? 52 : 44,
                margin: EdgeInsets.only(top: sel ? 0 : 4),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: _chipColor(i),
                  shape: BoxShape.circle,
                  border: Border.all(color: sel ? Colors.white : Colors.white54, width: sel ? 3 : 1.5),
                  boxShadow: sel ? [BoxShadow(color: _chipColor(i), blurRadius: 12)] : null,
                ),
                child: Text(_abbr(chips[i]), style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w900, fontSize: 13)),
              ),
            );
          },
        ),
      ),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: _smallBtn(Icons.undo_rounded, tr('Annuler', 'Undo'), betting && _undo.isNotEmpty ? _undoLast : null)),
        const SizedBox(width: 6),
        Expanded(child: _smallBtn(Icons.delete_outline_rounded, tr('Effacer', 'Clear'), betting && (total > 0 || _confirmed.isNotEmpty) ? _clearAll : null)),
        const SizedBox(width: 6),
        Expanded(child: _smallBtn(Icons.repeat_rounded, tr('Répéter', 'Repeat'), betting && _prevBets.isNotEmpty ? _repeat : null)),
      ]),
      const SizedBox(height: 8),
      SizedBox(
        height: 52,
        child: ElevatedButton(
          onPressed: onTap,
          style: ElevatedButton.styleFrom(
            backgroundColor: bg,
            foregroundColor: bg == _gold ? Colors.black : Colors.white,
            disabledBackgroundColor: bg,
            disabledForegroundColor: bg == _gold ? Colors.black54 : Colors.white70,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          child: Text(label, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14)),
        ),
      ),
      if (total > 0)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text('${tr('Mise totale', 'Total bet')} : ${_f(total)}', style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w700)),
            Text('${tr('Gain maximal', 'Max return')} : ${_f(_maxReturn())}', style: const TextStyle(color: _gold, fontSize: 12, fontWeight: FontWeight.w800)),
          ]),
        ),
    ]);
  }

  Widget _smallBtn(IconData ic, String t, VoidCallback? onTap) => SizedBox(
        height: 40,
        child: OutlinedButton.icon(
          onPressed: onTap,
          icon: Icon(ic, size: 16),
          label: Text(t, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
          style: OutlinedButton.styleFrom(
            foregroundColor: Colors.white,
            disabledForegroundColor: Colors.white24,
            side: BorderSide(color: onTap == null ? Colors.white12 : Colors.white38),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            padding: EdgeInsets.zero,
          ),
        ),
      );

  // ---------------------------------------------------------------- feuilles et vérification

  void _rulesSheet() {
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
            Text(tr('PAIEMENTS DE LA MANCHE EN COURS (gain pour 1 misé)', 'CURRENT ROUND PAYOUTS (win per 1 staked)'),
                style: const TextStyle(color: _gold, fontWeight: FontWeight.w900, fontSize: 13)),
            const SizedBox(height: 6),
            for (final e in [
              [tr('Numéro plein', 'Straight'), 35],
              [tr('Cheval', 'Split'), 17],
              [tr('Transversale', 'Street'), 11],
              [tr('Carré', 'Corner'), 8],
              [tr('Sixain', 'Six line'), 5],
              [tr('Secteur A–F (6 numéros de la roue)', 'Sector A–F (6 wheel numbers)'), 5],
              [tr('Douzaine / Colonne', 'Dozen / Column'), 2],
              [tr('Rouge-Noir, Pair-Impair, Manque-Passe', 'Red-Black, Even-Odd, Low-High'), 1],
            ])
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(children: [
                  Expanded(child: Text('${e[0]}', style: const TextStyle(color: Colors.white, fontSize: 13))),
                  Text('${_oddsTxt(e[1] as int)} : 1', style: const TextStyle(color: _gold, fontWeight: FontWeight.w900, fontSize: 13)),
                ]),
              ),
            const SizedBox(height: 14),
            Text(kRouletteRules, style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.45)),
          ],
        ),
      ),
    );
  }

  void _historySheet() {
    var mode = 0; // 0 résultats, 1 mes mises
    var count = 20;
    Future<Map<String, dynamic>>? mine;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: _panel,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setSt) {
        final hist = (_s?['history'] as List?) ?? const [];
        final shown = hist.take(count).toList();
        var reds = 0, blacks = 0, zeros = 0;
        for (final h in shown) {
          final n = _i((h as Map)['n']);
          if (n == 0) {
            zeros++;
          } else if (kRed.contains(n)) {
            reds++;
          } else {
            blacks++;
          }
        }
        Widget seg(String t, int i) => Expanded(
              child: GestureDetector(
                onTap: () => setSt(() {
                  mode = i;
                  if (i == 1) mine ??= Wallet.rouMyHistory();
                }),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: mode == i ? _gold : _black, borderRadius: BorderRadius.circular(10)),
                  child: Text(t, style: TextStyle(color: mode == i ? Colors.black : Colors.white70, fontWeight: FontWeight.w800, fontSize: 12)),
                ),
              ),
            );
        return SizedBox(
          height: MediaQuery.of(ctx).size.height * 0.7,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(children: [
              Row(children: [seg(tr('Résultats', 'Results'), 0), const SizedBox(width: 8), seg(tr('Mes mises', 'My bets'), 1)]),
              const SizedBox(height: 12),
              if (mode == 0) ...[
                Row(children: [
                  for (final c in [10, 20, 50, 100])
                    Expanded(
                      child: GestureDetector(
                        onTap: () => setSt(() => count = c),
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 3),
                          padding: const EdgeInsets.symmetric(vertical: 7),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            border: Border.all(color: count == c ? _gold : Colors.white24),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text('$c', style: TextStyle(color: count == c ? _gold : Colors.white70, fontWeight: FontWeight.w800)),
                        ),
                      ),
                    ),
                ]),
                const SizedBox(height: 8),
                Text('${tr('Rouge', 'Red')} $reds · ${tr('Noir', 'Black')} $blacks · ${tr('Zéro', 'Zero')} $zeros', style: const TextStyle(color: Colors.white60, fontSize: 12)),
                const SizedBox(height: 10),
                Expanded(
                  child: SingleChildScrollView(
                    child: Wrap(spacing: 6, runSpacing: 6, children: [
                      for (final h in shown)
                        GestureDetector(
                          onTap: () => _verify(_i((h as Map)['no'])),
                          child: Container(
                            width: 36,
                            height: 36,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(color: numColor(_i((h as Map)['n'])), shape: BoxShape.circle, border: Border.all(color: Colors.white24)),
                            child: Text('${(h)['n']}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13)),
                          ),
                        ),
                    ]),
                  ),
                ),
              ] else
                Expanded(
                  child: FutureBuilder<Map<String, dynamic>>(
                    future: mine,
                    builder: (c, snap) {
                      if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator(color: _gold));
                      if (snap.hasError) return Text(Wallet.errorText(snap.error!), style: const TextStyle(color: Colors.white70));
                      final items = (snap.data!['items'] as List?) ?? const [];
                      if (items.isEmpty) return Text(tr('Aucune manche jouée.', 'No rounds played.'), style: const TextStyle(color: Colors.white54));
                      return ListView(children: [
                        for (final it in items)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 5),
                            child: Row(children: [
                              Text('#${(it as Map)['no']}', style: const TextStyle(color: Colors.white54, fontSize: 12)),
                              const SizedBox(width: 10),
                              Container(
                                width: 26,
                                height: 26,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(color: numColor(_i(it['result'])), shape: BoxShape.circle),
                                child: Text('${it['result']}', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
                              ),
                              const SizedBox(width: 10),
                              Expanded(child: Text(_f(_i(it['total'])), style: const TextStyle(color: Colors.white70, fontSize: 12))),
                              Text(
                                _i(it['payout']) > 0 ? '+${_f(_i(it['payout']) - _i(it['total']))}' : '-${_f(_i(it['total']))}',
                                style: TextStyle(color: _i(it['payout']) > _i(it['total']) ? const Color(0xFF3DDC84) : (_i(it['payout']) == _i(it['total']) ? Colors.white70 : const Color(0xFFFF6B6B)), fontWeight: FontWeight.w800, fontSize: 12),
                              ),
                            ]),
                          ),
                      ]);
                    },
                  ),
                ),
            ]),
          ),
        );
      }),
    );
  }

  /// Espace caissière : impression des résultats et contrôle des tickets clients de la session.
  void _cashierSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: _panel,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.8,
        builder: (c, sc) => ListView(
          controller: sc,
          padding: const EdgeInsets.all(16),
          children: [
            Text(tr('ESPACE CAISSIÈRE', 'CASHIER'), style: const TextStyle(color: _gold, fontWeight: FontWeight.w900, fontSize: 15)),
            const SizedBox(height: 10),
            ElevatedButton.icon(
              onPressed: () async {
                final h = ((_s?['history'] as List?) ?? const []).take(20).map((x) => Map<String, dynamic>.from(x as Map)).toList();
                final ok = await RouletteTickets.printResults(h);
                if (mounted) _say(ok ? tr('Résultats imprimés ✓', 'Results printed ✓') : tr('Impression impossible : installe RawBT.', 'Cannot print: install RawBT.'), ok ? const Color(0xFF2E9E5B) : const Color(0xFFE5484D));
              },
              icon: const Icon(Icons.print),
              label: Text(tr('Imprimer les 20 derniers résultats', 'Print last 20 results')),
              style: ElevatedButton.styleFrom(backgroundColor: _gold, foregroundColor: Colors.black),
            ),
            const SizedBox(height: 16),
            _ScreenCodePanel(),
            const SizedBox(height: 16),
            Text(tr('TICKETS CLIENTS (cette session)', 'CUSTOMER TICKETS (this session)'), style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w800, fontSize: 12)),
            const SizedBox(height: 6),
            if (CashierTickets.items.isEmpty)
              Text(tr('Aucun ticket émis depuis l\'ouverture de l\'appli.', 'No ticket issued since the app was opened.'), style: const TextStyle(color: Colors.white54, fontSize: 12)),
            for (final t in CashierTickets.items.take(40))
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text('#${t['ref']} · ${tr('manche', 'round')} ${t['no']}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                subtitle: Text(_f(_i(t['total'])), style: const TextStyle(color: Colors.white60, fontSize: 12)),
                trailing: Wrap(spacing: 4, children: [
                  IconButton(icon: const Icon(Icons.print, color: Colors.white70), onPressed: () => RouletteTickets.printBet(t, copy: true)),
                  TextButton(onPressed: () => _checkTicket(t), child: Text(tr('Contrôler', 'Check'), style: const TextStyle(color: _gold))),
                ]),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _checkTicket(Map<String, dynamic> t) async {
    try {
      final r = await Wallet.rouTicketCheck('${t['roundId']}', [for (final b in (t['bets'] as List)) <String, dynamic>{'k': (b as Map)['k'], 'stake': b['stake']}]);
      if (!mounted) return;
      if (r['done'] != true) {
        _say(tr('Manche pas encore terminée.', 'Round not finished yet.'), _gold);
        return;
      }
      final res = _i(r['result']);
      final pay = _i(r['payout']);
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: _panel,
          title: Text('${tr('Ticket', 'Ticket')} #${t['ref']}', style: const TextStyle(color: _gold, fontWeight: FontWeight.w900)),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 70,
              height: 70,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: numColor(res), shape: BoxShape.circle, border: Border.all(color: _gold, width: 3)),
              child: Text('$res', style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900)),
            ),
            const SizedBox(height: 12),
            Text(pay > 0 ? '${tr('GAGNANT — à payer', 'WINNER — pay')} ${_f(pay)}' : tr('PERDU', 'LOST'),
                textAlign: TextAlign.center, style: TextStyle(color: pay > 0 ? const Color(0xFF3DDC84) : const Color(0xFFFF6B6B), fontWeight: FontWeight.w900, fontSize: 18)),
          ]),
          actions: [
            TextButton(onPressed: () => RouletteTickets.printPay(t, res, pay), child: Text(tr('Imprimer', 'Print'))),
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Fermer', 'Close'))),
          ],
        ),
      );
    } catch (e) {
      if (mounted) _say(Wallet.errorText(e), const Color(0xFFE5484D));
    }
  }

  void _verify(int no) {
    final id = 'ro_${no.toString().padLeft(8, '0')}';
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _panel,
        title: Text('${tr('Manche', 'Round')} #$no', style: const TextStyle(color: _gold, fontWeight: FontWeight.w900)),
        content: FutureBuilder<Map<String, dynamic>>(
          future: Wallet.rouVerify(id),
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
                row(tr('Numéro gagnant', 'Winning number'), '${v['result']}'),
                row(tr('Empreinte publiée avant la manche (SHA-256 de la graine)', 'Commitment published before the round'), '${v['commit']}'),
                row(tr('Graine serveur (révélée)', 'Server seed (revealed)'), '${v['serverSeed']}'),
                row(tr('Graine publique', 'Public seed'), '${v['publicSeed']}'),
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

// -------------------------------------------------------------------- peintres

class _WheelPainter extends CustomPainter {
  _WheelPainter({
    required this.tw,
    required this.ballTheta,
    required this.ballR,
    required this.zoom,
    required this.showBall,
    required this.centerText,
    required this.centerColor,
    required this.resultMode,
    required this.resultNum,
  });

  static const List<Color> _secCol = [Color(0xFF6A1B9A), Color(0xFF00838F), Color(0xFFEF6C00), Color(0xFF2E7D32), Color(0xFFAD1457), Color(0xFF1565C0)];

  final double tw;
  final double ballTheta;
  final double ballR;
  final double zoom;
  final bool showBall;
  final String centerText;
  final Color centerColor;
  final bool resultMode;
  final int? resultNum;

  static final Map<String, TextPainter> _tp = {};

  static TextPainter _text(String t, double size, Color c, {FontWeight w = FontWeight.w800}) {
    final key = '$t@${size.round()}@${c.value}@${w.index}';
    return _tp.putIfAbsent(key, () {
      final p = TextPainter(
        text: TextSpan(text: t, style: TextStyle(color: c, fontSize: size, fontWeight: w)),
        textDirection: TextDirection.ltr,
      )..layout();
      if (_tp.length > 400) _tp.clear();
      return p;
    });
  }

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2 + size.height * 0.02;
    final R = size.width * 0.46;
    const seg = 2 * pi / 37;
    final center = Offset(cx, cy);
    final pointer = Offset(cx, cy - R);

    canvas.save();
    // zoom : la caméra se rapproche de l'aiguille (le haut de la roue), comme sur un vrai plateau filmé
    canvas.translate(pointer.dx, pointer.dy);
    canvas.scale(zoom);
    canvas.translate(-pointer.dx, -pointer.dy);

    // bords dorés et piste de la bille
    canvas.drawCircle(center, R * 1.02, Paint()..color = Colors.black.withOpacity(0.55));
    canvas.drawCircle(
      center,
      R,
      Paint()
        ..shader = const SweepGradient(colors: [Color(0xFFFFE08A), Color(0xFFB8860B), Color(0xFFFFE08A), Color(0xFFB8860B), Color(0xFFFFE08A)]).createShader(Rect.fromCircle(center: center, radius: R)),
    );
    canvas.drawCircle(center, R * 0.93, Paint()..color = const Color(0xFF2A1A0E));
    canvas.drawCircle(center, R * 0.80, Paint()..color = const Color(0xFF1A110A));

    // secteurs A–F sur l'anneau extérieur
    final ring = Rect.fromCircle(center: center, radius: R * 0.865);
    for (var k = 1; k <= 6; k++) {
      final a0 = tw + (1 + 6 * (k - 1)) * seg - seg / 2;
      final win = resultMode && resultNum != null && sectorOf(resultNum!) == k;
      canvas.drawArc(
        ring,
        a0,
        6 * seg,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = R * 0.115
          ..color = win ? _gold : _secCol[k - 1].withOpacity(0.85),
      );
      final am = a0 + 3 * seg;
      final lp = Offset(cx + cos(am) * R * 0.865, cy + sin(am) * R * 0.865);
      final lt = _text(kSecL[k - 1], R * 0.1, win ? Colors.black : Colors.white, w: FontWeight.w900);
      canvas.save();
      canvas.translate(lp.dx, lp.dy);
      canvas.rotate(am + pi / 2);
      lt.paint(canvas, Offset(-lt.width / 2, -lt.height / 2));
      canvas.restore();
      canvas.drawLine(
        center + Offset(cos(a0), sin(a0)) * (R * 0.80),
        center + Offset(cos(a0), sin(a0)) * (R * 0.93),
        Paint()
          ..color = Colors.white
          ..strokeWidth = R * 0.012,
      );
    }
    // alvéoles
    final outer = Rect.fromCircle(center: center, radius: R * 0.80);
    final inner = Rect.fromCircle(center: center, radius: R * 0.58);
    for (var i = 0; i < 37; i++) {
      final n = kWheel[i];
      final a0 = tw + i * seg - seg / 2;
      final path = Path()
        ..arcTo(outer, a0, seg, true)
        ..arcTo(inner, a0 + seg, -seg, false)
        ..close();
      canvas.drawPath(path, Paint()..color = numColor(n));
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = max(0.6, R * 0.006)
          ..color = const Color(0xFFD9B34A),
      );
      if (resultMode && resultNum == n) {
        canvas.drawPath(path, Paint()..color = _gold.withOpacity(0.35));
      }
      final ang = tw + i * seg;
      final pos = Offset(cx + cos(ang) * R * 0.69, cy + sin(ang) * R * 0.69);
      final tp = _text('$n', R * 0.085, Colors.white);
      canvas.save();
      canvas.translate(pos.dx, pos.dy);
      canvas.rotate(ang + pi / 2);
      tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
      canvas.restore();
    }
    // cône central
    canvas.drawCircle(
      center,
      R * 0.58,
      Paint()
        ..shader = const RadialGradient(colors: [Color(0xFF3A3A44), Color(0xFF111115)]).createShader(Rect.fromCircle(center: center, radius: R * 0.58)),
    );
    final spoke = Paint()
      ..color = _gold.withOpacity(0.7)
      ..strokeWidth = R * 0.018
      ..strokeCap = StrokeCap.round;
    for (var k = 0; k < 8; k++) {
      final a = tw * 0.5 + k * pi / 4;
      canvas.drawLine(center + Offset(cos(a), sin(a)) * (R * 0.34), center + Offset(cos(a), sin(a)) * (R * 0.56), spoke);
    }
    // moyeu et texte central
    canvas.drawCircle(center, R * 0.34, Paint()..color = const Color(0xFF0B0B10));
    canvas.drawCircle(
      center,
      R * 0.34,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = R * 0.03
        ..color = _gold,
    );
    final fs = centerText.length > 2 ? R * 0.22 : R * 0.34;
    final ct = _text(centerText, fs, centerColor, w: FontWeight.w900);
    ct.paint(canvas, Offset(cx - ct.width / 2, cy - ct.height / 2));

    // bille
    if (showBall) {
      final bp = Offset(cx + cos(ballTheta) * R * ballR, cy + sin(ballTheta) * R * ballR);
      canvas.drawCircle(bp + Offset(R * 0.012, R * 0.014), R * 0.042, Paint()..color = Colors.black54);
      canvas.drawCircle(
        bp,
        R * 0.04,
        Paint()
          ..shader = const RadialGradient(center: Alignment(-0.4, -0.4), colors: [Colors.white, Color(0xFFBFC5D2)]).createShader(Rect.fromCircle(center: bp, radius: R * 0.04)),
      );
    }

    // aiguille fixe en haut
    final tri = Path()
      ..moveTo(pointer.dx - R * 0.055, pointer.dy - R * 0.045)
      ..lineTo(pointer.dx + R * 0.055, pointer.dy - R * 0.045)
      ..lineTo(pointer.dx, pointer.dy + R * 0.11)
      ..close();
    canvas.drawPath(tri, Paint()..color = const Color(0xFFFFE08A));
    canvas.drawPath(
      tri,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = R * 0.012
        ..color = const Color(0xFF6B4A06),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _WheelPainter old) => true;
}

class _TablePainter extends CustomPainter {
  _TablePainter({required this.geo, required this.bets, required this.chipColors, required this.chips, required this.winNum});

  final _Geo geo;
  final Map<String, int> bets;
  final List<Color> chipColors;
  final List<int> chips;
  final int? winNum;

  static final Map<String, TextPainter> _tp = {};

  static TextPainter _text(String t, double size, Color c, {FontWeight w = FontWeight.w800}) {
    final key = '$t@${size.round()}@${c.value}@${w.index}';
    return _tp.putIfAbsent(key, () {
      final p = TextPainter(
        text: TextSpan(text: t, style: TextStyle(color: c, fontSize: size, fontWeight: w)),
        textDirection: TextDirection.ltr,
      )..layout();
      if (_tp.length > 300) _tp.clear();
      return p;
    });
  }

  void _cell(Canvas c, Rect r, Color fill, String label, {double fs = 14, bool win = false}) {
    c.drawRect(r.deflate(0.5), Paint()..color = fill);
    c.drawRect(
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = Colors.white.withOpacity(0.55),
    );
    if (label.isNotEmpty) {
      final tp = _text(label, fs, Colors.white);
      tp.paint(c, Offset(r.center.dx - tp.width / 2, r.center.dy - tp.height / 2));
    }
    if (win) {
      c.drawRect(
        r.deflate(2),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = _gold,
      );
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = _felt);
    final g = geo;
    final w = winNum;
    final winKeys = <String>{};
    if (w != null) {
      for (final k in ['red', 'black', 'odd', 'even', 'low', 'high']) {
        final cv = _cover(k);
        if (cv != null && cv.nums.contains(w)) winKeys.add(k);
      }
      if (w > 0) {
        winKeys.add('dz:${(w - 1) ~/ 12 + 1}');
        winKeys.add('col:${w % 3 == 0 ? 3 : w % 3}');
      }
    }
    // zéro
    _cell(canvas, g.zeroRect(), _grn, '0', fs: 18, win: w == 0);
    // numéros
    for (var n = 1; n <= 36; n++) {
      _cell(canvas, g.numRect(n), numColor(n), '$n', fs: 15, win: w == n);
    }
    // douzaines
    final dzLabels = ['1-12', '13-24', '25-36'];
    for (var k = 1; k <= 3; k++) {
      final r = g.dzRect(k);
      _cell(canvas, r, _feltDark, '', win: winKeys.contains('dz:$k'));
      canvas.save();
      canvas.translate(r.center.dx, r.center.dy);
      canvas.rotate(-pi / 2);
      final tp = _text(dzLabels[k - 1], 14, Colors.white);
      tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
      canvas.restore();
    }
    // 2 pour 1
    for (var k = 1; k <= 3; k++) {
      _cell(canvas, g.colRect(k), _feltDark, '2 : 1', fs: 12, win: winKeys.contains('col:$k'));
    }
    // extérieurs
    final labels = {'low': '1-18', 'even': tr('PAIR', 'EVEN'), 'red': tr('ROUGE', 'RED'), 'black': tr('NOIR', 'BLACK'), 'odd': tr('IMPAIR', 'ODD'), 'high': '19-36'};
    for (final k in _Geo.outKeys) {
      final fill = k == 'red' ? _red : (k == 'black' ? _blk : _feltDark);
      _cell(canvas, g.outRect(k), fill, labels[k]!, fs: 13, win: winKeys.contains(k));
    }
    // secteurs A–F (6 numéros voisins sur la roue, 6 pour 1)
    for (var k = 1; k <= 6; k++) {
      _cell(canvas, g.secRect(k), const Color(0xFF3B2A06), kSecL[k - 1], fs: 15, win: w != null && sectorOf(w) == k);
    }
    // jetons
    final order = bets.keys.toList();
    for (final k in order) {
      final amt = bets[k] ?? 0;
      if (amt <= 0) continue;
      final p = g.anchor(k);
      // couleur du plus gros jeton qui rentre dans le montant
      var ci = 0;
      for (var i = 0; i < chips.length; i++) {
        if (chips[i] <= amt) ci = i;
      }
      final col = chipColors.isEmpty ? _gold : chipColors[ci % chipColors.length];
      canvas.drawCircle(p + const Offset(1, 2), 12.5, Paint()..color = Colors.black54);
      canvas.drawCircle(p, 12, Paint()..color = col);
      canvas.drawCircle(
        p,
        12,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Colors.white,
      );
      canvas.drawCircle(
        p,
        8,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = Colors.black26,
      );
      final tp = _text(_abbr(amt), amt >= 10000 ? 8.5 : 10, Colors.black, w: FontWeight.w900);
      tp.paint(canvas, Offset(p.dx - tp.width / 2, p.dy - tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(covariant _TablePainter old) => true;
}


/// Caissière : code d'activation de l'écran « salle de jeux » relié à sa caisse.
class _ScreenCodePanel extends StatefulWidget {
  @override
  State<_ScreenCodePanel> createState() => _ScreenCodePanelState();
}

class _ScreenCodePanelState extends State<_ScreenCodePanel> {
  String? _code;
  String? _err;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _run(const {});
  }

  Future<void> _run(Map<String, bool> o) async {
    setState(() => _busy = true);
    try {
      final r = await Wallet.rouScreenCode(renew: o['renew'] == true, revoke: o['revoke'] == true);
      if (mounted) setState(() {
        _code = '${r['code'] ?? ''}';
        _err = null;
      });
    } catch (e) {
      if (mounted) setState(() => _err = Wallet.errorText(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  String get _link {
    // L'appli est publiée sous /jouer/ (le site katikagames.com à la racine est la vitrine).
    try {
      var path = Uri.base.path;
      if (!path.endsWith('/')) path = path.substring(0, path.lastIndexOf('/') + 1);
      if (!path.contains('/jouer/')) path = '/jouer/';
      return '${Uri.base.origin}$path?ecran=$_code';
    } catch (_) {
      return 'https://katikagames.com/jouer/?ecran=$_code';
    }
  }

  @override
  Widget build(BuildContext context) {
    final has = _code != null && _code!.isNotEmpty;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: _black, borderRadius: BorderRadius.circular(12), border: Border.all(color: _gold2)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr('ÉCRAN DE SALLE DE JEUX (TV / écran)', 'GAME ROOM SCREEN (TV)'), style: const TextStyle(color: _gold, fontWeight: FontWeight.w900, fontSize: 12)),
        const SizedBox(height: 6),
        if (_err != null) Text(_err!, style: const TextStyle(color: Color(0xFFFF6B6B))),
        if (has) ...[
          Center(child: Text(_code!, style: const TextStyle(color: Colors.white, fontSize: 34, letterSpacing: 8, fontWeight: FontWeight.w900))),
          const SizedBox(height: 4),
          SelectableText(_link, style: const TextStyle(color: Colors.white60, fontSize: 11)),
          const SizedBox(height: 4),
          Text(tr('Sur l\'écran : ouvre ce lien (ou le site avec ?ecran puis saisis le code). Seule la roue s\'affiche, avec les tickets et mises de ta caisse.',
              'On the screen: open this link (or the site with ?ecran then enter the code). Only the wheel is shown, with your till\'s tickets and bets.'),
              style: const TextStyle(color: Colors.white54, fontSize: 11)),
        ] else if (!_busy && _err == null)
          Text(tr('Aucun écran activé.', 'No screen activated.'), style: const TextStyle(color: Colors.white54)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, children: [
          if (has)
            OutlinedButton.icon(
              onPressed: () => Clipboard.setData(ClipboardData(text: _link)),
              icon: const Icon(Icons.copy, size: 16),
              label: Text(tr('Copier le lien', 'Copy link')),
              style: OutlinedButton.styleFrom(foregroundColor: Colors.white),
            ),
          OutlinedButton(
            onPressed: _busy ? null : () => _run({'renew': true}),
            style: OutlinedButton.styleFrom(foregroundColor: _gold),
            child: Text(has ? tr('Nouveau code', 'New code') : tr('Activer un écran', 'Activate a screen')),
          ),
          if (has)
            OutlinedButton(
              onPressed: _busy ? null : () => _run({'revoke': true}),
              style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFFFF6B6B)),
              child: Text(tr('Désactiver', 'Deactivate')),
            ),
        ]),
      ]),
    );
  }
}
