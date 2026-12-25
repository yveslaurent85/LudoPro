import 'dart:convert';

import 'package:url_launcher/url_launcher.dart';

import 'thermal_print.dart';

/// Tickets PRESTIGE ROULETTE pour les caissières (imprimante thermique Bluetooth 58 mm via RawBT,
/// comme les tickets des courses).
class CashierTickets {
  /// Tickets émis pendant cette session (pour contrôler les gains sans ressaisir). Perdus à la fermeture de l'appli.
  static final List<Map<String, dynamic>> items = <Map<String, dynamic>>[];
}

class RouletteTickets {
  static String label(String k) {
    final p = k.split(':');
    final a = p.length > 1 ? p[1] : '';
    switch (p[0]) {
      case 'n':
        return 'Plein $a';
      case 's':
        return 'Cheval ${a.replaceAll(',', '-')}';
      case 'st':
        return 'Transversale L$a';
      case 'c':
        return 'Carre $a';
      case 'sx':
        return 'Sixain L$a';
      case 'sec':
        return 'Secteur ${'ABCDEF'[(int.tryParse(a) ?? 1) - 1]}';
      case 'dz':
        return 'Douzaine $a';
      case 'col':
        return 'Colonne $a';
      case 'red':
        return 'Rouge';
      case 'black':
        return 'Noir';
      case 'odd':
        return 'Impair';
      case 'even':
        return 'Pair';
      case 'low':
        return 'Manque 1-18';
      case 'high':
        return 'Passe 19-36';
    }
    return k;
  }

  static String _two(int n) => n.toString().padLeft(2, '0');
  static String _date(int ms) {
    final at = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${_two(at.day)}/${_two(at.month)}/${at.year} ${_two(at.hour)}:${_two(at.minute)}';
  }

  static List<int> _head(List<int> b, String sub) {
    void raw(List<int> x) => b.addAll(x);
    void line(String s) {
      b.addAll(ThermalPrint.ascii(s).codeUnits);
      b.add(10);
    }

    raw([0x1B, 0x40]);
    raw([0x1B, 0x74, 0x00]);
    raw([0x1B, 0x61, 1]);
    raw([0x1B, 0x45, 1]);
    raw([0x1D, 0x21, 0x11]);
    line('KATIKA');
    raw([0x1D, 0x21, 0x00]);
    line('PRESTIGE ROULETTE');
    line(sub);
    raw([0x1B, 0x45, 0]);
    line('-' * ThermalPrint.width);
    raw([0x1B, 0x61, 0]);
    return b;
  }

  static List<int> _tail(List<int> b, {bool copy = false}) {
    void line(String s) {
      b.addAll(ThermalPrint.ascii(s).codeUnits);
      b.add(10);
    }

    b.addAll([0x1B, 0x61, 1]);
    if (copy) {
      b.addAll([0x1B, 0x45, 1]);
      line('*** DUPLICATA ***');
      b.addAll([0x1B, 0x45, 0]);
    }
    line('Jeu reserve aux 18 ans et plus.');
    line('Jouez avec moderation.');
    b.addAll([0x0A, 0x0A, 0x0A, 0x0A, 0x1D, 0x56, 0x00]);
    return b;
  }

  /// Ticket de mise client.
  static List<int> buildBet(Map<String, dynamic> t, {bool copy = false}) {
    final b = <int>[];
    _head(b, 'TICKET DE MISE');
    void line(String s) {
      b.addAll(ThermalPrint.ascii(s).codeUnits);
      b.add(10);
    }

    final at = (t['at'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch;
    line(ThermalPrint.row('Ticket', '${t['ref']}'));
    line(ThermalPrint.row('Manche', '#${t['no']}'));
    line(ThermalPrint.row('Date', _date(at)));
    line(ThermalPrint.row('Caissiere', '${t['by'] ?? ''}'));
    line('-' * ThermalPrint.width);
    for (final x in (t['bets'] as List? ?? const [])) {
      final m = x as Map;
      line(ThermalPrint.row(label('${m['k']}'), '${m['stake']}'));
    }
    line('-' * ThermalPrint.width);
    b.addAll([0x1B, 0x45, 1]);
    line(ThermalPrint.row('MISE TOTALE', '${t['total']} FCFA'));
    b.addAll([0x1B, 0x45, 0]);
    line('-' * ThermalPrint.width);
    b.addAll([0x1B, 0x61, 1]);
    line('Gain paye sur presentation de');
    line('ce ticket apres le tirage.');
    line('Conservez-le.');
    return _tail(b, copy: copy);
  }

  /// Ticket de gain / résultat d'un ticket contrôlé.
  static List<int> buildPay(Map<String, dynamic> t, int result, int payout, {bool copy = false}) {
    final b = <int>[];
    _head(b, 'RESULTAT DU TICKET');
    void line(String s) {
      b.addAll(ThermalPrint.ascii(s).codeUnits);
      b.add(10);
    }

    line(ThermalPrint.row('Ticket', '${t['ref']}'));
    line(ThermalPrint.row('Manche', '#${t['no']}'));
    line(ThermalPrint.row('Mise', '${t['total']} FCFA'));
    line('-' * ThermalPrint.width);
    b.addAll([0x1B, 0x61, 1, 0x1B, 0x45, 1, 0x1D, 0x21, 0x11]);
    line('NUMERO $result');
    b.addAll([0x1D, 0x21, 0x00]);
    line(payout > 0 ? 'GAGNANT' : 'PERDU');
    if (payout > 0) line('$payout FCFA');
    b.addAll([0x1B, 0x45, 0, 0x1B, 0x61, 0]);
    return _tail(b, copy: copy);
  }

  /// Derniers numéros sortis.
  static List<int> buildResults(List<Map<String, dynamic>> rows) {
    final b = <int>[];
    _head(b, 'DERNIERS RESULTATS');
    void line(String s) {
      b.addAll(ThermalPrint.ascii(s).codeUnits);
      b.add(10);
    }

    line(ThermalPrint.row('Imprime le', _date(DateTime.now().millisecondsSinceEpoch)));
    line('-' * ThermalPrint.width);
    const red = {1, 3, 5, 7, 9, 12, 14, 16, 18, 19, 21, 23, 25, 27, 30, 32, 34, 36};
    for (final r in rows) {
      final n = (r['n'] as num).toInt();
      final c = n == 0 ? 'Zero' : (red.contains(n) ? 'Rouge' : 'Noir');
      final pi = n == 0 ? '' : (n % 2 == 0 ? 'Pair' : 'Impair');
      line(ThermalPrint.row('#${r['no']}  N.$n', '$c $pi'.trim()));
    }
    return _tail(b);
  }

  static Future<bool> send(List<int> bytes) async {
    final uri = Uri.parse('rawbt:base64,${base64.encode(bytes)}');
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }

  static Future<bool> printBet(Map<String, dynamic> t, {bool copy = false}) => send(buildBet(t, copy: copy));
  static Future<bool> printPay(Map<String, dynamic> t, int result, int payout, {bool copy = false}) =>
      send(buildPay(t, result, payout, copy: copy));
  static Future<bool> printResults(List<Map<String, dynamic>> rows) => send(buildResults(rows));
}
