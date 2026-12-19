import 'package:flutter/material.dart';
import '../../services/chat_history_service.dart';
import 'chat_theme.dart';

class ChatHistoryDrawer extends StatelessWidget {
  final List<ChatSessionMeta> sessions;
  final String? activeSessionId;
  final VoidCallback onNewChat;
  final ValueChanged<String> onSelectSession;

  const ChatHistoryDrawer({
    super.key,
    required this.sessions,
    required this.activeSessionId,
    required this.onNewChat,
    required this.onSelectSession,
  });

  String _formatSessionDate(DateTime dt) {
    final now = DateTime.now();
    final isToday =
        dt.year == now.year && dt.month == now.month && dt.day == now.day;
    final yesterday = now.subtract(const Duration(days: 1));
    final isYesterday = dt.year == yesterday.year &&
        dt.month == yesterday.month &&
        dt.day == yesterday.day;

    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');

    if (isToday) return "Aujourd'hui • $hh:$mm";
    if (isYesterday) return "Hier • $hh:$mm";
    final dd = dt.day.toString().padLeft(2, '0');
    final mo = dt.month.toString().padLeft(2, '0');
    return '$dd/$mo/${dt.year}';
  }

  @override
  Widget build(BuildContext context) {
    return Drawer(
      width: 304,
      backgroundColor: ChatTheme.kSurfaceCard,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.horizontal(right: Radius.circular(20)),
      ),
      child: SafeArea(
        child: Column(
          children: [
            // En-tête stylisé
            Container(
              padding: const EdgeInsets.fromLTRB(16, 16, 10, 14),
              decoration: const BoxDecoration(
                color: ChatTheme.kSurfaceCard,
                border: Border(bottom: BorderSide(color: ChatTheme.kOutline)),
              ),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: ChatTheme.kPrimaryContainer,
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(
                        color: ChatTheme.kPrimary.withValues(alpha: 0.25),
                      ),
                    ),
                    child: const Icon(
                      Icons.history_rounded,
                      color: ChatTheme.kPrimary,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Historique',
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: ChatTheme.kSecondary,
                          ),
                        ),
                        Text(
                          sessions.isEmpty
                              ? 'Aucune session'
                              : '${sessions.length} discussion${sessions.length > 1 ? 's' : ''}',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: ChatTheme.kOnSurfaceMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 20,
                      color: ChatTheme.kOnSurfaceMuted,
                    ),
                    tooltip: 'Fermer',
                  ),
                ],
              ),
            ),

            // Actions rapides (Nouveau chat + Retour accueil)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
              child: Column(
                children: [
                  SizedBox(
                    width: double.infinity,
                    height: 42,
                    child: ElevatedButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        onNewChat();
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: ChatTheme.kPrimary,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: const Icon(Icons.add_rounded, size: 19),
                      label: const Text(
                        'Nouvelle discussion',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Material(
                    color: ChatTheme.kSurfaceMuted,
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () {
                        Navigator.pop(context);
                        if (Navigator.canPop(context)) {
                          Navigator.pop(context);
                        } else {
                          Navigator.pushReplacementNamed(context, '/home');
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: ChatTheme.kOutline),
                        ),
                        child: const Row(
                          children: [
                            Icon(
                              Icons.home_outlined,
                              size: 18,
                              color: ChatTheme.kSecondary,
                            ),
                            SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                "Retour à l'accueil",
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: ChatTheme.kSecondary,
                                ),
                              ),
                            ),
                            Icon(
                              Icons.chevron_right_rounded,
                              size: 18,
                              color: ChatTheme.kOnSurfaceMuted,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Libellé de section
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'DISCUSSIONS RÉCENTES',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                    color: ChatTheme.kOnSurfaceMuted,
                  ),
                ),
              ),
            ),

            // Liste des sessions
            Expanded(
              child: sessions.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 52,
                              height: 52,
                              decoration: const BoxDecoration(
                                color: ChatTheme.kSurfaceMuted,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.chat_bubble_outline_rounded,
                                size: 24,
                                color: ChatTheme.kOnSurfaceMuted,
                              ),
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              'Aucune discussion enregistrée',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: ChatTheme.kSecondary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'Vos échanges avec EMSI Assistant apparaîtront ici.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: ChatTheme.kOnSurfaceMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
                      itemCount: sessions.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 6),
                      itemBuilder: (ctx, idx) {
                        final s = sessions[idx];
                        final isSelected = s.id == activeSessionId;

                        return Material(
                          color: isSelected
                              ? ChatTheme.kPrimaryContainer
                              : ChatTheme.kSurface,
                          borderRadius: BorderRadius.circular(12),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () {
                              Navigator.pop(context);
                              if (!isSelected) onSelectSession(s.id);
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 10),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isSelected
                                      ? ChatTheme.kPrimary.withValues(alpha: 0.45)
                                      : ChatTheme.kOutline,
                                  width: isSelected ? 1.2 : 1,
                                ),
                              ),
                              child: Row(
                                children: [
                                  // Barre d'accent active
                                  Container(
                                    width: 3,
                                    height: 28,
                                    margin: const EdgeInsets.only(right: 9),
                                    decoration: BoxDecoration(
                                      color: isSelected
                                          ? ChatTheme.kPrimary
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                  ),
                                  Icon(
                                    isSelected
                                        ? Icons.chat_bubble_rounded
                                        : Icons.chat_bubble_outline_rounded,
                                    size: 16,
                                    color: isSelected
                                        ? ChatTheme.kPrimary
                                        : ChatTheme.kOnSurfaceMuted,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          s.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: isSelected
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                            color: isSelected
                                                ? ChatTheme.kOnPrimaryContainer
                                                : ChatTheme.kSecondary,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          _formatSessionDate(s.updatedAt),
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            color: isSelected
                                                ? ChatTheme.kOnPrimaryContainer
                                                    .withValues(alpha: 0.75)
                                                : ChatTheme.kOnSurfaceMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),

            // Pied de page discret
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: const BoxDecoration(
                color: ChatTheme.kSurfaceMuted,
                border: Border(top: BorderSide(color: ChatTheme.kOutline)),
              ),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.storage_rounded,
                      size: 13, color: ChatTheme.kOnSurfaceMuted),
                  SizedBox(width: 6),
                  Text(
                    'EMSI Assistant • Mémoire SQLite',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w500,
                      color: ChatTheme.kOnSurfaceMuted,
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
}
