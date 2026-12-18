import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';

// Get a free client id at https://devportal.jamendo.com
const clientId = 'YOUR_JAMENDO_CLIENT_ID';

void main() => runApp(const MyApp());

class Track {
  final String id, name, artist, image, audio;
  Track(this.id, this.name, this.artist, this.image, this.audio);
  factory Track.fromJson(Map j) => Track('${j['id']}', j['name'] ?? '',
      j['artist_name'] ?? '', j['image'] ?? '', j['audio'] ?? '');
  factory Track.fromItunes(Map j) => Track(
      '${j['trackId']}',
      '${j['trackName'] ?? ''}',
      '${j['artistName'] ?? ''}',
      '${j['artworkUrl100'] ?? ''}'.replaceAll('100x100', '300x300'),
      '${j['previewUrl'] ?? ''}');
  bool get isPreview => audio.contains('mzstatic.com');
  Map toJson() =>
      {'id': id, 'name': name, 'artist_name': artist, 'image': image, 'audio': audio};
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'My Music',
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark(useMaterial3: true).copyWith(
            colorScheme: ColorScheme.fromSeed(
                seedColor: const Color(0xFF1DB954), brightness: Brightness.dark)),
        home: const Home(),
      );
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  final player = AudioPlayer();
  final search = TextEditingController();
  List<Track> results = [], downloads = [];
  Track? current;
  int tab = 0;
  bool loading = false;
  bool mainstream = false;
  Directory? dir;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    dir = await getApplicationDocumentsDirectory();
    await _loadDownloads();
    await _fetch('');
  }

  Future<void> _fetch(String q) async {
    setState(() => loading = true);
    try {
      if (mainstream) {
        final uri = Uri.https('itunes.apple.com', '/search', {
          'term': q.isEmpty ? 'telugu hits' : q,
          'media': 'music',
          'entity': 'song',
          'country': 'IN',
          'limit': '50',
        });
        final r = await http.get(uri);
        final list = (jsonDecode(r.body)['results'] as List);
        results = list
            .where((e) => '${e['previewUrl'] ?? ''}' != '')
            .map((e) => Track.fromItunes(e))
            .toList();
      } else {
        final uri = Uri.https('api.jamendo.com', '/v3.0/tracks/', {
          'client_id': clientId,
          'format': 'json',
          'limit': '30',
          'audioformat': 'mp32',
          if (q.isEmpty) 'order': 'popularity_week' else 'search': q,
        });
        final r = await http.get(uri);
        final list = (jsonDecode(r.body)['results'] as List);
        results = list.map((e) => Track.fromJson(e)).toList();
      }
    } catch (_) {
      results = [];
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> _loadDownloads() async {
    final files = dir!.listSync().where((f) => f.path.endsWith('.json'));
    downloads = files
        .map((f) => Track.fromJson(jsonDecode(File(f.path).readAsStringSync())))
        .toList();
    if (mounted) setState(() {});
  }

  File _audioFile(Track t) => File('${dir!.path}/${t.id}.mp3');
  bool _isDownloaded(Track t) => _audioFile(t).existsSync();

  Future<void> _play(Track t) async {
    setState(() => current = t);
    try {
      if (_isDownloaded(t)) {
        await player.setFilePath(_audioFile(t).path);
      } else {
        await player.setUrl(t.audio);
      }
      player.play();
    } catch (e) {
      _snack('Could not play this track');
    }
  }

  Future<void> _download(Track t) async {
    _snack('Downloading ${t.name}...');
    try {
      final r = await http.get(Uri.parse(t.audio));
      await _audioFile(t).writeAsBytes(r.bodyBytes);
      await File('${dir!.path}/${t.id}.json').writeAsString(jsonEncode(t.toJson()));
      await _loadDownloads();
      _snack('Saved for offline');
    } catch (_) {
      _snack('Download failed');
    }
  }

  void _snack(String m) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(m), duration: const Duration(seconds: 2)));

  Widget _list(List<Track> items) => ListView.builder(
        itemCount: items.length,
        itemBuilder: (_, i) {
          final t = items[i];
          return ListTile(
            leading: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: Image.network(t.image,
                    width: 48,
                    height: 48,
                    errorBuilder: (_, __, ___) => const Icon(Icons.music_note))),
            title: Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(t.artist),
            trailing: t.isPreview ? const Text('30s') : IconButton(
              icon: Icon(_isDownloaded(t) ? Icons.download_done : Icons.download),
              onPressed: _isDownloaded(t) ? null : () => _download(t),
            ),
            onTap: () => _play(t),
          );
        },
      );

  Widget _chips() => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(children: [
          ChoiceChip(
              label: const Text('Free full songs'),
              selected: !mainstream,
              onSelected: (_) {
                mainstream = false;
                _fetch(search.text);
              }),
          const SizedBox(width: 6),
          ChoiceChip(
              label: const Text('Film hits (30s)'),
              selected: mainstream,
              onSelected: (_) {
                mainstream = true;
                _fetch(search.text);
              }),
          const SizedBox(width: 12),
          for (final l in ['Telugu', 'Hindi', 'Tamil', 'English', 'Punjabi'])
            Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ActionChip(
                    label: Text(l),
                    onPressed: () {
                      search.text = '$l songs';
                      _fetch('$l songs');
                    })),
        ]),
      );

  Widget _miniPlayer() {
    if (current == null) return const SizedBox.shrink();
    return Container(
      color: Colors.grey.shade900,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        StreamBuilder<Duration?>(
          stream: player.durationStream,
          builder: (_, d) => StreamBuilder<Duration>(
            stream: player.positionStream,
            builder: (_, p) {
              final total = (d.data ?? Duration.zero).inMilliseconds.toDouble();
              final pos = (p.data ?? Duration.zero).inMilliseconds.toDouble();
              return Slider(
                value: total == 0 ? 0 : pos.clamp(0, total),
                max: total == 0 ? 1 : total,
                onChanged: (v) => player.seek(Duration(milliseconds: v.toInt())),
              );
            },
          ),
        ),
        ListTile(
          dense: true,
          title: Text(current!.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(current!.artist),
          trailing: StreamBuilder<PlayerState>(
            stream: player.playerStateStream,
            builder: (_, s) {
              final playing = s.data?.playing ?? false;
              return IconButton(
                iconSize: 36,
                icon: Icon(playing ? Icons.pause_circle : Icons.play_circle),
                onPressed: () => playing ? player.pause() : player.play(),
              );
            },
          ),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: tab == 0
            ? TextField(
                controller: search,
                decoration: const InputDecoration(
                    hintText: 'Search songs, artists...', border: InputBorder.none),
                onSubmitted: _fetch,
              )
            : const Text('Downloads'),
      ),
      body: tab == 0
          ? Column(children: [
              _chips(),
              Expanded(
                  child: loading
                      ? const Center(child: CircularProgressIndicator())
                      : _list(results)),
            ])
          : (downloads.isEmpty
              ? const Center(child: Text('No downloads yet'))
              : _list(downloads)),
      bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: [
        _miniPlayer(),
        NavigationBar(
          selectedIndex: tab,
          onDestinationSelected: (i) => setState(() => tab = i),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.search), label: 'Discover'),
            NavigationDestination(icon: Icon(Icons.download), label: 'Downloads'),
          ],
        ),
      ]),
    );
  }

  @override
  void dispose() {
    player.dispose();
    super.dispose();
  }
}
