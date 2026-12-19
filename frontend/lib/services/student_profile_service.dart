import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class StudentProfile {
  final String id;
  final String? cin;
  final String? nom;
  final String? prenom;
  final String? matricule;
  final String filiere;
  final String niveau;
  final bool nfcActivated;
  final String? nfcTagUid;
  final DateTime? nfcActivatedAt;
  final String? preferredCampus;
  final bool autoTts;

  const StudentProfile({
    required this.id,
    this.cin,
    this.nom,
    this.prenom,
    this.matricule,
    this.filiere = 'IIR',
    this.niveau = '5A',
    this.nfcActivated = false,
    this.nfcTagUid,
    this.nfcActivatedAt,
    this.preferredCampus,
    this.autoTts = false,
  });

  factory StudentProfile.fromMap(Map<String, dynamic> map) {
    return StudentProfile(
      id: map['id'].toString(),
      cin: map['cin']?.toString(),
      nom: map['nom']?.toString(),
      prenom: map['prenom']?.toString(),
      matricule: map['matricule']?.toString(),
      filiere: map['filiere']?.toString() ?? 'IIR',
      niveau: map['niveau']?.toString() ?? '5A',
      nfcActivated: map['nfc_activated'] == true,
      nfcTagUid: map['nfc_tag_uid']?.toString(),
      nfcActivatedAt: map['nfc_activated_at'] != null
          ? DateTime.tryParse(map['nfc_activated_at'].toString())
          : null,
      preferredCampus: map['preferred_campus']?.toString(),
      autoTts: map['auto_tts'] == true,
    );
  }
}


class StudentProfileService extends ChangeNotifier {
  StudentProfileService._();
  static final StudentProfileService instance = StudentProfileService._();

  final SupabaseClient _supabase = Supabase.instance.client;

  StudentProfile? _profile;
  bool _isLoading = false;

  StudentProfile? get profile => _profile;
  bool get isLoading => _isLoading;
  bool get isNfcActivated => _profile?.nfcActivated ?? false;

  Future<void> loadProfile() async {
    final user = _supabase.auth.currentUser;
    if (user == null) {
      _profile = null;
      notifyListeners();
      return;
    }

    _isLoading = true;
    notifyListeners();

    try {
      final data = await _supabase
          .from('profiles')
          .select()
          .eq('id', user.id)
          .maybeSingle();

      if (data != null) {
        _profile = StudentProfile.fromMap(data);
      } else {
        // Sécurité si le compte existait avant le trigger handle_new_user
        final inserted = await _supabase
            .from('profiles')
            .upsert({'id': user.id})
            .select()
            .single();
        _profile = StudentProfile.fromMap(inserted);
      }
    } catch (e) {
      debugPrint('Erreur chargement profil Supabase: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> activateNfcBadge({
    required String cin,
    required String nom,
    required String prenom,
    required String matricule,
    required String filiere,
    required String niveau,
    required String tagUid,
  }) async {
    final user = _supabase.auth.currentUser;
    if (user == null) return;

    final nowIso = DateTime.now().toIso8601String();
    final updated = await _supabase
        .from('profiles')
        .upsert({
          'id': user.id,
          'cin': cin,
          'nom': nom,
          'prenom': prenom,
          'matricule': matricule,
          'filiere': filiere,
          'niveau': niveau,
          'nfc_activated': true,
          'nfc_tag_uid': tagUid,
          'nfc_activated_at': nowIso,
        })
        .select()
        .single();

    _profile = StudentProfile.fromMap(updated);
    notifyListeners();
  }


  Future<void> deactivateNfcBadge() async {
    final user = _supabase.auth.currentUser;
    if (user == null) return;

    final updated = await _supabase
        .from('profiles')
        .update({
          'nfc_activated': false,
          'nfc_tag_uid': null,
          'nfc_activated_at': null,
        })
        .eq('id', user.id)
        .select()
        .single();

    _profile = StudentProfile.fromMap(updated);
    notifyListeners();
  }

  Future<void> updatePreferredCampus(String campusName) async {
    final user = _supabase.auth.currentUser;
    if (user == null) return;

    final updated = await _supabase
        .from('profiles')
        .upsert({
          'id': user.id,
          'preferred_campus': campusName,
        })
        .select()
        .single();

    _profile = StudentProfile.fromMap(updated);
    notifyListeners();
  }

  Future<void> updateAutoTts(bool enabled) async {
    final user = _supabase.auth.currentUser;
    if (user == null) return;

    final updated = await _supabase
        .from('profiles')
        .upsert({
          'id': user.id,
          'auto_tts': enabled,
        })
        .select()
        .single();

    _profile = StudentProfile.fromMap(updated);
    notifyListeners();
  }


  void clear() {
    _profile = null;
    notifyListeners();
  }
}
