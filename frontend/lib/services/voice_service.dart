import 'dart:async';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:speech_to_text/speech_to_text.dart';

class VoiceService extends ChangeNotifier {
  VoiceService._();
  static final VoiceService instance = VoiceService._();

  final SpeechToText _stt = SpeechToText();
  final AudioPlayer _player = AudioPlayer();

  bool _sttInitialized = false;
  bool _playerInitialized = false;
  bool _isListening = false;
  bool _isSpeaking = false;
  bool _isLoadingAudio = false;
  String? _speakingMessageId;

  // File d'attente de phrases pour démarrer la lecture dès la 1re phrase
  final List<String> _sentenceQueue = [];
  int _playbackToken = 0;

  bool get isListening => _isListening;
  bool get isSpeaking => _isSpeaking;
  bool get isLoadingAudio => _isLoadingAudio;
  String? get speakingMessageId => _speakingMessageId;

  Future<bool> _ensureSttInit() async {
    if (_sttInitialized) return true;
    try {
      _sttInitialized = await _stt.initialize(
        onStatus: (status) {
          if (status == 'done' || status == 'notListening') {
            _isListening = false;
            notifyListeners();
          }
        },
        onError: (_) {
          _isListening = false;
          notifyListeners();
        },
      );
    } catch (e) {
      debugPrint('Erreur init STT: $e');
      _sttInitialized = false;
    }
    return _sttInitialized;
  }

  void _ensurePlayerInit() {
    if (_playerInitialized) return;
    _player.onPlayerStateChanged.listen((state) {
      if (state == PlayerState.playing && _isLoadingAudio) {
        _isLoadingAudio = false;
        _isSpeaking = true;
        notifyListeners();
      }
    });
    _player.onPlayerComplete.listen((_) {
      unawaited(_playNextInQueue(_playbackToken));
    });
    _playerInitialized = true;
  }

  /// Dictée vocale 100 % Dart (STT) en français.
  Future<void> toggleListening({
    required void Function(String recognizedText) onResult,
  }) async {
    if (_isListening) {
      await _stt.stop();
      _isListening = false;
      notifyListeners();
      return;
    }

    final ok = await _ensureSttInit();
    if (!ok) return;

    _isListening = true;
    notifyListeners();

    await _stt.listen(
      localeId: 'fr_FR',
      listenMode: ListenMode.confirmation,
      onResult: (result) => onResult(result.recognizedWords),
    );
  }

  /// Lecture vocale en streaming direct (GET /tts) découpée par phrases.
  Future<void> speak(String rawText, {required String messageId}) async {
    _ensurePlayerInit();

    if ((_isSpeaking || _isLoadingAudio) && _speakingMessageId == messageId) {
      await stopSpeaking();
      return;
    }

    await stopSpeaking();
    final cleaned = _cleanForSpeech(rawText);
    if (cleaned.isEmpty) return;

    final sentences = _splitIntoSentences(cleaned);
    if (sentences.isEmpty) return;

    _playbackToken++;
    final token = _playbackToken;
    _sentenceQueue
      ..clear()
      ..addAll(sentences);

    _isLoadingAudio = true;
    _isSpeaking = false;
    _speakingMessageId = messageId;
    notifyListeners();

    await _playNextInQueue(token);
  }

  Future<void> _playNextInQueue(int token) async {
    if (token != _playbackToken) return;

    if (_sentenceQueue.isEmpty) {
      _isLoadingAudio = false;
      _isSpeaking = false;
      _speakingMessageId = null;
      notifyListeners();
      return;
    }

    final nextSentence = _sentenceQueue.removeAt(0);
    final baseUrl = (dotenv.env['RAG_API_URL'] ?? 'http://localhost:8000')
        .replaceAll(RegExp(r'/+$'), '');
    final streamUrl = Uri.parse('$baseUrl/tts').replace(
      queryParameters: {'text': nextSentence},
    );

    try {
      await _player.play(UrlSource(streamUrl.toString()));
      if (token != _playbackToken) return;
      _isLoadingAudio = false;
      _isSpeaking = true;
      notifyListeners();
    } catch (e) {
      debugPrint('Erreur streaming TTS: $e');
      if (token != _playbackToken) return;
      // Passe à la phrase suivante si une phrase échoue
      await _playNextInQueue(token);
    }
  }

  Future<void> stopSpeaking() async {
    _playbackToken++;
    _sentenceQueue.clear();
    await _player.stop();
    _isLoadingAudio = false;
    _isSpeaking = false;
    _speakingMessageId = null;
    notifyListeners();
  }

  List<String> _splitIntoSentences(String text) {
    // Découpe sur . ! ? ; en évitant les URLs trop longues pour GET
    final rawParts = text.split(RegExp(r'(?<=[.!?;])\s+'));
    final chunks = <String>[];
    for (final part in rawParts) {
      final trimmed = part.trim();
      if (trimmed.isEmpty) continue;
      if (trimmed.length <= 280) {
        chunks.add(trimmed);
      } else {
        // Découpe de secours sur les virgules si une phrase est très longue
        var remaining = trimmed;
        while (remaining.length > 280) {
          var cut = remaining.lastIndexOf(',', 280);
          if (cut < 80) cut = remaining.lastIndexOf(' ', 280);
          if (cut < 80) cut = 280;
          chunks.add(remaining.substring(0, cut).trim());
          remaining = remaining.substring(cut).trim();
        }
        if (remaining.isNotEmpty) chunks.add(remaining);
      }
    }
    return chunks;
  }

  String _cleanForSpeech(String text) {
    return text
        .replaceAll(RegExp(r'\[\[STEP\]\].*'), '')
        .replaceAll(RegExp(r'SOURCE_REF[^\n]*', caseSensitive: false), '')
        .replaceAll(RegExp(r'\[source[^\]]*\]', caseSensitive: false), '')
        .replaceAll(RegExp(r'[#*`_~>]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }
}
