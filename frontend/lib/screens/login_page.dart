import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  // Design Tokens alignés sur RagChatScreen & la maquette EMSI Assistant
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
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _passwordVisible = false;
  bool _loading = false;
  bool _rememberMe = true;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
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
          duration: const Duration(seconds: 3),
          content: Row(
            children: [
              Icon(
                isError ? Icons.error_outline : Icons.info_outline,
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

  Future<void> _login() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _loading = true);
    try {
      await Supabase.instance.client.auth.signInWithPassword(
        email: _emailController.text.trim(),
        password: _passwordController.text,
      );
      // AuthGate redirige automatiquement vers HomePage.
    } on AuthException catch (e) {
      _message('Connexion impossible : ${e.message}', isError: true);
    } catch (_) {
      _message('Erreur de connexion. Vérifiez votre réseau.', isError: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _forgotPassword() async {
    final email = _emailController.text.trim();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      _message(
        'Saisissez un email valide avant de réinitialiser le mot de passe.',
        isError: true,
      );
      return;
    }
    try {
      await Supabase.instance.client.auth.resetPasswordForEmail(email);
      _message('Si ce compte existe, un email de récupération sera envoyé.');
    } on AuthException catch (e) {
      _message('Erreur : ${e.message}', isError: true);
    } catch (_) {
      _message('Envoi impossible pour le moment.', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {

    return Scaffold(
      backgroundColor: kSurface,
      body: SafeArea(
        child: Column(
          children: [
            // Top App Navigation / Academic Header
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  if (Navigator.canPop(context))
                    InkWell(
                      onTap: _loading ? null : () => Navigator.pop(context),
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.arrow_back,
                              size: 18,
                              color: kOnSurfaceMuted,
                            ),
                            SizedBox(width: 6),
                            Text(
                              'Mode Invité',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: kOnSurfaceMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    const SizedBox(width: 8),

                  // Institutional Status Pill
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: kPrimaryContainer,
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(
                        color: kPrimary.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: const BoxDecoration(
                            color: kPrimary,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        const Text(
                          'Portail',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: kOnPrimaryContainer,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Contenu central défilable
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 12,
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Brand Crest & Academic Identity
                        // Brand Crest & Academic Identity
						Center(
						  child: Stack(
							clipBehavior: Clip.none,
							children: [
							  Container(
								width: 76,
								height: 76,
								padding: const EdgeInsets.all(8), // Optionnel selon les marges de votre logo
								decoration: BoxDecoration(
								  color: kSurfaceCard,
								  borderRadius: BorderRadius.circular(20),
								  border: Border.all(color: kOutline),
								  boxShadow: [
									BoxShadow(
									  color: kSecondary.withValues(alpha: 0.04),
									  blurRadius: 10,
									  offset: const Offset(0, 3),
									),
								  ],
								),
								child: ClipRRect(
								  borderRadius: BorderRadius.circular(12),
								  child: Image.asset(
									'assets/images/logo-EMSI.png', // Chemin de votre logo dans les assets
									fit: BoxFit.contain,
									errorBuilder: (context, error, stackTrace) {
									  // Fallback si l'image ne charge pas
									  return const Icon(
										Icons.school,
										color: kPrimary,
										size: 38,
									  );
									},
								  ),
								),
							  ),
							  Positioned(
								bottom: -4,
								right: -4,
								child: Container(
								  width: 26,
								  height: 26,
								  decoration: BoxDecoration(
									color: kPrimary,
									shape: BoxShape.circle,
									border: Border.all(
									  color: kSurface,
									  width: 2.5,
									),
								  ),
								  child: const Icon(
									Icons.lock,
									color: Colors.white,
									size: 13,
								  ),
								),
							  ),
							],
						  ),
						),
                        const SizedBox(height: 14),
                        const Text(
                          'EMSI Assistant',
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
                          'Accédez à l\'IA multimodale personnalisée selon votre filière et campus',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.4,
                            color: kOnSurfaceMuted,
                          ),
                        ),
                        const SizedBox(height: 22),

                        // Login Container Card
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
                                // Role Switcher Tabs
                                
                                const SizedBox(height: 16),

                                // Champ Email
                                Text(
                                  'Adresse institutionnelle (@emsi.ma)',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: kSecondary,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                TextFormField(
                                  controller: _emailController,
                                  keyboardType: TextInputType.emailAddress,
                                  autofillHints: const [AutofillHints.email],
                                  style: const TextStyle(
                                    fontSize: 14,
                                    color: kSecondary,
                                  ),
                                  decoration: _inputDecoration(
                                    hint: 'prenom.nom@emsi.ma',
                                    icon: Icons.alternate_email,
                                  ),
                                  validator: (v) {
                                    if (v == null ||
                                        !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                                            .hasMatch(v.trim())) {
                                      return 'Email invalide';
                                    }
                                    return null;
                                  },
                                ),
                                const SizedBox(height: 14),

                                // Label Mot de passe + Lien Oublié ?
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    const Text(
                                      'Mot de passe',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        color: kSecondary,
                                      ),
                                    ),
                                    InkWell(
                                      onTap: _loading ? null : _forgotPassword,
                                      child: const Text(
                                        'Oublié ?',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          color: kPrimary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                TextFormField(
                                  controller: _passwordController,
                                  obscureText: !_passwordVisible,
                                  autofillHints: const [AutofillHints.password],
                                  style: const TextStyle(
                                    fontSize: 14,
                                    color: kSecondary,
                                  ),
                                  decoration: _inputDecoration(
                                    hint: '••••••••••••',
                                    icon: Icons.lock_outline,
                                    suffix: IconButton(
                                      onPressed: () => setState(
                                        () => _passwordVisible =
                                            !_passwordVisible,
                                      ),
                                      icon: Icon(
                                        _passwordVisible
                                            ? Icons.visibility_outlined
                                            : Icons.visibility_off_outlined,
                                        size: 18,
                                        color: kOnSurfaceMuted,
                                      ),
                                    ),
                                  ),
                                  validator: (v) => (v == null || v.isEmpty)
                                      ? 'Mot de passe obligatoire'
                                      : null,
                                ),
                                const SizedBox(height: 10),

                                // Checkbox Mémoriser la session
                                InkWell(
                                  onTap: () => setState(
                                    () => _rememberMe = !_rememberMe,
                                  ),
                                  borderRadius: BorderRadius.circular(8),
                                  child: Row(
                                    children: [
                                      SizedBox(
                                        width: 22,
                                        height: 22,
                                        child: Checkbox(
                                          value: _rememberMe,
                                          activeColor: kPrimary,
                                          shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(5),
                                          ),
                                          side: const BorderSide(
                                            color: Color(0xFFCBD5E1),
                                          ),
                                          onChanged: (v) => setState(
                                            () => _rememberMe = v ?? true,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      const Expanded(
                                        child: Text(
                                          'Mémoriser la session sur cet appareil',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: kOnSurfaceMuted,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 16),

                                // Bouton principal de connexion
                                SizedBox(
                                  height: 46,
                                  child: ElevatedButton(
                                    onPressed: _loading ? null : _login,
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
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            children: [
                                              Text(
                                                'Accéder à l\'Assistant EMSI',
                                                style: TextStyle(
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                              SizedBox(width: 8),
                                              Icon(Icons.login, size: 18),
                                            ],
                                          ),
                                  ),
                                ),

                                // Séparateur & Création de compte
                                const Padding(
                                  padding: EdgeInsets.only(top: 16, bottom: 12),
                                  child: Divider(height: 1, color: kOutline),
                                ),
                                const Text(
                                  'Nouveau sur la plateforme ?',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: kOnSurfaceMuted,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                SizedBox(
                                  height: 42,
                                  child: OutlinedButton.icon(
                                    onPressed: _loading
                                        ? null
                                        : () => Navigator.pushNamed(
                                              context,
                                              '/register',
                                            ),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: kSecondary,
                                      backgroundColor: kSurfaceCard,
                                      side: const BorderSide(color: kOutline),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                    ),
                                    icon: const Icon(
                                      Icons.person_add_alt_1_outlined,
                                      size: 18,
                                      color: kPrimary,
                                    ),
                                    label: const Text(
                                      'Pas de compte ? S’inscrire',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),

                        // Encart d'information académique
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: kPrimaryContainer.withValues(alpha: 0.55),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: kPrimary.withValues(alpha: 0.2),
                            ),
                          ),
                          child: const Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.school_outlined,
                                color: kPrimary,
                                size: 18,
                              ),
                              SizedBox(width: 10),
                              Expanded(
                                child: Text.rich(
                                  TextSpan(
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      height: 1.4,
                                      color: kOnSurfaceMuted,
                                    ),
                                    children: [
                                      TextSpan(
                                        text: 'Nouveau candidat ? ',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          color: kSecondary,
                                        ),
                                      ),
                                      TextSpan(
                                        text:
                                            'Utilisez votre courriel personnel ou institutionnel pour créer votre espace.',
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // Footer institutionnel
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 16),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: kOutline)),
              ),
              child: const Column(
                children: [
                  Text(
                    '© 1986–2026 EMSI • École Marocaine des Sciences de l\'Ingénieur',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 11, color: kOnSurfaceMuted),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'Membre d\'Honoris United Universities • Diplôme Reconnu par l\'État',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 10, color: kOnSurfaceMuted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRoleTab({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: selected ? kSurfaceCard : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: kSecondary.withValues(alpha: 0.05),
                    blurRadius: 4,
                    offset: const Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: selected ? kSecondary : kOnSurfaceMuted,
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