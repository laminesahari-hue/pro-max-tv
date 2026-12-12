import 'dart:async';
import 'package:better_player_plus/better_player_plus.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'free_channels.dart';

class FreeTvScreen extends StatefulWidget {
  const FreeTvScreen({super.key});

  @override
  State<FreeTvScreen> createState() => _FreeTvScreenState();
}

class _FreeTvScreenState extends State<FreeTvScreen> {
  List<FreeChannel> _channels = defaultFreeChannels;
  String _selectedCategory = "Toutes";
  String _searchQuery = "";
  bool _isLoading = true;

  final List<String> _categories = ["Toutes", "Algérie", "MBC", "France", "Sports"];

  @override
  void initState() {
    super.initState();
    _refreshOnlineM3u();
  }

  Future<void> _refreshOnlineM3u() async {
    setState(() => _isLoading = true);
    final updated = await fetchM3uFromGithub();
    setState(() {
      _channels = updated;
      _isLoading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _channels.where((c) {
      final matchesCat = _selectedCategory == "Toutes" || c.category == _selectedCategory;
      final matchesSearch = c.name.toLowerCase().contains(_searchQuery.toLowerCase());
      return matchesCat && matchesSearch;
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text("Chaînes Gratuites"),
        actions: [
          IconButton(
            icon: _isLoading
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.sync),
            onPressed: _refreshOnlineM3u,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: TextField(
              decoration: const InputDecoration(
                hintText: "Rechercher (MBC, Echorouk, beIN)...",
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (val) => setState(() => _searchQuery = val),
            ),
          ),
          SizedBox(
            height: 45,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              children: _categories.map((cat) {
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: FilterChip(
                    label: Text(cat),
                    selected: _selectedCategory == cat,
                    onSelected: (_) => setState(() => _selectedCategory = cat),
                  ),
                );
              }).toList(),
            ),
          ),
          Expanded(
            child: _isLoading && filtered.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : ListView.builder(
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final ch = filtered[index];
                      return ListTile(
                        leading: SizedBox(
                          width: 45,
                          height: 35,
                          child: CachedNetworkImage(
                            imageUrl: ch.logo,
                            fit: BoxFit.contain,
                            errorWidget: (_, __, ___) => const Icon(Icons.live_tv),
                          ),
                        ),
                        title: Text(ch.name),
                        subtitle: Text(ch.category),
                        trailing: const Icon(Icons.play_arrow_rounded, size: 30),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => FreePlayerPage(channel: ch)),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class FreePlayerPage extends StatefulWidget {
  final FreeChannel channel;
  const FreePlayerPage({super.key, required this.channel});

  @override
  State<FreePlayerPage> createState() => _FreePlayerPageState();
}

class _FreePlayerPageState extends State<FreePlayerPage> {
  late BetterPlayerController _controller;
  String _qualityMode = "Auto";
  bool _error = false;
  bool _showOverlay = true;
  Timer? _hideTimer;

  @override
  void initState() {
    super.initState();
    _setupPlayer();
    _startHideTimer();
  }

  void _startHideTimer() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _showOverlay = false);
    });
  }

  void _toggleOverlay() {
    setState(() => _showOverlay = !_showOverlay);
    if (_showOverlay) _startHideTimer();
  }

  void _setupPlayer() {
    setState(() => _error = false);
    _controller = BetterPlayerController(
      BetterPlayerConfiguration(
        autoPlay: true,
        fit: BoxFit.contain,
        allowedScreenSleep: false,
        controlsConfiguration: const BetterPlayerControlsConfiguration(
          enableQualities: false,
          enablePlaybackSpeed: false,
          enableFullscreen: false,
          showControls: false,
        ),
        eventListener: (event) {
          if (!mounted) return;
          if (event.betterPlayerEventType == BetterPlayerEventType.exception) {
            setState(() => _error = true);
          }
        },
      ),
      betterPlayerDataSource: BetterPlayerDataSource(
        BetterPlayerDataSourceType.network,
        widget.channel.url,
        liveStream: true,
        videoFormat: BetterPlayerVideoFormat.hls,
        bufferingConfiguration: const BetterPlayerBufferingConfiguration(
          minBufferMs: 5000,
          maxBufferMs: 15000,
          bufferForPlaybackMs: 2500,
          bufferForPlaybackAfterRebufferMs: 5000,
        ),
      ),
    );
  }

  void _setQuality(String mode) {
    setState(() => _qualityMode = mode);
    _startHideTimer();
    final tracks = _controller.betterPlayerAsmsTracks
        .where((t) => (t.height ?? 0) > 0)
        .toList()
      ..sort((a, b) => (a.height ?? 0).compareTo(b.height ?? 0));

    if (mode == "Auto" || tracks.isEmpty) {
      _controller.setTrack(BetterPlayerAsmsTrack.defaultTrack());
    } else if (mode == "Low") {
      _controller.setTrack(tracks.first);
    } else if (mode == "SD") {
      _controller.setTrack(tracks[tracks.length ~/ 2]);
    } else if (mode == "HD") {
      _controller.setTrack(tracks.last);
    }
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        autofocus: true,
        onKeyEvent: (node, event) {
          if (!_showOverlay) {
            setState(() => _showOverlay = true);
          }
          _startHideTimer();
          return KeyEventResult.ignored;
        },
        child: GestureDetector(
          onTap: _toggleOverlay,
          child: Stack(
            fit: StackFit.expand,
            children: [
              _error
                  ? Center(
                      child: ElevatedButton.icon(
                        onPressed: () {
                          _controller.dispose();
                          _setupPlayer();
                        },
                        icon: const Icon(Icons.refresh),
                        label: const Text("Flux hors ligne - Réessayer"),
                      ),
                    )
                  : BetterPlayer(controller: _controller),
              if (_showOverlay)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.black87, Colors.transparent],
                      ),
                    ),
                    child: SafeArea(
                      child: Row(
                        children: [
                          IconButton(
                            icon: const Icon(Icons.arrow_back, color: Colors.white),
                            onPressed: () => Navigator.pop(context),
                          ),
                          Expanded(
                            child: Text(
                              widget.channel.name,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          ...["Auto", "Low", "SD", "HD"].map((mode) {
                            return Padding(
                              padding: const EdgeInsets.only(left: 6),
                              child: ChoiceChip(
                                label: Text(mode),
                                selected: _qualityMode == mode,
                                selectedColor: const Color(0xFFE50914),
                                onSelected: (_) => _setQuality(mode),
                              ),
                            );
                          }),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

                        
