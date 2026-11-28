
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:file_picker/file_picker.dart';

import 'auto_sync_engine.dart';
import 'm3u_parser.dart';
import 'xtream_client.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  runApp(const DualAudioSyncApp());
}

class DualAudioSyncApp extends StatelessWidget {
  const DualAudioSyncApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Dual Audio Sync',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true).copyWith(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.emerald,
          brightness: Brightness.dark,
        ),
      ),
      home: const PlayerHomeScreen(),
    );
  }
}

class PlayerHomeScreen extends StatefulWidget {
  const PlayerHomeScreen({super.key});

  @override
  State<PlayerHomeScreen> createState() => _PlayerHomeScreenState();
}

class _PlayerHomeScreenState extends State<PlayerHomeScreen> {
  late final Player _videoPlayer;
  late final VideoController _videoController;
  late final Player _audioPlayer;
  late final AutoSyncEngine _syncEngine;

  List<MediaItem> _items = [];
  MediaItem? _selectedItem;
  String? _audioSourceUrl;
  double _offsetSeconds = 0.0;
  double _videoVolume = 25.0;
  double _audioVolume = 100.0;
  bool _isSyncing = false;
  String _statusText = 'جاهز لإضافة مصدر الفيديو والصوت العربي';

  @override
  void initState() {
    super.initState();
    _videoPlayer = Player();
    _videoController = VideoController(_videoPlayer);
    _audioPlayer = Player();
    _syncEngine = AutoSyncEngine(
      videoPlayer: _videoPlayer,
      audioPlayer: _audioPlayer,
    );
    _loadSavedPrefs();
  }

  Future<void> _loadSavedPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _offsetSeconds = prefs.getDouble('sync_offset_sec') ?? 0.0;
      _videoVolume = prefs.getDouble('video_vol') ?? 25.0;
      _audioVolume = prefs.getDouble('audio_vol') ?? 100.0;
    });
    _applyVolumes();
  }

  Future<void> _saveOffset(double newOffset) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('sync_offset_sec', newOffset);
    setState(() => _offsetSeconds = newOffset);
    await _syncEngine.applyManualOffset(_offsetSeconds);
  }

  Future<void> _applyVolumes() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('video_vol', _videoVolume);
    await prefs.setDouble('audio_vol', _audioVolume);
    await _videoPlayer.setVolume(_videoVolume);
    await _audioPlayer.setVolume(_audioVolume);
  }

  Future<void> _playMedia(MediaItem item) async {
    setState(() {
      _selectedItem = item;
      _statusText = 'تشغيل: ${item.title}';
    });
    await _videoPlayer.open(Media(item.url), play: true);
    if (_audioSourceUrl != null && _audioSourceUrl!.isNotEmpty) {
      await _audioPlayer.open(Media(_audioSourceUrl!), play: true);
      await _syncEngine.applyManualOffset(_offsetSeconds);
    }
  }

  Future<void> _runAutoSync() async {
    if (_selectedItem == null || _audioSourceUrl == null) {
      setState(() => _statusText = 'اختر فيديو ومصدر صوت أولاً');
      return;
    }
    setState(() {
      _isSyncing = true;
      _statusText = 'جاري تحليل الصوت ومزامنته تلقائياً...';
    });
    try {
      final detectedOffset = await _syncEngine.detectAndSync(
        videoUrl: _selectedItem!.url,
        audioUrl: _audioSourceUrl!,
      );
      await _saveOffset(detectedOffset);
      setState(() {
        _statusText = 'تمت المزامنة: ${detectedOffset.toStringAsFixed(2)} ثانية';
      });
    } catch (e) {
      setState(() => _statusText = 'تعذرت المزامنة التلقائية، استخدم الضبط اليدوي');
    } finally {
      setState(() => _isSyncing = false);
    }
  }

  Future<void> _tapToSync() async {
    final currentPos = _videoPlayer.state.position.inMilliseconds / 1000.0;
    await _saveOffset(currentPos);
    setState(() {
      _statusText = 'ضبط سريع (Tap-to-Sync) عند ${currentPos.toStringAsFixed(2)} ث';
    });
  }

  void _showSourceDialog() {
    final m3uCtrl = TextEditingController();
    final hostCtrl = TextEditingController();
    final userCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    final audioCtrl = TextEditingController(text: _audioSourceUrl ?? '');

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إضافة مصادر M3U / Xtream والصوت'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: audioCtrl,
                decoration: const InputDecoration(labelText: 'رابط الصوت العربي (Stream / MP3)'),
              ),
              const Divider(),
              TextField(
                controller: m3uCtrl,
                decoration: const InputDecoration(labelText: 'رابط قائمة M3U مباشر'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () async {
                  final res = await FilePicker.platform.pickFiles(
                    type: FileType.custom,
                    allowedExtensions: ['m3u', 'm3u8'],
                  );
                  if (res?.files.single.path != null) {
                    final parsed = await M3uParser.parseFile(res!.files.single.path!);
                    setState(() => _items = parsed);
                    if (ctx.mounted) Navigator.pop(ctx);
                  }
                },
                icon: const Icon(Icons.folder_open),
                label: const Text('اختيار ملف M3U من الجهاز'),
              ),
              const Divider(),
              TextField(
                controller: hostCtrl,
                decoration: const InputDecoration(labelText: 'Xtream Host (مثال: http://host:port)'),
              ),
              TextField(
                controller: userCtrl,
                decoration: const InputDecoration(labelText: 'Username'),
              ),
              TextField(
                controller: passCtrl,
                decoration: const InputDecoration(labelText: 'Password'),
                obscureText: true,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () async {
              _audioSourceUrl = audioCtrl.text.trim().isEmpty ? null : audioCtrl.text.trim();
              if (m3uCtrl.text.trim().isNotEmpty) {
                final list = await M3uParser.parseUrl(m3uCtrl.text.trim());
                setState(() => _items = list);
              } else if (hostCtrl.text.trim().isNotEmpty &&
                  userCtrl.text.trim().isNotEmpty &&
                  passCtrl.text.trim().isNotEmpty) {
                final client = XtreamClient(
                  host: hostCtrl.text.trim(),
                  username: userCtrl.text.trim(),
                  password: passCtrl.text.trim(),
                );
                final list = await client.fetchAllStreams();
                setState(() => _items = list);
              } else {
                setState(() {});
              }
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('حفظ وتحميل'),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _videoPlayer.dispose();
    _audioPlayer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Dual Audio Sync'),
        actions: [
          IconButton(
            onPressed: _showSourceDialog,
            icon: const Icon(Icons.playlist_add),
            tooltip: 'إضافة المصادر',
          ),
        ],
      ),
      body: Column(
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Container(
              color: Colors.black,
              child: Video(controller: _videoController),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Column(
              children: [
                Text(
                  _statusText,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.center,
                  children: [
                    ElevatedButton.icon(
                      onPressed: _isSyncing ? null : _runAutoSync,
                      icon: const Icon(Icons.graphic_eq),
                      label: const Text('مزامنة تلقائية'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _tapToSync,
                      icon: const Icon(Icons.touch_app),
                      label: const Text('Tap-to-Sync'),
                    ),
                    IconButton(
                      onPressed: () => _saveOffset(_offsetSeconds - 0.25),
                      icon: const Icon(Icons.remove_circle_outline),
                    ),
                    Chip(label: Text('${_offsetSeconds.toStringAsFixed(2)}s')),
                    IconButton(
                      onPressed: () => _saveOffset(_offsetSeconds + 0.25),
                      icon: const Icon(Icons.add_circle_outline),
                    ),
                  ],
                ),
                Row(
                  children: [
                    const Icon(Icons.tv, size: 18),
                    Expanded(
                      child: Slider(
                        value: _videoVolume,
                        min: 0,
                        max: 100,
                        onChanged: (v) {
                          setState(() => _videoVolume = v);
                          _applyVolumes();
                        },
                      ),
                    ),
                    const Icon(Icons.mic, size: 18),
                    Expanded(
                      child: Slider(
                        value: _audioVolume,
                        min: 0,
                        max: 100,
                        onChanged: (v) {
                          setState(() => _audioVolume = v);
                          _applyVolumes();
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: _items.isEmpty
                ? const Center(child: Text('لا توجد قنوات أو محتوى بعد — اضغط أيقونة القائمة بالأعلى'))
                : ListView.builder(
                    itemCount: _items.length,
                    itemBuilder: (context, index) {
                      final item = _items[index];
                      final isSelected = _selectedItem?.url == item.url;
                      return ListTile(
                        selected: isSelected,
                        leading: Icon(
                          item.type == MediaType.live
                              ? Icons.live_tv
                              : item.type == MediaType.series
                                  ? Icons.video_library
                                  : Icons.movie,
                        ),
                        title: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(item.group ?? ''),
                        onTap: () => _playMedia(item),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
