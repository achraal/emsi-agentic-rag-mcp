class ChatMarkdownUtils {
  ChatMarkdownUtils._();

  static String formatTime(DateTime dt) {
    final hours = dt.hour.toString().padLeft(2, '0');
    final minutes = dt.minute.toString().padLeft(2, '0');
    return '$hours:$minutes';
  }

  static String formatDuration(Duration d) {
    if (d.inSeconds < 60) {
      return '${(d.inMilliseconds / 1000).toStringAsFixed(1)}s';
    }
    return '${d.inMinutes}m ${d.inSeconds % 60}s';
  }

  static String? extractImageUrl(String markdownText) {
    final match = RegExp(r'!\[[^\]]*\]\(([^)]+)\)').firstMatch(markdownText);
    return match?.group(1)?.trim();
  }

  static String stripImageMarkdown(String markdownText) {
    return markdownText
        .replaceAll(RegExp(r'\n*!\[[^\]]*\]\(([^)]+)\)\n*'), '\n')
        .replaceAll(RegExp(r'\n*\*Source\s*:\s*[^*]+\*\s*$'), '')
        .trim();
  }

  static List<String> extractCitations(String text) {
    final matches = RegExp(
      r'([A-Za-z0-9_-]+\.pdf(?:\s*(?:\(Page\s*\d+\)|p\.\s*\d+(?:[,\-]\d+)*))?)',
      caseSensitive: false,
    ).allMatches(text);
    final seen = <String>{};
    for (final m in matches) {
      final label = m.group(1)?.trim();
      if (label != null && label.isNotEmpty) seen.add(label);
    }
    return seen.toList();
  }
}
