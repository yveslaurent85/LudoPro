import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart' hide Text;

import 'accounts.dart';
import 'deposit_screen.dart';
import 'dice3d.dart';
import 'lang.dart';

/// Dés personnalisés vendus dans la boutique (50 FCFA le dé, pour toujours).
class DiceSkin {
  final String id;
  final String label;
  final Color color;
  const DiceSkin(this.id, this.label, this.color);
}

const int kDicePrice = 50;
const int kLivesBase = 5;

const List<DiceSkin> kDiceSkins = [
  DiceSkin('or', 'Or', Color(0xFFFFC21A)),
  DiceSkin('noir', 'Noir', Color(0xFF263238)),
  DiceSkin('rose', 'Rose', Color(0xFFFF4FA3)),
  DiceSkin('violet', 'Violet', Color(0xFF8E3DFF)),
  DiceSkin('turquoise', 'Turquoise', Color(0xFF00BFA5)),
  DiceSkin('orange', 'Orange', Color(0xFFFF7A00)),
  DiceSkin('argent', 'Argent', Color(0xFFB0BEC5)),
  DiceSkin('rubis', 'Rubis', Color(0xFFC2185B)),
];

/// Couleur du dé choisi par un joueur (null = dé normal, couleur du joueur).
Color? diceSkinColor(String? id) {
  if (id == null || id.isEmpty) return null;
  for (final s in kDiceSkins) {
    if (s.id == id) return s.color;
  }
  return null;
}

/// Boutique : vies supplémentaires et dés personnalisés.
class ShopScreen extends StatefulWidget {
  const ShopScreen({super.key});

  @override
  State<ShopScreen> createState() => _ShopScreenState();
}

class _ShopScreenState extends State<ShopScreen> {
  bool _busy = false;

  Future<void> _run(Future<Map<String, dynamic>> Function() job, String ok) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await job();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(Wallet.errorText(e))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirm(String what, int price) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF14267A),
        title: Text(tr('Confirmer l\'achat', 'Confirm purchase'),
            style: const TextStyle(color: Colors.white)),
        content: Text(
          tr('$what pour $price FCFA ?\nCet achat est définitif.',
              '$what for $price FCFA?\nThis purchase is final.'),
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('Annuler', 'Cancel'))),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('Acheter', 'Buy'),
                  style: const TextStyle(color: Color(0xFFFFE082)))),
        ],
      ),
    );
    return r == true;
  }

  Widget _lifePack(int n, int price, int shown) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF0E2285),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white24),
      ),
      child: Row(
        children: [
          Text('❤️' * n.clamp(1, 5),
              style: const TextStyle(fontSize: 20)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              n == 1 ? tr('1 vie', '1 life') : tr('$n vies', '$n lives'),
              style: const TextStyle(
                  color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800),
            ),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFFC21A)),
            onPressed: _busy
                ? null
                : () async {
                    final label = n == 1 ? tr('1 vie', '1 life') : tr('$n vies', '$n lives');
                    if (!await _confirm(label, price)) return;
                    await _run(() => Wallet.buyLives(n),
                        tr('Vies ajoutées à ton compte !', 'Lives added to your account!'));
                  },
            child: Text('$price F',
                style: const TextStyle(
                    color: Colors.black, fontWeight: FontWeight.w900)),
          ),
        ],
      ),
    );
  }

  Widget _diceCard(DiceSkin s, bool owned, bool active) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF0E2285),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
            color: active ? const Color(0xFFFFC21A) : Colors.white24,
            width: active ? 2 : 1),
      ),
      child: Column(
        children: [
          SizedBox(width: 64, height: 64, child: Die3D(value: 5, color: s.color)),
          const SizedBox(height: 6),
          Text(s.label,
              style: const TextStyle(
                  color: Colors.white, fontWeight: FontWeight.w800)),
          const Spacer(),
          SizedBox(
            width: double.infinity,
            child: owned
                ? OutlinedButton(
                    style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white54),
                        padding: EdgeInsets.zero),
                    onPressed: (_busy || active)
                        ? null
                        : () => _run(() => Wallet.setDice(s.id),
                            tr('Dé sélectionné.', 'Die selected.')),
                    child: Text(active ? tr('Utilisé', 'In use') : tr('Utiliser', 'Use'),
                        style: const TextStyle(fontSize: 12)),
                  )
                : FilledButton(
                    style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFFFC21A),
                        padding: EdgeInsets.zero),
                    onPressed: _busy
                        ? null
                        : () async {
                            if (!await _confirm(
                                tr('Dé ${s.label}', '${s.label} die'), kDicePrice)) {
                              return;
                            }
                            await _run(() => Wallet.buyDice(s.id),
                                tr('Dé acheté et sélectionné !', 'Die bought and selected!'));
                          },
                    child: Text('$kDicePrice F',
                        style: const TextStyle(
                            color: Colors.black, fontWeight: FontWeight.w900)),
                  ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    return Scaffold(
      backgroundColor: const Color(0xFF061A66),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A1B66),
        foregroundColor: Colors.white,
        title: Text(tr('Boutique', 'Shop')),
      ),
      body: user == null
          ? Center(
              child: Text(tr('Connecte-toi pour acheter.', 'Log in to buy.'),
                  style: const TextStyle(color: Colors.white70)))
          : StreamBuilder<Map<String, dynamic>>(
              stream: Wallet.watchShop(user.uid),
              builder: (context, snap) {
                final d = snap.data ?? const <String, dynamic>{};
                final bal = (d['balance'] as num?)?.toInt() ?? 0;
                final bonus = (d['livesBonus'] as num?)?.toInt() ?? 0;
                final owned = <String>{
                  if (d['diceOwned'] is List)
                    for (final e in d['diceOwned'] as List) '$e'
                };
                final cur = (d['diceSkin'] as String?) ?? '';
                return ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0A1B66),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFFFC21A)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.account_balance_wallet,
                              color: Color(0xFFFFE082)),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(tr('Solde : $bal FCFA', 'Balance: $bal FCFA'),
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 17,
                                    fontWeight: FontWeight.w900)),
                          ),
                          TextButton(
                            onPressed: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                    builder: (_) => const DepositScreen())),
                            child: Text(tr('Recharger', 'Deposit')),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(tr('❤️ Vies', '❤️ Lives'),
                        style: const TextStyle(
                            color: Color(0xFFFFE082),
                            fontSize: 20,
                            fontWeight: FontWeight.w900)),
                    const SizedBox(height: 4),
                    Text(
                      tr('Tu as $kLivesBase vies par partie + $bonus achetée(s) = ${kLivesBase + bonus}. '
                          'Les vies achetées sont à toi pour toujours et s\'ajoutent aux $kLivesBase vies de départ de chaque partie.',
                          'You get $kLivesBase lives per game + $bonus bought = ${kLivesBase + bonus}. '
                          'Bought lives are yours forever and add to the $kLivesBase starting lives of every game.'),
                      style: const TextStyle(color: Colors.white70, fontSize: 13),
                    ),
                    const SizedBox(height: 10),
                    _lifePack(1, 50, bonus),
                    _lifePack(3, 100, bonus),
                    _lifePack(5, 150, bonus),
                    const SizedBox(height: 14),
                    Text(tr('🎲 Dés personnalisés', '🎲 Custom dice'),
                        style: const TextStyle(
                            color: Color(0xFFFFE082),
                            fontSize: 20,
                            fontWeight: FontWeight.w900)),
                    const SizedBox(height: 4),
                    Text(
                      tr('$kDicePrice FCFA le dé, à toi pour toujours. Tes adversaires voient ton dé pendant la partie.',
                          '$kDicePrice FCFA per die, yours forever. Your opponents see your die during the game.'),
                      style: const TextStyle(color: Colors.white70, fontSize: 13),
                    ),
                    const SizedBox(height: 10),
                    if (owned.isNotEmpty && cur.isNotEmpty)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: _busy
                              ? null
                              : () => _run(() => Wallet.setDice(''),
                                  tr('Dé normal rétabli.', 'Default die restored.')),
                          child: Text(tr('Revenir au dé normal', 'Back to default die')),
                        ),
                      ),
                    GridView.count(
                      crossAxisCount: 2,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      childAspectRatio: 1.05,
                      children: [
                        for (final s in kDiceSkins)
                          _diceCard(s, owned.contains(s.id), cur == s.id),
                      ],
                    ),
                    const SizedBox(height: 24),
                  ],
                );
              },
            ),
    );
  }
}
