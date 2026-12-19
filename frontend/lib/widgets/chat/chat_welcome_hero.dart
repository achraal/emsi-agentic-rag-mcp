import 'package:flutter/material.dart';
import '../../services/student_profile_service.dart';
import 'chat_theme.dart';

class ChatWelcomeHero extends StatelessWidget {
  final ValueChanged<String> onSelectSuggestion;

  const ChatWelcomeHero({super.key, required this.onSelectSuggestion});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: StudentProfileService.instance,
      builder: (context, _) {
        final profile = StudentProfileService.instance.profile;
        final nfcActive = profile?.nfcActivated ?? false;

        final suggestions = <(IconData, String)>[
          if (nfcActive)
            (
              Icons.nfc,
              'Quels sont les débouchés et modules de la filière ${profile?.filiere ?? 'IIR'} ?',
            ),
          (
            Icons.school_outlined,
            'Quelles sont les filières et options proposées à l\'EMSI ?',
          ),
          (
            Icons.badge_outlined,
            'Qui est le Directeur Général de l\'EMSI ?',
          ),
          (
            Icons.hub_outlined,
            'Programme et débouchés de l\'option IIR',
          ),
          (
            Icons.domain_outlined,
            'Quels sont les campus de l\'EMSI au Maroc ?',
          ),
        ];

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: ChatTheme.kSurfaceCard,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: ChatTheme.kOutline),
              boxShadow: [
                BoxShadow(
                  color: ChatTheme.kSecondary.withValues(alpha: 0.03),
                  blurRadius: 10,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: ChatTheme.kPrimaryContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.auto_awesome,
                          color: ChatTheme.kPrimary, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Bienvenue sur EMSI Assistant',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: ChatTheme.kSecondary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            nfcActive
                                ? 'Badge NFC actif (${profile?.niveau ?? '5A'} ${profile?.filiere ?? 'IIR'}). Posez une question à l’écrit, à l’oral ou avec la caméra.'
                                : 'Agent multimodal avec mémoire conversationnelle, recherche MCP et vérification anti-hallucination par LLM-as-a-Judge.',
                            style: const TextStyle(
                              fontSize: 12.5,
                              height: 1.4,
                              color: ChatTheme.kOnSurfaceMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Divider(height: 1, color: ChatTheme.kOutline),
                ),
                const Row(
                  children: [
                    Icon(Icons.tips_and_updates_outlined,
                        size: 15, color: ChatTheme.kPrimary),
                    SizedBox(width: 6),
                    Text(
                      'SUGGESTIONS RAPIDES',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                        color: ChatTheme.kSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ...suggestions.map(
                  (item) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: InkWell(
                      onTap: () => onSelectSuggestion(item.$2),
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 11),
                        decoration: BoxDecoration(
                          color: ChatTheme.kSurfaceMuted,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: ChatTheme.kOutline),
                        ),
                        child: Row(
                          children: [
                            Icon(item.$1, size: 18, color: ChatTheme.kPrimary),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                item.$2,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: ChatTheme.kSecondary,
                                ),
                              ),
                            ),
                            const Icon(
                              Icons.arrow_forward,
                              size: 16,
                              color: ChatTheme.kOnSurfaceMuted,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
