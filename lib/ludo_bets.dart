import 'dart:async';

import 'package:flutter/material.dart' hide Text;

import 'accounts.dart';
import 'lang.dart';

/// Un joueur de la partie (pour choisir qui défier).
class LudoBetPlayer {
  final String uid;
  final String name;
  const LudoBetPlayer(this.uid, this.name);
}

/// Bouton « Paris » de la partie de Ludo en ligne.
/// - badge = nombre de défis qui t'attendent ;
/// - une fenêtre s'ouvre toute seule quand un joueur te défie (toutes les infos + Accepter / Refuser) ;
/// - la feuille permet de défier un joueur (ou tous) sur : victoire finale, premier pion au couloir final.
class LudoBetsButton extends StatefulWidget {
  final String gameId;
  final String myUid;
  final List<LudoBetPlayer> players; // tous les joueurs de la partie (moi compris)
  const LudoBetsButton({super.key, required this.gameId, required this.myUid, required this.players});

  @override
  State<LudoBetsButton> createState() => _LudoBetsButtonState();
}

class _LudoBetsButtonState extends State<LudoBetsButton> {
  List<Map<String, dynamic>> _bets = const [];
  Timer? _timer;
  bool _busy = false;
  bool _dialogOpen = false;
  final Set<String> _seen = {}; // défis déjà présentés dans une fenêtre
  final ValueNotifier<int> _rev = ValueNotifier<int>(0);

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _rev.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> get _pendingForMe => [
        for (final b in _bets)
          if (b['status'] == 'open' &&
              b['proposerUid'] != widget.myUid &&
              (b['targetUid'] == null || b['targetUid'] == widget.myUid))
            b
      ];

  Future<void> _refresh() async {
    try {
      var list = await Wallet.ludoBetList(widget.gameId);
      // Règle les paris prêts (gain, remboursement), puis relit.
      if (list.any((b) => b['status'] == 'open' || b['status'] == 'accepted')) {
        try {
          await Wallet.ludoBetSync(widget.gameId);
          list = await Wallet.ludoBetList(widget.gameId);
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() => _bets = list);
      _rev.value++;
      _maybePopup();
    } catch (_) {}
  }

  String _what(Map<String, dynamic> b) => b['type'] == 'win'
      ? tr('Victoire finale', 'Final victory')
      : tr('Premier pion au couloir final', 'First pawn into the final corridor');

  String _rule(Map<String, dynamic> b) => b['type'] == 'win'
      ? tr(
          'Celui des deux qui gagne la partie empoche les deux mises. Si un autre joueur gagne, vous êtes remboursés.',
          'Whoever of the two wins the game takes both stakes. If another player wins, you are both refunded.')
      : tr(
          'Celui des deux dont un pion entre le premier dans le couloir final (cases de couleur avant l\'arrivée) gagne. Si aucun des deux n\'y arrive, remboursés.',
          'Whoever of the two gets a pawn into the final corridor first wins. If neither gets there, you are both refunded.');

  void _maybePopup() {
    if (_dialogOpen || !mounted) return;
    for (final b in _pendingForMe) {
      // Fenêtre automatique seulement pour les défis qui me visent personnellement.
      if (b['targetUid'] == widget.myUid && _seen.add('${b['id']}')) {
        _dialogOpen = true;
        _showInvite(b).whenComplete(() => _dialogOpen = false);
        return;
      }
    }
  }

  Future<void> _run(Future<void> Function() f) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await f();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(Wallet.errorText(e))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
      await _refresh();
    }
  }

  Widget _info(String k, String v, {bool strong = false}) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 110, child: Text(k, style: const TextStyle(color: Colors.white60, fontSize: 12))),
          Expanded(
            child: Text(v,
                style: TextStyle(
                    color: strong ? const Color(0xFFFFE082) : Colors.white,
                    fontWeight: strong ? FontWeight.w900 : FontWeight.w700,
                    fontSize: 13)),
          ),
        ]),
      );

  /// Fenêtre « Pari reçu » avec toutes les informations.
  Future<void> _showInvite(Map<String, dynamic> b) async {
    final amount = (b['amount'] as num).toInt();
    final prize = (b['prize'] as num).toInt();
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF14267A),
        title: Row(children: [
          const Text('⚔️ ', style: TextStyle(fontSize: 22)),
          Expanded(
            child: Text(tr('Pari reçu', 'Bet received'),
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
          ),
        ]),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${b['proposerName']} ${tr('te défie', 'challenges you')}',
                style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            _info(tr('Pari', 'Bet'), _what(b)),
            _info(tr('Mise de chacun', 'Stake each'), Wallet.format(amount)),
            _info(tr('Cagnotte', 'Pot'), Wallet.format(amount * 2)),
            _info(tr('Gain si tu gagnes', 'Prize if you win'), Wallet.format(prize), strong: true),
            _info(tr('Commission', 'Commission'), Wallet.format(amount * 2 - prize)),
            const SizedBox(height: 10),
            Text(_rule(b), style: const TextStyle(color: Colors.white70, fontSize: 12)),
            const SizedBox(height: 8),
            Text(
              tr('En acceptant, ta mise est débitée tout de suite.', 'If you accept, your stake is charged immediately.'),
              style: const TextStyle(color: Color(0xFFFFE082), fontSize: 12),
            ),
          ]),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              _run(() => Wallet.ludoBetCancel(widget.gameId, '${b['id']}'));
            },
            child: Text(tr('Refuser', 'Decline'), style: const TextStyle(color: Colors.white70)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF22B14C)),
            onPressed: () {
              Navigator.of(ctx).pop();
              _run(() => Wallet.ludoBetAccept(widget.gameId, '${b['id']}'));
            },
            child: Text(tr('Accepter', 'Accept'), style: const TextStyle(fontWeight: FontWeight.w900)),
          ),
        ],
      ),
    );
  }

  /// Nouveau défi.
  Future<void> _newBet() async {
    final rivals = [for (final p in widget.players) if (p.uid != widget.myUid) p];
    if (rivals.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr('Aucun joueur à défier.', 'Nobody to challenge.'))));
      return;
    }
    final amountCtrl = TextEditingController(text: '${Wallet.minStake}');
    var type = 'win';
    var target = rivals.first.uid;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF14267A),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final amount = int.tryParse(amountCtrl.text.trim()) ?? 0;
          final demo = <String, dynamic>{'type': type};
          return Padding(
            padding: EdgeInsets.fromLTRB(18, 18, 18, 18 + MediaQuery.of(ctx).viewInsets.bottom),
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('Défier un joueur', 'Challenge a player'),
                    style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
                const SizedBox(height: 10),
                Wrap(spacing: 8, children: [
                  ChoiceChip(
                    label: Text(tr('Victoire finale', 'Final victory')),
                    selected: type == 'win',
                    selectedColor: const Color(0xFFFFC21A),
                    onSelected: (_) => setS(() => type = 'win'),
                  ),
                  ChoiceChip(
                    label: Text(tr('1er au couloir final', '1st to final corridor')),
                    selected: type == 'corridor',
                    selectedColor: const Color(0xFFFFC21A),
                    onSelected: (_) => setS(() => type = 'corridor'),
                  ),
                ]),
                const SizedBox(height: 8),
                Text(_rule(demo), style: const TextStyle(color: Colors.white70, fontSize: 12)),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: target,
                  dropdownColor: const Color(0xFF14267A),
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(labelText: tr('Adversaire', 'Rival')),
                  items: [for (final p in rivals) DropdownMenuItem(value: p.uid, child: Text(p.name))],
                  onChanged: (x) => setS(() => target = x ?? target),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: amountCtrl,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(labelText: tr('Mise de chacun (FCFA)', 'Stake each (FCFA)')),
                  onChanged: (_) => setS(() {}),
                ),
                const SizedBox(height: 6),
                if (amount >= Wallet.minStake)
                  Text(
                    tr('Cagnotte ${Wallet.format(amount * 2)} · ta mise est débitée tout de suite, rendue si refus.',
                        'Pot ${Wallet.format(amount * 2)} · your stake is charged now, refunded if declined.'),
                    style: const TextStyle(color: Color(0xFFFFE082), fontSize: 12),
                  ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFF22B14C)),
                    onPressed: () {
                      final a = int.tryParse(amountCtrl.text.trim()) ?? 0;
                      if (a < Wallet.minStake) {
                        ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(
                            content: Text(tr('Mise minimum : ${Wallet.format(Wallet.minStake)}',
                                'Minimum: ${Wallet.format(Wallet.minStake)}'))));
                        return;
                      }
                      Navigator.of(ctx).pop();
                      _run(() => Wallet.ludoBetPropose(
                          gameId: widget.gameId, type: type, amount: a, targetUid: target));
                    },
                    child: Text(tr('Envoyer le défi', 'Send the challenge'),
                        style: const TextStyle(fontWeight: FontWeight.w900)),
                  ),
                ),
              ]),
            ),
          );
        },
      ),
    );
    amountCtrl.dispose();
  }

  String _statusOf(Map<String, dynamic> b) {
    switch ('${b['status']}') {
      case 'open':
        return tr('en attente de réponse', 'waiting for an answer');
      case 'accepted':
        return '${tr('accepté par', 'accepted by')} ${b['opponentName']}';
      case 'cancelled':
        return tr('annulé · remboursé', 'cancelled · refunded');
      case 'declined':
        return tr('refusé · remboursé', 'declined · refunded');
      case 'expired':
        return tr('expiré · remboursé', 'expired · refunded');
      case 'settled':
        if (b['result'] == 'refund') return tr('personne ne gagne · remboursé', 'no winner · refunded');
        final w = b['winnerUid'];
        final name = w == b['proposerUid'] ? b['proposerName'] : b['opponentName'];
        return '${tr('gagné par', 'won by')} $name';
      default:
        return '${b['status']}';
    }
  }

  /// Liste de tous les paris de la partie (feuille).
  Future<void> _openList() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF14267A),
      builder: (ctx) => ValueListenableBuilder<int>(
        valueListenable: _rev,
        builder: (ctx, _, __) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.6,
          maxChildSize: 0.92,
          builder: (ctx, sc) => ListView(
            controller: sc,
            padding: const EdgeInsets.all(16),
            children: [
              Row(children: [
                Expanded(
                  child: Text(tr('Paris entre joueurs', 'Player bets'),
                      style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFFC21A), foregroundColor: Colors.black),
                  onPressed: _busy
                      ? null
                      : () {
                          Navigator.of(ctx).pop();
                          _newBet();
                        },
                  child: Text(tr('+ Défier', '+ Challenge'), style: const TextStyle(fontWeight: FontWeight.w900)),
                ),
              ]),
              const SizedBox(height: 4),
              Text(
                tr('Victoire finale ou premier pion au couloir final. Le joueur défié est prévenu et accepte ou refuse.',
                    'Final victory or first pawn into the final corridor. The challenged player is notified and accepts or declines.'),
                style: const TextStyle(color: Colors.white60, fontSize: 12),
              ),
              if (_bets.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 20),
                  child: Text(tr('Aucun pari pour le moment.', 'No bets yet.'),
                      style: const TextStyle(color: Colors.white54)),
                ),
              for (final b in _bets) _betCard(ctx, b),
            ],
          ),
        ),
      ),
    );
  }

  Widget _betCard(BuildContext ctx, Map<String, dynamic> b) {
    final me = widget.myUid;
    final amount = (b['amount'] as num).toInt();
    final prize = (b['prize'] as num).toInt();
    final forMe = b['status'] == 'open' && b['proposerUid'] != me && (b['targetUid'] == null || b['targetUid'] == me);
    final mine = b['proposerUid'] == me;
    final tName = (b['targetName'] ?? '').toString();
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: forMe ? const Color(0xFFFFC21A) : Colors.white24, width: forMe ? 2 : 1),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(_what(b), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
          ),
          if (forMe)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: const Color(0xFFFFC21A), borderRadius: BorderRadius.circular(8)),
              child: Text(tr('POUR TOI', 'FOR YOU'),
                  style: const TextStyle(color: Colors.black, fontSize: 10, fontWeight: FontWeight.w900)),
            ),
        ]),
        const SizedBox(height: 4),
        Text(
          '${b['proposerName']} ⚔ ${tName.isEmpty ? (b['opponentName'] ?? tr('tous', 'everyone')) : tName}',
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13),
        ),
        _info(tr('Mise de chacun', 'Stake each'), Wallet.format(amount)),
        _info(tr('Gain du vainqueur', 'Winner prize'), Wallet.format(prize), strong: true),
        _info(tr('État', 'Status'), _statusOf(b)),
        if (b['status'] == 'open')
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            if (mine)
              TextButton(
                onPressed: _busy ? null : () => _run(() => Wallet.ludoBetCancel(widget.gameId, '${b['id']}')),
                child: Text(tr('Annuler', 'Cancel')),
              )
            else if (forMe) ...[
              if (b['targetUid'] == me)
                TextButton(
                  onPressed: _busy ? null : () => _run(() => Wallet.ludoBetCancel(widget.gameId, '${b['id']}')),
                  child: Text(tr('Refuser', 'Decline'), style: const TextStyle(color: Colors.white70)),
                ),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: const Color(0xFF22B14C)),
                onPressed: _busy ? null : () => _run(() => Wallet.ludoBetAccept(widget.gameId, '${b['id']}')),
                child: Text(tr('Accepter', 'Accept'), style: const TextStyle(fontWeight: FontWeight.w900)),
              ),
            ],
          ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pending = _pendingForMe.length;
    return Stack(clipBehavior: Clip.none, children: [
      InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: _openList,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('⚔️', style: TextStyle(fontSize: 24, height: 1.1)),
            Text(tr('Duel', 'Duel'),
                style: const TextStyle(color: Color(0xFFFFC21A), fontSize: 10, fontWeight: FontWeight.w900, height: 1)),
          ]),
        ),
      ),
      if (pending > 0)
        Positioned(
          right: 0,
          top: 0,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(color: const Color(0xFFE5262B), borderRadius: BorderRadius.circular(9)),
            child: Text('$pending',
                style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)),
          ),
        ),
    ]);
  }
}


/// « Tape Répond » : pari continu pendant la partie (plus grand premier lancer de chaque tour).
/// Le pari est envoyé à tous les autres joueurs ; le premier qui accepte devient le challenger.
/// Chacun a son bouton STOP.
class TapRepondButton extends StatefulWidget {
  final String gameId;
  final String myUid;
  final List<LudoBetPlayer> players;
  const TapRepondButton({super.key, required this.gameId, required this.myUid, required this.players});

  @override
  State<TapRepondButton> createState() => _TapRepondButtonState();
}

class _TapRepondButtonState extends State<TapRepondButton> {
  List<Map<String, dynamic>> _bets = const [];
  Timer? _timer;
  bool _busy = false;
  bool _dialogOpen = false;
  final Set<String> _seen = {};
  final Map<String, int> _rounds = {};
  final Map<String, String> _status = {};
  final ValueNotifier<int> _rev = ValueNotifier<int>(0);
  bool _first = true;

  static const _gold = Color(0xFFFFC21A);

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _rev.dispose();
    super.dispose();
  }

  Map<String, dynamic>? get _mine {
    for (final b in _bets) {
      final st = '${b['status']}';
      if ((st == 'open' || st == 'active') &&
          (b['proposerUid'] == widget.myUid || b['opponentUid'] == widget.myUid)) {
        return b;
      }
    }
    return null;
  }

  List<Map<String, dynamic>> get _invites => [
        for (final b in _bets)
          if (b['status'] == 'open' && b['proposerUid'] != widget.myUid) b
      ];

  String _nameOfUid(String? u) {
    for (final p in widget.players) {
      if (p.uid == u) return p.name;
    }
    return '?';
  }

  int _netOf(Map<String, dynamic> b) {
    final n = (b['net'] as Map?) ?? const {};
    return ((n[widget.myUid] ?? 0) as num).toInt();
  }

  Future<void> _refresh() async {
    try {
      final list = await Wallet.tapList(widget.gameId);
      if (!mounted) return;
      setState(() => _bets = list);
      _rev.value++;
      _notify(list);
      _maybeInvite();
    } catch (_) {}
  }

  /// Messages de manche / de fin (pas au tout premier chargement).
  void _notify(List<Map<String, dynamic>> list) {
    for (final b in list) {
      final id = '${b['id']}';
      final mine = b['proposerUid'] == widget.myUid || b['opponentUid'] == widget.myUid;
      final n = (b['settledN'] as num?)?.toInt() ?? 0;
      final st = '${b['status']}';
      if (mine && !_first) {
        if (n > (_rounds[id] ?? 0)) {
          final hist = (b['hist'] as List?) ?? const [];
          if (hist.isNotEmpty) {
            final h = Map<String, dynamic>.from(hist.last as Map);
            final iAmP = b['proposerUid'] == widget.myUid;
            final my = ((iAmP ? h['a'] : h['b']) ?? 0) as num;
            final his = ((iAmP ? h['b'] : h['a']) ?? 0) as num;
            final w = h['w'];
            final txt = w == null
                ? tr('Tape Répond · manche ${h['n']} : $my – $his, égalité', 'Tap & Answer · round ${h['n']}: $my – $his, tie')
                : w == widget.myUid
                    ? tr('Tape Répond · manche ${h['n']} : $my – $his, tu gagnes ${Wallet.format((b['prize'] as num).toInt() - (b['amount'] as num).toInt())} !',
                        'Tap & Answer · round ${h['n']}: $my – $his, you win ${Wallet.format((b['prize'] as num).toInt() - (b['amount'] as num).toInt())}!')
                    : tr('Tape Répond · manche ${h['n']} : $my – $his, tu perds ${Wallet.format((b['amount'] as num).toInt())}',
                        'Tap & Answer · round ${h['n']}: $my – $his, you lose ${Wallet.format((b['amount'] as num).toInt())}');
            _toast(txt);
          }
        }
        final prev = _status[id];
        if (prev != null && prev != 'ended' && st == 'ended') {
          final net = _netOf(b);
          _toast(tr('Tape Répond terminé · ${b['endReason'] ?? ''} · bilan ${net >= 0 ? '+' : ''}$net FCFA',
              'Tap & Answer over · ${b['endReason'] ?? ''} · result ${net >= 0 ? '+' : ''}$net FCFA'));
        }
        if (prev == 'open' && st == 'active') {
          _toast(tr('Tape Répond accepté par ${b['opponentName']} ! Les manches s\'enchaînent.',
              'Tap & Answer accepted by ${b['opponentName']}! Rounds will chain.'));
        }
      }
      _rounds[id] = n;
      _status[id] = st;
    }
    _first = false;
  }

  void _toast(String s) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s), duration: const Duration(seconds: 3)));
  }

  void _maybeInvite() {
    if (_dialogOpen || !mounted || _mine != null) return;
    for (final b in _invites) {
      if (_seen.add('${b['id']}')) {
        _dialogOpen = true;
        _showInvite(b).whenComplete(() => _dialogOpen = false);
        return;
      }
    }
  }

  Future<void> _run(Future<void> Function() f) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await f();
    } catch (e) {
      _toast(Wallet.errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
      await _refresh();
    }
  }

  Widget _row(String k, String v, {bool strong = false}) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 120, child: Text(k, style: const TextStyle(color: Colors.white60, fontSize: 12))),
          Expanded(
            child: Text(v,
                style: TextStyle(
                    color: strong ? const Color(0xFFFFE082) : Colors.white,
                    fontWeight: strong ? FontWeight.w900 : FontWeight.w700,
                    fontSize: 13)),
          ),
        ]),
      );

  String get _ruleText => tr(
      'À chaque tour, on retient le PREMIER lancer de chacun. Le plus grand chiffre gagne la manche (égalité : rien ne change). '
      'Les manches s\'enchaînent toutes seules tant que personne n\'appuie sur STOP. STOP s\'applique tout de suite, '
      'ou à la fin de la manche en cours si l\'un a déjà lancé.',
      'Each turn, the FIRST roll of each player counts. The highest number wins the round (tie: nothing changes). '
      'Rounds chain automatically until someone presses STOP. STOP applies right away, or after the current round if one player already rolled.');

  Future<void> _showInvite(Map<String, dynamic> b) async {
    final amount = (b['amount'] as num).toInt();
    final prize = (b['prize'] as num).toInt();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF14267A),
        title: Row(children: [
          const Text('🎯 ', style: TextStyle(fontSize: 22)),
          Expanded(
            child: Text('Tape Répond',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
          ),
        ]),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${b['proposerName']} ${tr('lance Tape Répond à tous les joueurs', 'throws Tap & Answer to everyone')}',
                style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            _row(tr('Mise par manche', 'Stake per round'), Wallet.format(amount)),
            _row(tr('Gain par manche', 'Prize per round'), Wallet.format(prize), strong: true),
            _row(tr('Commission', 'Commission'), Wallet.format(amount * 2 - prize)),
            const SizedBox(height: 8),
            Text(_ruleText, style: const TextStyle(color: Colors.white70, fontSize: 12)),
            const SizedBox(height: 8),
            Text(
              tr('Le premier qui accepte devient son challenger. Ta mise est bloquée à chaque manche.',
                  'The first to accept becomes his challenger. Your stake is held each round.'),
              style: const TextStyle(color: Color(0xFFFFE082), fontSize: 12),
            ),
          ]),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(tr('Ignorer', 'Ignore'), style: const TextStyle(color: Colors.white70)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF22B14C)),
            onPressed: () {
              Navigator.of(ctx).pop();
              _run(() => Wallet.tapAccept(widget.gameId, '${b['id']}'));
            },
            child: Text(tr('Accepter', 'Accept'), style: const TextStyle(fontWeight: FontWeight.w900)),
          ),
        ],
      ),
    );
  }

  Future<void> _stop(Map<String, dynamic> b) async {
    await _run(() async {
      final r = await Wallet.tapStop(widget.gameId, '${b['id']}');
      if (r['pending'] == true) {
        _toast(tr('STOP pris en compte : le pari s\'arrête à la fin de la manche en cours.',
            'STOP noted: the bet ends after the current round.'));
      } else {
        _toast(tr('Tape Répond arrêté. Mises rendues.', 'Tap & Answer stopped. Stakes refunded.'));
      }
    });
  }

  Future<void> _openSheet() async {
    final amountCtrl = TextEditingController(text: '${Wallet.minStake}');
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF14267A),
      builder: (ctx) => ValueListenableBuilder<int>(
        valueListenable: _rev,
        builder: (ctx, _, __) {
          final mine = _mine;
          return Padding(
            padding: EdgeInsets.fromLTRB(18, 18, 18, 18 + MediaQuery.of(ctx).viewInsets.bottom),
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  const Text('🎯 ', style: TextStyle(fontSize: 22)),
                  Text('Tape Répond',
                      style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900)),
                ]),
                const SizedBox(height: 6),
                Text(_ruleText, style: const TextStyle(color: Colors.white70, fontSize: 12)),
                const SizedBox(height: 12),
                if (mine == null) ...[
                  TextField(
                    controller: amountCtrl,
                    keyboardType: TextInputType.number,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(labelText: tr('Mise par manche (FCFA)', 'Stake per round (FCFA)')),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    tr('Ton pari est envoyé à tous les autres joueurs. Le premier qui accepte devient ton challenger.',
                        'Your bet goes to all other players. The first to accept becomes your challenger.'),
                    style: const TextStyle(color: Color(0xFFFFE082), fontSize: 12),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: const Color(0xFF22B14C)),
                      onPressed: _busy
                          ? null
                          : () {
                              final a = int.tryParse(amountCtrl.text.trim()) ?? 0;
                              if (a < Wallet.minStake) {
                                _toast(tr('Mise minimum : ${Wallet.format(Wallet.minStake)}',
                                    'Minimum: ${Wallet.format(Wallet.minStake)}'));
                                return;
                              }
                              Navigator.of(ctx).pop();
                              _run(() => Wallet.tapPropose(widget.gameId, a));
                            },
                      child: Text(tr('Lancer Tape Répond', 'Start Tap & Answer'),
                          style: const TextStyle(fontWeight: FontWeight.w900)),
                    ),
                  ),
                ] else if (mine['status'] == 'open') ...[
                  _row(tr('Mise par manche', 'Stake per round'), Wallet.format((mine['amount'] as num).toInt()), strong: true),
                  const SizedBox(height: 8),
                  Text(tr('Envoyé à tous les joueurs… en attente d\'un challenger.',
                      'Sent to all players… waiting for a challenger.'),
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 10),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(foregroundColor: Colors.white),
                    onPressed: _busy
                        ? null
                        : () {
                            Navigator.of(ctx).pop();
                            _stop(mine);
                          },
                    child: Text(tr('Annuler (mise rendue)', 'Cancel (stake refunded)')),
                  ),
                ] else ...[
                  _activeInfo(mine),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE5262B)),
                      onPressed: _busy || ((mine['stopReq'] as List?) ?? const []).contains(widget.myUid)
                          ? null
                          : () {
                              Navigator.of(ctx).pop();
                              _stop(mine);
                            },
                      child: Text(
                        ((mine['stopReq'] as List?) ?? const []).contains(widget.myUid)
                            ? tr('STOP demandé · fin après la manche en cours', 'STOP requested · ends after current round')
                            : 'STOP',
                        style: const TextStyle(fontWeight: FontWeight.w900),
                      ),
                    ),
                  ),
                ],
              ]),
            ),
          );
        },
      ),
    );
    amountCtrl.dispose();
  }

  Widget _activeInfo(Map<String, dynamic> b) {
    final iAmP = b['proposerUid'] == widget.myUid;
    final rival = iAmP ? b['opponentName'] : b['proposerName'];
    final wins = (b['wins'] as Map?) ?? const {};
    final myW = ((wins[widget.myUid] ?? 0) as num).toInt();
    final hisUid = iAmP ? b['opponentUid'] : b['proposerUid'];
    final hisW = ((wins[hisUid] ?? 0) as num).toInt();
    final net = _netOf(b);
    final hist = [for (final h in (b['hist'] as List? ?? const [])) Map<String, dynamic>.from(h as Map)];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _row(tr('Challenger', 'Challenger'), '$rival'),
      _row(tr('Mise par manche', 'Stake per round'), Wallet.format((b['amount'] as num).toInt())),
      _row(tr('Gain par manche', 'Prize per round'), Wallet.format((b['prize'] as num).toInt()), strong: true),
      _row(tr('Manches gagnées', 'Rounds won'), tr('toi $myW · $rival $hisW', 'you $myW · $rival $hisW')),
      _row(tr('Bilan', 'Result'), '${net >= 0 ? '+' : ''}$net FCFA', strong: true),
      const SizedBox(height: 8),
      for (final h in hist.reversed)
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(
            '${tr('Manche', 'Round')} ${h['n']} : ${iAmP ? h['a'] : h['b']} – ${iAmP ? h['b'] : h['a']}  '
            '${h['w'] == null ? tr('égalité', 'tie') : h['w'] == widget.myUid ? '✅' : '❌'}',
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
        ),
    ]);
  }

  Widget _pill(String text, Color bg, Color fg, VoidCallback? onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
          child: Text(text, style: TextStyle(color: fg, fontSize: 10, fontWeight: FontWeight.w900)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final mine = _mine;
    final inv = _invites.length;
    final active = mine != null && mine['status'] == 'active';
    final stopping = active && ((mine['stopReq'] as List?) ?? const []).contains(widget.myUid);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Stack(clipBehavior: Clip.none, children: [
        _pill(
          active
              ? 'TR ${_netOf(mine) >= 0 ? '+' : ''}${_netOf(mine)}'
              : mine != null
                  ? tr('TR…', 'TR…')
                  : 'Tape Répond',
          _gold,
          Colors.black,
          _openSheet,
        ),
        if (inv > 0 && mine == null)
          Positioned(
            right: -4,
            top: -6,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(color: const Color(0xFFE5262B), borderRadius: BorderRadius.circular(9)),
              child: Text('$inv', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)),
            ),
          ),
      ]),
      if (active) ...[
        const SizedBox(width: 4),
        _pill(stopping ? 'STOP…' : 'STOP', const Color(0xFFE5262B), Colors.white,
            _busy || stopping ? null : () => _stop(mine)),
      ],
    ]);
  }
}
