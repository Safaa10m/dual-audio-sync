import 'dart:convert';
import 'package:http/http.dart' as http;
import 'm3u_parser.dart';

class XtreamClient {
  final String host;
  final String username;
  final String password;

  XtreamClient({
    required this.host,
    required this.username,
    required this.password,
  });

  String get _baseUrl {
    var trimmed = host.trim();
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      trimmed = 'http://$trimmed';
    }
    if (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  Uri _apiUri(String action) {
    return Uri.parse(
      '$_baseUrl/player_api.php?username=$username&password=$password&action=$action',
    );
  }

  Future<List<MediaItem>> fetchAllStreams() async {
    final results = <MediaItem>[];
    results.addAll(await fetchLiveStreams());
    results.addAll(await fetchVodStreams());
    results.addAll(await fetchSeriesStreams());
    return results;
  }

  Future<List<MediaItem>> fetchLiveStreams() async {
    final list = await _getJsonList('get_live_streams');
    return list.map((raw) {
      final map = raw as Map<String, dynamic>;
      final streamId = map['stream_id'];
      final name = (map['name'] ?? 'Live Stream').toString();
      final catId = map['category_id']?.toString();
      return MediaItem(
        title: name,
        url: '$_baseUrl/live/$username/$password/$streamId.ts',
        group: catId != null ? 'Live #$catId' : 'Live',
        logo: map['stream_icon']?.toString(),
        type: MediaType.live,
      );
    }).toList();
  }

  Future<List<MediaItem>> fetchVodStreams() async {
    final list = await _getJsonList('get_vod_streams');
    return list.map((raw) {
      final map = raw as Map<String, dynamic>;
      final streamId = map['stream_id'];
      final ext = (map['container_extension'] ?? 'mp4').toString();
      final name = (map['name'] ?? 'Movie').toString();
      final catId = map['category_id']?.toString();
      return MediaItem(
        title: name,
        url: '$_baseUrl/movie/$username/$password/$streamId.$ext',
        group: catId != null ? 'VOD #$catId' : 'VOD',
        logo: map['stream_icon']?.toString(),
        type: MediaType.vod,
      );
    }).toList();
  }

  Future<List<MediaItem>> fetchSeriesStreams() async {
    final list = await _getJsonList('get_series');
    return list.map((raw) {
      final map = raw as Map<String, dynamic>;
      final seriesId = map['series_id'];
      final name = (map['name'] ?? 'Series').toString();
      final catId = map['category_id']?.toString();
      return MediaItem(
        title: name,
        url: '$_baseUrl/series/$username/$password/$seriesId.mp4',
        group: catId != null ? 'Series #$catId' : 'Series',
        logo: map['cover']?.toString(),
        type: MediaType.series,
      );
    }).toList();
  }

  Future<List<dynamic>> _getJsonList(String action) async {
    final response = await http.get(_apiUri(action));
    if (response.statusCode != 200) {
      throw Exception('Xtream API error ($action): ${response.statusCode}');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is List) {
      return decoded;
    }
    return const [];
  }
}
