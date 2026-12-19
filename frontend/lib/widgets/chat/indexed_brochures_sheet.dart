import 'package:flutter/material.dart';
import 'chat_theme.dart';

class IndexedBrochuresSheet extends StatelessWidget {
  const IndexedBrochuresSheet({super.key});

  static void show(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: ChatTheme.kSurfaceCard,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => const IndexedBrochuresSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(
                color: const Color(0xFFCBD5E1),
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
          Row(
            children: [
              const Icon(Icons.library_books_outlined,
                  color: ChatTheme.kPrimary, size: 22),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Index Documentaire & Serveurs MCP',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: ChatTheme.kSecondary,
                  ),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close,
                    size: 20, color: ChatTheme.kOnSurfaceMuted),
              ),
            ],
          ),
          const Text(
            'Architecture Agentic LangGraph + MCP (Qdrant bge-m3 + CLIP + LLM-as-a-Judge) :',
            style: TextStyle(fontSize: 12, color: ChatTheme.kOnSurfaceMuted),
          ),
          const SizedBox(height: 14),
          _buildTile(
            icon: Icons.picture_as_pdf_outlined,
            title: 'Brochure Officielle EMSI',
            subtitle: 'Filières d\'ingénieur, campus, admissions & gouvernance',
          ),
          const SizedBox(height: 10),
          _buildTile(
            icon: Icons.picture_as_pdf_outlined,
            title: 'Option IIR (Ingénierie Informatique & Réseaux)',
            subtitle: 'Programme S8-S10, modules Cloud, IA, Cybersécurité & débouchés',
          ),
          const SizedBox(height: 10),
          _buildTile(
            icon: Icons.psychology_outlined,
            title: 'Mémoire Session & Audit Judge',
            subtitle: 'Suivi multi-tours SQLite via MCP & vérification anti-hallucination',
          ),
        ],
      ),
    );
  }

  Widget _buildTile({
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: ChatTheme.kSurfaceMuted,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: ChatTheme.kOutline),
      ),
      child: Row(
        children: [
          Icon(icon, color: ChatTheme.kPrimary, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: ChatTheme.kSecondary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 11,
                    color: ChatTheme.kOnSurfaceMuted,
                  ),
                ),
              ],
            ),
          ),
          Container(
            width: 8,
            height: 8,
            decoration: const BoxDecoration(
              color: ChatTheme.kPrimary,
              shape: BoxShape.circle,
            ),
          ),
        ],
      ),
    );
  }
}
