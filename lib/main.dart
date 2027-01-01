import 'dart:async';
import 'dart:convert' show jsonEncode;
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart' show HapticFeedback, Clipboard, ClipboardData;
import 'package:url_launcher/url_launcher.dart';
import 'cashier_screen.dart';
import 'tx_history_screen.dart';
import 'help_screen.dart';

import 'accounts.dart';
import 'admin_dashboard.dart';
import 'admin_home.dart';
import 'base_logos.dart';
import 'deposit_screen.dart';
import 'transfer_screen.dart';
import 'tournaments_screen.dart';
import 'cartes.dart';
import 'paris_screen.dart';
import 'deux_des.dart';
import 'game_hub.dart';
import 'game_chat.dart';
import 'dice3d.dart';
import 'jackpot_live.dart';
import 'lang.dart';
import 'ludo6.dart';
import 'ludo6_online.dart';
import 'online.dart';
import 'online_screen.dart';
import 'painters.dart';
import 'rejouer.dart';
import 'promo_screen.dart';
import 'profile_screen.dart';
import 'share_game.dart';
import 'backdrop.dart';
import 'damier.dart';
import 'hilo.dart';
import 'flight.dart';
import 'roulette.dart';
import 'shop_aviator.dart';
import 'table_menu.dart';
import 'table_mode.dart';
import 'video_poker.dart';
import 'connection_watch.dart';
import 'replay.dart' show MyGamesScreen;
import 'shop.dart' show diceSkinColor;
import 'dice_ui.dart';
import 'ludo_bets.dart';
import 'local_alerts.dart';
import 'password_screen.dart';
import 'player_stats.dart';
import 'update_check.dart';
import 'zone_screens.dart';
import 'push_setup.dart';
import 'app_notices.dart';
import 'stake_field.dart';
import 'firebase_web.dart';
import 'rules.dart';
import 'promo_link.dart';
import 'whatsapp_group.dart';
import 'withdraw_screen.dart';

// Hi-Lo masqué pour le moment (remettre à true pour le réactiver).
const bool kHiLoOn = false;

/// Vrai si Firebase a démarré correctement (sinon : pas de jeu en ligne).
bool firebaseReady = false;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Lien promo « ?ref=CODE » : lu en même temps que Firebase démarre (pas l'un après l'autre).
  final promo = PromoLink.capture().catchError((_) {});
  try {
    await Firebase.initializeApp(
      options: kIsWeb ? kWebFirebaseOptions : null,
    );
    firebaseReady = true;
  } catch (_) {
    // L'appli s'ouvre quand même : le mode présentiel reste jouable.
    firebaseReady = false;
  }
  await promo;
  runApp(const LudoProApp());
  // Avis (gains de paris, notifications) : démarrés après l'affichage, jamais bloquants.
  if (firebaseReady) {
    Future<void>.delayed(const Duration(seconds: 2), () {
      try {
        AppNotices.start();
      } catch (_) {}
    });
  }
}

/// Éclaircit (amount > 0) ou assombrit (amount < 0) une couleur.
Color shade(Color color, double amount) {
  final hsl = HSLColor.fromColor(color);
  final lightness = (hsl.lightness + amount).clamp(0.0, 1.0).toDouble();
  return hsl.withLightness(lightness).toColor();
}

/// Liens directs vers chaque jeu : https://…/?jeu=<nom>  (voir [kJeuLiens]).
/// Écran de salle de jeux (roue seule, sans compte) : https://…/?ecran=<code d'activation de la caisse>
const Map<String, String> kJeuLiens = {
  'ludo': 'Ludo en ligne',
  'ludo-local': 'Ludo présentiel',
  'ludo6': 'Ludo 5 joueurs',
  'table': 'Table Prestige',
  'deuxdes': 'Deux dés en ligne',
  'deuxdes-local': 'Deux dés présentiel',
  'damier': 'Damier en ligne',
  'damier-local': 'Damier présentiel',
  'tiah': 'TIAH en ligne',
  'tiah-local': 'TIAH présentiel',
  'boubayah': 'BOUBAYAH en ligne',
  'boubayah-local': 'BOUBAYAH présentiel',
  'tchek': 'TCHEK GAMES',
  'fapfap': 'FAP-FAP',
  'anticote': 'ANTI-COTE',
  'aviator': 'AVIATOR PRESTIGE',
  'roulette': 'PRESTIGE ROULETTE',
  'poker': 'VIDEO POKER PRESTIGE',
};

Widget Function(BuildContext)? _jeuPage(String k) {
  switch (k) {
    case 'ludo':
      return (_) => const OnlineLobbyScreen();
    case 'ludo-local':
      return (_) => const SetupScreen();
    case 'ludo6':
      return (_) => const Ludo6Page();
    case 'table':
      return (_) => TablePage(games: _tableGames());
    case 'deuxdes':
      return (_) => const DeuxDesOnlineEntry();
    case 'deuxdes-local':
      return (_) => const DeuxDesLocalEntry();
    case 'damier':
      return (_) => const DamierOnlineEntry();
    case 'damier-local':
      return (_) => const DamierLocalEntry();
    case 'tiah':
      return (_) => const CardsOnlineHub(game: 'tiah');
    case 'tiah-local':
      return (_) => const TiahLocalPage();
    case 'boubayah':
      return (_) => const CardsOnlineHub(game: 'boubayah');
    case 'boubayah-local':
      return (_) => const BoubayahLocalPage();
    case 'tchek':
      return (_) => const CardsOnlineHub(game: 'tchek');
    case 'fapfap':
      return (_) => const CardsOnlineHub(game: 'fapfap');
    case 'anticote':
      return (_) => const CardsOnlineHub(game: 'anticote');
    case 'aviator':
      return (_) => const FlightPage();
    case 'roulette':
      return (_) => const RoulettePage();
    case 'poker':
      return (_) => const VideoPokerPage();
  }
  return null;
}

/// Ouvre directement un jeu (?jeu=nom) ou l'écran de salle de jeux (?ecran=code) selon l'adresse.
class _JeuLinkGate extends StatefulWidget {
  const _JeuLinkGate({required this.child});
  final Widget child;
  @override
  State<_JeuLinkGate> createState() => _JeuLinkGateState();
}

class _JeuLinkGateState extends State<_JeuLinkGate> {
  String? _ecran;
  String? _salleAv;
  String? _jeu;

  @override
  void initState() {
    super.initState();
    if (!kIsWeb) return;
    try {
      final q = Uri.base.queryParameters;
      if (q.containsKey('ecran')) {
        _ecran = q['ecran'] ?? '';
      } else if (q.containsKey('salleaviator')) {
        _salleAv = q['salleaviator'] ?? '';
      } else if (q.containsKey('salle')) {
        final code = q['salle'] ?? '';
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          Navigator.of(context).push(MaterialPageRoute<void>(builder: (c) => ShopSeatEntry(code: code)));
        });
      } else if (_jeuPage((q['jeu'] ?? '').toLowerCase()) != null) {
        _jeu = (q['jeu'] ?? '').toLowerCase();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final page = _jeuPage(_jeu!)!;
          final loggedIn = !firebaseReady || FirebaseAuth.instance.currentUser != null;
          Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (c) => loggedIn ? page(c) : OnlineScreen(onSignedIn: page)));
        });
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (_salleAv != null) return ShopBoardEntry(code: _salleAv!);
    return _ecran != null ? RouletteDisplayEntry(code: _ecran!) : widget.child;
  }
}

class LudoProApp extends StatelessWidget {
  const LudoProApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      scaffoldMessengerKey: kMessengerKey,
      title: 'Ludo Prestige · Dés et Ludo by CKY',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        fontFamily: 'Roboto',
        scaffoldBackgroundColor: const Color(0xFF061A66),
      ),
      // Ordinateur / grand écran : l'application garde la forme d'un téléphone, centrée, pour que
      // tous les jeux soient visibles d'un coup, sans avoir à faire défiler ni bouger la souris.
      navigatorObservers: [_HomeRouteObserver()],
      builder: (context, child) => ConnectionWatch(child: _UiClick(child: _appFrame(context, child))),
      home: const _JeuLinkGate(child: SharedLinkGate(child: CashierGate(child: CityGate(child: HomeScreen())))),
    );
  }

  Widget _appFrame(BuildContext context, Widget? child) {
        final mq = MediaQuery.of(context);
        if (child == null || mq.size.width <= 700) return child ?? const SizedBox.shrink();
        // Accueil : on profite de la largeur (jeux sur 4 colonnes). Autres écrans : colonne de téléphone.
        return ValueListenableBuilder<bool>(
          valueListenable: _homeOnTop,
          builder: (context, onHome, _) {
            // Hors accueil : forme de téléphone qui remplit la hauteur de l'écran (ratio ~0,62). Sur un écran
            // vertical (moniteur tourné), cela donne toute la largeur : plein écran.
            final double phoneW = mq.size.height * 0.62 < 460 ? 460 : mq.size.height * 0.62;
            final double w = onHome ? (mq.size.width < 1180 ? mq.size.width : 1180) : mq.size.width;
            return ColoredBox(
              color: const Color(0xFF030F40),
              child: Center(
                child: SizedBox(
                  width: w,
                  height: mq.size.height,
                  child: MediaQuery(
                    data: mq.copyWith(size: Size(w, mq.size.height)),
                    child: ClipRect(child: child),
                  ),
                ),
              ),
            );
          },
        );
  }
}

/// Petit clic sonore à chaque touche sur l'écran (boutons, tuiles, onglets…).
class _UiClick extends StatefulWidget {
  const _UiClick({required this.child});
  final Widget child;
  @override
  State<_UiClick> createState() => _UiClickState();
}

class _UiClickState extends State<_UiClick> {
  final Sfx _sfx = Sfx();
  Offset? _down;
  int _t = 0;
  int _last = 0;

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) {
        _down = e.position;
        _t = DateTime.now().millisecondsSinceEpoch;
      },
      onPointerUp: (e) {
        final d = _down;
        _down = null;
        if (d == null) return;
        final now = DateTime.now().millisecondsSinceEpoch;
        // Une vraie touche : doigt presque immobile et appui court (pas un défilement).
        if ((e.position - d).distance > 12 || now - _t > 400) return;
        if (now - _last < 120) return;
        _last = now;
        _sfx.ui();
      },
      child: widget.child,
    );
  }
}

/// Vrai quand l'écran du dessus est l'accueil (mise en page large sur ordinateur).
final ValueNotifier<bool> _homeOnTop = ValueNotifier<bool>(true);

class _HomeRouteObserver extends NavigatorObserver {
  void _set(Route<dynamic>? top) {
    if (top is! PageRoute) return;
    final v = top.isFirst || top.settings.name == 'salle-board';
    WidgetsBinding.instance.addPostFrameCallback((_) => _homeOnTop.value = v);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => _set(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) => _set(newRoute);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _set(previousRoute);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) => _set(previousRoute);
}

// ----------------------------------------------------------------------
// Sons
// ----------------------------------------------------------------------

/// Effets sonores du jeu. Les fichiers .wav sont dans le dossier assets/.
/// Chaque son est joué par un lecteur neuf, libéré dès que le son est fini :
/// ainsi les sons continuent de marcher tout au long de la partie.
/// Un son qui ne peut pas être joué est simplement ignoré (jamais d'erreur).
class Sfx {
  bool enabled = true;

  void _play(String file, [double volume = 1.0]) {
    if (!enabled) return;
    try {
      final player = AudioPlayer();
      var closed = false;
      void close() {
        if (closed) return;
        closed = true;
        try {
          player.dispose();
        } catch (_) {}
      }

      player.onPlayerComplete.first.then((_) => close(), onError: (_) => close());
      player
          .play(AssetSource(file), volume: volume)
          .catchError((Object _) {
        close();
      });
      // Sécurité : on libère le lecteur même si la fin du son n'est pas signalée.
      Future<void>.delayed(const Duration(seconds: 8), close);
    } catch (_) {}
  }

  void step() => _play('sfx_step.wav', 0.6); // pas d'un pion
  void ui() => _play('sfx_click.wav', 0.45); // clic d'interface (toucher un bouton)
  void click() => _play('sfx_click.wav', 0.8); // déplacement d'un pion (damier)
  void tick() => _play('sfx_tick.wav', 0.9); // tic-tac des 10 dernières secondes
  void warn() => _play('sfx_warn.wav', 0.9); // alerte : moins de 30 secondes
  void land() => _play('sfx_land.wav'); // dé posé
  void cardPlay() => _play('sfx_cardplay.wav', 0.9); // carte posée
  void cardDraw() => _play('sfx_carddraw.wav', 0.8); // carte piochée
  void tchek() => _play('sfx_tchek.wav', 0.9); // TCHEK !
  void penalty() => _play('sfx_penalty.wav', 0.8); // pénalité / retard
  void deny() => _play('sfx_deny.wav', 0.8); // coup refusé
  void capture() => _play('sfx_capture.wav'); // pion capturé
  void arrive() => _play('sfx_arrive.wav'); // pion arrivé à la maison
  void win() => _play('sfx_win.wav'); // victoire
  void lose() => _play('sfx_lose.wav', 0.9); // défaite (son de détresse)
  void roll() => _play('sfx_roll.wav'); // dé qui roule
  void six() => _play('sfx_six.wav'); // le dé tombe sur 6
  void bell() {
    _play('sfx_bell.wav'); // cloche : un joueur a rejoint
    try {
      HapticFeedback.heavyImpact();
    } catch (_) {}
  }

  void dispose() {}
}

/// Cloche pour le créateur : sonne dès que le nombre de joueurs augmente dans
/// la salle d'attente. À poser autour de l'écran d'attente.
class JoinBell extends StatefulWidget {
  const JoinBell({super.key, required this.count, required this.isHost, required this.child});

  final int count;
  final bool isHost;
  final Widget child;

  @override
  State<JoinBell> createState() => _JoinBellState();
}

class _JoinBellState extends State<JoinBell> {
  final Sfx _sfx = Sfx();

  @override
  void didUpdateWidget(JoinBell old) {
    super.didUpdateWidget(old);
    if (widget.isHost && widget.count > old.count) {
      // Jamais d'affichage pendant la construction de l'écran (sinon plantage) :
      // on attend la fin de l'image en cours.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        try {
          _sfx.bell();
        } catch (_) {}
        try {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
            duration: const Duration(seconds: 3),
            content: Text(tr('🔔 Un joueur a rejoint ta partie : tu peux lancer !',
                '🔔 A player joined your game: you can start!')),
          ));
        } catch (_) {}
      });
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

// ----------------------------------------------------------------------
// Modèles
// ----------------------------------------------------------------------

class Player {
  final String display; // ex : Rouge
  final Color color;
  final Color lightColor;
  final int start;
  IconData avatar; // modifiable : le joueur choisit son avatar
  List<int> pawns = [-1, -1, -1, -1];

  Player({
    required this.display,
    required this.color,
    required this.lightColor,
    required this.start,
    required this.avatar,
  });

  int get finished => pawns.where((p) => p == 56).length;
}

class _PawnEntry {
  final int p;
  final int i;
  final List<double> center;
  _PawnEntry(this.p, this.i, this.center);
}

// ----------------------------------------------------------------------
// Écran d'accueil : choix du mode de jeu
// ----------------------------------------------------------------------

const BoxDecoration _appBackground = BoxDecoration(
  gradient: LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFF1F5BFF), Color(0xFF0B2FA6), Color(0xFF061A66)],
  ),
);

TextStyle _logoStyle(Color color, double size) {
  return TextStyle(
    color: color,
    fontSize: size,
    fontWeight: FontWeight.w900,
    fontStyle: FontStyle.italic,
    height: 1.0,
    shadows: const [
      Shadow(color: Colors.black54, blurRadius: 6, offset: Offset(0, 3)),
    ],
  );
}

class _ModeCard extends StatelessWidget {
  final IconData icon;
  final String? image;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;
  final String? infoKey;

  const _ModeCard({
    this.infoKey,
    required this.icon,
    this.image,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [shade(color, 0.08), shade(color, -0.12)],
          ),
          border: Border.all(color: Colors.white54, width: 2),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.35),
              blurRadius: 10,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withOpacity(0.2),
              ),
              child: image == null
                  ? Icon(icon, color: Colors.white, size: 30)
                  : Padding(
                      padding: const EdgeInsets.all(7),
                      child: Image.asset(
                        image!,
                        fit: BoxFit.contain,
                        errorBuilder: (context, error, stack) =>
                            Icon(icon, color: Colors.white, size: 30),
                      ),
                    ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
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
            if (infoKey != null) GameInfoButton(gameKey: infoKey!),
            const Icon(Icons.chevron_right, color: Colors.white),
          ],
        ),
      ),
    );
  }
}

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, this.resumable = false});

  /// Vrai quand une partie est en cours : on propose de la reprendre.
  final bool resumable;

  /// Code promo : il faut d'abord être connecté à son compte.
  void _openPromo(BuildContext context) {
    final loggedIn = FirebaseAuth.instance.currentUser != null;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => loggedIn
            ? const PromoScreen()
            : OnlineScreen(onSignedIn: (context) => const PromoScreen()),
      ),
    );
  }

  /// Ouvre une page qui demande un compte (connexion d'abord si besoin).
  void _requireLogin(BuildContext context, Widget Function(BuildContext) page) {
    final loggedIn = FirebaseAuth.instance.currentUser != null;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (c) => loggedIn ? page(c) : OnlineScreen(onSignedIn: page),
      ),
    );
  }

  /// Menu : page plein écran (solde, accès rapides, réglages).
  void _openMenu(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => _MenuPage(home: this)),
    );
  }

  /// Liste des jeux : en ligne (true) ou en présentiel (false).
  void _openModeList(BuildContext context, bool online) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => _ModeGamesPage(online: online, home: this),
    ));
  }

  /// Présentiel : il faut d'abord être connecté à son compte.
  /// Si Firebase n'a pas démarré, on laisse jouer quand même.
  void _openLocal(BuildContext context) {
    final loggedIn =
        !firebaseReady || FirebaseAuth.instance.currentUser != null;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => loggedIn
            ? const SetupScreen()
            : OnlineScreen(onSignedIn: (context) => const SetupScreen()),
      ),
    );
  }

  /// Bandeau « solde » avec recharge / retrait rapides (ou invitation à se connecter).
  Widget _walletStrip(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snap) {
        final user = snap.data ?? FirebaseAuth.instance.currentUser;
        if (user == null) {
          return Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              color: Colors.white.withOpacity(0.12),
              border: Border.all(color: Colors.white24),
            ),
            child: Row(
              children: [
                const Icon(Icons.account_circle, color: Colors.white, size: 34),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    tr('Connecte-toi pour jouer en ligne, déposer et gagner.',
                        'Sign in to play online, deposit and win.'),
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFFFC21A),
                    foregroundColor: const Color(0xFF1A1200),
                  ),
                  onPressed: () => _requireLogin(
                    context,
                    (c) => _GamesPage(
                      onLocal: () => _openLocal(context),
                      requireLogin: _requireLogin,
                    ),
                  ),
                  child: Text(
                    tr('Connexion', 'Sign in'),
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                ),
              ],
            ),
          );
        }
        return Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            color: Colors.black.withOpacity(0.24),
            border: Border.all(color: const Color(0xFFFFC21A), width: 1.5),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Mon solde', 'My balance'),
                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                    StreamBuilder<int>(
                      stream: Wallet.watch(user.uid),
                      builder: (context, s) => Text(
                        Wallet.format(s.data ?? 0),
                        style: const TextStyle(
                          color: Color(0xFFFFE082),
                          fontSize: 24,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF22B14C),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const DepositScreen()),
                ),
                icon: const Icon(Icons.add_card, size: 18),
                label: Text(
                  tr('Recharge', 'Deposit'),
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                ),
              ),
              const SizedBox(width: 6),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white54),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const WithdrawScreen()),
                ),
                child: Text(
                  tr('Retrait', 'Withdraw'),
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Bandeau des tournois.
  Widget _tournamentBanner(BuildContext context) {
    return GestureDetector(
      onTap: () => _requireLogin(context, (_) => const TournamentsScreen()),
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 18),
        padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: const LinearGradient(
            colors: [Color(0xFF3B0F7A), Color(0xFF6A1BB5)],
          ),
          border: Border.all(color: const Color(0xFFB388FF), width: 1.8),
          boxShadow: const [
            BoxShadow(color: Color(0x66000000), blurRadius: 10, offset: Offset(0, 5)),
          ],
        ),
        child: Row(
          children: [
            const Icon(Icons.emoji_events, color: Color(0xFFFFC21A), size: 44),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('Tournois Katika', 'Katika Tournaments'),
                    style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w900),
                  ),
                  Text(
                    tr('Participez et gagnez gros !', 'Take part and win big!'),
                    style: const TextStyle(color: Color(0xFFFFD54F), fontSize: 13.5, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                gradient: const LinearGradient(colors: [Color(0xFFFFD54F), Color(0xFFFFB300)]),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(tr('Voir plus', 'More'),
                    style: const TextStyle(color: Color(0xFF3B2A00), fontWeight: FontWeight.w900, fontSize: 14)),
                const Icon(Icons.chevron_right, color: Color(0xFF3B2A00), size: 18),
              ]),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Partie en cours à reprendre : on garde l'ancien écran (bouton « Reprendre »).
    if (resumable) return _legacyBuild(context);
    return _HomeShell(home: this);
  }

  Widget _legacyBuild(BuildContext context) {
    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: _appBackground,
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(
              children: [
                const UpdateChecker(),
                const WhatsAppInvite(),
                if (!resumable)
                  Row(
                    children: [
                      if (firebaseReady)
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            foregroundColor: Colors.white,
                            backgroundColor: Colors.white.withOpacity(0.14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(20),
                            ),
                          ),
                          onPressed: () => _openMenu(context),
                          icon: const Icon(Icons.menu),
                          label: const Text(
                            'Menu',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      const Spacer(),
                      const LanguageSwitcher(),
                    ],
                  ),
                const SizedBox(height: 6),
                // Appui long sur la couronne : tableau de bord administrateur
                // (le serveur refuse tout compte qui n'est pas administrateur).
                GestureDetector(
                  onLongPress: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const AdminGate(),
                    ),
                  ),
                  child: const Text('👑', style: TextStyle(fontSize: 36)),
                ),
                RichText(
                  text: TextSpan(
                    children: [
                      TextSpan(
                        text: 'Kati',
                        style: _logoStyle(Colors.white, 46),
                      ),
                      TextSpan(
                        text: 'ka',
                        style: _logoStyle(const Color(0xFFFFC21A), 46),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Dés et Ludo by CKY',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                  ),
                ),
                const SizedBox(height: 16),
                if (resumable)
                  _ModeCard(
                    color: const Color(0xFFE5262B),
                    icon: Icons.play_arrow,
                    title: 'Reprendre la partie',
                    subtitle: 'Le pilote automatique joue en attendant',
                    onTap: () => Navigator.of(context).pop(),
                  )
                else ...[
                  if (firebaseReady) _walletStrip(context),
                  if (firebaseReady) const ResumeBanner(),
                  _tournamentBanner(context),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 10, left: 2),
                      child: Text(
                        tr('Nos jeux', 'Our games'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
                  _GamesGrid(
                    onLocal: () => _openLocal(context),
                    requireLogin: _requireLogin,
                  ),
                ],
                const SizedBox(height: 18),
                const WhatsAppGroupButton(),
                const SizedBox(height: 14),
                Text(
                  tr('Jouez avec modération · Réservé aux personnes majeures (18 ans et +)',
                      'Play responsibly · Adults only (18+)'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white54, fontSize: 11),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ----------------------------------------------------------------------
// Nouvelle interface (refonte) : fond clair, barre du bas à 5 accès
// ----------------------------------------------------------------------

const Color _kBg = Color(0xFFF3F6FF);
const Color _kInk = Color(0xFF12183A);
const Color _kMuted = Color(0xFF56608A);
const Color _kLine = Color(0xFFD5DEF5);
const Color _kBlue = Color(0xFF1F5BFF);
const Color _kGold = Color(0xFFFFC21A);

/// Coquille de l'accueil : Accueil · Jeux · Tournois · Wallet · Profil.
class _HomeShell extends StatefulWidget {
  const _HomeShell({required this.home});

  final HomeScreen home;

  @override
  State<_HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<_HomeShell> {
  int _tab = 0; // 0 Accueil, 1 Jeux, 3 Wallet

  HomeScreen get _h => widget.home;

  void _select(int i) {
    if (i == 2) {
      _h._requireLogin(context, (_) => const TournamentsScreen());
      return;
    }
    if (i == 4) {
      if (firebaseReady) _h._openMenu(context);
      return;
    }
    if (i == 5) {
      _h._requireLogin(context, (_) => const ProfileScreen());
      return;
    }
    if (i == 6) {
      _h._requireLogin(context, (_) => const DepositScreen());
      return;
    }
    if (i == 7) {
      _h._requireLogin(context, (_) => const PromoScreen());
      return;
    }
    setState(() => _tab = i);
  }

  Widget _logo() {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final c in const [Color(0xFFE53935), Color(0xFF22B14C), Color(0xFFFFC21A), Color(0xFF1F5BFF)])
          Container(
            width: 10,
            height: 10,
            margin: const EdgeInsets.only(right: 3),
            decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3)),
          ),
        const SizedBox(width: 4),
        const Text(
          'LUDO PRESTIGE',
          style: TextStyle(color: _kBlue, fontSize: 22, fontWeight: FontWeight.w900, letterSpacing: 0.5),
        ),
      ],
    );
  }

  /// En-tête façon Ludo Gold : avatar + pseudo, solde en pastille, cloche.
  Widget _topBar() {
    final loggedIn = firebaseReady && FirebaseAuth.instance.currentUser != null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
      child: StreamBuilder<User?>(
        stream: firebaseReady ? FirebaseAuth.instance.authStateChanges() : const Stream<User?>.empty(),
        builder: (context, snap) {
          final user = snap.data ?? (firebaseReady ? FirebaseAuth.instance.currentUser : null);
          final name = (user?.displayName ?? '').trim();
          final shown = name.isNotEmpty ? name : (user?.email ?? tr('Joueur', 'Player'));
          return Row(children: [
            GestureDetector(
              onTap: () => _h._requireLogin(context, (_) => const MyDetailsScreen()),
              child: Container(
                width: 50,
                height: 50,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _kGold,
                  border: Border.all(color: Colors.white, width: 3),
                  boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 8, offset: Offset(0, 3))],
                ),
                child: Text(
                  user == null ? '?' : shown.substring(0, 1).toUpperCase(),
                  style: const TextStyle(color: Color(0xFF1A1200), fontSize: 22, fontWeight: FontWeight.w900),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: user == null
                  ? Align(
                      alignment: Alignment.centerLeft,
                      child: _pillButton(tr('Connexion', 'Sign in'), _kGold, const Color(0xFF1A1200),
                          () => _h._requireLogin(context, (_) => const DepositScreen())),
                    )
                  : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(shown,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Color(0xFF12183A),
                              fontSize: 17,
                              fontWeight: FontWeight.w900,
                              shadows: [])),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: GestureDetector(
                        onTap: () => Navigator.of(context)
                            .push(MaterialPageRoute<void>(builder: (_) => const DepositScreen())),
                        child: Container(
                          margin: const EdgeInsets.only(top: 3),
                          padding: const EdgeInsets.fromLTRB(0, 3, 4, 3),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            const Icon(Icons.account_balance_wallet_rounded, color: Color(0xFFFFC21A), size: 22),
                            const SizedBox(width: 6),
                            StreamBuilder<int>(
                              stream: Wallet.watch(user.uid),
                              builder: (context, s) => Text(Wallet.format(s.data ?? 0),
                                  style: const TextStyle(
                                      color: Color(0xFF8A5A00),
                                      fontSize: 17,
                                      fontWeight: FontWeight.w900,
                                      shadows: [Shadow(color: Colors.black54, blurRadius: 4, offset: Offset(0, 1))])),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              width: 20,
                              height: 20,
                              decoration: const BoxDecoration(shape: BoxShape.circle, color: _kBlue),
                              child: const Icon(Icons.add, color: Colors.white, size: 15),
                            ),
                          ]),
                        ),
                      ),
                      ),
                    ]),
            ),
            if (user != null)
              StreamBuilder<int>(
                stream: Wallet.watchBonus(user.uid),
                builder: (context, s) => Container(
                  margin: const EdgeInsets.only(right: 4),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(color: Colors.white.withOpacity(0.92), borderRadius: BorderRadius.circular(20)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.card_giftcard_rounded, color: Color(0xFF7B1FA2), size: 20),
                    const SizedBox(width: 4),
                    Text(Wallet.format(s.data ?? 0),
                        style: const TextStyle(color: Color(0xFF0B2A7A), fontSize: 14, fontWeight: FontWeight.w900)),
                  ]),
                ),
              ),
            const SizedBox(width: 4),
            Material(
              color: Colors.white.withOpacity(0.92),
              shape: const CircleBorder(),
              elevation: 3,
              child: IconButton(
                tooltip: 'Notifications',
                constraints: const BoxConstraints(minWidth: 46, minHeight: 46),
                onPressed: loggedIn
                    ? () => pushMenuAction(context)
                    : () => _h._requireLogin(context, (_) => const TxHistoryScreen()),
                icon: const Icon(Icons.notifications_none_rounded, color: _kBlue),
              ),
            ),
          ]);
        },
      ),
    );
  }

  Widget _pillButton(String t, Color bg, Color fg, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(20),
            boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6, offset: Offset(0, 2))],
          ),
          child: Text(t, style: TextStyle(color: fg, fontWeight: FontWeight.w900)),
        ),
      );

  /// Visuel d'accueil « Ludo Prestige » (fondu haut et bas).
  /// Appui long : tableau de bord administrateur (refusé par le serveur si pas admin).
  Widget _heroLogo() {
    return GestureDetector(
      onLongPress: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const AdminGate()),
      ),
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (r) => const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x00FFFFFF), Color(0xFFFFFFFF), Color(0xFFFFFFFF), Color(0x00FFFFFF)],
          stops: [0.0, 0.14, 0.86, 1.0],
        ).createShader(r),
        child: Image.asset(
          'assets/home_hero.png',
          width: double.infinity,
          fit: BoxFit.fitWidth,
          filterQuality: FilterQuality.high,
          errorBuilder: (_, __, ___) => const SizedBox(height: 120),
        ),
      ),
    );
  }

  /// Petites tuiles du haut (Classement, Boutique, Parrainage).
  Widget _miniTile(IconData icon, Color iconColor, String title, String sub, VoidCallback onTap) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 5),
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFFFFFFFF), Color(0xFFD6E6FF)],
            ),
            border: Border.all(color: Colors.white, width: 1.5),
            boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 8, offset: Offset(0, 4))],
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, color: iconColor, size: 30),
            const SizedBox(height: 2),
            Text(title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Color(0xFF0B2A7A), fontSize: 14, fontWeight: FontWeight.w900)),
            Text(sub,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Color(0xFF0B2A7A), fontSize: 12.5)),
          ]),
        ),
      ),
    );
  }

  /// Carte portefeuille : solde en FCFA + Recharger / Retirer.
  Widget _balanceCard() {
    if (!firebaseReady) return const SizedBox.shrink();
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snap) {
        final user = snap.data ?? FirebaseAuth.instance.currentUser;
        final name = (user?.displayName ?? '').trim();
        return Container(
          margin: const EdgeInsets.fromLTRB(16, 6, 16, 0),
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF1F5BFF), Color(0xFF0B2FA6), Color(0xFF2A1A7A)],
            ),
            boxShadow: const [BoxShadow(color: Color(0x401F5BFF), blurRadius: 24, offset: Offset(0, 10))],
          ),
          child: user == null
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Connecte-toi pour jouer en ligne, déposer et gagner.',
                          'Sign in to play online, deposit and win.'),
                      style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      height: 46,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: _kGold,
                          foregroundColor: const Color(0xFF1A1200),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        onPressed: () => _h._requireLogin(context, (_) => const DepositScreen()),
                        child: Text(tr('Connexion', 'Sign in'), style: const TextStyle(fontWeight: FontWeight.w900)),
                      ),
                    ),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 19,
                          backgroundColor: _kGold,
                          child: Text(
                            (name.isNotEmpty ? name : (user.email ?? 'K')).substring(0, 1).toUpperCase(),
                            style: const TextStyle(color: Color(0xFF1A1200), fontWeight: FontWeight.w900),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            name.isNotEmpty ? name : tr('Joueur Ludo Prestige', 'Ludo Prestige player'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w800),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(tr('Solde disponible', 'Available balance'),
                        style: const TextStyle(color: Colors.white70, fontSize: 12)),
                    StreamBuilder<int>(
                      stream: Wallet.watch(user.uid),
                      builder: (context, s) => Text(
                        Wallet.format(s.data ?? 0),
                        style: const TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.w900),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 46,
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: _kGold,
                                foregroundColor: const Color(0xFF1A1200),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              ),
                              onPressed: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(builder: (_) => const DepositScreen()),
                              ),
                              icon: const Icon(Icons.add_rounded),
                              label: Text(tr('Recharger', 'Deposit'), style: const TextStyle(fontWeight: FontWeight.w900)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: SizedBox(
                            height: 46,
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: Colors.white.withOpacity(0.18),
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              ),
                              onPressed: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(builder: (_) => const WithdrawScreen()),
                              ),
                              icon: const Icon(Icons.south_rounded),
                              label: Text(tr('Retirer', 'Withdraw'), style: const TextStyle(fontWeight: FontWeight.w900)),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
        );
      },
    );
  }

  Widget _sectionTitle(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 10),
        child: Text(t, style: const TextStyle(color: _kInk, fontSize: 18, fontWeight: FontWeight.w900)),
      );

  Widget _games() => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: _GamesGrid(onLocal: () => _h._openLocal(context), requireLogin: _h._requireLogin),
      );

  Widget _footer() => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Column(
          children: [
            const WhatsAppGroupButton(),
            const SizedBox(height: 6),
            Text(
              tr('Jouez avec modération · Réservé aux personnes majeures (18 ans et +)',
                  'Play responsibly · Adults only (18+)'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFF56608A), fontSize: 11),
            ),
          ],
        ),
      );

  /// Tuile d'accueil dessinée (image nette) : appuyer ouvre le jeu.
  Widget _imgTile(String name, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Image.asset('assets/$name.png',
            width: double.infinity,
            fit: BoxFit.fitWidth,
            filterQuality: FilterQuality.high,
            errorBuilder: (_, __, ___) => const SizedBox(height: 110)),
      );

  /// Grosse tuile simple de l'accueil.
  Widget _bigTile(String title, String sub, IconData icon, List<Color> colors, VoidCallback onTap,
      {double height = 120, String? image}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: height,
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: colors),
          border: Border.all(color: Colors.white.withOpacity(0.7), width: 1.6),
          boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 10, offset: Offset(0, 5))],
        ),
        child: Row(children: [
          Expanded(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Color(0xFF0B2A7A), fontSize: 21, fontWeight: FontWeight.w900, height: 1.05)),
              const SizedBox(height: 4),
              Text(sub,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Color(0xFF3A4A80), fontSize: 13.5)),
            ]),
          ),
          if (image != null)
            Image.asset(image,
                width: height - 20,
                height: height - 20,
                filterQuality: FilterQuality.high,
                errorBuilder: (_, __, ___) => Icon(icon, color: const Color(0xFF0B2A7A).withOpacity(0.85), size: 64))
          else
            Icon(icon, color: const Color(0xFF0B2A7A).withOpacity(0.85), size: height > 100 ? 64 : 46),
        ]),
      ),
    );
  }

  Widget _homeTab() {
    return LayoutBuilder(builder: (context, box) {
      return Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFF6EBD3), Color(0xFFF1E2C2), Color(0xFFEAD7B0)],
          ),
        ),
        child: SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: box.maxHeight),
            child: IntrinsicHeight(
              child: Column(mainAxisAlignment: MainAxisAlignment.start, children: [
                const UpdateChecker(),
                const WhatsAppInvite(),
                Stack(children: [
                  Padding(padding: const EdgeInsets.only(top: 60), child: _heroLogo()),
                  Positioned(top: 0, left: 0, right: 0, child: _topBar()),
                ]),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Column(children: [
                    Row(children: [
                      _miniTile(Icons.emoji_events_rounded, const Color(0xFFFFB300), tr('TOURNOIS', 'TOURNAMENTS'), tr('Voir', 'View'),
                          () => _select(2)),
                      _miniTile(Icons.history_rounded, const Color(0xFF2E7D32), tr('MES PARTIES', 'MY GAMES'), tr('Reprendre', 'Resume'),
                          () => _h._requireLogin(context, (_) => const MyGamesScreen())),
                      _miniTile(Icons.card_giftcard_rounded, const Color(0xFF7B1FA2), tr('PARRAINAGE', 'REFERRAL'), tr('Gagne', 'Earn'),
                          () => _select(7)),
                    ]),
                    if (firebaseReady) const Padding(padding: EdgeInsets.only(top: 10), child: ResumeBanner()),
                    const SizedBox(height: 14),
                    _bigTile(tr('Jouer en ligne', 'Play online'), tr('Tous les jeux en ligne', 'All online games'),
                        Icons.public_rounded, const [Color(0xFFD7F5DC), Color(0xFF8FDDA0)],
                        () => _h._openModeList(context, true)),
                    const SizedBox(height: 12),
                    _bigTile(tr('Jouer en présentiel', 'Play face to face'), tr('Tous les jeux entre amis, sur place, sur le même appareil', 'All games with friends, on the spot, on the same device'),
                        Icons.location_on_rounded, const [Color(0xFFE0F7F2), Color(0xFF9EDFD0)],
                        () => _h._openModeList(context, false)),
                    const SizedBox(height: 12),
                    // AVIATOR PRESTIGE : sur l'accueil, ni dans « Jouer en ligne » ni dans « Présentiel ».
                    _bigTile('AVIATOR PRESTIGE', tr('Encaisse avant que la fusée disparaisse', 'Cash out before the rocket is gone'),
                        Icons.rocket_launch_rounded, const [Color(0xFFFFF3CC), Color(0xFFFFD15C)],
                        () => _h._requireLogin(context, (_) => const FlightPage())),
                  ]),
                ),
                const SizedBox(height: 90),
              ]),
            ),
          ),
        ),
      );
    });
  }

  Widget _gamesTab() {
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        _topBar(),
        _sectionTitle(tr('Jeux', 'Games')),
        _imgGames(),
        _footer(),
      ],
    );
  }

  /// Les 4 jeux en tuiles dessinées (même rendu que l'accueil).
  Widget _imgGames() {
    final grid = _GamesGrid(onLocal: () => _h._openLocal(context), requireLogin: _h._requireLogin);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      child: Column(children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: _imgTile('home_t_ludo', () => grid.tapHome(context, 0))),
          const SizedBox(width: 8),
          Expanded(child: _imgTile('home_t_cartes', () => grid.tapHome(context, 1))),
        ]),
        const SizedBox(height: 8),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: _imgTile('home_t_paris', () => grid.tapHome(context, 2))),
          const SizedBox(width: 8),
          Expanded(child: _imgTile('home_t_damier', () => grid.tapHome(context, 3))),
        ]),
      ]),
    );
  }

  Widget _walletRow(IconData icon, String label, String sub, Widget Function(BuildContext) page) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _kLine),
      ),
      child: ListTile(
        minVerticalPadding: 12,
        leading: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(color: const Color(0xFFE3EAFF), borderRadius: BorderRadius.circular(12)),
          child: Icon(icon, color: _kBlue),
        ),
        title: Text(label, style: const TextStyle(color: _kInk, fontWeight: FontWeight.w800)),
        subtitle: Text(sub, style: const TextStyle(color: _kMuted, fontSize: 12)),
        trailing: const Icon(Icons.chevron_right, color: _kMuted),
        onTap: () => _h._requireLogin(context, page),
      ),
    );
  }

  Widget _walletTab() {
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        _topBar(),
        _sectionTitle('Wallet'),
        _balanceCard(),
        const SizedBox(height: 16),
        _walletRow(Icons.add_card, tr('Recharger', 'Deposit'), tr('Ajouter de l\'argent', 'Add money'),
            (_) => const DepositScreen()),
        _walletRow(Icons.payments_outlined, tr('Retirer', 'Withdraw'), tr('Vers ton Mobile Money', 'To your Mobile Money'),
            (_) => const WithdrawScreen()),
        _walletRow(Icons.swap_horiz, tr('Transférer', 'Transfer'), tr('Envoyer à un joueur', 'Send to a player'),
            (_) => const TransferScreen()),
        _walletRow(Icons.receipt_long, tr('Historique', 'History'), tr('Dépôts, retraits, gains', 'Deposits, withdrawals, wins'),
            (_) => const TxHistoryScreen()),
        _walletRow(Icons.card_giftcard, tr('Bonus et parrainage', 'Bonus and referral'), tr('Code promo, lien de parrainage', 'Promo code, referral link'),
            (_) => const PromoScreen()),
        _walletRow(Icons.bar_chart, tr('Gains des jeux', 'Game winnings'), tr('Tes statistiques', 'Your stats'),
            (_) => const MyDetailsScreen()),
        _walletRow(Icons.badge_outlined, tr('Mon profil', 'My profile'), tr('Nom, prénom, naissance, téléphone', 'Name, birth date, phone'),
            (_) => const ProfileScreen()),
        const SizedBox(height: 24),
      ],
    );
  }

  /// Barre du bas : icônes + libellés, soulignement doré sur l'onglet actif.
  Widget _nav() {
    Widget item(String label, IconData icon, int idx) {
      final active = _tab == idx && (idx < 2 || idx == 3);
      final c = active ? const Color(0xFFFFC21A) : Colors.white;
      return Expanded(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _select(idx),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, color: c, size: 30),
            const SizedBox(height: 2),
            Text(label,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: c, fontSize: 12.5, height: 1.05, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Container(
              height: 3,
              width: 54,
              decoration: BoxDecoration(
                color: active ? const Color(0xFFFFC21A) : Colors.transparent,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ]),
        ),
      );
    }

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF0B2A80), Color(0xFF071A55)],
        ),
        border: Border(top: BorderSide(color: Color(0x66FFC21A), width: 1.2)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            item(tr('Accueil', 'Home'), Icons.home_rounded, 0),
            item('Profil', Icons.person_rounded, 5),
            item(tr('Dépôt, retrait,\ntransfert', 'Deposit, withdraw,\ntransfer'), Icons.account_balance_wallet_rounded, 3),
            item('Menu', Icons.menu_rounded, 4),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final body = _tab == 1 ? _gamesTab() : (_tab == 3 ? _walletTab() : _homeTab());
    return Scaffold(
      extendBody: true,
      backgroundColor: const Color(0xFFF1E2C2),
      body: Container(
        color: const Color(0xFFF1E2C2),
        child: SafeArea(bottom: false, child: body),
      ),
      bottomNavigationBar: _nav(),
    );
  }
}

/// Menu plein écran (nouveau design) : solde, accès rapides, barre du bas.
class _MenuPage extends StatelessWidget {
  const _MenuPage({required this.home});

  final HomeScreen home;

  static const _gold = Color(0xFFFFC21A);

  void _go(BuildContext context, Widget Function(BuildContext) page) => home._requireLogin(context, page);

  Widget _tile(String label, IconData icon, List<Color> colors, VoidCallback onTap, {String? sub, Color? iconColor}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: colors),
          border: Border.all(color: Colors.white.withOpacity(0.55), width: 1.6),
          boxShadow: [BoxShadow(color: colors.last.withOpacity(0.55), blurRadius: 10, offset: const Offset(0, 4))],
        ),
        child: Row(children: [
          Icon(icon, color: iconColor ?? Colors.white, size: 38,
              shadows: const [Shadow(color: Colors.black38, blurRadius: 6, offset: Offset(0, 2))]),
          const SizedBox(width: 10),
          Expanded(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      height: 1.05,
                      shadows: [Shadow(color: Colors.black38, blurRadius: 4, offset: Offset(0, 1))])),
              if (sub != null)
                Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 12)),
            ]),
          ),
        ]),
      ),
    );
  }

  void _adminEgg(BuildContext context) {
    final email = FirebaseAuth.instance.currentUser?.email?.trim().toLowerCase();
    if (email != 'ychachouang@gmail.com') return;
    showDialog<void>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: const Color(0xFF0B2FA6),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text('Ludo Prestige',
            style: TextStyle(color: Color(0xFFFFE082), fontWeight: FontWeight.w900)),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 140,
            height: 140,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: const Color(0xFFFFE082), width: 3),
            ),
            child: ClipOval(
              child: Image.asset('assets/createur.jpg',
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const Icon(Icons.person, color: Colors.white, size: 80)),
            ),
          ),
          const SizedBox(height: 14),
          const Text('Créateur et concepteur :\nChachouang Kejouboui Yves',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
        ]),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(d).pop(),
            child: const Text('Fermer', style: TextStyle(color: Color(0xFFFFE082))),
          ),
        ],
      ),
    );
  }

  void _depotRetrait(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF0A1B66),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (sc) {
        Widget row(IconData i, String t, Color col, Widget Function(BuildContext) page) => ListTile(
              leading: Icon(i, color: col, size: 30),
              title: Text(t, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 17)),
              onTap: () {
                Navigator.of(sc).pop();
                _go(context, page);
              },
            );
        return SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const SizedBox(height: 10),
            row(Icons.add_card, tr('Recharge', 'Deposit'), const Color(0xFF4CD964), (_) => const DepositScreen()),
            row(Icons.payments_outlined, tr('Retrait', 'Withdraw'), const Color(0xFF5E9BFF), (_) => const WithdrawScreen()),
            row(Icons.swap_horiz, tr('Transférer de l\'argent', 'Send money'), const Color(0xFF26C6DA),
                (_) => const TransferScreen()),
            const SizedBox(height: 8),
          ]),
        );
      },
    );
  }

  void _settings(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0A1B66),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (sc) {
        Widget row(IconData i, String t, Color col, Future<void> Function() f) => ListTile(
              leading: Icon(i, color: col, size: 28),
              title: Text(t, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16)),
              onTap: () async {
                Navigator.of(sc).pop();
                await f();
              },
            );
        Future<void> page(Widget Function(BuildContext) p) async => _go(context, p);
        return SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Flexible(
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const SizedBox(height: 8),
              row(Icons.school, tr('Tutoriel', 'Tutorial'), const Color(0xFFFFB74D), () async {
                try {
                  await launchUrl(Uri.parse('https://katikagames.com/tutoriel.html'),
                      mode: LaunchMode.externalApplication);
                } catch (_) {}
              }),
              row(Icons.qr_code_2_rounded, tr('Installer l\'application (QR code)', 'Install the app (QR code)'),
                  const Color(0xFFFFD54F), () => page((_) => const InstallQrScreen())),
              if (user != null)
                row(Icons.location_city, tr('Ma ville', 'My city'), const Color(0xFF4DB6AC),
                    () => page((_) => const MyCityScreen())),
              if (user != null && kZonePartner.value)
                row(Icons.handshake, tr('Mon espace partenaire', 'Partner space'), const Color(0xFFFFD54F),
                    () => page((_) => const PartnerZoneScreen())),
              row(Icons.health_and_safety, tr('Aide et jeu responsable', 'Help and responsible play'),
                  const Color(0xFF81C784), () => page((_) => const HelpScreen())),
              if (user != null)
                row(Icons.lock_reset, tr('Modifier le mot de passe', 'Change password'), const Color(0xFF9FA8DA),
                    () => page((_) => const PasswordScreen())),
              const SizedBox(height: 8),
            ]),
          ),
            ),
            // « Se déconnecter » reste toujours visible, hors de la liste qui défile.
            if (user != null) ...[
              const Divider(height: 1, color: Colors.white24),
              row(Icons.logout, tr('Se déconnecter', 'Sign out'), const Color(0xFFEF5350), () async {
                final messenger = ScaffoldMessenger.of(context);
                Navigator.of(context).pop();
                try {
                  await FirebaseAuth.instance.signOut();
                } catch (_) {}
                messenger.showSnackBar(SnackBar(content: Text(tr('Tu es déconnecté.', 'You are signed out.'))));
              }),
              const SizedBox(height: 4),
            ],
          ]),
        );
      },
    );
  }

  VoidCallback _jouer(BuildContext context) => () {
        Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => _GamesPage(onLocal: () => home._openLocal(context), requireLogin: home._requireLogin),
        ));
      };

  Widget _img(String name, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Image.asset('assets/menu_t_$name.png',
            width: double.infinity,
            fit: BoxFit.fitWidth,
            filterQuality: FilterQuality.high,
            errorBuilder: (_, __, ___) => const SizedBox(height: 70)),
      );

  /// Les 9 boutons du menu, dessinés (images nettes) avec leur vraie action.
  List<Widget> _imgRows(BuildContext context) {
    Widget row(Widget? l, Widget? r) => Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: l ?? const SizedBox()),
            const SizedBox(width: 2),
            Expanded(child: r ?? const SizedBox()),
          ]),
        );
    return [
      row(_img('jouer', _jouer(context)), _img('promo', () => _go(context, (_) => const PromoScreen()))),
      row(_img('depot', () => _depotRetrait(context)),
          _img('tourn', () => _go(context, (_) => const TournamentsScreen()))),
      row(_img('comm', () => _go(context, (_) => const MyCityScreen())),
          _img('stats', () => _go(context, (_) => const MyDetailsScreen()))),
      row(_img('notif', () => pushMenuAction(context)), _img('wa', () => openWhatsAppGroup(context))),
      row(_img('hist', () => _go(context, (_) => const TxHistoryScreen())), null),
    ];
  }

  Widget _mTile(String label, String sub, IconData icon, List<Color> colors, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(6, 12, 6, 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: const LinearGradient(
              begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFFFFF), Color(0xFFD3E2FF)]),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 8, offset: Offset(0, 4))],
        ),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Container(
            width: 62,
            height: 62,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: colors),
            ),
            child: Icon(icon, color: Colors.white, size: 32),
          ),
          const SizedBox(height: 8),
          Text(label,
              textAlign: TextAlign.center,
              maxLines: 2,
              style: const TextStyle(color: Color(0xFF0B2A7A), fontSize: 13.5, fontWeight: FontWeight.w900, height: 1.05)),
          const SizedBox(height: 3),
          Text(sub,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xFF4A5A90), fontSize: 11.5, height: 1.1)),
        ]),
      ),
    );
  }

  Widget _balBox(String label, String icon, Widget value, {bool real = true}) {
    return Expanded(
      child: Row(children: [
        Icon(real ? Icons.workspace_premium_rounded : Icons.card_giftcard_rounded,
            color: real ? const Color(0xFFFFB300) : const Color(0xFF7B1FA2), size: 34),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(color: Color(0xFF3A4A80), fontSize: 13)),
            value,
          ]),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    final name = (user?.displayName ?? '').trim();
    final shown = name.isNotEmpty ? name : (user?.email?.split('@').first ?? tr('Joueur', 'Player'));
    const ink = Color(0xFF0B2A7A);
    Widget round(IconData i, VoidCallback f) => Material(
          color: Colors.white.withOpacity(0.92),
          shape: const CircleBorder(),
          elevation: 3,
          child: IconButton(
              constraints: const BoxConstraints(minWidth: 46, minHeight: 46),
              onPressed: f,
              icon: Icon(i, color: const Color(0xFF1F5BFF))),
        );
    return Scaffold(
        backgroundColor: const Color(0xFFF1E2C2),
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFFF6EBD3), Color(0xFFF1E2C2), Color(0xFFEAD7B0)],
            ),
          ),
          child: SafeArea(
            child: Column(children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                  child: Column(children: [
                    Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                      round(Icons.notifications_none_rounded, () => pushMenuAction(context)),
                      const SizedBox(width: 8),
                      round(Icons.settings_outlined, () => _settings(context)),
                    ]),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(26),
                        gradient: const LinearGradient(
                            begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.white, Color(0xFFD9E7FF)]),
                        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 10, offset: Offset(0, 5))],
                      ),
                      child: Column(children: [
                        GestureDetector(
                          onLongPress: () => _adminEgg(context),
                          onTap: () => _go(context, (_) => const ProfileScreen()),
                          child: Row(children: [
                            Container(
                              width: 74,
                              height: 74,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: _gold,
                                border: Border.all(color: Colors.white, width: 3),
                              ),
                              child: Text(user == null ? '?' : shown.substring(0, 1).toUpperCase(),
                                  style: const TextStyle(color: Color(0xFF1A1200), fontSize: 34, fontWeight: FontWeight.w900)),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(tr('Bonjour,', 'Hello,'), style: const TextStyle(color: Color(0xFF3A4A80), fontSize: 18)),
                                Text(user == null ? tr('Invité', 'Guest') : '$shown !',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: ink, fontSize: 24, fontWeight: FontWeight.w900)),
                              ]),
                            ),
                          ]),
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                              color: const Color(0xFFDDE8FF), borderRadius: BorderRadius.circular(18)),
                          child: user == null
                              ? Center(
                                  child: Text(tr('Connecte-toi pour voir ton solde', 'Sign in to see your balance'),
                                      style: const TextStyle(color: ink, fontWeight: FontWeight.w800)))
                              : Row(children: [
                                  _balBox(
                                    tr('Solde réel', 'Real balance'),
                                    '',
                                    StreamBuilder<int>(
                                      stream: Wallet.watch(user.uid),
                                      builder: (c, s) => Text(Wallet.format(s.data ?? 0),
                                          style: const TextStyle(color: ink, fontSize: 21, fontWeight: FontWeight.w900)),
                                    ),
                                  ),
                                  Container(width: 1, height: 44, color: Colors.black12),
                                  const SizedBox(width: 10),
                                  _balBox(
                                    'Bonus',
                                    '',
                                    StreamBuilder<int>(
                                      stream: Wallet.watchBonus(user.uid),
                                      builder: (c, s) => Text(Wallet.format(s.data ?? 0),
                                          style: const TextStyle(color: ink, fontSize: 21, fontWeight: FontWeight.w900)),
                                    ),
                                    real: false,
                                  ),
                                ]),
                        ),
                        const SizedBox(height: 12),
                        Row(children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFF17A34A),
                                  side: const BorderSide(color: Color(0xFF17A34A), width: 2),
                                  padding: const EdgeInsets.symmetric(vertical: 14),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
                              onPressed: () => _go(context, (_) => const DepositScreen()),
                              icon: const Icon(Icons.south_rounded),
                              label: Text(tr('Dépôt', 'Deposit'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFF1F5BFF),
                                  side: const BorderSide(color: Color(0xFF1F5BFF), width: 2),
                                  padding: const EdgeInsets.symmetric(vertical: 14),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
                              onPressed: () => _go(context, (_) => const WithdrawScreen()),
                              icon: const Icon(Icons.north_rounded),
                              label: Text(tr('Retrait', 'Withdraw'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
                            ),
                          ),
                        ]),
                      ]),
                    ),
                    const SizedBox(height: 12),
                    GridView.count(
                      crossAxisCount: 3,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      childAspectRatio: 0.86,
                      children: [
                        _mTile(tr('MON PROFIL', 'MY PROFILE'), tr('Gère ton compte', 'Manage account'), Icons.person_rounded,
                            const [Color(0xFF4F7BFF), Color(0xFF1F3FB0)], () => _go(context, (_) => const ProfileScreen())),
                        _mTile(tr('MES PARTIES', 'MY GAMES'), tr('Reprends tes parties', 'Resume your games'), Icons.history_rounded,
                            const [Color(0xFF3CC96B), Color(0xFF138A3A)], () => _go(context, (_) => const MyGamesScreen())),
                        _mTile(tr('PORTEFEUILLE', 'WALLET'), tr('Transferts et historique', 'Transfers and history'),
                            Icons.account_balance_wallet_rounded, const [Color(0xFFFFB74D), Color(0xFFE08A00)],
                            () => _go(context, (_) => const TxHistoryScreen())),
                        _mTile(tr('TOURNOIS', 'TOURNAMENTS'), tr('Affronte les meilleurs', 'Face the best'), Icons.emoji_events_rounded,
                            const [Color(0xFFB57BFF), Color(0xFF6A2FD0)], () => _go(context, (_) => const TournamentsScreen())),
                        _mTile(tr('AMIS', 'FRIENDS'), tr('Invite et parraine', 'Invite and refer'), Icons.group_rounded,
                            const [Color(0xFF4DD0E1), Color(0xFF0E8FA3)], () => _go(context, (_) => const PromoScreen())),
                        _mTile(tr('NOUS CONTACTER', 'CONTACT US'), tr('Une question ?', 'A question?'), Icons.chat_rounded,
                            const [Color(0xFFEF5350), Color(0xFFB71C1C)], () => openWhatsAppGroup(context)),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
                      decoration: BoxDecoration(color: Colors.white.withOpacity(0.92), borderRadius: BorderRadius.circular(22)),
                      child: Row(children: [
                        Expanded(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _go(context, (_) => const HelpScreen()),
                            child: Column(mainAxisSize: MainAxisSize.min, children: [
                              const Icon(Icons.health_and_safety_rounded, color: Color(0xFF1F5BFF)),
                              Text(tr('Aide', 'Help'), style: const TextStyle(color: ink, fontWeight: FontWeight.w900)),
                            ]),
                          ),
                        ),
                        Container(width: 1, height: 40, color: Colors.black12),
                        Expanded(child: Center(child: const LanguageSwitcher())),
                        Container(width: 1, height: 40, color: Colors.black12),
                        Expanded(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _settings(context),
                            child: Column(mainAxisSize: MainAxisSize.min, children: [
                              const Icon(Icons.settings_rounded, color: Color(0xFF1F5BFF)),
                              Text(tr('Réglages', 'Settings'), style: const TextStyle(color: ink, fontWeight: FontWeight.w900)),
                            ]),
                          ),
                        ),
                      ]),
                    ),
                  ]),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 10, top: 4),
                child: Material(
                  color: Colors.white,
                  shape: const CircleBorder(),
                  elevation: 4,
                  child: IconButton(
                    iconSize: 30,
                    constraints: const BoxConstraints(minWidth: 62, minHeight: 62),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, color: Color(0xFF1F5BFF)),
                  ),
                ),
              ),
            ]),
          ),
        ),
    );
  }
}

/// Une carte ouverte (valeur + famille) pour les icônes des jeux de cartes.
class _MiniCard extends StatelessWidget {
  const _MiniCard(this.rank, this.suit, {this.angle = 0});

  final String rank;
  final String suit; // ♠ ♥ ♦ ♣
  final double angle;

  @override
  Widget build(BuildContext context) {
    final red = suit == '♥' || suit == '♦';
    final c = red ? const Color(0xFFD32F2F) : const Color(0xFF12183A);
    return Transform.rotate(
      angle: angle,
      child: Container(
        width: 30,
        height: 44,
        padding: const EdgeInsets.fromLTRB(3, 2, 2, 2),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: const Color(0x33000000), width: 0.8),
          boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 3, offset: Offset(0, 1))],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(rank, style: TextStyle(color: c, fontSize: 12, fontWeight: FontWeight.w900, height: 1.05)),
            Text(suit, style: TextStyle(color: c, fontSize: 13, height: 1)),
            const Spacer(),
            Align(
              alignment: Alignment.bottomRight,
              child: Text(suit, style: TextStyle(color: c, fontSize: 15, height: 1)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Éventail de cartes ouvertes : [groups] = groupes séparés (ex. 3 à gauche, 2 à droite).
class _CardFan extends StatelessWidget {
  const _CardFan(this.groups, {this.caption});

  final List<List<List<String>>> groups; // groupe -> carte -> [valeur, famille]
  final String? caption; // mention sous les cartes

  Widget _group(List<List<String>> cards) {
    final n = cards.length;
    const step = 13.0;
    final w = 30.0 + step * (n - 1);
    return SizedBox(
      width: w,
      height: 56,
      child: Stack(
        children: [
          for (int i = 0; i < n; i++)
            Positioned(
              left: step * i,
              top: 6 + (i - (n - 1) / 2).abs() * 1.5,
              child: _MiniCard(cards[i][0], cards[i][1], angle: (i - (n - 1) / 2) * 0.16),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (int g = 0; g < groups.length; g++) ...[
                if (g > 0) const SizedBox(width: 10),
                _group(groups[g]),
              ],
            ],
          ),
          if (caption != null)
            Text(
              caption!,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 10,
                fontWeight: FontWeight.w900,
                letterSpacing: 1.2,
              ),
            ),
        ],
      ),
    );
  }
}


/// Tuile carrée d'un jeu (accueil et page « Jeux »).
class _GameTile extends StatelessWidget {
  const _GameTile({
    required this.title,
    required this.subtitle,
    required this.color,
    required this.icon,
    required this.onTap,
    this.image,
    this.badge,
    this.infoKey,
    this.leading,
  });

  /// Remplace le rond d'icône (ex. éventail de cartes).
  final Widget? leading;
  final String? infoKey;
  final String title;
  final String subtitle;
  final Color color;
  final IconData icon;
  final String? image;
  final String? badge;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final disabled = onTap == null;
    final top = Color.lerp(Colors.white, color, disabled ? 0.08 : 0.16)!;
    final bottom = Color.lerp(Colors.white, color, disabled ? 0.18 : 0.42)!;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(26),
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [top, bottom]),
          border: Border.all(color: Colors.white.withOpacity(0.9), width: 2),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(disabled ? 0.12 : 0.28),
              blurRadius: 12,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Stack(
          children: [
            if (infoKey != null) Positioned(top: 0, left: 0, child: GameInfoButton(gameKey: infoKey!, size: 26)),
            if (badge != null)
              Positioned(
                top: 0,
                right: 0,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE5262B),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    badge!,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 9,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
              ),
            Column(
              children: [
                Expanded(
                  child: Center(
                    child: FittedBox(
                    child: leading ??
                        Container(
                          width: 68,
                          height: 68,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(colors: [
                              Colors.white.withOpacity(0.95),
                              Color.lerp(Colors.white, color, 0.35)!,
                            ]),
                            boxShadow: [BoxShadow(color: color.withOpacity(0.35), blurRadius: 12, offset: const Offset(0, 5))],
                          ),
                          child: image == null
                              ? Icon(icon, color: shade(color, -0.1), size: 42)
                              : Padding(
                                  padding: const EdgeInsets.all(10),
                                  child: Image.asset(
                                    image!,
                                    fit: BoxFit.contain,
                                    errorBuilder: (context, error, stack) =>
                                        Icon(icon, color: shade(color, -0.1), size: 42),
                                  ),
                                ),
                        ),
                    ),
                  ),
                ),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: _kInk, fontSize: 18, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 2),
                Row(children: [
                  Expanded(
                    child: Text(
                      subtitle,
                      textAlign: TextAlign.left,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Color(0xFF3F5E8C), fontSize: 11, height: 1.15),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: shade(color, -0.05)),
                    child: const Icon(Icons.arrow_forward_rounded, color: Colors.white, size: 18),
                  ),
                ]),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Grille des jeux : 2 colonnes de tuiles carrées.
class _GamesGrid extends StatelessWidget {
  const _GamesGrid({required this.onLocal, required this.requireLogin, this.section = 'home', this.fit = false});

  /// Accueil : remplit la hauteur disponible, sans défilement.
  final bool fit;

  /// 'home' : Ludo et Dés, Cartes, Paris, Damier ; 'ludodes' : Ludo + Deux dés ; 'cartes' : jeux de cartes.
  final String section;

  final VoidCallback onLocal;
  final void Function(BuildContext, Widget Function(BuildContext)) requireLogin;

  void _push(BuildContext context, Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }


  /// Accueil : ouvre la tuile n° [i] (0 Ludo, 1 Cartes, 2 Paris, 3 Damier).
  void tapHome(BuildContext context, int i) {
    final t = _tiles(context)[i];
    if (t is _GameTile) t.onTap?.call();
  }

  List<Widget> _tiles(BuildContext context) {
    switch (section) {
      case 'ludodes':
        return [
        _GameTile(
          color: const Color(0xFF22B14C),
          icon: Icons.grid_view_rounded,
          image: 'assets/game_ludo.png',
          infoKey: 'ludo',
          title: 'Ludo',
          subtitle: tr('Présentiel ou en ligne', 'Face to face or online'),
          onTap: () => requireLogin(context, (_) => _LudoModePage(onLocal: onLocal)),
        ),
        _GameTile(
          color: const Color(0xFFFFA000),
          icon: Icons.casino,
          image: 'assets/game_deuxdes.png',
          infoKey: 'deuxdes',
          title: tr('Deux dés', 'Two dice'),
          subtitle: tr('Lance deux dés, défie les autres', 'Roll two dice, challenge others'),
          onTap: () => requireLogin(context, (_) => const DeuxDesPage()),
        ),
        ];
      case 'cartes':
        return [
        _GameTile(
          color: const Color(0xFFE5262B),
          icon: Icons.style,
          infoKey: 'tiah',
          leading: const _CardFan([[['A', '♠'], ['10', '♥']]]),
          title: 'TIAH',
          subtitle: tr('Atteins 21 sans dépasser', 'Reach 21 without going over'),
          badge: tr('NOUVEAU', 'NEW'),
          onTap: () => requireLogin(context, (_) => const CardGamePage(game: 'tiah')),
        ),
        _GameTile(
          color: const Color(0xFF7B1FA2),
          icon: Icons.filter_5,
          infoKey: 'boubayah',
          leading: const _CardFan([[['4', '♠'], ['6', '♥'], ['9', '♦']], [['3', '♥'], ['3', '♠']]], caption: 'MILLION'),
          title: 'BOUBAYAH',
          subtitle: tr('Le plus gros total gagne', 'Highest total wins'),
          badge: tr('NOUVEAU', 'NEW'),
          onTap: () => requireLogin(context, (_) => const CardGamePage(game: 'boubayah')),
        ),
        _GameTile(
          color: const Color(0xFFEF6C00),
          icon: Icons.style,
          infoKey: 'fapfap',
          leading: const _CardFan([[['3', '♠'], ['5', '♥'], ['7', '♣'], ['8', '♦'], ['10', '♥']]]),
          title: 'FAP-FAP',
          subtitle: tr('Plis et Corat · en ligne', 'Tricks and Corat · online'),
          badge: tr('NOUVEAU', 'NEW'),
          onTap: () => requireLogin(context, (_) => const CardGamePage(game: 'fapfap')),
        ),
        _GameTile(
          color: const Color(0xFF00897B),
          icon: Icons.casino,
          infoKey: 'anticote',
          leading: const _CardFan([[['4', '♦'], ['7', '♠'], ['10', '♥']]]),
          title: 'ANTI-COTE',
          subtitle: tr('Cagnotte et Corat · en ligne', 'Jackpot and Corat · online'),
          badge: tr('NOUVEAU', 'NEW'),
          onTap: () => requireLogin(context, (_) => const CardGamePage(game: 'anticote')),
        ),
        if (kHiLoOn)
        _GameTile(
          color: const Color(0xFF111111),
          icon: Icons.swap_vert,
          leading: const _CardFan([[['7', '♠'], ['K', '♥']]]),
          title: 'PRESTIGE HIGH & LOW',
          subtitle: tr('HIGH ou LOW ? Encaisse quand tu veux', 'HIGH or LOW? Cash out any time'),
          badge: tr('NOUVEAU', 'NEW'),
          onTap: () => requireLogin(context, (_) => const HiLoPage()),
        ),
        _GameTile(
          color: const Color(0xFF0277BD),
          icon: Icons.location_on,
          infoKey: 'tchek',
          leading: const _CardFan([[['A', '♠'], ['K', '♥'], ['Q', '♦'], ['J', '♣']]]),
          title: 'TCHEK GAMES',
          subtitle: tr('Défausse-toi de tes cartes · en ligne', 'Shed all your cards · online'),
          badge: tr('NOUVEAU', 'NEW'),
          onTap: () => requireLogin(context, (_) => const CardGamePage(game: 'tchek')),
        ),
        ];
      default:
        return [
        _GameTile(
          color: const Color(0xFF22B14C),
          icon: Icons.grid_view_rounded,
          image: 'assets/game_ludo.png',
          title: tr('Ludo et Dés', 'Ludo & Dice'),
          subtitle: tr('Ludo · Deux dés', 'Ludo · Two dice'),
          onTap: () => _push(context, _GamesPage(title: tr('Ludo et Dés', 'Ludo & Dice'), section: 'ludodes', onLocal: onLocal, requireLogin: requireLogin)),
        ),
        _GameTile(
          color: const Color(0xFFE5262B),
          icon: Icons.style,
          leading: const _CardFan([[['A', '♠'], ['K', '♥'], ['Q', '♦']]]),
          title: tr('Cartes', 'Cards'),
          subtitle: 'Tiah · Boubayah · Fap-Fap · Anti-Cote · Tchek',
          onTap: () => _push(context, _GamesPage(title: tr('Cartes', 'Cards'), section: 'cartes', onLocal: onLocal, requireLogin: requireLogin)),
        ),
        _GameTile(
          color: const Color(0xFF14295C),
          icon: Icons.sports_soccer,
          image: 'assets/game_pariderriere.png',
          title: tr('Paris par derrière', 'Side bets'),
          subtitle: tr('Sports · Courses', 'Sports · Races'),
          badge: tr('NOUVEAU', 'NEW'),
          onTap: () => requireLogin(context, (_) => const ParisParDerrierePage()),
        ),
        _GameTile(
          color: const Color(0xFF6D4C41),
          icon: Icons.grid_on_rounded,
          title: 'Damier',
          subtitle: tr('Dames 10x10 · présentiel ou en ligne', 'Draughts 10x10 · face to face or online'),
          onTap: () => requireLogin(context, (_) => const DamierPage()),
        ),
        ];
    }
  }

  Widget _art(BuildContext context, String name, String infoKey, int i) {
    final t = _tiles(context)[i];
    return Stack(children: [
      GestureDetector(
        onTap: () => t is _GameTile ? t.onTap?.call() : null,
        child: Image.asset('assets/$name.png',
            width: double.infinity,
            fit: BoxFit.fitWidth,
            filterQuality: FilterQuality.high,
            errorBuilder: (_, __, ___) => const SizedBox(height: 110)),
      ),
      Positioned(top: 10, left: 10, child: GameInfoButton(gameKey: infoKey, size: 26)),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    if (section == 'ludodes') {
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: _art(context, 'game_t_ludo', 'ludo', 0)),
        const SizedBox(width: 8),
        Expanded(child: _art(context, 'game_t_deuxdes', 'deuxdes', 1)),
      ]);
    }
    if (fit && section == 'home') {
      final t = _tiles(context);
      return Column(children: [
        Expanded(
          child: Row(children: [
            Expanded(child: t[0]),
            const SizedBox(width: 10),
            Expanded(child: t[1]),
          ]),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: Row(children: [
            Expanded(child: t[2]),
            const SizedBox(width: 10),
            Expanded(child: t[3]),
          ]),
        ),
      ]);
    }
    return LayoutBuilder(builder: (context, box) {
    final cols = box.maxWidth >= 900 ? 4 : (box.maxWidth >= 640 ? 3 : 2);
    return GridView.count(
      crossAxisCount: cols,
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: cols == 4 ? 1.3 : (section == 'home' ? 1.22 : 1.1),
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      children: _tiles(context),
    );
    });
  }
}

/// Liste des jeux jouables en ligne, ou en présentiel (accueil simplifié).
List<TableGame> _tableGames() => [
      TableGame(
          title: 'Ludo',
          sub: tr('2 à 4 joueurs', '2 to 4 players'),
          icon: Icons.grid_view_rounded,
          color: const Color(0xFF22B14C),
          builder: (ctx, acc) => SetupScreen(presetAccounts: acc)),
      TableGame(
          title: 'Ludo 5',
          sub: tr('Jusqu\'à 5 joueurs, sans mise', 'Up to 5 players, no stake'),
          icon: Icons.hexagon_outlined,
          color: const Color(0xFF8E3FD1),
          builder: (ctx, acc) => const Ludo6Page()),
      TableGame(
          title: 'TIAH',
          sub: tr('Atteins 21', 'Reach 21'),
          icon: Icons.style,
          color: const Color(0xFFE5262B),
          builder: (ctx, acc) => const TiahLocalPage()),
      TableGame(
          title: 'BOUBAYAH',
          sub: tr('Le plus gros total', 'Highest total'),
          icon: Icons.style,
          color: const Color(0xFF7B1FA2),
          builder: (ctx, acc) => const BoubayahLocalPage()),
      TableGame(
          title: 'Damier',
          sub: tr('Dames 10x10', 'Draughts 10x10'),
          icon: Icons.apps_rounded,
          color: const Color(0xFF6D4C41),
          builder: (ctx, acc) => const DamierLocalEntry()),
      TableGame(
          title: tr('Deux dés', 'Two dice'),
          sub: tr('Défie les autres', 'Challenge others'),
          icon: Icons.casino,
          color: const Color(0xFFE07B00),
          builder: (ctx, acc) => const DeuxDesLocalEntry()),
    ];

class _ModeGamesPage extends StatelessWidget {
  const _ModeGamesPage({required this.online, required this.home});

  final bool online;
  final HomeScreen home;

  Widget _row(BuildContext context, String title, String sub, IconData icon, Color color, Widget Function(BuildContext) page) {
    return GestureDetector(
      onTap: () {
        if (online && !firebaseReady) {
          ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(tr('Le jeu en ligne est indisponible.', 'Online play is unavailable.'))));
          return;
        }
        home._requireLogin(context, page);
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: const LinearGradient(
              begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFFFFF), Color(0xFFE6EEFF)]),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 8, offset: Offset(0, 4))],
        ),
        child: Row(children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(shape: BoxShape.circle, color: color),
            child: Icon(icon, color: Colors.white, size: 30),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title,
                  style: const TextStyle(color: Color(0xFF0B2A7A), fontSize: 19, fontWeight: FontWeight.w900)),
              Text(sub, style: const TextStyle(color: Color(0xFF56608A), fontSize: 13)),
            ]),
          ),
          const Icon(Icons.chevron_right_rounded, color: Color(0xFF56608A), size: 30),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[
      if (!online)
        _row(context, tr('Table Prestige', 'Prestige table'), tr('4 places : chacun se connecte devant sa place', '4 seats: everyone signs in at their seat'),
            Icons.table_bar, const Color(0xFFFFC21A), (_) => TablePage(games: _tableGames())),
      _row(context, 'Ludo', online ? tr('Parties à 2, 3 ou 4 joueurs', 'Games for 2, 3 or 4 players') : tr('Sur le même téléphone', 'On the same phone'),
          Icons.grid_view_rounded, const Color(0xFF22B14C),
          (_) => online ? const OnlineLobbyScreen() : const SetupScreen()),
      _row(context, tr('Ludo 5 joueurs', 'Ludo 5 players'), online ? tr('Jusqu\'à 5 joueurs, avec mises', 'Up to 5 players, with stakes') : tr('Sur le même téléphone, sans mise', 'Same phone, no stake'),
          Icons.hexagon_outlined, const Color(0xFF8E3FD1),
          (_) => online ? const Ludo6Hub() : const Ludo6Page()),
      _row(context, tr('Deux dés', 'Two dice'), tr('Lance deux dés, défie les autres', 'Roll two dice, challenge others'),
          Icons.casino, const Color(0xFFE07B00),
          (_) => online ? const DeuxDesOnlineEntry() : const DeuxDesLocalEntry()),
      if (online)
      _row(context, 'TCHEK GAMES', tr('Défausse-toi de tes cartes', 'Shed all your cards'), Icons.style, const Color(0xFF0277BD),
          (_) => const CardsOnlineHub(game: 'tchek')),
      _row(context, 'TIAH', tr('Atteins 21 sans dépasser', 'Reach 21 without going over'), Icons.style, const Color(0xFFE5262B),
          (_) => online ? const CardsOnlineHub(game: 'tiah') : const TiahLocalPage()),
      _row(context, 'BOUBAYAH', tr('Le plus gros total gagne', 'Highest total wins'), Icons.style, const Color(0xFF7B1FA2),
          (_) => online ? const CardsOnlineHub(game: 'boubayah') : const BoubayahLocalPage()),
      if (online) ...[
        _row(context, 'FAP-FAP', tr('Plis et Corat', 'Tricks and Corat'), Icons.style, const Color(0xFFEF6C00),
            (_) => const CardsOnlineHub(game: 'fapfap')),
        _row(context, 'ANTI-COTE', tr('Cagnotte et Corat', 'Jackpot and Corat'), Icons.casino, const Color(0xFF00897B),
            (_) => const CardsOnlineHub(game: 'anticote')),
        if (kHiLoOn)
          _row(context, 'HIGH & LOW', tr('HIGH ou LOW ?', 'HIGH or LOW?'), Icons.swap_vert, const Color(0xFF111111),
              (_) => const HiLoPage()),
      ],
      _row(context, 'Damier', tr('Dames 10x10', 'Draughts 10x10'), Icons.apps_rounded, const Color(0xFF6D4C41),
          (_) => online ? const DamierOnlineEntry() : const DamierLocalEntry()),
    ];
    return Scaffold(
      backgroundColor: const Color(0xFFF1E2C2),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFF6EBD3), Color(0xFFF1E2C2), Color(0xFFEAD7B0)],
          ),
        ),
        child: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 8, 12, 4),
              child: Row(children: [
                IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.arrow_back, color: Color(0xFF12183A))),
                Text(online ? tr('Jouer en ligne', 'Play online') : tr('Présentiel', 'Face to face'),
                    style: const TextStyle(color: Color(0xFF12183A), fontSize: 24, fontWeight: FontWeight.w900)),
              ]),
            ),
            Expanded(child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: rows)),
          ]),
        ),
      ),
    );
  }
}

/// Page « Jeux » (ouverte depuis le menu).
class _GamesPage extends StatelessWidget {
  const _GamesPage({required this.onLocal, required this.requireLogin, this.title, this.section = 'home'});

  final String? title;
  final String section;

  final VoidCallback onLocal;
  final void Function(BuildContext, Widget Function(BuildContext)) requireLogin;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: _appBackground,
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 12, 0),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.arrow_back, color: Colors.white),
                    ),
                    Text(
                      title ?? tr('Jeux', 'Games'),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                  child: _GamesGrid(onLocal: onLocal, requireLogin: requireLogin, section: section),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Page du Ludo : présentiel, en ligne, et parties ouvertes à rejoindre.
class _LudoModePage extends StatelessWidget {
  const _LudoModePage({required this.onLocal});

  final VoidCallback onLocal;

  void _push(BuildContext context, Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF061A66),
      body: Column(
        children: [
          Expanded(child: _ludoHub(context)),
          SafeArea(
            top: false,
            child: Container(
              color: const Color(0xFF0A1B66),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFFC21A)),
                  onPressed: () => _quick(context),
                  icon: const Icon(Icons.bolt, color: Colors.black),
                  label: Text(
                    tr('Partie rapide', 'Quick game'),
                    style: const TextStyle(color: Colors.black, fontSize: 17, fontWeight: FontWeight.w900),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Partie rapide : position 54, avec 2 pions ou 1 seul pion par joueur.
  void _quick(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF14267A),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 14),
            Text(tr('⚡ Partie rapide', '⚡ Quick game'),
                style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900)),
            const SizedBox(height: 4),
            Text(tr('Position 54 : les pions démarrent près du centre, pas besoin de 6.',
                    'Position 54: pawns start near the centre, no 6 needed.'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 13)),
            const SizedBox(height: 8),
            for (final n in const [2, 1])
              ListTile(
                leading: const Icon(Icons.bolt, color: Color(0xFFFFC21A)),
                title: Text(
                  n == 2 ? tr('Position 54 · 2 pions', 'Position 54 · 2 pawns') : tr('Position 54 · 1 pion', 'Position 54 · 1 pawn'),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
                ),
                subtitle: Text(
                  n == 2 ? tr('Chaque joueur a 2 pions', 'Each player has 2 pawns') : tr('Chaque joueur n\'a qu\'un pion : la course la plus courte', 'Each player has a single pawn: the shortest race'),
                  style: const TextStyle(color: Colors.white60),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _push(context, OnlineLobbyScreen(quickPawns: n));
                },
              ),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }

  Widget _ludoHub(BuildContext context) {
    return GameHubPage(
      title: 'Ludo',
      subtitle: tr('Présentiel ou en ligne', 'Face to face or online'),
      icon: Icons.grid_view_rounded,
      accent: const Color(0xFF22B14C),
      infoKey: 'ludo',
      onPresentiel: onLocal,
      onOnline: (mode) => _push(context, OnlineLobbyScreen(startMode: mode)),
      onTournois: () => _push(context, const TournamentsScreen()),
      onJoin: (g) => _push(context, OnlineLobbyScreen(joinId: g.id)),
      source: () {
        if (!firebaseReady) return Stream.value(const <HubGame>[]);
        final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
        return FirebaseFirestore.instance
            .collection('games')
            .where('status', isEqualTo: 'waiting')
            .limit(30)
            .snapshots()
            .map((q) {
          int ms(QueryDocumentSnapshot<Map<String, dynamic>> d) {
            final t = d.data()['createdAt'];
            return t is Timestamp ? t.millisecondsSinceEpoch : 0;
          }

          final docs = q.docs
              .where((d) => !((d.data()['uids'] as List?) ?? []).contains(uid))
              .where((d) => d.data()['private'] != true)
              .toList()
            ..sort((a, b) => ms(b).compareTo(ms(a)));
          return [
            for (final d in docs)
              HubGame(
                id: d.id,
                host: '${d.data()['hostName'] ?? ''}',
                stake: (d.data()['stake'] as num?)?.toInt() ?? 0,
                players:
                    '${((d.data()['players'] as List?) ?? const []).length}/${(d.data()['maxPlayers'] as num?)?.toInt() ?? 2}',
                badges: [
                  if (d.data()['startOut'] == true)
                    'Position 54'
                  else if ((d.data()['pawnCount'] as num?) != null)
                    '${(d.data()['pawnCount'] as num).toInt()} ${tr('pions', 'pawns')}',
                  if (d.data()['teamMode'] == true) '2v2',
                ],
              ),
          ];
        });
      },
    );
  }
}

// ----------------------------------------------------------------------
// Préparation de la partie : joueurs (compte + avatar) et pions
// ----------------------------------------------------------------------

class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key, this.presetAccounts});

  /// Joueurs déjà connectés à la table (0 Rouge, 1 Vert, 2 Jaune, 3 Bleu).
  final Map<int, PlayerAccount>? presetAccounts;

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  int numPlayers = 4;
  int pawnCount = 4;
  bool doorSafe = true; // protection des portes (cases de départ)
  bool capForced = true; // capture obligatoire (sinon facultative : mise doublée ou forfait si ratée)
  bool starSafe = true; // protection des étoiles
  bool startOut = false; // pions déjà dehors au départ (pas besoin de 6)
  bool startDoor = false; // pions sur leur case de départ (pas besoin de 6)
  int autoSecs = 10; // délai du pilotage automatique (5, 10 ou 15 s)
  int stake = Wallet.minStake; // mise de chaque joueur (jetons)
  bool capturePay = false; // captures payantes
  int captureAmount = Wallet.minCapture; // montant par capture
  bool starting = false;
  bool optionsStep = false; // 2e page : options de jeu

  // --- Mode équipe (2 contre 2) ---------------------------------------
  bool teamMode = false;

  /// Binôme de chaque couleur (-1 = pas encore de binôme).
  final List<int> partners = [-1, -1, -1, -1];

  bool get teamsReady => !teamMode || partners.every((p) => p != -1);

  void _resetTeams() {
    for (int i = 0; i < 4; i++) {
      partners[i] = -1;
    }
  }

  String _label(int c) {
    if (accounts[c] != null) return accounts[c]!.name;
    final t = nameCtrls[c].text.trim();
    return t.isNotEmpty
        ? t
        : tr('Joueur ${colorLabel(c)}', 'Player ${colorLabel(c)}');
  }

  /// Le joueur [from] invite un autre joueur libre comme binôme.
  /// L'invité peut accepter ou refuser.
  Future<void> _invite(int from) async {
    final free = [
      for (final s in seats)
        if (s != from && partners[s] == -1) s,
    ];
    if (free.isEmpty) return;

    final target = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF14267A),
        title: Text(
          tr('${_label(from)} : inviter qui ?',
              '${_label(from)}: invite who?'),
          style: const TextStyle(color: Colors.white),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final f in free)
              ListTile(
                leading:
                    CircleAvatar(backgroundColor: colorList[f], radius: 12),
                title: Text(
                  _label(f),
                  style: const TextStyle(color: Colors.white),
                ),
                onTap: () => Navigator.pop(ctx, f),
              ),
          ],
        ),
      ),
    );
    if (target == null || !mounted) return;

    final accepted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF14267A),
        title: Text(
          tr('${_label(target)}, invitation !',
              "${_label(target)}, you're invited!"),
          style: const TextStyle(color: Colors.white),
        ),
        content: Text(
          tr(
            "${_label(from)} t'invite comme binôme. Tu acceptes ?",
            '${_label(from)} invites you as a partner. Do you accept?',
          ),
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text(
              'Refuser',
              style: TextStyle(color: Color(0xFFFF8A80)),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Accepter'),
          ),
        ],
      ),
    );
    if (!mounted) return;

    if (accepted == true) {
      setState(() {
        partners[from] = target;
        partners[target] = from;
      });
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              '${_label(target)} a refusé le binôme avec ${_label(from)}.',
              '${_label(target)} declined to partner with ${_label(from)}.',
            ),
          ),
        ),
      );
    }
  }

  void _breakTeam(int c) {
    setState(() {
      final m = partners[c];
      // Si le binôme était le même joueur (2 cases), on libère la 2e place.
      if (m != -1 && accounts[c] != null && accounts[m]?.uid == accounts[c]!.uid) {
        accounts.remove(c > m ? c : m);
      }
      partners[c] = -1;
      if (m != -1) partners[m] = -1;
    });
  }

  /// Le joueur de la couleur [c] joue aussi la place de son binôme (il paie 2 mises).
  void _toggleDouble(int c) {
    final m = partners[c];
    if (m == -1 || accounts[c] == null) return;
    setState(() {
      if (accounts[m]?.uid == accounts[c]!.uid) {
        accounts.remove(m);
      } else {
        accounts[m] = accounts[c]!;
      }
    });
  }

  Widget _teamSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 10),
        const Text(
          'Binômes',
          style: TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 8),
        for (final c in seats)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: [
                CircleAvatar(radius: 10, backgroundColor: colorList[c]),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    partners[c] == -1
                        ? tr('${_label(c)} : sans binôme',
                            '${_label(c)}: no partner')
                        : '${_label(c)} + ${_label(partners[c])}',
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
                if (partners[c] != -1 &&
                    c < partners[c] &&
                    accounts[c] != null &&
                    firebaseReady)
                  TextButton(
                    onPressed: () => _toggleDouble(c),
                    child: Text(
                      accounts[partners[c]]?.uid == accounts[c]!.uid
                          ? tr('1 joueur ✓', '1 player ✓')
                          : tr('Je joue les 2 cases', 'I play both seats'),
                    ),
                  ),
                partners[c] == -1
                    ? TextButton(
                        onPressed: () => _invite(c),
                        child: const Text('Inviter'),
                      )
                    : TextButton(
                        onPressed: () => _breakTeam(c),
                        child: const Text('Annuler'),
                      ),
              ],
            ),
          ),
      ],
    );
  }

  /// Nom du premier joueur dont le solde ne couvre pas la mise.
  String? get brokePlayer {
    if (!firebaseReady) return null;
    for (final s in seats) {
      final a = accounts[s];
      if (a == null) continue;
      final n = seats.where((x) => accounts[x]?.uid == a.uid).length; // 2 cases = 2 mises
      if (a.balance < stake * n + (capturePay ? captureAmount : 0)) {
        return a.name;
      }
    }
    return null;
  }

  Widget _stakePicker() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const JackpotBanner(),
        const SizedBox(height: 14),
        const Text(
          'Mise de chaque joueur (jetons)',
          style: TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 10),
        StakeField(
          stake: stake,
          players: seats.length,
          local: true,
          onChanged: (v) => _upd(() => stake = v),
        ),
        _switch(
          'Captures payantes',
          'Chaque pion capturé rapporte de l\'argent au joueur qui capture, '
              'pris sur le solde du joueur capturé.',
          capturePay,
          (v) => _upd(() => capturePay = v),
        ),
        if (capturePay) ...[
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
                  onSelected: (_) => _upd(() => captureAmount = v),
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
      ],
    );
  }

  /// Débite les mises sur le serveur, puis lance la partie.
  Future<void> _startGame() async {
    if (starting || stake < 0) return;
    String? localId;
    final uids = <String?>[null, null, null, null];
    final tokByColor = <String?>[null, null, null, null];

    if (firebaseReady) {
      setState(() => starting = true);
      try {
        final tokens = <String>[];
        for (final s in seats) {
          final a = accounts[s]!;
          uids[s] = a.uid;
          if (a.uid == FirebaseAuth.instance.currentUser?.uid) {
            final u = FirebaseAuth.instance.currentUser;
            tokens.add((await u?.getIdToken(true)) ?? '');
          } else {
            tokens.add(a.idToken ?? '');
          }
          tokByColor[s] = tokens.last;
        }
        localId = await Wallet.startLocalGame(
          stake: stake,
          tokens: tokens,
          names: [for (final s in seats) accounts[s]!.name],
          game: 'ludo',
          capturePay: capturePay ? captureAmount : 0,
          team: teamMode,
        );
      } catch (e) {
        if (!mounted) return;
        setState(() => starting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(Wallet.errorText(e))),
        );
        return;
      }
      if (!mounted) return;
      setState(() => starting = false);
    }

    final rematch = await Navigator.of(context).push<List<int>>(
      MaterialPageRoute<List<int>>(
        builder: (context) => LudoGame(
          numPlayers: numPlayers,
          // Position 54 : toujours 2 pions chacun.
          pawnCount: startOut ? 2 : pawnCount,
          doorSafe: doorSafe,
          starSafe: starSafe,
          startOut: startOut,
          startDoor: startDoor,
          autoSecs: autoSecs,
          capOptLocal: !capForced,
          partners: teamMode ? List<int>.from(partners) : null,
          localGameId: localId,
          accountUids: uids,
          accountTokens: tokByColor,
          stake: firebaseReady ? stake : 0,
          capturePayLocal: (firebaseReady && capturePay) ? captureAmount : 0,
          firstPlayer: _firstColor,
          names: [
            for (int i = 0; i < 4; i++)
              accounts[i]?.name ?? nameCtrls[i].text.trim(),
          ],
          avatars: List<IconData>.from(avatars),
        ),
      ),
    );
    _firstColor = 0;
    if (!mounted) return;

    // Des joueurs veulent rejouer : on relance avec ceux qui ont accepté.
    if (rematch != null && rematch.length >= 2) {
      await _rematch(rematch);
      return;
    }

    // Soldes à jour : le joueur principal est rechargé, les invités se
    // reconnectent pour la partie suivante.
    if (firebaseReady) {
      final u = FirebaseAuth.instance.currentUser;
      setState(() => accounts.removeWhere((k, _) => k != 0));
      if (u != null) _loadHost(u);
    }
  }

  /// Rejouer avec les joueurs qui ont accepté (leurs couleurs dans la partie
  /// finie). Ils reprennent les premières places, chacun repaie sa mise.
  Future<void> _rematch(List<int> accepted) async {
    final n = accepted.length;
    final newSeats = n == 2 ? [0, 2] : (n == 3 ? [0, 1, 2] : [0, 1, 2, 3]);
    // Le gagnant de la partie finie commence la suivante.
    final wi = accepted.indexOf(lastLocalWinner);
    _firstColor = wi >= 0 ? newSeats[wi] : 0;
    final oldAcc = Map<int, PlayerAccount>.from(accounts);
    final oldAv = List<IconData>.from(avatars);
    final oldTxt = [for (final c in nameCtrls) c.text];
    setState(() {
      numPlayers = n;
      accounts.clear();
      for (int i = 0; i < n; i++) {
        final from = accepted[i];
        final to = newSeats[i];
        final a = oldAcc[from];
        if (a != null) accounts[to] = a;
        avatars[to] = oldAv[from];
        nameCtrls[to].text = oldTxt[from];
      }
      if (n != 4) {
        teamMode = false;
        _resetTeams();
      }
    });
    await _startGame();
  }

  int _firstColor = 0; // couleur qui commence la prochaine partie

  static const List<IconData> avatarChoices = [
    Icons.person,
    Icons.face,
    Icons.face_3,
    Icons.person_outline,
    Icons.sports_esports,
    Icons.pets,
    Icons.rocket_launch,
    Icons.star,
    Icons.emoji_emotions,
    Icons.android,
    Icons.local_fire_department,
    Icons.music_note,
  ];
  // Sens horaire : Rouge, Vert, Jaune, Bleu → Rouge face à Jaune, Vert face à Bleu.
  static const List<String> colorNames = ['Rouge', 'Vert', 'Jaune', 'Bleu'];
  static const List<Color> colorList = [
    Color(0xFFE5262B),
    Color(0xFF22B14C),
    Color(0xFFFFC21A),
    Color(0xFF1E6BFF),
  ];

  late final List<TextEditingController> nameCtrls;
  final List<IconData> avatars = [
    Icons.person,
    Icons.face,
    Icons.face_3,
    Icons.person_outline,
  ];

  /// Comptes connectés, indexés par couleur (0 = Rouge = joueur principal).
  final Map<int, PlayerAccount> accounts = {};

  /// Tous les joueurs de la partie sont connectés (ou Firebase absent).
  bool get allConnected =>
      !firebaseReady || seats.every((s) => accounts.containsKey(s));

  /// Couleurs utilisées selon le nombre de joueurs (comme dans LudoGame).
  List<int> get seats =>
      numPlayers == 2 ? [0, 2] : (numPlayers == 3 ? [0, 1, 2] : [0, 1, 2, 3]);

  @override
  void initState() {
    super.initState();
    nameCtrls = List.generate(4, (_) => TextEditingController());
    // Le premier joueur est le compte déjà connecté (sauf si la table a déjà ses joueurs).
    final preset = widget.presetAccounts;
    if (preset != null && preset.isNotEmpty) {
      accounts.addAll(preset);
    } else if (firebaseReady) {
      final u = FirebaseAuth.instance.currentUser;
      if (u != null) _loadHost(u);
    }
  }

  @override
  void dispose() {
    for (final c in nameCtrls) {
      c.dispose();
    }
    _cfgTick.dispose();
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
    setState(() {
      accounts[0] = PlayerAccount(
        idToken: token,
        uid: u.uid,
        name: (u.displayName != null && u.displayName!.isNotEmpty)
            ? u.displayName!
            : (u.email ?? 'Joueur'),
        email: u.email ?? '',
        balance: bal,
      );
    });
  }

  Future<void> _connect(int color) async {
    final acc = await showPlayerLogin(
      context,
      colorName: colorLabel(color),
      color: colorList[color],
    );
    if (acc == null || !mounted) return;
    // Ludo par équipes : un même compte peut jouer les 2 places d'un binôme.
    final already = accounts.entries.any((e) =>
        e.key != color &&
        e.value.uid == acc.uid &&
        !(teamMode && partners[color] == e.key));
    if (already) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Ce compte joue déjà dans la partie.')),
      );
      return;
    }
    setState(() => accounts[color] = acc);
  }

  Future<void> _pickAvatar(int color) async {
    final choice = await showDialog<IconData>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF14267A),
        title: const Text(
          'Choisis ton avatar',
          style: TextStyle(color: Colors.white),
        ),
        content: SizedBox(
          width: 280,
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final a in avatarChoices)
                GestureDetector(
                  onTap: () => Navigator.pop(ctx, a),
                  child: CircleAvatar(
                    radius: 24,
                    backgroundColor: colorList[color],
                    child: Container(
                      decoration: a == avatars[color]
                          ? BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.white,
                                width: 3,
                              ),
                            )
                          : null,
                      alignment: Alignment.center,
                      child: Icon(a, color: Colors.white),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (choice != null) setState(() => avatars[color] = choice);
  }

  // ---- Table de jeu : le plateau sur toute la largeur, chaque joueur se connecte devant sa case ----

  /// Place de chaque couleur autour de la table : 0 Rouge (haut gauche), 1 Vert (haut droite),
  /// 2 Jaune (bas droite), 3 Bleu (bas gauche). Les places du haut sont tournées vers les joueurs d'en face.
  Widget _tableSetup() {
    final full = MediaQuery.of(context).size.width;
    final side = full - 8;
    const ph = 190.0;
    final h = ph * 2 + side + 16;
    Widget row(int a, int b, {required bool flip}) => SizedBox(
          height: ph,
          child: Row(children: [
            Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: _seatPanel(a, flip: flip))),
            Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: _seatPanel(b, flip: flip))),
          ]),
        );
    return SizedBox(
      height: h,
      child: OverflowBox(
        minWidth: full,
        maxWidth: full,
        minHeight: h,
        maxHeight: h,
        child: Column(children: [
          row(0, 1, flip: true),
          const SizedBox(height: 8),
          SizedBox(
            width: side,
            height: side,
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.35), blurRadius: 14, offset: const Offset(0, 6))],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: CustomPaint(
                  painter: _TablePreviewPainter(
                    colors: colorList,
                    active: [for (int c = 0; c < 4; c++) seats.contains(c)],
                    connected: [for (int c = 0; c < 4; c++) accounts.containsKey(c) || (!firebaseReady && seats.contains(c))],
                    pawns: pawnCount,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          row(3, 2, flip: false),
        ]),
      ),
    );
  }

  Widget _seatPanel(int c, {required bool flip}) {
    final active = seats.contains(c);
    final acc = accounts[c];
    final col = colorList[c];
    Widget body;
    if (!active) {
      body = Center(
        child: Text(tr('Place libre', 'Empty seat'), style: const TextStyle(color: Colors.white38, fontWeight: FontWeight.w700)),
      );
    } else {
      final head = Row(mainAxisSize: MainAxisSize.min, children: [
        GestureDetector(
          onTap: () => _pickAvatar(c),
          child: Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(shape: BoxShape.circle, color: col, border: Border.all(color: Colors.white, width: 2)),
            child: Icon(avatars[c], color: Colors.white, size: 18),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          tr('PLACE ${colorLabel(c).toUpperCase()}', 'SEAT ${colorLabel(c).toUpperCase()}'),
          style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w900, letterSpacing: 1),
        ),
      ]);
      Widget action;
      if (acc != null) {
        action = Row(mainAxisSize: MainAxisSize.min, children: [
          Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(acc.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14)),
            Text('💰 ${Wallet.format(acc.balance)}', style: const TextStyle(color: Color(0xFFFFE082), fontSize: 12)),
          ]),
          if (c != 0)
            IconButton(
              tooltip: tr('Changer de compte', 'Switch account'),
              onPressed: () => setState(() => accounts.remove(c)),
              icon: const Icon(Icons.logout, color: Colors.white70, size: 18),
            ),
        ]);
        action = Column(mainAxisSize: MainAxisSize.min, children: [
          action,
          const SizedBox(height: 4),
          SizedBox(
            height: 34,
            child: ElevatedButton(
              onPressed: () => _createFrom(c),
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF22B14C), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 18)),
              child: Text(tr('Créer la partie', 'Create game'), style: const TextStyle(fontWeight: FontWeight.w900)),
            ),
          ),
          const SizedBox(height: 4),
          SizedBox(
            height: 30,
            child: OutlinedButton.icon(
              onPressed: () => showSeatMenu(
                context,
                acc: acc,
                seatName: tr('Place ${colorLabel(c)}', 'Seat ${colorLabel(c)}'),
                color: col,
                flip: flip,
                onBalance: (b) {
                  if (!mounted) return;
                  setState(() => accounts[c] = PlayerAccount(uid: acc.uid, name: acc.name, email: acc.email, balance: b, idToken: acc.idToken));
                },
              ),
              icon: const Icon(Icons.account_balance_wallet_outlined, size: 16),
              label: Text(tr('Menu : recharger, retirer…', 'Menu: deposit, withdraw…'), style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
              style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: BorderSide(color: col, width: 1.5), padding: const EdgeInsets.symmetric(horizontal: 10)),
            ),
          ),
        ]);
      } else if (firebaseReady) {
        action = Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            height: 36,
            child: ElevatedButton(
              onPressed: () => _connect(c),
              style: ElevatedButton.styleFrom(backgroundColor: col, foregroundColor: c == 2 ? Colors.black : Colors.white, padding: const EdgeInsets.symmetric(horizontal: 18)),
              child: Text(tr('Se connecter', 'Sign in'), style: const TextStyle(fontWeight: FontWeight.w900)),
            ),
          ),
          TextButton(
            onPressed: () => _connect(c),
            style: TextButton.styleFrom(minimumSize: const Size(0, 26), padding: const EdgeInsets.symmetric(horizontal: 10)),
            child: Text(tr('Créer un compte', 'Create an account'), style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w700)),
          ),
        ]);
      } else {
        action = Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
          width: 140,
          child: TextField(
            controller: nameCtrls[c],
            maxLength: 12,
            onChanged: (_) => setState(() {}),
            style: const TextStyle(color: Colors.white),
            decoration: InputDecoration(
              counterText: '',
              isDense: true,
              hintText: tr('Joueur ${colorLabel(c)}', 'Player ${colorLabel(c)}'),
              hintStyle: const TextStyle(color: Colors.white54),
              filled: true,
              fillColor: Colors.white.withOpacity(0.12),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
            ),
          ),
          ),
          const SizedBox(height: 4),
          SizedBox(
            height: 34,
            child: ElevatedButton(
              onPressed: () => _createFrom(c),
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF22B14C), foregroundColor: Colors.white),
              child: Text(tr('Créer la partie', 'Create game'), style: const TextStyle(fontWeight: FontWeight.w900)),
            ),
          ),
        ]);
      }
      body = FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(mainAxisSize: MainAxisSize.min, children: [head, const SizedBox(height: 6), action]),
      );
    }
    final box = Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: active ? col.withOpacity(0.22) : Colors.white.withOpacity(0.05),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: active ? col : Colors.white12, width: 2),
      ),
      child: body,
    );
    return flip ? RotatedBox(quarterTurns: 2, child: box) : box;
  }

  Widget _playerRow(int color) {
    final acc = accounts[color];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          GestureDetector(
            onTap: () => _pickAvatar(color),
            child: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: colorList[color],
                border: Border.all(color: Colors.white, width: 2),
              ),
              child: Icon(avatars[color], color: Colors.white),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: acc != null
                ? Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      color: Colors.white.withOpacity(0.12),
                      border: Border.all(color: colorList[color], width: 1.5),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          acc.name,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          '💰 ${Wallet.format(acc.balance)}',
                          style: const TextStyle(
                            color: Color(0xFFFFE082),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  )
                : (firebaseReady
                    ? OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: BorderSide(color: colorList[color], width: 2),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        onPressed: () => _connect(color),
                        icon: const Icon(Icons.login),
                        label: Text(tr(
                          'Joueur ${colorLabel(color)} : se connecter',
                          'Player ${colorLabel(color)}: sign in',
                        )),
                      )
                    : TextField(
                        controller: nameCtrls[color],
                        maxLength: 12,
                        onChanged: (_) => setState(() {}),
                        style: const TextStyle(color: Colors.white),
                        cursorColor: const Color(0xFFFFC21A),
                        decoration: InputDecoration(
                          counterText: '',
                          isDense: true,
                          hintText: tr('Joueur ${colorLabel(color)}',
                              'Player ${colorLabel(color)}'),
                          hintStyle: const TextStyle(color: Colors.white54),
                          filled: true,
                          fillColor: Colors.white.withOpacity(0.12),
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 12),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide.none,
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: const BorderSide(
                                color: Color(0xFFFFC21A), width: 2),
                          ),
                        ),
                      )),
          ),
          if (acc != null && color != 0)
            IconButton(
              tooltip: tr('Changer de compte', 'Switch account'),
              onPressed: () => setState(() => accounts.remove(color)),
              icon: const Icon(Icons.logout, color: Colors.white70),
            ),
        ],
      ),
    );
  }

  Widget _switch(String title, String subtitle, bool value,
      void Function(bool) onChanged) {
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

  /// Rangée de choix (2/3/4, 1/2/3/4...). Si [enabled] est faux, la rangée
  /// est grisée et on ne peut plus changer la valeur.
  Widget _picker(
    String title,
    List<int> values,
    int current,
    void Function(int) onPick, {
    bool enabled = true,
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
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (final v in values)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: GestureDetector(
                      onTap: enabled ? () => onPick(v) : null,
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          color: v == current
                              ? const Color(0xFFFFC21A)
                              : Colors.white.withOpacity(0.12),
                        ),
                        child: Text(
                          '$v',
                          style: TextStyle(
                            fontSize: 18,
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

  // ---- Création de la partie depuis une place : configuration, puis demande aux autres joueurs ----

  final ValueNotifier<int> _cfgTick = ValueNotifier<int>(0);

  /// Modifie la configuration et rafraîchit aussi la fenêtre de configuration.
  void _upd(VoidCallback f) {
    setState(f);
    _cfgTick.value++;
  }

  bool _flipOf(int c) => c == 0 || c == 1; // places du haut : retournées vers les joueurs d'en face

  void _setTeams(bool v) {
    teamMode = v;
    if (v) {
      numPlayers = 4;
      partners[0] = 2;
      partners[2] = 0;
      partners[1] = 3;
      partners[3] = 1;
    } else {
      _resetTeams();
    }
  }

  String _summary() {
    final b = StringBuffer();
    b.writeln(tr('${seats.length} joueurs · ${startOut ? 2 : pawnCount} pion(s) chacun', '${seats.length} players · ${startOut ? 2 : pawnCount} pawn(s) each'));
    if (firebaseReady) {
      b.writeln(stake <= 0 ? tr('Partie gratuite', 'Free game') : tr('Mise de chacun : ${Wallet.format(stake)}', 'Stake each: ${Wallet.format(stake)}'));
      if (capturePay) b.writeln(tr('Captures payantes : ${Wallet.format(captureAmount)}', 'Paid captures: ${Wallet.format(captureAmount)}'));
    }
    if (teamMode) b.writeln(tr('Équipes 2 contre 2 (Rouge + Jaune contre Vert + Bleu)', 'Teams 2 vs 2 (Red + Yellow vs Green + Blue)'));
    b.writeln(capForced ? tr('Capture obligatoire', 'Capture compulsory') : tr('Capture facultative', 'Capture optional'));
    if (doorSafe) b.writeln(tr('Portes protégées', 'Doors protected'));
    if (starSafe) b.writeln(tr('Étoiles protégées', 'Stars protected'));
    if (startOut) b.writeln(tr('Position 54', 'Position 54'));
    if (startDoor) b.writeln(tr('Départ sur la case de départ', 'Start on the start square'));
    b.write(tr('Temps par tour : $autoSecs s', 'Time per turn: $autoSecs s'));
    return b.toString();
  }

  Widget _rot(int seat, Widget child) => _flipOf(seat) ? RotatedBox(quarterTurns: 2, child: child) : child;

  /// Le joueur de la place [c] règle la partie. Renvoie vrai s'il valide.
  Future<bool> _configure(int c) async {
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(10),
        child: _rot(
          c,
          Container(
            constraints: const BoxConstraints(maxWidth: 460),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF14267A),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: colorList[c], width: 3),
            ),
            child: ValueListenableBuilder<int>(
              valueListenable: _cfgTick,
              builder: (context, _, __) => Column(mainAxisSize: MainAxisSize.min, children: [
                Text(
                  tr('${_label(c)} crée la partie', '${_label(c)} creates the game'),
                  style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 8),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      _picker(tr('Nombre de joueurs', 'Number of players'), const [2, 3, 4], numPlayers, (v) => _upd(() {
                            numPlayers = v;
                            if (v != 4) _setTeams(false);
                          })),
                      const SizedBox(height: 14),
                      _picker(tr('Nombre de pions par joueur', 'Pawns per player'), const [1, 2, 3, 4], pawnCount, (v) => _upd(() => pawnCount = v), enabled: !startOut),
                      if (firebaseReady) ...[const SizedBox(height: 14), _stakePicker()],
                      const SizedBox(height: 8),
                      if (numPlayers == 4)
                        _switch(tr('Jouer en équipe (2 contre 2)', 'Team play (2 vs 2)'),
                            tr('Rouge + Jaune contre Vert + Bleu. Les binômes ne se capturent pas.', 'Red + Yellow vs Green + Blue. Partners do not capture each other.'),
                            teamMode, (v) => _upd(() => _setTeams(v))),
                      _switch(
                        tr('Capture obligatoire', 'Compulsory capture'),
                        capForced
                            ? tr('Tu dois capturer quand c\'est possible', 'You must capture when possible')
                            : tr('Facultative : si tu rates une capture, la mise doit être doublée ou c\'est le forfait', 'Optional: if you miss a capture, double your stake or forfeit'),
                        capForced,
                        (v) => _upd(() => capForced = v),
                      ),
                      _switch(tr('Protection des portes', 'Door protection'), tr('Un pion sur une case de départ ne peut pas être capturé', 'A pawn on a start square cannot be captured'), doorSafe, (v) => _upd(() => doorSafe = v)),
                      _switch(tr('Protection des étoiles', 'Star protection'), tr('Un pion sur une étoile ne peut pas être capturé', 'A pawn on a star cannot be captured'), starSafe, (v) => _upd(() => starSafe = v)),
                      _switch(tr('Position 54', 'Position 54'), tr('Pions déjà sur le plateau, près du centre ; 2 pions chacun', 'Pawns already on the board, near the centre; 2 pawns each'), startOut, (v) => _upd(() {
                            startOut = v;
                            if (v) {
                              pawnCount = 2;
                              startDoor = false;
                            }
                          })),
                      _switch(tr('Départ sur la case de départ', 'Start on the start square'), tr('Pas besoin de 6 au début', 'No 6 needed at the start'), startDoor, (v) => _upd(() {
                            startDoor = v;
                            if (v) startOut = false;
                          })),
                      const SizedBox(height: 10),
                      _picker(tr('Temps par tour (secondes)', 'Time per turn (seconds)'), const [5, 10, 15], autoSecs, (v) => _upd(() => autoSecs = v)),
                    ]),
                  ),
                ),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: Text(tr('Annuler', 'Cancel'), style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w800)),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF22B14C), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 14)),
                      child: Text(tr('Proposer la partie', 'Propose the game'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                    ),
                  ),
                ]),
              ]),
            ),
          ),
        ),
      ),
    );
    return ok == true;
  }

  /// Un autre joueur reçoit la demande devant sa case : il accepte ou refuse.
  Future<bool> _ask(int seat, int creator) async {
    final r = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(14),
        child: _rot(
          seat,
          Container(
            constraints: const BoxConstraints(maxWidth: 420),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFF14267A),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: colorList[seat], width: 3),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(tr('Place ${colorLabel(seat)} : ${_label(seat)}', 'Seat ${colorLabel(seat)}: ${_label(seat)}'),
                  style: TextStyle(color: colorList[seat] == const Color(0xFFFFC21A) ? const Color(0xFFFFE082) : Colors.white70, fontWeight: FontWeight.w900)),
              const SizedBox(height: 4),
              Text(tr('${_label(creator)} te propose une partie', '${_label(creator)} proposes a game'),
                  style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
              const SizedBox(height: 8),
              Text(_summary(), style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.35)),
              const SizedBox(height: 14),
              Row(children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFFFF8A80), side: const BorderSide(color: Color(0xFFFF8A80)), padding: const EdgeInsets.symmetric(vertical: 14)),
                    child: Text(tr('Refuser', 'Refuse'), style: const TextStyle(fontWeight: FontWeight.w900)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF22B14C), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 14)),
                    child: Text(tr('Accepter', 'Accept'), style: const TextStyle(fontWeight: FontWeight.w900)),
                  ),
                ),
              ]),
            ]),
          ),
        ),
      ),
    );
    return r == true;
  }

  /// Bouton « Créer la partie » d'une place : réglages, puis demande aux autres places en jeu.
  Future<void> _createFrom(int c) async {
    if (starting) return;
    if (!await _configure(c)) return;
    if (!mounted) return;
    // Les places concernées doivent être connectées.
    final missing = [for (final s in seats) if (firebaseReady && !accounts.containsKey(s)) s];
    if (missing.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(tr('Il manque : ${missing.map(colorLabel).join(', ')}. Chaque joueur doit se connecter devant sa case.',
            'Missing: ${missing.map(colorLabel).join(', ')}. Every player must sign in at their seat.')),
      ));
      return;
    }
    if (!seats.contains(c)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(tr('Avec ${seats.length} joueurs, la place ${colorLabel(c)} ne joue pas. Choisis 4 joueurs ou crée la partie depuis une autre place.',
            'With ${seats.length} players, seat ${colorLabel(c)} does not play. Pick 4 players or create the game from another seat.')),
      ));
      return;
    }
    final broke = brokePlayer;
    if (broke != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Solde insuffisant : $broke', 'Insufficient balance: $broke'))));
      return;
    }
    for (final s in seats) {
      if (s == c) continue;
      final yes = await _ask(s, c);
      if (!mounted) return;
      if (!yes) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(tr('${_label(s)} a refusé la partie.', '${_label(s)} refused the game.')),
        ));
        return;
      }
    }
    await _startGame();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: _appBackground,
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(children: [
                    IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.arrow_back, color: Colors.white)),
                    Text(tr('Table de jeu', 'Game table'), style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text(
                    tr('Chaque joueur se connecte devant sa case. Quand tout le monde est prêt, l\'un d\'eux appuie sur « Créer la partie » devant lui : les autres reçoivent la demande à accepter ou à refuser.',
                        'Each player signs in at their own seat. When everyone is ready, one of them taps “Create game” in front of them: the others get the request to accept or refuse.'),
                    style: const TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFFFC21A),
                      side: const BorderSide(color: Color(0xFFFFC21A), width: 1.6),
                      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
                    ),
                    onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const Ludo6Page())),
                    icon: const Icon(Icons.hexagon_outlined),
                    label: Text(tr('Ludo 5 joueurs (sans mise)', 'Ludo 5 players (no stake)'),
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
                if (starting) const LinearProgressIndicator(color: Color(0xFFFFC21A)),
                const SizedBox(height: 4),
                _tableSetup(),
                const SizedBox(height: 12),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ----------------------------------------------------------------------
// Le jeu (présentiel)
// ----------------------------------------------------------------------

/// Gagnant de la dernière partie en présentiel (pour la revanche).
int lastLocalWinner = -1;

class LudoGame extends StatefulWidget {
  const LudoGame({
    super.key,
    this.numPlayers = 4,
    this.pawnCount = 4,
    this.doorSafe = true,
    this.starSafe = true,
    this.startOut = false,
    this.startDoor = false,
    this.autoSecs = 10,
    this.capOptLocal = false,
    this.online,
    this.names,
    this.avatars,
    this.partners,
    this.localGameId,
    this.accountUids,
    this.accountTokens,
    this.stake = 0,
    this.capturePayLocal = 0,
    this.firstPlayer = 0,
  });

  /// Couleur qui joue en premier (le gagnant de la partie précédente).
  final int firstPlayer;

  final int numPlayers;
  final int pawnCount;
  final bool doorSafe; // portes (cases de départ) protégées
  final bool starSafe; // étoiles protégées

  /// Vrai : les pions démarrent déjà dehors (positions 43 et 44 de leur chemin).
  /// Un pion capturé retourne à la base et a besoin d'un 6 pour ressortir.
  final bool startOut;

  /// Vrai : les pions démarrent déjà sur leur case de départ (position 0).
  /// Un pion capturé retourne à la base et a besoin d'un 6 pour ressortir.
  final bool startDoor;

  /// Délai (5, 10 ou 15 s) avant le pilotage automatique.
  final int autoSecs;
  final bool capOptLocal; // présentiel : capture facultative
  final OnlineSession? online; // null = jeu en présentiel

  /// Pseudos choisis, indexés par couleur (Rouge, Vert, Jaune, Bleu).
  /// Une chaîne vide = nom par défaut.
  final List<String>? names;

  /// Avatars choisis, indexés par couleur.
  final List<IconData>? avatars;

  /// Binôme de chaque couleur (-1 = aucun). null = pas de mode équipe.
  final List<int>? partners;

  /// Présentiel avec mise : identifiant de la partie côté serveur.
  final String? localGameId;

  /// uid du compte de chaque couleur (pour verser les gains en présentiel).
  final List<String?>? accountUids;

  /// Jetons de connexion (présentiel) par couleur : prouvent les comptes pour les paris.
  final List<String?>? accountTokens;

  /// Mise de chaque joueur (0 = pas de mise).
  final int stake;

  /// Présentiel : montant payé par capture (0 = captures gratuites).
  final int capturePayLocal;

  @override
  State<LudoGame> createState() => _LudoGameState();
}

class _LudoGameState extends State<LudoGame> with TickerProviderStateMixin {
  // Cases étoiles (8 cases après chaque départ) et cases sûres (départs + étoiles)
  static const Set<int> safeStars = {8, 21, 34, 47};
  static const Set<int> doorCells = {0, 13, 26, 39};

  /// Cases protégées, selon les options choisies avant la partie.
  Set<int> get safeCells => {
        if (widget.doorSafe) ...doorCells,
        if (widget.starSafe) ...safeStars,
      };

  final Random random = Random();
  late int numPlayers = widget.numPlayers;
  late int pawnCount = widget.pawnCount;

  /// Position de départ du pion [i] : avec l'option « pions dehors »,
  /// les pions démarrent sur les positions 43 et 44 de leur chemin (les
  /// cases marquées près du centre) ; sinon ils sont à la base (-1).
  int _startPosOf(int i) =>
      widget.startOut ? 43 + (i % 2) : (widget.startDoor ? 0 : -1);

  // --- Abandon et retour à l'accueil ----------------------------------
  /// Couleurs des joueurs qui ont abandonné (ils perdent la partie).
  final Set<int> forfeited = {};

  /// Gagnant désigné par abandon (null = gagnant normal par les pions).
  int? winnerOverride;

  /// Vrai quand le joueur est revenu à l'accueil : le jeu joue à sa place.
  bool away = false;

  /// Un lancer, un déplacement ou un glisser de dé est en cours.
  bool get _busy => isRolling || isMoving || flightPhase != 0 || diceDragging;

  // --- Jeu en ligne ---------------------------------------------------
  bool get isOnline => widget.online != null;
  /// Spectateur : il regarde la partie en ligne sans pouvoir jouer.
  bool get isSpectator => widget.online?.spectator ?? false;
  /// Mes couleurs : un joueur peut avoir 2 places (Ludo par équipes, « 2 cases »).
  List<int> get _myColors {
    final o = widget.online;
    if (o == null || o.spectator) return const [];
    final mine = <int>[];
    for (int s = 0; s < o.uids.length && s < baseIdx.length; s++) {
      if (o.uids[s] == o.uid) mine.add(baseIdx[s]);
    }
    if (mine.isEmpty && o.mySeat >= 0 && o.mySeat < baseIdx.length) {
      mine.add(baseIdx[o.mySeat]);
    }
    return mine;
  }

  /// Ma couleur : celle qui joue maintenant si c'est une des miennes, sinon la première.
  int get _myColor {
    if (!(isOnline && !isSpectator)) return -1;
    final m = _myColors;
    if (m.isEmpty) return baseIdx[widget.online!.mySeat];
    return m.contains(currentPlayer) ? currentPlayer : m.first;
  }

  /// Ma couleur « de base » (stable) : sert à tourner le plateau.
  int get _myBaseColor {
    final m = _myColors;
    return m.isEmpty ? _myColor : m.first;
  }
  bool get _isMyTurn =>
      !isOnline ||
      _proxy ||
      (!isSpectator && currentPlayer == _myColor && _connected);

  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _sub;
  StreamSubscription<Map<String, dynamic>>? _replaySub;
  bool _firstSnap = true;

  /// Dernier état de la partie terminée (sert à proposer de rejouer).
  Map<String, dynamic>? _lastDoc;

  // --- Dé 3D : lancer visible chez les adversaires -----------------------
  /// Nombre de tours du dé sur chaque axe pendant le lancer.
  List<int> dieSpin = [2, 3, 1];

  /// Mon propre lancer est en cours (j'ignore les mises à jour reçues).
  bool _localRoll = false;

  /// Dernier lancer adverse déjà affiché.
  int _lastRollN = 0;

  // --- Connexion perdue : pilotage automatique, puis forfait ------------
  /// Coups joués à la place d'un joueur déconnecté avant son forfait.
  static const int maxAutoPlays = 5; // vies de départ : 20 s sans jouer = 1 vie perdue
  String ludoVariant = 'king'; // 'king' ou 'africain' (lu dans la partie en ligne)
  final Map<String, int> livesMax = {}; // uid -> vies totales (5 + achetées)
  final Map<String, String> diceSkins = {}; // uid -> dé choisi ('' = normal)
  int _maxLivesOf(String uid) => livesMax[uid] ?? maxAutoPlays;
  Color _dieColorOf(int colorIdx, Color def) {
    final u = _uidOfColor(colorIdx);
    return diceSkinColor(diceSkins[u]) ?? def;
  }

  /// Silence (en secondes) avant de considérer un joueur comme déconnecté.
  static const int staleSeconds = 10;

  final Map<String, int> autoCounts = {}; // uid -> coups joués à sa place
  final Map<String, Object?> _presenceVal = {};
  final Map<String, DateTime> _presenceAt = {};
  final DateTime _presenceStart = DateTime.now();
  DateTime _lastAck = DateTime.now(); // dernière écriture confirmée serveur
  Timer? _beat;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _presenceSub;
  bool _proxy = false; // vrai pendant qu'on joue à la place d'un absent

  /// Emojis envoyés aux joueurs (parties en ligne) : l'emoji s'affiche
  /// devant le joueur touché, chez tout le monde.
  EmojiReactions? _reactions;

  /// Ma connexion fonctionne (sinon je ne joue pas : mes écritures seraient
  /// en attente et écraseraient la partie au retour).
  bool get _connected =>
      DateTime.now().difference(_lastAck) < const Duration(seconds: 15);

  // --- Mode équipe (2 contre 2) ---------------------------------------
  /// Binôme d'une couleur (-1 = aucun).
  int _mateOf(int c) => widget.partners == null ? -1 : widget.partners![c];

  /// a et b sont-ils dans la même équipe ?
  bool _isMate(int a, int b) =>
      widget.partners != null && widget.partners![a] == b;

  /// Deux pions (ou plus) du même joueur ou de son binôme sur la même case
  /// forment un bloc : ils sont protégés de la capture.
  bool _isBlock(int p, int pos) {
    if (pos < 0 || pos >= 51) {
      return players[p].pawns.where((x) => x == pos).length >= 2;
    }
    // Pions du même joueur ou de son binôme sur la même case : protégés.
    final abs = (players[p].start + pos) % 52;
    int n = 0;
    for (int q = 0; q < players.length; q++) {
      if (q != p && !_isMate(p, q)) continue;
      for (final x in players[q].pawns) {
        if (x >= 0 && x < 51 && (players[q].start + x) % 52 == abs) n++;
      }
    }
    return n >= 2;
  }

  /// « Anna & Paul » en mode équipe, sinon juste le nom.
  String teamLabel(int c) {
    final m = _mateOf(c);
    return m == -1 ? nameOf(c) : '${nameOf(c)} & ${nameOf(m)}';
  }

  /// Ce joueur a fini tous ses pions (utilisé en mode équipe seulement :
  /// son binôme continue de jouer, on saute son tour).
  bool _finishedAll(int c) =>
      (widget.partners != null || finishTarget > 1) &&
      players[c].pawns.every((x) => x == 56);

  /// Il ne reste qu'un camp en jeu (un joueur, ou deux binômes).
  bool get _oneSideLeft {
    final a = activeIdx;
    return a.length == 1 ||
        (widget.partners != null && a.length == 2 && _mateOf(a[0]) == a[1]);
  }

  /// Captures payantes (montant par pion capturé, 0 = désactivé) : lu dans
  /// la partie en ligne.
  late int capturePay = widget.capturePayLocal;
  int _captureSeq = 0;

  // Avis de capture payante : le gagnant voit « +X » et le capturé « −X », avec le nouveau solde.
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _capSub;
  String _capSeen = '';
  bool _capFirst = true;

  void _listenCapNotice() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || !isOnline || isSpectator) return;
    _capSub = FirebaseFirestore.instance.collection('users').doc(uid).snapshots().listen((s) {
      final n = s.data()?['capNotice'];
      if (n is! Map) return;
      final id = '${n['id']}';
      if (_capFirst) {
        _capFirst = false;
        _capSeen = id; // avis déjà existant à l'arrivée : on ne l'affiche pas
        return;
      }
      if (id == _capSeen) return;
      _capSeen = id;
      if (!mounted) return;
      _showCapNotice(Map<String, dynamic>.from(n));
    }, onError: (Object _) {});
  }

  void _showCapNotice(Map<String, dynamic> n) {
    final gain = n['kind'] == 'gain';
    final amount = (n['amount'] as num?)?.toInt() ?? 0;
    final fee = (n['fee'] as num?)?.toInt() ?? 0;
    final bal = (n['balance'] as num?)?.toInt() ?? 0;
    final other = '${n['other'] ?? ''}';
    if (amount <= 0) return;
    final net = gain ? amount - fee : -amount;
    final m = ScaffoldMessenger.of(context);
    m.hideCurrentSnackBar();
    m.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 4),
        behavior: SnackBarBehavior.floating,
        backgroundColor: gain ? const Color(0xFF1B8A3A) : const Color(0xFFB3261E),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${net >= 0 ? '+' : '−'}${Wallet.format(net.abs())}  ${gain ? '(capture)' : '(pion capturé)'}',
              style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900),
            ),
            Text(
              gain
                  ? '${other.isEmpty ? '' : 'Capture sur $other · '}${fee > 0 ? 'frais ${Wallet.format(fee)} déduits · ' : ''}Nouveau solde : ${Wallet.format(bal)}'
                  : '${other.isEmpty ? '' : 'Capturé par $other · '}Nouveau solde : ${Wallet.format(bal)}',
              style: const TextStyle(color: Colors.white, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }

  // ---- Présentiel : paris avec alerte devant chaque joueur (Duel, Tape Répond) ----------------
  int? _tapA, _tapB; // couleurs des deux joueurs du Tape Répond en cours
  int _tapAmt = 0, _tapN = 0, _tapNet = 0; // mise, manches, bilan de A
  int _localDuels = 0;
  final List<List<int>> _cBets = []; // paris « 1er au couloir final » : [A, B, mise]
  bool _inCorridor(int c) => players[c].pawns.any((p) => p >= 51);

  void _corridorHit(int c) {
    if (_cBets.isEmpty) return;
    for (final b in List<List<int>>.from(_cBets)) {
      if (b[0] != c && b[1] != c) continue;
      final other = b[0] == c ? b[1] : b[0];
      _cBets.remove(b);
      if (_inCorridor(other) && other != c) {
        // l'autre y était déjà : personne ne gagne (ne devrait pas arriver)
        continue;
      }
      _corridorPay(c, other, b[2]);
    }
  }

  Future<void> _corridorPay(int win, int lose, int amount) async {
    final id = widget.localGameId;
    if (id == null) return;
    try {
      final r = await Wallet.localTapRound(
        id: id,
        amount: amount,
        winnerToken: await _tokenOfColor(win),
        loserToken: await _tokenOfColor(lose),
        eventId: 'k${DateTime.now().microsecondsSinceEpoch}',
      );
      if (!mounted) return;
      if (r['ok'] != true) {
        _lbToast('${tr('Couloir final : solde insuffisant pour', 'Final corridor: insufficient balance for')} ${nameOf(lose)}');
        return;
      }
      final gain = (r['gain'] as num?)?.toInt() ?? 0;
      _lbToast('🏁 ${nameOf(win)} ${tr('atteint le couloir final en premier', 'reaches the final corridor first')} : +${Wallet.format(gain)}');
    } catch (e) {
      _lbToast(Wallet.errorText(e));
    }
  }
  final Map<int, int> _tapRolls = {};
  bool get _tapOn => _tapA != null;

  bool get _canLocalBets {
    if (widget.localGameId == null || widget.online != null || gameOver) return false;
    final u = widget.accountUids;
    return u != null && u.where((x) => x != null).length >= 2;
  }

  void _lbToast(String s) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(s), duration: const Duration(seconds: 3)));
  }

  List<int> _betColors() => [
        for (int c = 0; c < 4; c++)
          if (_uidOfColor(c).isNotEmpty && !forfeited.contains(c)) c,
      ];

  Future<String> _tokenOfColor(int c) async {
    final uid = _uidOfColor(c);
    if (uid == FirebaseAuth.instance.currentUser?.uid) {
      return (await FirebaseAuth.instance.currentUser?.getIdToken(true)) ?? '';
    }
    final t = widget.accountTokens;
    return (t != null && c < t.length) ? (t[c] ?? '') : '';
  }

  Future<void> _localBetMenu() async {
    final colors = _betColors();
    if (colors.length < 2) return;
    int proposer = colors.contains(currentPlayer) ? currentPlayer : colors.first;
    String type = _tapOn ? 'stop' : 'tap';
    final ctrl = TextEditingController(text: '${widget.stake > 0 ? widget.stake : Wallet.minStake}');
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF102A5C),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
        return Padding(
          padding: EdgeInsets.fromLTRB(18, 16, 18, 16 + MediaQuery.of(ctx).viewInsets.bottom),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('Paris entre joueurs', 'Bets between players'),
                  style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w900)),
              const SizedBox(height: 4),
              Text(
                tr('Le joueur choisi propose : tous les autres reçoivent une alerte devant eux et acceptent ou refusent.',
                    'The chosen player offers: everyone else gets an alert in front of them to accept or decline.'),
                style: const TextStyle(color: Colors.white60, fontSize: 12),
              ),
              if (_tapOn) ...[
                const SizedBox(height: 10),
                Text(
                  '${tr('Tape Répond en cours', 'Tap & Answer running')} : ${nameOf(_tapA!)} ⚔ ${nameOf(_tapB!)} · ${Wallet.format(_tapAmt)}',
                  style: const TextStyle(color: Color(0xFFFFE082), fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFFC62828)),
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    _tapStop(tr('arrêté', 'stopped'));
                  },
                  child: Text(tr('STOP Tape Répond', 'STOP Tap & Answer')),
                ),
              ],
              const SizedBox(height: 12),
              Text(tr('Qui propose ?', 'Who offers?'),
                  style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
              Wrap(spacing: 8, children: [
                for (final c in colors)
                  ChoiceChip(
                    label: Text(nameOf(c)),
                    selected: proposer == c,
                    selectedColor: players[c].color,
                    onSelected: (_) => setS(() => proposer = c),
                  ),
              ]),
              const SizedBox(height: 8),
              Wrap(spacing: 8, children: [
                if (!_tapOn)
                  ChoiceChip(
                    label: Text('Tape Répond'),
                    selected: type == 'tap',
                    selectedColor: const Color(0xFFFFC21A),
                    onSelected: (_) => setS(() => type = 'tap'),
                  ),
                ChoiceChip(
                  label: Text(tr('1er au couloir final', 'First to final corridor')),
                  selected: type == 'corridor',
                  selectedColor: const Color(0xFFFFC21A),
                  onSelected: (_) => setS(() => type = 'corridor'),
                ),
                if (widget.stake > 0)
                  ChoiceChip(
                    label: Text(tr('Duel : victoire finale', 'Duel: final victory')),
                    selected: type == 'duel',
                    selectedColor: const Color(0xFFFFC21A),
                    onSelected: (_) => setS(() => type = 'duel'),
                  ),
              ]),
              const SizedBox(height: 6),
              Text(
                type == 'corridor'
                    ? tr('Le premier des deux dont un pion entre dans le couloir final gagne la mise. Elle est prélevée à ce moment-là.',
                        'The first of the two to get a pawn into the final corridor wins the stake, taken at that moment.')
                    : type == 'duel'
                    ? tr('Celui des deux dont l\'équipe gagne la partie empoche le pari. Aucun des deux ne gagne : mises rendues. Mises débitées tout de suite.',
                        'Whoever\'s team wins the game takes the bet. Neither wins: stakes refunded. Stakes charged right away.')
                    : tr('À chaque tour, le plus grand premier lancer gagne la mise. Égalité : rien. Les manches s\'enchaînent jusqu\'à STOP.',
                        'Each turn, the highest first roll wins the stake. Tie: nothing. Rounds chain until STOP.'),
                style: const TextStyle(color: Colors.white60, fontSize: 12),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: ctrl,
                keyboardType: TextInputType.number,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
                decoration: InputDecoration(
                  labelText: tr('Mise (FCFA)', 'Stake (FCFA)'),
                  labelStyle: const TextStyle(color: Colors.white60),
                  filled: true,
                  fillColor: Colors.white.withOpacity(0.1),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFFA000), foregroundColor: Colors.black),
                  onPressed: type == 'stop'
                      ? null
                      : () {
                          final amount = int.tryParse(ctrl.text.trim()) ?? 0;
                          if (amount < Wallet.minStake) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                                SnackBar(content: Text('${tr('Mise minimum', 'Minimum')} : ${Wallet.format(Wallet.minStake)}')));
                            return;
                          }
                          Navigator.of(ctx).pop();
                          _localBetAlert(proposer, type, amount);
                        },
                  child: Text(tr('Envoyer l\'alerte aux autres joueurs', 'Send the alert to the other players'),
                      style: const TextStyle(fontWeight: FontWeight.w900)),
                ),
              ),
            ]),
          ),
        );
      }),
    );
    ctrl.dispose();
  }

  Future<void> _localBetAlert(int proposer, String type, int amount) async {
    final colors = _betColors();
    final seats = [
      for (final c in colors) AlertSeat(nameOf(c), players[c].color, top: c == 0 || c == 1),
    ];
    final pi = colors.indexOf(proposer);
    if (pi < 0) return;
    final mate = widget.partners != null ? _mateOf(proposer) : -1;
    if (type == 'corridor' && _inCorridor(proposer)) {
      _lbToast(tr('Ton pion est déjà au couloir final.', 'Your pawn is already in the final corridor.'));
      return;
    }
    final audience = [
      for (int i = 0; i < colors.length; i++)
        if (i != pi && colors[i] != mate && !(type == 'corridor' && _inCorridor(colors[i]))) i,
    ];
    if (audience.isEmpty) return;
    final prize = Wallet.prize(amount * 2, local: true);
    final lines = type == 'corridor'
        ? [
            tr('1er pion au couloir final', 'First pawn in the final corridor'),
            '${tr('Gain', 'Win')} : ${Wallet.format(prize - amount)} (${tr('commission', 'fee')} ${Wallet.format(amount * 2 - prize)})',
            tr('Mise prélevée au moment du résultat', 'Stake taken when decided'),
          ]
        : type == 'duel'
        ? [
            tr('Duel · victoire finale', 'Duel · final victory'),
            '${tr('Gain', 'Win')} : ${Wallet.format(prize)} (${tr('commission', 'fee')} ${Wallet.format(amount * 2 - prize)})',
            tr('Mises débitées maintenant', 'Stakes charged now'),
          ]
        : [
            tr('Plus grand 1er lancer de chaque tour', 'Highest first roll each turn'),
            '${tr('Gain par manche', 'Win per round')} : ${Wallet.format(prize - amount)} (${tr('commission', 'fee')} ${Wallet.format(amount * 2 - prize)})',
            tr('Continu · bouton STOP', 'Continuous · STOP button'),
          ];
    final acc = await askLocalBet(
      context,
      seats: seats,
      proposer: pi,
      audience: audience,
      title: type == 'corridor' ? tr('1er au couloir', 'First to corridor') : (type == 'duel' ? tr('Duel', 'Duel') : 'Tape Répond'),
      lines: lines,
      amount: amount,
    );
    if (acc == null || !mounted) return;
    final opp = colors[acc];
    try {
      if (type == 'corridor') {
        _cBets.add([proposer, opp, amount]);
        _lbToast('🏁 ${nameOf(proposer)} ⚔ ${nameOf(opp)} · ${Wallet.format(amount)} · ${tr('1er au couloir final', 'first to the final corridor')}');
      } else if (type == 'duel') {
        await Wallet.localBet(
          id: widget.localGameId!,
          type: 'duel',
          amount: amount,
          proposerToken: await _tokenOfColor(proposer),
          opponentToken: await _tokenOfColor(opp),
        );
        _localDuels++;
        _lbToast('${nameOf(proposer)} ⚔ ${nameOf(opp)} · ${Wallet.format(amount)} · ${tr('duel accepté', 'duel accepted')}');
      } else {
        setState(() {
          _tapA = proposer;
          _tapB = opp;
          _tapAmt = amount;
          _tapN = 0;
          _tapNet = 0;
          _tapRolls.clear();
        });
        _lbToast('Tape Répond : ${nameOf(proposer)} ⚔ ${nameOf(opp)} · ${Wallet.format(amount)}');
      }
    } catch (e) {
      _lbToast(Wallet.errorText(e));
    }
  }

  void _tapStop(String why) {
    if (!_tapOn) return;
    final n = _tapN;
    final net = _tapNet;
    final a = nameOf(_tapA!);
    setState(() {
      _tapA = null;
      _tapB = null;
      _tapRolls.clear();
    });
    _lbToast('Tape Répond $why · $n ${tr('manches', 'rounds')} · $a ${net >= 0 ? '+' : ''}$net FCFA');
  }

  /// Premier lancer de chaque tour des deux joueurs du Tape Répond.
  void _tapRecord(int color, int v) {
    if (!_tapOn || (color != _tapA && color != _tapB)) return;
    if (_tapRolls.containsKey(color)) return;
    _tapRolls[color] = v;
    if (_tapRolls.length < 2) return;
    final a = _tapRolls[_tapA!]!;
    final b = _tapRolls[_tapB!]!;
    _tapRolls.clear();
    _tapN++;
    if (a == b) {
      _lbToast('Tape Répond · ${tr('manche', 'round')} $_tapN : $a – $b, ${tr('égalité', 'tie')}');
      return;
    }
    final win = a > b ? _tapA! : _tapB!;
    final lose = a > b ? _tapB! : _tapA!;
    _tapPay(win, lose, a, b);
  }

  Future<void> _tapPay(int win, int lose, int a, int b) async {
    final id = widget.localGameId;
    if (id == null) return;
    final n = _tapN;
    try {
      final r = await Wallet.localTapRound(
        id: id,
        amount: _tapAmt,
        winnerToken: await _tokenOfColor(win),
        loserToken: await _tokenOfColor(lose),
        eventId: 't${DateTime.now().microsecondsSinceEpoch}x$n',
      );
      if (!mounted) return;
      if (r['ok'] != true) {
        _tapStop('${tr('arrêté : solde insuffisant de', 'stopped: insufficient balance for')} ${nameOf(lose)}');
        return;
      }
      final gain = (r['gain'] as num?)?.toInt() ?? 0;
      setState(() => _tapNet += win == _tapA ? gain : -_tapAmt);
      _lbToast('Tape Répond · ${tr('manche', 'round')} $n : $a – $b, ${nameOf(win)} ${tr('gagne', 'wins')} ${Wallet.format(gain)}');
    } catch (e) {
      _lbToast(Wallet.errorText(e));
    }
  }

  /// Un bouton STOP devant chacun des deux joueurs, dans la zone libre entre les dés
  /// (en haut : retourné pour le joueur d'en face). Rouge et vert sont en haut, jaune et bleu en bas.
  List<Widget> _tapStopButtons() {
    Widget chip(int c) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Material(
            color: const Color(0xFFC62828),
            shape: const StadiumBorder(side: BorderSide(color: Colors.white, width: 1.5)),
            child: InkWell(
              customBorder: const StadiumBorder(),
              onTap: () => _tapStop('${tr('arrêté par', 'stopped by')} ${nameOf(c)}'),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                child: Text('✋ STOP · ${nameOf(c)}',
                    style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900)),
              ),
            ),
          ),
        );
    final both = [_tapA!, _tapB!];
    final top = [for (final c in both) if (c == 0 || c == 1) c];
    final bottom = [for (final c in both) if (!(c == 0 || c == 1)) c];
    return [
      if (top.isNotEmpty)
        Positioned(
          top: 190,
          left: 0,
          right: 0,
          child: Center(
            child: RotatedBox(quarterTurns: 2, child: Column(mainAxisSize: MainAxisSize.min, children: [for (final c in top) chip(c)])),
          ),
        ),
      if (bottom.isNotEmpty)
        Positioned(
          bottom: 150,
          left: 0,
          right: 0,
          child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [for (final c in bottom) chip(c)])),
        ),
    ];
  }

  /// Captures payantes : le serveur prend [capturePay] sur le solde de chaque
  /// joueur capturé et le verse au joueur qui a capturé.
  void _chargeCaptures(int capturer, List<int> victims) {
    final o = widget.online;
    final localId = widget.localGameId;
    if (capturePay <= 0 || victims.isEmpty) return;
    if (o != null ? o.spectator : localId == null) return;
    final gameId = o?.gameId ?? localId!;
    final capturerUid = _uidOfColor(capturer);
    if (capturerUid.isEmpty) return;
    for (final v in victims) {
      final victimUid = _uidOfColor(v);
      if (victimUid.isEmpty || victimUid == capturerUid) continue;
      _captureSeq++;
      final id = 'c${DateTime.now().microsecondsSinceEpoch}x$_captureSeq';
      Wallet.captureFee(
        gameId: gameId,
        capturerUid: capturerUid,
        victimUid: victimUid,
        eventId: id,
      ).then((r) {
        if (!mounted) return;
        // Le gain / la perte s'affichent via l'avis de capture (voir _listenCapNotice).
        // Le capturé n'avait pas assez pour payer : il perd la partie.
        if (r['eliminated'] == true && !gameOver) {
          _applyForfeit(
            v,
            reason: 'n\'a plus assez de solde pour payer la capture '
                'et perd la partie',
          );
        }
      }).catchError((Object _) {});
    }
  }

  /// uid du compte qui joue cette couleur (parties en ligne).
  String _uidOfColor(int color) {
    final o = widget.online;
    if (o == null) {
      // Présentiel : compte connecté pour chaque couleur.
      final u = widget.accountUids;
      return (u != null && color >= 0 && color < u.length)
          ? (u[color] ?? '')
          : '';
    }
    final seat = baseIdx.indexOf(color);
    return (seat >= 0 && seat < o.uids.length) ? o.uids[seat] : '';
  }

  /// On touche un joueur : la grille d'emojis s'ouvre à côté de lui, et
  /// l'emoji choisi s'affiche devant lui chez tous les joueurs.
  void _tagPlayer(BuildContext anchor, int color) {
    final r = _reactions;
    if (r == null) return;
    final target = _uidOfColor(color);
    if (target.isEmpty) return;
    showEmojiPicker(
      anchor,
      title: tr('Emoji pour ${nameOf(color)}', 'Emoji for ${nameOf(color)}'),
      onPick: (e) => r.send(target, e),
    );
  }

  /// Nom affiché pour une couleur (pseudo choisi, pseudo en ligne,
  /// « Joueur Rouge » sinon).
  String nameOf(int colorIndex) {
    final custom = widget.names;
    if (widget.online == null &&
        custom != null &&
        colorIndex < custom.length &&
        custom[colorIndex].isNotEmpty) {
      return custom[colorIndex];
    }
    final o = widget.online;
    if (o != null) {
      final seat = baseIdx.indexOf(colorIndex);
      if (seat >= 0 && seat < o.names.length) return o.names[seat];
    }
    return tr('Joueur ${players[colorIndex].display}',
        'Player ${tr(players[colorIndex].display)}');
  }

  /// Couleur du gagnant (null tant que la partie n'est pas finie).
  int? get winnerColor {
    if (!gameOver) return null;
    if (winnerOverride != null) return winnerOverride;
    for (final i in activeIdx) {
      final pw = players[i].pawns;
      if (pw.isNotEmpty && pw.every((p) => p == 56)) return i;
    }
    return null;
  }

  /// Classement en direct : pions arrivés, puis progression.
  /// Le gagnant est toujours premier une fois la partie finie.
  List<int> get ranking {
    final list = [...activeIdx];
    list.sort((a, b) {
      final fa = players[a].finished;
      final fb = players[b].finished;
      if (fa != fb) return fb.compareTo(fa);
      return progressOf(players[b]).compareTo(progressOf(players[a]));
    });
    final w = winnerColor;
    if (w != null && list.remove(w)) list.insert(0, w);
    return list;
  }

  /// Appelé chaque seconde : si le joueur ne fait rien pendant
  /// [autoSeconds] secondes, le jeu joue à sa place.
  /// Quand le joueur est à l'accueil, le jeu joue au hasard, sans attendre.
  void _tickAutopilot() {
    if (!mounted) return;
    _watchDisconnected();
    // Horloge du tour, visible devant la case de chaque joueur.
    final clockBusy = isRolling || isMoving || flightPhase != 0 || diceDragging;
    final csig = '$currentPlayer|$hasRolled|'
        '${players.map((p) => p.pawns.join(',')).join(';')}';
    if (_lifeTurnCur != -1 && currentPlayer != _lifeTurnCur) _lifeTurnCur = -1;
    if (gameOver || clockBusy || csig != _clockSig) {
      _clockSig = csig;
      _turnElapsed = 0;
    } else if (_turnElapsed < autoSeconds + 5) {
      _turnElapsed++;
    }
    if (away && !gameOver) {
      _bgPlay();
      return;
    }
    if (!autoPilot || gameOver) {
      _idle = 0;
      return;
    }
    final busyNow = isRolling || isMoving || flightPhase != 0 || diceDragging;
    final sig = '$currentPlayer|$hasRolled|'
        '${players.map((p) => p.pawns.join(',')).join(';')}';
    if (busyNow || sig != _lastSig || !_isMyTurn) {
      _lastSig = sig;
      _idle = 0;
      return;
    }
    _idle++;
    if (_idle >= autoSeconds) {
      _idle = 0;
      _loseLife();
      if (!forfeited.contains(currentPlayer)) _autoPlay();
    }
  }

  /// Vies : 5 par joueur. Un tour sans jouer pendant [autoSeconds] s coûte
  /// une vie (une seule par tour). À 0 vie, le joueur est déclaré forfait.
  int _lifeTurnCur = -1;
  void _loseLife() {
    final o = widget.online;
    if (o == null || o.spectator || gameOver) return;
    if (_lifeTurnCur == currentPlayer) return;
    _lifeTurnCur = currentPlayer;
    final n = (autoCounts[o.uid] ?? 0) + 1;
    setState(() => autoCounts[o.uid] = n);
    if (firebaseReady) {
      FirebaseFirestore.instance
          .collection('games')
          .doc(o.gameId)
          .update({'auto.${o.uid}': n}).catchError((_) {});
    }
    final cap = _maxLivesOf(o.uid);
    if (n >= cap) {
      _applyForfeit(currentPlayer, reason: 'a perdu toutes ses vies');
    } else {
      _snack(tr('⏱ Tu as perdu une vie : ${cap - n} restante(s).',
          '⏱ You lost a life: ${cap - n} left.'));
    }
  }

  /// Joue un coup au hasard, sans animation (joueur à l'accueil).
  void _bgPlay() {
    if (!_isMyTurn || gameOver || _busy) return;

    if (!hasRolled) {
      final v = _rollValue();
      setState(() {
        dice = v;
        pendingDice = v;
        lastRoll[currentPlayer] = v;
        _hist(currentPlayer, v);
        hasRolled = true;
        gameStarted = true;
        message = 'Pilotage automatique : $v.';
      });
      if (legalMoves().isEmpty) {
        if (v == 6) {
          setState(() {
            hasRolled = false;
            message = 'Un 6 ! Tu rejoues.';
          });
          _pushState();
        } else {
          nextTurn();
        }
      } else {
        _pushState();
      }
      return;
    }

    final legal = legalMoves();
    if (legal.isEmpty) {
      nextTurn();
      return;
    }
    movePawn(currentPlayer, legal[random.nextInt(legal.length)]);
  }

  void _snack(String text) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(seconds: 2)),
    );
  }

  /// Retour à l'accueil : la partie reste en mémoire, le jeu joue au hasard
  /// à ta place jusqu'à ce que tu reviennes avec « Reprendre la partie ».
  Future<void> _goHome() async {
    if (isSpectator) {
      Navigator.of(context).pop(); // le spectateur quitte simplement
      return;
    }
    if (gameOver) {
      Navigator.of(context).pop(); // partie finie : on quitte vraiment
      return;
    }
    if (_busy) {
      _snack('Attends la fin du coup en cours.');
      return;
    }
    _token++; // annule les suites d'animation en attente
    setState(() => away = true);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => const HomeScreen(resumable: true),
      ),
    );
    if (!mounted) return;
    setState(() {
      away = false;
      _idle = 0;
    });
  }

  /// Abandon : le joueur qui abandonne perd la partie.
  /// À 2 joueurs, l'autre gagne. À 3 ou 4, il est éliminé et la partie continue.
  /// En mode équipe, c'est toute l'équipe qui perd.
  Future<void> abandonGame() async {
    if (gameOver || isSpectator) return;
    if (_busy) {
      _snack('Attends la fin du coup en cours.');
      return;
    }
    final who = isOnline ? _myColor : currentPlayer;
    if (forfeited.contains(who)) return;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF14267A),
        title: const Text(
          'Abandonner la partie ?',
          style: TextStyle(color: Colors.white),
        ),
        content: Text(
          widget.partners != null
              ? tr('${teamLabel(who)} perdront la partie.',
                  '${teamLabel(who)} will lose the game.')
              : tr('${nameOf(who)} perdra la partie.',
                  '${nameOf(who)} will lose the game.'),
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'Abandonner',
              style: TextStyle(color: Color(0xFFFF8A80)),
            ),
          ),
        ],
      ),
    );
    if (ok != true || !mounted || gameOver || _busy) return;
    if (forfeited.contains(who)) return;

    _applyForfeit(who);
  }

  /// Applique l'abandon d'un joueur (et de son binôme en équipe) :
  /// abandon volontaire, ou forfait après une longue déconnexion.
  void _applyForfeit(int who, {String? reason}) {
    if (forfeited.contains(who)) return;
    final verb = reason ?? 'a abandonné';
    final mate = _mateOf(who);
    int next = who;

    setState(() {
      forfeited.add(who);
      players[who].pawns = List<int>.filled(pawnCount, -1);
      if (mate != -1) {
        forfeited.add(mate);
        players[mate].pawns = List<int>.filled(pawnCount, -1);
      }
      _token++;

      // Prochain joueur encore en jeu, dans l'ordre des tours
      final order = baseIdx;
      for (int k = 1; k <= order.length; k++) {
        final c = order[(order.indexOf(who) + k) % order.length];
        if (!forfeited.contains(c)) {
          next = c;
          break;
        }
      }

      if (_oneSideLeft) {
        winnerOverride = activeIdx.first;
        gameOver = true;
        message = '🏆 ${teamLabel(winnerOverride!)} gagne : '
            '${teamLabel(who)} $verb.';
      } else if (forfeited.contains(currentPlayer)) {
        currentPlayer = next;
        hasRolled = false;
        message = '${nameOf(who)} $verb. Au tour de ${nameOf(next)}.';
      } else {
        message = '${nameOf(who)} $verb.';
        if (hasRolled && legalMoves().isEmpty) _advanceTurn();
      }
    });
    if (_srv && isOnline) _srvAct('forfeit', seat: who);
    _pushState();
  }

  // Dé équitable, sauf quand tous les pions sont à la base : le 6 sort 2 fois sur 5.
  int _randomFace() {
    final pw = players[currentPlayer].pawns;
    if (pw.isNotEmpty && pw.every((p) => p == -1) && random.nextDouble() < 0.4) return 6;
    // Au finish : dernier pion dans le couloir final -> le chiffre exact sort 55 % du temps.
    final left = pw.where((p) => p != 56).toList();
    if (left.length == 1 && left.first >= 51 && left.first < 56 && random.nextDouble() < 0.55) {
      return 56 - left.first;
    }
    return random.nextInt(6) + 1;
  }

  /// Un des pions du joueur courant capturerait-il avec la face [f] ?
  bool _faceCaptures(int f) {
    final n = players[currentPlayer].pawns.length;
    for (int i = 0; i < n; i++) {
      if (_captureWith(i, f)) return true;
    }
    return false;
  }

  /// Valeur du prochain lancer. À l'arrivée, quand il ne reste qu'un pion
  /// à finir et qu'un seul lancer suffit, le joueur gagne en 5 lancers
  /// maximum : le 5e lancer donne exactement le nombre qu'il faut.
  int _rollValue() => _randomFace();

  void _autoPlay() {
    if (!_isMyTurn || gameOver) return;

    if (canRollNow) {
      // Le dé n'a pas été lancé : on le lance
      throwDice(_toRoot(diceKeys[currentPlayer]));
      return;
    }

    if (hasRolled && !isRolling && !isMoving && flightPhase == 0) {
      final legal = legalMoves();
      if (legal.isEmpty) return;

      // Priorité : capture > arrivée > sortir un pion > pion le plus avancé
      int score(int i) {
        final pos = players[currentPlayer].pawns[i];
        if (moveCaptures(i)) return 1000;
        if (pos != -1 && pos + dice == 56) return 500;
        if (pos == -1) return 300;
        return pos;
      }

      var best = legal.first;
      for (final i in legal) {
        if (score(i) > score(best)) best = i;
      }
      setState(() => message = 'Pilotage automatique : coup joué pour toi.');
      movePawn(currentPlayer, best);
    }
  }

  void _listenOnline() {
    final o = widget.online;
    if (o == null) return;
    if (o.replay != null) {
      // Revue d'une partie : on applique les états enregistrés, sans rien écrire.
      _replaySub = o.replay!.stream.listen((d) {
        if (!mounted) return;
        _applyRemoteNow(d);
      });
      return;
    }
    if (!firebaseReady) return;
    _sub = FirebaseFirestore.instance
        .collection('games')
        .doc(o.gameId)
        .snapshots()
        .listen((snap) {
      final d = snap.data();
      if (d == null || !mounted) return;
      _srv = d['srv'] == true;
      _kvpDoc = d;
      if (d['over'] == true) setState(() => _lastDoc = d);
      if (snap.metadata.hasPendingWrites) return;
      if (_localRoll) return; // mon propre lancer est en cours
      if (_srv) {
        _latestDoc = d;
        if (_rollHold) return; // animation du dé adverse en cours
      }
      final jp = (d['jackpot'] as num?)?.toInt() ?? 0;
      if (jp > 0 && jp != jackpotWon) setState(() => jackpotWon = jp);
      final first = _firstSnap;
      _firstSnap = false;

      // Un adversaire lance le dé : on montre l'animation 3D.
      final roll = d['roll'];
      if (roll is Map) {
        final n = (roll['n'] as num?)?.toInt() ?? 0;
        if (first) {
          _lastRollN = n;
        } else if (n != _lastRollN && roll['by'] != o.uid) {
          _lastRollN = n;
          if (_srv) {
            // Le dé de l'adversaire roule aussi chez moi (1 à 2 s).
            _rollHold = true;
            final curSeat = (d['cur'] as num?)?.toInt() ?? currentPlayer;
            // Face réellement tirée : le dé roule directement vers elle
            // (plus de chiffre au hasard puis un second).
            int? real;
            final lrl = d['lastRoll'];
            if (d['hasRolled'] == true) {
              real = (d['dice'] as num?)?.toInt();
            } else if (lrl is List && curSeat >= 0 && curSeat < lrl.length) {
              real = (lrl[curSeat] as num?)?.toInt();
            }
            if (real != null && (real < 1 || real > 6)) real = null;
            _showRemoteRoll(curSeat, result: real).whenComplete(() {
              _rollHold = false;
              final last = _latestDoc;
              if (mounted && last != null) _applyRemote(last);
            });
            return;
          }
          _showRemoteRoll((d['cur'] as num?)?.toInt() ?? currentPlayer);
          return;
        }
      }

      if (!first && d['writer'] == o.uid) return; // c'est mon propre coup
      _applyRemote(d);
    });
  }

  /// Prévient les autres joueurs que je lance le dé.
  // --- Partie « serveur » : le serveur lance le dé et valide les coups -----
  bool _srv = false;
  Timer? _kvpTimer;
  Map<String, dynamic>? _kvpDoc;
  bool _kvpBusy = false;

  /// Fait jouer les joueurs virtuels (🤖 Bot) : un seul joueur humain de la table
  /// (le plus petit identifiant) demande au serveur de jouer leur tour.
  Future<void> _kvpDrive() async {
    final o = widget.online;
    final d = _kvpDoc;
    if (o == null || d == null || _kvpBusy || !mounted) return;
    if (d['status'] != 'playing' || d['over'] == true) return;
    final all = [for (final u in (d['uids'] as List? ?? const [])) '$u'];
    // Détecté d'après les joueurs (marche aussi après « Rejouer »), pas d'après un indicateur.
    if (!all.any((u) => u.startsWith('bot_'))) return;
    final me = FirebaseAuth.instance.currentUser?.uid;
    if (me == null || o.spectator || !all.contains(me)) return;
    if (d['srv'] != true) {
      if (mounted && !message.startsWith('Bot')) {
        setState(() => message = 'Bot inactif : partie non gérée par le serveur (SERVER_AUTH=1 manquant dans Cloudflare ?).');
      }
      return;
    }
    _kvpBusy = true;
    try {
      final r = await Wallet.kvpTick(o.gameId);
      // Diagnostic visible (temporaire) : le serveur ne fait pas jouer le bot.
      if (r['reason'] == 'srv' && mounted) {
        setState(() => message = 'Bot inactif : partie non gérée par le serveur (variable SERVER_AUTH=1 manquante ?).');
      }
    } catch (e) {
      if (mounted) setState(() => message = 'Bot : ${Wallet.errorText(e)}');
    } finally {
      _kvpBusy = false;
    }
  }

  bool _rollHold = false;
  Map<String, dynamic>? _latestDoc;

  /// Envoie une action au serveur. Renvoie sa réponse, ou null en cas d'échec
  /// (l'état est alors relu depuis le serveur).
  Future<Map<String, dynamic>?> _srvAct(String act,
      {int? pawn, int? seat, bool? dbl}) async {
    final o = widget.online;
    if (o == null) return null;
    // Je joue moi-même : mon compteur « joué par le bot » repart à zéro.
    try {
      return await Wallet.ludoAct(
        o.gameId,
        act,
        pawn: pawn,
        seat: seat,
        dbl: dbl,
        proxy: (seat ?? currentPlayer) != _myColor,
      );
    } catch (_) {
      _resync();
      return null;
    }
  }

  /// Remet à zéro mon compteur de coups joués par le bot (visible de tous).
  void _resetMyAuto() {
    final o = widget.online;
    if (o == null || o.spectator || !firebaseReady) return;
    if ((autoCounts[o.uid] ?? 0) == 0) return;
    if (mounted) setState(() => autoCounts[o.uid] = 0);
    FirebaseFirestore.instance
        .collection('games')
        .doc(o.gameId)
        .update({'auto.${o.uid}': 0}).catchError((_) {});
  }

  /// Relit la partie sur le serveur et remet l'écran d'accord avec elle.
  Future<void> _resync() async {
    final o = widget.online;
    if (o == null || !firebaseReady) return;
    try {
      final snap = await FirebaseFirestore.instance
          .collection('games')
          .doc(o.gameId)
          .get();
      final d = snap.data();
      if (d != null && mounted) {
        _token++;
        _applyRemoteNow(d);
      }
    } catch (_) {}
  }

  void _pushRoll() {
    final o = widget.online;
    if (_srv) return; // le serveur écrit lui-même le lancer
    if (o == null || o.spectator || !firebaseReady) return;
    FirebaseFirestore.instance.collection('games').doc(o.gameId).update({
      'roll': {'by': o.uid, 'n': DateTime.now().millisecondsSinceEpoch},
    }).then((_) {}, onError: (_) {});
  }

  /// Anime le dé d'un adversaire (vu sur mon écran).
  Future<void> _showRemoteRoll(int cur, {int? result}) async {
    if (!mounted || gameOver) return;
    final token = ++_token;
    try {
      final from = _toRoot(diceKeys[cur]);
      setState(() {
        currentPlayer = cur;
        isRolling = true;
        flightPhase = 1;
        pendingDice = result ?? (random.nextInt(6) + 1);
        dieKnown = true;
        _dieSettled = Completer<void>();
        dieSpin = [
          (random.nextBool() ? 1 : -1) * (1 + random.nextInt(2)),
          (random.nextBool() ? 1 : -1) * (2 + random.nextInt(2)),
          (random.nextBool() ? 1 : -1) * (1 + random.nextInt(2)),
        ];
        flightFrom = from;
        flightTo = from; // le dé tourne sur place
        message = tr('${nameOf(cur)} lance le dé...',
            '${nameOf(cur)} is rolling...');
      });
      sfx.roll();
    } catch (_) {
      return;
    }
    _flight.duration = const Duration(milliseconds: 190);
    await _flight.forward(from: 0);
    if (!mounted || token != _token) return;
    // Le résultat n'est pas encore arrivé : on cache le dé volant.
    if (flightPhase == 1) {
      setState(() {
        isRolling = false;
        flightPhase = 0;
      });
    }
  }

  // --- Pions adverses : déplacement case par case -----------------------
  bool _remoteBusy = false;
  final List<Map<String, dynamic>> _remoteQueue = [];

  /// Reçoit l'état envoyé par un adversaire. Si un de ses pions a avancé,
  /// on le fait avancer case par case (comme chez lui) avant d'afficher le
  /// nouvel état. Les états reçus pendant l'animation sont mis en file.
  void _applyRemote(Map<String, dynamic> d) {
    if (_remoteBusy) {
      _remoteQueue.add(d);
      // Trop de retard : on ne garde que le plus récent (les pions sautent).
      if (_remoteQueue.length > 4) {
        _remoteQueue.removeRange(0, _remoteQueue.length - 1);
      }
      return;
    }
    _processRemote(d);
  }

  Future<void> _processRemote(Map<String, dynamic> d) async {
    // Pions qui ont avancé de quelques cases (un lancer = 6 cases au plus).
    // Le tout premier état reçu n'est jamais animé.
    final steps = <List<int>>[]; // [couleur, pion, départ, arrivée]
    if (_remoteSeen) {
      for (int p = 0; p < 4; p++) {
        final l = d['p$p'];
        if (l is! List) continue;
        final target = l.map((e) => (e as num).toInt()).toList();
        final cur = players[p].pawns;
        for (int i = 0; i < target.length && i < cur.length; i++) {
          final from = cur[i];
          final to = target[i];
          if (from >= 0 && to > from && to - from <= 6) {
            steps.add([p, i, from, to]);
          }
        }
      }
    }

    if (steps.isEmpty) {
      _applyRemoteNow(d);
      _nextRemote();
      return;
    }

    _remoteBusy = true;
    if (mounted) setState(() => isMoving = true);
    for (final s in steps) {
      for (int pos = s[2] + 1; pos <= s[3]; pos++) {
        if (!mounted) return;
        if (pos == 56) {
          sfx.arrive();
        } else {
          sfx.step();
        }
        setState(() => players[s[0]].pawns[s[1]] = pos);
        await Future<void>.delayed(Duration(milliseconds: stepMs));
      }
    }
    if (!mounted) return;
    _applyRemoteNow(d);
    _remoteBusy = false;
    _nextRemote();
  }

  void _nextRemote() {
    if (_remoteBusy || _remoteQueue.isEmpty) return;
    _processRemote(_remoteQueue.removeAt(0));
  }

  void _applyRemoteNow(Map<String, dynamic> d) {
    final before = [for (final p in players) List<int>.from(p.pawns)];
    final wasOver = gameOver;
    final wasRolled = hasRolled;
    final seenBefore = _remoteSeen;
    capturePay = (d['capturePay'] as num?)?.toInt() ?? capturePay;
    if (isOnline) {
      capOpt = d['capOpt'] == true;
      forcedCapture = !capOpt;
    }
    final cmRaw = d['capMiss'];
    _capMiss = cmRaw is Map ? Map<String, dynamic>.from(cmRaw) : null;
    setState(() {
      for (int i = 0; i < 4; i++) {
        final l = d['p$i'];
        if (l is List) {
          players[i].pawns = l.map((e) => (e as num).toInt()).toList();
        }
      }
      currentPlayer = (d['cur'] as num?)?.toInt() ?? currentPlayer;
      hasRolled = d['hasRolled'] == true;
      dice = (d['dice'] as num?)?.toInt() ?? dice;
      final lr = d['lastRoll'];
      if (lr is List && lr.length == 4) {
        for (int i = 0; i < 4; i++) {
          final nv = (lr[i] as num).toInt();
          if (nv != lastRoll[i] && !(_localRoll && i == currentPlayer)) _hist(i, nv);
          lastRoll[i] = nv;
        }
      }
      final f = d['forfeited'];
      if (f is List) {
        forfeited
          ..clear()
          ..addAll(f.map((e) => (e as num).toInt()));
      }
      ludoVariant = 'king';
      final lm = d['lives'];
      if (lm is Map) {
        livesMax
          ..clear()
          ..addAll(lm.map((k, v) => MapEntry('$k', (v as num).toInt())));
      }
      final sk = d['skins'];
      if (sk is Map) {
        diceSkins
          ..clear()
          ..addAll(sk.map((k, v) => MapEntry('$k', '$v')));
      }
      final au = d['auto'];
      if (au is Map) {
        autoCounts
          ..clear()
          ..addAll(au.map((k, v) => MapEntry('$k', (v as num).toInt())));
      }
      final w = (d['winner'] as num?)?.toInt() ?? -1;
      winnerOverride = w >= 0 ? w : null;
      finishTarget = (d['finishTarget'] as num?)?.toInt() ?? finishTarget;
      final fo = d['finishOrder'];
      if (fo is List) {
        finishOrder
          ..clear()
          ..addAll(fo.map((e) => (e as num).toInt()));
      }
      message = (d['msg'] as String?) ?? message;
      gameOver = d['over'] == true;
      if (((d['rev'] as num?) ?? 0) > 0) gameStarted = true;
      isRolling = false;
      isMoving = false;
      diceDragging = false;
      flightPhase = 0;
    });
    _soundsForRemote(before, wasOver);
    _checkCapMiss();
    // Un adversaire vient de faire un 6 : son du 6.
    if (seenBefore && hasRolled && !wasRolled && dice == 6) sfx.six();
    if (gameOver) _settle();
  }

  bool _remoteSeen = false;

  /// Capture facultative manquée : le serveur a annulé le coup et attend la décision du joueur.
  void _checkCapMiss() {
    final cm = _capMiss;
    if (cm == null || !mounted) return;
    final seat = (cm['seat'] as num?)?.toInt() ?? -1;
    final mine = !isSpectator && (_myColors.contains(seat) || _myColor == seat);
    setState(() {
      message = mine
          ? '⚠️ Capture manquée : le pion à capturer clignote. Double ta mise ou abandonne.'
          : '⚠️ ${nameOf(seat)} a manqué une capture : décision en cours…';
    });
    if (mine && !_capDlg) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_capDlg && _capMiss != null) _showCapMissDialog(_capMiss!);
      });
    }
  }

  /// Présentiel : le joueur a raté une capture. Son coup est annulé, le pion qui devait capturer clignote.
  Future<void> _localCapMiss(List<int> caps) async {
    final who = currentPlayer;
    setState(() {
      _capMiss = {'seat': who, 'caps': caps, 'extra': widget.stake, 't': DateTime.now().millisecondsSinceEpoch};
      message = '⚠️ ${nameOf(who)} a manqué une capture : le pion à capturer clignote.';
    });
    var dbl = false;
    while (mounted) {
      dbl = (await showDialog<bool>(
            context: context,
            barrierDismissible: false,
            barrierColor: Colors.black26,
            builder: (_) => _CapMissDialog(extra: widget.stake, seconds: 30),
          )) ??
          false;
      if (!dbl) break;
      try {
        await Wallet.localCapDouble(widget.localGameId!, _uidOfColor(who));
        break;
      } catch (e) {
        if (!mounted) return;
        _snack(Wallet.errorText(e));
        // solde insuffisant : on repropose (le joueur peut abandonner)
      }
    }
    if (!mounted) return;
    setState(() => _capMiss = null);
    await movePawn(who, caps.first); // le système joue la capture à sa place
    if (!mounted || gameOver) return;
    if (!dbl) _applyForfeit(who, reason: 'a manqué une capture et refuse de doubler sa mise : forfait');
  }

  Future<void> _showCapMissDialog(Map<String, dynamic> cm) async {
    _capDlg = true;
    final extra = (cm['extra'] as num?)?.toInt() ?? 0;
    final t0 = (cm['t'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch;
    final left = 30 - ((DateTime.now().millisecondsSinceEpoch - t0) / 1000).floor();
    final dbl = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black26,
      builder: (_) => _CapMissDialog(extra: extra, seconds: left.clamp(3, 30)),
    );
    _capDlg = false;
    if (!mounted) return;
    final r = await _srvAct('capdecide', dbl: dbl ?? false);
    if (r == null && dbl == true && mounted) {
      // refusé par le serveur (solde insuffisant…) : on repropose le choix
      _snack(tr('Impossible de doubler la mise (solde insuffisant ?). Recharge ou abandonne.',
          'Could not double the stake (insufficient balance?). Top up or give up.'));
      Future<void>.delayed(const Duration(milliseconds: 600), () {
        if (mounted && _capMiss != null && !_capDlg) _showCapMissDialog(_capMiss!);
      });
      return;
    }
    await _resync();
  }

  /// Joue le son du coup d'un adversaire (pas, capture, arrivée, victoire).
  void _soundsForRemote(List<List<int>> before, bool wasOver) {
    // Le tout premier état reçu est l'état de départ : pas de son.
    if (!_remoteSeen) {
      _remoteSeen = true;
      return;
    }
    var moved = false, captured = false, arrived = false;
    for (int i = 0; i < 4; i++) {
      final b = before[i];
      final a = players[i].pawns;
      for (int k = 0; k < a.length && k < b.length; k++) {
        if (a[k] == b[k]) continue;
        if (a[k] == -1 && b[k] >= 0) {
          captured = true;
        } else if (a[k] == 56) {
          arrived = true;
        } else if (a[k] > b[k]) {
          moved = true;
        }
      }
    }
    if (gameOver && !wasOver) {
      sfx.win();
    } else if (captured) {
      sfx.capture();
    } else if (arrived) {
      sfx.arrive();
    } else if (moved) {
      sfx.step();
    }
  }

  /// « Je suis là » toutes les 5 s, et écoute des autres joueurs.
  void _startPresence() {
    final o = widget.online;
    if (o == null || o.spectator || !firebaseReady) return;
    final col = FirebaseFirestore.instance
        .collection('games')
        .doc(o.gameId)
        .collection('presence');

    void beat() {
      col.doc(o.uid).set({'t': DateTime.now().millisecondsSinceEpoch}).then(
        (_) => _lastAck = DateTime.now(),
        onError: (_) {},
      );
    }

    beat();
    _beat = Timer.periodic(const Duration(seconds: 3), (_) => beat());
    _kvpTimer = Timer.periodic(const Duration(milliseconds: 500), (_) => _kvpDrive());

    // On note quand la présence de chacun a changé pour la dernière fois
    // (horloge locale : pas de décalage entre téléphones).
    _presenceSub = col.snapshots().listen((snap) {
      for (final d in snap.docs) {
        final t = d.data()['t'];
        if (_presenceVal[d.id] != t) {
          _presenceVal[d.id] = t;
          _presenceAt[d.id] = DateTime.now();
        }
      }
    }, onError: (_) {});
  }

  bool _isStale(String uid) {
    if (uid.startsWith('bot_')) return false; // un joueur virtuel n'est jamais « déconnecté » : pas de pilote auto ni de forfait
    final at = _presenceAt[uid] ?? _presenceStart;
    return DateTime.now().difference(at) > const Duration(seconds: staleSeconds);
  }
  /// Si le joueur dont c'est le tour est déconnecté, le joueur connecté de
  /// plus petite couleur joue à sa place (au hasard). Après 15 coups, il est
  /// déclaré forfait et la partie continue sans lui. S'il revient avant,
  /// sa présence redevient fraîche et il reprend son jeu.
  void _watchDisconnected() {
    final o = widget.online;
    if (o == null || o.spectator || gameOver || o.uids.isEmpty) return;
    if (!_connected || _busy) return;

    final cur = currentPlayer;
    if (forfeited.contains(cur)) return;
    final seat = baseIdx.indexOf(cur);
    if (seat < 0 || seat >= o.uids.length) return;
    final targetUid = o.uids[seat];
    if (targetUid == o.uid || !_isStale(targetUid)) return;

    // Arbitre : le premier joueur connecté (hors absent) par ordre de couleur.
    int? arbiter;
    for (final c in activeIdx) {
      if (c == cur) continue;
      final s = baseIdx.indexOf(c);
      if (s < 0 || s >= o.uids.length) continue;
      final u = o.uids[s];
      if (u == o.uid || !_isStale(u)) {
        arbiter = c;
        break;
      }
    }
    if (arbiter == null || !_myColors.contains(arbiter)) return;

    final count = autoCounts[targetUid] ?? 0;
    if (count >= _maxLivesOf(targetUid)) {
      _applyForfeit(cur, reason: 'est déclaré forfait (connexion perdue)');
      return;
    }
    if (!hasRolled) {
      autoCounts[targetUid] = count + 1; // un lancer = un coup
      if (mounted) setState(() {});
      FirebaseFirestore.instance
          .collection('games')
          .doc(o.gameId)
          .update({'auto.$targetUid': count + 1}).catchError((_) {});
    }

    _proxy = true;
    try {
      _bgPlay();
    } finally {
      _proxy = false;
    }
  }

  bool _settled = false;
  bool _chainBusy = false;

  /// Ludo Africain : après double 1 (ou série en position 54), rejoint la partie suivante.
  Future<void> _followChain(String gameId) async {
    if (_chainBusy) return;
    _chainBusy = true;
    try {
      for (int k = 0; k < 10; k++) {
        Map<String, dynamic> r;
        try {
          r = await Wallet.ludoChainNext(gameId);
        } catch (_) {
          return;
        }
        final next = r['nextId'];
        if (next is String && next.isNotEmpty) {
          if (!mounted) return;
          setState(() => message = tr('Nouvelle partie dans 5 secondes...', 'New game in 5 seconds...'));
          await Future.delayed(const Duration(seconds: 5));
          if (!mounted) return;
          Navigator.of(context).pushReplacement(
              MaterialPageRoute<void>(builder: (_) => OnlineGameRoom(gameId: next)));
          return;
        }
        if (r['wait'] == true) {
          await Future.delayed(const Duration(milliseconds: 450));
          continue;
        }
        final why = r['reason'];
        if (why is String && mounted) _snack(why);
        return;
      }
    } finally {
      _chainBusy = false;
    }
  }
  /// Jackpot gagné à la fin de cette partie (0 = pas de jackpot).
  int jackpotWon = 0;

  /// Fin de partie avec mise : le serveur verse la cagnotte aux gagnants.
  Future<void> _settle() async {
    if (_settled || !gameOver || isSpectator || !firebaseReady) return;
    final o = widget.online;
    final localId = widget.localGameId;
    if (o == null && localId == null) return;
    _settled = true;
    try {
      if (o != null) {
        await Wallet.settleOnline(o.gameId);
      } else {
        final w = winnerColor;
        if (w == null) {
          _settled = false;
          return;
        }
        final uids = widget.accountUids ?? const <String?>[];
        final winners = <String>{};
        for (final c in [w, _mateOf(w)]) {
          if (c >= 0 && c < uids.length && uids[c] != null) {
            winners.add(uids[c]!);
          }
        }
        int jp;
        if (_localDuels > 0) {
          // Duels : 2 points pour l'équipe gagnante, 0 pour les autres (égalité = mises rendues).
          final scores = <int>[
            for (int c = 0; c < uids.length; c++)
              if (uids[c] != null) ((c == w || c == _mateOf(w)) ? 2 : 0),
          ];
          final r = await Wallet.settleLocalFull(localId!, winners.toList(), scores);
          final j = r['jackpot'];
          jp = j is num ? j.toInt() : 0;
        } else {
          jp = await Wallet.settleLocal(localId!, winners.toList());
        }
        if (mounted && jp > 0) setState(() => jackpotWon = jp);
      }
    } catch (_) {
      _settled = false; // on réessaiera au prochain événement
    }
  }

  /// Envoie l'état du plateau aux autres joueurs.
  Future<void> _pushState() async {
    final o = widget.online;
    if (o == null) {
      if (gameOver) _settle(); // présentiel avec mise
      return;
    }
    if (o.spectator || !firebaseReady) return;
    if (_srv) {
      // Partie serveur : je n'écris que le message et les compteurs d'absence.
      try {
        await FirebaseFirestore.instance
            .collection('games')
            .doc(o.gameId)
            .update({'msg': message});
      } catch (_) {}
      if (gameOver) _settle();
      return;
    }
    try {
      await FirebaseFirestore.instance.collection('games').doc(o.gameId).update({
        for (int i = 0; i < 4; i++) 'p$i': players[i].pawns,
        'cur': currentPlayer,
        'hasRolled': hasRolled,
        'dice': dice,
        'lastRoll': lastRoll,
        'msg': message,
        'over': gameOver,
        'forfeited': forfeited.toList(),
        'finishOrder': finishOrder.toList(),
        'winner': winnerOverride ?? -1,
        'writer': o.uid,
        'rev': FieldValue.increment(1),
        'roll': FieldValue.delete(),
        // Enregistrement de la partie (pour la revoir du début à la fin).
        'rp': FieldValue.arrayUnion([
          jsonEncode([
            DateTime.now().millisecondsSinceEpoch,
            currentPlayer,
            dice,
            hasRolled ? 1 : 0,
            winnerOverride ?? -1,
            finishOrder.toList(),
            forfeited.toList(),
            for (int i = 0; i < 4; i++) players[i].pawns,
            gameOver ? 1 : 0,
            0,
          ])
        ]),
        if (gameOver) 'status': 'finished',
      });
      if (gameOver) _settle();
    } catch (_) {
      // Connexion perdue : le prochain coup renverra l'état complet.
    }
  }

  /// Joueurs de la partie au départ : 2 = Rouge + Jaune (face à face),
  /// 3 = Rouge + Vert + Jaune, 4 = tous.
  List<int> get baseIdx => numPlayers == 2
      ? [0, 2]
      : (numPlayers == 3 ? [0, 1, 2] : [0, 1, 2, 3]);

  /// Joueurs encore en jeu (sans ceux qui ont abandonné).
  List<int> get activeIdx =>
      baseIdx.where((i) => !forfeited.contains(i)).toList();

  final Sfx sfx = Sfx();
  late final AnimationController _pulse;
  late final AnimationController _flight;

  final GlobalKey rootKey = GlobalKey();
  final GlobalKey boardKey = GlobalKey();
  final List<GlobalKey> diceKeys = List.generate(4, (_) => GlobalKey());

  // Ordre des tours (sens horaire) : Rouge, Vert, Jaune, Bleu
  late final List<Player> players = [
    Player(
      display: 'Rouge',
      color: const Color(0xFFE5262B),
      lightColor: const Color(0xFFFFE3E5),
      start: 0,
      avatar: Icons.person,
    ),
    Player(
      display: 'Vert',
      color: const Color(0xFF22B14C),
      lightColor: const Color(0xFFDDF8E6),
      start: 13,
      avatar: Icons.face,
    ),
    Player(
      display: 'Jaune',
      color: const Color(0xFFFFC21A),
      lightColor: const Color(0xFFFFF3CC),
      start: 26,
      avatar: Icons.face_3,
    ),
    Player(
      display: 'Bleu',
      color: const Color(0xFF1E6BFF),
      lightColor: const Color(0xFFDFEAFF),
      start: 39,
      avatar: Icons.person_outline,
    ),
  ];

  late int currentPlayer = widget.firstPlayer;
  int dice = 1; // valeur du dernier lancer validé
  int pendingDice = 1; // valeur en cours de lancer
  final List<int> lastRoll = [1, 1, 1, 1]; // face affichée sur le dé de chaque joueur
  bool dieKnown = true; // le résultat du lancer est-il connu ? (sinon le cube tourne librement)
  Completer<void> _dieSettled = Completer<void>();
  final List<List<int>> rollHist = [[], [], [], []]; // derniers lancers de chaque joueur
  void _hist(int p, int v) {
    final h = rollHist[p];
    h.add(v);
    if (h.length > 4) h.removeAt(0);
  }
  bool hasRolled = false;
  bool isRolling = false;
  bool isMoving = false;
  bool gameOver = false;
  // Tournoi Mondly : la partie s'arrête quand finishTarget joueurs ont rentré
  // tous leurs pions (1 = règle normale). finishOrder = ordre d'arrivée.
  int finishTarget = 1;
  final List<int> finishOrder = [];
  bool soundOn = true;
  late bool forcedCapture = !widget.capOptLocal; // capture obligatoire
  late bool capOpt = widget.capOptLocal; // en ligne : capture facultative (pénalité si une capture est ratée)
  Map<String, dynamic>? _capMiss; // décision en attente (doubler la mise ou forfait)
  bool _capDlg = false;
  bool autoPlay = true; // coup unique joué automatiquement
  bool autoPilot = true; // pilotage automatique si le joueur tarde
  late final int autoSeconds = (widget.autoSecs == 5 || widget.autoSecs == 15)
      ? widget.autoSecs
      : 20; // délai avant le pilotage automatique (et perte d'une vie)
  int _turnElapsed = 0; // secondes écoulées dans le tour en cours (tous joueurs)
  String _clockSig = '';
  int get _turnLeft => max(0, autoSeconds - _turnElapsed);
  bool get _turnUrgent => _turnElapsed >= (autoSeconds * 2 / 3).ceil();
  bool gameStarted = false; // devient vrai au premier lancer de dé
  final int maxFinishThrows = 5; // à l'arrivée : 5 lancers maximum
  final List<int> finishThrows = [0, 0, 0, 0];
  Timer? _autoTimer;
  String _lastSig = '';
  int _idle = 0;
  int stepMs = 205; // vitesse des pions (ms par case) : le pion glisse case par case
  DateTime? _lastBack; // dernier appui sur « retour » (double retour pour aller à l'accueil)

  // Animation d'arrivée à la maison
  int? arrivalColor; // couleur du joueur dont un pion vient d'arriver
  int arrivalKey = 0; // change à chaque arrivée pour relancer l'animation

  // Dé : glissement et lancer
  bool diceDragging = false;
  Offset dragPos = Offset.zero;
  int flightPhase = 0; // 0 = au repos, 1 = lancer, 2 = posé / retour
  Offset flightFrom = Offset.zero;
  Offset flightTo = Offset.zero;
  List<int> faceSeq = [1, 2, 3, 4, 5, 6];

  int _token = 0; // sert à annuler les animations en attente
  String message = 'Touche ton dé pour le lancer !';

  final List<List<int>> track = const [
    [6, 1], [6, 2], [6, 3], [6, 4], [6, 5],
    [5, 6], [4, 6], [3, 6], [2, 6], [1, 6],
    [0, 6], [0, 7], [0, 8],
    [1, 8], [2, 8], [3, 8], [4, 8], [5, 8],
    [6, 9], [6, 10], [6, 11], [6, 12], [6, 13],
    [6, 14], [7, 14], [8, 14],
    [8, 13], [8, 12], [8, 11], [8, 10], [8, 9],
    [9, 8], [10, 8], [11, 8], [12, 8], [13, 8],
    [14, 8], [14, 7], [14, 6],
    [13, 6], [12, 6], [11, 6], [10, 6], [9, 6],
    [8, 5], [8, 4], [8, 3], [8, 2], [8, 1],
    [8, 0], [7, 0], [6, 0],
  ];

  List<List<int>> homeLane(int player) {
    switch (player) {
      case 0:
        return const [
          [7, 1], [7, 2], [7, 3], [7, 4], [7, 5],
        ];
      case 1:
        return const [
          [1, 7], [2, 7], [3, 7], [4, 7], [5, 7],
        ];
      case 2:
        return const [
          [7, 13], [7, 12], [7, 11], [7, 10], [7, 9],
        ];
      default:
        return const [
          [13, 7], [12, 7], [11, 7], [10, 7], [9, 7],
        ];
    }
  }

  @override
  void initState() {
    super.initState();
    for (final p in players) {
      p.pawns = List<int>.generate(pawnCount, _startPosOf);
    }
    // Avatars choisis avant la partie
    final av = widget.avatars;
    if (av != null) {
      for (int i = 0; i < 4 && i < av.length; i++) {
        players[i].avatar = av[i];
      }
    }
    if (isOnline && !isSpectator) {
      _reactions = EmojiReactions(
        collection: 'games',
        gameId: widget.online!.gameId,
        myName: nameOf(_myColor),
      );
    }
    _listenOnline();
    _listenCapNotice();
    _startPresence();
    _autoTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _tickAutopilot(),
    );
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    )..repeat(reverse: true);
    _flight = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    );
  }

  @override
  void dispose() {
    _sub?.cancel();
    _capSub?.cancel();
    _replaySub?.cancel();
    _beat?.cancel();
    _kvpTimer?.cancel();
    _presenceSub?.cancel();
    _reactions?.dispose();
    _autoTimer?.cancel();
    _pulse.dispose();
    _flight.dispose();
    sfx.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------
  // Règles du jeu
  // ---------------------------------------------------------------------

  /// Progression d'un joueur : somme des cases parcourues par ses pions,
  /// sur un total de (nombre de pions) x 56 cases.
  double progressOf(Player player) {
    int total = 0;
    for (final pos in player.pawns) {
      if (pos > 0) total += pos;
    }
    return total / (pawnCount * 56.0);
  }

  bool get canRollNow =>
      _isMyTurn &&
      !hasRolled &&
      !gameOver &&
      !isRolling &&
      !isMoving &&
      flightPhase == 0;

  bool canPawnMove(int position) => _canMoveWith(position, dice);

  bool _canMoveWith(int position, int d) {
    if (position == -1) return d == 6;
    return position + d <= 56;
  }

  /// Ce coup capture-t-il un pion adverse ? (jamais un pion du binôme)
  bool moveCaptures(int pawnIndex) => _captureWith(pawnIndex, dice);

  /// Le pion [pawnIndex] du joueur courant capturerait-il avec la face [d] ?
  bool _captureWith(int pawnIndex, int d) {
    final player = players[currentPlayer];
    final from = player.pawns[pawnIndex];
    if (!_canMoveWith(from, d)) return false;

    final target = from == -1 ? 0 : from + d;
    if (target >= 51) return false;

    final absolutePosition = (player.start + target) % 52;
    if (safeCells.contains(absolutePosition)) return false;

    for (int p = 0; p < players.length; p++) {
      if (p == currentPlayer || _isMate(p, currentPlayer)) continue;
      for (final pos in players[p].pawns) {
        if (pos >= 0 &&
            pos < 51 &&
            (players[p].start + pos) % 52 == absolutePosition &&
            !_isBlock(p, pos)) {
          return true;
        }
      }
    }
    return false;
  }

  /// Coups autorisés. Si une capture est possible, elle est obligatoire.
  List<int> legalMoves() {
    final player = players[currentPlayer];
    final all = <int>[
      for (int i = 0; i < player.pawns.length; i++)
        if (canPawnMove(player.pawns[i])) i,
    ];
    final captures = all.where(moveCaptures).toList();
    return (forcedCapture && captures.isNotEmpty) ? captures : all;
  }

  /// Retire les coups équivalents (pions au même endroit).
  List<int> distinctMoves(List<int> legal) {
    final player = players[currentPlayer];
    final seen = <int>{};
    final result = <int>[];
    for (final i in legal) {
      if (seen.add(player.pawns[i])) result.add(i);
    }
    return result;
  }

  Offset _toRoot(GlobalKey key, [Offset local = Offset.zero]) {
    final root = rootKey.currentContext!.findRenderObject() as RenderBox;
    final box = key.currentContext!.findRenderObject() as RenderBox;
    return root.globalToLocal(box.localToGlobal(local));
  }

  // --- Dé : glisser puis lâcher, ou simplement toucher -------------------

  void onDicePanStart(int p) {
    if (p != currentPlayer || !canRollNow) return;
    final origin = _toRoot(diceKeys[p]);
    setState(() {
      diceDragging = true;
      dragPos = origin;
    });
  }

  void onDicePanUpdate(DragUpdateDetails details) {
    if (!diceDragging) return;
    setState(() {
      dragPos += details.delta;
    });
  }

  void onDicePanEnd() {
    if (!diceDragging) return;
    final from = dragPos;
    setState(() {
      diceDragging = false;
    });
    throwDice(from);
  }

  Future<void> throwDice(Offset from) async {
    if (!canRollNow) return;

    Future<Map<String, dynamic>?>? srvRoll;
    if (_srv && isOnline) srvRoll = _srvAct('roll');
    var newDice = srvRoll != null ? 1 + random.nextInt(6) : _rollValue();
    final rollToken = ++_token;
    final rollStartedAt = DateTime.now();

    setState(() {
      gameStarted = true;
      isRolling = true;
      pendingDice = newDice;
      dieKnown = srvRoll == null; // partie serveur : le cube tourne déjà, la face arrive ensuite
      dieSpin = [
        (random.nextBool() ? 1 : -1) * (1 + random.nextInt(2)),
        (random.nextBool() ? 1 : -1) * (2 + random.nextInt(2)),
        (random.nextBool() ? 1 : -1) * (1 + random.nextInt(2)),
      ];
      _dieSettled = Completer<void>();
      _localRoll = true;
      flightPhase = 1;
      flightFrom = from;
      flightTo = from; // le dé tourne sur place
      message = 'Le dé roule...';
    });
    sfx.roll();
    _pushRoll(); // les adversaires voient mon dé rouler

    // Partie serveur : on attend d'abord la vraie valeur, pour que le dé roule directement vers
    // la face tirée (plus de chiffre au hasard suivi d'un autre chiffre).
    int? srvV;
    bool srvOver = false;
    if (srvRoll != null) {
      final res0 = await srvRoll;
      srvV = (res0?['dice'] as num?)?.toInt();
      final st0 = res0 == null ? null : res0['state'];
      srvOver = st0 is Map && st0['over'] == true;
      if (srvV != null && srvV >= 1 && srvV <= 6 && mounted && rollToken == _token) {
        setState(() {
          pendingDice = srvV!;
          dieKnown = true;
        });
      }
    }
    final rollOk = srvRoll == null || (srvV != null && srvV >= 1 && srvV <= 6);
    // Partie serveur (en ligne) : résultat instantané. Présentiel / parties locales : le cube termine son animation.
    // Le dé tourne visiblement 1 à 2 s, en ligne comme en présentiel.
    const instantRoll = false;
    if (rollOk) {
      await _dieSettled.future.timeout(const Duration(seconds: 3), onTimeout: () {});
      final spun = DateTime.now().difference(rollStartedAt).inMilliseconds;
      if (spun < 1200) await Future.delayed(Duration(milliseconds: 1200 - spun));
    }
    if (srvRoll != null) {
      final v = srvV ?? 0;
      if (v < 1 || v > 6) {
        _localRoll = false;
        if (mounted) {
          setState(() {
            isRolling = false;
            flightPhase = 0;
          });
        }
        return;
      }
      newDice = v;
    }
    _localRoll = false;
    if (!mounted || rollToken != _token) return;

    setState(() {
      dice = newDice;
      lastRoll[currentPlayer] = newDice;
      _hist(currentPlayer, newDice);
      isRolling = false;
      hasRolled = true;
      flightPhase = instantRoll ? 0 : 2;
    });
    sfx.land();
    if (dice == 6) sfx.six();
    if (widget.localGameId != null) _tapRecord(currentPlayer, newDice);

    if (srvOver) {
      // Double 1 (Ludo Africain) : victoire directe, le serveur a clos la partie.
      setState(() => message = tr('🎲 Double 1 ! Victoire directe.', '🎲 Double 1! Instant win.'));
      await Future.delayed(const Duration(milliseconds: 700));
      if (mounted) setState(() => flightPhase = 0);
      await _resync();
      return;
    }

    final legal = legalMoves();
    final distinct = distinctMoves(legal);
    final forced =
        forcedCapture && legal.isNotEmpty && moveCaptures(legal.first);

    setState(() {
      if (legal.isEmpty) {
        message = dice == 6
            ? '6 ! Aucun déplacement possible, mais tu rejoues.'
            : '$dice ! Aucun déplacement possible.';
      } else if (autoPlay && distinct.length == 1) {
        message = forced
            ? 'Capture obligatoire ! Coup joué automatiquement.'
            : 'Un seul coup possible : joué automatiquement.';
      } else if (forced) {
        message = 'Capture obligatoire : choisis le pion qui capture.';
      } else if (dice == 6) {
        message = 'Un 6 ! Sors un pion ou avance.';
      } else {
        message = 'Touche un pion pour le déplacer.';
      }
    });
    _pushState();

    await Future.delayed(const Duration(milliseconds: 15));
    if (!mounted || rollToken != _token) return;

    // Le dé s'efface sur place (il ne se déplace plus)
    _flight.duration = const Duration(milliseconds: 40);
    await _flight.reverse();
    if (!mounted || rollToken != _token) return;
    setState(() {
      flightPhase = 0;
    });

    if (legal.isEmpty) {
      sfx.deny();
      await Future.delayed(const Duration(milliseconds: 20));
      if (!mounted || rollToken != _token || gameOver) return;
      if (_srv && isOnline) {
        final pr = await _srvAct('pass');
        final st = pr == null ? null : pr['state'];
        final keep = st is Map &&
            st['hasRolled'] == false &&
            (st['cur'] as num?)?.toInt() == currentPlayer;
        if (keep && dice != 6) {
          // Ludo Africain : tous les pions à la base = 2 lancers.
          if (!mounted || rollToken != _token) return;
          setState(() {
            hasRolled = false;
            message = tr('Tous tes pions sont à la base : encore un lancer !',
                'All your pawns are in base: one more throw!');
          });
          return;
        }
      }
      if (dice == 6) {
        // Un 6 donne toujours un nouveau lancer, même pendant la finition.
        setState(() {
          hasRolled = false;
          message = 'Un 6 ! Tu rejoues.';
        });
        _pushState();
      } else {
        nextTurn();
      }
    } else if (autoPlay && distinct.length == 1) {
      // Un seul choix possible : le jeu joue à ta place
      // On laisse le temps de voir la face du dé avant que le pion parte.
      await Future.delayed(Duration(milliseconds: instantRoll ? 150 : 600));
      if (!mounted || rollToken != _token) return;
      movePawn(currentPlayer, distinct.first);
    }
  }

  /// Passe au joueur suivant, en sautant ceux qui ont déjà fini
  /// tous leurs pions (mode équipe : leur binôme continue).
  void _advanceTurn() {
    final act = activeIdx;
    var next = currentPlayer;
    for (int k = 0; k < act.length; k++) {
      next = act[(act.indexOf(next) + 1) % act.length];
      if (!_finishedAll(next)) break;
    }
    currentPlayer = next;
    hasRolled = false;
    message = 'Touche ton dé pour le lancer !';
  }

  void nextTurn() {
    setState(_advanceTurn);
    _pushState();
  }

  Future<void> movePawn(int playerIndex, int pawnIndex) async {
    if (!hasRolled ||
        gameOver ||
        isRolling ||
        isMoving ||
        flightPhase != 0 ||
        diceDragging ||
        playerIndex != currentPlayer ||
        forfeited.contains(playerIndex) ||
        !_isMyTurn) {
      return;
    }

    final player = players[playerIndex];
    final oldPosition = player.pawns[pawnIndex];

    if (oldPosition == 56) return;

    final legal = legalMoves();
    if (!legal.contains(pawnIndex)) {
      String reason;
      if (oldPosition == -1 && dice != 6) {
        reason = 'Il faut un 6 pour sortir ce pion.';
      } else if (oldPosition >= 0 && oldPosition + dice > 56) {
        reason = 'Ce pion ne peut pas finir avec ce lancer.';
      } else {
        reason = 'Capture obligatoire : prends un pion adverse !';
      }
      sfx.deny();
      setState(() {
        message = reason;
      });
      return;
    }

    // Présentiel avec mise, capture facultative manquée : mise doublée ou forfait.
    if (!isOnline && widget.localGameId != null && widget.capOptLocal && widget.stake > 0 &&
        !moveCaptures(pawnIndex) && legal.any(moveCaptures)) {
      await _localCapMiss(legal.where(moveCaptures).toList());
      return;
    }

    // Capture facultative manquée : pas d'animation, le serveur annule le coup et demande la décision.
    if (_srv && isOnline && capOpt && !moveCaptures(pawnIndex) && legal.any(moveCaptures)) {
      setState(() => isMoving = true);
      final r = await _srvAct('move', pawn: pawnIndex);
      if (!mounted) return;
      setState(() => isMoving = false);
      final cm = r == null ? null : r['capMiss'];
      if (cm is Map) {
        _capMiss = Map<String, dynamic>.from(cm);
        _checkCapMiss();
      } else {
        await _resync();
      }
      return;
    }

    final token = _token;
    Future<Map<String, dynamic>?>? srvMove;
    if (_srv && isOnline) srvMove = _srvAct('move', pawn: pawnIndex);
    setState(() {
      isMoving = true;
    });

    if (oldPosition == -1) {
      sfx.step();
      setState(() {
        player.pawns[pawnIndex] = 0;
      });
      await Future.delayed(Duration(milliseconds: stepMs + 20));
      if (!mounted || token != _token) return;
    } else {
      // Le pion avance case par case
      for (int s = 1; s <= dice; s++) {
        sfx.step();
        setState(() {
          player.pawns[pawnIndex] = oldPosition + s;
        });
        await Future.delayed(Duration(milliseconds: stepMs));
        if (!mounted || token != _token) return;
      }
    }

    final newPosition = player.pawns[pawnIndex];
    if (widget.localGameId != null && newPosition >= 51) _corridorHit(playerIndex);
    bool captured = false;
    final victims = <int>[]; // couleur de chaque pion capturé

    // Capture possible uniquement sur le circuit commun (0..50), hors cases sûres
    // et jamais contre le binôme.
    if (newPosition < 51) {
      final absolutePosition = (player.start + newPosition) % 52;

      if (!safeCells.contains(absolutePosition)) {
        for (int p = 0; p < players.length; p++) {
          if (p == playerIndex || _isMate(p, playerIndex)) continue;

          for (int i = 0; i < players[p].pawns.length; i++) {
            final opponentPosition = players[p].pawns[i];

            if (opponentPosition >= 0 &&
                opponentPosition < 51 &&
                (players[p].start + opponentPosition) % 52 ==
                    absolutePosition &&
                !_isBlock(p, opponentPosition)) {
              players[p].pawns[i] = -1;
              captured = true;
              victims.add(p);
            }
          }
        }
      }
    }

    // Victoire : dès qu'un joueur a tous ses pions arrivés, la partie
    // s'arrête ; en équipe, son équipe (lui et son binôme) gagne.
    final selfDone = player.pawns.every((p) => p == 56);
    if (selfDone && !finishOrder.contains(playerIndex)) {
      finishOrder.add(playerIndex);
    }
    final won = selfDone &&
        (finishTarget <= 1 || finishOrder.length >= finishTarget);

    if (won) {
      sfx.win();
    } else if (captured) {
      sfx.capture();
    } else if (newPosition == 56) {
      sfx.arrive();
    }

    setState(() {
      isMoving = false;

      // Animation d'arrivée à la maison
      if (newPosition == 56) {
        arrivalColor = playerIndex;
        arrivalKey++;
      }

      if (won) {
        gameOver = true;
        message = finishTarget > 1
            ? '🏆 Qualifiés : ${finishOrder.map(nameOf).join(' et ')} !'
            : '🏆 ${teamLabel(playerIndex)} remporte la partie !';
      } else if (selfDone) {
        // Il a fini, son binôme continue : on passe la main.
        _advanceTurn();
      } else if (dice == 6 || captured || newPosition == 56) {
        hasRolled = false;
        message = captured
            ? ((isOnline || widget.localGameId != null) && capturePay > 0
                ? 'Capture ! +${Wallet.format((capturePay * 95 ~/ 100) * victims.length)} '
                    '(après 5 % de frais). Tu rejoues.'
                : 'Capture ! Tu rejoues.')
            : newPosition == 56
                ? 'Un pion est arrivé ! Tu rejoues.'
                : 'Un 6 ! Tu rejoues.';
      } else {
        _advanceTurn();
      }
    });
    _pushState();
    if (srvMove != null) {
      srvMove.then((res) {
        if (res == null && mounted) _resync();
      });
    }
    _chargeCaptures(playerIndex, victims);

    if (newPosition == 56) {
      final k = arrivalKey;
      Future.delayed(const Duration(milliseconds: 1500), () {
        if (mounted && k == arrivalKey) setState(() => arrivalColor = null);
      });
    }
  }

  /// Remet la partie à zéro (utilisé quand on change le nombre de joueurs
  /// ou de pions dans les paramètres, ou avec « Rejouer » en fin de partie).
  void restartGame() {
    if (isOnline) {
      setState(() => message = 'Pas de nouvelle partie en ligne.');
      return;
    }
    final lastWinner = winnerColor; // le gagnant rejoue en premier
    _token++; // annule les animations en attente
    _flight.stop();
    _flight.value = 0;
    setState(() {
      for (final player in players) {
        player.pawns = List<int>.generate(pawnCount, _startPosOf);
      }
      for (int i = 0; i < 4; i++) {
        lastRoll[i] = 1;
        rollHist[i].clear();
        finishThrows[i] = 0;
      }
      forfeited.clear();
      finishOrder.clear();
      winnerOverride = null;
      arrivalColor = null;
      gameStarted = false;
      currentPlayer = (lastWinner != null && baseIdx.contains(lastWinner))
          ? lastWinner
          : 0;
      dice = 1;
      hasRolled = false;
      isRolling = false;
      isMoving = false;
      gameOver = false;
      diceDragging = false;
      flightPhase = 0;
      message = 'Touche ton dé pour le lancer !';
    });
  }

  // ---------------------------------------------------------------------
  // Positions des pions (en unités de cases)
  // ---------------------------------------------------------------------

  /// Pions à la base : sur les 4 ronds du carré blanc de la base.
  List<double> homeCenter(int p, int i) {
    final rowStart = p < 2 ? 0 : 9;
    final colStart = (p == 0 || p == 3) ? 0 : 9;
    final n = players[p].pawns.length;
    // 1 ou 2 pions : une seule rangée de ronds au milieu de la base.
    if (n <= 2) {
      final cc = n == 1 ? 3.0 : (i == 0 ? 2.0 : 4.0);
      return _rotPt(rowStart + 3.0, colStart + cc);
    }
    final r = i < 2 ? 2.0 : 4.0;
    final c = i.isEven ? 2.0 : 4.0;
    return _rotPt(rowStart + r, colStart + c);
  }

  /// Quarts de tour dont le plateau est tourné pour que MA base soit en bas
  /// à droite (en ligne). Rouge = 2, Vert = 1, Jaune = 0, Bleu = 3.
  int get _rot => (isOnline && !isSpectator) ? ((2 - _myBaseColor) % 4) : 0;

  /// Tourne un point (ligne, colonne) du plateau de [_rot] quarts de tour
  /// dans le sens des aiguilles d'une montre.
  List<double> _rotPt(double y, double x) {
    var ry = y, rx = x;
    for (int k = 0; k < _rot; k++) {
      final ny = rx;
      final nx = 15 - ry;
      ry = ny;
      rx = nx;
    }
    return [ry, rx];
  }

  /// Quart d'écran (0 = haut gauche, 1 = haut droite, 2 = bas droite,
  /// 3 = bas gauche) occupé par la base de la couleur [p].
  int _quadOf(int p) => (p + _rot) % 4;

  /// Couleur dont la base est dans le quart d'écran [q].
  int _playerAt(int q) => ((q - _rot) % 4 + 4) % 4;

  /// Pion arrivé : placé dans le triangle d'arrivée de sa couleur (au centre du plateau),
  /// les pions d'une même couleur côte à côte.
  List<double> _doneCenter(int p, int i) {
    const xs = [6.75, 7.5, 8.25, 7.5];
    const ys = [7.5, 6.75, 7.5, 8.25];
    final pw = players[p].pawns;
    var n = 0, k = 0;
    for (var j = 0; j < pw.length; j++) {
      if (pw[j] == 56) {
        if (j < i) k++;
        n++;
      }
    }
    final off = (k - (n - 1) / 2) * 0.34;
    final horizontal = p == 1 || p == 3;
    return _rotPt(ys[p] + (horizontal ? 0.0 : off), xs[p] + (horizontal ? off : 0.0));
  }

  List<double>? pawnCenter(int p, int i) {
    final position = players[p].pawns[i];
    if (position == 56) return null;
    if (position == -1) return homeCenter(p, i);

    final cell = position >= 51
        ? homeLane(p)[position - 51]
        : track[(players[p].start + position) % 52];
    return _rotPt(cell[0] + 0.5, cell[1] + 0.5);
  }

  // Zone de toucher élargie : on joue le pion le plus proche du doigt
  void onBoardTap(Offset pos, double c) {
    if (!hasRolled ||
        isRolling ||
        isMoving ||
        gameOver ||
        flightPhase != 0 ||
        diceDragging) {
      return;
    }

    final tapRow = pos.dy / c;
    final tapCol = pos.dx / c;
    final legal = legalMoves();

    int? best;
    double bestDist = 1.8; // rayon en nombre de cases
    int? nearest;
    double nearestDist = 1.2;

    for (int i = 0; i < players[currentPlayer].pawns.length; i++) {
      final center = pawnCenter(currentPlayer, i);
      if (center == null) continue;

      final dr = center[0] - 0.2 - tapRow; // le pion est dessiné un peu plus haut
      final dc = center[1] - tapCol;
      final dist = sqrt(dr * dr + dc * dc);

      if (legal.contains(i) && dist < bestDist) {
        bestDist = dist;
        best = i;
      }
      if (dist < nearestDist) {
        nearestDist = dist;
        nearest = i;
      }
    }

    if (best != null) {
      movePawn(currentPlayer, best);
    } else if (nearest != null) {
      movePawn(currentPlayer, nearest); // affiche le message d'explication
    }
  }

  // ---------------------------------------------------------------------
  // Interface
  // ---------------------------------------------------------------------

  List<Widget> buildPawns(double c) {
    final legal = _capMiss != null
        ? <int>[
            for (final x in (_capMiss!['caps'] as List? ?? const []))
              if (x is num) x.toInt()
          ]
        : ((_isMyTurn &&
                hasRolled &&
                !isRolling &&
                !isMoving &&
                !gameOver &&
                flightPhase == 0)
            ? legalMoves()
            : <int>[]);

    final entries = <_PawnEntry>[];
    for (final p in activeIdx) {
      for (int i = 0; i < players[p].pawns.length; i++) {
        // Un pion arrivé (56) rejoint le triangle de sa couleur, au milieu du plateau.
        final center = players[p].pawns[i] == 56
            ? _doneCenter(p, i)
            : (pawnCenter(p, i) ?? homeCenter(p, i));
        entries.add(_PawnEntry(p, i, center));
      }
    }

    final groups = <String, List<_PawnEntry>>{};
    for (final e in entries) {
      groups
          .putIfAbsent('${e.center[0]}_${e.center[1]}', () => <_PawnEntry>[])
          .add(e);
    }

    // Les pions du bas sont dessinés par-dessus ceux du haut
    entries.sort((a, b) => a.center[0].compareTo(b.center[0]));

    return entries.map((e) {
      final group = groups['${e.center[0]}_${e.center[1]}']!;
      final n = group.length;
      final k = group.indexOf(e);
      final position = players[e.p].pawns[e.i];
      final done = position == 56;
      final atHome = position == -1;
      final stacked = n > 1 && !atHome && !done;

      final w = (done ? c * 0.7 : (atHome ? c * 1.5 : c * 1.0)) *
          (stacked ? 0.8 : 1.0);
      final h = w * 1.25;
      final dx = stacked ? (k - (n - 1) / 2) * c * 0.3 : 0.0;

      final movable = e.p == currentPlayer && legal.contains(e.i);

      return AnimatedPositioned(
        key: ValueKey('pawn_${e.p}_${e.i}'),
        duration: Duration(milliseconds: (stepMs * 0.92).round().clamp(40, 300)),
        curve: Curves.easeInOut,
        left: e.center[1] * c - w / 2 + dx,
        top: e.center[0] * c - h * 0.65,
        width: w,
        height: h,
        child: IgnorePointer(
          child: AnimatedBuilder(
            animation: _pulse,
            builder: (context, child) => Transform.translate(
              offset: Offset(0, movable ? -_pulse.value * c * 0.25 : 0),
              child: child,
            ),
            child: CustomPaint(
              painter: PawnPainter(
                color: players[e.p].color,
                highlight: movable,
                done: false,
              ),
            ),
          ),
        ),
      );
    }).toList();
  }

  /// Explosion d'étincelles au centre du plateau quand un pion arrive à la maison.
  List<Widget> buildArrival(double c) {
    final a = arrivalColor;
    if (a == null || gameOver) return const <Widget>[];

    // Centre du triangle d'arrivée de chaque couleur (en cases)
    const xs = [6.75, 7.5, 8.25, 7.5];
    const ys = [7.5, 6.75, 7.5, 8.25];
    final size = c * 5.0;

    final ac = _rotPt(ys[a], xs[a]);
    return [
      Positioned(
        left: ac[1] * c - size / 2,
        top: ac[0] * c - size / 2,
        width: size,
        height: size,
        child: IgnorePointer(
          child: TweenAnimationBuilder<double>(
            key: ValueKey('arrival_$arrivalKey'),
            tween: Tween<double>(begin: 0.0, end: 1.0),
            duration: const Duration(milliseconds: 1300),
            builder: (context, t, child) => CustomPaint(
              painter: BurstPainter(t, players[a].color),
            ),
          ),
        ),
      ),
    ];
  }

  /// Couronne dans la base du gagnant + « Victoire » au centre du plateau.
  List<Widget> buildVictory(double c) {
    final w = winnerColor;
    if (w == null) return const <Widget>[];
    final winner = players[w];

    final wq = _quadOf(w);
    final rowStart = wq < 2 ? 0 : 9;
    final colStart = (wq == 0 || wq == 3) ? 0 : 9;
    final crownBox = c * 3.2;

    return [
      // Couronne dans la case (base) du gagnant
      Positioned(
        left: (colStart + 3) * c - crownBox / 2,
        top: (rowStart + 3) * c - crownBox / 2,
        width: crownBox,
        height: crownBox,
        child: IgnorePointer(
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0.2, end: 1.0),
            duration: const Duration(milliseconds: 700),
            curve: Curves.elasticOut,
            builder: (context, value, child) =>
                Transform.scale(scale: value, child: child),
            child: Center(
              child: Text('👑', style: TextStyle(fontSize: c * 2.3)),
            ),
          ),
        ),
      ),
      // Bandeau « Victoire » au milieu du plateau
      Positioned(
        left: 7.5 * c - c * 4.0,
        top: 7.5 * c - c * 1.6,
        width: c * 8.0,
        height: c * 3.2,
        child: IgnorePointer(
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0.0, end: 1.0),
            duration: const Duration(milliseconds: 500),
            curve: Curves.easeOutBack,
            builder: (context, value, child) =>
                Transform.scale(scale: value, child: child),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(c * 0.7),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [shade(winner.color, 0.1), shade(winner.color, -0.15)],
                ),
                border: Border.all(color: Colors.white, width: 3),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.45),
                    blurRadius: 14,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'VICTOIRE',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: c * 1.15,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 2,
                          shadows: const [
                            Shadow(color: Colors.black54, blurRadius: 4),
                          ],
                        ),
                      ),
                      Text(
                        teamLabel(w),
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: c * 0.8,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Ludo Prestige décharge les caisses',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: c * 0.6,
                          fontStyle: FontStyle.italic,
                          fontWeight: FontWeight.w700,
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
    ];
  }

  Widget buildBoard(double size) {
    // Le cadre du plateau prend la couleur du joueur dont c'est le tour.
    final turnColor = players[currentPlayer].color;
    return Container(
      key: boardKey,
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: turnColor, width: 5),
        boxShadow: [
          BoxShadow(
            color: turnColor.withOpacity(0.65),
            blurRadius: 18,
            spreadRadius: 1,
          ),
          BoxShadow(
            color: Colors.black.withOpacity(0.5),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(13),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final c = constraints.maxWidth / 15;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (details) => onBoardTap(details.localPosition, c),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: RotatedBox(
                      quarterTurns: _rot,
                      child: CustomPaint(
                      painter: BoardPainter(
                        colors: players.map((p) => p.color).toList(),
                        lights: players.map((p) => p.lightColor).toList(),
                        track: track,
                        lanes: [for (int p = 0; p < 4; p++) homeLane(p)],
                        starts: players.map((p) => p.start).toList(),
                        safeStars: widget.starSafe ? safeStars : const <int>{},
                        showDoorStars: widget.doorSafe,
                        pawnCounts: [for (final pl in players) pl.pawns.length],
                      ),
                    ),
                    ),
                  ),
                  ...buildBaseLogos(c, rot: _rot, labels: [
                    for (int p = 0; p < 4; p++)
                      forfeited.contains(p) && baseIdx.contains(p)
                          ? 'FORFAIT'
                          : (activeIdx.contains(p)
                              ? '${nameOf(p)} (${(progressOf(players[p]) * 100).round()}%)'
                              : null),
                  ]),
                  ...buildPawns(c),
                  ...buildArrival(c),
                  ...buildVictory(c),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  TextStyle logoStyle(Color color) {
    return TextStyle(
      color: color,
      fontSize: 28,
      fontWeight: FontWeight.w900,
      fontStyle: FontStyle.italic,
      height: 1.0,
      shadows: const [
        Shadow(color: Colors.black54, blurRadius: 6, offset: Offset(0, 3)),
      ],
    );
  }

  Widget buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 0),
      child: Row(
        children: [
          PopupMenuButton<String>(
            color: const Color(0xFF14267A),
            onSelected: (value) {
              if (value == 'quit') abandonGame();
              if (value == 'home') _goHome();
              if (value == 'sound') setState(() => sfx.enabled = !sfx.enabled);
            },
            itemBuilder: (context) => [
              PopupMenuItem<String>(
                value: 'home',
                child: Text(
                  isSpectator ? 'Quitter la partie' : "Retour à l'accueil",
                  style: const TextStyle(color: Colors.white),
                ),
              ),
              PopupMenuItem<String>(
                value: 'sound',
                child: Text(
                  sfx.enabled ? 'Son : activé' : 'Son : désactivé',
                  style: const TextStyle(color: Colors.white),
                ),
              ),
              if (!isSpectator)
                const PopupMenuItem<String>(
                  value: 'quit',
                  child: Text(
                    'Abandonner la partie',
                    style: TextStyle(color: Color(0xFFFF8A80)),
                  ),
                ),
            ],
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withOpacity(0.15),
                border: Border.all(color: Colors.white54, width: 1.5),
              ),
              child: const Icon(Icons.menu, color: Colors.white),
            ),
          ),
          const Spacer(), // plus de titre « Katika by CKY » dans la partie
          if (_canLocalBets) ...[
            GestureDetector(
              onTap: _localBetMenu,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFC21A),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(_tapOn ? 'Tape Répond ●' : tr('Paris', 'Bets'),
                    style: const TextStyle(color: Colors.black, fontSize: 12, fontWeight: FontWeight.w900)),
              ),
            ),
            const SizedBox(width: 4),
          ],
          IconButton(
            tooltip: tr('Règles', 'Rules'),
            padding: const EdgeInsets.all(6),
            constraints: const BoxConstraints(),
            onPressed: () =>
                showRulesDialog(
                    context,
                    'Règles du Ludo Prestige',
                    ludoRulesFor(ludoVariant)),
            icon: const Icon(Icons.help_outline, color: Colors.white),
          ),
          const SizedBox(width: 4),
          // Salon d'attente : toutes les informations de la partie
          if (isOnline) ...[
            RoomInfoButton(
              collection: 'games',
              gameId: widget.online!.gameId,
            ),
            const SizedBox(width: 4),
          ],
          // Chat de la partie en ligne (messages et emojis, sans quitter le jeu)
          if (isOnline && !isSpectator) ...[
            GameChat(
              collection: 'games',
              gameId: widget.online!.gameId,
              myName: nameOf(_myColor),
            ),
            const SizedBox(width: 4),
          ],
          // Paris entre joueurs (victoire finale / premier au couloir final)
          if (isOnline && !isSpectator && widget.online!.uids.length >= 2) ...[
            LudoBetsButton(
              gameId: widget.online!.gameId,
              myUid: widget.online!.uid,
              players: [
                for (int s = 0; s < widget.online!.uids.length && s < baseIdx.length; s++)
                  LudoBetPlayer(widget.online!.uids[s], nameOf(baseIdx[s])),
              ],
            ),
            const SizedBox(width: 4),
            TapRepondButton(
              gameId: widget.online!.gameId,
              myUid: widget.online!.uid,
              players: [
                for (int s = 0; s < widget.online!.uids.length && s < baseIdx.length; s++)
                  LudoBetPlayer(widget.online!.uids[s], nameOf(baseIdx[s])),
              ],
            ),
            const SizedBox(width: 4),
          ],
        ],
      ),
    );
  }

  /// Classement en direct, affiché sous l'en-tête pendant toute la partie.
  Widget buildRanking() {
    final order = ranking;
    const medals = ['🥇', '🥈', '🥉', '4️⃣'];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      child: Row(
        children: [
          for (int k = 0; k < order.length; k++)
            Expanded(
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 2),
                padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
                decoration: BoxDecoration(
                  color: players[order[k]].color.withOpacity(0.35),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: players[order[k]].color,
                    width: order[k] == currentPlayer && !gameOver ? 2 : 1,
                  ),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '${medals[k]} ${nameOf(order[k])} '
                    '${(progressOf(players[order[k]]) * 100).round()} %',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget playerBadge(int index, {required bool avatarOnRight, bool card = false}) {
    if (!activeIdx.contains(index)) return SizedBox(height: card ? 80 : 52);

    final player = players[index];
    final active = index == currentPlayer && !gameOver;
    final remaining = pawnCount - player.finished;
    final progress = progressOf(player);
    final percent = (progress * 100).round();

    final avatar = Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [shade(player.color, 0.15), shade(player.color, -0.12)],
        ),
        border: Border.all(color: Colors.white, width: 2),
        boxShadow: [
          BoxShadow(
            color: player.color.withOpacity(active ? 0.9 : 0.4),
            blurRadius: active ? 12 : 4,
            spreadRadius: active ? 2 : 0,
          ),
        ],
      ),
      child: Icon(player.avatar, color: Colors.white, size: 26),
    );

    // Anneau de progression autour de l'avatar
    final ringCore = SizedBox(
      width: 52,
      height: 52,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox(
            width: 52,
            height: 52,
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: progress),
              duration: const Duration(milliseconds: 400),
              builder: (context, value, child) => CircularProgressIndicator(
                value: value,
                strokeWidth: 3.5,
                backgroundColor: Colors.white24,
                valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
              ),
            ),
          ),
          avatar,
        ],
      ),
    );

    // Emoji reçu : il s'affiche devant le joueur. On touche l'avatar d'un
    // joueur pour lui envoyer un emoji (parties en ligne).
    final reactions = _reactions;
    final avatarWithRing = SizedBox(
      width: 52,
      height: 52,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          Builder(
            builder: (ctx) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: reactions != null ? () => _tagPlayer(ctx, index) : null,
              child: ringCore,
            ),
          ),
          if (reactions != null)
            Positioned(
              top: -18,
              left: avatarOnRight ? -16 : null,
              right: avatarOnRight ? null : -16,
              child: EmojiBubble(
                reactions: reactions,
                uid: _uidOfColor(index),
                size: 34,
              ),
            ),
        ],
      ),
    );

    // Boîte d'emojis visible devant la case de chaque joueur : on la touche
    // pour taguer le joueur (parties en ligne).
    final Widget? emojiBtn = reactions == null
        ? null
        : Builder(
            builder: (ctx) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _tagPlayer(ctx, index),
              child: Container(
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.black.withOpacity(0.35),
                  border: Border.all(color: Colors.white70, width: 1.5),
                ),
                child: const Text('😀', style: TextStyle(fontSize: 16)),
              ),
            ),
          );

    final info = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment:
          avatarOnRight ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        Text(
          nameOf(index),
          style: const TextStyle(
            color: Colors.white,
            fontSize: 12,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 2),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 12,
              height: 15,
              child: CustomPaint(
                painter: PawnPainter(color: player.color, highlight: false),
              ),
            ),
            const SizedBox(width: 4),
            Text(
              widget.startOut
                  ? tr('Position 54', 'Position 54')
                  : tr('$remaining pion${remaining > 1 ? 's' : ''}',
                      '$remaining pawn${remaining > 1 ? 's' : ''}'),
              style: TextStyle(
                color: Colors.white.withOpacity(0.9),
                fontSize: 11,
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          active
              ? '${isSpectator ? tr('▶ SON TOUR', '▶ THEIR TURN') : tr('▶ À TOI', '▶ YOUR TURN')} · $percent %'
              : '$percent %',
          style: const TextStyle(
            color: Color(0xFFFFE082),
            fontSize: 12,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );

    // Décompte devant la case du joueur : clignote en rouge à la fin.
    Widget? buildTimer() {
      if (!autoPilot || gameOver) return null;
      final urgent = active && _turnUrgent;
      final blinkOn = _pulse.value > 0.5;
      return Container(
        constraints: const BoxConstraints(minWidth: 40),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        decoration: BoxDecoration(
          color: urgent
              ? (blinkOn ? const Color(0xFFE53935) : const Color(0xFF7F1411))
              : Colors.black.withOpacity(active ? 0.45 : 0.25),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: urgent ? Colors.white : Colors.white54,
            width: urgent ? 2 : 1,
          ),
        ),
        child: Text(
          '⏱ ${active ? _turnLeft : autoSeconds}s',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Colors.white.withOpacity(active ? 1 : 0.6),
            fontSize: 13,
            fontWeight: FontWeight.w900,
          ),
        ),
      );
    }

    // Décompte des coups joués à sa place par le bot (pilotage auto), visible
    // devant chaque joueur en ligne : 🤖 n/15 (rouge quand le forfait approche).
    Widget? buildBotCount() {
      if (widget.online == null || gameOver) return null;
      if (_uidOfColor(index).startsWith('bot_')) return null;
      final n = autoCounts[_uidOfColor(index)] ?? 0;
      final cap = _maxLivesOf(_uidOfColor(index));
      final hot = n >= cap - 2;
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        decoration: BoxDecoration(
          color: n == 0
              ? Colors.black.withOpacity(0.25)
              : (hot ? const Color(0xFFE53935) : const Color(0xFFEF6C00)),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white54, width: 1),
        ),
        child: Text(
          '❤️ ${max(0, cap - n)}/$cap',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 12,
            fontWeight: FontWeight.w900,
          ),
        ),
      );
    }

    // Le badge du joueur actif pulse et brille.
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, _) {
        final timer = buildTimer();
        final bot = buildBotCount();
        if (card) {
          // Une seule case : le dé + les informations du joueur.
          final dice = diceSlot(index);
          final details = Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: avatarOnRight ? Alignment.centerRight : Alignment.centerLeft,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: avatarOnRight ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                children: [
                  info,
                  if (timer != null || bot != null || emojiBtn != null) ...[
                    const SizedBox(height: 4),
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      if (timer != null) timer,
                      if (bot != null) ...[const SizedBox(width: 4), bot],
                      if (emojiBtn != null) ...[const SizedBox(width: 4), emojiBtn],
                    ]),
                  ],
                ],
              ),
            ),
          );
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: player.color.withOpacity(active ? 0.6 : 0.3),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: active ? Colors.white : player.color.withOpacity(0.8),
                width: active ? 2.5 : 1.5,
              ),
              boxShadow: active
                  ? [
                      BoxShadow(
                        color: player.color.withOpacity(0.9),
                        blurRadius: 8 + _pulse.value * 14,
                        spreadRadius: 1 + _pulse.value * 3,
                      ),
                    ]
                  : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: avatarOnRight
                  ? [details, const SizedBox(width: 8), dice]
                  : [dice, const SizedBox(width: 8), details],
            ),
          );
        }
        return Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        decoration: BoxDecoration(
          color: player.color.withOpacity(active ? 0.6 : 0.3),
          borderRadius: BorderRadius.circular(30),
          border: Border.all(
            color: active ? Colors.white : player.color.withOpacity(0.8),
            width: active ? 2.5 : 1.5,
          ),
          boxShadow: active
              ? [
                  BoxShadow(
                    color: player.color.withOpacity(0.9),
                    blurRadius: 8 + _pulse.value * 14,
                    spreadRadius: 1 + _pulse.value * 3,
                  ),
                ]
              : null,
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: avatarOnRight
                ? [
                    if (bot != null) ...[bot, const SizedBox(width: 6)],
                    if (timer != null) ...[timer, const SizedBox(width: 6)],
                    if (emojiBtn != null) ...[emojiBtn, const SizedBox(width: 6)],
                    info,
                    const SizedBox(width: 6),
                    avatarWithRing,
                  ]
                : [
                    avatarWithRing,
                    const SizedBox(width: 6),
                    info,
                    if (emojiBtn != null) ...[const SizedBox(width: 6), emojiBtn],
                    if (timer != null) ...[const SizedBox(width: 6), timer],
                    if (bot != null) ...[const SizedBox(width: 6), bot],
                  ],
          ),
        ),
      );
      },
    );
  }

  /// Dé 3D au repos (sur la face [value]).
  Widget diceBox(int value, Color color, {bool glow = false}) {
    return Die3D(value: value, color: color, glow: glow);
  }

  /// Le dé d'un joueur : on le touche pour lancer, ou on le glisse puis on le lâche.
  Widget diceSlot(int p) {
    if (!activeIdx.contains(p)) return const SizedBox(width: 74, height: 74);

    final player = players[p];
    final isActive = p == currentPlayer && !gameOver;
    final canRoll = isActive && canRollNow && !diceDragging;
    final lifted = isActive && (diceDragging || flightPhase != 0);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: isActive
          ? () {
              if (canRollNow) throwDice(_toRoot(diceKeys[p]));
            }
          : null,
      child: SizedBox(
        key: diceKeys[p],
        width: 74,
        height: 74,
        child: AnimatedBuilder(
          animation: _pulse,
          builder: (context, child) => Transform.scale(
            scale: canRoll ? 1.0 + _pulse.value * 0.08 : 1.0,
            child: child,
          ),
          child: Opacity(
            opacity: lifted ? 0.35 : 1.0,
            child: DiceTile(
              value: lastRoll[p],
              color: player.color,
              tint: diceSkinColor(diceSkins[_uidOfColor(p)]),
              active: isActive,
              pop: isActive && flightPhase == 2,
              history: rollHist[p],
            ),
          ),
        ),
      ),
    );
  }

  /// Le dé qui suit le doigt, puis qui roule en 3D sur le plateau
  /// (visible aussi chez les adversaires en ligne).
  Widget buildFlyingDie() {
    final color = players[currentPlayer].color;

    if (flightPhase == 0) return const SizedBox.shrink();

    return AnimatedBuilder(
      animation: _flight,
      builder: (context, child) {
        final t = _flight.value;
        final eased = Curves.easeOutCubic.transform(t);
        final pos = Offset.lerp(flightFrom, flightTo, eased)!;
        final rolling = flightPhase == 1;
        // Le dé tourne sur place, sans se déplacer ni changer de taille.
        const bounce = 0.0;
        const size = 132.0;
        const grow = (size - 74.0) / 2;

        return Positioned(
          left: pos.dx - grow,
          top: pos.dy - bounce - grow,
          width: size,
          height: size,
          child: IgnorePointer(
            // Une fois posé, le dé s'efface doucement sur place.
            child: Opacity(
              opacity: rolling ? 1.0 : t.clamp(0.0, 1.0).toDouble(),
              child: RollCube(
                value: dieKnown ? pendingDice : null,
                size: size,
                tint: diceSkinColor(diceSkins[_uidOfColor(currentPlayer)]),
                onSettled: () {
                  if (!_dieSettled.isCompleted) _dieSettled.complete();
                },
              ),
            ),
          ),
        );
      },
    );
  }

  Widget roundButton(IconData icon, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 46,
        height: 46,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: const Color(0xFF0A1B66),
          border: Border.all(color: Colors.white24, width: 1.5),
        ),
        child: Icon(icon, color: Colors.white),
      ),
    );
  }

  void showSettings() {
    const speeds = <String, int>{'Lente': 330, 'Normale': 205, 'Rapide': 130};

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF14267A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            void update(VoidCallback change) {
              setState(change);
              setSheetState(() {});
            }

            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Paramètres',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Capture obligatoire',
                        style: TextStyle(color: Colors.white),
                      ),
                      subtitle: const Text(
                        "Tu dois prendre un pion adverse quand c'est possible",
                        style: TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                      value: forcedCapture,
                      onChanged: (isOnline || (widget.localGameId != null && widget.capOptLocal))
                          ? null // réglé à la création de la partie
                          : (value) => update(() => forcedCapture = value),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Coup unique automatique',
                        style: TextStyle(color: Colors.white),
                      ),
                      subtitle: const Text(
                        "Le jeu joue à ta place quand il n'y a qu'un seul choix",
                        style: TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                      value: autoPlay,
                      onChanged: (value) => update(() => autoPlay = value),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Pilotage automatique',
                        style: TextStyle(color: Colors.white),
                      ),
                      subtitle: Text(
                        tr(
                          'Si tu ne joues pas pendant $autoSeconds secondes, '
                          'le jeu joue à ta place',
                          "If you don't play for $autoSeconds seconds, "
                          'the game plays for you',
                        ),
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                      ),
                      value: autoPilot,
                      onChanged: (value) => update(() => autoPilot = value),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Vitesse des pions',
                      style: TextStyle(color: Colors.white, fontSize: 16),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final entry in speeds.entries)
                          ChoiceChip(
                            label: Text(entry.key),
                            selected: stepMs == entry.value,
                            onSelected: (_) =>
                                update(() => stepMs = entry.value),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Nombre de pions par joueur',
                      style: TextStyle(color: Colors.white, fontSize: 16),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final n in [1, 2, 3, 4])
                          ChoiceChip(
                            label: Text('$n'),
                            selected: pawnCount == n,
                            // Position 54 : toujours 2 pions, non modifiable.
                            onSelected: (isOnline || widget.startOut)
                                ? null
                                : (_) {
                                    update(() => pawnCount = n);
                                    restartGame();
                                  },
                          ),
                      ],
                    ),
                    if (widget.startOut)
                      const Padding(
                        padding: EdgeInsets.only(top: 6),
                        child: Text(
                          'Position 54 : la partie se joue avec 2 pions chacun.',
                          style: TextStyle(color: Colors.white70, fontSize: 11),
                        ),
                      ),
                    const SizedBox(height: 14),
                    const Text(
                      'Nombre de joueurs',
                      style: TextStyle(color: Colors.white, fontSize: 16),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final n in [2, 3, 4])
                          ChoiceChip(
                            label: Text('$n'),
                            selected: numPlayers == n,
                            // En mode équipe : toujours 4 joueurs.
                            onSelected: (isOnline || widget.partners != null)
                                ? null
                                : (_) {
                                    update(() => numPlayers = n);
                                    restartGame();
                                  },
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Changer ces deux réglages remet la partie à zéro.',
                      style: TextStyle(color: Colors.white70, fontSize: 11),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      isOnline
                          ? 'Mode : en ligne'
                          : (widget.partners != null
                              ? 'Mode : équipes 2 contre 2 (même plateau)'
                              : 'Mode : en présentiel (tous les joueurs sur le même plateau)'),
                      style: const TextStyle(
                          color: Colors.white70, fontSize: 12),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.white,
                              side: const BorderSide(color: Colors.white54),
                            ),
                            onPressed: () {
                              Navigator.pop(sheetContext);
                              _goHome();
                            },
                            child: const Text('Accueil'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void showStats() {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF14267A),
        title: const Text('Classement', style: TextStyle(color: Colors.white)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final p in ranking.map((i) => players[i]))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    CircleAvatar(radius: 10, backgroundColor: p.color),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        nameOf(players.indexOf(p)),
                        style: const TextStyle(color: Colors.white),
                      ),
                    ),
                    Text(
                      tr('${p.finished}/$pawnCount arrivés',
                          '${p.finished}/$pawnCount finished'),
                      style: const TextStyle(color: Colors.white70),
                    ),
                  ],
                ),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Fermer'),
          ),
        ],
      ),
    );
  }

  Widget buildStatusBar() {
    final player = players[currentPlayer];

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      child: Row(
        children: [
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: const Color(0xFF0A1B66),
                borderRadius: BorderRadius.circular(24),
                // Bordure à la couleur du joueur dont c'est le tour
                border: Border.all(
                  color: gameOver ? Colors.white24 : player.color,
                  width: 2.5,
                ),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 15,
                    backgroundColor: player.color,
                    child: Icon(player.avatar, color: Colors.white, size: 18),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        RichText(
                          text: TextSpan(
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                            children: [
                              TextSpan(text: tr('Au tour de : ', 'Turn of: ')),
                              TextSpan(
                                text: nameOf(currentPlayer),
                                style: TextStyle(
                                  color: shade(player.color, 0.12),
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          message,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (!gameStarted && !isSpectator) ...[
            const SizedBox(width: 8),
            roundButton(Icons.settings, showSettings),
          ],
          const SizedBox(width: 8),
          roundButton(Icons.bar_chart, showStats),
        ],
      ),
    );
  }

  /// Panneau de fin de match : gagnant + boutons Rejouer / Accueil.
  /// Gains affichés à la fin d'une partie avec mise : un seul gagnant, ou
  /// chaque joueur de l'équipe gagnante (la cagnotte est partagée).
  List<Widget> buildGains(int w) {
    final winners = <int>[w, if (_mateOf(w) >= 0) _mateOf(w)];
    final pot = widget.stake * widget.numPlayers;
    final share = Wallet.prize(pot, local: !isOnline) ~/ winners.length;
    TextStyle st(double size) => TextStyle(
          color: const Color(0xFFFFE082),
          fontSize: size,
          fontWeight: FontWeight.w800,
        );
    return [
      const SizedBox(height: 8),
      if (winners.length == 1)
        Text(
          tr('Gain : ${Wallet.format(share)}',
              'Prize: ${Wallet.format(share)}'),
          textAlign: TextAlign.center,
          style: st(16),
        )
      else
        for (final c in winners)
          Text(
            '🏆 ${nameOf(c)} : +${Wallet.format(share)}',
            textAlign: TextAlign.center,
            style: st(15),
          ),
    ];
  }

  Widget buildEndPanel() {
    final w = winnerColor;
    final color = w == null ? const Color(0xFFFFC21A) : players[w].color;

    return Positioned(
      left: 12,
      right: 12,
      bottom: 10,
      child: SafeArea(
        top: false,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0.0, end: 1.0),
          duration: const Duration(milliseconds: 700),
          curve: Curves.easeOutBack,
          builder: (context, v, child) => Transform.translate(
            offset: Offset(0, (1 - v) * 140),
            child: Opacity(opacity: v.clamp(0.0, 1.0).toDouble(), child: child),
          ),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF0A1B66),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: color, width: 2.5),
              boxShadow: [
                BoxShadow(
                  color: color.withOpacity(0.7),
                  blurRadius: 18,
                  spreadRadius: 1,
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  w == null
                      ? '🏁 Partie terminée'
                      : '🏆 ${teamLabel(w)} remporte la partie !',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Color(0xFFFFC21A),
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                if (w != null && widget.stake > 0) ...buildGains(w),
                if (jackpotWon > 0) ...[
                  const SizedBox(height: 6),
                  Text(
                    tr('🎰 JACKPOT gagné : ${Wallet.format(jackpotWon)} !',
                        '🎰 JACKPOT won: ${Wallet.format(jackpotWon)}!'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
                if (isOnline && !isSpectator && _lastDoc != null) ...[
                  const SizedBox(height: 10),
                  RematchPanel(
                    collection: 'games',
                    gameId: widget.online!.gameId,
                    data: _lastDoc!,
                    createRoom: createLudoRematchRoom,
                    openRoom: (id) {
                      Navigator.of(context).pushReplacement(
                        MaterialPageRoute<void>(
                          builder: (_) => OnlineGameRoom(gameId: id),
                        ),
                      );
                    },
                  ),
                ],
                if (!isOnline) ...[
                  const SizedBox(height: 10),
                  LocalRematchPanel(
                    names: [for (final c in baseIdx) nameOf(c)],
                    ids: baseIdx,
                    stake: widget.stake,
                    onRelaunch: (accepted) {
                      lastLocalWinner = winnerColor ?? -1;
                      Navigator.of(context).pop(accepted);
                    },
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    if (!isOnline && widget.localGameId == null) ...[
                      Expanded(
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF22B14C),
                            foregroundColor: Colors.white,
                          ),
                          onPressed: restartGame,
                          child: const Text('Rejouer'),
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white54),
                        ),
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('Accueil'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Deux joueurs côte à côte : chacun dans une seule case (dé + informations).
  Widget cardsRow(int left, int right) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: playerBadge(left, avatarOnRight: false, card: true),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: playerBadge(right, avatarOnRight: true, card: true),
            ),
          ),
        ],
      ),
    );
  }

  Widget badgesRow(int left, int right) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: playerBadge(left, avatarOnRight: false),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: playerBadge(right, avatarOnRight: true),
            ),
          ),
        ],
      ),
    );
  }

  Widget diceRow(int left, int right) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [diceSlot(left), diceSlot(right)],
      ),
    );
  }

  /// Double retour : un 1er appui affiche un message, un 2e appui
  /// dans les 2 secondes ramène à l'accueil (la partie reste en mémoire).
  void _onBackPressed(bool didPop, Object? result) {
    if (didPop) return;
    final now = DateTime.now();
    if (_lastBack != null &&
        now.difference(_lastBack!) < const Duration(seconds: 2)) {
      _goHome();
    } else {
      _lastBack = now;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Appuie encore sur retour pour aller à l'accueil"),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: isSpectator,
      onPopInvokedWithResult: _onBackPressed,
      child: Scaffold(
        body: Stack(
          key: rootKey,
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: KatikaBackdrop(
                child: SafeArea(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      // Plateau sur toute la largeur du téléphone.
                      final boardSize =
                          (constraints.maxWidth - 8).clamp(180.0, 4000.0).toDouble();

                      return SingleChildScrollView(
                        child: ConstrainedBox(
                          constraints:
                              BoxConstraints(minHeight: constraints.maxHeight),
                          child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          buildHeader(),
                          // Jackpot en direct pendant la partie
                          cardsRow(_playerAt(0), _playerAt(1)),
                          buildBoard(boardSize),
                          cardsRow(_playerAt(3), _playerAt(2)),
                          buildStatusBar(),
                        ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
            buildFlyingDie(),
            if (_tapOn && !gameOver) ..._tapStopButtons(),
            // Fin de match : confettis + panneau de résultat
            if (gameOver)
              const Positioned.fill(
                child: IgnorePointer(child: Confetti()),
              ),
            if (gameOver) buildEndPanel(),
          ],
        ),
      ),
    );
  }
}


/// Écran « Installer l'application » : un QR code à scanner avec un autre téléphone
/// ouvre l'appli (PWA) et propose de l'installer.
class InstallQrScreen extends StatelessWidget {
  const InstallQrScreen({super.key});
  static const _url = 'https://katikagames.com/jouer/app.html';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0B2FA6),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0B2FA6),
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text(tr('Installer l\'application', 'Install the app'),
            style: const TextStyle(fontWeight: FontWeight.w900)),
      ),
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: SizedBox(
                width: 340,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(tr('Scanne pour jouer', 'Scan to play'),
                      style: const TextStyle(
                          color: Color(0xFFFFD54F), fontSize: 26, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(26),
                      border: Border.all(color: const Color(0xFFFFC21A), width: 4),
                      boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 16, offset: Offset(0, 8))],
                    ),
                    child: Image.asset('assets/qr_install.png',
                        width: 280, height: 280, filterQuality: FilterQuality.none, fit: BoxFit.contain),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    tr('Ouvre l\'appareil photo d\'un téléphone et vise ce code : l\'appli s\'ouvre et tu peux l\'installer.',
                        'Open a phone camera and point it at this code: the app opens and you can install it.'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    tr('Android : Chrome > Menu > Installer l\'application\niPhone : Safari > Partager > Sur l\'écran d\'accueil',
                        'Android: Chrome > Menu > Install app\niPhone: Safari > Share > Add to Home Screen'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                  const SizedBox(height: 14),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFFFC21A),
                      foregroundColor: const Color(0xFF1A1200),
                      shape: const StadiumBorder(),
                      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                    ),
                    onPressed: () {
                      Clipboard.setData(const ClipboardData(text: _url));
                      ScaffoldMessenger.of(context)
                          .showSnackBar(SnackBar(content: Text(tr('Lien copié', 'Link copied'))));
                    },
                    icon: const Icon(Icons.copy),
                    label: Text(tr('Copier le lien', 'Copy link'),
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}


/// Capture facultative manquée : doubler la mise (ajoutée à la cagnotte) ou abandonner.
class _CapMissDialog extends StatefulWidget {
  const _CapMissDialog({required this.extra, required this.seconds});
  final int extra;
  final int seconds;
  @override
  State<_CapMissDialog> createState() => _CapMissDialogState();
}

class _CapMissDialogState extends State<_CapMissDialog> {
  late int _left = widget.seconds;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      if (_left <= 1) {
        t.cancel();
        Navigator.of(context).pop(false); // sans réponse : refus
      } else {
        setState(() => _left--);
      }
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final money = Wallet.format(widget.extra);
    return AlertDialog(
      alignment: Alignment.bottomCenter, // le plateau reste visible : le pion à capturer clignote
      insetPadding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      backgroundColor: const Color(0xFF0B2A8F),
      title: Text(tr('Capture manquée !', 'Missed capture!'),
          style: const TextStyle(color: Color(0xFFFFC21A), fontWeight: FontWeight.w900)),
      content: Text(
        tr('Tu pouvais capturer (le pion concerné clignote). Ton coup est annulé et le jeu joue la capture à ta place.\n\n'
            'Double ta mise ($money, ajoutés à la cagnotte : le vainqueur gagne tout) pour continuer, '
            'ou abandonne : tu es déclaré forfait.\n\nSans réponse dans $_left s : forfait.',
            'You could have captured (the pawn is blinking). Your move is cancelled and the game plays the capture for you.\n\n'
            'Double your stake ($money, added to the pot: the winner takes all) to continue, '
            'or give up and forfeit.\n\nNo answer in $_left s: forfeit.'),
        style: const TextStyle(color: Colors.white, fontSize: 14),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(tr('Abandonner (forfait)', 'Give up (forfeit)'),
              style: const TextStyle(color: Color(0xFFFF8A80), fontWeight: FontWeight.w800)),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFFC21A), foregroundColor: Colors.black),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(tr('Doubler la mise ($money)', 'Double the stake ($money)'),
              style: const TextStyle(fontWeight: FontWeight.w900)),
        ),
      ],
    );
  }
}

/// Aperçu du plateau pour l'écran « Préparer la partie » : coins de couleur, pions des joueurs connectés.
class _TablePreviewPainter extends CustomPainter {
  _TablePreviewPainter({required this.colors, required this.active, required this.connected, required this.pawns});

  final List<Color> colors; // 0 Rouge, 1 Vert, 2 Jaune, 3 Bleu
  final List<bool> active;
  final List<bool> connected;
  final int pawns;

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.width / 15;
    Rect cell(int col, int row, [int w = 1, int h = 1]) => Rect.fromLTWH(col * u, row * u, w * u, h * u);
    final white = Paint()..color = Colors.white;
    canvas.drawRect(Offset.zero & size, white);
    final line = Paint()
      ..color = const Color(0xFFB8BCC8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    Color base(int c) => active[c] ? colors[c] : const Color(0xFFBDBDBD);
    // Coins : 0 haut gauche, 1 haut droite, 2 bas droite, 3 bas gauche.
    final corners = <int, Offset>{0: const Offset(0, 0), 1: const Offset(9, 0), 2: const Offset(9, 9), 3: const Offset(0, 9)};
    corners.forEach((c, o) {
      canvas.drawRect(cell(o.dx.toInt(), o.dy.toInt(), 6, 6), Paint()..color = base(c));
      final inner = RRect.fromRectAndRadius(cell(o.dx.toInt() + 1, o.dy.toInt() + 1, 4, 4), Radius.circular(u * 0.5));
      canvas.drawRRect(inner, Paint()..color = Colors.white.withOpacity(active[c] ? 0.92 : 0.6));
      final n = pawns.clamp(1, 4);
      final spots = [const Offset(2, 2), const Offset(4, 2), const Offset(2, 4), const Offset(4, 4)];
      for (int i = 0; i < n; i++) {
        final p = Offset((o.dx + spots[i].dx) * u, (o.dy + spots[i].dy) * u);
        canvas.drawCircle(p, u * 0.62, Paint()..color = Colors.black.withOpacity(0.12));
        canvas.drawCircle(p, u * 0.5, Paint()..color = (active[c] && connected[c]) ? colors[c] : (active[c] ? colors[c].withOpacity(0.35) : const Color(0xFFD0D0D0)));
      }
    });
    // Bras de la croix : grille.
    for (int i = 0; i < 3; i++) {
      for (int j = 0; j < 6; j++) {
        canvas.drawRect(cell(6 + i, j), line);
        canvas.drawRect(cell(6 + i, 9 + j), line);
        canvas.drawRect(cell(j, 6 + i), line);
        canvas.drawRect(cell(9 + j, 6 + i), line);
      }
    }
    void tint(int col, int row, Color c) => canvas.drawRect(cell(col, row), Paint()..color = c.withOpacity(0.9));
    // Couloirs d'arrivée et cases de départ.
    for (int k = 1; k <= 5; k++) {
      tint(k, 7, base(0));
      tint(7, k, base(1));
      tint(14 - k, 7, base(2));
      tint(7, 14 - k, base(3));
    }
    tint(1, 6, base(0));
    tint(8, 1, base(1));
    tint(13, 8, base(2));
    tint(6, 13, base(3));
    // Centre : quatre triangles.
    final cx = 7.5 * u;
    final tri = <int, List<Offset>>{
      0: [Offset(6 * u, 6 * u), Offset(6 * u, 9 * u), Offset(cx, cx)],
      1: [Offset(6 * u, 6 * u), Offset(9 * u, 6 * u), Offset(cx, cx)],
      2: [Offset(9 * u, 6 * u), Offset(9 * u, 9 * u), Offset(cx, cx)],
      3: [Offset(6 * u, 9 * u), Offset(9 * u, 9 * u), Offset(cx, cx)],
    };
    tri.forEach((c, pts) {
      final path = Path()..addPolygon(pts, true);
      canvas.drawPath(path, Paint()..color = base(c));
    });
  }

  @override
  bool shouldRepaint(covariant _TablePreviewPainter old) => true;
}
