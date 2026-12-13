import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class RegisterPage extends StatefulWidget {
  const RegisterPage({super.key});

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  // Design Tokens alignés sur LoginPage & HomePage (EMSI Assistant)
  static const Color kPrimary = Color(0xFF007A3D);
  static const Color kPrimaryContainer = Color(0xFFECFDF5);
  static const Color kOnPrimaryContainer = Color(0xFF064E3B);
  static const Color kSecondary = Color(0xFF0F172A);
  static const Color kSurface = Color(0xFFF8FAFC);
  static const Color kSurfaceCard = Color(0xFFFFFFFF);
  static const Color kSurfaceMuted = Color(0xFFF1F5F9);
  static const Color kOnSurfaceMuted = Color(0xFF475569);
  static const Color kOutline = Color(0xFFE2E8F0);
  static const Color kError = Color(0xFFDC2626);

  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  
  bool _loading = false;
  bool _visible = false;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  void _message(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: kSecondary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: Color(0xFF334155)),
          ),
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          duration: const Duration(seconds: 4),
          content: Row(
            children: [
              Icon(
                isError ? Icons.error_outline : Icons.check_circle_outline,
                color: isError ? kError : kPrimary,
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
  }

  Future<void> _register() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _loading = true);
    try {
      final result = await Supabase.instance.client.auth.signUp(
        email: _email.text.trim(),
        password: _password.text,
        data: {'display_name': _name.text.trim()},
      );
      if (!mounted) return;
      if (result.session == null) {
        _message('Compte créé ! Vérifiez votre email pour confirmer.');
        Navigator.pop(context);
      } else {
        _message('Compte créé avec succès !');
        Navigator.pop(context);
      }
    } on AuthException catch (e) {
      _message('Inscription impossible : ${e.message}', isError: true);
    } catch (_) {
      _message('Erreur réseau pendant l’inscription.', isError: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kSurface,
      appBar: AppBar(
        title: const Text(
          'Créer un compte — EMSI',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: kSecondary,
          ),
        ),
        centerTitle: true,
        backgroundColor: kSurfaceCard,
        elevation: 0,
        iconTheme: const IconThemeData(color: kSecondary),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(color: kOutline, height: 1),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Logo de l'école (sans cadre, image pure)
                  Center(
                    child: SizedBox(
                      width: 80,
                      height: 80,
                      child: Image.asset(
                        'assets/images/logo-EMSI.png',
                        fit: BoxFit.contain,
                        errorBuilder: (context, error, stackTrace) {
                          return const Icon(
                            Icons.school,
                            color: kPrimary,
                            size: 40,
                          );
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Rejoindre l\'Assistant EMSI',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: kSecondary,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Créez votre profil académique pour accéder aux ressources de l\'école',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.4,
                      color: kOnSurfaceMuted,
                    ),
                  ),
                  const SizedBox(height: 22),

                  // Carte du formulaire d'inscription
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: kSurfaceCard,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: kOutline),
                      boxShadow: [
                        BoxShadow(
                          color: kSecondary.withValues(alpha: 0.04),
                          blurRadius: 12,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Nom affiché
                          const Text(
                            'Nom complet / Pseudonyme',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: kSecondary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          TextFormField(
                            controller: _name,
                            style: const TextStyle(fontSize: 14, color: kSecondary),
                            decoration: _inputDecoration(
                              hint: 'ex: Achraf Ait Lahcen',
                              icon: Icons.person_outline,
                            ),
                            validator: (v) => v == null || v.trim().isEmpty
                                ? 'Indiquez votre nom'
                                : null,
                          ),
                          const SizedBox(height: 14),

                          // Email
                          const Text(
                            'Adresse email',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: kSecondary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          TextFormField(
                            controller: _email,
                            keyboardType: TextInputType.emailAddress,
                            style: const TextStyle(fontSize: 14, color: kSecondary),
                            decoration: _inputDecoration(
                              hint: 'prenom.nom@emsi.ma',
                              icon: Icons.alternate_email,
                            ),
                            validator: (v) => v == null ||
                                    !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                                        .hasMatch(v.trim())
                                ? 'Email invalide'
                                : null,
                          ),
                          const SizedBox(height: 14),

                          // Mot de passe
                          const Text(
                            'Mot de passe (6 caractères min.)',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: kSecondary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          TextFormField(
                            controller: _password,
                            obscureText: !_visible,
                            style: const TextStyle(fontSize: 14, color: kSecondary),
                            decoration: _inputDecoration(
                              hint: '••••••••••••',
                              icon: Icons.lock_outline,
                              suffix: IconButton(
                                onPressed: () => setState(() => _visible = !_visible),
                                icon: Icon(
                                  _visible
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                  size: 18,
                                  color: kOnSurfaceMuted,
                                ),
                              ),
                            ),
                            validator: (v) => v == null || v.length < 6
                                ? 'Au moins 6 caractères requis'
                                : null,
                          ),
                          const SizedBox(height: 14),

                          // Confirmation du mot de passe
                          const Text(
                            'Confirmation du mot de passe',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: kSecondary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          TextFormField(
                            controller: _confirm,
                            obscureText: !_visible,
                            style: const TextStyle(fontSize: 14, color: kSecondary),
                            decoration: _inputDecoration(
                              hint: '••••••••••••',
                              icon: Icons.lock_reset_outlined,
                            ),
                            validator: (v) => v != _password.text
                                ? 'Les mots de passe ne correspondent pas'
                                : null,
                          ),
                          const SizedBox(height: 20),

                          // Bouton de validation
                          SizedBox(
                            height: 46,
                            child: ElevatedButton(
                              onPressed: _loading ? null : _register,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: kPrimary,
                                foregroundColor: Colors.white,
                                disabledBackgroundColor:
                                    kPrimary.withValues(alpha: 0.6),
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              child: _loading
                                  ? const SizedBox(
                                      height: 20,
                                      width: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Row(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        Text(
                                          'Créer mon compte',
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        SizedBox(width: 8),
                                        Icon(Icons.arrow_forward, size: 18),
                                      ],
                                    ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  InputDecoration _inputDecoration({
    required String hint,
    required IconData icon,
    Widget? suffix,
  }) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: kOnSurfaceMuted, fontSize: 13.5),
      prefixIcon: Icon(icon, size: 18, color: kOnSurfaceMuted),
      suffixIcon: suffix,
      filled: true,
      fillColor: kSurfaceMuted,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: kOutline),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: kOutline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: kPrimary, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: kError),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: kError, width: 1.5),
      ),
    );
  }
}