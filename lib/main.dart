import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';

const Color kGreen = Color(0xFF1DB954);
const String kJamendoClientId =
    String.fromEnvironment('JAMENDO_CLIENT_ID', defaultValue: '');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await JustAudioBackground.init(
    androidNotificationChannelId: 'com.mymusicapp.audio',
    androidNotificationChannelName: 'My Music playback',
    androidNotificationOngoing: true,
  );
  runApp(const MyMusicApp());
}

class Song {
  final String id;
  final String title;
  final String artist;
  final String album;
  final String imageUrl;
  final String audioUrl;
  final int durationSeconds;

  const Song({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.imageUrl,
    required this.audioUrl,
    required this.durationSeconds,
  });

  factory Song.fromJson(Map<String, dynamic> json) {
    return Song(
      id: '${json['id'] ?? ''}',
      title: '${json['name'] ?? 'Untitled'}',
      artist: '${json['artist_name'] ?? 'Unknown artist'}',
      album: '${json['album_name'] ?? ''}',
      imageUrl: '${json['image'] ?? json['album_image'] ?? ''}',
      audioUrl: '${json['audio'] ?? ''}',
      durationSeconds: int.tryParse('${json['duration'] ?? 0}') ?? 0,
    );
  }
}

class JamendoService {
  static Future<List<Song>> search(String query, {int limit = 30}) async {
    if (kJamendoClientId.isEmpty) {
      throw Exception(
        'Jamendo client ID is missing. Add the JAMENDO_CLIENT_ID GitHub secret.',
      );
    }

    final uri = Uri.https('api.jamendo.com', '/v3.0/tracks/', {
      'client_id': kJamendoClientId,
      'format': 'json',
      'limit': '$limit',
      'search': query,
      'type': 'single albumtrack',
      'audioformat': 'mp32',
      'imagesize': '300',
    });

    final response = await http.get(uri).timeout(const Duration(seconds: 25));
    if (response.statusCode != 200) {
      throw Exception('Jamendo returned HTTP ${response.statusCode}.');
    }

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    if (decoded['headers'] is Map &&
        (decoded['headers']['status']?.toString() ?? '') != 'success') {
      throw Exception(
        decoded['headers']['error_message']?.toString() ??
            'Jamendo could not complete the search.',
      );
    }

    final results = (decoded['results'] as List<dynamic>? ?? []);
    final songs = results
        .whereType<Map<String, dynamic>>()
        .map(Song.fromJson)
        .where((song) => song.id.isNotEmpty && song.audioUrl.startsWith('http'))
        .toList();

    return songs;
  }
}

class MusicController {
  MusicController._();
  static final MusicController instance = MusicController._();

  final AudioPlayer player = AudioPlayer();
  List<Song> queue = [];

  Future<void> playQueue(List<Song> songs, int startIndex) async {
    if (songs.isEmpty) return;
    queue = List<Song>.from(songs);

    final sources = queue.map((song) {
      return AudioSource.uri(
        Uri.parse(song.audioUrl),
        tag: MediaItem(
          id: song.id,
          title: song.title,
          artist: song.artist,
          album: song.album.isEmpty ? 'Jamendo' : song.album,
          artUri: song.imageUrl.startsWith('http')
              ? Uri.parse(song.imageUrl)
              : null,
        ),
      );
    }).toList();

    await player.setAudioSource(
      ConcatenatingAudioSource(children: sources),
      initialIndex: startIndex.clamp(0, queue.length - 1).toInt(),
      initialPosition: Duration.zero,
    );
    await player.play();
  }

  Song? get currentSong {
    final index = player.currentIndex;
    if (index == null || index < 0 || index >= queue.length) return null;
    return queue[index];
  }
}

class MyMusicApp extends StatelessWidget {
  const MyMusicApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'My Music',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF121212),
        colorScheme: ColorScheme.fromSeed(
          seedColor: kGreen,
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const AppShell(),
    );
  }
}

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int selectedTab = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: IndexedStack(
          index: selectedTab,
          children: const [HomeScreen(), SearchScreen()],
        ),
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const MiniPlayer(),
          NavigationBar(
            selectedIndex: selectedTab,
            onDestinationSelected: (value) {
              setState(() => selectedTab = value);
            },
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home),
                label: 'Home',
              ),
              NavigationDestination(
                icon: Icon(Icons.search),
                label: 'Search',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const categories = [
    'Featured',
    'Pop',
    'Electronic',
    'Jazz',
    'Rock',
    'Hip hop',
    'Instrumental',
    'Relaxation',
  ];

  String selectedCategory = 'Featured';
  late Future<List<Song>> songsFuture;

  String get query =>
      selectedCategory == 'Featured' ? 'pop' : selectedCategory;

  @override
  void initState() {
    super.initState();
    songsFuture = JamendoService.search(query);
  }

  void selectCategory(String category) {
    setState(() {
      selectedCategory = category;
      songsFuture = JamendoService.search(
        category == 'Featured' ? 'pop' : category,
      );
    });
  }

  Future<void> openSong(List<Song> songs, int index) async {
    try {
      await MusicController.instance.playQueue(songs, index);
      if (!mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const NowPlayingScreen()),
      );
    } catch (error) {
      if (!mounted) return;
      showMessage(context, 'Could not play this track: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.only(bottom: 20),
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(18, 18, 18, 12),
          child: Text(
            'Good music. No video.',
            style: TextStyle(fontSize: 27, fontWeight: FontWeight.bold),
          ),
        ),
        SizedBox(
          height: 46,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            children: categories.map((category) {
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(category),
                  selected: selectedCategory == category,
                  onSelected: (_) => selectCategory(category),
                  selectedColor: kGreen,
                ),
              );
            }).toList(),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 20, 18, 8),
          child: Text(
            selectedCategory == 'Featured'
                ? 'Featured on Jamendo'
                : selectedCategory,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
        ),
        FutureBuilder<List<Song>>(
          future: songsFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const SizedBox(
                height: 220,
                child: Center(child: CircularProgressIndicator()),
              );
            }
            if (snapshot.hasError) {
              return ErrorPanel(message: '${snapshot.error}');
            }
            final songs = snapshot.data ?? [];
            if (songs.isEmpty) {
              return const ErrorPanel(
                message:
                    'No playable tracks were returned. Try another category or search.',
              );
            }
            return SizedBox(
              height: 220,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                itemCount: songs.length,
                itemBuilder: (context, index) {
                  final song = songs[index];
                  return SizedBox(
                    width: 148,
                    child: InkWell(
                      onTap: () => openSong(songs, index),
                      child: Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Artwork(url: song.imageUrl, size: 132),
                            const SizedBox(height: 8),
                            Text(
                              song.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              song.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white60,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            );
          },
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(18, 22, 18, 6),
          child: Text(
            'About this catalogue',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
          ),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 18),
          child: Text(
            'This app searches Jamendo’s independent music catalogue. '
            'Popular film songs may not be available. Search results are '
            'played from the audio stream supplied by Jamendo.',
            style: TextStyle(color: Colors.white60, height: 1.4),
          ),
        ),
      ],
    );
  }
}

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final TextEditingController controller = TextEditingController();
  List<Song> results = [];
  bool loading = false;
  String? error;
  bool searched = false;

  Future<void> search() async {
    final query = controller.text.trim();
    if (query.isEmpty) return;

    setState(() {
      loading = true;
      error = null;
      searched = true;
    });

    try {
      final found = await JamendoService.search(query);
      if (!mounted) return;
      setState(() => results = found);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        results = [];
        error = '$e';
      });
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> openSong(int index) async {
    try {
      await MusicController.instance.playQueue(results, index);
      if (!mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const NowPlayingScreen()),
      );
    } catch (e) {
      if (mounted) showMessage(context, 'Could not play this track: $e');
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 12),
          child: TextField(
            controller: controller,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => search(),
            decoration: InputDecoration(
              hintText: 'Search Jamendo tracks or artists',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: IconButton(
                icon: const Icon(Icons.arrow_forward),
                onPressed: search,
              ),
              filled: true,
              fillColor: const Color(0xFF282828),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(30),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        if (loading) const LinearProgressIndicator(color: kGreen),
        if (error != null)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(error!, style: const TextStyle(color: Colors.orange)),
          ),
        Expanded(
          child: loading
              ? const Center(child: CircularProgressIndicator())
              : results.isEmpty
                  ? Center(
                      child: Text(
                        searched
                            ? 'No matching playable tracks found.'
                            : 'Search for a track, artist or genre.',
                        style: const TextStyle(color: Colors.white60),
                      ),
                    )
                  : ListView.builder(
                      itemCount: results.length,
                      itemBuilder: (context, index) {
                        final song = results[index];
                        return ListTile(
                          leading: Artwork(url: song.imageUrl, size: 54),
                          title: Text(
                            song.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            song.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: Text(formatDuration(
                            Duration(seconds: song.durationSeconds),
                          )),
                          onTap: () => openSong(index),
                        );
                      },
                    ),
        ),
      ],
    );
  }
}

class NowPlayingScreen extends StatefulWidget {
  const NowPlayingScreen({super.key});

  @override
  State<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends State<NowPlayingScreen> {
  final MusicController music = MusicController.instance;
  StreamSubscription<int?>? indexSubscription;

  @override
  void initState() {
    super.initState();
    indexSubscription = music.player.currentIndexStream.listen((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    indexSubscription?.cancel();
    super.dispose();
  }

  Song? get song => music.currentSong;

  Future<void> previous() async {
    if (music.player.position > const Duration(seconds: 3)) {
      await music.player.seek(Duration.zero);
    } else {
      await music.player.seekToPrevious();
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = song;
    if (current == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Now playing')),
        body: const Center(child: Text('No track selected')),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Now playing')),
      body: StreamBuilder<PlayerState>(
        stream: music.player.playerStateStream,
        builder: (context, snapshot) {
          final state = snapshot.data;
          final playing = state?.playing ?? false;
          final buffering =
              state?.processingState == ProcessingState.loading ||
              state?.processingState == ProcessingState.buffering;

          return ListView(
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 30),
            children: [
              const SizedBox(height: 12),
              Center(child: Artwork(url: current.imageUrl, size: 300)),
              const SizedBox(height: 28),
              Text(
                current.title,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 23,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                current.artist,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white60, fontSize: 16),
              ),
              const SizedBox(height: 24),
              StreamBuilder<Duration>(
                stream: music.player.positionStream,
                builder: (context, positionSnapshot) {
                  final position = positionSnapshot.data ?? Duration.zero;
                  final duration =
                      music.player.duration ??
                      Duration(seconds: current.durationSeconds);
                  final maxMs = duration.inMilliseconds > 0
                      ? duration.inMilliseconds.toDouble()
                      : 1.0;
                  final value = position.inMilliseconds
                      .clamp(0, maxMs.toInt())
                      .toDouble();

                  return Column(
                    children: [
                      Slider(
                        value: value,
                        max: maxMs,
                        activeColor: kGreen,
                        onChanged: (v) {
                          music.player.seek(
                            Duration(milliseconds: v.round()),
                          );
                        },
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(formatDuration(position)),
                          Text(formatDuration(duration)),
                        ],
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  StreamBuilder<bool>(
                    stream: music.player.shuffleModeEnabledStream,
                    builder: (context, snapshot) {
                      final enabled = snapshot.data ?? false;
                      return IconButton(
                        icon: Icon(
                          Icons.shuffle,
                          color: enabled ? kGreen : Colors.white,
                        ),
                        onPressed: () =>
                            music.player.setShuffleModeEnabled(!enabled),
                      );
                    },
                  ),
                  IconButton(
                    iconSize: 42,
                    icon: const Icon(Icons.skip_previous),
                    onPressed: previous,
                  ),
                  SizedBox(
                    width: 72,
                    height: 72,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: kGreen,
                        shape: const CircleBorder(),
                      ),
                      onPressed: buffering
                          ? null
                          : () {
                              if (playing) {
                                music.player.pause();
                              } else {
                                music.player.play();
                              }
                            },
                      child: buffering
                          ? const SizedBox(
                              width: 25,
                              height: 25,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.black,
                              ),
                            )
                          : Icon(
                              playing ? Icons.pause : Icons.play_arrow,
                              color: Colors.black,
                              size: 38,
                            ),
                    ),
                  ),
                  IconButton(
                    iconSize: 42,
                    icon: const Icon(Icons.skip_next),
                    onPressed: music.player.seekToNext,
                  ),
                  StreamBuilder<LoopMode>(
                    stream: music.player.loopModeStream,
                    builder: (context, snapshot) {
                      final mode = snapshot.data ?? LoopMode.off;
                      return IconButton(
                        icon: Icon(
                          mode == LoopMode.all
                              ? Icons.repeat
                              : Icons.repeat,
                          color: mode == LoopMode.off ? Colors.white : kGreen,
                        ),
                        onPressed: () {
                          music.player.setLoopMode(
                            mode == LoopMode.off ? LoopMode.all : LoopMode.off,
                          );
                        },
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 24),
              const Text(
                'Up next',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              ...music.queue.asMap().entries.map((entry) {
                final index = entry.key;
                final item = entry.value;
                final isCurrent = index == music.player.currentIndex;
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Artwork(url: item.imageUrl, size: 48),
                  title: Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(item.artist),
                  trailing: isCurrent
                      ? const Icon(Icons.equalizer, color: kGreen)
                      : null,
                  onTap: () => music.player.seek(Duration.zero, index: index),
                );
              }),
            ],
          );
        },
      ),
    );
  }
}

class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final music = MusicController.instance;
    return StreamBuilder<int?>(
      stream: music.player.currentIndexStream,
      builder: (context, snapshot) {
        final current = music.currentSong;
        if (current == null) return const SizedBox.shrink();

        return Material(
          color: const Color(0xFF282828),
          child: ListTile(
            dense: true,
            leading: Artwork(url: current.imageUrl, size: 42),
            title: Text(
              current.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              current.artist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: StreamBuilder<PlayerState>(
              stream: music.player.playerStateStream,
              builder: (context, stateSnapshot) {
                final playing = stateSnapshot.data?.playing ?? false;
                final loading =
                    stateSnapshot.data?.processingState ==
                        ProcessingState.loading ||
                    stateSnapshot.data?.processingState ==
                        ProcessingState.buffering;
                return IconButton(
                  icon: loading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(playing ? Icons.pause : Icons.play_arrow),
                  onPressed: loading
                      ? null
                      : () {
                          if (playing) {
                            music.player.pause();
                          } else {
                            music.player.play();
                          }
                        },
                );
              },
            ),
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const NowPlayingScreen(),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class Artwork extends StatelessWidget {
  final String url;
  final double size;

  const Artwork({super.key, required this.url, required this.size});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: url.startsWith('http')
          ? Image.network(
              url,
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => placeholder(),
            )
          : placeholder(),
    );
  }

  Widget placeholder() => Container(
        width: size,
        height: size,
        color: const Color(0xFF303030),
        alignment: Alignment.center,
        child: const Icon(Icons.music_note, size: 42, color: Colors.white54),
      );
}

class ErrorPanel extends StatelessWidget {
  final String message;
  const ErrorPanel({super.key, required this.message});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Text(
        message,
        style: const TextStyle(color: Colors.orangeAccent),
      ),
    );
  }
}

void showMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(message)),
  );
}

String formatDuration(Duration duration) {
  final minutes = duration.inMinutes;
  final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '$minutes:$seconds';
}
