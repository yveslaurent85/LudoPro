import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// Un joueur ne peut avoir qu'une seule salle d'attente ouverte par jeu.
/// Renvoie true si j'ai déjà une salle en attente dans [collection].
Future<bool> hasOpenRoom(String collection) async {
  final uid = FirebaseAuth.instance.currentUser?.uid;
  if (uid == null) return false;
  try {
    final q = await FirebaseFirestore.instance
        .collection(collection)
        .where('hostUid', isEqualTo: uid)
        .where('status', isEqualTo: 'waiting')
        .limit(1)
        .get();
    return q.docs.isNotEmpty;
  } catch (_) {
    return false; // en cas d'erreur réseau, on ne bloque pas
  }
}
