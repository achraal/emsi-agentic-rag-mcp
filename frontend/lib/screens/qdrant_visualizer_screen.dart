import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

class QdrantVisualizerScreen extends StatefulWidget {
  final String url; // Ex: http://192.168.11.103:8000/visualize
  const QdrantVisualizerScreen({super.key, required this.url});

  @override
  State<QdrantVisualizerScreen> createState() => _QdrantVisualizerScreenState();
}

class _QdrantVisualizerScreenState extends State<QdrantVisualizerScreen> {
  // Design Tokens alignés sur le reste de l'application (EMSI Assistant)
  static const Color kPrimary = Color(0xFF007A3D);
  static const Color kPrimaryContainer = Color(0xFFECFDF5);
  static const Color kSecondary = Color(0xFF0F172A);
  static const Color kSurface = Color(0xFFF8FAFC);
  static const Color kSurfaceCard = Color(0xFFFFFFFF);
  static const Color kOnSurfaceMuted = Color(0xFF475569);
  static const Color kOutline = Color(0xFFE2E8F0);
  static const Color kError = Color(0xFFDC2626);

  WebViewController? _controller;
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    if (!kIsWeb) {
      try {
        _controller = WebViewController()
          ..setJavaScriptMode(JavaScriptMode.unrestricted)
          ..setBackgroundColor(kSurface)
          ..setNavigationDelegate(
            NavigationDelegate(
              onPageFinished: (_) {
                if (mounted) setState(() => _isLoading = false);
              },
              onWebResourceError: (error) {
                if (mounted) {
                  setState(() {
                    _isLoading = false;
                    _errorMessage = error.description;
                  });
                }
              },
            ),
          )
          ..loadRequest(Uri.parse(widget.url));
      } catch (e) {
        _errorMessage = e.toString();
        _isLoading = false;
      }
    } else {
      _isLoading = false;
    }
  }

  Future<void> _openInBrowser() async {
    final uri = Uri.parse(widget.url);
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: kSecondary,
          content: Text("Impossible d'ouvrir ${widget.url}"),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kSurface,
      appBar: AppBar(
        title: const Text(
          "Graphe Vectoriel Qdrant",
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: kSecondary,
          ),
        ),
        centerTitle: true,
        backgroundColor: kSurfaceCard,
        elevation: 0,
        iconTheme: const IconThemeData(color: kSecondary),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(color: kOutline, height: 1),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.open_in_new, size: 20),
            tooltip: 'Ouvrir dans le navigateur',
            onPressed: _openInBrowser,
          ),
          if (!kIsWeb && _controller != null)
            IconButton(
              icon: const Icon(Icons.refresh, size: 20),
              tooltip: 'Rafraîchir',
              onPressed: () {
                setState(() => _isLoading = true);
                _controller!.reload();
              },
            ),
        ],
      ),
      body: kIsWeb
          ? Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Padding(
                  padding: const EdgeInsets.all(24.0),
                  child: Container(
                    padding: const EdgeInsets.all(28),
                    decoration: BoxDecoration(
                      color: kSurfaceCard,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: kOutline),
                      boxShadow: [
                        BoxShadow(
                          color: kSecondary.withValues(alpha: 0.04),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 72,
                          height: 72,
                          decoration: BoxDecoration(
                            color: kPrimaryContainer,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: kPrimary.withValues(alpha: 0.2),
                              width: 2,
                            ),
                          ),
                          child: const Icon(
                            Icons.hub_rounded,
                            color: kPrimary,
                            size: 36,
                          ),
                        ),
                        const SizedBox(height: 20),
                        const Text(
                          "Visualisation globale Qdrant",
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: kSecondary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          "Sur Flutter Web, le graphe interactif s'ouvre dans un onglet dédié pour un rendu fluide et optimal.",
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: kOnSurfaceMuted,
                            fontSize: 12.5,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 24),
                        SizedBox(
                          width: double.infinity,
                          height: 44,
                          child: ElevatedButton.icon(
                            onPressed: _openInBrowser,
                            icon: const Icon(Icons.open_in_new, size: 18),
                            label: const Text(
                              "Ouvrir le visualiseur de graphe",
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: kPrimary,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            )
          : Stack(
              children: [
                if (_errorMessage != null)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24.0),
                      child: Container(
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: kSurfaceCard,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: kOutline),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.error_outline_rounded,
                              size: 48,
                              color: kError,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              "Erreur de chargement du graphe :\n$_errorMessage",
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: kError,
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(height: 20),
                            ElevatedButton.icon(
                              onPressed: _openInBrowser,
                              icon: const Icon(Icons.open_in_new, size: 16),
                              label: const Text("Ouvrir dans le navigateur"),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: kSecondary,
                                foregroundColor: Colors.white,
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                else if (_controller != null)
                  WebViewWidget(controller: _controller!),

                if (_isLoading)
                  const Center(
                    child: CircularProgressIndicator(
                      color: kPrimary,
                      strokeWidth: 2.5,
                    ),
                  ),
              ],
            ),
    );
  }
}