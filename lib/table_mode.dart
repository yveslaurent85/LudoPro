import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';

import 'accounts.dart';
import 'lang.dart' show tr;
import 'main.dart' show firebaseReady;
import 'table_menu.dart';

// ======================================================================
// Table Prestige : le présentiel sur tablette ou téléphone.
// Les places sont sur les côtés (Rouge et Bleu à gauche, Vert et Jaune à
// droite en paysage ; 2 en haut et 2 en bas en portrait). Chaque joueur se
// connecte devant sa place, voit son solde (masquable), recharge, retire,
// et propose une partie. Les autres la valident ou la refusent.
// ======================================================================

const Color _navy = Color(0xFF0B2A7A);
const Color _gold = Color(0xFFFFC21A);
const Color _orange = Color(0xFFFF8A00);
const Color _cream = Color(0xFFFFF3DA);
const Color _dark = Color(0xFF05091F);

const List<Color> _colors = [Color(0xFFE53935), Color(0xFF22B14C), Color(0xFFFFC21A), Color(0xFF1F5BFF), Color(0xFFFF7A00)];
const List<String> _labels = ['Rouge', 'Vert', 'Jaune', 'Bleu', 'Orange'];

/// Un jeu proposé au centre de la table.
class TableGame {
  const TableGame({required this.title, required this.sub, required this.icon, required this.color, required this.builder, this.isLudo = false});

  final String title;
  final String sub;
  final IconData icon;
  final Color color;
  final bool isLudo;

  /// Ouvre le jeu (sauf le Ludo de la table, qui passe par les propositions).
  final Widget Function(BuildContext context, Map<int, PlayerAccount> accounts) builder;
}

/// Réglages d'une partie de Ludo acceptée par la table.
class TableLudoConfig {
  const TableLudoConfig({
    required this.players,
    required this.stake,
    required this.quick,
    required this.capForced,
    required this.cash,
    required this.cashAmount,
  });

  final int players;
  final int stake;
  final bool quick; // pions déjà sortis
  final bool capForced;
  final bool cash; // captures payantes
  final int cashAmount;
}

class _Prop {
  _Prop(this.by, this.cfg) : validated = {by};
  final int by;
  final TableLudoConfig cfg;
  final Set<int> validated;
  int left = 30;
}

class TablePage extends StatefulWidget {
  const TablePage({super.key, required this.games, required this.ludoBuilder});

  final List<TableGame> games;

  /// Lance le Ludo de la table avec les joueurs connectés et les réglages acceptés.
  final Widget Function(BuildContext context, Map<int, PlayerAccount> accounts, TableLudoConfig cfg) ludoBuilder;

  @override
  State<TablePage> createState() => _TablePageState();
}

class _TablePageState extends State<TablePage> {
  final Map<int, PlayerAccount> accounts = {};
  final Set<int> _shown = {}; // soldes affichés (sinon masqués)
  bool _ludo = false; // le centre montre le plateau de Ludo
  int? _composing; // place qui prépare une proposition
  _Prop? _prop;
  bool _starting = false;
  Timer? _timer;

  // brouillon de proposition
  int _stake = 500;
  bool _quick = false;
  bool _capForced = true;
  bool _cash = false;
  int _cashAmt = Wallet.minCapture;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      final p = _prop;
      if (p == null || _starting || !mounted) return;
      setState(() => p.left--);
      if (p.left <= 0) {
        setState(() => _prop = null);
        _toast(tr('La proposition a expiré.', 'The proposal expired.'));
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _toast(String s) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  }

  /// Le Ludo se joue à 4 au maximum : la 5e place (Orange) n'y compte pas.
  Map<int, PlayerAccount> get _ludoAcc => {for (final e in accounts.entries) if (e.key < 4) e.key: e.value};

  String _name(int c) => accounts[c]?.name ?? _labels[c];

  // ----- places -----

  Future<void> _connect(int c) async {
    final acc = await showPlayerLogin(context, colorName: _labels[c], color: _colors[c]);
    if (acc == null || !mounted) return;
    if (accounts.entries.any((e) => e.key != c && e.value.uid == acc.uid)) {
      _toast(tr('Ce compte est déjà à la table.', 'This account is already at the table.'));
      return;
    }
    setState(() {
      accounts[c] = acc;
      _prop = null; // le nombre de joueurs change : on repart de zéro
    });
  }

  void _logout(int c) => setState(() {
        accounts.remove(c);
        _prop = null;
        if (_composing == c) _composing = null;
      });

  void _menu(int c, bool flip) {
    final acc = accounts[c];
    if (acc == null) return;
    showSeatMenu(
      context,
      acc: acc,
      seatName: tr('Place ${_labels[c]}', 'Seat ${_labels[c]}'),
      color: _colors[c],
      flip: flip,
      onBalance: (b) {
        if (!mounted) return;
        setState(() => accounts[c] = PlayerAccount(uid: acc.uid, name: acc.name, email: acc.email, balance: b, idToken: acc.idToken));
      },
    );
  }

  // ----- propositions -----

  String? _seatsProblem() {
    final n = _ludoAcc.length;
    if (n < 2) return tr('Il faut au moins 2 joueurs connectés.', 'At least 2 signed-in players are needed.');
    final need = n == 2 ? {0, 2} : (n == 3 ? {0, 1, 2} : {0, 1, 2, 3});
    if (!setEquals(_ludoAcc.keys.toSet(), need)) {
      final names = need.map((c) => _labels[c]).join(', ');
      return tr('À $n joueurs, les places en jeu sont : $names.', 'With $n players the seats in play are: $names.');
    }
    return null;
  }

  void _openCompose(int c) {
    final pb = _seatsProblem();
    if (pb != null) {
      _toast(pb);
      return;
    }
    setState(() {
      _composing = c;
      final bal = accounts[c]!.balance;
      if (_stake > bal) {
        _stake = Wallet.stakes.lastWhere((s) => s <= bal, orElse: () => Wallet.minStake);
      }
    });
  }

  void _propose(int c) {
    final pb = _seatsProblem();
    if (pb != null) {
      _toast(pb);
      return;
    }
    if (firebaseReady) {
      for (final e in _ludoAcc.entries) {
        if (e.value.balance < _stake) {
          _toast(tr('${e.value.name} n\'a pas assez pour une mise de ${Wallet.format(_stake)}.', '${e.value.name} cannot afford ${Wallet.format(_stake)}.'));
          return;
        }
      }
    }
    final cfg = TableLudoConfig(
      players: _ludoAcc.length,
      stake: firebaseReady ? _stake : 0,
      quick: _quick,
      capForced: _capForced,
      cash: _cash,
      cashAmount: _cashAmt,
    );
    setState(() {
      _composing = null;
      _prop = _Prop(c, cfg);
    });
    _checkAll();
  }

  void _validate(int c) {
    final p = _prop;
    if (p == null) return;
    setState(() => p.validated.add(c));
    _checkAll();
  }

  void _refuse(int c) {
    setState(() => _prop = null);
    _toast(tr('${_name(c)} a refusé la proposition.', '${_name(c)} declined the proposal.'));
  }

  void _checkAll() {
    final p = _prop;
    if (p == null || p.validated.length < _ludoAcc.length) return;
    _launch(p.cfg);
  }

  Future<void> _launch(TableLudoConfig cfg) async {
    setState(() => _starting = true);
    await Future<void>.delayed(const Duration(milliseconds: 2200));
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (ctx) => widget.ludoBuilder(ctx, Map<int, PlayerAccount>.from(_ludoAcc), cfg)));
    if (!mounted) return;
    // Soldes à jour : le compte principal est relu ; les invités se reconnectent.
    final me = FirebaseAuth.instance.currentUser;
    final keep = <int, PlayerAccount>{};
    for (final e in accounts.entries) {
      if (me != null && e.value.uid == me.uid) {
        int bal = e.value.balance;
        try {
          final d = await FirebaseFirestore.instance.collection('users').doc(me.uid).get();
          bal = (d.data()?['balance'] as num?)?.toInt() ?? bal;
        } catch (_) {}
        keep[e.key] = PlayerAccount(uid: e.value.uid, name: e.value.name, email: e.value.email, balance: bal, idToken: e.value.idToken);
      }
    }
    if (!mounted) return;
    setState(() {
      accounts
        ..clear()
        ..addAll(keep);
      _prop = null;
      _starting = false;
    });
    if (accounts.length < 1 || keep.isEmpty) _toast(tr('Reconnectez-vous à vos places pour actualiser vos soldes.', 'Sign in again at your seats to refresh your balances.'));
  }

  // ----- règles -----

  void _rules(int turns) {
    showDialog<void>(
      context: context,
      builder: (ctx) {
        final sz = MediaQuery.of(ctx).size;
        final box = SizedBox(
          width: (turns.isOdd ? sz.height : sz.width) - 24,
          height: (turns.isOdd ? sz.width : sz.height) * 0.82,
          child: _RulesCard(onClose: () => Navigator.of(ctx).pop()),
        );
        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: EdgeInsets.zero,
          child: RotatedBox(quarterTurns: turns, child: box),
        );
      },
    );
  }

  // ----- dessin d'une place -----

  Widget _pill(String label, VoidCallback? f, {bool primary = false, IconData? icon}) {
    return SizedBox(
      height: 32,
      child: primary
          ? ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: _orange, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 12), shape: const StadiumBorder()),
              onPressed: f,
              icon: icon != null ? Icon(icon, size: 16) : const SizedBox.shrink(),
              label: Text(label, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5)),
            )
          : ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: _cream, foregroundColor: const Color(0xFF7A3B00), padding: const EdgeInsets.symmetric(horizontal: 12), shape: const StadiumBorder()),
              onPressed: f,
              child: Text(label, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12)),
            ),
    );
  }

  Widget _round(IconData i, VoidCallback f) => GestureDetector(
        onTap: f,
        child: Container(
          width: 32,
          height: 32,
          decoration: const BoxDecoration(shape: BoxShape.circle, color: _orange),
          child: Icon(i, color: Colors.white, size: 18),
        ),
      );

  Widget _seatBody(int c, int turns) {
    final acc = accounts[c];
    final col = _colors[c];
    final flip = turns == 2 || turns == 3; // pour la boîte du menu (haut / droite)
    Widget head = Row(mainAxisSize: MainAxisSize.min, children: [
      _round(Icons.menu, () => setState(() {
            if (_starting) return;
            _ludo = false;
            _prop = null;
            _composing = null;
          })),
      const SizedBox(width: 8),
      _round(Icons.help_outline, () => _rules(turns)),
    ]);
    if (acc == null) {
      return Column(mainAxisSize: MainAxisSize.min, children: [
        Row(mainAxisSize: MainAxisSize.min, children: [
          CircleAvatar(radius: 20, backgroundColor: col, child: const Icon(Icons.person_outline, color: Colors.white)),
          const SizedBox(width: 10),
          Text(tr('PLACE ${_labels[c].toUpperCase()}', 'SEAT ${_labels[c].toUpperCase()}'), style: TextStyle(color: col, fontWeight: FontWeight.w900, fontSize: 15, letterSpacing: 1)),
        ]),
        const SizedBox(height: 8),
        _pill(tr('Se connecter', 'Sign in'), () => _connect(c), primary: true, icon: Icons.login),
        const SizedBox(height: 8),
        head,
      ]);
    }
    final p = _prop;
    final masked = !_shown.contains(c);
    final info = Row(mainAxisSize: MainAxisSize.min, children: [
      CircleAvatar(radius: 20, backgroundColor: col, child: const Icon(Icons.person, color: Colors.white)),
      const SizedBox(width: 8),
      Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(acc.name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 14)),
        Row(mainAxisSize: MainAxisSize.min, children: [
          Text(masked ? '••••• F' : Wallet.format(acc.balance), style: const TextStyle(color: _gold, fontWeight: FontWeight.w800, fontSize: 12.5)),
          const SizedBox(width: 4),
          GestureDetector(
            onTap: () => setState(() => masked ? _shown.add(c) : _shown.remove(c)),
            child: Icon(masked ? Icons.visibility_off : Icons.visibility, color: Colors.white54, size: 16),
          ),
        ]),
      ]),
    ]);

    Widget body;
    if (_composing == c) {
      body = _composePanel(c);
    } else if (p != null && p.by == c) {
      body = _myProposal(p);
    } else if (p != null && c < 4) {
      body = _otherProposal(c, p);
    } else {
      body = Column(mainAxisSize: MainAxisSize.min, children: [
        if (_ludo) _pill(tr('Proposer une partie', 'Propose a game'), _starting ? null : () => _openCompose(c), primary: true, icon: Icons.sports_esports),
        if (_ludo) const SizedBox(height: 6),
        Row(mainAxisSize: MainAxisSize.min, children: [
          _pill(tr('Recharger', 'Deposit'), () => _menu(c, flip)),
          const SizedBox(width: 6),
          _pill(tr('Retirer', 'Withdraw'), () => _menu(c, flip)),
        ]),
        const SizedBox(height: 4),
        GestureDetector(
          onTap: () => _logout(c),
          child: Text(tr('Se déconnecter', 'Sign out'), style: const TextStyle(color: Colors.white60, fontSize: 11.5, decoration: TextDecoration.underline)),
        ),
      ]);
    }
    return Column(mainAxisSize: MainAxisSize.min, children: [head, const SizedBox(height: 8), info, const SizedBox(height: 8), body]);
  }

  Widget _box(Widget child) => Container(
        width: 250,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: _cream, borderRadius: BorderRadius.circular(16), boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 8)]),
        child: child,
      );

  Widget _composePanel(int c) {
    final bal = accounts[c]!.balance;
    const brown = Color(0xFF7A3B00);
    Widget chip(int s) {
      final ok = !firebaseReady || s <= bal;
      final sel = _stake == s;
      return GestureDetector(
        onTap: ok ? () => setState(() => _stake = s) : null,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            color: sel ? _orange : (ok ? Colors.white : Colors.black12),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: sel ? _orange : Colors.black12),
          ),
          child: Text('$s', style: TextStyle(color: sel ? Colors.white : (ok ? brown : Colors.black38), fontWeight: FontWeight.w900, fontSize: 12)),
        ),
      );
    }

    Widget opt(String label, bool v, ValueChanged<bool> f) => GestureDetector(
          onTap: () => setState(() => f(!v)),
          child: Container(
            margin: const EdgeInsets.only(top: 5),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(color: v ? const Color(0xFFFFE0B0) : Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: v ? _orange : Colors.black12, width: 1.5)),
            child: Row(children: [
              Icon(v ? Icons.check_circle : Icons.circle_outlined, size: 16, color: v ? _orange : Colors.black38),
              const SizedBox(width: 6),
              Expanded(child: Text(label, style: const TextStyle(color: brown, fontWeight: FontWeight.w800, fontSize: 12))),
            ]),
          ),
        );

    return _box(Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text(tr('Mise par joueur', 'Stake per player'), style: const TextStyle(color: brown, fontWeight: FontWeight.w900, fontSize: 14))),
        GestureDetector(onTap: () => setState(() => _composing = null), child: const Icon(Icons.close, size: 18, color: brown)),
      ]),
      const SizedBox(height: 6),
      Wrap(spacing: 5, runSpacing: 5, children: [for (final s in Wallet.stakes) chip(s)]),
      opt(tr('Partie rapide (pions déjà sortis)', 'Quick game (pawns already out)'), _quick, (v) => _quick = v),
      opt(tr('Capture obligatoire', 'Compulsory capture'), _capForced, (v) => _capForced = v),
      opt(tr('Cash Capture : ${Wallet.format(_cashAmt)} par capture', 'Cash Capture: ${Wallet.format(_cashAmt)} per capture'), _cash, (v) => _cash = v),
      if (_cash)
        Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Wrap(spacing: 5, children: [
            for (final a in Wallet.captureAmounts)
              GestureDetector(
                onTap: () => setState(() => _cashAmt = a),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(color: _cashAmt == a ? _orange : Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.black12)),
                  child: Text('$a', style: TextStyle(color: _cashAmt == a ? Colors.white : brown, fontWeight: FontWeight.w900, fontSize: 11.5)),
                ),
              ),
          ]),
        ),
      const SizedBox(height: 8),
      SizedBox(
        width: double.infinity,
        height: 36,
        child: ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: _orange, foregroundColor: Colors.white, shape: const StadiumBorder()),
          onPressed: () => _propose(c),
          child: Text(tr('Proposer à la table', 'Propose to the table'), style: const TextStyle(fontWeight: FontWeight.w900)),
        ),
      ),
    ]));
  }

  String _modeLabel(TableLudoConfig g) =>
      '${g.quick ? tr('Partie rapide', 'Quick game') : tr('Partie classique', 'Classic game')}${g.capForced ? ' · ${tr('capture obligatoire', 'compulsory capture')}' : ''}${g.cash ? ' · Cash ${g.cashAmount} F' : ''}';

  Widget _ring(int left) => SizedBox(
        width: 36,
        height: 36,
        child: Stack(alignment: Alignment.center, children: [
          CircularProgressIndicator(value: (left / 30).clamp(0.0, 1.0), strokeWidth: 4, color: Colors.green, backgroundColor: Colors.black12),
          Text('$left', style: const TextStyle(color: Color(0xFF7A3B00), fontWeight: FontWeight.w900, fontSize: 12)),
        ]),
      );

  Widget _myProposal(_Prop p) {
    const brown = Color(0xFF7A3B00);
    return _box(Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('Ta proposition', 'Your proposal'), style: const TextStyle(color: brown, fontSize: 11.5)),
            Text(p.cfg.stake > 0 ? Wallet.format(p.cfg.stake) : tr('Sans mise', 'Free'), style: const TextStyle(color: _orange, fontWeight: FontWeight.w900, fontSize: 22)),
          ]),
        ),
        _ring(p.left),
      ]),
      Text(_modeLabel(p.cfg), style: const TextStyle(color: brown, fontSize: 11.5, fontWeight: FontWeight.w700)),
      const SizedBox(height: 4),
      Text(tr('${p.validated.length} sur ${_ludoAcc.length} ont validé', '${p.validated.length} of ${_ludoAcc.length} validated'), style: const TextStyle(color: brown, fontSize: 12, fontWeight: FontWeight.w800)),
      const SizedBox(height: 4),
      GestureDetector(
        onTap: () => setState(() => _prop = null),
        child: Text(tr('Retirer ma proposition', 'Withdraw my proposal'), style: const TextStyle(color: brown, fontSize: 11.5, decoration: TextDecoration.underline)),
      ),
    ]));
  }

  Widget _otherProposal(int c, _Prop p) {
    const brown = Color(0xFF7A3B00);
    final done = p.validated.contains(c);
    return _box(Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('${_name(p.by)} propose', '${_name(p.by)} proposes'), style: const TextStyle(color: brown, fontSize: 11.5)),
            Text(p.cfg.stake > 0 ? Wallet.format(p.cfg.stake) : tr('Sans mise', 'Free'), style: const TextStyle(color: _orange, fontWeight: FontWeight.w900, fontSize: 22)),
          ]),
        ),
        _ring(p.left),
      ]),
      Text(_modeLabel(p.cfg), style: const TextStyle(color: brown, fontSize: 11.5, fontWeight: FontWeight.w700)),
      const SizedBox(height: 6),
      if (done)
        Text(tr('Validé. On attend les autres.', 'Accepted. Waiting for the others.'), style: const TextStyle(color: Colors.green, fontWeight: FontWeight.w900, fontSize: 12))
      else
        Row(children: [
          Expanded(
            child: SizedBox(
              height: 34,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: Colors.green, foregroundColor: Colors.white, shape: const StadiumBorder(), padding: EdgeInsets.zero),
                onPressed: () => _validate(c),
                child: Text(tr('Valider', 'Accept'), style: const TextStyle(fontWeight: FontWeight.w900)),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: SizedBox(
              height: 34,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: Colors.red.shade400, foregroundColor: Colors.white, shape: const StadiumBorder(), padding: EdgeInsets.zero),
                onPressed: () => _refuse(c),
                child: Text(tr('Refuser', 'Decline'), style: const TextStyle(fontWeight: FontWeight.w900)),
              ),
            ),
          ),
        ]),
    ]));
  }

  Widget _seat(int c, int turns) {
    final inner = FittedBox(fit: BoxFit.scaleDown, child: _seatBody(c, turns));
    return RotatedBox(quarterTurns: turns, child: Padding(padding: const EdgeInsets.all(6), child: Center(child: inner)));
  }

  // ----- centre -----

  Widget _tile(TableGame g, double w) {
    return GestureDetector(
      onTap: () {
        if (g.isLudo) {
          setState(() => _ludo = true);
        } else {
          Navigator.of(context).push(MaterialPageRoute<void>(builder: (ctx) => g.builder(ctx, Map<int, PlayerAccount>.from(accounts))));
        }
      },
      child: Container(
        width: w,
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF1B2A66), Color(0xFF0E1A47)]),
          border: Border.all(color: g.color, width: 2),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          CircleAvatar(radius: 22, backgroundColor: g.color, child: Icon(g.icon, color: Colors.white)),
          const SizedBox(height: 6),
          Text(g.title, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13)),
          Text(g.sub, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white60, fontSize: 10.5)),
        ]),
      ),
    );
  }

  Widget _menuCenter() {
    return LayoutBuilder(builder: (ctx, b) {
      final tileW = b.maxWidth >= 420 ? 120.0 : 96.0;
      return SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: b.maxHeight),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            _medal(),
            const SizedBox(height: 10),
            Text(tr('Choisissez un jeu', 'Choose a game'), style: const TextStyle(color: Colors.white70, fontSize: 13)),
            const SizedBox(height: 10),
            Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 10, children: [for (final g in widget.games) _tile(g, tileW)]),
          ]),
        ),
      );
    });
  }

  Widget _medal() => Container(
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 8),
        decoration: BoxDecoration(color: _navy, borderRadius: BorderRadius.circular(40), border: Border.all(color: _gold, width: 3)),
        child: const Column(mainAxisSize: MainAxisSize.min, children: [
          Text('LUDO', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 22, letterSpacing: 4, fontFamily: 'Georgia')),
          Text('PRESTIGE', style: TextStyle(color: _gold, fontWeight: FontWeight.w900, fontSize: 12, letterSpacing: 2, fontFamily: 'Georgia')),
        ]),
      );

  Widget _ludoCenter() {
    final p = _prop;
    return LayoutBuilder(builder: (ctx, b) {
      final side = b.maxWidth < b.maxHeight ? b.maxWidth : b.maxHeight;
      return Center(
        child: SizedBox(
          width: side,
          height: side,
          child: Stack(alignment: Alignment.center, children: [
            CustomPaint(size: Size(side, side), painter: _BoardPainter(_ludoAcc.keys.toSet())),
            if (_starting && p != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
                decoration: BoxDecoration(color: _cream, borderRadius: BorderRadius.circular(18), border: Border.all(color: _orange, width: 3)),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(tr('La partie démarre', 'The game starts'), style: const TextStyle(color: _orange, fontWeight: FontWeight.w900, fontSize: 18)),
                  Text(
                      p.cfg.stake > 0 ? Wallet.format(p.cfg.stake * p.cfg.players) : tr('Sans mise', 'Free'),
                      style: const TextStyle(color: Color(0xFF7A3B00), fontWeight: FontWeight.w900, fontSize: 30)),
                  if (p.cfg.stake > 0) Text(tr('${Wallet.format(p.cfg.stake)} par joueur · cagnotte', '${Wallet.format(p.cfg.stake)} each · pot'), style: const TextStyle(color: Color(0xFF7A3B00), fontSize: 12)),
                ]),
              )
            else if (p == null && _composing == null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(14)),
                child: Text(
                    _ludoAcc.length < 2 ? tr('Connectez-vous à vos places', 'Sign in at your seats') : tr('Proposez une partie', 'Propose a game'),
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
              ),
          ]),
        ),
      );
    });
  }

  Widget _center() {
    if (_ludo) return _ludoCenter();
    // Hors Ludo : 5e place (Orange) au bas de la table, pour Deux dés, Tiah et Anti-Cote (jusqu'à 5 joueurs).
    return Column(children: [
      Expanded(child: _menuCenter()),
      Text(tr('5e place : Deux dés, Tiah et Anti-Cote se jouent jusqu\'à 5', '5th seat: Two dice, Tiah and Anti-Cote go up to 5 players'),
          textAlign: TextAlign.center, style: const TextStyle(color: Colors.white38, fontSize: 11)),
      SizedBox(height: 128, child: _seat(4, 0)),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _dark,
      body: SafeArea(
        child: Stack(children: [
          LayoutBuilder(builder: (ctx, b) {
            final wide = b.maxWidth > b.maxHeight * 1.15;
            if (wide) {
              final sideW = ((b.maxWidth - b.maxHeight) / 2).clamp(150.0, 330.0);
              return Row(children: [
                SizedBox(
                  width: sideW,
                  child: Column(children: [Expanded(child: _seat(0, 1)), Expanded(child: _seat(3, 1))]),
                ),
                Expanded(child: Padding(padding: const EdgeInsets.all(6), child: _center())),
                SizedBox(
                  width: sideW,
                  child: Column(children: [Expanded(child: _seat(1, 3)), Expanded(child: _seat(2, 3))]),
                ),
              ]);
            }
            return Column(children: [
              SizedBox(height: b.maxHeight * 0.27, child: Row(children: [Expanded(child: _seat(0, 2)), Expanded(child: _seat(1, 2))])),
              Expanded(child: Padding(padding: const EdgeInsets.all(6), child: _center())),
              SizedBox(height: b.maxHeight * 0.27, child: Row(children: [Expanded(child: _seat(3, 0)), Expanded(child: _seat(2, 0))])),
            ]);
          }),
          Positioned(
            left: 4,
            top: 4,
            child: IconButton(
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.close_rounded, color: Colors.white38),
              tooltip: tr('Quitter la table', 'Leave the table'),
            ),
          ),
        ]),
      ),
    );
  }
}

// ----------------------------------------------------------------------
// Plateau de Ludo (aperçu de la table) : les places occupées sont éclairées
// ----------------------------------------------------------------------

class _BoardPainter extends CustomPainter {
  _BoardPainter(this.on);
  final Set<int> on;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final q = s * 0.4; // côté d'un coin
    final wood = Paint()..color = Colors.white;
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, s, s), const Radius.circular(8)), wood);
    // Coins : 0 Rouge haut-gauche, 1 Vert haut-droite, 2 Jaune bas-droite, 3 Bleu bas-gauche
    final rects = [Rect.fromLTWH(0, 0, q, q), Rect.fromLTWH(s - q, 0, q, q), Rect.fromLTWH(s - q, s - q, q, q), Rect.fromLTWH(0, s - q, q, q)];
    for (int c = 0; c < 4; c++) {
      canvas.drawRect(rects[c], Paint()..color = on.contains(c) ? _colors[c] : _colors[c].withOpacity(0.35));
      final inner = rects[c].deflate(q * 0.18);
      canvas.drawRRect(RRect.fromRectAndRadius(inner, Radius.circular(q * 0.06)), Paint()..color = Colors.white.withOpacity(0.92));
      for (final dx in [0.28, 0.72]) {
        for (final dy in [0.28, 0.72]) {
          final o = Offset(inner.left + inner.width * dx, inner.top + inner.height * dy);
          canvas.drawCircle(o, q * 0.07, Paint()..color = on.contains(c) ? _colors[c] : _colors[c].withOpacity(0.4));
        }
      }
    }
    // Bras : cases
    final cell = s * 0.2 / 3;
    final line = Paint()
      ..color = Colors.black26
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (int i = 0; i < 6; i++) {
      for (int j = 0; j < 3; j++) {
        canvas.drawRect(Rect.fromLTWH(s * 0.4 + j * cell * 1.0, i * (s * 0.4 / 6), cell, s * 0.4 / 6), line);
        canvas.drawRect(Rect.fromLTWH(s * 0.4 + j * cell * 1.0, s * 0.6 + i * (s * 0.4 / 6), cell, s * 0.4 / 6), line);
        canvas.drawRect(Rect.fromLTWH(i * (s * 0.4 / 6), s * 0.4 + j * cell, s * 0.4 / 6, cell), line);
        canvas.drawRect(Rect.fromLTWH(s * 0.6 + i * (s * 0.4 / 6), s * 0.4 + j * cell, s * 0.4 / 6, cell), line);
      }
    }
    // Couloirs d'arrivée
    final lane = s * 0.4 / 6;
    for (int i = 1; i < 6; i++) {
      canvas.drawRect(Rect.fromLTWH(s * 0.4 + cell, i * lane, cell, lane), Paint()..color = _colors[1].withOpacity(0.0));
    }
    for (int i = 1; i < 6; i++) {
      canvas.drawRect(Rect.fromLTWH(s * 0.4 + cell, i * lane, cell, lane), Paint()..color = _colors[0].withOpacity(0.85)); // haut : rouge (départ haut-gauche)
      canvas.drawRect(Rect.fromLTWH(s * 0.4 + cell, s * 0.6 + (i - 1) * lane, cell, lane), Paint()..color = _colors[2].withOpacity(0.85)); // bas : jaune
      canvas.drawRect(Rect.fromLTWH(i * lane, s * 0.4 + cell, lane, cell), Paint()..color = _colors[3].withOpacity(0.85)); // gauche : bleu
      canvas.drawRect(Rect.fromLTWH(s * 0.6 + (i - 1) * lane, s * 0.4 + cell, lane, cell), Paint()..color = _colors[1].withOpacity(0.85)); // droite : vert
    }
    // Centre
    final c = Offset(s / 2, s / 2);
    final tri = s * 0.1;
    for (int k = 0; k < 4; k++) {
      final path = Path()..moveTo(c.dx, c.dy);
      final pts = [
        [Offset(s * 0.4, s * 0.4), Offset(s * 0.6, s * 0.4)],
        [Offset(s * 0.6, s * 0.4), Offset(s * 0.6, s * 0.6)],
        [Offset(s * 0.6, s * 0.6), Offset(s * 0.4, s * 0.6)],
        [Offset(s * 0.4, s * 0.6), Offset(s * 0.4, s * 0.4)],
      ][k];
      path
        ..lineTo(pts[0].dx, pts[0].dy)
        ..lineTo(pts[1].dx, pts[1].dy)
        ..close();
      canvas.drawPath(path, Paint()..color = [_colors[0], _colors[1], _colors[2], _colors[3]][k == 0 ? 0 : k == 1 ? 1 : k == 2 ? 2 : 3].withOpacity(0.9));
    }
    canvas.drawCircle(c, tri * 0.9, Paint()..color = _navy);
    canvas.drawCircle(
        c,
        tri * 0.9,
        Paint()
          ..color = _gold
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);
    final tp = TextPainter(
      text: TextSpan(text: 'LUDO\nPRESTIGE', style: TextStyle(color: Colors.white, fontSize: s * 0.028, fontWeight: FontWeight.w900, height: 1.05)),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant _BoardPainter old) => !setEquals(old.on, on);
}

// ----------------------------------------------------------------------
// Fenêtre des règles (se tourne vers le joueur qui l'ouvre)
// ----------------------------------------------------------------------

class _RulesCard extends StatelessWidget {
  const _RulesCard({required this.onClose});
  final VoidCallback onClose;

  Widget _pt(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Padding(padding: EdgeInsets.only(top: 3, right: 6), child: Icon(Icons.circle, size: 7, color: _orange)),
          Expanded(child: Text(t, style: const TextStyle(color: Colors.white, fontSize: 13))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Container(
        decoration: BoxDecoration(color: const Color(0xFF7A1320), borderRadius: BorderRadius.circular(18), border: Border.all(color: _gold, width: 3)),
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 6, 0),
            child: Row(children: [
              Text(tr('Règles', 'Rules'), style: const TextStyle(color: _gold, fontSize: 18, fontWeight: FontWeight.w900)),
              const Spacer(),
              IconButton(onPressed: onClose, icon: const Icon(Icons.close, color: Colors.white)),
            ]),
          ),
          TabBar(
            isScrollable: true,
            indicatorColor: _gold,
            labelColor: _gold,
            unselectedLabelColor: Colors.white70,
            tabs: const [Tab(text: 'Ludo'), Tab(text: 'Tiah'), Tab(text: 'Boubayah')],
          ),
          Expanded(
            child: TabBarView(children: [
              ListView(padding: const EdgeInsets.all(14), children: [
                _pt(tr('Lance le dé à ton tour. Il faut un 6 pour sortir un pion de ta base.', 'Roll the die on your turn. You need a 6 to leave your base.')),
                _pt(tr('Avance du nombre de points du dé. Un 6, une capture ou un pion arrivé te fait rejouer.', 'Move the rolled number. A 6, a capture or a pawn home gives another roll.')),
                _pt(tr('Tomber sur un pion adverse le renvoie à sa base, sauf sur une case protégée (porte ou étoile) ou s\'il est en bloc de deux pions.', 'Landing on an opponent sends it back to base, except on safe squares (door or star) or when it is a block of two.')),
                _pt(tr('La capture est obligatoire si elle est possible (réglage de la partie).', 'Capturing is compulsory when possible (game setting).')),
                _pt(tr('Pour finir, il faut le nombre exact pour entrer au centre. Le premier qui ramène tous ses pions gagne la cagnotte moins les frais.', 'To finish you need the exact number. The first to bring all pawns home wins the pot minus fees.')),
                _pt(tr('Cash Capture : chaque capture rapporte le montant choisi, payé par le joueur capturé.', 'Cash Capture: each capture earns the chosen amount, paid by the captured player.')),
              ]),
              ListView(padding: const EdgeInsets.all(14), children: [
                _pt(tr('Atteins 21 sans dépasser : le plus proche de 21 gagne.', 'Reach 21 without going over: the closest to 21 wins.')),
                _pt(tr('Les règles détaillées sont dans le jeu (bouton d\'aide).', 'Detailed rules are in the game (help button).')),
              ]),
              ListView(padding: const EdgeInsets.all(14), children: [
                _pt(tr('Le plus gros total gagne.', 'The highest total wins.')),
                _pt(tr('Les règles détaillées sont dans le jeu (bouton d\'aide).', 'Detailed rules are in the game (help button).')),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}
