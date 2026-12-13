import 'dart:convert';
import 'package:http/http.dart' as http;

class ChatSessionMeta {
  final String id;
  final String title;
  final DateTime updatedAt;

  ChatSessionMeta({
    required this.id,
    required this.title,
    required this.updatedAt,
  });

  factory ChatSessionMeta.fromJson(Map<String, dynamic> json) => ChatSessionMeta(
        id: json['id'].toString(),
        title: json['title'].toString(),
        updatedAt: DateTime.tryParse(json['updatedAt'].toString()) ?? DateTime.now(),
      );
}

class ChatHistoryService {
  /// Récupère la liste des sessions directement depuis SQLite via FastAPI (/sessions)
  Future<List<ChatSessionMeta>> fetchSessions(String baseUrl, {String prefix = 'flutter_'}) async {
    final resp = await http.get(Uri.parse('$baseUrl/sessions?prefix=$prefix'));
    if (resp.statusCode != 200) return [];
    final data = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    final list = (data['sessions'] as List<dynamic>? ?? []);
    return list.map((e) => ChatSessionMeta.fromJson(e as Map<String, dynamic>)).toList();
  }

  /// Récupère les messages d'une session depuis FastAPI (/history/{session_id})
  Future<List> fetchSessionMessages(
    String baseUrl,
    String sessionId,
  ) async {
    final resp = await http.get(Uri.parse('$baseUrl/history/$sessionId'));
    if (resp.statusCode != 200) return [];
    final data = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    final msgs = (data['messages'] as List<dynamic>? ?? []);
    return msgs
        .map((m) => {
              'role': m['role']?.toString() ?? 'user',
              'content': m['content']?.toString() ?? '',
              'image_url': m['image_url']?.toString() ?? '',
        })
        .toList();
  }
}
