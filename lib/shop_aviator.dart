import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';

import 'accounts.dart';
import 'flight.dart';
import 'lang.dart';

/// AVIATOR EN SALLE (shop) — côté caissière : activer le shop, voir le code de la salle, recharger / retirer
/// chaque place (A à D) depuis son propre solde, donner un PIN à chaque joueur et ouvrir l'écran de la salle.
const String kShopLinkBase = 'https://katikagames.com/jouer/?salle=';
const String kShopBoardLinkBase = 'https://katikagames.com/jouer/?salleaviator=';
const Color _g1 = Color(0xFFFFC21A);
const Color _bg = Color(0xFF07070A);
const Color _pn = Color(0xFF15151B);
const Color _ok = Color(0xFF2EBD6B);
const Color _ko = Color(0xFFE5484D);

String _fc(int n) {
  final s = n.abs().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(' ');
    b.write(s[i]);
  }
  return '${n < 0 ? '-' : ''}$b FCFA';
}

int _n(dynamic v) => v is num ? v.toInt() : 0;

class ShopPage extends StatefulWidget {
  const ShopPage({super.key});
  @override
  State<ShopPage> createState() => _ShopPageState();
}

class _ShopPageState extends State<ShopPage> {
  Map<String, dynamic>? _s;
  String? _err;
  bool _busy = false;
  final Set<String> _showPin = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Wallet.shopState();
      if (mounted) setState(() {
        _s = r;
        _err = null;
      });
    } catch (e) {
      if (mounted) setState(() => _err = Wallet.errorText(e));
    }
  }

  Future<void> _run(Future<Map<String, dynamic>> Function() f) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final r = await f();
      if (mounted) setState(() => _s = r);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(Wallet.errorText(e))));
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _amount(String seat, bool credit) async {
    final c = TextEditingController();
    final v = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _pn,
        title: Text(credit ? tr('Recharger la place $seat', 'Top up seat $seat') : tr('Retirer de la place $seat', 'Withdraw from seat $seat'),
            style: const TextStyle(color: Colors.white)),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(
              credit
                  ? tr('Le montant est pris sur ton solde.', 'The amount is taken from your balance.')
                  : tr('Le montant est remis sur ton solde : donne l\'argent au joueur.', 'The amount goes back to your balance: hand the cash to the player.'),
              style: const TextStyle(color: Colors.white70, fontSize: 12)),
          const SizedBox(height: 8),
          TextField(
            controller: c,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
            decoration: const InputDecoration(hintText: 'FCFA', hintStyle: TextStyle(color: Colors.white38)),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Annuler', 'Cancel'))),
          TextButton(
              onPressed: () => Navigator.pop(ctx, int.tryParse(c.text) ?? 0),
              child: Text(tr('Valider', 'Confirm'), style: const TextStyle(color: _g1, fontWeight: FontWeight.w900))),
        ],
      ),
    );
    if (v == null || v <= 0) return;
    await _run(() => credit ? Wallet.shopSeatCredit(seat, v) : Wallet.shopSeatWithdraw(seat, v));
  }

  Future<void> _toggle(bool on) async {
    if (!on) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: _pn,
          title: Text(tr('Désactiver le shop ?', 'Turn the shop off?'), style: const TextStyle(color: Colors.white)),
          content: Text(
              tr('Les joueurs ne pourront plus se connecter. C\'est refusé tant qu\'une place a du solde : fais d\'abord les retraits.',
                  'Players will be locked out. Refused while a seat still has money: withdraw first.'),
              style: const TextStyle(color: Colors.white70)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Non', 'No'))),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Désactiver', 'Turn off'))),
          ],
        ),
      );
      if (ok != true) return;
    }
    await _run(() => Wallet.shopActivate(on));
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        foregroundColor: Colors.white,
        title: Text(tr('Aviator en salle', 'Aviator in shop'), style: const TextStyle(color: _g1, fontWeight: FontWeight.w900)),
        actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh))],
      ),
      body: s == null
          ? Center(
              child: _err != null
                  ? Column(mainAxisSize: MainAxisSize.min, children: [
                      Padding(padding: const EdgeInsets.all(24), child: Text(_err!, style: const TextStyle(color: Colors.white))),
                      TextButton(onPressed: _load, child: Text(tr('Réessayer', 'Retry'))),
                    ])
                  : const CircularProgressIndicator(color: _g1))
          : ListView(padding: const EdgeInsets.all(14), children: [
              _head(s),
              const SizedBox(height: 12),
              if (s['active'] == true) ..._active(s),
            ]),
    );
  }

  Widget _head(Map<String, dynamic> s) {
    final on = s['active'] == true;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: _pn, borderRadius: BorderRadius.circular(14), border: Border.all(color: on ? _ok : Colors.white12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(tr('Mon solde : ${_fc(_n(s['balance']))}', 'My balance: ${_fc(_n(s['balance']))}'),
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 15)),
          ),
          Switch(value: on, activeColor: _ok, onChanged: _busy ? null : _toggle),
        ]),
        Text(
            on
                ? tr('Shop ACTIVÉ : 4 places A à D. Tu recharges et retires l\'argent de chaque joueur depuis ton solde.',
                    'Shop ON: 4 seats A to D. You top up and pay out each player from your balance.')
                : tr('Active le shop pour ouvrir 4 places de jeu Aviator dans ta salle.', 'Turn the shop on to open 4 Aviator seats in your venue.'),
            style: const TextStyle(color: Colors.white60, fontSize: 12)),
      ]),
    );
  }

  List<Widget> _active(Map<String, dynamic> s) {
    final code = '${s['code']}';
    final link = '$kShopLinkBase$code';
    final seats = [for (final x in (s['seats'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
    final log = (s['log'] as List? ?? const []);
    final days = (s['days'] as List? ?? const []);
    return [
      SizedBox(
        height: 54,
        child: ElevatedButton.icon(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(settings: const RouteSettings(name: 'salle-board'), builder: (_) => const FlightPage(board: true))),
          icon: const Icon(Icons.tv),
          label: Text(tr('OUVRIR L\'ÉCRAN DE LA SALLE', 'OPEN THE SHOP SCREEN'), style: const TextStyle(fontWeight: FontWeight.w900)),
          style: ElevatedButton.styleFrom(backgroundColor: _g1, foregroundColor: Colors.black, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        ),
      ),
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.all(12),
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(color: _pn, borderRadius: BorderRadius.circular(14), border: Border.all(color: _g1)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('Lien de l\'écran de la salle', 'Shop screen link'), style: const TextStyle(color: _g1, fontWeight: FontWeight.w900)),
          const SizedBox(height: 2),
          Text(tr('À ouvrir sur l\'écran de la salle (télé, tablette, ordinateur) : il affiche les 4 tableaux A–D. Ta caisse reste sur ton appareil.',
              'Open it on the venue screen (TV, tablet, computer): it shows the 4 boards A–D. Your till stays on your device.'),
              style: const TextStyle(color: Colors.white60, fontSize: 11)),
          const SizedBox(height: 6),
          if ('${s['board'] ?? ''}'.isEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: ElevatedButton(
                onPressed: _busy ? null : () async {
                  await _run(() async {
                    await Wallet.shopBoardCode();
                    return Wallet.shopState();
                  });
                },
                style: ElevatedButton.styleFrom(backgroundColor: _g1, foregroundColor: Colors.black),
                child: Text(tr('Créer le lien', 'Create link'), style: const TextStyle(fontWeight: FontWeight.w900)),
              ),
            )
          else ...[
            SelectableText('$kShopBoardLinkBase${s['board']}', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
            Row(children: [
              TextButton.icon(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: '$kShopBoardLinkBase${s['board']}'));
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Lien copié', 'Link copied'))));
                },
                icon: const Icon(Icons.link, color: Colors.white70),
                label: Text(tr('Copier', 'Copy'), style: const TextStyle(color: Colors.white70)),
              ),
              TextButton.icon(
                onPressed: _busy ? null : () => _run(() async {
                  await Wallet.shopBoardCode(renew: true);
                  return Wallet.shopState();
                }),
                icon: const Icon(Icons.autorenew, color: Colors.white70),
                label: Text(tr('Nouveau lien', 'New link'), style: const TextStyle(color: Colors.white70)),
              ),
            ]),
            Text(tr('Un nouveau lien désactive l\'ancien : fais-le si le lien a été partagé par erreur.',
                'A new link disables the old one: do it if the link was shared by mistake.'),
                style: const TextStyle(color: Colors.white38, fontSize: 11)),
          ],
        ]),
      ),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: _pn, borderRadius: BorderRadius.circular(14)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('Code de la salle', 'Shop code'), style: const TextStyle(color: Colors.white60, fontSize: 11)),
          Row(children: [
            Expanded(child: Text(code, style: const TextStyle(color: _g1, fontSize: 26, fontWeight: FontWeight.w900, letterSpacing: 4))),
            TextButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: link));
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Lien copié', 'Link copied'))));
              },
              icon: const Icon(Icons.link, color: Colors.white70),
              label: Text(tr('Copier le lien', 'Copy link'), style: const TextStyle(color: Colors.white70)),
            ),
          ]),
          Text(tr('Un joueur peut aussi jouer depuis son téléphone : lien ci-dessus + sa lettre + son PIN.',
              'A player can also play from a phone: link above + seat letter + PIN.'),
              style: const TextStyle(color: Colors.white38, fontSize: 11)),
        ]),
      ),
      const SizedBox(height: 10),
      for (final p in seats) _seat(p),
      const SizedBox(height: 10),
      Text(tr('Comptabilité par jour et par place', 'Accounting by day and seat'), style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w800)),
      const SizedBox(height: 4),
      Text(tr('Net = recharges − retraits : ce que la salle garde sur la journée (hors gains et pertes en cours de jeu).',
          'Net = top-ups − withdrawals: what the venue keeps that day (excluding wins and losses still on seats).'),
          style: const TextStyle(color: Colors.white38, fontSize: 11)),
      const SizedBox(height: 6),
      if (days.isEmpty) Text(tr('Aucune opération.', 'No operations.'), style: const TextStyle(color: Colors.white38)),
      for (final d in days) _day(Map<String, dynamic>.from(d as Map)),
      const SizedBox(height: 10),
      Text(tr('Dernières opérations', 'Latest operations'), style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w800)),
      const SizedBox(height: 4),
      if (log.isEmpty) Text(tr('Aucune.', 'None.'), style: const TextStyle(color: Colors.white38)),
      for (final l in log)
        Builder(builder: (c) {
          final m = l as Map;
          final cr = m['kind'] == 'credit';
          final d = DateTime.fromMillisecondsSinceEpoch(_n(m['at']));
          final hh = '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Text('$hh · ${tr('Place', 'Seat')} ${m['seat']} · ${cr ? tr('Recharge', 'Top-up') : tr('Retrait', 'Withdrawal')} ${_fc(_n(m['amount']))}',
                style: TextStyle(color: cr ? _ok : _ko, fontSize: 12, fontWeight: FontWeight.w700)),
          );
        }),
    ];
  }

  Widget _day(Map<String, dynamic> d) {
    final parts = '${d['day']}'.split('-');
    final label = parts.length == 3 ? '${parts[2]}/${parts[1]}/${parts[0]}' : '${d['day']}';
    final seats = Map<String, dynamic>.from((d['seats'] as Map?) ?? const {});
    final net = _n(d['credit']) - _n(d['withdraw']);
    Widget cell(String t, {bool head = false, Color c = Colors.white70}) => Expanded(
          child: Text(t, textAlign: TextAlign.right, maxLines: 1, style: TextStyle(color: head ? Colors.white38 : c, fontSize: 11, fontWeight: head ? FontWeight.w700 : FontWeight.w800)),
        );
    Widget row(String a, int cr, int wd, {bool bold = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [
            SizedBox(width: 44, child: Text(a, style: TextStyle(color: bold ? _g1 : Colors.white, fontWeight: FontWeight.w900, fontSize: 12))),
            cell('$cr', c: _ok),
            cell('$wd', c: _ko),
            cell('${cr - wd}', c: cr - wd >= 0 ? _g1 : _ko),
          ]),
        );
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: _pn, borderRadius: BorderRadius.circular(12)),
      child: Column(children: [
        Row(children: [
          Expanded(child: Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900))),
          Text('Net ${_fc(net)}', style: TextStyle(color: net >= 0 ? _g1 : _ko, fontWeight: FontWeight.w900, fontSize: 13)),
        ]),
        const SizedBox(height: 4),
        Row(children: [
          const SizedBox(width: 44),
          cell(tr('Recharges', 'Top-ups'), head: true),
          cell(tr('Retraits', 'Withdrawals'), head: true),
          cell('Net', head: true),
        ]),
        for (final k in const ['A', 'B', 'C', 'D'])
          if (seats[k] != null) row(k, _n((seats[k] as Map)['credit']), _n((seats[k] as Map)['withdraw'])),
        const Divider(color: Colors.white12, height: 8),
        row('TOTAL', _n(d['credit']), _n(d['withdraw']), bold: true),
      ]),
    );
  }

  Widget _seat(Map<String, dynamic> p) {
    final seat = '${p['seat']}';
    final show = _showPin.contains(seat);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: _pn, borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(color: _g1, borderRadius: BorderRadius.circular(8)),
            child: Text(seat, style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w900, fontSize: 18)),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(_fc(_n(p['balance'])), style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900))),
          GestureDetector(
            onTap: () => setState(() => show ? _showPin.remove(seat) : _showPin.add(seat)),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(8)),
              child: Text('PIN ${show ? p['pin'] : '••••'}', style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w800)),
            ),
          ),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: _b(tr('Recharger', 'Top up'), _ok, () => _amount(seat, true))),
          const SizedBox(width: 6),
          Expanded(child: _b(tr('Retirer', 'Withdraw'), _ko, () => _amount(seat, false))),
          const SizedBox(width: 6),
          Expanded(child: _b(tr('Nouveau PIN', 'New PIN'), Colors.white24, () => _run(() => Wallet.shopSeatPin(seat)))),
        ]),
      ]),
    );
  }

  Widget _b(String t, Color c, VoidCallback f) => SizedBox(
        height: 40,
        child: ElevatedButton(
          onPressed: _busy ? null : f,
          style: ElevatedButton.styleFrom(backgroundColor: c, foregroundColor: c == Colors.white24 ? Colors.white : Colors.black, padding: const EdgeInsets.symmetric(horizontal: 2), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
          child: Text(t, maxLines: 1, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12)),
        ),
      );
}

/// Joueur d'une place (lien ?salle=CODE) : code de la salle, lettre de la place et PIN donné par la caissière.
class ShopSeatEntry extends StatefulWidget {
  const ShopSeatEntry({super.key, this.code = ''});
  final String code;
  @override
  State<ShopSeatEntry> createState() => _ShopSeatEntryState();
}

class _ShopSeatEntryState extends State<ShopSeatEntry> {
  late final TextEditingController _code = TextEditingController(text: widget.code);
  final TextEditingController _pin = TextEditingController();
  String _seat = 'A';
  bool _busy = false;
  String? _err;

  Future<void> _go() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _err = null;
    });
    try {
      final r = await Wallet.shopSeatLogin(_code.text.trim(), _seat, _pin.text.trim());
      SeatSession.current = <String, dynamic>{'code': '${r['code']}', 'seat': _seat, 'token': '${r['token']}'};
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const FlightPage()));
      // Retour : on ferme la session de la place.
      try {
        await Wallet.shopSeatLogoutNow();
      } catch (_) {}
      SeatSession.current = null;
    } catch (e) {
      if (mounted) setState(() => _err = Wallet.errorText(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    InputDecoration dec(String h) => InputDecoration(
        hintText: h, hintStyle: const TextStyle(color: Colors.white38), filled: true, fillColor: Colors.black,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none));
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(backgroundColor: _bg, foregroundColor: Colors.white, title: Text('Aviator Prestige', style: const TextStyle(color: _g1, fontWeight: FontWeight.w900))),
      body: ListView(padding: const EdgeInsets.all(18), children: [
        Text(tr('Connexion à ta place', 'Sign in to your seat'), style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
        const SizedBox(height: 4),
        Text(tr('Le code de la salle et ton PIN te sont donnés par la caissière.', 'The shop code and your PIN come from the cashier.'),
            style: const TextStyle(color: Colors.white60, fontSize: 12)),
        const SizedBox(height: 14),
        TextField(controller: _code, keyboardType: TextInputType.number, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800), decoration: dec(tr('Code de la salle', 'Shop code'))),
        const SizedBox(height: 10),
        Row(children: [
          for (final k in const ['A', 'B', 'C', 'D'])
            Expanded(
              child: GestureDetector(
                onTap: () => setState(() => _seat = k),
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: _seat == k ? _g1 : _pn, borderRadius: BorderRadius.circular(10)),
                  child: Text(k, style: TextStyle(color: _seat == k ? Colors.black : Colors.white70, fontWeight: FontWeight.w900, fontSize: 18)),
                ),
              ),
            ),
        ]),
        const SizedBox(height: 10),
        TextField(
            controller: _pin,
            obscureText: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
            decoration: dec('PIN')),
        if (_err != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_err!, style: const TextStyle(color: _ko, fontWeight: FontWeight.w700))),
        const SizedBox(height: 14),
        SizedBox(
          height: 52,
          child: ElevatedButton(
            onPressed: _busy ? null : _go,
            style: ElevatedButton.styleFrom(backgroundColor: _g1, foregroundColor: Colors.black, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
            child: Text(tr('JOUER', 'PLAY'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
          ),
        ),
        const SizedBox(height: 14),
        Text(tr('Jeu d\'argent réservé aux majeurs (18 ans et plus). Recharges et retraits : uniquement auprès de la caissière.',
            'Gambling for adults (18+). Top-ups and withdrawals only with the cashier.'),
            style: const TextStyle(color: Colors.white38, fontSize: 11)),
      ]),
    );
  }
}

/// Écran de la salle ouvert par le lien donné par la caisse (?salleaviator=CODE) : sans connexion.
class ShopBoardEntry extends StatefulWidget {
  const ShopBoardEntry({super.key, required this.code});
  final String code;
  @override
  State<ShopBoardEntry> createState() => _ShopBoardEntryState();
}

class _ShopBoardEntryState extends State<ShopBoardEntry> {
  @override
  void initState() {
    super.initState();
    BoardSession.code = widget.code;
  }

  @override
  void dispose() {
    BoardSession.code = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const FlightPage(board: true);
}
