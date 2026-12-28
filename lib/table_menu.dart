import 'dart:convert';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import 'accounts.dart';
import 'lang.dart';

/// Menu personnel d'un joueur assis à la table (Ludo présentiel) : solde, recharger, retirer, transférer,
/// historique. Il agit sur le compte du joueur connecté à cette place (jeton de sa connexion).
const Color _gold = Color(0xFFFFC21A);
const Color _card = Color(0xFF14267A);

/// Appel au serveur avec le jeton du joueur de la place (et non celui du compte principal).
Future<Map<String, dynamic>> _seatCall(String name, Map<String, dynamic> body, String? token) async {
  if (token == null || token.isEmpty) throw WalletException(tr('Reconnecte-toi à ta place.', 'Sign in again at your seat.'));
  final http.Response res;
  try {
    res = await http
        .post(Uri.parse('$kWorkerUrl/$name'),
            headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'}, body: jsonEncode(body))
        .timeout(const Duration(seconds: 25));
  } catch (_) {
    throw WalletException(tr('Pas de connexion. Réessaie.', 'No connection. Try again.'));
  }
  Map<String, dynamic> j = {};
  try {
    j = Map<String, dynamic>.from(jsonDecode(res.body) as Map);
  } catch (_) {}
  if (res.statusCode == 401) {
    throw WalletException(tr('Session de la place expirée : déconnecte-toi puis reconnecte-toi.', 'Seat session expired: sign out and sign in again.'));
  }
  if (res.statusCode != 200) {
    throw WalletException((j['error'] as String?) ?? tr('Erreur du serveur (${res.statusCode}).', 'Server error (${res.statusCode}).'));
  }
  final d = j['data'];
  return d is Map ? Map<String, dynamic>.from(d) : <String, dynamic>{};
}

/// Ouvre le menu du joueur. [flip] : place du haut, le menu est retourné pour être lu par le joueur d'en face.
Future<void> showSeatMenu(
  BuildContext context, {
  required PlayerAccount acc,
  required String seatName,
  required Color color,
  required bool flip,
  required void Function(int balance) onBalance,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) {
      final w = (MediaQuery.of(ctx).size.width - 24).clamp(260.0, 440.0).toDouble();
      final body = SizedBox(width: w, child: _SeatMenu(acc: acc, seatName: seatName, color: color, onBalance: onBalance));
      return Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(12),
        child: flip ? RotatedBox(quarterTurns: 2, child: body) : body,
      );
    },
  );
}

class _SeatMenu extends StatefulWidget {
  const _SeatMenu({required this.acc, required this.seatName, required this.color, required this.onBalance});
  final PlayerAccount acc;
  final String seatName;
  final Color color;
  final void Function(int balance) onBalance;

  @override
  State<_SeatMenu> createState() => _SeatMenuState();
}

class _SeatMenuState extends State<_SeatMenu> {
  String _view = 'home';
  late int _bal = widget.acc.balance;
  bool _busy = false;
  String? _err;
  String? _ok;
  Map<String, dynamic>? _info;
  List<dynamic>? _items;
  String _op = 'orange';
  final TextEditingController _amount = TextEditingController();
  final TextEditingController _phone = TextEditingController();
  final TextEditingController _ref = TextEditingController();
  final TextEditingController _to = TextEditingController();

  @override
  void dispose() {
    _amount.dispose();
    _phone.dispose();
    _ref.dispose();
    _to.dispose();
    super.dispose();
  }

  int get _amt => int.tryParse(_amount.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;

  Future<void> _run(Future<void> Function() f) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _err = null;
      _ok = null;
    });
    try {
      await f();
    } catch (e) {
      if (mounted) setState(() => _err = Wallet.errorText(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  void _setBal(int b) {
    _bal = b;
    widget.onBalance(b);
  }

  void _go(String v) {
    setState(() {
      _view = v;
      _err = null;
      _ok = null;
      _amount.clear();
      _ref.clear();
      _to.clear();
    });
    if (v == 'deposit' || v == 'withdraw') {
      _run(() async {
        final r = await _seatCall('manualInfo', <String, dynamic>{}, widget.acc.idToken);
        if (mounted) setState(() => _info = r);
      });
    }
    if (v == 'history') {
      _run(() async {
        final r = await _seatCall('txHistory', <String, dynamic>{}, widget.acc.idToken);
        if (mounted) setState(() => _items = (r['items'] as List?) ?? const []);
      });
    }
  }

  Future<void> _sendDeposit() => _run(() async {
        if (_amt <= 0 || _phone.text.trim().isEmpty) throw WalletException(tr('Montant et numéro obligatoires.', 'Amount and number required.'));
        await _seatCall('manualDepositRequest',
            <String, dynamic>{'amount': _amt, 'phone': _phone.text.trim(), 'txRef': _ref.text.trim(), 'operator': _op}, widget.acc.idToken);
        if (mounted) setState(() => _ok = tr('Demande envoyée. Elle sera validée après vérification du paiement.', 'Request sent. It will be validated after the payment is checked.'));
      });

  Future<void> _sendWithdraw() => _run(() async {
        if (_amt <= 0 || _phone.text.trim().isEmpty) throw WalletException(tr('Montant et numéro obligatoires.', 'Amount and number required.'));
        await _seatCall('manualWithdrawRequest', <String, dynamic>{'amount': _amt, 'phone': _phone.text.trim()}, widget.acc.idToken);
        if (!mounted) return;
        setState(() {
          _setBal(_bal - _amt);
          _ok = tr('Demande de retrait envoyée : le montant est retiré de ton solde, l\'argent est envoyé après validation.',
              'Withdrawal requested: the amount left your balance, the money is sent after validation.');
        });
      });

  Future<void> _sendTransfer() => _run(() async {
        if (_amt <= 0 || _to.text.trim().length < 2) throw WalletException(tr('Destinataire et montant obligatoires.', 'Recipient and amount required.'));
        final r = await _seatCall('transfer', <String, dynamic>{'to': _to.text.trim(), 'amount': _amt}, widget.acc.idToken);
        if (!mounted) return;
        setState(() {
          final b = r['balance'];
          if (b is num) _setBal(b.toInt());
          _ok = tr('${Wallet.format(_amt)} envoyés à ${r['toName'] ?? ''}.', '${Wallet.format(_amt)} sent to ${r['toName'] ?? ''}.');
        });
      });

  InputDecoration _dec(String hint) => InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(color: Colors.white38),
        filled: true,
        fillColor: Colors.white.withOpacity(0.1),
        isDense: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
      );

  Widget _field(TextEditingController c, String hint, {bool digits = false, TextInputType? type}) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextField(
          controller: c,
          keyboardType: type ?? (digits ? TextInputType.number : TextInputType.text),
          inputFormatters: digits ? [FilteringTextInputFormatter.digitsOnly] : null,
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
          decoration: _dec(hint),
        ),
      );

  Widget _big(String label, IconData icon, VoidCallback f) => SizedBox(
        height: 52,
        child: ElevatedButton.icon(
          onPressed: _busy ? null : f,
          icon: Icon(icon),
          label: Text(label, style: const TextStyle(fontWeight: FontWeight.w900)),
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.white.withOpacity(0.14),
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
      );

  Widget _msg() => Column(children: [
        if (_err != null)
          Padding(padding: const EdgeInsets.only(top: 6), child: Text(_err!, style: const TextStyle(color: Color(0xFFFF8A80), fontWeight: FontWeight.w700))),
        if (_ok != null)
          Padding(padding: const EdgeInsets.only(top: 6), child: Text(_ok!, style: const TextStyle(color: Color(0xFF69F0AE), fontWeight: FontWeight.w700))),
      ]);

  Widget _submit(String label, VoidCallback f) => SizedBox(
        height: 48,
        child: ElevatedButton(
          onPressed: _busy ? null : f,
          style: ElevatedButton.styleFrom(backgroundColor: _gold, foregroundColor: Colors.black, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
          child: Text(_busy ? '...' : label, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
        ),
      );

  Widget _content() {
    switch (_view) {
      case 'deposit':
        final mtn = (_info?['mtn'] as Map?) ?? const {};
        final ussd = _op == 'mtn' ? '${mtn['ussd'] ?? ''}' : '${_info?['ussd'] ?? ''}';
        final code = _op == 'mtn' ? '${mtn['code'] ?? ''}' : '${_info?['code'] ?? ''}';
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            for (final o in const ['orange', 'mtn'])
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => _op = o),
                  child: Container(
                    margin: const EdgeInsets.only(right: 6, bottom: 8),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: _op == o ? _gold : Colors.white12, borderRadius: BorderRadius.circular(12)),
                    child: Text(o == 'orange' ? 'Orange Money' : 'MTN MoMo',
                        style: TextStyle(color: _op == o ? Colors.black : Colors.white, fontWeight: FontWeight.w900)),
                  ),
                ),
              ),
          ]),
          if (_info != null && code.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                tr('1) Paie au code marchand $code (USSD : $ussd).\n2) Indique ici le montant, ton numéro et la référence du SMS.',
                    '1) Pay the merchant code $code (USSD: $ussd).\n2) Enter the amount, your number and the SMS reference here.'),
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              ),
            ),
          _field(_amount, tr('Montant (FCFA)', 'Amount (FCFA)'), digits: true),
          _field(_phone, tr('Ton numéro Mobile Money', 'Your Mobile Money number'), type: TextInputType.phone),
          _field(_ref, tr('Référence de la transaction (SMS)', 'Transaction reference (SMS)')),
          _submit(tr('Envoyer la demande', 'Send request'), _sendDeposit),
          _msg(),
        ]);
      case 'withdraw':
        final mn = _info?['withdrawMin'];
        final mx = _info?['withdrawMax'];
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (mn != null && mx != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(tr('Retrait de $mn à $mx FCFA, vers le numéro enregistré sur ton compte.', 'Withdrawal from $mn to $mx FCFA, to the number registered on your account.'),
                  style: const TextStyle(color: Colors.white70, fontSize: 13)),
            ),
          _field(_amount, tr('Montant (FCFA)', 'Amount (FCFA)'), digits: true),
          _field(_phone, tr('Ton numéro Mobile Money', 'Your Mobile Money number'), type: TextInputType.phone),
          _submit(tr('Demander le retrait', 'Request withdrawal'), _sendWithdraw),
          _msg(),
        ]);
      case 'transfer':
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _field(_to, tr('Pseudo ou code promo du destinataire', 'Recipient name or promo code')),
          _field(_amount, tr('Montant (FCFA)', 'Amount (FCFA)'), digits: true),
          _submit(tr('Envoyer', 'Send'), _sendTransfer),
          _msg(),
        ]);
      case 'history':
        final items = _items;
        if (items == null) return const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator(color: _gold)));
        if (items.isEmpty) return Padding(padding: const EdgeInsets.all(12), child: Text(tr('Aucune opération.', 'No operations.'), style: const TextStyle(color: Colors.white70)));
        return ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 320),
          child: ListView(shrinkWrap: true, children: [
            for (final it in items.take(40))
              Builder(builder: (c) {
                final m = it as Map;
                final out = '${m['kind']}'.contains('withdrawal') || m['kind'] == 'transfer_out';
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(children: [
                    Expanded(
                      child: Text('${m['label']}${'${m['other']}'.isEmpty ? '' : ' · ${m['other']}'}',
                          maxLines: 2, style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700)),
                    ),
                    Text('${out ? '-' : '+'}${m['amount']}', style: TextStyle(color: out ? const Color(0xFFFF8A80) : const Color(0xFF69F0AE), fontWeight: FontWeight.w900)),
                    const SizedBox(width: 6),
                    Text('${m['status']}', style: const TextStyle(color: Colors.white54, fontSize: 11)),
                  ]),
                );
              }),
          ]),
        );
      default:
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: _big(tr('Recharger', 'Deposit'), Icons.add_card, () => _go('deposit'))),
            const SizedBox(width: 8),
            Expanded(child: _big(tr('Retirer', 'Withdraw'), Icons.payments_outlined, () => _go('withdraw'))),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: _big(tr('Transférer', 'Transfer'), Icons.swap_horiz, () => _go('transfer'))),
            const SizedBox(width: 8),
            Expanded(child: _big(tr('Historique', 'History'), Icons.receipt_long, () => _go('history'))),
          ]),
          _msg(),
        ]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final titles = {
      'deposit': tr('Recharger', 'Deposit'),
      'withdraw': tr('Retirer', 'Withdraw'),
      'transfer': tr('Transférer', 'Transfer'),
      'history': tr('Historique', 'History'),
    };
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: widget.color, width: 3),
      ),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            if (_view != 'home')
              IconButton(onPressed: () => setState(() => _view = 'home'), icon: const Icon(Icons.arrow_back, color: Colors.white), visualDensity: VisualDensity.compact),
            Expanded(
              child: Text(_view == 'home' ? '${widget.seatName} · ${widget.acc.name}' : titles[_view] ?? '',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900)),
            ),
            IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close, color: Colors.white70), visualDensity: VisualDensity.compact),
          ]),
          Row(children: [
            Expanded(child: Text('💰 ${Wallet.format(_bal)}', style: const TextStyle(color: Color(0xFFFFE082), fontSize: 20, fontWeight: FontWeight.w900))),
          ]),
          const SizedBox(height: 6),
          _content(),
        ]),
      ),
    );
  }
}
