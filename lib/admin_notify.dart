import 'package:flutter/material.dart' hide Text;

import 'accounts.dart';
import 'lang.dart';

/// Administrateur : envoyer une notification push à tous les joueurs.
class AdminNotifyScreen extends StatefulWidget {
  const AdminNotifyScreen({super.key});

  @override
  State<AdminNotifyScreen> createState() => _AdminNotifyScreenState();
}

class _AdminNotifyScreenState extends State<AdminNotifyScreen> {
  static const Color _ink = Color(0xFF12183A);
  static const Color _muted = Color(0xFF56608A);
  static const Color _blue = Color(0xFF2456F5);
  static const Color _green = Color(0xFF17A34A);

  final _title = TextEditingController();
  final _body = TextEditingController();
  bool _busy = false;
  bool _loading = true;
  List<Map<String, dynamic>> _items = [];

  static const _models = <List<String>>[
    ['🎲 Nouvelle partie', 'Des parties vous attendent sur Ludo Prestige. Venez jouer et gagner !'],
    ['🏆 Tournoi', 'Un nouveau tournoi vient de commencer. Inscrivez-vous maintenant !'],
    ['🎁 Promotion', 'Une offre spéciale est disponible dans l\'application. Ne la ratez pas !'],
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await Wallet.adminBroadcastList();
      _items = [for (final i in (r['items'] as List? ?? const [])) Map<String, dynamic>.from(i as Map)];
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  void _snack(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _send(bool testOnly) async {
    final t = _title.text.trim();
    final b = _body.text.trim();
    if (t.length < 2 || b.length < 2) {
      _snack(tr('Écris un titre et un message.', 'Write a title and a message.'));
      return;
    }
    if (!testOnly) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(tr('Envoyer à tous les joueurs ?', 'Send to all players?')),
          content: Text('$t\n\n$b'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Annuler', 'Cancel'))),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('Envoyer', 'Send'))),
          ],
        ),
      );
      if (ok != true) return;
    }
    setState(() => _busy = true);
    try {
      final r = await Wallet.adminBroadcast(t, b, testOnly: testOnly);
      final sent = (r['sent'] as num?)?.toInt() ?? 0;
      final players = (r['players'] as num?)?.toInt() ?? 0;
      if (sent == 0) {
        _snack(testOnly
            ? tr('Aucun appareil à toi n\'est inscrit : active les notifications dans les paramètres.',
                'None of your devices is registered: enable notifications in settings.')
            : tr('Aucun joueur n\'a activé les notifications.', 'No player has enabled notifications.'));
      } else {
        _snack(testOnly
            ? tr('Essai envoyé sur ton téléphone ✅', 'Test sent to your phone ✅')
            : tr('Envoyé à $players joueur(s) ($sent appareil(s)) ✅', 'Sent to $players player(s) ($sent device(s)) ✅'));
        if (!testOnly) {
          _title.clear();
          _body.clear();
          _load();
        }
      }
    } catch (e) {
      _snack('$e');
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF3F6FD),
      appBar: AppBar(
        title: Text(tr('Notifications aux joueurs', 'Player notifications')),
        backgroundColor: Colors.white,
        foregroundColor: _ink,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(tr('Modèles rapides', 'Quick templates'),
              style: const TextStyle(color: _ink, fontWeight: FontWeight.w800, fontSize: 14)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final m in _models)
                ActionChip(
                  label: Text(m[0]),
                  onPressed: () => setState(() {
                    _title.text = m[0];
                    _body.text = m[1];
                  }),
                ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _title,
            maxLength: 60,
            decoration: InputDecoration(
              labelText: tr('Titre', 'Title'),
              border: const OutlineInputBorder(),
              filled: true,
              fillColor: Colors.white,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _body,
            maxLength: 240,
            minLines: 3,
            maxLines: 5,
            decoration: InputDecoration(
              labelText: tr('Message', 'Message'),
              border: const OutlineInputBorder(),
              filled: true,
              fillColor: Colors.white,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : () => _send(true),
                  icon: const Icon(Icons.phone_android),
                  label: Text(tr('Essai sur mon téléphone', 'Test on my phone')),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: _blue),
                  onPressed: _busy ? null : () => _send(false),
                  icon: _busy
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.send),
                  label: Text(tr('Envoyer à tous', 'Send to all')),
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          Text(tr('Derniers envois', 'Recent sends'),
              style: const TextStyle(color: _ink, fontWeight: FontWeight.w800, fontSize: 14)),
          const SizedBox(height: 8),
          if (_loading)
            const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator()))
          else if (_items.isEmpty)
            Text(tr('Aucun envoi pour le moment.', 'Nothing sent yet.'), style: const TextStyle(color: _muted))
          else
            for (final i in _items)
              Card(
                elevation: 0,
                color: Colors.white,
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  title: Text('${i['title']}', style: const TextStyle(fontWeight: FontWeight.w800, color: _ink)),
                  subtitle: Text('${i['body']}', style: const TextStyle(color: _muted)),
                  trailing: Text('${i['players']} 👤', style: const TextStyle(color: _green, fontWeight: FontWeight.w800)),
                ),
              ),
        ],
      ),
    );
  }
}
