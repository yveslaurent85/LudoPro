import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';

import 'accounts.dart';
import 'lang.dart';

/// Vrai si le profil (nom, prénom, date de naissance, téléphone) est complet.
Future<bool> isProfileDone() async {
  final uid = FirebaseAuth.instance.currentUser?.uid;
  if (uid == null) return false;
  try {
    final s = await FirebaseFirestore.instance.collection('users').doc(uid).get();
    return s.data()?['profileDone'] == true;
  } catch (_) {
    return false;
  }
}

/// Mon profil : obligatoire avant d'effectuer un retrait.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _last = TextEditingController();
  final _first = TextEditingController();
  final _phone = TextEditingController();
  DateTime? _birth;
  bool _loading = true;
  bool _saving = false;
  String? _error;
  String? _ok;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _last.dispose();
    _first.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    try {
      if (uid != null) {
        final s = await FirebaseFirestore.instance.collection('users').doc(uid).get();
        final d = s.data() ?? <String, dynamic>{};
        _last.text = '${d['profLast'] ?? ''}';
        _first.text = '${d['profFirst'] ?? ''}';
        var ph = '${d['profPhone'] ?? ''}';
        if (ph.startsWith('237') && ph.length == 12) ph = ph.substring(3);
        _phone.text = ph;
        final b = DateTime.tryParse('${d['profBirth'] ?? ''}');
        if (b != null) _birth = b;
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  String get _birthIso => _birth == null
      ? ''
      : '${_birth!.year.toString().padLeft(4, '0')}-${_birth!.month.toString().padLeft(2, '0')}-${_birth!.day.toString().padLeft(2, '0')}';

  Future<void> _pickBirth() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _birth ?? DateTime(now.year - 25, 1, 1),
      firstDate: DateTime(1920),
      lastDate: DateTime(now.year - 18, now.month, now.day),
      helpText: tr('Date de naissance', 'Date of birth'),
    );
    if (d != null) setState(() => _birth = d);
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _error = null;
      _ok = null;
    });
    if (_last.text.trim().length < 2 || _first.text.trim().length < 2) {
      setState(() => _error = tr('Renseigne ton nom et ton prénom.', 'Enter your last and first name.'));
      return;
    }
    if (_birth == null) {
      setState(() => _error = tr('Choisis ta date de naissance.', 'Pick your date of birth.'));
      return;
    }
    final ph = _phone.text.replaceAll(RegExp(r'\D'), '');
    if (!RegExp(r'^(237)?6\d{8}$').hasMatch(ph)) {
      setState(() => _error = tr('Numéro de téléphone invalide (ex : 690000000).', 'Invalid phone number (e.g. 690000000).'));
      return;
    }
    setState(() => _saving = true);
    try {
      await Wallet.profileSave(
        lastName: _last.text,
        firstName: _first.text,
        birthDate: _birthIso,
        phone: ph,
      );
      if (!mounted) return;
      setState(() => _ok = tr('✅ Profil enregistré.', '✅ Profile saved.'));
      Navigator.of(context).maybePop(true);
    } catch (e) {
      if (mounted) setState(() => _error = Wallet.errorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  InputDecoration _dec(String label) => InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: Colors.white70),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Colors.white30),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFFFC21A), width: 2),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A1B66),
      appBar: AppBar(
        backgroundColor: const Color(0xFF14267A),
        foregroundColor: Colors.white,
        title: Text(tr('Mon profil', 'My profile')),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(18),
              children: [
                Text(
                  tr('Ces informations sont obligatoires avant d\'effectuer un retrait.',
                      'This information is required before making a withdrawal.'),
                  style: const TextStyle(color: Colors.white70, height: 1.4),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _last,
                  textCapitalization: TextCapitalization.words,
                  style: const TextStyle(color: Colors.white),
                  decoration: _dec(tr('Nom', 'Last name')),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _first,
                  textCapitalization: TextCapitalization.words,
                  style: const TextStyle(color: Colors.white),
                  decoration: _dec(tr('Prénom', 'First name')),
                ),
                const SizedBox(height: 12),
                InkWell(
                  onTap: _pickBirth,
                  child: InputDecorator(
                    decoration: _dec(tr('Date de naissance', 'Date of birth')),
                    child: Text(
                      _birth == null
                          ? tr('Choisir une date', 'Pick a date')
                          : '${_birth!.day.toString().padLeft(2, '0')}/${_birth!.month.toString().padLeft(2, '0')}/${_birth!.year}',
                      style: TextStyle(color: _birth == null ? Colors.white54 : Colors.white, fontSize: 16),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(12)],
                  style: const TextStyle(color: Colors.white),
                  decoration: _dec(tr('Numéro de téléphone', 'Phone number')),
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(_error!, style: const TextStyle(color: Color(0xFFFF8A80), fontWeight: FontWeight.w700)),
                  ),
                if (_ok != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(_ok!, style: const TextStyle(color: Color(0xFF7CFC9A), fontWeight: FontWeight.w700)),
                  ),
                const SizedBox(height: 18),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFFFC21A),
                    foregroundColor: const Color(0xFF1A1200),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  onPressed: _saving ? null : _save,
                  child: Text(_saving ? '…' : tr('Enregistrer', 'Save')),
                ),
              ],
            ),
    );
  }
}
