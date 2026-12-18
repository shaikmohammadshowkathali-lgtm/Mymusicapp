import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

// Free key: Google Cloud Console > enable "YouTube Data API v3" > Credentials > API key
const ytKey = 'AIzaSyCP2z-idAhngc2vfIbJEom-_c0mXsSDD3c';
const green = Color(0xFF1DB954);

class Song {
  final String id, title, artist, image;
  Song(this.id, this.title, this.artist, this.image);
}

String _clean(String s) => s
    .replaceAll('&amp;', '&')
    .replaceAll('&#39;', "'")
    .replaceAll('&quot;', '"');

Future<List<Song>> _fetch(String q) async {
  final uri = Uri.https('www.googleapis.com', '/youtube/v3/search', {
    'part': 'snippet',
    'type': 'video',
    'videoCategoryId': '10',
    'videoEmbeddable': 'true',
    'maxResults': '20',
    'q': q,
    'key': ytKey,
  });
  final j = jsonDecode((await http.get(uri)).body);
  if (j['items'] == null) throw Exception(j['error']?['message'] ?? 'No results');
  return (j['items'] as List).map((e) {
    final s = e['snippet'];
    return Song(e['id']['videoId'], _clean(s['title']), _clean(s['channelTitle']),
        s['thumbnails']['medium']['url']);
  }).toList();
}

final Map<String, Future<List<Song>>> _cache = {};
Future<List<Song>> getSongs(String q) {
  final f = _cache.putIfAbsent(q, () => _fetch(q));
  f.catchError((_) {
    _cache.remove(q);
    return <Song>[];
  });
  return f;
}

void openPlayer(BuildContext c, List<Song> q, int i) =>
    Navigator.push(c, MaterialPageRoute(builder: (_) => NowPlaying(q, i)));

void main() => runApp(const MyApp());

class MyApp extends StatelessWidget {
  const MyApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'My Music',
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark(useMaterial3: true).copyWith(
          scaffoldBackgroundColor: const Color(0xFF121212),
          colorScheme:
              ColorScheme.fromSeed(seedColor: green, brightness: Brightness.dark),
        ),
        home: const Shell(),
      );
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int tab = 0;
  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
            child: IndexedStack(index: tab, children: const [HomeTab(), SearchTab()])),
        bottomNavigationBar: NavigationBar(
          selectedIndex: tab,
          onDestinationSelected: (i) => setState(() => tab = i),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.home), label: 'Home'),
            NavigationDestination(icon: Icon(Icons.search), label: 'Search'),
          ],
        ),
      );
}

class HomeTab extends StatefulWidget {
  const HomeTab({super.key});
  @override
  State<HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<HomeTab> {
  String lang = 'Telugu';
  static const langs = ['Telugu', 'Hindi', 'Tamil', 'Malayalam', 'Kannada', 'English', 'Punjabi'];
  static const kinds = ['Trending hits', 'Romantic melodies', 'Dance party'];

  Widget section(String kind) => FutureBuilder<List<Song>>(
        future: getSongs('$lang $kind songs official video'),
        builder: (_, s) {
          Widget body;
          if (s.connectionState != ConnectionState.done) {
            body = const SizedBox(
                height: 190, child: Center(child: CircularProgressIndicator()));
          } else if (s.hasError) {
            body = Padding(
                padding: const EdgeInsets.all(16),
                child: Text('Could not load: ${s.error}'));
          } else {
            final l = s.data!;
            body = SizedBox(
              height: 200,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                itemCount: l.length,
                itemBuilder: (_, i) => GestureDetector(
                  onTap: () => openPlayer(context, l, i),
                  child: Container(
                    width: 140,
                    margin: const EdgeInsets.only(right: 12),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.network(l[i].image,
                              width: 140, height: 140, fit: BoxFit.cover)),
                      const SizedBox(height: 6),
                      Text(l[i].title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12)),
                    ]),
                  ),
                ),
              ),
            );
          }
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 10),
                child: Text('$lang $kind',
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold))),
            body,
          ]);
        },
      );

  @override
  Widget build(BuildContext context) => ListView(children: [
        const Padding(
            padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text('Good evening',
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold))),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(children: [
            for (final l in langs)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                    label: Text(l),
                    selected: lang == l,
                    onSelected: (_) => setState(() => lang = l)),
              ),
          ]),
        ),
        for (final k in kinds) section(k),
        const SizedBox(height: 24),
      ]);
}

class SearchTab extends StatefulWidget {
  const SearchTab({super.key});
  @override
  State<SearchTab> createState() => _SearchTabState();
}

class _SearchTabState extends State<SearchTab> {
  final ctrl = TextEditingController();
  List<Song> res = [];
  bool loading = false;
  String? err;

  Future<void> _go(String q) async {
    if (q.trim().isEmpty) return;
    setState(() {
      loading = true;
      err = null;
    });
    try {
      res = await getSongs('$q song official video');
    } catch (e) {
      err = '$e';
    }
    if (mounted) setState(() => loading = false);
  }

  @override
  Widget build(BuildContext context) => Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            controller: ctrl,
            textInputAction: TextInputAction.search,
            onSubmitted: _go,
            decoration: InputDecoration(
              hintText: 'Songs, movies, singers...',
              prefixIcon: const Icon(Icons.search),
              filled: true,
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(30), borderSide: BorderSide.none),
            ),
          ),
        ),
        if (err != null) Padding(padding: const EdgeInsets.all(16), child: Text(err!)),
        Expanded(
          child: loading
              ? const Center(child: CircularProgressIndicator())
              : ListView.builder(
                  itemCount: res.length,
                  itemBuilder: (_, i) => ListTile(
                    leading: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: Image.network(res[i].image,
                            width: 64, height: 48, fit: BoxFit.cover)),
                    title: Text(res[i].title, maxLines: 2, overflow: TextOverflow.ellipsis),
                    subtitle: Text(res[i].artist),
                    onTap: () => openPlayer(context, res, i),
                  ),
                ),
        ),
      ]);
}

class NowPlaying extends StatefulWidget {
  final List<Song> queue;
  final int index;
  const NowPlaying(this.queue, this.index, {super.key});
  @override
  State<NowPlaying> createState() => _NowPlayingState();
}

class _NowPlayingState extends State<NowPlaying> {
  late final YoutubePlayerController c;
  late int i;
  bool shuffle = false;

  @override
  void initState() {
    super.initState();
    i = widget.index;
    c = YoutubePlayerController.fromVideoId(
      videoId: widget.queue[i].id,
      autoPlay: true,
      params: const YoutubePlayerParams(showFullscreenButton: true),
    );
    c.listen((v) {
      if (v.playerState == PlayerState.ended) _step(1);
    });
  }

  void _jump(int n) {
    setState(() => i = n);
    c.loadVideoById(videoId: widget.queue[n].id);
  }

  void _step(int d) {
    final len = widget.queue.length;
    final n = shuffle && d > 0 ? Random().nextInt(len) : i + d;
    if (n >= 0 && n < len) _jump(n);
  }

  @override
  void dispose() {
    c.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = widget.queue;
    return Scaffold(
      appBar: AppBar(title: const Text('Now playing')),
      body: ListView(children: [
        YoutubePlayer(controller: c, aspectRatio: 16 / 9),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(q[i].title,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text(q[i].artist, style: const TextStyle(color: Colors.grey)),
          ]),
        ),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          IconButton(
              icon: Icon(Icons.shuffle, color: shuffle ? green : null),
              onPressed: () => setState(() => shuffle = !shuffle)),
          IconButton(
              iconSize: 44,
              icon: const Icon(Icons.skip_previous),
              onPressed: () => _step(-1)),
          IconButton(
              iconSize: 44, icon: const Icon(Icons.skip_next), onPressed: () => _step(1)),
        ]),
        const Padding(
            padding: EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text('Up next',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
        for (var k = i + 1; k < q.length; k++)
          ListTile(
            leading: Image.network(q[k].image, width: 64, height: 48, fit: BoxFit.cover),
            title: Text(q[k].title, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Text(q[k].artist),
            onTap: () => _jump(k),
          ),
      ]),
    );
  }
}
