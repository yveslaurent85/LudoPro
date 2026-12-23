import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';

import 'accounts.dart';
import 'one_table.dart';
import 'bonus_pick.dart';
import 'online_players.dart';
import 'balance_dialog.dart';
import 'replay_core.dart';
import 'game_chat.dart';
import 'lang.dart';
import 'backdrop.dart';
import 'share_menu.dart';
import 'lobby_widgets.dart';
import 'main.dart';
import 'stake_field.dart';
import 'spectate_follow.dart';

// ----------------------------------------------------------------------
// Parties en ligne (Firestore, collection « games »)
// ----------------------------------------------------------------------

const BoxDecoration _bg = BoxDecoration(
  gradient: LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFF1F5BFF), Color(0xFF0B2FA6), Color(0xFF061A66)],
  ),
);

const List<Color> _seatPalette = [
  Color(0xFFE5262B), // Rouge
  Color(0xFF22B14C), // Vert
  Color(0xFFFFC21A), // Jaune (face au Rouge)
  Color(0xFF1E6BFF), // Bleu (face au Vert)
];
const List<String> _seatNames = ['Rouge', 'Vert', 'Jaune', 'Bleu'];

/// Couleurs utilisées selon le nombre de joueurs (comme dans le jeu).
List<int> _colorsFor(int maxPlayers) => maxPlayers == 2
    ? [0, 2]
    : (maxPlayers == 3 ? [0, 1, 2] : [0, 1, 2, 3]);

/// Pions au départ : à la base (-1), ou déjà dehors sur les positions 43 et 44
/// de leur chemin (près du centre) quand l'option « pions dehors au
/// départ » est activée.
List<int> _startPawns(int count, bool startOut, [bool startDoor = false]) =>
    List<int>.generate(
      count,
      (i) => startOut ? 43 + (i % 2) : (startDoor ? 0 : -1),
    );

/// Nom affiché d'un joueur : les joueurs virtuels sont toujours signalés « Bot ».
// Le badge « Bot » reste affiché partout, sauf quand le joueur a choisi lui-même « Jouer contre des bots » (vs).
String _pname(Map p) => p['bot'] == true && p['vs'] != true ? '${p['name']} 🤖 Bot' : '${p['name']}';

/// Infos passées au plateau de jeu quand la partie est en ligne.
class OnlineSession {
  const OnlineSession({
    required this.gameId,
    required this.uid,
    required this.mySeat,
    required this.names,
    this.uids = const [],
    this.spectator = false,
    this.replay,
  });

  /// Revue d'une partie : les états viennent de ce contrôleur (lecture seule).
  final ReplayController? replay;

  /// uid des joueurs, dans l'ordre des places (détection des déconnexions).
  final List<String> uids;

  /// Vrai si on regarde la partie sans y jouer.
  final bool spectator;

  final String gameId;
  final String uid;
  final int mySeat; // place dans la partie (0 = créateur)
  final List<String> names; // pseudos, dans l'ordre des places
}

CollectionReference<Map<String, dynamic>> get _games =>
    FirebaseFirestore.instance.collection('games');

String _stakeText(Map<String, dynamic> d) {
  final s = (d['stake'] as num?)?.toInt();
  if (s == null) return '';
  return s > 0
      ? tr(' • mise $s', ' • stake $s')
      : tr(' • gratuite', ' • free');
}

/// Date et heure de création d'une partie : « • 24/10/2026 19:55 ».
String _createdText(dynamic t) {
  if (t is! Timestamp) return '';
  final d = t.toDate();
  String two(int n) => n < 10 ? '0$n' : '$n';
  return ' • ${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
}

String _displayName(User u) {
  final n = u.displayName;
  if (n != null && n.isNotEmpty) return n;
  return u.email ?? 'Joueur';
}

/// Code de salle à 6 caractères (sans 0/O/1/I pour éviter les confusions).
String _newCode() {
  const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  final r = Random.secure();
  return List.generate(6, (_) => chars[r.nextInt(chars.length)]).join();
}

List<Map<String, dynamic>> _playersOf(Map<String, dynamic> d) {
  return ((d['players'] as List?) ?? const [])
      .map((e) => Map<String, dynamic>.from(e as Map))
      .toList();
}

// --- Mode équipe (2 contre 2) -----------------------------------------
// Avec 4 joueurs, la place (seat) est égale à la couleur : 0 Rouge,
// 1 Vert, 2 Jaune, 3 Bleu. « partners » donne le binôme de chaque place
// (-1 = pas encore de binôme). « invites » = invitations en attente.

List<int> _partnersOf(Map<String, dynamic> d) {
  final l = d['partners'];
  if (l is List && l.length == 4) {
    return l.map((e) => (e as num).toInt()).toList();
  }
  return [-1, -1, -1, -1];
}

List<Map<String, int>> _invitesOf(Map<String, dynamic> d) {
  return ((d['invites'] as List?) ?? const []).map((e) {
    final m = e as Map;
    return <String, int>{
      'from': (m['from'] as num).toInt(),
      'to': (m['to'] as num).toInt(),
    };
  }).toList();
}

/// Modifie les binômes / invitations dans une transaction (salle d'attente).
/// Quand les 4 joueurs sont là et que tous ont un binôme, la partie démarre.
Future<void> _teamTx(
  String gameId,
  String uid,
  void Function(
    int seat,
    List<int> partners,
    List<Map<String, int>> invites,
  ) change,
) async {
  final ref = _games.doc(gameId);
  await FirebaseFirestore.instance.runTransaction<void>((tx) async {
    final snap = await tx.get(ref);
    final d = snap.data();
    if (d == null || d['status'] != 'waiting' || d['teamMode'] != true) {
      return;
    }
    final players = _playersOf(d);
    final seat = players.indexWhere((p) => p['uid'] == uid);
    if (seat < 0) return;

    final partners = _partnersOf(d);
    final invites = _invitesOf(d);
    change(seat, partners, invites);

    final max = (d['maxPlayers'] as num).toInt();
    final paidList = ((d['paid'] as List?) ?? const []).map((e) => '$e').toList();
    final paidCount = players.where((p) => paidList.contains(p['uid'])).length;
    final ready = players.length >= max &&
        paidCount >= max &&
        partners.every((p) => p != -1);
    tx.update(ref, {
      'partners': partners,
      'invites': invites,
      if (ready) 'status': 'playing',
    });
  });
}

/// Rangée de choix (2/3/4, 1/2/3/4...). Si [enabled] est faux, la rangée
/// est grisée et on ne peut plus changer la valeur.
Widget _pickerRow(
  String title,
  List<int> values,
  int current,
  void Function(int) onPick, {
  bool enabled = true,
  String Function(int)? labelOf,
}) {
  return Opacity(
    opacity: enabled ? 1.0 : 0.45,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 15,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            for (final v in values)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: GestureDetector(
                    onTap: enabled ? () => onPick(v) : null,
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        color: v == current
                            ? const Color(0xFFFFC21A)
                            : Colors.white.withOpacity(0.12),
                      ),
                      child: Text(
                        labelOf != null ? labelOf(v) : '$v',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: v == current
                              ? const Color(0xFF1A1F3A)
                              : Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    ),
  );
}

Widget _sectionTitle(String text) {
  return Padding(
    padding: const EdgeInsets.only(top: 22, bottom: 8),
    child: Text(
      text,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 17,
        fontWeight: FontWeight.w800,
      ),
    ),
  );
}

Widget _switchRow(
  String title,
  String subtitle,
  bool value,
  void Function(bool) onChanged,
) {
  return SwitchListTile(
    contentPadding: EdgeInsets.zero,
    activeColor: const Color(0xFFFFC21A),
    title: Text(
      title,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 15,
        fontWeight: FontWeight.w800,
      ),
    ),
    subtitle: Text(
      subtitle,
      style: const TextStyle(color: Colors.white70, fontSize: 12),
    ),
    value: value,
    onChanged: onChanged,
  );
}

Widget _hint(String text) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Text(
      text,
      style: const TextStyle(color: Colors.white70, fontSize: 13),
    ),
  );
}

Widget _tile(
  String title,
  String subtitle,
  String buttonLabel,
  VoidCallback? onTap,
) {
  return Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(16),
      color: Colors.white.withOpacity(0.12),
      border: Border.all(color: Colors.white24),
    ),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
            ],
          ),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF22B14C),
            foregroundColor: Colors.white,
          ),
          onPressed: onTap,
          child: Text(buttonLabel),
        ),
      ],
    ),
  );
}

// ----------------------------------------------------------------------
// Salon : créer une partie, rejoindre une partie ouverte ou avec un code
// ----------------------------------------------------------------------

class OnlineLobbyScreen extends StatefulWidget {
  const OnlineLobbyScreen({super.key, this.joinId, this.startMode, this.quickPawns});

  /// Partie rapide : position 54 avec 1 ou 2 pions (ouvre directement les options).
  final int? quickPawns;

  /// « create » : options de création ouvertes ; « live » : parties en cours dépliées.
  final String? startMode;

  /// Partie à rejoindre dès l'ouverture (depuis la liste de la page du jeu).
  final String? joinId;

  @override
  State<OnlineLobbyScreen> createState() => _OnlineLobbyScreenState();
}

class _OnlineLobbyScreenState extends State<OnlineLobbyScreen> {
  int numPlayers = 2;
  int vsBots = 0; // 0 = autres joueurs ; 1 à 3 = jouer contre des bots
  int stake = Wallet.minStake;
  int pawnCount = 4;
  bool doorSafe = true;
  bool starSafe = true;
  bool capForced = true; // capture obligatoire (sinon facultative, avec pénalité si ratée)
  bool startOut = false; // pions déjà dehors au départ (pas besoin de 6)
  String variant = 'king'; // toujours 'king' (Ludo Prestige) : le Ludo Africain est supprimé
  bool startDoor = false; // pions sur la case de départ (pas besoin de 6)
  int autoSecs = 10; // délai du pilotage automatique (5, 10 ou 15 s)
  bool privateRoom = false;
  bool teamMode = false; // 2 contre 2 (4 joueurs seulement)
  bool doubleSeat = false; // équipe : je paie et je joue 2 places
  bool capturePay = false; // captures payantes
  int captureAmount = Wallet.minCapture; // montant par capture
  bool busy = false;
  bool optionsStep = false; // 2e page : options de jeu
  bool showOpen = true;  // liste « Parties ouvertes » dépliée
  bool showLive = false; // liste « Parties en cours » dépliée
  bool creating = false; // vrai : options de création affichées
  String? error;

  final TextEditingController codeCtrl = TextEditingController();

  late final String uid = FirebaseAuth.instance.currentUser?.uid ?? '';

  late final Stream<QuerySnapshot<Map<String, dynamic>>> openStream =
      _games.where('status', isEqualTo: 'waiting').limit(30).snapshots();
  late final Stream<QuerySnapshot<Map<String, dynamic>>> lateStream =
      _games.where('lateOpen', isEqualTo: true).limit(30).snapshots();
  late final Stream<QuerySnapshot<Map<String, dynamic>>> liveStream =
      _games.where('status', isEqualTo: 'playing').limit(30).snapshots();
  late final Stream<QuerySnapshot<Map<String, dynamic>>> mineStream =
      _games.where('uids', arrayContains: uid).snapshots();

  @override
  void initState() {
    super.initState();
    if (widget.startMode == 'create') creating = true;
    final qp = widget.quickPawns;
    if (qp != null) {
      creating = true;
      optionsStep = true;
      startOut = true;
      startDoor = false;
      pawnCount = qp == 1 ? 1 : 2;
    }
    if (widget.startMode == 'live') showLive = true;
    final j = widget.joinId;
    if (j != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _join(j);
      });
    }
  }

  @override
  void dispose() {
    codeCtrl.dispose();
    super.dispose();
  }

  void _openRoom(String id) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => OnlineGameRoom(gameId: id),
      ),
    );
  }

  /// Ouvre une partie en cours en tant que spectateur.
  void _watchRoom(String id) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => OnlineGameRoom(gameId: id, spectate: true),
      ),
    );
  }

  Future<int> _myBalance() async {
    final doc = FirebaseFirestore.instance.collection('users').doc(uid);
    // Cache d'abord (instantané) ; le serveur reste juge au moment de payer la mise.
    DocumentSnapshot<Map<String, dynamic>>? s;
    try {
      s = await doc.get(const GetOptions(source: Source.cache));
      if (!s.exists) s = null;
    } catch (_) {
      s = null;
    }
    s ??= await doc.get();
    final b = s.data()?['balance'];
    return b is num ? b.toInt() : 0;
  }

  Future<void> _create() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || busy || stake < 0) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      // Captures payantes : il faut aussi pouvoir payer au moins une capture.
      final nb = vsBots;
      if (nb == 0 && await hasOpenRoom('games')) {
        if (mounted) {
          setState(() => error = tr('Tu as déjà une partie en attente sur ce jeu. Termine-la ou annule-la avant d\'en créer une autre.',
              'You already have a waiting game for this game. Finish or cancel it before creating another.'));
        }
        return;
      }
      final dbl = nb == 0 && teamMode && numPlayers == 4 && doubleSeat;
      final needCreate = stake * (dbl ? 2 : 1) + (nb == 0 && capturePay ? captureAmount : 0);
      bool? useBonus = false;
      if (nb == 0 && !capturePay) {
        useBonus = await pickStakeSource(context, stake * (dbl ? 2 : 1));
        if (useBonus == null) {
          if (mounted) setState(() => busy = false);
          return;
        }
      }
      if (useBonus != true && await _myBalance() < needCreate) {
        if (mounted) {
          setState(() => error = capturePay
              ? tr('Solde insuffisant : il te faut au moins '
                  '${Wallet.format(needCreate)} (mise + une capture).',
                  'Insufficient balance: you need at least '
                  '${Wallet.format(needCreate)} (stake + one capture).')
              : tr('Solde insuffisant : il te faut au moins ${Wallet.format(stake)}.',
                  'Insufficient balance: you need at least ${Wallet.format(stake)}.'));
        }
        return;
      }
      final team = nb == 0 && teamMode && numPlayers == 4;
      final dbl2 = team && doubleSeat; // je joue 2 places (je paie 2 mises)
      // Position 54 : toujours 2 pions chacun.
      final pawns = startOut ? (pawnCount == 1 ? 1 : 2) : pawnCount;
      final ref = _games.doc(newGameId());
      final setF = ref.set({
        'hostUid': user.uid,
        'hostName': _displayName(user),
        'maxPlayers': nb > 0 ? nb + 1 : numPlayers,
        'pawnCount': pawns,
        'doorSafe': doorSafe,
        'starSafe': starSafe,
        'capOpt': !capForced,
        'startOut': startOut,
        'startDoor': startDoor,
        'variant': variant,
        'autoSecs': autoSecs,
        'private': nb > 0 ? true : privateRoom,
        'teamMode': team,
        'capturePay': nb == 0 && capturePay ? captureAmount : 0,
        'stake': stake,
        'paid': <String>[],
        'pot': 0,
        'partners': dbl2 ? [1, 0, -1, -1] : [-1, -1, -1, -1],
        'dbl': dbl2,
        'invites': <Map<String, int>>[],
        'code': _newCode(),
        'status': 'waiting',
        'players': [
          {'uid': user.uid, 'name': _displayName(user)},
          if (dbl2) {'uid': user.uid, 'name': _displayName(user)},
        ],
        'uids': [user.uid, if (dbl2) user.uid],
        'createdAt': FieldValue.serverTimestamp(),
        'p0': _startPawns(pawns, startOut, startDoor),
        'p1': _startPawns(pawns, startOut, startDoor),
        'p2': _startPawns(pawns, startOut, startDoor),
        'p3': _startPawns(pawns, startOut, startDoor),
        'cur': 0,
        'hasRolled': false,
        'dice': 1,
        'lastRoll': [1, 1, 1, 1],
        'msg': 'Touche ton dé ou glisse-le pour le lancer !',
        'over': false,
        'writer': '',
        'rev': 0,
      });
      if (!mounted) return;
      // La partie est visible tout de suite (écriture locale + serveur) : la salle
      // s'ouvre sans attendre ; la mise est validée en parallèle.
      final nav = Navigator.of(context);
      final payF = setF.then((_) => Wallet.payStake(ref.id));
      _openRoom(ref.id);
      payF.then<void>((_) async {
        if (nb > 0) {
          try {
            await Wallet.ludoPlayBots(ref.id, nb);
          } catch (e) {
            try {
              await Wallet.leaveGame(ref.id);
            } catch (_) {}
            nav.maybePop();
            if (mounted) setState(() => error = Wallet.errorText(e));
          }
        }
      }, onError: (Object e) async {
        try {
          await Wallet.leaveGame(ref.id);
        } catch (_) {}
        nav.maybePop();
        if (mounted) setState(() => error = Wallet.errorText(e));
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          error = "Impossible de créer la partie. Vérifie que Firestore est "
              "activé et que les règles autorisent les joueurs connectés.";
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _join(String id, {Map<String, dynamic>? known}) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final ref = _games.doc(id);
      // La partie et mon solde sont lus en même temps (un seul temps d'attente).
      final balanceF = _myBalance();
      // Les infos de la partie viennent de la liste déjà affichée : pas d'attente.
      final preData = known ?? (await ref.get()).data();
      final stakeNeed = (preData?['stake'] as num?)?.toInt() ?? 0;
      final captNeed = (preData?['capturePay'] as num?)?.toInt() ?? 0;
      final need = stakeNeed + captNeed;
      bool? useBonusJ = false;
      if (preData != null && stakeNeed > 0 && captNeed == 0 && mounted) {
        useBonusJ = await pickStakeSource(context, stakeNeed);
        if (useBonusJ == null) {
          if (mounted) setState(() => busy = false);
          return;
        }
      }
      if (useBonusJ != true && preData != null && need > 0 && await balanceF < need) {
        if (mounted) {
          await showInsufficientBalance(
            context,
            balance: await balanceF,
            stake: stakeNeed,
            fee: captNeed,
            feeLabel: tr('Prix d\'une capture :', 'One capture:'),
            game: 'Ludo',
            lines: [
              if (captNeed > 0)
                tr('💰 Prix par capture — ${Wallet.format(captNeed)} par capture',
                    '💰 Price per capture — ${Wallet.format(captNeed)} per capture'),
            ],
          );
        }
        return;
      }
      final result =
          await FirebaseFirestore.instance.runTransaction<String?>((tx) async {
        final snap = await tx.get(ref);
        final d = snap.data();
        if (d == null) return "Cette partie n'existe plus.";
        final players = _playersOf(d);
        if (players.any((p) => p['uid'] == user.uid)) return null;
        final max = (d['maxPlayers'] as num).toInt();
        if (d['status'] != 'waiting' || players.length >= max) {
          return 'Cette partie est déjà complète.';
        }
        players.add({'uid': user.uid, 'name': _displayName(user)});
        // La partie démarre quand tout le monde a payé sa mise (voir le
        // serveur) et, en équipe, quand les binômes sont formés.
        // Équipe avec un joueur à 2 places : les 2 autres sont binômes d'office.
        final dblRoom = d['dbl'] == true && d['teamMode'] == true;
        tx.update(ref, {
          'players': players,
          'uids': FieldValue.arrayUnion([user.uid]),
          if (dblRoom && players.length == 4) 'partners': [1, 0, 3, 2],
        });
        return null;
      });
      if (!mounted) return;
      if (result != null) {
        setState(() => error = result);
      } else {
        // La salle s'ouvre tout de suite ; la participation est validée en parallèle
        // (le solde n'est débité qu'au lancement de la partie).
        final nav = Navigator.of(context);
        final payF = Wallet.payStake(id);
        _openRoom(id);
        payF.then<void>((_) {}, onError: (Object e) async {
          try {
            await Wallet.leaveGame(id);
          } catch (_) {}
          nav.maybePop();
          if (mounted) setState(() => error = Wallet.errorText(e));
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Impossible de rejoindre la partie.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// Rejoindre une salle (privée ou non) grâce à son code.
  Future<void> _joinByCode() async {
    final code = codeCtrl.text.trim().toUpperCase();
    if (busy) return;
    if (code.length != 6) {
      setState(() => error = 'Entre le code à 6 caractères.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    String? id;
    try {
      final q = await _games.where('code', isEqualTo: code).limit(1).get();
      if (q.docs.isEmpty) {
        error = 'Aucune partie avec ce code.';
      } else {
        id = q.docs.first.id;
      }
    } catch (_) {
      error = 'Impossible de chercher la partie.';
    }
    if (mounted) setState(() => busy = false);
    if (id != null && mounted) await _join(id);
  }

  int _createdMs(QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final t = doc.data()['createdAt'];
    return t is Timestamp ? t.millisecondsSinceEpoch : 0;
  }

  Widget _mineSection() {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: mineStream,
      builder: (context, snap) {
        final docs = (snap.data?.docs ?? [])
            .where((d) => d.data()['status'] != 'finished')
            .toList()
          ..sort((a, b) => _createdMs(b).compareTo(_createdMs(a)));
        if (docs.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _sectionTitle('Mes parties'),
            for (final doc in docs)
              Builder(
                builder: (context) {
                  final d = doc.data();
                  final n = _playersOf(d).length;
                  final max = (d['maxPlayers'] as num).toInt();
                  final waiting = d['status'] == 'waiting';
                  final priv = d['private'] == true ? ' 🔒' : '';
                  final team = d['teamMode'] == true ? ' • 2v2' : '';
                  final when = _createdText(d['createdAt']);
                  return _tile(
                    tr("Partie de ${d['hostName']}$priv",
                        "${d['hostName']}'s game$priv"),
                    waiting
                        ? tr(
                            'En attente ($n/$max joueurs)$team${_stakeText(d)}$when',
                            'Waiting ($n/$max players)$team${_stakeText(d)}$when',
                          )
                        : tr(
                            'En cours$team${_stakeText(d)}$when',
                            'In progress$team${_stakeText(d)}$when',
                          ),
                    waiting ? 'Ouvrir' : 'Reprendre',
                    busy ? null : () => _openRoom(doc.id),
                  );
                },
              ),
          ],
        );
      },
    );
  }

  /// Bouton qui déplie / replie une liste de parties.
  Widget _listButton(String label, bool open, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: SizedBox(
        height: 50,
        child: ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.white.withOpacity(0.16),
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: Colors.white30),
            ),
          ),
          onPressed: onTap,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Icon(open ? Icons.expand_less : Icons.expand_more),
            ],
          ),
        ),
      ),
    );
  }

  Widget _openSection() {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: openStream,
      builder: (context, snap) {
        if (snap.hasError) {
          return _hint(
            'Impossible de charger les parties. Vérifie les règles Firestore.',
          );
        }
        if (!snap.hasData) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final docs = snap.data!.docs
            .where((d) => !((d.data()['uids'] as List?) ?? []).contains(uid))
            .where((d) => d.data()['private'] != true)
            .toList()
          ..sort((a, b) => _createdMs(b).compareTo(_createdMs(a)));
        if (docs.isEmpty) {
          return _hint('Aucune partie ouverte pour le moment. Crée la tienne !');
        }
        return Column(
          children: [
            for (final doc in docs)
              Builder(
                builder: (context) {
                  final d = doc.data();
                  final n = _playersOf(d).length;
                  final max = (d['maxPlayers'] as num).toInt();
                  final pawns = (d['pawnCount'] as num).toInt();
                  final team = d['teamMode'] == true ? ' • 2v2' : '';
                  final when = _createdText(d['createdAt']);
                  return _tile(
                    tr("Partie de ${d['hostName']}",
                        "${d['hostName']}'s game"),
                    tr(
                      '$n/$max joueurs • $pawns pion${pawns > 1 ? 's' : ''}$team${_stakeText(d)}$when',
                      '$n/$max players • $pawns pawn${pawns > 1 ? 's' : ''}$team${_stakeText(d)}$when',
                    ),
                    'Rejoindre',
                    busy ? null : () => _join(doc.id, known: d),
                  );
                },
              ),
          ],
        );
      },
    );
  }

  /// Parties lancées à moins de joueurs que de places : on peut encore entrer
  /// tant que personne n'a joué de 6.
  Widget _lateSection() {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: lateStream,
      builder: (context, snap) {
        final docs = (snap.data?.docs ?? [])
            .where((d) => !((d.data()['uids'] as List?) ?? []).contains(uid))
            .where((d) => d.data()['private'] != true)
            .where((d) => d.data()['status'] == 'playing' && d.data()['over'] != true)
            .toList()
          ..sort((a, b) => _createdMs(b).compareTo(_createdMs(a)));
        if (docs.isEmpty) return const SizedBox.shrink();
        return Column(
          children: [
            for (final doc in docs)
              Builder(
                builder: (context) {
                  final d = doc.data();
                  final n = _playersOf(d).length;
                  final cap = (d['lateCap'] as num?)?.toInt() ?? n;
                  return _tile(
                    tr("Partie de ${d['hostName']} · lancée",
                        "${d['hostName']}'s game · started"),
                    tr('$n/$cap joueurs • entre avant le 1er six${_stakeText(d)}',
                        '$n/$cap players • join before the first six${_stakeText(d)}'),
                    'Rejoindre',
                    busy ? null : () => _joinRunning(doc.id),
                  );
                },
              ),
          ],
        );
      },
    );
  }

  Future<void> _joinRunning(String id) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final balanceF = _myBalance();
      final pre = await _games.doc(id).get();
      final stakeNeed = (pre.data()?['stake'] as num?)?.toInt() ?? 0;
      final captNeed = (pre.data()?['capturePay'] as num?)?.toInt() ?? 0;
      final need = stakeNeed + captNeed;
      if (pre.exists && need > 0 && await balanceF < need) {
        if (mounted) {
          await showInsufficientBalance(
            context,
            balance: await balanceF,
            stake: stakeNeed,
            fee: captNeed,
            feeLabel: tr('Prix d\'une capture :', 'One capture:'),
            game: 'Ludo',
            lines: const [],
          );
        }
        return;
      }
      await Wallet.joinRunning(id, _displayName(user));
      if (mounted) _openRoom(id);
    } catch (e) {
      if (mounted) setState(() => error = Wallet.errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// Parties publiques en cours : on peut les regarder.
  Widget _liveSection() {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: liveStream,
      builder: (context, snap) {
        if (snap.hasError) {
          return _hint('Impossible de charger les parties en cours.');
        }
        if (!snap.hasData) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final docs = snap.data!.docs
            .where((d) => !((d.data()['uids'] as List?) ?? []).contains(uid))
            .where((d) => d.data()['private'] != true)
            .where((d) => d.data()['over'] != true)
            .toList()
          ..sort((a, b) => _createdMs(b).compareTo(_createdMs(a)));
        if (docs.isEmpty) {
          return _hint('Aucune partie en cours à regarder pour le moment.');
        }
        return Column(
          children: [
            for (final doc in docs)
              Builder(
                builder: (context) {
                  final d = doc.data();
                  final names = _playersOf(d).map((p) => _pname(p));
                  final team = d['teamMode'] == true ? ' • 2v2' : '';
                  final when = _createdText(d['createdAt']);
                  return _tile(
                    names.join(' vs '),
                    tr(
                      '${(d['maxPlayers'] as num).toInt()} joueurs$team${_stakeText(d)}$when',
                      '${(d['maxPlayers'] as num).toInt()} players$team${_stakeText(d)}$when',
                    ),
                    'Regarder',
                    () => _watchRoom(doc.id),
                  );
                },
              ),
          ],
        );
      },
    );
  }

  Widget _stakeSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 14),
        StreamBuilder<int>(
          stream: Wallet.watch(uid),
          builder: (context, s) => Text(
            tr(
              'Mise de chaque joueur · ton solde : ${Wallet.format(s.data ?? 0)}',
              "Each player's stake · your balance: ${Wallet.format(s.data ?? 0)}",
            ),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(height: 8),
        StakeField(
          stake: stake,
          players: numPlayers,
          onChanged: (v) => setState(() => stake = v),
        ),
      ],
    );
  }

  /// Montant payé à chaque capture (à partir de 100 FCFA).
  Widget _captureSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 4),
        Text(
          tr('Montant par capture (minimum ${Wallet.format(Wallet.minCapture)})',
              'Amount per capture (minimum ${Wallet.format(Wallet.minCapture)})'),
          style: const TextStyle(
            color: Colors.white,
            fontSize: 15,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final v in Wallet.captureAmounts)
              ChoiceChip(
                label: Text('$v'),
                selected: captureAmount == v,
                onSelected: (_) => setState(() => captureAmount = v),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          tr(
            'Chaque pion capturé : ${Wallet.format(captureAmount)} pris sur '
            'le solde du joueur capturé (ce qu\'il a, s\'il en a moins).',
            'Each captured pawn: ${Wallet.format(captureAmount)} taken from '
            'the captured player\'s balance (whatever they have, if less).',
          ),
          style: const TextStyle(color: Color(0xFFFFE082), fontSize: 13),
        ),
      ],
    );
  }

  Widget _codeSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('Rejoindre avec un code'),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: codeCtrl,
                textCapitalization: TextCapitalization.characters,
                maxLength: 6,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  letterSpacing: 4,
                ),
                cursorColor: const Color(0xFFFFC21A),
                decoration: InputDecoration(
                  counterText: '',
                  hintText: 'CODE',
                  hintStyle: const TextStyle(color: Colors.white38),
                  filled: true,
                  fillColor: Colors.white.withOpacity(0.12),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: Colors.white30),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide:
                        const BorderSide(color: Color(0xFFFFC21A), width: 2),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              height: 56,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF22B14C),
                  foregroundColor: Colors.white,
                ),
                onPressed: busy ? null : _joinByCode,
                child: const Text('Rejoindre'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: _bg,
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            children: [
              Row(
                children: [
                  IconButton(
                    onPressed: () => optionsStep
                        ? setState(() => optionsStep = false)
                        : (creating
                            ? setState(() => creating = false)
                            : Navigator.of(context).pop()),
                    icon: const Icon(Icons.arrow_back, color: Colors.white),
                  ),
                  const Text(
                    'Parties en ligne',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              if (!optionsStep && !creating) const OnlineNowStrip(game: 'ludo'),
              if (optionsStep) ...[
              _sectionTitle('Options de jeu'),
              _switchRow(
                'Protection des portes',
                'Un pion sur une case de départ ne peut pas être capturé',
                doorSafe,
                (v) => setState(() => doorSafe = v),
              ),
              _switchRow(
                'Protection des étoiles',
                'Un pion sur une étoile ne peut pas être capturé',
                starSafe,
                (v) => setState(() => starSafe = v),
              ),
              _switchRow(
                'Position 54',
                'Les pions démarrent déjà sur le plateau, près du centre : '
                    "pas besoin de 6 au début. Un pion capturé a besoin d'un "
                    '6 pour ressortir. Se joue avec 2 pions chacun.',
                startOut,
                (v) => setState(() {
                  startOut = v;
                  if (v) {
                    pawnCount = 2;
                    startDoor = false;
                  }
                }),
              ),
              _switchRow(
                'Départ sur la case de départ',
                'Les pions démarrent déjà sur leur case de départ : pas '
                    "besoin de 6 au début. Un pion capturé retourne à la base "
                    'et a besoin d\'un 6 pour ressortir.',
                startDoor,
                (v) => setState(() {
                  startDoor = v;
                  if (v) startOut = false;
                }),
              ),
              const SizedBox(height: 12),
              _sectionTitle(tr('Temps par tour avant le pilotage automatique',
                  'Time per turn before auto-pilot')),
              Wrap(
                spacing: 8,
                children: [
                  for (final v in const [5, 10, 15])
                    ChoiceChip(
                      label: Text('$v s'),
                      selected: autoSecs == v,
                      onSelected: (_) => setState(() => autoSecs = v),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 50,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF22B14C),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: busy ? null : _create,
                  child: Text(
                    busy ? 'Patiente...' : 'Créer la partie',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    error!,
                    style: const TextStyle(
                      color: Color(0xFFFF8A80),
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ] else if (!creating) ...[
              lobbyHeader(context,
                  emoji: '🎲', title: 'Ludo', live: liveStream, codeCtrl: codeCtrl, onJoinCode: () {
                if (!busy) _joinByCode();
              }),
              const JackpotBanner(),
              lobbyCreateButton(() => setState(() => creating = true)),
              _mineSection(),
              lobbySectionTitle('🎲 Parties ouvertes'),
              _openSection(),
              _lateSection(),
              lobbySectionTitle('👀 Parties en cours'),
              _liveSection(),
              ] else ...[
              lobbyBackButton(() => setState(() => creating = false)),
              const JackpotBanner(),
              _sectionTitle('Créer une partie'),
              if (vsBots == 0) ...[
              _pickerRow(
                'Joueurs (ou 2v2 = 2 contre 2)',
                const [2, 3, 4, 5],
                (numPlayers == 4 && teamMode) ? 5 : numPlayers,
                (v) => setState(() {
                  if (v == 5) {
                    numPlayers = 4;
                    teamMode = true;
                  } else {
                    numPlayers = v;
                    teamMode = false;
                    doubleSeat = false;
                  }
                }),
                labelOf: (v) => v == 5 ? '2v2' : '$v',
              ),
              if (numPlayers == 4 && teamMode)
                _hint('2 contre 2 : 4 joueurs en 2 équipes. Les binômes se choisissent dans la salle d\'attente et ne se capturent pas.'),
              const SizedBox(height: 14),
              ],
              _pickerRow(
                'Nombre de pions par joueur',
                const [1, 2, 3, 4],
                pawnCount,
                (v) => setState(() => pawnCount = v),
                enabled: !startOut,
              ),
              if (startOut)
                _hint('Position 54 : la partie se joue avec 1 ou 2 pions chacun.'),
              if (startOut)
                _pickerRow(
                  'Position 54 : pions par joueur',
                  const [1, 2],
                  pawnCount == 1 ? 1 : 2,
                  (v) => setState(() => pawnCount = v),
                ),
              _stakeSection(),
              const SizedBox(height: 6),
              _switchRow(
                'Capture obligatoire',
                capForced
                    ? 'Tu dois capturer quand c\'est possible.'
                    : 'Capture facultative : si tu rates une capture, le jeu la joue à ta '
                        'place et tu dois doubler ta mise (ajoutée à la cagnotte) '
                        'ou perdre par forfait.',
                capForced,
                (v) => setState(() => capForced = v),
              ),
              _switchRow(
                'Captures payantes',
                'Chaque pion capturé rapporte de l\'argent au joueur qui '
                    'capture, pris sur le solde du joueur capturé.',
                capturePay,
                (v) => setState(() => capturePay = v),
              ),
              if (capturePay) _captureSection(),
              if (numPlayers == 4 && teamMode)
                _switchRow(
                  'Je joue les 2 cases de mon équipe',
                  'Tu paies 2 mises et tu joues toi-même les 2 couleurs de '
                      'ton équipe. Les 2 autres places sont pour 2 autres joueurs.',
                  doubleSeat,
                  (v) => setState(() => doubleSeat = v),
                ),
              _switchRow(
                'Partie privée',
                'Invisible dans la liste : on la rejoint avec un code',
                privateRoom,
                (v) => setState(() => privateRoom = v),
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 50,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF22B14C),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () => setState(() {
                    error = null;
                    optionsStep = true;
                  }),
                  child: Text(
                    tr('Suivant', 'Next'),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    error!,
                    style: const TextStyle(
                      color: Color(0xFFFF8A80),
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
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

// ----------------------------------------------------------------------
// Salle d'une partie : attente des joueurs, puis plateau de jeu
// ----------------------------------------------------------------------

class OnlineGameRoom extends StatelessWidget {
  const OnlineGameRoom({
    super.key,
    required this.gameId,
    this.spectate = false,
    this.adminView = false,
    this.replay,
  });

  final ReplayController? replay;
  final String gameId;

  /// Vrai : on regarde la partie sans y participer.
  final bool spectate;

  /// Vrai : l'administrateur revoit une partie (en cours ou terminée).
  final bool adminView;

  Widget _info(BuildContext context, String text, {bool loading = false}) {
    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: _bg,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (loading) const CircularProgressIndicator(),
                if (text.isNotEmpty)
                  Text(
                    text,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 16),
                  ),
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Retour'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _leave(
    BuildContext context,
    Map<String, dynamic> d,
    String uid,
  ) async {
    Navigator.of(context).pop();
    try {
      await Wallet.leaveGame(gameId); // la mise est remboursée
    } catch (_) {}
  }

  Widget _codeCard(BuildContext context, Map<String, dynamic> d) {
    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF3A63D8), Color(0xFF1B3FA8)],
        ),
        border: Border.all(color: const Color(0xFFFFC21A), width: 2),
        boxShadow: const [
          BoxShadow(color: Color(0xFF0E2272), offset: Offset(0, 5)),
          BoxShadow(color: Colors.black38, blurRadius: 10, offset: Offset(0, 8)),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  d['private'] == true
                      ? 'Code de la salle privée'
                      : 'Code de la salle',
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
                Text(
                  '${d['code']}',
                  style: const TextStyle(
                    color: Color(0xFFFFC21A),
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 6,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.copy, color: Colors.white),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: '${d['code']}'));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Code copié')),
              );
            },
          ),
        ],
      ),
    );
  }

  /// Section « Binômes » de la salle d'attente (mode 2 contre 2).
  /// Chaque joueur peut inviter un autre joueur libre ; l'invité
  /// accepte ou refuse depuis son propre téléphone.
  Widget _teamSection(
    BuildContext context,
    Map<String, dynamic> d,
    List<Map<String, dynamic>> players,
    String uid,
  ) {
    final me = players.indexWhere((p) => p['uid'] == uid);
    if (me < 0) return const SizedBox.shrink();

    final partners = _partnersOf(d);
    final invites = _invitesOf(d);
    String nameOfSeat(int s) =>
        s >= 0 && s < players.length ? '${players[s]['name']}' : '?';

    TextStyle white([double size = 14, FontWeight w = FontWeight.w700]) =>
        TextStyle(color: Colors.white, fontSize: size, fontWeight: w);

    Widget card(List<Widget> children) => Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            color: Colors.white.withOpacity(0.12),
            border: Border.all(color: Colors.white24),
          ),
          child: Row(children: children),
        );

    void run(
      void Function(
        int seat,
        List<int> partners,
        List<Map<String, int>> invites,
      ) change, {
      bool notify = false,
    }) {
      _teamTx(gameId, uid, change).then((_) {
        // Notification push à l'invité (sans effet s'il n'a pas activé les notifications).
        if (notify) Wallet.notifyInvite(gameId).catchError((_) => <String, dynamic>{});
      }).catchError((_) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Action impossible. Réessaie.')),
          );
        }
      });
    }

    final widgets = <Widget>[
      const SizedBox(height: 6),
      const Text(
        'Binômes (2 contre 2)',
        style: TextStyle(
          color: Colors.white,
          fontSize: 16,
          fontWeight: FontWeight.w800,
        ),
      ),
      const SizedBox(height: 8),
    ];

    if (partners[me] != -1) {
      // J'ai déjà un binôme.
      widgets.add(
        card([
          Expanded(
            child: Text(
              tr('🤝 Ton binôme : ${nameOfSeat(partners[me])}',
                  '🤝 Your partner: ${nameOfSeat(partners[me])}'),
              style: white(),
            ),
          ),
          if (d['dbl'] != true) // joueur à 2 places : binôme fixe
            TextButton(
              onPressed: () => run((seat, p, inv) {
                final m = p[seat];
                p[seat] = -1;
                if (m != -1) p[m] = -1;
              }),
              child: const Text('Annuler'),
            ),
        ]),
      );
    } else {
      // Invitations reçues : accepter ou refuser.
      for (final inv in invites.where((i) => i['to'] == me)) {
        final from = inv['from']!;
        if (partners[from] != -1) continue;
        widgets.add(
          _InviteBanner(
            key: ValueKey('inv-$from'),
            text: tr("${nameOfSeat(from)} t'invite comme binôme !",
                '${nameOfSeat(from)} invites you as a partner!'),
            onRefuse: () => run((seat, p, i) {
              i.removeWhere(
                (x) => x['from'] == from && x['to'] == seat,
              );
            }),
            onAccept: () => run((seat, p, i) {
              final valid = p[seat] == -1 &&
                  p[from] == -1 &&
                  i.any((x) => x['from'] == from && x['to'] == seat);
              if (!valid) return;
              p[seat] = from;
              p[from] = seat;
              i.removeWhere(
                (x) =>
                    x['from'] == seat ||
                    x['to'] == seat ||
                    x['from'] == from ||
                    x['to'] == from,
              );
            }),
          ),
        );
      }

      // Inviter les autres joueurs encore libres.
      for (int s = 0; s < players.length; s++) {
        if (s == me || partners[s] != -1) continue;
        final sent = invites.any((i) => i['from'] == me && i['to'] == s);
        widgets.add(
          card([
            CircleAvatar(radius: 8, backgroundColor: _seatPalette[s]),
            const SizedBox(width: 10),
            Expanded(child: Text(nameOfSeat(s), style: white())),
            sent
                ? TextButton(
                    onPressed: () => run((seat, p, i) {
                      i.removeWhere(
                        (x) => x['from'] == seat && x['to'] == s,
                      );
                    }),
                    child: const Text('Invitation envoyée · Annuler'),
                  )
                : TextButton(
                    onPressed: () => run((seat, p, i) {
                      if (p[seat] != -1 || p[s] != -1) return;
                      // Une seule invitation envoyée à la fois.
                      i.removeWhere((x) => x['from'] == seat);
                      i.add({'from': seat, 'to': s});
                    }, notify: true),
                    child: const Text('Inviter'),
                  ),
          ]),
        );
      }

      if (players.length < 2) {
        widgets.add(
          const Text(
            "Attends que d'autres joueurs rejoignent pour inviter un binôme.",
            style: TextStyle(color: Colors.white70, fontSize: 12),
          ),
        );
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: widgets,
    );
  }

  Widget _waiting(
    BuildContext context,
    Map<String, dynamic> d,
    List<Map<String, dynamic>> players,
    String uid,
  ) {
    final max = (d['maxPlayers'] as num).toInt();
    final pawns = (d['pawnCount'] as num).toInt();
    final colors = _colorsFor(max);
    final teamOn = d['teamMode'] == true;
    final partners = _partnersOf(d);
    final stake = (d['stake'] as num?)?.toInt() ?? 0;
    // Cagnotte finale : mise x nombre de joueurs de la salle.
    final pot = stake * max;
    final capturePay = (d['capturePay'] as num?)?.toInt() ?? 0;
    final paid = ((d['paid'] as List?) ?? const []).map((e) => '$e').toList();
    final mySeats = players.where((p) => p['uid'] == uid).length;
    final myStake = stake * (mySeats > 0 ? mySeats : 1); // 2 places = 2 mises
    final paidSeats = players.where((p) => paid.contains(p['uid'])).length;
    final createdLabel =
        _createdText(d['createdAt']).replaceFirst(' • ', '');

    return Scaffold(
      body: KatikaBackdrop(
        vivid: true,
        child: SafeArea(
          // Tout tient à l'écran, sans défilement : le contenu est réduit si besoin.
          child: LayoutBuilder(
            builder: (context, box) => FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.topCenter,
            child: SizedBox(
            width: box.maxWidth,
            child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      backgroundColor: const Color(0xFF14267A).withOpacity(0.7),
                      side: BorderSide.none,
                      shape: const StadiumBorder(),
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
                    ),
                    onPressed: () => _leave(context, d, uid),
                    child: Text(
                      d['hostUid'] == uid ? tr('Annuler', 'Cancel') : tr('Quitter', 'Leave'),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
                Center(
                  child: Column(
                    children: [
                      Text(
                        tr('RECHERCHE', 'SEARCHING'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 30,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 3,
                          shadows: [Shadow(color: Colors.black38, blurRadius: 6, offset: Offset(0, 2))],
                        ),
                      ),
                      Text(
                        tr('des joueurs...', 'for players...'),
                        style: const TextStyle(color: Colors.white70, fontSize: 16),
                      ),
                      const SizedBox(height: 14),
                      SearchRing(
                        since: d['createdAt'] is Timestamp
                            ? (d['createdAt'] as Timestamp).toDate()
                            : null,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        tr('${players.length} / $max joueurs', '${players.length} / $max players'),
                        style: const TextStyle(
                            color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 14,
                        runSpacing: 10,
                        children: [
                          for (int i = 0; i < max; i++)
                            SeatAvatar(
                              name: i < players.length ? _pname(players[i]) : null,
                              color: _seatPalette[colors[i]],
                              me: i < players.length && players[i]['uid'] == uid,
                              bot: i < players.length &&
                                  '${players[i]['uid']}'.startsWith('bot_'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  tr(
                    '${players.length}/$max joueurs • $pawns pion${pawns > 1 ? 's' : ''} chacun'
                    '${teamOn ? ' • 2 contre 2' : ''}'
                    '${d['startOut'] == true ? ' • position 54' : ''}'
                    '${d['startDoor'] == true ? ' • départ case départ' : ''}'
                    ' • Ludo Prestige',
                    '${players.length}/$max players • $pawns pawn${pawns > 1 ? 's' : ''} each'
                    '${teamOn ? ' • 2 vs 2' : ''}'
                    '${d['startOut'] == true ? ' • position 54' : ''}'
                    '${d['startDoor'] == true ? ' • start square' : ''}',
                  ),
                  style: const TextStyle(color: Colors.white70, fontSize: 14),
                ),
                if (createdLabel.isNotEmpty)
                  Text(
                    tr('Créée le $createdLabel', 'Created on $createdLabel'),
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                const SizedBox(height: 4),
                Text(
                  teamOn
                      ? 'Le créateur lance la partie. En équipe (2 contre 2), '
                          'il faut les 4 joueurs et les binômes formés.'
                      : "Le créateur lance la partie quand il veut, dès 2 "
                          "joueurs (même si la salle n'est pas pleine).",
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
                if (d['hasBots'] == true)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      tr('🤖 Des joueurs virtuels (badge « Bot ») complètent cette table.',
                          '🤖 Virtual players (marked “Bot”) are filling this table.'),
                      style: const TextStyle(color: Color(0xFFFFE082), fontSize: 12, fontWeight: FontWeight.w800),
                    ),
                  ),
                if (d['hostUid'] == uid && players.length < max)
                  _KvpFiller(gameId: gameId, createdAt: d['createdAt']),
                if (d['stake'] != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    stake > 0
                        ? tr(
                            'Mise : ${Wallet.format(stake)} • '
                            'Cagnotte : ${Wallet.format(pot)} '
                            '(gain ${Wallet.format(Wallet.prize(pot))})'
                            '${capturePay > 0 ? '\nCapture payante : ${Wallet.format(capturePay)} par pion' : ''}',
                            'Stake: ${Wallet.format(stake)} • '
                            'Pot: ${Wallet.format(pot)} '
                            '(prize ${Wallet.format(Wallet.prize(pot))})',
                          )
                        : 'Partie gratuite',
                    style: const TextStyle(
                      color: Color(0xFFFFE082),
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (!paid.contains(uid))
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF22B14C),
                          foregroundColor: Colors.white,
                        ),
                        onPressed: () async {
                          try {
                            await Wallet.payStake(gameId);
                          } catch (e) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(Wallet.errorText(e))),
                              );
                            }
                          }
                        },
                        child: Text(
                          stake > 0
                              ? tr('Valider ma mise (${Wallet.format(myStake)}) · débitée au lancement',
                                  'Confirm my stake (${Wallet.format(myStake)}) · charged at start')
                              : 'Valider ma participation',
                        ),
                      ),
                    ),
                ],
                WaitingBell(collection: 'games', gameId: gameId),
                HostStartButton(
                  gameId: gameId,
                  isHost: d['hostUid'] == uid,
                  playerCount: players.length,
                  paidCount: paidSeats,
                  autoStart: d['auto'] == true && players.length >= ((d['maxPlayers'] as num?)?.toInt() ?? 99),
                ),
                if (d['code'] != null) _codeCard(context, d),
                ShareMenuButton(collection: 'games', gameId: gameId),
                const SizedBox(height: 12),
                if (teamOn) _teamSection(context, d, players, uid),
                const SizedBox(height: 20),
                if (stake > 0)
                  Center(
                    child: Column(
                      children: [
                        const PotChest(size: 190),
                        Transform.translate(
                          offset: const Offset(0, -14),
                          child: PotBadge(amount: Wallet.format(pot)),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            ),
            ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return _info(context, 'Tu dois être connecté.');

    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _games.doc(gameId).snapshots(),
      builder: (context, snap) {
        if (snap.hasError) {
          return _info(context, 'Erreur de connexion à la partie.');
        }
        if (!snap.hasData) return _info(context, '', loading: true);

        final d = snap.data!.data();
        if (d == null) return _info(context, "Cette partie n'existe plus.");
        if (spectate && replay == null && !adminView) {
          final nx = d['nextGame'];
          spectatorFollow(context, nx, () => OnlineGameRoom(gameId: '$nx', spectate: true));
        }

        final players = _playersOf(d);
        final seat = replay != null
            ? -1
            : players.indexWhere((p) => p['uid'] == user.uid);

        if (spectate && seat < 0) {
          final okStatus = d['status'] == 'playing' ||
              (adminView && d['status'] == 'finished');
          if (!okStatus) {
            return _info(context, d['status'] == 'waiting'
                ? 'La nouvelle partie va bientôt commencer…'
                : "Cette partie n'est pas (ou plus) en cours.");
          }
          return LudoGame(
            key: ValueKey('watch_$gameId'),
            numPlayers: (d['maxPlayers'] as num).toInt(),
            pawnCount: (d['pawnCount'] as num).toInt(),
            doorSafe: d['doorSafe'] != false,
            starSafe: d['starSafe'] != false,
            startOut: d['startOut'] == true,
            startDoor: d['startDoor'] == true,
            autoSecs: (d['autoSecs'] as num?)?.toInt() ?? 10,
            stake: (d['stake'] as num?)?.toInt() ?? 0,
            partners: d['teamMode'] == true ? _partnersOf(d) : null,
            online: OnlineSession(
              gameId: gameId,
              uid: user.uid,
              mySeat: -1,
              spectator: true,
              replay: replay,
              names: [for (final p in players) _pname(p)],
              uids: [for (final p in players) '${p['uid']}'],
            ),
          );
        }

        if (seat < 0) {
          return _info(context, 'Tu ne fais pas partie de cette partie.');
        }

        if (d['status'] == 'waiting') {
          return JoinBell(
            count: players.length,
            isHost: d['hostUid'] == user.uid,
            child: _waiting(context, d, players, user.uid),
          );
        }

        return LudoGame(
          key: ValueKey('game_${gameId}_${(d['maxPlayers'] as num).toInt()}'),
          numPlayers: (d['maxPlayers'] as num).toInt(),
          pawnCount: (d['pawnCount'] as num).toInt(),
          doorSafe: d['doorSafe'] != false,
          starSafe: d['starSafe'] != false,
          startOut: d['startOut'] == true,
            startDoor: d['startDoor'] == true,
          autoSecs: (d['autoSecs'] as num?)?.toInt() ?? 10,
          stake: (d['stake'] as num?)?.toInt() ?? 0,
          partners: d['teamMode'] == true ? _partnersOf(d) : null,
          online: OnlineSession(
            gameId: gameId,
            uid: user.uid,
            mySeat: seat,
            names: [for (final p in players) _pname(p)],
            uids: [for (final p in players) '${p['uid']}'],
          ),
        );
      },
    );
  }
}


/// Après 30 à 55 s d'attente, le créateur demande au serveur de compléter la table avec des
/// joueurs virtuels (le serveur décide : option activée, mise ≤ 1000 FCFA, profils libres, un bot à la fois).
class _KvpFiller extends StatefulWidget {
  const _KvpFiller({required this.gameId, required this.createdAt});

  final String gameId;
  final dynamic createdAt;

  @override
  State<_KvpFiller> createState() => _KvpFillerState();
}

class _KvpFillerState extends State<_KvpFiller> {
  Timer? _t;
  bool _stop = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 6), (_) => _check());
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    if (_stop || _busy || !mounted) return;
    final c = widget.createdAt;
    if (c is! Timestamp) return;
    if (DateTime.now().difference(c.toDate()).inSeconds < 28) return;
    _busy = true;
    try {
      final r = await Wallet.kvpFill(widget.gameId);
      final reason = '${r['reason'] ?? ''}';
      if (reason == 'off' || reason == 'mode' || reason == 'srv') _stop = true;
    } catch (_) {
      _stop = true;
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// Invitation de binôme : grande bannière dorée qui pulse, impossible à rater.
class _InviteBanner extends StatefulWidget {
  const _InviteBanner({
    super.key,
    required this.text,
    required this.onAccept,
    required this.onRefuse,
  });

  final String text;
  final VoidCallback onAccept;
  final VoidCallback onRefuse;

  @override
  State<_InviteBanner> createState() => _InviteBannerState();
}

class _InviteBannerState extends State<_InviteBanner> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat(reverse: true);

  @override
  void initState() {
    super.initState();
    try {
      HapticFeedback.heavyImpact();
      SystemSound.play(SystemSoundType.alert);
    } catch (_) {}
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = _c.value;
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFF7A4A00),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFFFC21A), width: 3),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFFFFC21A).withOpacity(0.35 + 0.45 * t),
                blurRadius: 10 + 16 * t,
                spreadRadius: 1 + 3 * t,
              ),
            ],
          ),
          child: Column(children: [
            Text(
              '🔔 ${widget.text}',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: SizedBox(
                  height: 50,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white70, width: 2),
                    ),
                    onPressed: widget.onRefuse,
                    child: Text(tr('Refuser', 'Decline'), style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: SizedBox(
                  height: 50,
                  child: FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFF1FA34A)),
                    onPressed: widget.onAccept,
                    child: Text('✅ ${tr('Accepter', 'Accept')}',
                        style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
                  ),
                ),
              ),
            ]),
          ]),
        );
      },
    );
  }
}
