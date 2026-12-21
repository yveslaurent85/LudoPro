import 'package:flutter/material.dart';

final Expando<String> _followed = Expando<String>();

/// Spectateur : quand la partie regardée est finie et que les joueurs ont relancé
/// (champ `nextGame`), ouvre automatiquement la nouvelle partie à la place de l'ancienne.
/// À appeler depuis le `builder` du StreamBuilder de la salle (sans danger si rappelé).
void spectatorFollow(BuildContext context, Object? next, Widget Function() openNew) {
  if (next is! String || next.isEmpty) return;
  if (_followed[context] == next) return;
  _followed[context] = next;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!context.mounted) return;
    try {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => openNew()),
      );
    } catch (_) {}
  });
}
