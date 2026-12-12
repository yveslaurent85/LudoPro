import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart' hide Text;

import 'accounts.dart';
import 'lang.dart';

/// Choix du compte pour payer une mise : compte principal (argent réel) ou
/// compte bonus. Renvoie `false` (principal), `true` (bonus) ou `null` (annulé).
/// Si le bonus ne couvre pas la mise, aucune question n'est posée (principal).
Future<bool?> pickStakeSource(BuildContext context, int stake) async {
  final uid = FirebaseAuth.instance.currentUser?.uid;
  if (uid == null || stake <= 0) return false;
  int bonus = 0;
  int main = 0;
  try {
    final s = await FirebaseFirestore.instance.collection('users').doc(uid).get();
    final b = s.data()?['bonus'];
    final m = s.data()?['balance'];
    bonus = b is num ? b.toInt() : 0;
    main = m is num ? m.toInt() : 0;
  } catch (_) {
    return false;
  }
  if (bonus < stake) return false;
  if (!context.mounted) return null;
  final r = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: const Color(0xFF14267A),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tr('Payer la mise de ${Wallet.format(stake)} avec :',
                  'Pay the ${Wallet.format(stake)} stake with:'),
              style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 12),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF22B14C),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              onPressed: main >= stake ? () => Navigator.of(ctx).pop(false) : null,
              child: Text(tr('💰 Compte principal · ${Wallet.format(main)}',
                  '💰 Main account · ${Wallet.format(main)}')),
            ),
            const SizedBox(height: 10),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFFFC21A),
                foregroundColor: const Color(0xFF1A1200),
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(tr('🎁 Compte bonus · ${Wallet.format(bonus)}',
                  '🎁 Bonus account · ${Wallet.format(bonus)}')),
            ),
            const SizedBox(height: 8),
            Text(
              tr('Mise bonus : si tu gagnes, seul le gain net (gain − mise) est versé sur ton compte principal. Si tu perds, la mise bonus est perdue.',
                  'Bonus stake: if you win, only the net win (win − stake) goes to your main account. If you lose, the bonus stake is lost.'),
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ],
        ),
      ),
    ),
  );
  if (r == true) Wallet.armBonus();
  return r;
}
