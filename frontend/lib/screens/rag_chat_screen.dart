import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/chat_message.dart';
import '../services/chat_history_service.dart';
import '../services/student_profile_service.dart';
import '../services/voice_service.dart';
import '../utils/chat_markdown_utils.dart';
import '../widgets/camera_capture_dialog.dart';
import '../widgets/chat/chat_history_drawer.dart';
import '../widgets/chat/chat_input_dock.dart';
import '../widgets/chat/chat_message_widgets.dart';
import '../widgets/chat/chat_theme.dart';
import '../widgets/chat/chat_welcome_hero.dart';
import '../widgets/chat/indexed_brochures_sheet.dart';

class RagChatScreen extends StatefulWidget {
  const RagChatScreen({super.key});

  @override
  State<RagChatScreen> createState() => _RagChatScreenState();
}

class _RagChatScreenState extends State<RagChatScreen>
    with SingleTickerProviderStateMixin {
  final ChatHistoryService _historyService = ChatHistoryService();
  final List<ChatMessage> _messages = [];
  List<ChatSessionMeta> _sessions = [];
  String? _activeSessionId;
  bool _isLoadingHistory = false;
  String _liveStepStatus = '';

  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final ImagePicker _picker = ImagePicker();

  bool _isLoading = false;
  Uint8List? _selectedImageBytes;
  http.Client? _activeClient;
  StreamSubscription<String>? _streamSub;
  Stopwatch? _activeStopwatch;

  late final AnimationController _pulseController;
  late final String baseUrl = dotenv.env['RAG_API_URL']!;

  // Préfixe isolé par compte Supabase
  String get _sessionPrefix {
    final userId = Supabase.instance.client.auth.currentUser?.id;
    return userId != null ? 'flutter_${userId}_' : 'flutter_guest_';
  }

  String _generateSessionId() =>
      '$_sessionPrefix${DateTime.now().millisecondsSinceEpoch}';

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);
    _initPersistentHistory();
    StudentProfileService.instance.loadProfile();
  }

  @override
  void dispose() {
    _streamSub?.cancel();
    _activeClient?.close();
    VoiceService.instance.stopSpeaking();
    _pulseController.dispose();
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _initPersistentHistory() async {
    final sessions =
        await _historyService.fetchSessions(baseUrl, prefix: _sessionPrefix);
    if (!mounted) return;
    setState(() {
      _sessions = sessions;
      _activeSessionId = _generateSessionId();
    });
  }

  Future<void> _loadMessagesForSession(String sessionId) async {
    setState(() => _isLoadingHistory = true);
    try {
      final rawMsgs =
          await _historyService.fetchSessionMessages(baseUrl, sessionId);
      if (!mounted) return;
      final restored = <ChatMessage>[];
      for (final m in rawMsgs) {
        final rawImgUrl = (m['image_url'] as String?)?.trim();
        restored.insert(
          0,
          ChatMessage(
            text: m['content'] ?? '',
            isUser: m['role'] == 'user',
            imageUrl: (rawImgUrl != null && rawImgUrl.isNotEmpty)
                ? rawImgUrl
                : null,
          ),
        );
      }
      setState(() {
        _activeSessionId = sessionId;
        _messages
          ..clear()
          ..addAll(restored);
        _isLoadingHistory = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isLoadingHistory = false);
    }
  }

  void _showToast(String message, {IconData icon = Icons.info_outline}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: ChatTheme.kSecondary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: Color(0xFF334155)),
          ),
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 92),
          duration: const Duration(seconds: 2),
          content: Row(
            children: [
              Icon(icon, color: ChatTheme.kPrimary, size: 18),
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

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          0.0,
          duration: const Duration(milliseconds: 80),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _copyToClipboard(String text) {
    final clean = ChatMarkdownUtils.stripImageMarkdown(text).trim();
    if (clean.isEmpty) return;
    Clipboard.setData(ClipboardData(text: clean));
    _showToast('Réponse copiée', icon: Icons.check_circle);
  }

  Future<void> _startNewChat() async {
    if (_isLoading) return;
    await VoiceService.instance.stopSpeaking();
    final updatedSessions =
        await _historyService.fetchSessions(baseUrl, prefix: _sessionPrefix);
    if (!mounted) return;
    setState(() {
      _messages.clear();
      _selectedImageBytes = null;
      _controller.clear();
      _activeSessionId = _generateSessionId();
      _sessions = updatedSessions;
    });
    _showToast('Nouvelle discussion démarrée');
  }

  Future<void> _confirmClearHistory() async {
    if (_isLoading || _messages.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: ChatTheme.kSurfaceCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Fermer cette discussion ?',
          style: TextStyle(
              color: ChatTheme.kSecondary, fontWeight: FontWeight.w700),
        ),
        content: const Text(
          'L\'écran actuel sera réinitialisé pour démarrer une nouvelle conversation.',
          style: TextStyle(color: ChatTheme.kOnSurfaceMuted, fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: ChatTheme.kError),
            child: const Text('Réinitialiser'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) await _startNewChat();
  }

  Future<void> _pickImageFromGallery() async {
    if (_isLoading) return;
    try {
      final XFile? picked = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 80,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      setState(() => _selectedImageBytes = bytes);
      _showToast('Photo jointe : ${picked.name}',
          icon: Icons.photo_library_outlined);
    } catch (e) {
      _showToast('Erreur sélection image : $e', icon: Icons.error_outline);
    }
  }

  Future<void> _openCameraCapture() async {
    if (_isLoading) return;
    final bytes = await CameraCaptureDialog.show(context);
    if (bytes != null && mounted) {
      setState(() => _selectedImageBytes = bytes);
      _showToast('Photo capturée avec la caméra', icon: Icons.camera_alt);
    }
  }

  void _stopGeneration() {
    _liveStepStatus = '';
    _streamSub?.cancel();
    _activeClient?.close();
    _activeStopwatch?.stop();
    if (!mounted) return;
    setState(() {
      if (_messages.isNotEmpty && !_messages.first.isUser) {
        if (_messages.first.text.trim().isEmpty) {
          _messages.first.text = 'Génération interrompue.';
        }
        _messages.first.responseDuration = _activeStopwatch?.elapsed;
      }
      _isLoading = false;
    });
    _showToast('Génération suspendue');
  }

  Future<void> _sendMessage([String? presetQuestion]) async {
    if (presetQuestion != null) _controller.text = presetQuestion;
    final text = _controller.text.trim();
    final imageToSend = _selectedImageBytes;
    if ((text.isEmpty && imageToSend == null) || _isLoading) return;

    await VoiceService.instance.stopSpeaking();

    final now = DateTime.now();
    final stopwatch = Stopwatch()..start();
    _activeStopwatch = stopwatch;

    setState(() {
      _messages.insert(
        0,
        ChatMessage(
          text: text,
          isUser: true,
          imageBytes: imageToSend,
          timestamp: now,
        ),
      );
      _messages.insert(0, ChatMessage(text: '', isUser: false, timestamp: now));
      _liveStepStatus = 'Démarrage du graphe LangGraph...';
      _isLoading = true;
      _selectedImageBytes = null;
    });

    _controller.clear();
    _scrollToBottom();

    final client = http.Client();
    _activeClient = client;

    try {
      final request = http.Request('POST', Uri.parse('$baseUrl/ask/stream'));
      request.headers['Content-Type'] = 'application/json';
      request.headers['Accept'] = 'text/plain';

      final sessionId = _activeSessionId ?? _generateSessionId();
      _activeSessionId = sessionId;

      request.body = jsonEncode({
        'question': text,
        'session_id': sessionId,
        'channel': 'flutter',
        if (imageToSend != null) 'image_base64': base64Encode(imageToSend),
      });

      final response = await client.send(request);
      if (response.statusCode != 200) {
        stopwatch.stop();
        if (!mounted) return;
        setState(() {
          _messages.first.text = 'Erreur serveur (${response.statusCode})';
          _messages.first.responseDuration = stopwatch.elapsed;
          _isLoading = false;
        });
        client.close();
        return;
      }

      final parsedTraces = (response.headers['x-rag-retrieved'] ?? '')
          .split('|')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      if (mounted && parsedTraces.isNotEmpty) {
        setState(() => _messages.first.agentTraces = parsedTraces);
      }

      String answerAcc = '';
      _streamSub = response.stream
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .listen(
        (String line) {
          if (!mounted) return;
          if (line.startsWith('[[STEP]] ')) {
            final stepLabel = line.replaceFirst('[[STEP]] ', '').trim();
            setState(() {
              _liveStepStatus = stepLabel;
              if (!stepLabel.endsWith('...') &&
                  !_messages.first.agentTraces.contains(stepLabel)) {
                _messages.first.agentTraces = [
                  ..._messages.first.agentTraces,
                  stepLabel,
                ];
              }
            });
          } else if (line.startsWith('[[ANSWER]] ')) {
            answerAcc = line.replaceFirst('[[ANSWER]] ', '');
            setState(() {
              _liveStepStatus = '';
              _messages.first.text = answerAcc;
            });
            _scrollToBottom();
          } else if (answerAcc.isNotEmpty) {
            answerAcc += '\n$line';
            setState(() => _messages.first.text = answerAcc);
            _scrollToBottom();
          }
        },
        onDone: () async {
          stopwatch.stop();
          client.close();

          // Démarre immédiatement la lecture vocale si auto_tts est actif
          final autoTts =
              StudentProfileService.instance.profile?.autoTts ?? false;
          if (autoTts && _messages.isNotEmpty && !_messages.first.isUser) {
            final reply = _messages.first;
            final cleanText = ChatMarkdownUtils.stripImageMarkdown(reply.text);
            if (cleanText.isNotEmpty) {
              unawaited(
                VoiceService.instance.speak(cleanText, messageId: reply.id),
              );
            }
          }

          if (mounted) {
            setState(() {
              _messages.first.responseDuration = stopwatch.elapsed;
              _liveStepStatus = '';
              _isLoading = false;
            });
          }

          // Rafraîchit la liste des sessions en arrière-plan sans bloquer la voix
          final updatedSessions = await _historyService.fetchSessions(
            baseUrl,
            prefix: _sessionPrefix,
          );
          if (!mounted) return;
          setState(() => _sessions = updatedSessions);
        },
        onError: (_) {
          stopwatch.stop();
          if (!mounted) return;
          setState(() {
            _messages.first.text += '\n[Erreur de connexion lors du streaming]';
            _messages.first.responseDuration = stopwatch.elapsed;
            _liveStepStatus = '';
            _isLoading = false;
          });
          client.close();
        },
      );
    } catch (_) {
      _liveStepStatus = '';
      stopwatch.stop();
      if (!mounted) return;
      setState(() {
        _messages.first.text = 'Impossible de joindre le serveur FastAPI.';
        _messages.first.responseDuration = stopwatch.elapsed;
        _isLoading = false;
      });
      client.close();
    }
  }

  PreferredSizeWidget _buildTopAppBar() {
    return AppBar(
      backgroundColor: ChatTheme.kSurfaceCard,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      titleSpacing: 16,
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(1),
        child: Container(height: 1, color: ChatTheme.kOutline),
      ),
      title: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'EMSI Assistant',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: ChatTheme.kSecondary,
            ),
          ),
          Text(
            'LangGraph • MCP • LLM-as-a-Judge',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: ChatTheme.kOnSurfaceMuted,
            ),
          ),
        ],
      ),
      actions: [
        ListenableBuilder(
          listenable: StudentProfileService.instance,
          builder: (_, __) {
            final autoTts =
                StudentProfileService.instance.profile?.autoTts ?? false;
            return IconButton(
              icon: Icon(
                autoTts ? Icons.volume_up : Icons.volume_off_outlined,
                size: 21,
                color: autoTts ? ChatTheme.kPrimary : ChatTheme.kOnSurfaceMuted,
              ),
              tooltip: autoTts
                  ? 'Lecture vocale auto : ON'
                  : 'Lecture vocale auto : OFF',
              onPressed: () async {
                final next = !autoTts;
                try {
                  await StudentProfileService.instance.updateAutoTts(next);
                  _showToast(
                    next
                        ? 'Lecture vocale automatique activée'
                        : 'Lecture vocale automatique désactivée',
                    icon: next ? Icons.volume_up : Icons.volume_off_outlined,
                  );
                } catch (e) {
                  _showToast('Erreur Supabase : $e', icon: Icons.error_outline);
                }
              },
            );
          },
        ),
        IconButton(
          icon: const Icon(Icons.menu_book_outlined,
              size: 21, color: ChatTheme.kOnSurfaceMuted),
          tooltip: 'Brochures indexées',
          onPressed: () => IndexedBrochuresSheet.show(context),
        ),
        IconButton(
          icon: const Icon(Icons.edit_square,
              size: 20, color: ChatTheme.kOnSurfaceMuted),
          tooltip: 'Nouvelle conversation',
          onPressed: _isLoading ? null : _startNewChat,
        ),
        if (_messages.isNotEmpty)
          IconButton(
            icon: const Icon(Icons.delete_outline,
                size: 20, color: ChatTheme.kOnSurfaceMuted),
            tooltip: 'Supprimer l\'historique',
            onPressed: _isLoading ? null : _confirmClearHistory,
          ),
        const SizedBox(width: 4),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (Navigator.canPop(context)) {
          Navigator.pop(context);
        } else {
          Navigator.pushReplacementNamed(context, '/home');
        }
      },
      child: Scaffold(
        backgroundColor: ChatTheme.kSurface,
        appBar: _buildTopAppBar(),
        drawer: ChatHistoryDrawer(
          sessions: _sessions,
          activeSessionId: _activeSessionId,
          onNewChat: _startNewChat,
          onSelectSession: _loadMessagesForSession,
        ),
        body: Column(
          children: [
            Expanded(
              child: _isLoadingHistory
                  ? const Center(
                      child:
                          CircularProgressIndicator(color: ChatTheme.kPrimary))
                  : _messages.isEmpty
                      ? ChatWelcomeHero(
                          onSelectSuggestion: (q) => _sendMessage(q),
                        )
                      : ListView.builder(
                          controller: _scrollController,
                          reverse: true,
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
                          itemCount: _messages.length,
                          itemBuilder: (context, index) {
                            final msg = _messages[index];
                            final isStreamingCurrent =
                                !msg.isUser && index == 0 && _isLoading;

                            return Padding(
                              padding: const EdgeInsets.only(bottom: 16),
                              child: msg.isUser
                                  ? UserMessageBubble(msg: msg)
                                  : AssistantMessageCard(
                                      msg: msg,
                                      isStreamingCurrent: isStreamingCurrent,
                                      liveStepStatus: _liveStepStatus,
                                      pulseAnimation: _pulseController,
                                      onCopy: _copyToClipboard,
                                    ),
                            );
                          },
                        ),
            ),
            ChatInputDock(
              controller: _controller,
              selectedImageBytes: _selectedImageBytes,
              isLoading: _isLoading,
              onPickGallery: _pickImageFromGallery,
              onOpenCamera: _openCameraCapture,
              onClearImage: () => setState(() => _selectedImageBytes = null),
              onSend: () => _sendMessage(),
              onStop: _stopGeneration,
            ),
          ],
        ),
      ),
    );
  }
}



// import 'dart:async';
// import 'dart:convert';
// import 'dart:typed_data';
// import 'package:flutter/material.dart';
// import 'package:flutter/services.dart';
// import 'package:flutter_dotenv/flutter_dotenv.dart';
// import 'package:http/http.dart' as http;
// import 'package:flutter_markdown/flutter_markdown.dart';
// import 'package:image_picker/image_picker.dart';
// import 'package:supabase_flutter/supabase_flutter.dart';
// import '../services/chat_history_service.dart';


// class ChatMessage {
//   String text;
//   final bool isUser;
//   final DateTime timestamp;
//   final Uint8List? imageBytes;
//   final String? imageUrl;
//   Duration? responseDuration;
//   List<String> agentTraces;

//   ChatMessage({
//     required this.text,
//     required this.isUser,
//     this.imageBytes,
// 	this.imageUrl,
//     this.responseDuration,
//     List<String>? agentTraces,
//     DateTime? timestamp,
//   })  : agentTraces = agentTraces ?? [],
//         timestamp = timestamp ?? DateTime.now();
// }

// class RagChatScreen extends StatefulWidget {
//   const RagChatScreen({super.key});

//   @override
//   State<RagChatScreen> createState() => _RagChatScreenState();
// }

// class _RagChatScreenState extends State<RagChatScreen>
//     with SingleTickerProviderStateMixin {
//   // Design Tokens
//   static const Color kPrimary = Color(0xFF007A3D);
//   static const Color kPrimaryContainer = Color(0xFFECFDF5);
//   static const Color kOnPrimaryContainer = Color(0xFF064E3B);
//   static const Color kSecondary = Color(0xFF0F172A);
//   static const Color kSurface = Color(0xFFF8FAFC);
//   static const Color kSurfaceCard = Color(0xFFFFFFFF);
//   static const Color kSurfaceMuted = Color(0xFFF1F5F9);
//   static const Color kOnSurfaceMuted = Color(0xFF475569);
//   static const Color kOutline = Color(0xFFE2E8F0);
//   static const Color kError = Color(0xFFDC2626);

//   final ChatHistoryService _historyService = ChatHistoryService();
//   final List<ChatMessage> _messages = [];
//   List<ChatSessionMeta> _sessions = [];
//   String? _activeSessionId;
//   bool _isLoadingHistory = false;
//   String _liveStepStatus = '';

//   final TextEditingController _controller = TextEditingController();
//   final ScrollController _scrollController = ScrollController();
//   final ImagePicker _picker = ImagePicker();

//   bool _isLoading = false;
//   Uint8List? _selectedImageBytes;
//   http.Client? _activeClient;
//   StreamSubscription<String>? _streamSub;
//   Stopwatch? _activeStopwatch;

//   late final AnimationController _pulseController;
//   late final String baseUrl = dotenv.env['RAG_API_URL']!;

//   String _generateSessionId() {
//     final userId = Supabase.instance.client.auth.currentUser?.id;
//     final suffix = DateTime.now().millisecondsSinceEpoch;
//     return userId != null ? 'flutter_${userId}_$suffix' : 'flutter_guest_$suffix';
//   }

//   @override
//   void initState() {
//     super.initState();
//     _pulseController = AnimationController(
//       vsync: this,
//       duration: const Duration(milliseconds: 1100),
//     )..repeat(reverse: true);
//     _initPersistentHistory();
//   }
  
//    Future<void> _initPersistentHistory() async {
//     final sessions = await _historyService.fetchSessions(baseUrl);
//     if (!mounted) return;
//     setState(() {
//       _sessions = sessions;
//       _activeSessionId = _generateSessionId();
//     });
//   }

//   Future<void> _loadMessagesForSession(String sessionId) async {
//     setState(() => _isLoadingHistory = true);
//     try {
//       final rawMsgs = await _historyService.fetchSessionMessages(baseUrl, sessionId);
//       if (!mounted) return;
//       final restored = <ChatMessage>[];
//       // Le ListView a reverse: true, donc le message le plus récent est à l'index 0
//       for (final m in rawMsgs) {
//         final rawImgUrl = (m['image_url'] as String?)?.trim();
//         restored.insert(
//           0,
//           ChatMessage(
//             text: m['content'] ?? '',
//             isUser: m['role'] == 'user',
//             imageUrl: (rawImgUrl != null && rawImgUrl.isNotEmpty) ? rawImgUrl : null,
//           ),
//         );
//       }

//       setState(() {
//         _activeSessionId = sessionId;
//         _messages
//           ..clear()
//           ..addAll(restored);
//         _isLoadingHistory = false;
//       });
//     } catch (_) {
//       if (mounted) setState(() => _isLoadingHistory = false);
//     }
//   }


//   @override
//   void dispose() {
//     _streamSub?.cancel();
//     _activeClient?.close();
//     _pulseController.dispose();
//     _controller.dispose();
//     _scrollController.dispose();
//     super.dispose();
//   }

//   String _formatTime(DateTime dt) {
//     final hours = dt.hour.toString().padLeft(2, '0');
//     final minutes = dt.minute.toString().padLeft(2, '0');
//     return '$hours:$minutes';
//   }

//   String _formatDuration(Duration d) {
//     if (d.inSeconds < 60) {
//       return '${(d.inMilliseconds / 1000).toStringAsFixed(1)}s';
//     }
//     final mins = d.inMinutes;
//     final secs = d.inSeconds % 60;
//     return '${mins}m ${secs}s';
//   }

//   void _showToast(String message, {IconData icon = Icons.info_outline}) {
//     if (!mounted) return;
//     ScaffoldMessenger.of(context)
//       ..hideCurrentSnackBar()
//       ..showSnackBar(
//         SnackBar(
//           behavior: SnackBarBehavior.floating,
//           backgroundColor: kSecondary,
//           shape: RoundedRectangleBorder(
//             borderRadius: BorderRadius.circular(12),
//             side: const BorderSide(color: Color(0xFF334155)),
//           ),
//           margin: const EdgeInsets.fromLTRB(16, 0, 16, 92),
//           duration: const Duration(seconds: 2),
//           content: Row(
//             children: [
//               Icon(icon, color: kPrimary, size: 18),
//               const SizedBox(width: 8),
//               Expanded(
//                 child: Text(
//                   message,
//                   style: const TextStyle(
//                     color: Colors.white,
//                     fontSize: 12,
//                     fontWeight: FontWeight.w600,
//                   ),
//                 ),
//               ),
//             ],
//           ),
//         ),
//       );
//   }

//   void _scrollToBottom() {
//     WidgetsBinding.instance.addPostFrameCallback((_) {
//       if (_scrollController.hasClients) {
//         _scrollController.animateTo(
//           0.0,
//           duration: const Duration(milliseconds: 80),
//           curve: Curves.easeOut,
//         );
//       }
//     });
//   }

//   void _copyToClipboard(String text) {
//     final clean = _stripImageMarkdown(text).trim();
//     if (clean.isEmpty) return;
//     Clipboard.setData(ClipboardData(text: clean));
//     _showToast('Réponse copiée dans le presse-papiers', icon: Icons.check_circle);
//   }

//    Future<void> _startNewChat() async {
//     if (_isLoading) return;
//     final newId = _generateSessionId();
//     final updatedSessions = await _historyService.fetchSessions(baseUrl);
//     if (!mounted) return;
//     setState(() {
//       _messages.clear();
//       _selectedImageBytes = null;
//       _controller.clear();
//       _activeSessionId = newId;
//       _sessions = updatedSessions;
//     });
//     _showToast('Nouvelle discussion démarrée');
//   }

//   Future<void> _confirmClearHistory() async {
//     if (_isLoading || _messages.isEmpty) return;

//     final confirmed = await showDialog<bool>(
//       context: context,
//       builder: (ctx) => AlertDialog(
//         backgroundColor: kSurfaceCard,
//         shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
//         title: const Text(
//           'Fermer cette discussion ?',
//           style: TextStyle(color: kSecondary, fontWeight: FontWeight.w700),
//         ),
//         content: const Text(
//           'L\'écran actuel sera réinitialisé pour démarrer une nouvelle conversation.',
//           style: TextStyle(color: kOnSurfaceMuted, fontSize: 14),
//         ),
//         actions: [
//           TextButton(
//             onPressed: () => Navigator.pop(ctx, false),
//             child: const Text('Annuler', style: TextStyle(color: kOnSurfaceMuted)),
//           ),
//           TextButton(
//             onPressed: () => Navigator.pop(ctx, true),
//             style: TextButton.styleFrom(foregroundColor: kError),
//             child: const Text('Réinitialiser', style: TextStyle(fontWeight: FontWeight.w600)),
//           ),
//         ],
//       ),
//     );

//     if (confirmed == true && mounted) {
//       await _startNewChat();
//     }
//   }



//   void _showIndexedBrochuresSheet() {
//     showModalBottomSheet(
//       context: context,
//       backgroundColor: kSurfaceCard,
//       shape: const RoundedRectangleBorder(
//         borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
//       ),
//       builder: (ctx) => Padding(
//         padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
//         child: Column(
//           mainAxisSize: MainAxisSize.min,
//           crossAxisAlignment: CrossAxisAlignment.start,
//           children: [
//             Center(
//               child: Container(
//                 width: 40,
//                 height: 4,
//                 margin: const EdgeInsets.only(bottom: 16),
//                 decoration: BoxDecoration(
//                   color: const Color(0xFFCBD5E1),
//                   borderRadius: BorderRadius.circular(99),
//                 ),
//               ),
//             ),
//             Row(
//               children: [
//                 const Icon(Icons.library_books_outlined, color: kPrimary, size: 22),
//                 const SizedBox(width: 8),
//                 const Expanded(
//                   child: Text(
//                     'Index Documentaire & Serveurs MCP',
//                     style: TextStyle(
//                       fontSize: 16,
//                       fontWeight: FontWeight.w700,
//                       color: kSecondary,
//                     ),
//                   ),
//                 ),
//                 IconButton(
//                   onPressed: () => Navigator.pop(ctx),
//                   icon: const Icon(Icons.close, size: 20, color: kOnSurfaceMuted),
//                 ),
//               ],
//             ),
//             const Text(
//               'Architecture Agentic LangGraph + MCP (Qdrant bge-m3 + CLIP + LLM-as-a-Judge) :',
//               style: TextStyle(fontSize: 12, color: kOnSurfaceMuted),
//             ),
//             const SizedBox(height: 14),
//             _buildBrochureTile(
//               icon: Icons.picture_as_pdf_outlined,
//               title: 'Brochure Officielle EMSI',
//               subtitle: 'Filières d\'ingénieur, 19 campus, admissions & gouvernance',
//             ),
//             const SizedBox(height: 10),
//             _buildBrochureTile(
//               icon: Icons.picture_as_pdf_outlined,
//               title: 'Option IIR (Ingénierie Informatique & Réseaux)',
//               subtitle: 'Programme S8-S10, modules Cloud, IA, Cybersécurité & débouchés',
//             ),
//             const SizedBox(height: 10),
//             _buildBrochureTile(
//               icon: Icons.psychology_outlined,
//               title: 'Mémoire Session & Audit Judge',
//               subtitle: 'Suivi multi-tours SQLite via MCP & vérification anti-hallucination',
//             ),
//           ],
//         ),
//       ),
//     );
//   }

//   Widget _buildBrochureTile({
//     required IconData icon,
//     required String title,
//     required String subtitle,
//   }) {
//     return Container(
//       padding: const EdgeInsets.all(12),
//       decoration: BoxDecoration(
//         color: kSurfaceMuted,
//         borderRadius: BorderRadius.circular(14),
//         border: Border.all(color: kOutline),
//       ),
//       child: Row(
//         children: [
//           Icon(icon, color: kPrimary, size: 22),
//           const SizedBox(width: 10),
//           Expanded(
//             child: Column(
//               crossAxisAlignment: CrossAxisAlignment.start,
//               children: [
//                 Text(
//                   title,
//                   style: const TextStyle(
//                     fontSize: 13,
//                     fontWeight: FontWeight.w600,
//                     color: kSecondary,
//                   ),
//                 ),
//                 const SizedBox(height: 2),
//                 Text(
//                   subtitle,
//                   style: const TextStyle(fontSize: 11, color: kOnSurfaceMuted),
//                 ),
//               ],
//             ),
//           ),
//           Container(
//             width: 8,
//             height: 8,
//             decoration: const BoxDecoration(color: kPrimary, shape: BoxShape.circle),
//           ),
//         ],
//       ),
//     );
//   }

//   Future<void> _pickImage() async {
//     if (_isLoading) return;
//     try {
//       final XFile? picked = await _picker.pickImage(
//         source: ImageSource.gallery,
//         maxWidth: 1024,
//         maxHeight: 1024,
//         imageQuality: 80,
//       );
//       if (picked != null) {
//         final bytes = await picked.readAsBytes();
//         if (!mounted) return;
//         setState(() {
//           _selectedImageBytes = bytes;
//         });
//         _showToast('Photo jointe : ${picked.name}', icon: Icons.photo_camera_outlined);
//       }
//     } catch (e) {
//       _showToast('Erreur sélection image : $e', icon: Icons.error_outline);
//     }
//   }

//   void _stopGeneration() {
// 	_liveStepStatus = '';
//     _streamSub?.cancel();
//     _activeClient?.close();
//     _activeStopwatch?.stop();
//     if (!mounted) return;
//     setState(() {
//       if (_messages.isNotEmpty && !_messages.first.isUser) {
//         if (_messages.first.text.trim().isEmpty) {
//           _messages.first.text = 'Génération interrompue.';
//         }
//         _messages.first.responseDuration = _activeStopwatch?.elapsed;
//       }
//       _isLoading = false;
//     });
//     _showToast('Génération suspendue');
//   }

//   Future<void> _sendMessage([String? presetQuestion]) async {
//     if (presetQuestion != null) {
//       _controller.text = presetQuestion;
//     }
//     final text = _controller.text.trim();
//     final imageToSend = _selectedImageBytes;

//     if ((text.isEmpty && imageToSend == null) || _isLoading) return;

//     final now = DateTime.now();
//     final stopwatch = Stopwatch()..start();
//     _activeStopwatch = stopwatch;

//     setState(() {
//       _messages.insert(
//         0,
//         ChatMessage(
//           text: text,
//           isUser: true,
//           imageBytes: imageToSend,
//           timestamp: now,
//         ),
//       );
//       _messages.insert(
//         0,
//         ChatMessage(text: '', isUser: false, timestamp: now),
//       );
// 	  _liveStepStatus = 'Démarrage du graphe LangGraph...';
//       _isLoading = true;
//       _selectedImageBytes = null;
//     });

//     _controller.clear();
//     _scrollToBottom();

//     final client = http.Client();
//     _activeClient = client;

//     try {
//       final request = http.Request('POST', Uri.parse('$baseUrl/ask/stream'));
//       request.headers['Content-Type'] = 'application/json';
//       request.headers['Accept'] = 'text/plain';

//       final sessionId = _activeSessionId ?? _generateSessionId();
//       _activeSessionId = sessionId;

//       final Map<String, dynamic> payload = {
//         'question': text,
//         'session_id': sessionId,
//         'channel': 'flutter',
//         if (imageToSend != null) 'image_base64': base64Encode(imageToSend),
//       };

//       request.body = jsonEncode(payload);

//       final response = await client.send(request);

//       if (response.statusCode == 200) {
//         // Extraction des traces d'exécution LangGraph / MCP / Judge depuis le header
//         final rawTracesHeader = response.headers['x-rag-retrieved'] ?? '';
//         final parsedTraces = rawTracesHeader
//             .split('|')
//             .map((e) => e.trim())
//             .where((e) => e.isNotEmpty)
//             .toList();

//         if (mounted && parsedTraces.isNotEmpty) {
//           setState(() {
//             _messages.first.agentTraces = parsedTraces;
//           });
//         }

//         String answerAcc = '';

// 		_streamSub = response.stream
// 			.transform(const Utf8Decoder(allowMalformed: true))
// 			.transform(const LineSplitter())
// 			.listen(
// 		  (String line) {
// 			if (!mounted) return;
// 			if (line.startsWith('[[STEP]] ')) {
// 			  final stepLabel = line.replaceFirst('[[STEP]] ', '').trim();
// 			  setState(() {
// 				_liveStepStatus = stepLabel;
// 				if (!stepLabel.endsWith('...') &&
// 					!_messages.first.agentTraces.contains(stepLabel)) {
// 				  _messages.first.agentTraces = [
// 					..._messages.first.agentTraces,
// 					stepLabel,
// 				  ];
// 				}
// 			  });
// 			} else if (line.startsWith('[[ANSWER]] ')) {
// 			  answerAcc = line.replaceFirst('[[ANSWER]] ', '');
// 			  setState(() {
// 				_liveStepStatus = '';
// 				_messages.first.text = answerAcc;
// 			  });
// 			  _scrollToBottom();
// 			} else if (answerAcc.isNotEmpty) {
// 			  answerAcc += '\n$line';
// 			  setState(() {
// 				_messages.first.text = answerAcc;
// 			  });
// 			  _scrollToBottom();
// 			}
// 		  },
// 		  onDone: () async {
// 			stopwatch.stop();
// 			final updatedSessions = await _historyService.fetchSessions(baseUrl);
// 			if (!mounted) return;
// 			setState(() {
// 			  _messages.first.responseDuration = stopwatch.elapsed;
// 			  _sessions = updatedSessions;
// 			  _liveStepStatus = '';
// 			  _isLoading = false;
// 			});
// 			client.close();
// 		  },
// 		  onError: (error) {
// 			stopwatch.stop();
// 			if (!mounted) return;
// 			setState(() {
// 			  _messages.first.text +=
// 				  '\n[Erreur de connexion lors du streaming]';
// 			  _messages.first.responseDuration = stopwatch.elapsed;
// 			  _liveStepStatus = '';
// 			  _isLoading = false;
// 			});
// 			client.close();
// 		  },
// 		);
//       } else {
//         stopwatch.stop();
//         if (!mounted) return;
//         setState(() {
//           _messages.first.text = 'Erreur serveur (${response.statusCode})';
//           _messages.first.responseDuration = stopwatch.elapsed;
//           _isLoading = false;
//         });
//         client.close();
//       }
//     } catch (e) {
// 	  _liveStepStatus = '';
//       stopwatch.stop();
//       if (!mounted) return;
//       setState(() {
//         _messages.first.text = 'Impossible de joindre le serveur FastAPI.';
//         _messages.first.responseDuration = stopwatch.elapsed;
//         _isLoading = false;
//       });
//       client.close();
//     }
//   }

//   // Extrait l'URL de l'image markdown ![Image](http://...) générée par le backend
//   String? _extractImageUrl(String markdownText) {
//     final match = RegExp(r'!\[[^\]]*\]\(([^)]+)\)').firstMatch(markdownText);
//     return match?.group(1)?.trim();
//   }

//   // Retire le tag ![Image](...) et la ligne *Source : ...* du texte principal pour un affichage structuré
//   String _stripImageMarkdown(String markdownText) {
//     return markdownText
//         .replaceAll(RegExp(r'\n*!\[[^\]]*\]\(([^)]+)\)\n*'), '\n')
//         .replaceAll(RegExp(r'\n*\*Source\s*:\s*[^*]+\*\s*$'), '')
//         .trim();
//   }

//   // Détecte les citations de brochures (ex: Brochure-EMSI.pdf (Page 5) ou Brochure-EMSI.pdf p.5)
//   List<String> _extractCitations(String text) {
//     final matches = RegExp(
//       r'([A-Za-z0-9_-]+\.pdf(?:\s*(?:\(Page\s*\d+\)|p\.\s*\d+(?:[,\-]\d+)*))?)',
//       caseSensitive: false,
//     ).allMatches(text);
//     final seen = <String>{};
//     for (final m in matches) {
//       final label = m.group(1)?.trim();
//       if (label != null && label.isNotEmpty) {
//         seen.add(label);
//       }
//     }
//     return seen.toList();
//   }

//   void _openLightbox(String imageUrl, {String caption = 'Extrait documentaire EMSI'}) {
//     showDialog(
//       context: context,
//       barrierColor: kSecondary.withValues(alpha: 0.9),
//       builder: (ctx) => Dialog(
//         backgroundColor: kSecondary,
//         insetPadding: const EdgeInsets.all(14),
//         shape: RoundedRectangleBorder(
//           borderRadius: BorderRadius.circular(20),
//           side: const BorderSide(color: Color(0xFF334155)),
//         ),
//         child: Column(
//           mainAxisSize: MainAxisSize.min,
//           children: [
//             Padding(
//               padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
//               child: Row(
//                 children: [
//                   const Expanded(
//                     child: Column(
//                       crossAxisAlignment: CrossAxisAlignment.start,
//                       children: [
//                         Text(
//                           'Aperçu Documentaire RAG',
//                           style: TextStyle(
//                             color: Colors.white,
//                             fontSize: 15,
//                             fontWeight: FontWeight.w700,
//                           ),
//                         ),
//                         SizedBox(height: 2),
//                         Text(
//                           'Pincez ou double-cliquez pour zoomer',
//                           style: TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
//                         ),
//                       ],
//                     ),
//                   ),
//                   IconButton(
//                     onPressed: () => Navigator.pop(ctx),
//                     style: IconButton.styleFrom(
//                       backgroundColor: const Color(0xFF1E293B),
//                       foregroundColor: Colors.white,
//                     ),
//                     icon: const Icon(Icons.close, size: 18),
//                   ),
//                 ],
//               ),
//             ),
//             const Divider(height: 1, color: Color(0xFF1E293B)),
//             Container(
//               color: Colors.black,
//               constraints: BoxConstraints(
//                 maxHeight: MediaQuery.of(context).size.height * 0.58,
//               ),
//               child: InteractiveViewer(
//                 minScale: 0.8,
//                 maxScale: 4.0,
//                 child: Image.network(
//                   imageUrl,
//                   fit: BoxFit.contain,
//                   errorBuilder: (_, __, ___) => const Padding(
//                     padding: EdgeInsets.all(32),
//                     child: Text(
//                       'Impossible de charger l\'image.',
//                       style: TextStyle(color: Colors.white70),
//                     ),
//                   ),
//                 ),
//               ),
//             ),
//             Padding(
//               padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
//               child: Row(
//                 children: [
//                   const Icon(Icons.verified_outlined, color: kPrimary, size: 18),
//                   const SizedBox(width: 8),
//                   Expanded(
//                     child: Text(
//                       caption,
//                       style: const TextStyle(
//                         color: Colors.white,
//                         fontSize: 12,
//                         fontWeight: FontWeight.w500,
//                       ),
//                       overflow: TextOverflow.ellipsis,
//                     ),
//                   ),
//                 ],
//               ),
//             ),
//           ],
//         ),
//       ),
//     );
//   }

//   @override
//   Widget build(BuildContext context) {
//     return PopScope(
//       canPop: false,
//       onPopInvokedWithResult: (didPop, _) {
//         if (didPop) return;
//         if (Navigator.canPop(context)) {
//           Navigator.pop(context);
//         } else {
//           Navigator.pushReplacementNamed(context, '/home');
//         }
//       },
//       child: Scaffold(
//         backgroundColor: kSurface,
//         appBar: _buildTopAppBar(),
//         drawer: _buildHistoryDrawer(),
//         body: Column(
//           children: [
//             Expanded(
//               child: _isLoadingHistory
//                   ? const Center(child: CircularProgressIndicator(color: kPrimary))
//                   : _messages.isEmpty
//                       ? _buildWelcomeHero()
//                       : ListView.builder(
//                           controller: _scrollController,
//                           reverse: true,
//                           padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
//                           itemCount: _messages.length,
//                           itemBuilder: (context, index) {
//                             final msg = _messages[index];
//                             final isStreamingCurrent =
//                                 !msg.isUser && index == 0 && _isLoading;

//                             return Padding(
//                               padding: const EdgeInsets.only(bottom: 16),
//                               child: msg.isUser
//                                   ? _buildUserBubble(msg)
//                                   : _buildAssistantCard(msg, isStreamingCurrent),
//                             );
//                           },
//                         ),
//             ),
//             _buildBottomInputDock(),
//           ],
//         ),
//       ),
//     );
//   }

//   Widget _buildHistoryDrawer() {
//     return Drawer(
//       backgroundColor: kSurfaceCard,
//       child: SafeArea(
//         child: Column(
//           children: [
//             Padding(
//               padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
//               child: Row(
//                 children: [
//                   const Icon(Icons.history, color: kPrimary, size: 22),
//                   const SizedBox(width: 8),
//                   const Expanded(
//                     child: Text(
//                       'Historique des chats',
//                       style: TextStyle(
//                         fontSize: 16,
//                         fontWeight: FontWeight.w700,
//                         color: kSecondary,
//                       ),
//                     ),
//                   ),
//                   IconButton(
//                     onPressed: () {
//                       Navigator.pop(context);
//                       _startNewChat();
//                     },
//                     icon: const Icon(Icons.add_circle_outline, color: kPrimary),
//                     tooltip: 'Nouveau chat',
//                   ),
//                 ],
//               ),
//             ),
//             const Divider(height: 1, color: kOutline),
//             Padding(
//               padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
//               child: ListTile(
//                 dense: true,
//                 tileColor: kSurfaceMuted,
//                 shape: RoundedRectangleBorder(
//                   borderRadius: BorderRadius.circular(12),
//                   side: const BorderSide(color: kOutline),
//                 ),
//                 leading: const Icon(Icons.home_outlined, size: 18, color: kPrimary),
//                 title: const Text(
//                   'Retour à l\'accueil',
//                   style: TextStyle(
//                     fontSize: 13,
//                     fontWeight: FontWeight.w600,
//                     color: kSecondary,
//                   ),
//                 ),
//                 onTap: () {
//                   Navigator.pop(context);
//                   if (Navigator.canPop(context)) {
//                     Navigator.pop(context);
//                   } else {
//                     Navigator.pushReplacementNamed(context, '/home');
//                   }
//                 },
//               ),
//             ),
//             Expanded(
//               child: _sessions.isEmpty
//                   ? const Center(
//                       child: Text(
//                         'Aucune discussion enregistrée',
//                         style: TextStyle(color: kOnSurfaceMuted, fontSize: 13),
//                       ),
//                     )
//                   : ListView.builder(
//                       padding: const EdgeInsets.all(10),
//                       itemCount: _sessions.length,
//                       itemBuilder: (ctx, idx) {
//                         final s = _sessions[idx];
//                         final isSelected = s.id == _activeSessionId;
//                         return Padding(
//                           padding: const EdgeInsets.only(bottom: 6),
//                           child: ListTile(
//                             dense: true,
//                             selected: isSelected,
//                             tileColor: kSurfaceMuted,
//                             selectedTileColor: kPrimaryContainer,
//                             shape: RoundedRectangleBorder(
//                               borderRadius: BorderRadius.circular(12),
//                               side: BorderSide(
//                                 color: isSelected
//                                     ? kPrimary.withValues(alpha: 0.4)
//                                     : kOutline,
//                               ),
//                             ),
//                             leading: Icon(
//                               Icons.chat_bubble_outline,
//                               size: 18,
//                               color: isSelected ? kPrimary : kOnSurfaceMuted,
//                             ),
//                             title: Text(
//                               s.title,
//                               maxLines: 1,
//                               overflow: TextOverflow.ellipsis,
//                               style: TextStyle(
//                                 fontSize: 13,
//                                 fontWeight: isSelected
//                                     ? FontWeight.w700
//                                     : FontWeight.w500,
//                                 color: kSecondary,
//                               ),
//                             ),
//                             onTap: () async {
//                               Navigator.pop(context);
//                               if (!isSelected) {
//                                 await _loadMessagesForSession(s.id);
//                               }
//                             },
//                           ),
//                         );
//                       },
//                     ),
//             ),
//           ],
//         ),
//       ),
//     );
//   }



//   PreferredSizeWidget _buildTopAppBar() {
//     return AppBar(
//       backgroundColor: kSurfaceCard,
//       surfaceTintColor: Colors.transparent,
//       elevation: 0,
//       titleSpacing: 16,
//       bottom: PreferredSize(
//         preferredSize: const Size.fromHeight(1),
//         child: Container(height: 1, color: kOutline),
//       ),
//       title: Row(
//         children: [
//           Stack(
//             clipBehavior: Clip.none,
//             children: [
//               Container(
//                 width: 40,
//                 height: 40,
//                 decoration: BoxDecoration(
//                   color: kPrimaryContainer,
//                   borderRadius: BorderRadius.circular(12),
//                   border: Border.all(color: kPrimary.withValues(alpha: 0.25)),
//                 ),
//                 child: const Icon(Icons.school, color: kPrimary, size: 22),
//               ),
//               Positioned(
//                 bottom: -2,
//                 right: -2,
//                 child: Container(
//                   width: 12,
//                   height: 12,
//                   decoration: BoxDecoration(
//                     color: kPrimary,
//                     shape: BoxShape.circle,
//                     border: Border.all(color: kSurfaceCard, width: 2),
//                   ),
//                 ),
//               ),
//             ],
//           ),
//           const SizedBox(width: 12),
//           Expanded(
//             child: Column(
//               crossAxisAlignment: CrossAxisAlignment.start,
//               children: [
//                 Row(
//                   children: [
//                     const Flexible(
//                       child: Text(
//                         'EMSI Assistant',
//                         style: TextStyle(
//                           fontSize: 16,
//                           fontWeight: FontWeight.w700,
//                           color: kSecondary,
//                           letterSpacing: -0.1,
//                         ),
//                         overflow: TextOverflow.ellipsis,
//                       ),
//                     ),
//                     const SizedBox(width: 6),
//                     Container(
//                       padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
//                       decoration: BoxDecoration(
//                         color: kPrimaryContainer,
//                         borderRadius: BorderRadius.circular(4),
//                         border: Border.all(color: kPrimary.withValues(alpha: 0.25)),
//                       ),
//                       child: const Text(
//                         'AGENTIC MCP',
//                         style: TextStyle(
//                           fontSize: 9.5,
//                           fontWeight: FontWeight.w700,
//                           color: kOnPrimaryContainer,
//                         ),
//                       ),
//                     ),
//                   ],
//                 ),
//                 const SizedBox(height: 1),
//                 const Text(
//                   'LangGraph • MCP • LLM-as-a-Judge',
//                   style: TextStyle(
//                     fontSize: 11,
//                     fontWeight: FontWeight.w500,
//                     color: kOnSurfaceMuted,
//                   ),
//                   overflow: TextOverflow.ellipsis,
//                 ),
//               ],
//             ),
//           ),
//         ],
//       ),
//       actions: [
//         IconButton(
//           icon: const Icon(Icons.menu_book_outlined, size: 21, color: kOnSurfaceMuted),
//           tooltip: 'Brochures indexées',
//           onPressed: _showIndexedBrochuresSheet,
//         ),
//         IconButton(
//           icon: const Icon(Icons.edit_square, size: 20, color: kOnSurfaceMuted),
//           tooltip: 'Nouvelle conversation',
//           onPressed: _isLoading ? null : _startNewChat,
//         ),
//         if (_messages.isNotEmpty)
//           IconButton(
//             icon: const Icon(Icons.delete_outline, size: 20, color: kOnSurfaceMuted),
//             tooltip: 'Supprimer l\'historique',
//             onPressed: _isLoading ? null : _confirmClearHistory,
//           ),
//         const SizedBox(width: 4),
//       ],
//     );
//   }

//   Widget _buildWelcomeHero() {
//     final suggestions = [
//       (Icons.school_outlined, 'Quelles sont les filières et options proposées à l\'EMSI ?'),
//       (Icons.badge_outlined, 'Qui est le Directeur Général de l\'EMSI ?'),
//       (Icons.hub_outlined, 'Programme et débouchés de l\'option IIR'),
//       (Icons.domain_outlined, 'Quels sont les campus de l\'EMSI au Maroc ?'),
//     ];

//     return SingleChildScrollView(
//       padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
//       child: Container(
//         padding: const EdgeInsets.all(20),
//         decoration: BoxDecoration(
//           color: kSurfaceCard,
//           borderRadius: BorderRadius.circular(20),
//           border: Border.all(color: kOutline),
//           boxShadow: [
//             BoxShadow(
//               color: kSecondary.withValues(alpha: 0.03),
//               blurRadius: 10,
//               offset: const Offset(0, 2),
//             ),
//           ],
//         ),
//         child: Column(
//           crossAxisAlignment: CrossAxisAlignment.start,
//           children: [
//             Row(
//               crossAxisAlignment: CrossAxisAlignment.start,
//               children: [
//                 Container(
//                   width: 42,
//                   height: 42,
//                   decoration: BoxDecoration(
//                     color: kPrimaryContainer,
//                     borderRadius: BorderRadius.circular(12),
//                   ),
//                   child: const Icon(Icons.auto_awesome, color: kPrimary, size: 22),
//                 ),
//                 const SizedBox(width: 12),
//                 const Expanded(
//                   child: Column(
//                     crossAxisAlignment: CrossAxisAlignment.start,
//                     children: [
//                       Text(
//                         'Bienvenue sur EMSI Assistant',
//                         style: TextStyle(
//                           fontSize: 16,
//                           fontWeight: FontWeight.w700,
//                           color: kSecondary,
//                         ),
//                       ),
//                       SizedBox(height: 4),
//                       Text(
//                         'Agent multimodal avec mémoire conversationnelle, recherche MCP et vérification anti-hallucination par LLM-as-a-Judge.',
//                         style: TextStyle(
//                           fontSize: 12.5,
//                           height: 1.4,
//                           color: kOnSurfaceMuted,
//                         ),
//                       ),
//                     ],
//                   ),
//                 ),
//               ],
//             ),
//             const Padding(
//               padding: EdgeInsets.symmetric(vertical: 16),
//               child: Divider(height: 1, color: kOutline),
//             ),
//             const Row(
//               children: [
//                 Icon(Icons.tips_and_updates_outlined, size: 15, color: kPrimary),
//                 SizedBox(width: 6),
//                 Text(
//                   'SUGGESTIONS RAPIDES',
//                   style: TextStyle(
//                     fontSize: 11,
//                     fontWeight: FontWeight.w700,
//                     letterSpacing: 0.5,
//                     color: kSecondary,
//                   ),
//                 ),
//               ],
//             ),
//             const SizedBox(height: 10),
//             ...suggestions.map(
//               (item) => Padding(
//                 padding: const EdgeInsets.only(bottom: 8),
//                 child: InkWell(
//                   onTap: () => _sendMessage(item.$2),
//                   borderRadius: BorderRadius.circular(12),
//                   child: Container(
//                     padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
//                     decoration: BoxDecoration(
//                       color: kSurfaceMuted,
//                       borderRadius: BorderRadius.circular(12),
//                       border: Border.all(color: kOutline),
//                     ),
//                     child: Row(
//                       children: [
//                         Icon(item.$1, size: 18, color: kPrimary),
//                         const SizedBox(width: 10),
//                         Expanded(
//                           child: Text(
//                             item.$2,
//                             style: const TextStyle(
//                               fontSize: 13,
//                               fontWeight: FontWeight.w600,
//                               color: kSecondary,
//                             ),
//                           ),
//                         ),
//                         const Icon(
//                           Icons.arrow_forward,
//                           size: 16,
//                           color: kOnSurfaceMuted,
//                         ),
//                       ],
//                     ),
//                   ),
//                 ),
//               ),
//             ),
//           ],
//         ),
//       ),
//     );
//   }

//   Widget _buildUserBubble(ChatMessage msg) {
//     final hasMemoryImg = msg.imageBytes != null;
//     final hasNetworkImg = msg.imageUrl != null && msg.imageUrl!.isNotEmpty;

//     return Column(
//       crossAxisAlignment: CrossAxisAlignment.end,
//       children: [
//         Container(
//           constraints: BoxConstraints(
//             maxWidth: MediaQuery.of(context).size.width * 0.84,
//           ),
//           padding: const EdgeInsets.all(14),
//           decoration: const BoxDecoration(
//             color: kPrimary,
//             borderRadius: BorderRadius.only(
//               topLeft: Radius.circular(18),
//               topRight: Radius.circular(4),
//               bottomLeft: Radius.circular(18),
//               bottomRight: Radius.circular(18),
//             ),
//           ),
//           child: Column(
//             crossAxisAlignment: CrossAxisAlignment.start,
//             mainAxisSize: MainAxisSize.min,
//             children: [
//               if (hasMemoryImg || hasNetworkImg) ...[
//                 Stack(
//                   children: [
//                     ClipRRect(
//                       borderRadius: BorderRadius.circular(12),
//                       child: hasMemoryImg
//                           ? Image.memory(
//                               msg.imageBytes!,
//                               height: 145,
//                               width: double.infinity,
//                               fit: BoxFit.cover,
//                             )
//                           : Image.network(
//                               msg.imageUrl!,
//                               height: 145,
//                               width: double.infinity,
//                               fit: BoxFit.cover,
//                               errorBuilder: (_, __, ___) => const SizedBox(
//                                 height: 90,
//                                 child: Center(
//                                   child: Text(
//                                     'Image indisponible',
//                                     style: TextStyle(color: Colors.white70, fontSize: 12),
//                                   ),
//                                 ),
//                               ),
//                             ),
//                     ),
//                     Positioned(
//                       bottom: 8,
//                       left: 8,
//                       child: Container(
//                         padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
//                         decoration: BoxDecoration(
//                           color: kSecondary.withValues(alpha: 0.8),
//                           borderRadius: BorderRadius.circular(6),
//                         ),
//                         child: const Row(
//                           mainAxisSize: MainAxisSize.min,
//                           children: [
//                             Icon(Icons.photo_camera, size: 12, color: Colors.white),
//                             SizedBox(width: 4),
//                             Text(
//                               'Image jointe',
//                               style: TextStyle(color: Colors.white, fontSize: 10),
//                             ),
//                           ],
//                         ),
//                       ),
//                     ),
//                   ],
//                 ),
//                 if (msg.text.isNotEmpty) const SizedBox(height: 10),
//               ],
//               if (msg.text.isNotEmpty)
//                 Text(
//                   msg.text,
//                   style: const TextStyle(
//                     color: Colors.white,
//                     fontSize: 14,
//                     height: 1.4,
//                   ),
//                 ),
//             ],
//           ),
//         ),
//         const SizedBox(height: 4),
//         Row(
//           mainAxisSize: MainAxisSize.min,
//           children: [
//             Text(
//               _formatTime(msg.timestamp),
//               style: const TextStyle(
//                 fontSize: 11,
//                 fontWeight: FontWeight.w500,
//                 color: kOnSurfaceMuted,
//               ),
//             ),
//             const SizedBox(width: 4),
//             const Icon(Icons.done_all, size: 14, color: kPrimary),
//           ],
//         ),
//       ],
//     );
//   }


//   Widget _buildAssistantCard(ChatMessage msg, bool isStreamingCurrent) {
//     final extractedImageUrl =
//         isStreamingCurrent ? null : _extractImageUrl(msg.text);
//     // Extraction des citations sur le texte complet avant nettoyage
//     final citations =
//         isStreamingCurrent ? const <String>[] : _extractCitations(msg.text);
//     final displayText =
//         isStreamingCurrent ? msg.text : _stripImageMarkdown(msg.text);

//     return Row(
//       crossAxisAlignment: CrossAxisAlignment.start,
//       children: [
//         Container(
//           width: 32,
//           height: 32,
//           margin: const EdgeInsets.only(top: 2),
//           decoration: BoxDecoration(
//             color: kPrimary,
//             borderRadius: BorderRadius.circular(10),
//           ),
//           child: const Icon(Icons.school, color: Colors.white, size: 17),
//         ),
//         const SizedBox(width: 10),
//         Expanded(
//           child: Container(
//             padding: const EdgeInsets.all(14),
//             decoration: BoxDecoration(
//               color: kSurfaceCard,
//               borderRadius: BorderRadius.circular(18),
//               border: Border.all(color: kOutline),
//               boxShadow: [
//                 BoxShadow(
//                   color: kSecondary.withValues(alpha: 0.03),
//                   blurRadius: 8,
//                   offset: const Offset(0, 2),
//                 ),
//               ],
//             ),
//             child: Column(
//               crossAxisAlignment: CrossAxisAlignment.start,
//               children: [
//                 // En-tête de la carte : Statut Streaming ou Badge Judge Vérifié
//                 Row(
//                   children: [
//                     if (isStreamingCurrent) ...[
//                       FadeTransition(
//                         opacity: _pulseController,
//                         child: Container(
//                           width: 8,
//                           height: 8,
//                           decoration: const BoxDecoration(
//                             color: kPrimary,
//                             shape: BoxShape.circle,
//                           ),
//                         ),
//                       ),
//                       const SizedBox(width: 6),
//                       Expanded(
// 						  child: Text(
// 							_liveStepStatus.isNotEmpty
// 								? _liveStepStatus
// 								: 'Planification MCP & Audit Judge...',
// 							style: const TextStyle(
// 							  fontSize: 11.5,
// 							  fontWeight: FontWeight.w600,
// 							  color: kPrimary,
// 							),
// 							overflow: TextOverflow.ellipsis,
// 						  ),
// 						),
//                     ] else ...[
//                       const Text(
//                         'EMSI Assistant',
//                         style: TextStyle(
//                           fontSize: 12.5,
//                           fontWeight: FontWeight.w700,
//                           color: kSecondary,
//                         ),
//                       ),
//                       const SizedBox(width: 6),
//                       Container(
//                         padding: const EdgeInsets.symmetric(
//                           horizontal: 8,
//                           vertical: 2,
//                         ),
//                         decoration: BoxDecoration(
//                           color: kPrimaryContainer,
//                           borderRadius: BorderRadius.circular(99),
//                           border: Border.all(color: kPrimary.withValues(alpha: 0.2)),
//                         ),
//                         child: Row(
//                           mainAxisSize: MainAxisSize.min,
//                           children: [
//                             Container(
//                               width: 5,
//                               height: 5,
//                               decoration: const BoxDecoration(
//                                 color: kPrimary,
//                                 shape: BoxShape.circle,
//                               ),
//                             ),
//                             const SizedBox(width: 4),
//                             const Text(
//                               'Judge Vérifié',
//                               style: TextStyle(
//                                 fontSize: 10.5,
//                                 fontWeight: FontWeight.w600,
//                                 color: kOnPrimaryContainer,
//                               ),
//                             ),
//                           ],
//                         ),
//                       ),
//                       const Spacer(),
//                       if (displayText.isNotEmpty)
//                         InkWell(
//                           onTap: () => _copyToClipboard(displayText),
//                           borderRadius: BorderRadius.circular(6),
//                           child: const Padding(
//                             padding: EdgeInsets.all(4),
//                             child: Icon(
//                               Icons.content_copy,
//                               size: 15,
//                               color: kOnSurfaceMuted,
//                             ),
//                           ),
//                         ),
//                     ],
//                   ],
//                 ),
//                 const Padding(
//                   padding: EdgeInsets.symmetric(vertical: 10),
//                   child: Divider(height: 1, color: kOutline),
//                 ),

//                 // Corps du message
//                 if (isStreamingCurrent)
//                   Text(
// 					  displayText.isEmpty
// 						  ? '${_liveStepStatus.isNotEmpty ? _liveStepStatus : "Exécution du graphe LangGraph & outils MCP..."} ▋'
// 						  : '$displayText ▋',
// 					  style: const TextStyle(
// 						color: kSecondary,
// 						fontSize: 14,
// 						height: 1.45,
// 					  ),
// 					)
//                 else
//                   MarkdownBody(
//                     data: displayText,
//                     selectable: true,
//                     styleSheet: MarkdownStyleSheet(
//                       p: const TextStyle(
//                         color: kSecondary,
//                         fontSize: 14,
//                         height: 1.45,
//                       ),
//                       strong: const TextStyle(
//                         color: kSecondary,
//                         fontWeight: FontWeight.w700,
//                       ),
//                       listBullet: const TextStyle(
//                         color: kPrimary,
//                         fontWeight: FontWeight.bold,
//                       ),
//                       h1: const TextStyle(
//                         color: kSecondary,
//                         fontSize: 17,
//                         fontWeight: FontWeight.w700,
//                       ),
//                       h2: const TextStyle(
//                         color: kSecondary,
//                         fontSize: 15.5,
//                         fontWeight: FontWeight.w700,
//                       ),
//                       h3: const TextStyle(
//                         color: kSecondary,
//                         fontSize: 14.5,
//                         fontWeight: FontWeight.w700,
//                       ),
//                     ),
//                   ),

//                 // Carte Aperçu Image / Schéma Associé
//                 if (extractedImageUrl != null && extractedImageUrl.isNotEmpty) ...[
//                   const SizedBox(height: 12),
//                   const Row(
//                     children: [
//                       Icon(Icons.schema_outlined, size: 15, color: kPrimary),
//                       SizedBox(width: 6),
//                       Text(
//                         'Document / Visuel Associé :',
//                         style: TextStyle(
//                           fontSize: 11.5,
//                           fontWeight: FontWeight.w600,
//                           color: kSecondary,
//                         ),
//                       ),
//                     ],
//                   ),
//                   const SizedBox(height: 6),
//                   InkWell(
//                     onTap: () => _openLightbox(
//                       extractedImageUrl,
//                       caption: citations.isNotEmpty
//                           ? citations.first
//                           : 'Extrait Brochure EMSI',
//                     ),
//                     borderRadius: BorderRadius.circular(12),
//                     child: Container(
//                       decoration: BoxDecoration(
//                         color: kSurfaceMuted,
//                         borderRadius: BorderRadius.circular(12),
//                         border: Border.all(color: kOutline),
//                       ),
//                       clipBehavior: Clip.antiAlias,
//                       child: Column(
//                         children: [
//                           Image.network(
//                             extractedImageUrl,
//                             height: 170,
//                             width: double.infinity,
//                             fit: BoxFit.cover,
//                             errorBuilder: (_, __, ___) => const Padding(
//                               padding: EdgeInsets.all(16),
//                               child: Text(
//                                 'Aperçu indisponible',
//                                 style: TextStyle(
//                                   fontSize: 12,
//                                   color: kOnSurfaceMuted,
//                                 ),
//                               ),
//                             ),
//                           ),
//                           Container(
//                             padding: const EdgeInsets.symmetric(
//                               horizontal: 10,
//                               vertical: 8,
//                             ),
//                             color: kSurfaceCard,
//                             child: const Row(
//                               children: [
//                                 Icon(Icons.fullscreen, size: 16, color: kPrimary),
//                                 SizedBox(width: 6),
//                                 Expanded(
//                                   child: Text(
//                                     'Agrandir l\'aperçu haute résolution',
//                                     style: TextStyle(
//                                       fontSize: 11.5,
//                                       fontWeight: FontWeight.w600,
//                                       color: kSecondary,
//                                     ),
//                                   ),
//                                 ),
//                                 Icon(
//                                   Icons.open_in_full,
//                                   size: 14,
//                                   color: kOnSurfaceMuted,
//                                 ),
//                               ],
//                             ),
//                           ),
//                         ],
//                       ),
//                     ),
//                   ),
//                 ],

//                 // Footer : Pilules de sources + Traces Agentiques + Horodatage
//                 if (!isStreamingCurrent) ...[
//                   const Padding(
//                     padding: EdgeInsets.only(top: 12, bottom: 8),
//                     child: Divider(height: 1, color: kOutline),
//                   ),
//                   if (citations.isNotEmpty) ...[
//                     Wrap(
//                       spacing: 6,
//                       runSpacing: 6,
//                       crossAxisAlignment: WrapCrossAlignment.center,
//                       children: [
//                         const Text(
//                           'SOURCES :',
//                           style: TextStyle(
//                             fontSize: 10,
//                             fontWeight: FontWeight.w700,
//                             letterSpacing: 0.4,
//                             color: kOnSurfaceMuted,
//                           ),
//                         ),
//                         ...citations.map(
//                           (src) => Container(
//                             padding: const EdgeInsets.symmetric(
//                               horizontal: 9,
//                               vertical: 4,
//                             ),
//                             decoration: BoxDecoration(
//                               color: kPrimaryContainer,
//                               borderRadius: BorderRadius.circular(99),
//                               border: Border.all(
//                                 color: kPrimary.withValues(alpha: 0.25),
//                               ),
//                             ),
//                             child: Row(
//                               mainAxisSize: MainAxisSize.min,
//                               children: [
//                                 const Icon(
//                                   Icons.verified,
//                                   size: 12,
//                                   color: kPrimary,
//                                 ),
//                                 const SizedBox(width: 4),
//                                 Text(
//                                   src,
//                                   style: const TextStyle(
//                                     fontSize: 11,
//                                     fontWeight: FontWeight.w600,
//                                     color: kOnPrimaryContainer,
//                                   ),
//                                 ),
//                               ],
//                             ),
//                           ),
//                         ),
//                       ],
//                     ),
//                     const SizedBox(height: 8),
//                   ],
//                   if (msg.agentTraces.isNotEmpty) ...[
//                     Container(
//                       width: double.infinity,
//                       margin: const EdgeInsets.only(bottom: 8),
//                       padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
//                       decoration: BoxDecoration(
//                         color: kSurfaceMuted,
//                         borderRadius: BorderRadius.circular(10),
//                         border: Border.all(color: kOutline),
//                       ),
//                       child: Row(
//                         children: [
//                           const Icon(Icons.account_tree_outlined, size: 13, color: kPrimary),
//                           const SizedBox(width: 6),
//                           Expanded(
//                             child: Text(
//                               msg.agentTraces.join(' → '),
//                               style: const TextStyle(
//                                 fontSize: 10.5,
//                                 fontWeight: FontWeight.w500,
//                                 color: kOnSurfaceMuted,
//                               ),
//                               maxLines: 2,
//                               overflow: TextOverflow.ellipsis,
//                             ),
//                           ),
//                         ],
//                       ),
//                     ),
//                   ],
//                   Row(
//                     mainAxisAlignment: MainAxisAlignment.spaceBetween,
//                     children: [
//                       Text(
//                         msg.responseDuration != null
//                             ? '${_formatTime(msg.timestamp)} • ${_formatDuration(msg.responseDuration!)}'
//                             : _formatTime(msg.timestamp),
//                         style: const TextStyle(
//                           fontSize: 11,
//                           color: kOnSurfaceMuted,
//                         ),
//                       ),
//                       const Text(
//                         'EMSI Agentic RAG v3.0',
//                         style: TextStyle(
//                           fontSize: 10.5,
//                           fontWeight: FontWeight.w500,
//                           color: kOnSurfaceMuted,
//                         ),
//                       ),
//                     ],
//                   ),
//                 ],
//               ],
//             ),
//           ),
//         ),
//       ],
//     );
//   }

//   Widget _buildBottomInputDock() {
//     return Container(
//       padding: EdgeInsets.fromLTRB(
//         14,
//         10,
//         14,
//         10 + MediaQuery.of(context).padding.bottom,
//       ),
//       decoration: const BoxDecoration(
//         color: kSurface,
//         border: Border(top: BorderSide(color: kOutline)),
//       ),
//       child: Column(
//         mainAxisSize: MainAxisSize.min,
//         children: [
//           if (_selectedImageBytes != null)
//             Container(
//               margin: const EdgeInsets.only(bottom: 8),
//               padding: const EdgeInsets.all(8),
//               decoration: BoxDecoration(
//                 color: kSurfaceCard,
//                 borderRadius: BorderRadius.circular(14),
//                 border: Border.all(color: kOutline),
//               ),
//               child: Row(
//                 children: [
//                   ClipRRect(
//                     borderRadius: BorderRadius.circular(8),
//                     child: Image.memory(
//                       _selectedImageBytes!,
//                       height: 52,
//                       width: 52,
//                       fit: BoxFit.cover,
//                     ),
//                   ),
//                   const SizedBox(width: 10),
//                   const Expanded(
//                     child: Column(
//                       crossAxisAlignment: CrossAxisAlignment.start,
//                       children: [
//                         Text(
//                           'Image prête pour analyse CLIP',
//                           style: TextStyle(
//                             fontSize: 12.5,
//                             fontWeight: FontWeight.w600,
//                             color: kSecondary,
//                           ),
//                         ),
//                         Text(
//                           'Ajoutez une question ou envoyez directement',
//                           style: TextStyle(fontSize: 11, color: kOnSurfaceMuted),
//                         ),
//                       ],
//                     ),
//                   ),
//                   IconButton(
//                     onPressed: () => setState(() => _selectedImageBytes = null),
//                     icon: const Icon(Icons.close, size: 18, color: kOnSurfaceMuted),
//                   ),
//                 ],
//               ),
//             ),

//           Container(
//             padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
//             decoration: BoxDecoration(
//               color: kSurfaceCard,
//               borderRadius: BorderRadius.circular(18),
//               border: Border.all(color: kOutline),
//               boxShadow: [
//                 BoxShadow(
//                   color: kSecondary.withValues(alpha: 0.06),
//                   blurRadius: 14,
//                   offset: const Offset(0, 4),
//                 ),
//               ],
//             ),
//             child: Row(
//               children: [
//                 IconButton(
//                   onPressed: _isLoading ? null : _pickImage,
//                   style: IconButton.styleFrom(
//                     shape: RoundedRectangleBorder(
//                       borderRadius: BorderRadius.circular(12),
//                     ),
//                   ),
//                   icon: const Icon(
//                     Icons.add_a_photo_outlined,
//                     color: kOnSurfaceMuted,
//                     size: 21,
//                   ),
//                   tooltip: 'Joindre une photo ou un schéma',
//                 ),
//                 Expanded(
//                   child: TextField(
//                     controller: _controller,
//                     style: const TextStyle(fontSize: 14, color: kSecondary),
//                     decoration: const InputDecoration(
//                       hintText: 'Posez une question ou envoyez une photo...',
//                       hintStyle: TextStyle(color: kOnSurfaceMuted, fontSize: 13.5),
//                       border: InputBorder.none,
//                       contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 10),
//                     ),
//                     onSubmitted: (_) => _isLoading ? null : _sendMessage(),
//                   ),
//                 ),
//                 const SizedBox(width: 4),
//                 SizedBox(
//                   width: 40,
//                   height: 40,
//                   child: ElevatedButton(
//                     onPressed: _isLoading ? _stopGeneration : () => _sendMessage(),
//                     style: ElevatedButton.styleFrom(
//                       backgroundColor: _isLoading ? kSecondary : kPrimary,
//                       foregroundColor: Colors.white,
//                       padding: EdgeInsets.zero,
//                       elevation: 0,
//                       shape: RoundedRectangleBorder(
//                         borderRadius: BorderRadius.circular(12),
//                       ),
//                     ),
//                     child: Icon(
//                       _isLoading ? Icons.stop_rounded : Icons.arrow_upward_rounded,
//                       size: 20,
//                     ),
//                   ),
//                 ),
//               ],
//             ),
//           ),
//           const SizedBox(height: 6),
//           const Padding(
//             padding: EdgeInsets.symmetric(horizontal: 6),
//             child: Row(
//               mainAxisAlignment: MainAxisAlignment.spaceBetween,
//               children: [
//                 Row(
//                   children: [
//                     Icon(Icons.verified_user_outlined, size: 13, color: kPrimary),
//                     SizedBox(width: 4),
//                     Text(
//                       'Agentic MCP • Mémoire active & Judge',
//                       style: TextStyle(fontSize: 10.5, color: kOnSurfaceMuted),
//                     ),
//                   ],
//                 ),
//                 Text(
//                   '19 Campus',
//                   style: TextStyle(
//                     fontSize: 10.5,
//                     fontWeight: FontWeight.w600,
//                     color: kOnSurfaceMuted,
//                   ),
//                 ),
//               ],
//             ),
//           ),
//         ],
//       ),
//     );
//   }
// }
