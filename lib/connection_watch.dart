import 'dart:async';

import 'package:flutter/material.dart' hide Text;

import 'lang.dart';
import 'net_status_stub.dart' if (dart.library.html) 'net_status_web.dart';

/// État de la connexion, partagé par toute l'application (tous les jeux).
/// - le navigateur annonce « hors ligne » : la perte est signalée tout de suite ;
/// - deux appels consécutifs au serveur qui échouent : signalée aussi (réseau très mauvais) ;
/// - le premier appel réussi, ou le retour du réseau, la fait disparaître.
class ConnState {
  static final ValueNotifier<bool> online = ValueNotifier<bool>(true);
  static int _fails = 0;
  static bool _browserOffline = false;

  static void ok() {
    _fails = 0;
    if (!_browserOffline) online.value = true;
  }

  static void fail() {
    _fails++;
    if (_fails >= 2) online.value = false;
  }

  static void browser(bool on) {
    _browserOffline = !on;
    if (on) {
      _fails = 0;
      online.value = true;
    } else {
      online.value = false;
    }
  }
}

/// Bandeau « Connexion perdue » affiché par-dessus n'importe quel écran (tous les jeux).
class ConnectionWatch extends StatefulWidget {
  const ConnectionWatch({super.key, required this.child});

  final Widget child;

  @override
  State<ConnectionWatch> createState() => _ConnectionWatchState();
}

class _ConnectionWatchState extends State<ConnectionWatch> {
  void Function()? _off;
  bool _wasOffline = false;
  bool _showBack = false;
  Timer? _backT;

  @override
  void initState() {
    super.initState();
    _off = netListen(ConnState.browser);
    if (!netIsOnline()) ConnState.browser(false);
    ConnState.online.addListener(_changed);
    _wasOffline = !ConnState.online.value;
  }

  @override
  void dispose() {
    _off?.call();
    _backT?.cancel();
    ConnState.online.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    final on = ConnState.online.value;
    if (!mounted) return;
    if (!on) {
      _wasOffline = true;
      _backT?.cancel();
      setState(() => _showBack = false);
    } else if (_wasOffline) {
      _wasOffline = false;
      setState(() => _showBack = true);
      _backT?.cancel();
      _backT = Timer(const Duration(milliseconds: 2200), () {
        if (mounted) setState(() => _showBack = false);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final lost = !ConnState.online.value;
    return Stack(children: [
      Positioned.fill(child: widget.child),
      if (lost || _showBack)
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: IgnorePointer(
            child: Material(
              color: lost ? const Color(0xFFD32F2F) : const Color(0xFF2E9E5B),
              elevation: 8,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 12),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    if (lost)
                      const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    else
                      const Icon(Icons.wifi, color: Colors.white, size: 16),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        lost
                            ? tr('Connexion perdue… reconnexion en cours', 'Connection lost… reconnecting')
                            : tr('Connexion rétablie', 'Connection restored'),
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ),
    ]);
  }
}
