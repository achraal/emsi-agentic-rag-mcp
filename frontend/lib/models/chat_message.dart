import 'dart:typed_data';

class ChatMessage {
  final String id;
  String text;
  final bool isUser;
  final DateTime timestamp;
  final Uint8List? imageBytes;
  final String? imageUrl;
  Duration? responseDuration;
  List<String> agentTraces;

  ChatMessage({
    String? id,
    required this.text,
    required this.isUser,
    this.imageBytes,
    this.imageUrl,
    this.responseDuration,
    List<String>? agentTraces,
    DateTime? timestamp,
  })  : id = id ?? '${DateTime.now().microsecondsSinceEpoch}',
        agentTraces = agentTraces ?? [],
        timestamp = timestamp ?? DateTime.now();
}
