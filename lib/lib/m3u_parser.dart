import 'dart:io';
import 'package:http/http.dart' as http;

enum MediaType { live, vod, series }

class MediaItem {
  final String title;
  final String url;
  final String? group;
  final String? logo;
  final MediaType type;

  const MediaItem({
    required this.title,
    required this.url,
    this.group,
    this.logo,
    this.type = MediaType.live,
  });
}

class M3uParser {
  static Future<List<MediaItem>> parseUrl(String url) async {
    final response = await http.get(Uri.parse(url));
    if (response.statusCode != 200) {
      throw Exception('Failed to load M3U playlist (${response.statusCode})');
    }
    return parseString(response.body);
  }

  static Future<List<MediaItem>> parseFile(String filePath) async {
    final content = await File(filePath).readAsString();
    return parseString(content);
  }

  static List<MediaItem> parseString(String content) {
    final lines = content.split(RegExp(r'\r?\n'));
    final items = <MediaItem>[];

    String? pendingTitle;
    String? pendingGroup;
    String? pendingLogo;

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;

      if (line.startsWith('#EXTINF:')) {
        pendingTitle = _extractTitle(line);
        pendingGroup = _extractAttribute(line, 'group-title');
        pendingLogo = _extractAttribute(line, 'tvg-logo');
      } else if (!line.startsWith('#')) {
        final title = pendingTitle ?? 'Channel ${items.length + 1}';
        final type = _inferMediaType(url: line, group: pendingGroup);
        items.add(
          MediaItem(
            title: title,
            url: line,
            group: pendingGroup,
            logo: pendingLogo,
            type: type,
          ),
        );
        pendingTitle = null;
        pendingGroup = null;
        pendingLogo = null;
      }
    }

    return items;
  }

  static String? _extractAttribute(String extinfLine, String attrName) {
    final match = RegExp('$attrName="([^"]*)"').firstMatch(extinfLine);
    return match?.group(1);
  }

  static String _extractTitle(String extinfLine) {
    final commaIndex = extinfLine.lastIndexOf(',');
    if (commaIndex == -1 || commaIndex + 1 >= extinfLine.length) {
      return 'Unknown Channel';
    }
    return extinfLine.substring(commaIndex + 1).trim();
  }

  static MediaType _inferMediaType({required String url, String? group}) {
    final combined = '${group ?? ''} $url'.toLowerCase();
    if (combined.contains('series') || combined.contains('/series/')) {
      return MediaType.series;
    }
    if (combined.contains('vod') ||
        combined.contains('movie') ||
        combined.contains('/movie/')) {
      return MediaType.vod;
    }
    return MediaType.live;
  }
}
