import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/student_profile_service.dart';
import 'bt_screen.dart';
import 'campus_map_screen.dart';
import 'nfc_screen.dart';
import 'qdrant_visualizer_screen.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  // Design Tokens alignés sur LoginPage & l'identité EMSI Assistant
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

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final StudentProfileService _profileService = StudentProfileService.instance;

  // 0: Accueil, 1: Campus Maps, 2: NFC, 3: Bluetooth
  int _currentIndex = 0;

  @override
  void initState() {
    super.initState();
    _profileService.loadProfile();
  }

  Future<void> _logout() async {
    try {
      _profileService.clear();
      await Supabase.instance.client.auth.signOut();
    } on AuthException catch (e) {
      if (!mounted) return;
      _message('Déconnexion impossible : ${e.message}', isError: true);
    } catch (_) {
      if (!mounted) return;
      _message('Erreur réseau pendant la déconnexion.', isError: true);
    }
  }

  void _message(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: HomePage.kSecondary,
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
                color: isError ? HomePage.kError : HomePage.kPrimary,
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

  void _selectTab(int index) {
    setState(() => _currentIndex = index);
  }

  void _openQdrantVisualizer() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => QdrantVisualizerScreen(
          url: "${dotenv.env['RAG_API_URL']!}/visualize",
        ),
      ),
    );
  }

  Future<void> _toggleAutoTts(bool current) async {
    try {
      await _profileService.updateAutoTts(!current);
      if (!mounted) return;
      _message(
        !current
            ? 'Lecture vocale automatique activée.'
            : 'Lecture vocale automatique désactivée.',
      );
    } catch (e) {
      if (!mounted) return;
      _message('Erreur Supabase : $e', isError: true);
    }
  }

  String _getAppBarTitle() {
    switch (_currentIndex) {
      case 1:
        return 'Campus EMSI & GPS';
      case 2:
        return 'Badge Étudiant NFC';
      case 3:
        return 'Scanner Bluetooth';
      default:
        return 'EMSI Assistant';
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = Supabase.instance.client.auth.currentUser;
    final displayName = user?.userMetadata?['display_name']?.toString();
    final name = displayName != null && displayName.trim().isNotEmpty
        ? displayName
        : 'Smart_App User';

    return ListenableBuilder(
      listenable: _profileService,
      builder: (context, _) {
        final profile = _profileService.profile;
        final nfcActive = profile?.nfcActivated ?? false;

        return Scaffold(
          backgroundColor: HomePage.kSurface,
          appBar: AppBar(
            title: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: HomePage.kSurfaceCard,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: HomePage.kOutline),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: Image.asset(
                      'assets/images/logo_EMSI.png',
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => const Icon(
                        Icons.school,
                        color: HomePage.kPrimary,
                        size: 18,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  _getAppBarTitle(),
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: HomePage.kSecondary,
                  ),
                ),
              ],
            ),
            centerTitle: true,
            backgroundColor: HomePage.kSurfaceCard,
            elevation: 0,
            iconTheme: const IconThemeData(color: HomePage.kSecondary),
            actions: [
              if (nfcActive)
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Chip(
                    avatar: const Icon(Icons.nfc,
                        size: 14, color: HomePage.kPrimary),
                    label: Text(
                      '${profile?.niveau ?? '5A'} ${profile?.filiere ?? 'IIR'}',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: HomePage.kOnPrimaryContainer,
                      ),
                    ),
                    backgroundColor: HomePage.kPrimaryContainer,
                    side: BorderSide(
                      color: HomePage.kPrimary.withValues(alpha: 0.3),
                    ),
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                  ),
                ),
            ],
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(1),
              child: Container(color: HomePage.kOutline, height: 1),
            ),
          ),
          drawer: Drawer(
            backgroundColor: HomePage.kSurfaceCard,
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                DrawerHeader(
                  decoration: const BoxDecoration(
                    color: HomePage.kPrimaryContainer,
                    border: Border(bottom: BorderSide(color: HomePage.kOutline)),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 58,
                        height: 58,
                        decoration: BoxDecoration(
                          color: HomePage.kSurfaceCard,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: HomePage.kOutline),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: Image.asset(
                            'assets/images/logo_EMSI.png',
                            fit: BoxFit.contain,
                            errorBuilder: (_, __, ___) => const Icon(
                              Icons.school,
                              size: 30,
                              color: HomePage.kPrimary,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: HomePage.kSecondary,
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        user?.email ?? 'Email indisponible',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: HomePage.kOnSurfaceMuted,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Column(
                    children: [
                      _buildDrawerItem(
                        icon: Icons.home_outlined,
                        activeIcon: Icons.home,
                        title: 'Accueil',
                        isSelected: _currentIndex == 0,
                        onTap: () {
                          Navigator.pop(context);
                          _selectTab(0);
                        },
                      ),
                      const SizedBox(height: 4),
                      _buildDrawerItem(
                        icon: Icons.chat_bubble_outline,
                        activeIcon: Icons.chat_bubble,
                        title: 'EMSI Chatbot (Micro & Caméra)',
                        onTap: () {
                          Navigator.pop(context);
                          Navigator.pushNamed(context, '/rag_chat');
                        },
                      ),
                      const SizedBox(height: 4),
                      _buildDrawerItem(
                        icon: Icons.map_outlined,
                        activeIcon: Icons.map,
                        title: 'Campus EMSI (GPS & Maps)',
                        isSelected: _currentIndex == 1,
                        onTap: () {
                          Navigator.pop(context);
                          _selectTab(1);
                        },
                      ),
                      const SizedBox(height: 4),
                      _buildDrawerItem(
                        icon: Icons.nfc_outlined,
                        activeIcon: Icons.nfc,
                        title: 'Badge Étudiant (NFC)',
                        isSelected: _currentIndex == 2,
                        onTap: () {
                          Navigator.pop(context);
                          _selectTab(2);
                        },
                      ),
                      const SizedBox(height: 4),
                      _buildDrawerItem(
                        icon: Icons.bluetooth_outlined,
                        activeIcon: Icons.bluetooth,
                        title: 'Scanner Bluetooth (BLE)',
                        isSelected: _currentIndex == 3,
                        onTap: () {
                          Navigator.pop(context);
                          _selectTab(3);
                        },
                      ),
                      const SizedBox(height: 4),
                      _buildDrawerItem(
                        icon: Icons.hub_outlined,
                        activeIcon: Icons.hub,
                        title: 'Graphe Vectoriel Qdrant',
                        onTap: () {
                          Navigator.pop(context);
                          _openQdrantVisualizer();
                        },
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Divider(color: HomePage.kOutline),
                      ),
                      _buildDrawerItem(
                        icon: Icons.logout,
                        activeIcon: Icons.logout,
                        title: 'Déconnexion',
                        isDestructive: true,
                        onTap: () {
                          Navigator.pop(context);
                          _logout();
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          body: IndexedStack(
            index: _currentIndex,
            children: [
              _buildWelcomeTab(name, nfcActive, profile),
              const CampusMapScreen(),
              const NfcScreen(),
              const BtScreen(),
            ],
          ),
          bottomNavigationBar: Container(
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: HomePage.kOutline)),
            ),
            child: BottomNavigationBar(
              currentIndex: _currentIndex,
              onTap: _selectTab,
              type: BottomNavigationBarType.fixed,
              backgroundColor: HomePage.kSurfaceCard,
              selectedItemColor: HomePage.kPrimary,
              unselectedItemColor: HomePage.kOnSurfaceMuted,
              selectedFontSize: 12,
              unselectedFontSize: 11,
              elevation: 0,
              items: const [
                BottomNavigationBarItem(
                  icon: Icon(Icons.home_outlined),
                  activeIcon: Icon(Icons.home),
                  label: 'Accueil',
                ),
                BottomNavigationBarItem(
                  icon: Icon(Icons.map_outlined),
                  activeIcon: Icon(Icons.map),
                  label: 'Campus',
                ),
                BottomNavigationBarItem(
                  icon: Icon(Icons.nfc_outlined),
                  activeIcon: Icon(Icons.nfc),
                  label: 'NFC',
                ),
                BottomNavigationBarItem(
                  icon: Icon(Icons.bluetooth_outlined),
                  activeIcon: Icon(Icons.bluetooth),
                  label: 'Bluetooth',
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildWelcomeTab(String name, bool nfcActive, StudentProfile? profile) {
    final autoTts = profile?.autoTts ?? false;
    final preferredCampus = profile?.preferredCampus;
    final fullNameFromNfc = [
      if (profile?.prenom?.trim().isNotEmpty ?? false) profile!.prenom!.trim(),
      if (profile?.nom?.trim().isNotEmpty ?? false) profile!.nom!.trim(),
    ].join(' ');
    final greetingName =
        (nfcActive && fullNameFromNfc.isNotEmpty) ? fullNameFromNfc : name;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 880),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. Hero Banner
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF007A3D), Color(0xFF065F46)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: [
                    BoxShadow(
                      color: HomePage.kPrimary.withValues(alpha: 0.22),
                      blurRadius: 18,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: Text(
                                  nfcActive
                                      ? 'BADGE VÉRIFIÉ • ${profile?.niveau ?? '5A'} ${profile?.filiere ?? 'IIR'}'
                                      : 'SESSION SUPABASE ACTIVE',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.5,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'Bonjour, $greetingName',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 22,
                                  fontWeight: FontWeight.w700,
                                  height: 1.2,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                preferredCampus != null
                                    ? 'Campus favori : $preferredCampus • Tous vos modules EMSI sont prêts.'
                                    : 'Accédez rapidement à l’assistant IA, aux 18 campus EMSI, au badge NFC et au scan BLE.',
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.88),
                                  fontSize: 13,
                                  height: 1.4,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Container(
                          width: 52,
                          height: 52,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.25),
                            ),
                          ),
                          child: const Icon(
                            Icons.auto_awesome,
                            color: Colors.white,
                            size: 26,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        ElevatedButton.icon(
                          onPressed: () =>
                              Navigator.pushNamed(context, '/rag_chat'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: HomePage.kOnPrimaryContainer,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 18, vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          icon: const Icon(Icons.chat_bubble_outline, size: 18),
                          label: const Text(
                            'Ouvrir le Chatbot RAG',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => _selectTab(1),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: BorderSide(
                              color: Colors.white.withValues(alpha: 0.45),
                            ),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          icon: const Icon(Icons.map_outlined, size: 18),
                          label: const Text(
                            'Trouver un campus',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),

              // 2. Statuts rapides (3 indicateurs)
              Row(
                children: [
                  Expanded(
                    child: _buildStatusChip(
                      icon: Icons.nfc,
                      label: 'Badge NFC',
                      value: nfcActive ? 'Actif' : 'Inactif',
                      highlight: nfcActive,
                      onTap: () => _selectTab(2),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildStatusChip(
                      icon: Icons.location_on_outlined,
                      label: 'Campus',
                      value: preferredCampus != null
                          ? preferredCampus.replaceFirst('EMSI ', '')
                          : 'Non défini',
                      highlight: preferredCampus != null,
                      onTap: () => _selectTab(1),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildStatusChip(
                      icon: autoTts
                          ? Icons.volume_up_outlined
                          : Icons.volume_off_outlined,
                      label: 'Voix IA',
                      value: autoTts ? 'Auto ON' : 'Manuel',
                      highlight: autoTts,
                      onTap: () => _toggleAutoTts(autoTts),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 22),

              // 3. Grille des modules
              const Text(
                'Modules & Fonctionnalités',
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  color: HomePage.kSecondary,
                ),
              ),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (context, constraints) {
                  final crossAxisCount = constraints.maxWidth >= 660 ? 3 : 2;
                  final aspectRatio = constraints.maxWidth >= 660 ? 1.38 : 1.12;
                  return GridView.count(
                    crossAxisCount: crossAxisCount,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    childAspectRatio: aspectRatio,
                    children: [
                      _buildModuleCard(
                        icon: Icons.auto_awesome,
                        accent: HomePage.kPrimary,
                        title: 'Chatbot RAG',
                        subtitle: 'Texte, dictée STT, caméra & voix IA',
                        badge: 'IA',
                        onTap: () => Navigator.pushNamed(context, '/rag_chat'),
                      ),
                      _buildModuleCard(
                        icon: Icons.map_outlined,
                        accent: const Color(0xFF0284C7),
                        title: 'Campus & GPS',
                        subtitle: 'Carte des 18 sites & le plus proche',
                        badge: 'GPS',
                        onTap: () => _selectTab(1),
                      ),
                      _buildModuleCard(
                        icon: Icons.nfc,
                        accent: const Color(0xFF7C3AED),
                        title: 'Badge NFC',
                        subtitle: nfcActive
                            ? '${profile?.niveau ?? '5A'} ${profile?.filiere ?? 'IIR'} activé'
                            : 'Écrire ou simuler votre carte',
                        badge: nfcActive ? 'Actif' : 'NDEF',
                        onTap: () => _selectTab(2),
                      ),
                      _buildModuleCard(
                        icon: Icons.bluetooth_searching,
                        accent: const Color(0xFF2563EB),
                        title: 'Bluetooth BLE',
                        subtitle: 'Détecter les balises des salles',
                        badge: 'BLE',
                        onTap: () => _selectTab(3),
                      ),
                      _buildModuleCard(
                        icon: Icons.hub_outlined,
                        accent: const Color(0xFFD97706),
                        title: 'Graphe Qdrant',
                        subtitle: 'Explorer les vecteurs & brochures',
                        badge: 'DB',
                        onTap: _openQdrantVisualizer,
                      ),
                      _buildModuleCard(
                        icon: autoTts ? Icons.volume_up : Icons.volume_off,
                        accent: autoTts
                            ? HomePage.kPrimary
                            : HomePage.kOnSurfaceMuted,
                        title: 'Lecture vocale',
                        subtitle: autoTts
                            ? 'Auto-lecture activée (edge-tts)'
                            : 'Cliquer pour activer la voix auto',
                        badge: autoTts ? 'ON' : 'OFF',
                        onTap: () => _toggleAutoTts(autoTts),
                      ),
                    ],
                  );
                },
              ),

              const SizedBox(height: 18),

              // 4. Carte Profil / Résumé étudiant
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: HomePage.kSurfaceCard,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: HomePage.kOutline),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: nfcActive
                            ? HomePage.kPrimaryContainer
                            : HomePage.kSurfaceMuted,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        nfcActive
                            ? Icons.badge_outlined
                            : Icons.info_outline,
                        color: nfcActive
                            ? HomePage.kPrimary
                            : HomePage.kOnSurfaceMuted,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            nfcActive
                                ? 'Carte Étudiant Synchronisée'
                                : 'Activez votre badge NFC',
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: HomePage.kSecondary,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            nfcActive
                                ? 'Matricule : ${profile?.matricule ?? '-'} • CIN : ${profile?.cin ?? '-'} • ${profile?.niveau ?? '5A'} ${profile?.filiere ?? 'IIR'}'
                                : 'Enregistrez votre filière, matricule et CIN pour personnaliser les suggestions du chatbot.',
                            style: const TextStyle(
                              fontSize: 12,
                              color: HomePage.kOnSurfaceMuted,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: () => _selectTab(2),
                      style: TextButton.styleFrom(
                        foregroundColor: HomePage.kPrimary,
                      ),
                      child: Text(nfcActive ? 'Voir' : 'Configurer'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStatusChip({
    required IconData icon,
    required String label,
    required String value,
    required bool highlight,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
        decoration: BoxDecoration(
          color: HomePage.kSurfaceCard,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: highlight
                ? HomePage.kPrimary.withValues(alpha: 0.35)
                : HomePage.kOutline,
          ),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 18,
              color: highlight ? HomePage.kPrimary : HomePage.kOnSurfaceMuted,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 10.5,
                      color: HomePage.kOnSurfaceMuted,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: HomePage.kSecondary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildModuleCard({
    required IconData icon,
    required Color accent,
    required String title,
    required String subtitle,
    required String badge,
    required VoidCallback onTap,
  }) {
    return Material(
      color: HomePage.kSurfaceCard,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: HomePage.kOutline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(icon, color: accent, size: 21),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: HomePage.kSurfaceMuted,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      badge,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: accent,
                      ),
                    ),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: HomePage.kSecondary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: HomePage.kOnSurfaceMuted,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDrawerItem({
    required IconData icon,
    required IconData activeIcon,
    required String title,
    required VoidCallback onTap,
    bool isSelected = false,
    bool isDestructive = false,
  }) {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: isSelected
                ? HomePage.kPrimaryContainer.withValues(alpha: 0.7)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Icon(
                isSelected ? activeIcon : icon,
                size: 20,
                color: isDestructive
                    ? HomePage.kError
                    : (isSelected
                        ? HomePage.kPrimary
                        : HomePage.kOnSurfaceMuted),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: isDestructive
                        ? HomePage.kError
                        : (isSelected
                            ? HomePage.kSecondary
                            : HomePage.kOnSurfaceMuted),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
