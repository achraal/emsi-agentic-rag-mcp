import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../services/voice_service.dart';
import 'chat_theme.dart';

class ChatInputDock extends StatelessWidget {
  final TextEditingController controller;
  final Uint8List? selectedImageBytes;
  final bool isLoading;
  final VoidCallback onPickGallery;
  final VoidCallback onOpenCamera;
  final VoidCallback onClearImage;
  final VoidCallback onSend;
  final VoidCallback onStop;

  const ChatInputDock({
    super.key,
    required this.controller,
    required this.selectedImageBytes,
    required this.isLoading,
    required this.onPickGallery,
    required this.onOpenCamera,
    required this.onClearImage,
    required this.onSend,
    required this.onStop,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(
        14,
        10,
        14,
        10 + MediaQuery.of(context).padding.bottom,
      ),
      decoration: const BoxDecoration(
        color: ChatTheme.kSurface,
        border: Border(top: BorderSide(color: ChatTheme.kOutline)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (selectedImageBytes != null)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: ChatTheme.kSurfaceCard,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: ChatTheme.kOutline),
              ),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.memory(
                      selectedImageBytes!,
                      height: 52,
                      width: 52,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Image prête pour analyse CLIP',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: ChatTheme.kSecondary,
                          ),
                        ),
                        Text(
                          'Ajoutez une question ou envoyez directement',
                          style: TextStyle(
                            fontSize: 11,
                            color: ChatTheme.kOnSurfaceMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: onClearImage,
                    icon: const Icon(Icons.close,
                        size: 18, color: ChatTheme.kOnSurfaceMuted),
                  ),
                ],
              ),
            ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            decoration: BoxDecoration(
              color: ChatTheme.kSurfaceCard,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: ChatTheme.kOutline),
              boxShadow: [
                BoxShadow(
                  color: ChatTheme.kSecondary.withValues(alpha: 0.06),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              children: [
                // Galerie
                IconButton(
                  onPressed: isLoading ? null : onPickGallery,
                  icon: const Icon(Icons.photo_library_outlined,
                      color: ChatTheme.kOnSurfaceMuted, size: 20),
                  tooltip: 'Importer depuis la galerie',
                ),
                // Caméra temps réel
                IconButton(
                  onPressed: isLoading ? null : onOpenCamera,
                  icon: const Icon(Icons.camera_alt_outlined,
                      color: ChatTheme.kOnSurfaceMuted, size: 20),
                  tooltip: 'Prendre une photo (webcam / caméra)',
                ),
                Expanded(
                  child: TextField(
                    controller: controller,
                    style: const TextStyle(
                        fontSize: 14, color: ChatTheme.kSecondary),
                    decoration: const InputDecoration(
                      hintText: 'Question écrite, vocale ou photo...',
                      hintStyle: TextStyle(
                          color: ChatTheme.kOnSurfaceMuted, fontSize: 13.5),
                      border: InputBorder.none,
                      contentPadding:
                          EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                    ),
                    onSubmitted: (_) => isLoading ? null : onSend(),
                  ),
                ),
                // Micro Dictée STT (100 % Dart)
                ListenableBuilder(
                  listenable: VoiceService.instance,
                  builder: (_, __) {
                    final listening = VoiceService.instance.isListening;
                    return IconButton(
                      onPressed: isLoading
                          ? null
                          : () => VoiceService.instance.toggleListening(
                                onResult: (text) {
                                  controller.text = text;
                                  controller.selection =
                                      TextSelection.fromPosition(
                                    TextPosition(offset: controller.text.length),
                                  );
                                },
                              ),
                      icon: Icon(
                        listening ? Icons.mic : Icons.mic_none,
                        color: listening
                            ? ChatTheme.kError
                            : ChatTheme.kOnSurfaceMuted,
                        size: 21,
                      ),
                      tooltip: listening
                          ? 'Arrêter la dictée'
                          : 'Dicter une question (français)',
                    );
                  },
                ),
                const SizedBox(width: 2),
                SizedBox(
                  width: 40,
                  height: 40,
                  child: ElevatedButton(
                    onPressed: isLoading ? onStop : onSend,
                    style: ElevatedButton.styleFrom(
                      backgroundColor:
                          isLoading ? ChatTheme.kSecondary : ChatTheme.kPrimary,
                      foregroundColor: Colors.white,
                      padding: EdgeInsets.zero,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Icon(
                      isLoading
                          ? Icons.stop_rounded
                          : Icons.arrow_upward_rounded,
                      size: 20,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Icon(Icons.verified_user_outlined,
                        size: 13, color: ChatTheme.kPrimary),
                    SizedBox(width: 4),
                    Text(
                      'Agentic MCP • STT Dart • TTS',
                      style: TextStyle(
                          fontSize: 10.5, color: ChatTheme.kOnSurfaceMuted),
                    ),
                  ],
                ),
                Text(
                  '19 Campus',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: ChatTheme.kOnSurfaceMuted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
