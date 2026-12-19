import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart' hide Text;

import 'lang.dart';

/// Gros bouton « Créer une partie » des salons en ligne : il ouvre les options de création.
Widget lobbyCreateButton(VoidCallback onTap, {String? label}) {
  return Padding(
    padding: const EdgeInsets.only(top: 6, bottom: 8),
    child: SizedBox(
      height: 54,
      child: ElevatedButton.icon(
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF22B14C),
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
        onPressed: onTap,
        icon: const Icon(Icons.add_circle_outline),
        label: Text(
          label ?? tr('Créer une partie', 'Create a game'),
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
        ),
      ),
    ),
  );
}

/// Retour des options de création vers la liste des parties.
Widget lobbyBackButton(VoidCallback onTap) {
  return Row(children: [
    TextButton.icon(
      onPressed: onTap,
      icon: const Icon(Icons.arrow_back, color: Colors.white70, size: 18),
      label: Text(
        tr('Retour aux parties', 'Back to games'),
        style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700),
      ),
    ),
    const Spacer(),
    Builder(
      builder: (context) => _homeBtn(context),
    ),
  ]);
}

/// Bouton « Accueil » : revient à l'écran d'accueil de l'appli.
Widget _homeBtn(BuildContext context) {
  return TextButton.icon(
    onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst),
    icon: const Icon(Icons.home_rounded, color: Colors.white, size: 20),
    label: Text(
      tr('Accueil', 'Home'),
      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
    ),
  );
}

/// Titre d'une rubrique du salon (« Parties ouvertes », « Parties en cours »).
Widget lobbySectionTitle(String s) {
  return Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 6),
    child: Text(
      s,
      style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900),
    ),
  );
}

/// Bandeau du salon (identique pour tous les jeux) : nom du jeu, « En direct (n) »
/// et « Plus » (rejoindre avec un code, règles).
Widget lobbyHeader(
  BuildContext context, {
  required String emoji,
  required String title,
  Stream<QuerySnapshot<Map<String, dynamic>>>? live,
  TextEditingController? codeCtrl,
  VoidCallback? onJoinCode,
  VoidCallback? onRules,
}) {
  Widget chip(int n) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: n > 0 ? const Color(0xFFDC2626) : Colors.white12,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.sensors, color: Colors.white, size: 15),
          const SizedBox(width: 5),
          Text(tr('En direct ($n)', 'Live ($n)'),
              style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
        ]),
      );
  return Container(
    margin: const EdgeInsets.only(top: 6, bottom: 6),
    padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
    decoration: BoxDecoration(
      color: Colors.white.withOpacity(0.10),
      borderRadius: BorderRadius.circular(14),
      border: const Border(left: BorderSide(color: Color(0xFFFFC21A), width: 4)),
    ),
    child: Row(children: [
      IconButton(
        tooltip: tr('Accueil', 'Home'),
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
        onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst),
        icon: const Icon(Icons.home_rounded, color: Colors.white, size: 24),
      ),
      Text(emoji, style: const TextStyle(fontSize: 22)),
      const SizedBox(width: 8),
      Expanded(
        child: Text(title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
      ),
      if (live != null)
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: live,
          builder: (c, s) => chip(s.data?.docs.length ?? 0),
        ),
      const SizedBox(width: 8),
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          foregroundColor: Colors.white,
          side: const BorderSide(color: Colors.white54),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          minimumSize: const Size(0, 34),
        ),
        onPressed: () => _showLobbyMore(context, codeCtrl: codeCtrl, onJoinCode: onJoinCode, onRules: onRules),
        icon: const Icon(Icons.more_horiz, size: 18),
        label: Text(tr('Plus', 'More'), style: const TextStyle(fontWeight: FontWeight.w800)),
      ),
    ]),
  );
}

Future<void> _showLobbyMore(
  BuildContext context, {
  TextEditingController? codeCtrl,
  VoidCallback? onJoinCode,
  VoidCallback? onRules,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xFF14213D),
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (sheetCtx) => Padding(
      padding: EdgeInsets.fromLTRB(18, 18, 18, 18 + MediaQuery.of(sheetCtx).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (codeCtrl != null && onJoinCode != null) ...[
            Text(tr('Rejoindre avec un code', 'Join with a code'),
                style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900)),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: codeCtrl,
                  textCapitalization: TextCapitalization.characters,
                  maxLength: 6,
                  style: const TextStyle(color: Colors.white, fontSize: 18, letterSpacing: 4),
                  cursorColor: const Color(0xFFFFC21A),
                  decoration: InputDecoration(
                    counterText: '',
                    hintText: 'CODE',
                    hintStyle: const TextStyle(color: Colors.white38),
                    filled: true,
                    fillColor: Colors.white.withOpacity(0.12),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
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
                  onPressed: () {
                    Navigator.of(sheetCtx).pop();
                    onJoinCode();
                  },
                  child: Text(tr('Rejoindre', 'Join')),
                ),
              ),
            ]),
          ],
          if (onRules != null) ...[
            const SizedBox(height: 14),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: Colors.white38),
                minimumSize: const Size(double.infinity, 46),
              ),
              onPressed: () {
                Navigator.of(sheetCtx).pop();
                onRules();
              },
              icon: const Icon(Icons.menu_book_outlined),
              label: Text(tr('Règles du jeu', 'Game rules')),
            ),
          ],
        ],
      ),
    ),
  );
}
