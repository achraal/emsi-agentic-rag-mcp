import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:nfc_manager/nfc_manager.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/student_profile_service.dart';
import 'home_page.dart';

class NfcScreen extends StatefulWidget {
  const NfcScreen({super.key});

  @override
  State<NfcScreen> createState() => _NfcScreenState();
}

class _NfcScreenState extends State<NfcScreen> {
  final StudentProfileService _profileService = StudentProfileService.instance;
  final TextEditingController _cinCtrl = TextEditingController(text: 'BE000000');
  final TextEditingController _nomCtrl = TextEditingController();
  final TextEditingController _prenomCtrl = TextEditingController();


  final TextEditingController _matriculeCtrl =
      TextEditingController(text: 'C-2026-514');
  final TextEditingController _filiereCtrl = TextEditingController(text: 'IIR');
  final TextEditingController _niveauCtrl = TextEditingController(text: '5A');

  bool _isCheckingHardware = true;
  bool _nfcHardwareAvailable = false;
  bool _useSimulator = kIsWeb;
  bool _isBusy = false;

  // Mémoire de l'émulateur NDEF pour les tests sur PC Web
  Map<String, dynamic>? _emulatedTagPayload;
  String _emulatedTagUid = '04:A2:8B:19:C3';
  String _statusMessage = 'Initialisation du module NFC...';

  @override
  void initState() {
    super.initState();
    _initNfc();
    _prefillFromProfile();
  }

  @override
  void dispose() {
    _matriculeCtrl.dispose();
    _filiereCtrl.dispose();
    _niveauCtrl.dispose();
    if (!kIsWeb && _nfcHardwareAvailable) {
      NfcManager.instance.stopSession().catchError((_) {});
    }
    super.dispose();
  }

  void _prefillFromProfile() {
    final p = _profileService.profile;
    if (p == null) return;
    if (p.matricule != null && p.matricule!.trim().isNotEmpty) {
      _matriculeCtrl.text = p.matricule!;
    }
    if (p.filiere.trim().isNotEmpty) {
      _filiereCtrl.text = p.filiere;
    }
    if (p.niveau.trim().isNotEmpty) {
      _niveauCtrl.text = p.niveau;
    }
    if (p.cin != null && p.cin!.trim().isNotEmpty) _cinCtrl.text = p.cin!;
    if (p.nom != null && p.nom!.trim().isNotEmpty) _nomCtrl.text = p.nom!;
    if (p.prenom != null && p.prenom!.trim().isNotEmpty) _prenomCtrl.text = p.prenom!;
  }

  Future<void> _initNfc() async {
    if (kIsWeb) {
      setState(() {
        _nfcHardwareAvailable = false;
        _useSimulator = true;
        _isCheckingHardware = false;
        _statusMessage = 'Mode émulateur NDEF actif (navigateur PC).';
      });
      return;
    }

    try {
      final available = await NfcManager.instance.isAvailable();
      if (!mounted) return;
      setState(() {
        _nfcHardwareAvailable = available;
        _useSimulator = !available;
        _isCheckingHardware = false;
        _statusMessage = available
            ? 'Lecteur NFC matériel détecté et prêt.'
            : 'Aucun capteur NFC détecté : bascule sur l’émulateur intégré.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _nfcHardwareAvailable = false;
        _useSimulator = true;
        _isCheckingHardware = false;
        _statusMessage = 'NFC indisponible : mode émulateur activé.';
      });
    }
  }

  Map<String, dynamic> _buildPayload() => {
        'cin': _cinCtrl.text.trim().isEmpty
            ? 'BE123456'
            : _cinCtrl.text.trim().toUpperCase(),
        'nom': _nomCtrl.text.trim(),
        'prenom': _prenomCtrl.text.trim(),
        'matricule': _matriculeCtrl.text.trim().isEmpty
            ? 'C-2026-001'
            : _matriculeCtrl.text.trim(),
        'filiere': _filiereCtrl.text.trim().isEmpty
            ? 'IIR'
            : _filiereCtrl.text.trim().toUpperCase(),
        'niveau': _niveauCtrl.text.trim().isEmpty
            ? '5A'
            : _niveauCtrl.text.trim().toUpperCase(),
      };

  Future<void> _writeBadge() async {
    final payload = _buildPayload();
    final jsonText = jsonEncode(payload);

    setState(() {
      _isBusy = true;
      _statusMessage = _useSimulator
          ? 'Écriture NDEF dans la mémoire de l’émulateur...'
          : 'Approchez un tag NFC vierge pour écrire le badge...';
    });

    if (_useSimulator || kIsWeb || !_nfcHardwareAvailable) {
      await Future.delayed(const Duration(milliseconds: 700));
      if (!mounted) return;
      setState(() {
        _emulatedTagPayload = payload;
        _isBusy = false;
        _statusMessage =
            'Tag simulé écrit ($_emulatedTagUid) : ${payload['matricule']} • ${payload['niveau']} ${payload['filiere']}.';
      });
      _snack('Badge NDEF enregistré dans l’émulateur PC.');
      return;
    }

    try {
      await NfcManager.instance.startSession(
        onDiscovered: (NfcTag tag) async {
          try {
            final ndef = Ndef.from(tag);
            if (ndef == null || !ndef.isWritable) {
              throw Exception('Ce tag NFC n’est pas compatible NDEF en écriture.');
            }
            final message = NdefMessage([
              NdefRecord.createText(jsonText, languageCode: 'fr'),
            ]);
            await ndef.write(message);
            await NfcManager.instance.stopSession();
            if (!mounted) return;
            setState(() {
              _isBusy = false;
              _statusMessage = 'Écriture NFC réussie sur le tag physique.';
            });
            _snack('Badge NFC écrit avec succès.');
          } catch (e) {
            await NfcManager.instance.stopSession(errorMessage: '$e');
            if (!mounted) return;
            setState(() {
              _isBusy = false;
              _statusMessage = 'Erreur écriture NFC : $e';
            });
          }
        },
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _statusMessage = 'Impossible de démarrer la session NFC : $e';
      });
    }
  }

  Future<void> _readAndActivateBadge() async {
    setState(() {
      _isBusy = true;
      _statusMessage = _useSimulator
          ? 'Simulation de passage du badge NFC...'
          : 'Approchez votre badge NFC étudiant pour l’activer...';
    });

    if (_useSimulator || kIsWeb || !_nfcHardwareAvailable) {
      await Future.delayed(const Duration(milliseconds: 700));
      final payload = _emulatedTagPayload ?? _buildPayload();
      await _persistActivation(payload, _emulatedTagUid);
      return;
    }

    try {
      await NfcManager.instance.startSession(
        onDiscovered: (NfcTag tag) async {
          try {
            final ndef = Ndef.from(tag);
            if (ndef == null || ndef.cachedMessage == null) {
              throw Exception('Aucune donnée NDEF trouvée sur ce tag.');
            }
            final record = ndef.cachedMessage!.records.first;
            // Saute les octets d'en-tête du record NDEF Text (status + code langue)
            final langLength = record.payload.first & 0x3F;
            final decoded =
                utf8.decode(record.payload.sublist(1 + langLength));
            final map = jsonDecode(decoded) as Map<String, dynamic>;
            final uid = tag.data['nfca']?['identifier']?.toString() ??
                'TAG-${DateTime.now().millisecondsSinceEpoch}';

            await NfcManager.instance.stopSession();
            await _persistActivation(map, uid);
          } catch (e) {
            await NfcManager.instance.stopSession(errorMessage: '$e');
            if (!mounted) return;
            setState(() {
              _isBusy = false;
              _statusMessage = 'Erreur lecture NFC : $e';
            });
          }
        },
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _statusMessage = 'Session NFC impossible : $e';
      });
    }
  }

  Future<void> _persistActivation(
      Map<String, dynamic> payload, String tagUid) async {
    try {
      await _profileService.activateNfcBadge(
        cin: payload['cin']?.toString() ?? '',
        nom: payload['nom']?.toString() ?? '',
        prenom: payload['prenom']?.toString() ?? '',
        matricule: payload['matricule']?.toString() ?? 'EMSI-2026-514',
        filiere: payload['filiere']?.toString() ?? 'IIR',
        niveau: payload['niveau']?.toString() ?? '5A',
        tagUid: tagUid,
      );
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _statusMessage =
            'Badge activé et synchronisé dans Supabase (UID : $tagUid).';
      });
      _snack('Carte Étudiant numérique débloquée !');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _statusMessage = 'Erreur sauvegarde Supabase : $e';
      });
      _snack('Erreur Supabase : $e', isError: true);
    }
  }

  Future<void> _deactivate() async {
    setState(() => _isBusy = true);
    try {
      await _profileService.deactivateNfcBadge();
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _statusMessage = 'Badge NFC désactivé dans votre profil Supabase.';
      });
      _snack('Badge désactivé.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _isBusy = false);
      _snack('Erreur : $e', isError: true);
    }
  }

  void _snack(String text, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: isError ? HomePage.kError : HomePage.kPrimary,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = Supabase.instance.client.auth.currentUser;
    final displayName = user?.userMetadata?['display_name']?.toString();
    final studentName = (displayName != null && displayName.trim().isNotEmpty)
        ? displayName
        : (user?.email ?? 'Étudiant EMSI');

    return ListenableBuilder(
      listenable: _profileService,
      builder: (context, _) {
        final profile = _profileService.profile;
        final isActivated = profile?.nfcActivated ?? false;

        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Carte Étudiant Numérique (débloquée dès activation NFC)
            _buildStudentCard(studentName, profile, isActivated),
            const SizedBox(height: 16),

            // État matériel & switch simulateur
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: HomePage.kSurfaceCard,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: HomePage.kOutline),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.nfc, color: HomePage.kPrimary),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Lecture / Écriture NDEF',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: HomePage.kSecondary,
                          ),
                        ),
                      ),
                      if (!_isCheckingHardware)
                        Switch(
                          value: _useSimulator,
                          activeColor: HomePage.kPrimary,
                          onChanged: (kIsWeb || !_nfcHardwareAvailable)
                              ? null
                              : (v) => setState(() => _useSimulator = v),
                        ),
                    ],
                  ),
                  Text(
                    _statusMessage,
                    style: const TextStyle(
                      fontSize: 12,
                      color: HomePage.kOnSurfaceMuted,
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _matriculeCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Matricule étudiant',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                                    Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _nomCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Nom',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _prenomCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Prénom',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _cinCtrl,
                    decoration: const InputDecoration(
                      labelText: 'CIN',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _filiereCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Filière (ex: IIR)',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _niveauCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Niveau (ex: 5A)',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _isBusy ? null : _writeBadge,
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          label: const Text('Écrire tag'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: HomePage.kSecondary,
                            side: const BorderSide(color: HomePage.kOutline),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: _isBusy ? null : _readAndActivateBadge,
                          icon: _isBusy
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.contactless, size: 18),
                          label: Text(_useSimulator
                              ? 'Simuler scan'
                              : 'Scanner badge'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: HomePage.kPrimary,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (isActivated) ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: TextButton.icon(
                        onPressed: _isBusy ? null : _deactivate,
                        icon: const Icon(Icons.link_off,
                            size: 16, color: HomePage.kError),
                        label: const Text(
                          'Désactiver le badge NFC',
                          style: TextStyle(color: HomePage.kError, fontSize: 12),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildStudentCard(
      String studentName, StudentProfile? profile, bool isActivated) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: isActivated
            ? const LinearGradient(
                colors: [Color(0xFF007A3D), Color(0xFF064E3B)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              )
            : null,
        color: isActivated ? null : HomePage.kSurfaceMuted,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isActivated ? Colors.transparent : HomePage.kOutline,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isActivated ? Icons.verified : Icons.lock_outline,
                color: isActivated ? Colors.white : HomePage.kOnSurfaceMuted,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isActivated
                      ? 'CARTE ÉTUDIANT EMSI ACTIVE'
                      : 'BADGE NFC NON ACTIVÉ',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                    color:
                        isActivated ? Colors.white70 : HomePage.kOnSurfaceMuted,
                  ),
                ),
              ),
              if (isActivated)
                const Icon(Icons.contactless, color: Colors.white),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            isActivated &&
                    ((profile?.nom?.isNotEmpty ?? false) ||
                        (profile?.prenom?.isNotEmpty ?? false))
                ? '${profile?.prenom ?? ''} ${profile?.nom ?? ''}'.trim()
                : studentName,
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w700,
              color: isActivated ? Colors.white : HomePage.kSecondary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            isActivated
                ? '${profile?.niveau ?? '5A'} ${profile?.filiere ?? 'IIR'} • Matricule : ${profile?.matricule ?? '-'} • CIN : ${profile?.cin ?? '-'}'
                : 'Écrivez ou simulez le scan d’un tag NDEF ci-dessous pour débloquer votre carte dans Supabase.',
            style: TextStyle(
              fontSize: 12.5,
              color: isActivated ? Colors.white : HomePage.kOnSurfaceMuted,
            ),
          ),
          if (isActivated && profile?.nfcTagUid != null) ...[
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'UID : ${profile!.nfcTagUid}',
                  style: const TextStyle(fontSize: 11, color: Colors.white70),
                ),
                TextButton(
                  onPressed: () => Navigator.pushNamed(context, '/rag_chat'),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white,
                    backgroundColor: Colors.white24,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: const Text(
                    'Ouvrir le Chat RAG',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
