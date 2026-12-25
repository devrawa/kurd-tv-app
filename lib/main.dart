import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:video_player/video_player.dart';

const String kChannelsUrl =
    'https://raw.githubusercontent.com/devrawa/kurdish-tv-api/refs/heads/main/channels.json';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const KurdTvApp());
}

class Channel {
  final String id;
  final String name;
  final String logo;
  final String category;
  final String streamUrl;
  final Map<String, String> headers;

  Channel({
    required this.id,
    required this.name,
    required this.logo,
    required this.category,
    required this.streamUrl,
    required this.headers,
  });

  factory Channel.fromJson(Map<String, dynamic> json) {
    final rawHeaders = json['headers'];
    final Map<String, String> parsedHeaders = {};
    if (rawHeaders is Map) {
      rawHeaders.forEach((k, v) {
        if (k != null && v != null) {
          parsedHeaders[k.toString()] = v.toString();
        }
      });
    }
    return Channel(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? 'بێ ناو').toString(),
      logo: (json['logo'] ?? '').toString(),
      category: (json['category'] ?? 'گشتی').toString(),
      streamUrl: (json['stream_url'] ?? '').toString(),
      headers: parsedHeaders,
    );
  }
}

class KurdTvApp extends StatelessWidget {
  const KurdTvApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'کەناڵە کوردییەکان',
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0F172A),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF38BDF8),
          surface: Color(0xFF1E293B),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF1E293B),
          elevation: 0,
        ),
      ),
      home: const Directionality(
        textDirection: TextDirection.rtl,
        child: TvHomePage(),
      ),
    );
  }
}

class TvHomePage extends StatefulWidget {
  const TvHomePage({super.key});

  @override
  State<TvHomePage> createState() => _TvHomePageState();
}

class _TvHomePageState extends State<TvHomePage> {
  List<Channel> _channels = [];
  bool _loadingList = true;
  String? _listError;
  String _search = '';
  String _selectedCategory = 'هەموو';

  Channel? _currentChannel;
  VideoPlayerController? _controller;
  bool _loadingVideo = false;
  String? _videoError;
  bool _isMuted = false;
  bool _isFullscreen = false;
  bool _showControls = true;
  int _loadRequestId = 0;

  @override
  void initState() {
    super.initState();
    _fetchChannels();
  }

  Future<void> _fetchChannels() async {
    setState(() {
      _loadingList = true;
      _listError = null;
    });

    try {
      final res = await http
          .get(Uri.parse(kChannelsUrl))
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) {
        throw Exception('HTTP ${res.statusCode}');
      }
      final List<dynamic> data = jsonDecode(utf8.decode(res.bodyBytes));
      final loaded = data
          .map((e) => Channel.fromJson(Map<String, dynamic>.from(e)))
          .where((c) => c.streamUrl.isNotEmpty)
          .toList();

      if (!mounted) return;
      setState(() {
        _channels = loaded;
        _loadingList = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingList = false;
        _listError = 'نەتوانرا لیستی کەناڵەکان باربکرێت؛ ئینتەرنێت بپشکنە.';
      });
    }
  }

  Future<void> _playChannel(Channel channel) async {
    final reqId = ++_loadRequestId;
    final oldController = _controller;

    setState(() {
      _currentChannel = channel;
      _controller = null;
      _loadingVideo = true;
      _videoError = null;
      _showControls = true;
    });

    await oldController?.dispose();

    try {
      final controller = VideoPlayerController.networkUrl(
        Uri.parse(channel.streamUrl),
        httpHeaders: channel.headers,
      );
      await controller.initialize();

      if (!mounted || reqId != _loadRequestId) {
        await controller.dispose();
        return;
      }

      await controller.setVolume(_isMuted ? 0.0 : 1.0);
      await controller.play();

      setState(() {
        _controller = controller;
        _loadingVideo = false;
      });
    } catch (e) {
      if (!mounted || reqId != _loadRequestId) return;
      setState(() {
        _loadingVideo = false;
        _videoError = 'پەخشەکە نەکرایەوە؛ دووبارە هەوڵبدە یان کەناڵێکی تر هەڵبژێرە.';
      });
    }
  }

  void _toggleMute() {
    setState(() {
      _isMuted = !_isMuted;
      _controller?.setVolume(_isMuted ? 0.0 : 1.0);
    });
  }

  void _togglePlayPause() {
    final c = _controller;
    if (c == null) return;
    setState(() {
      if (c.value.isPlaying) {
        c.pause();
      } else {
        c.play();
      }
    });
  }

  void _toggleFullscreen() {
    setState(() => _isFullscreen = !_isFullscreen);
    if (_isFullscreen) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    } else {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    }
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    _controller?.dispose();
    super.dispose();
  }

  List<String> get _categories {
    final cats = _channels
        .map((c) => c.category.trim().isEmpty ? 'گشتی' : c.category.trim())
        .toSet()
        .toList()
      ..sort();
    return ['هەموو', ...cats];
  }

  List<Channel> get _filteredChannels {
    final q = _search.toLowerCase();
    return _channels.where((c) {
      final cat = c.category.trim().isEmpty ? 'گشتی' : c.category.trim();
      final matchesCat =
          _selectedCategory == 'هەموو' || cat == _selectedCategory;
      final matchesQuery = q.isEmpty ||
          c.name.toLowerCase().contains(q) ||
          cat.toLowerCase().contains(q);
      return matchesCat && matchesQuery;
    }).toList();
  }

  Widget _buildPlayer({required bool fullscreen}) {
    final c = _controller;
    Widget content;

    if (_currentChannel == null) {
      content = const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.live_tv, size: 48, color: Colors.white54),
            SizedBox(height: 8),
            Text('کەناڵێک لە خوارەوە هەڵبژێرە',
                style: TextStyle(color: Colors.white70)),
          ],
        ),
      );
    } else if (_loadingVideo) {
      content = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(color: Color(0xFF38BDF8)),
            const SizedBox(height: 10),
            Text('بارکردنی ${_currentChannel!.name}...',
                style: const TextStyle(color: Colors.white70)),
          ],
        ),
      );
    } else if (_videoError != null) {
      content = Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline,
                  color: Colors.redAccent, size: 36),
              const SizedBox(height: 8),
              Text(_videoError!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 13)),
              const SizedBox(height: 10),
              ElevatedButton.icon(
                onPressed: () => _playChannel(_currentChannel!),
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('دووبارە هەوڵدانەوە'),
              ),
            ],
          ),
        ),
      );
    } else if (c != null && c.value.isInitialized) {
      content = GestureDetector(
        onTap: () => setState(() => _showControls = !_showControls),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Center(
              child: AspectRatio(
                aspectRatio:
                    c.value.aspectRatio > 0 ? c.value.aspectRatio : 16 / 9,
                child: VideoPlayer(c),
              ),
            ),
            if (_showControls)
              Positioned.fill(
                child: Container(
                  color: const Color.fromRGBO(0, 0, 0, 0.35),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: Colors.red,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: const Text('ڕاستەوخۆ',
                                  style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold)),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _currentChannel!.name,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          IconButton(
                            iconSize: 44,
                            icon: Icon(c.value.isPlaying
                                ? Icons.pause_circle
                                : Icons.play_circle),
                            onPressed: _togglePlayPause,
                          ),
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            IconButton(
                              icon: Icon(_isMuted
                                  ? Icons.volume_off
                                  : Icons.volume_up),
                              onPressed: _toggleMute,
                            ),
                            IconButton(
                              icon: const Icon(Icons.refresh),
                              onPressed: () => _playChannel(_currentChannel!),
                            ),
                            IconButton(
                              icon: Icon(fullscreen
                                  ? Icons.fullscreen_exit
                                  : Icons.fullscreen),
                              onPressed: _toggleFullscreen,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      );
    } else {
      content = const SizedBox.shrink();
    }

    if (fullscreen) {
      return Container(
          color: Colors.black,
          width: double.infinity,
          height: double.infinity,
          child: content);
    }
    return Container(
      color: Colors.black,
      child: AspectRatio(aspectRatio: 16 / 9, child: content),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_isFullscreen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _isFullscreen) {
          _toggleFullscreen();
        }
      },
      child: Scaffold(
        appBar: _isFullscreen
            ? null
            : AppBar(
                title: const Text('کەناڵە کوردییەکان',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                actions: [
                  IconButton(
                    icon: const Icon(Icons.refresh),
                    tooltip: 'نوێکردنەوەی لیست',
                    onPressed: _fetchChannels,
                  ),
                ],
              ),
        body: _isFullscreen
            ? _buildPlayer(fullscreen: true)
            : Column(
                children: [
                  _buildPlayer(fullscreen: false),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                    child: TextField(
                      onChanged: (v) => setState(() => _search = v),
                      decoration: InputDecoration(
                        hintText: 'گەڕان بۆ ناوی کەناڵ...',
                        prefixIcon: const Icon(Icons.search),
                        filled: true,
                        fillColor: const Color(0xFF1E293B),
                        contentPadding: const EdgeInsets.symmetric(
                            vertical: 0, horizontal: 14),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  if (_channels.isNotEmpty)
                    SizedBox(
                      height: 44,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        itemCount: _categories.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (_, i) {
                          final cat = _categories[i];
                          final selected = cat == _selectedCategory;
                          return ChoiceChip(
                            label: Text(cat),
                            selected: selected,
                            onSelected: (_) =>
                                setState(() => _selectedCategory = cat),
                          );
                        },
                      ),
                    ),
                  const SizedBox(height: 6),
                  Expanded(
                    child: _loadingList
                        ? const Center(child: CircularProgressIndicator())
                        : _listError != null
                            ? Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(_listError!,
                                        textAlign: TextAlign.center),
                                    const SizedBox(height: 10),
                                    ElevatedButton(
                                      onPressed: _fetchChannels,
                                      child: const Text('هەوڵدانەوە'),
                                    ),
                                  ],
                                ),
                              )
                            : GridView.builder(
                                padding: const EdgeInsets.all(12),
                                gridDelegate:
                                    const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 3,
                                  crossAxisSpacing: 10,
                                  mainAxisSpacing: 10,
                                  childAspectRatio: 0.88,
                                ),
                                itemCount: _filteredChannels.length,
                                itemBuilder: (_, i) {
                                  final ch = _filteredChannels[i];
                                  final isActive =
                                      _currentChannel?.id == ch.id;
                                  return InkWell(
                                    onTap: () => _playChannel(ch),
                                    borderRadius: BorderRadius.circular(12),
                                    child: Container(
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color: isActive
                                            ? const Color(0xFF0C4A6E)
                                            : const Color(0xFF1E293B),
                                        borderRadius:
                                            BorderRadius.circular(12),
                                        border: Border.all(
                                          color: isActive
                                              ? const Color(0xFF38BDF8)
                                              : Colors.transparent,
                                          width: 2,
                                        ),
                                      ),
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          Container(
                                            width: 48,
                                            height: 48,
                                            padding: const EdgeInsets.all(4),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF0F172A),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                            child: ch.logo.isNotEmpty
                                                ? Image.network(
                                                    ch.logo,
                                                    fit: BoxFit.contain,
                                                    errorBuilder:
                                                        (_, __, ___) =>
                                                            const Icon(
                                                                Icons.tv,
                                                                color: Colors
                                                                    .white54),
                                                  )
                                                : const Icon(Icons.tv,
                                                    color: Colors.white54),
                                          ),
                                          const SizedBox(height: 8),
                                          Text(
                                            ch.name,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            textAlign: TextAlign.center,
                                            style: const TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                  ),
                ],
              ),
      ),
    );
  }
}
