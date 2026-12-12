import 'dart:async';
import 'package:better_player_plus/better_player_plus.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'free_channels.dart';

const _kNeon = Color(0xFFE50914);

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
    if (!mounted) return;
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
      backgroundColor: const Color(0xFF0B0B0B),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    decoration: InputDecoration(
                      hintText: "Rechercher (MBC, Echorouk, beIN, France)...",
                      prefixIcon: const Icon(Icons.search),
                      filled: true,
                      fillColor: const Color(0xFF141414),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide.none,
                      ),
                      isDense: true,
                    ),
                    onChanged: (val) => setState(() => _searchQuery = val),
                  ),
                ),
                const SizedBox(width: 10),
                IconButton(
                  icon: _isLoading
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2, color: _kNeon),
                        )
                      : const Icon(Icons.sync, color: Colors.white),
                  onPressed: _refreshOnlineM3u,
                ),
              ],
            ),
          ),
          SizedBox(
            height: 46,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: _categories.map((cat) {
                final sel = _selectedCategory == cat;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(cat),
                    selected: sel,
                    selectedColor: _kNeon,
                    onSelected: (_) => setState(() => _selectedCategory = cat),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: _isLoading && filtered.isEmpty
                ? const Center(child: CircularProgressIndicator(color: _kNeon))
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final ch = filtered[index];
                      return Card(
                        color: const Color(0xFF141414),
                        margin: const EdgeInsets.symmetric(vertical: 4),
                        child: ListTile(
                          leading: SizedBox(
                            width: 48,
                            height: 36,
                            child: CachedNetworkImage(
                              imageUrl: ch.logo,
                              fit: BoxFit.contain,
                              errorWidget: (_, __, ___) => const Icon(Icons.live_tv, color: Colors.white54),
                            ),
                          ),
                          title: Text(ch.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Text(ch.category, style: const TextStyle(color: Colors.white54)),
                          trailing: const Icon(Icons.play_arrow_rounded, color: _kNeon, size: 30),
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => FreePlayerPage(
                                channels: filtered,
                                initialIndex: index,
                              ),
                            ),
                          ),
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
  final List<FreeChannel> channels;
  final int initialIndex;

  const FreePlayerPage({
    super.key,
    required this.channels,
    required this.initialIndex,
  });

  @override
  State<FreePlayerPage> createState() => _FreePlayerPageState();
}

class _FreePlayerPageState extends State<FreePlayerPage> {
  static const _fits = [BoxFit.contain, BoxFit.cover, BoxFit.fill];
  static const _fitNames = ['Ajuster', 'Zoom', 'Étirer'];

  BetterPlayerController? _controller;
  final _focus = FocusNode();
  Timer? _hide, _retryTimer, _stallTimer;

  late int _idx;
  int _fit = 0;
  int _gen = 0;
  bool _show = true;
  bool _buffering = true;
  String? _error;
  int _retries = 0;
  String _qualityMode = "Auto";

  FreeChannel get _channel => widget.channels[_idx];

  @override
  void initState() {
    super.initState();
    _idx = widget.initialIndex;

    // Anti-veille et plein écran TV identique à PlayerScreen
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

    _openCurrent();
  }

  void _openCurrent() {
    final gen = ++_gen;
    final old = _controller;
    _controller = null;
    old?.dispose();

    setState(() {
      _error = null;
      _buffering = true;
      _qualityMode = "Auto";
    });

    final dataSource = BetterPlayerDataSource(
      BetterPlayerDataSourceType.network,
      _channel.url.trim(),
      liveStream: true,
      videoFormat: BetterPlayerVideoFormat.hls,
      bufferingConfiguration: const BetterPlayerBufferingConfiguration(
        minBufferMs: 8000,
        maxBufferMs: 30000,
        bufferForPlaybackMs: 1500,
        bufferForPlaybackAfterRebufferMs: 3000,
      ),
      headers: const {
        'User-Agent': 'VLC/3.0.18 LibVLC/3.0.18',
        'Connection': 'keep-alive',
      },
    );

    final ctrl = BetterPlayerController(
      BetterPlayerConfiguration(
        autoPlay: true,
        fit: _fits[_fit],
        allowedScreenSleep: false,
        handleLifecycle: true,
        controlsConfiguration: const BetterPlayerControlsConfiguration(
          showControls: false,
        ),
        eventListener: (event) {
          if (!mounted || gen != _gen) return;
          final type = event.betterPlayerEventType;
          if (type == BetterPlayerEventType.exception && _error == null) {
            _stallTimer?.cancel();
            if (_retries < 4) {
              _retries++;
              _retryTimer?.cancel();
              _retryTimer = Timer(const Duration(seconds: 3), () {
                if (mounted) _openCurrent();
              });
            } else {
              setState(() {
                _buffering = false;
                _error = "Flux hors ligne";
              });
            }
          } else if (type == BetterPlayerEventType.bufferingStart) {
            setState(() => _buffering = true);
            _stallTimer?.cancel();
            _stallTimer = Timer(const Duration(seconds: 8), () {
              if (mounted && gen == _gen && _buffering) _openCurrent();
            });
          } else if (type == BetterPlayerEventType.bufferingEnd ||
              type == BetterPlayerEventType.play ||
              type == BetterPlayerEventType.initialized) {
            _stallTimer?.cancel();
            _retries = 0;
            setState(() => _buffering = false);
          }
        },
      ),
      betterPlayerDataSource: dataSource,
    );

    setState(() => _controller = ctrl);
    _bumpControls();
  }

  void _setQuality(String mode) {
    setState(() => _qualityMode = mode);
    _bumpControls();
    final ctrl = _controller;
    if (ctrl == null) return;

    final tracks = ctrl.betterPlayerAsmsTracks
        .where((t) => (t.height ?? 0) > 0)
        .toList()
      ..sort((a, b) => (a.height ?? 0).compareTo(b.height ?? 0));

    if (mode == "Auto" || tracks.isEmpty) {
      ctrl.setTrack(BetterPlayerAsmsTrack.defaultTrack());
    } else if (mode == "Low") {
      ctrl.setTrack(tracks.first);
    } else if (mode == "SD") {
      ctrl.setTrack(tracks[tracks.length ~/ 2]);
    } else if (mode == "HD") {
      ctrl.setTrack(tracks.last);
    }
  }

  void _zap(int delta) {
    setState(() {
      _idx = (_idx + delta + widget.channels.length) % widget.channels.length;
      _show = true;
    });
    _openCurrent();
  }

    void _bumpControls() {
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _show = false);
    });
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final k = event.logicalKey;

    if (k == LogicalKeyboardKey.escape ||
        k == LogicalKeyboardKey.goBack ||
        k == LogicalKeyboardKey.browserBack) {
      if (_show) {
        setState(() => _show = false);
        return KeyEventResult.handled;
      }
      Navigator.of(context).maybePop();
      return KeyEventResult.handled;
    }

    if (k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.channelUp) {
      _zap(1);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowDown ||
        k == LogicalKeyboardKey.channelDown) {
      _zap(-1);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.select || k == LogicalKeyboardKey.enter) {
      setState(() => _show = !_show);
      if (_show) _bumpControls();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    _hide?.cancel();
    _retryTimer?.cancel();
    _stallTimer?.cancel();
    _controller?.dispose();
    _focus.dispose();
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = _controller;

    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: GestureDetector(
          onTap: () {
            setState(() => _show = !_show);
            if (_show) _bumpControls();
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (ctrl != null) BetterPlayer(controller: ctrl),
              if (_buffering && _error == null)
                const Center(child: CircularProgressIndicator(color: _kNeon)),
              if (_error != null)
                Center(
                  child: ElevatedButton.icon(
                    onPressed: _openCurrent,
                    icon: const Icon(Icons.refresh),
                    label: Text("${_channel.name} indisponible - Réessayer"),
                  ),
                ),
              if (_show)
                Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.black87, Colors.transparent, Colors.black87],
                    ),
                  ),
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          IconButton(
                            icon: const Icon(Icons.arrow_back, color: Colors.white),
                            onPressed: () => Navigator.of(context).maybePop(),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              '${_idx + 1}. ${_channel.name}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 20,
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
                                selectedColor: _kNeon,
                                onSelected: (_) => _setQuality(mode),
                              ),
                            );
                          }),
                          const SizedBox(width: 8),
                          TextButton(
                            onPressed: () {
                              setState(() => _fit = (_fit + 1) % _fits.length);
                              ctrl?.setOverriddenFit(_fits[_fit]);
                              _bumpControls();
                            },
                            child: Text(
                              _fitNames[_fit],
                              style: const TextStyle(color: Colors.white),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
