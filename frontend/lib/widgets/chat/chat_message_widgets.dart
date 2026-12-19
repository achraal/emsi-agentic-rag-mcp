import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import '../../models/chat_message.dart';
import '../../services/voice_service.dart';
import '../../utils/chat_markdown_utils.dart';
import 'chat_theme.dart';

class UserMessageBubble extends StatelessWidget {
  final ChatMessage msg;
  const UserMessageBubble({super.key, required this.msg});

  @override
  Widget build(BuildContext context) {
    final hasMemoryImg = msg.imageBytes != null;
    final hasNetworkImg = msg.imageUrl != null && msg.imageUrl!.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Container(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.84,
          ),
          padding: const EdgeInsets.all(14),
          decoration: const BoxDecoration(
            color: ChatTheme.kPrimary,
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(18),
              topRight: Radius.circular(4),
              bottomLeft: Radius.circular(18),
              bottomRight: Radius.circular(18),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (hasMemoryImg || hasNetworkImg) ...[
                Stack(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: hasMemoryImg
                          ? Image.memory(
                              msg.imageBytes!,
                              height: 145,
                              width: double.infinity,
                              fit: BoxFit.cover,
                            )
                          : Image.network(
                              msg.imageUrl!,
                              height: 145,
                              width: double.infinity,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => const SizedBox(
                                height: 90,
                                child: Center(
                                  child: Text(
                                    'Image indisponible',
                                    style: TextStyle(
                                        color: Colors.white70, fontSize: 12),
                                  ),
                                ),
                              ),
                            ),
                    ),
                    Positioned(
                      bottom: 8,
                      left: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: ChatTheme.kSecondary.withValues(alpha: 0.8),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.photo_camera,
                                size: 12, color: Colors.white),
                            SizedBox(width: 4),
                            Text(
                              'Image jointe',
                              style:
                                  TextStyle(color: Colors.white, fontSize: 10),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                if (msg.text.isNotEmpty) const SizedBox(height: 10),
              ],
              if (msg.text.isNotEmpty)
                Text(
                  msg.text,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    height: 1.4,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              ChatMarkdownUtils.formatTime(msg.timestamp),
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: ChatTheme.kOnSurfaceMuted,
              ),
            ),
            const SizedBox(width: 4),
            const Icon(Icons.done_all, size: 14, color: ChatTheme.kPrimary),
          ],
        ),
      ],
    );
  }
}

class AssistantMessageCard extends StatelessWidget {
  final ChatMessage msg;
  final bool isStreamingCurrent;
  final String liveStepStatus;
  final Animation<double> pulseAnimation;
  final ValueChanged<String> onCopy;

  const AssistantMessageCard({
    super.key,
    required this.msg,
    required this.isStreamingCurrent,
    required this.liveStepStatus,
    required this.pulseAnimation,
    required this.onCopy,
  });

  @override
  Widget build(BuildContext context) {
    final extractedImageUrl = isStreamingCurrent
        ? null
        : ChatMarkdownUtils.extractImageUrl(msg.text);
    final citations = isStreamingCurrent
        ? const <String>[]
        : ChatMarkdownUtils.extractCitations(msg.text);
    final displayText = isStreamingCurrent
        ? msg.text
        : ChatMarkdownUtils.stripImageMarkdown(msg.text);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 32,
          height: 32,
          margin: const EdgeInsets.only(top: 2),
          decoration: BoxDecoration(
            color: ChatTheme.kPrimary,
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Icon(Icons.school, color: Colors.white, size: 17),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: ChatTheme.kSurfaceCard,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: ChatTheme.kOutline),
              boxShadow: [
                BoxShadow(
                  color: ChatTheme.kSecondary.withValues(alpha: 0.03),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // En-tête : streaming ou actions Copier / Écouter TTS
                Row(
                  children: [
                    if (isStreamingCurrent) ...[
                      FadeTransition(
                        opacity: pulseAnimation,
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(
                            color: ChatTheme.kPrimary,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          liveStepStatus.isNotEmpty
                              ? liveStepStatus
                              : 'Planification MCP & Audit Judge...',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: ChatTheme.kPrimary,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ] else ...[
                      const Text(
                        'EMSI Assistant',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: ChatTheme.kSecondary,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: ChatTheme.kPrimaryContainer,
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(
                            color: ChatTheme.kPrimary.withValues(alpha: 0.2),
                          ),
                        ),
                        child: const Text(
                          'Judge Vérifié',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: ChatTheme.kOnPrimaryContainer,
                          ),
                        ),
                      ),
                      const Spacer(),
                      if (displayText.isNotEmpty) ...[
                        // Bouton Écouter / Stop (phonon:fr via FastAPI /tts)
                        ListenableBuilder(
                          listenable: VoiceService.instance,
                          builder: (_, __) {
                            final voice = VoiceService.instance;
                            final isThis = voice.speakingMessageId == msg.id;
                            final isLoading = isThis && voice.isLoadingAudio;
                            final isSpeaking = isThis && voice.isSpeaking;

                            return InkWell(
                              onTap: () =>
                                  voice.speak(displayText, messageId: msg.id),
                              borderRadius: BorderRadius.circular(6),
                              child: Padding(
                                padding: const EdgeInsets.all(4),
                                child: isLoading
                                    ? const SizedBox(
                                        width: 15,
                                        height: 15,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: ChatTheme.kPrimary,
                                        ),
                                      )
                                    : Icon(
                                        isSpeaking
                                            ? Icons.stop_circle_outlined
                                            : Icons.volume_up_outlined,
                                        size: 17,
                                        color: isSpeaking
                                            ? ChatTheme.kPrimary
                                            : ChatTheme.kOnSurfaceMuted,
                                      ),
                              ),
                            );
                          },
                        ),
                        const SizedBox(width: 4),
                        InkWell(
                          onTap: () => onCopy(displayText),
                          borderRadius: BorderRadius.circular(6),
                          child: const Padding(
                            padding: EdgeInsets.all(4),
                            child: Icon(
                              Icons.content_copy,
                              size: 15,
                              color: ChatTheme.kOnSurfaceMuted,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: Divider(height: 1, color: ChatTheme.kOutline),
                ),

                // Corps du message
                if (isStreamingCurrent)
                  Text(
                    displayText.isEmpty
                        ? '${liveStepStatus.isNotEmpty ? liveStepStatus : "Exécution du graphe LangGraph & outils MCP..."} ▋'
                        : '$displayText ▋',
                    style: const TextStyle(
                      color: ChatTheme.kSecondary,
                      fontSize: 14,
                      height: 1.45,
                    ),
                  )
                else
                  MarkdownBody(
                    data: displayText,
                    selectable: true,
                    styleSheet: MarkdownStyleSheet(
                      p: const TextStyle(
                        color: ChatTheme.kSecondary,
                        fontSize: 14,
                        height: 1.45,
                      ),
                      strong: const TextStyle(
                        color: ChatTheme.kSecondary,
                        fontWeight: FontWeight.w700,
                      ),
                      listBullet: const TextStyle(
                        color: ChatTheme.kPrimary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),

                // Aperçu image / schéma associé
                if (extractedImageUrl != null && extractedImageUrl.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  InkWell(
                    onTap: () => ChatLightboxDialog.show(
                      context,
                      extractedImageUrl,
                      caption: citations.isNotEmpty
                          ? citations.first
                          : 'Extrait Brochure EMSI',
                    ),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      decoration: BoxDecoration(
                        color: ChatTheme.kSurfaceMuted,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: ChatTheme.kOutline),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Image.network(
                        extractedImageUrl,
                        height: 170,
                        width: double.infinity,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const Padding(
                          padding: EdgeInsets.all(16),
                          child: Text(
                            'Aperçu indisponible',
                            style: TextStyle(
                                fontSize: 12, color: ChatTheme.kOnSurfaceMuted),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],

                // Footer : Sources, traces & durée
                if (!isStreamingCurrent) ...[
                  const Padding(
                    padding: EdgeInsets.only(top: 12, bottom: 8),
                    child: Divider(height: 1, color: ChatTheme.kOutline),
                  ),
                  if (citations.isNotEmpty) ...[
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: citations
                          .map(
                            (src) => Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 9, vertical: 4),
                              decoration: BoxDecoration(
                                color: ChatTheme.kPrimaryContainer,
                                borderRadius: BorderRadius.circular(99),
                                border: Border.all(
                                  color: ChatTheme.kPrimary
                                      .withValues(alpha: 0.25),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.verified,
                                      size: 12, color: ChatTheme.kPrimary),
                                  const SizedBox(width: 4),
                                  Text(
                                    src,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: ChatTheme.kOnPrimaryContainer,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                          .toList(),
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (msg.agentTraces.isNotEmpty)
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: ChatTheme.kSurfaceMuted,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: ChatTheme.kOutline),
                      ),
                      child: Text(
                        msg.agentTraces.join(' → '),
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: ChatTheme.kOnSurfaceMuted,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        msg.responseDuration != null
                            ? '${ChatMarkdownUtils.formatTime(msg.timestamp)} • ${ChatMarkdownUtils.formatDuration(msg.responseDuration!)}'
                            : ChatMarkdownUtils.formatTime(msg.timestamp),
                        style: const TextStyle(
                          fontSize: 11,
                          color: ChatTheme.kOnSurfaceMuted,
                        ),
                      ),
                      const Text(
                        'EMSI Agentic RAG v3.0',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: ChatTheme.kOnSurfaceMuted,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class ChatLightboxDialog {
  ChatLightboxDialog._();

  static void show(BuildContext context, String imageUrl,
      {String caption = 'Extrait documentaire EMSI'}) {
    showDialog(
      context: context,
      barrierColor: ChatTheme.kSecondary.withValues(alpha: 0.9),
      builder: (ctx) => Dialog(
        backgroundColor: ChatTheme.kSecondary,
        insetPadding: const EdgeInsets.all(14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: Color(0xFF334155)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Aperçu Documentaire RAG',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Icons.close, color: Colors.white),
                  ),
                ],
              ),
            ),
            Container(
              color: Colors.black,
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(context).size.height * 0.58,
              ),
              child: InteractiveViewer(
                minScale: 0.8,
                maxScale: 4.0,
                child: Image.network(imageUrl, fit: BoxFit.contain),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                caption,
                style: const TextStyle(color: Colors.white, fontSize: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
