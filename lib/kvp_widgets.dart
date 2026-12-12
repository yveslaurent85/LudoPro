import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart' hide Text;

import 'accounts.dart';

/// Nom affiché d'un joueur : les joueurs virtuels sont toujours signalés « Bot ».
String kvpName(Map p) => p['bot'] == true && p['vs'] != true ? '${p['name']} 🤖 Bot' : '${p['name']}';

/// Le créateur de la table demande au serveur de la compléter avec des joueurs virtuels
/// (le serveur décide : option activée, mise ≤ plafond, profils libres, un bot à la fois).
class KvpFiller extends StatefulWidget {
  const KvpFiller({super.key, required this.col, required this.gameId, required this.createdAt});

  final String col;
  final String gameId;
  final dynamic createdAt;

  @override
  State<KvpFiller> createState() => _KvpFillerState();
}

class _KvpFillerState extends State<KvpFiller> {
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
      final r = await Wallet.kvpFill(widget.gameId, col: widget.col);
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

/// Fait jouer les bots d'une table : un appel toutes les 2 s tant que c'est le tour d'un bot.
/// [doc] renvoie le dernier état de la partie ; [onNote] reçoit un message de diagnostic éventuel.
class KvpDriver {
  KvpDriver({required this.col, required this.gameId, required this.doc, this.onNote});

  final String col;
  final String gameId;
  final Map<String, dynamic>? Function() doc;
  final void Function(String)? onNote;
  Timer? _t;
  bool _busy = false;

  void start() => _t ??= Timer.periodic(const Duration(seconds: 2), (_) => _tick());

  void stop() {
    _t?.cancel();
    _t = null;
  }

  Future<void> _tick() async {
    final d = doc();
    if (d == null || _busy) return;
    if (d['status'] != 'playing' || d['over'] == true) return;
    final all = [for (final u in (d['uids'] as List? ?? const [])) '$u'];
    if (!all.any((u) => u.startsWith('bot_'))) return;
    final me = FirebaseAuth.instance.currentUser?.uid;
    if (me == null || !all.contains(me)) return;
    if (d['srv'] != true) {
      onNote?.call('Bot inactif : partie non gérée par le serveur.');
      return;
    }
    _busy = true;
    try {
      await Wallet.kvpTick(gameId, col: col);
    } catch (_) {
    } finally {
      _busy = false;
    }
  }
}
