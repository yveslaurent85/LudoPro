import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart' hide Text;

import 'accounts.dart';
import 'lang.dart';

/// Pastille « 👁 N » : nombre de spectateurs de la partie. Touche-la pour voir les
/// joueurs et les spectateurs. Visible par les joueurs comme par les spectateurs.
class PresenceChip extends StatefulWidget {
  const PresenceChip({super.key, required this.collection, required this.gameId});
  final String collection;
  final String gameId;

  @override
  State<PresenceChip> createState() => _PresenceChipState();
}

class _PresenceChipState extends State<PresenceChip> {
  Timer? _t;
  bool? _spectating;
  List<String> _players = const [];
  int _count = 0;
  List<String> _names = const [];

  @override
  void initState() {
    super.initState();
    _boot();
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  Future<void> _boot() async {
    final me = FirebaseAuth.instance.currentUser?.uid;
    if (me == null) return;
    try {
      final s = await FirebaseFirestore.instance.collection(widget.collection).doc(widget.gameId).get();
      final d = s.data() ?? <String, dynamic>{};
      final pl = ((d['players'] as List?) ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      _players = [for (final p in pl) '${p['name'] ?? '?'}'];
      _spectating = !pl.any((p) => p['uid'] == me);
    } catch (_) {
      return;
    }
    await _ping();
    _t = Timer.periodic(const Duration(seconds: 40), (_) => _ping());
  }

  Future<void> _ping() async {
    if (!mounted || _spectating == null) return;
    try {
      final r = await Wallet.roomPresence(widget.collection, widget.gameId, spectating: _spectating!);
      if (!mounted) return;
      setState(() {
        _count = (r['count'] as num?)?.toInt() ?? 0;
        _names = ((r['names'] as List?) ?? const []).map((e) => '$e').toList();
      });
    } catch (_) {}
  }

  void _open() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF14267A),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('Joueurs (${_players.length})', 'Players (${_players.length})'),
                  style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900)),
              const SizedBox(height: 6),
              for (final p in _players) Text('🎮 $p', style: const TextStyle(color: Colors.white, fontSize: 14)),
              const SizedBox(height: 14),
              Text(tr('Spectateurs ($_count)', 'Spectators ($_count)'),
                  style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900)),
              const SizedBox(height: 6),
              if (_names.isEmpty)
                Text(tr('Personne ne regarde pour l\'instant.', 'Nobody is watching yet.'),
                    style: const TextStyle(color: Colors.white70, fontSize: 13))
              else
                for (final n in _names) Text('👁 $n', style: const TextStyle(color: Colors.white, fontSize: 14)),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_spectating == null) return const SizedBox.shrink();
    return GestureDetector(
      onTap: _open,
      child: Container(
        height: 40,
        margin: const EdgeInsets.only(right: 6),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          color: Colors.white.withOpacity(0.15),
          border: Border.all(color: Colors.white54, width: 1.5),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.visibility, color: Colors.white, size: 18),
          const SizedBox(width: 5),
          Text('$_count', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 14)),
        ]),
      ),
    );
  }
}
