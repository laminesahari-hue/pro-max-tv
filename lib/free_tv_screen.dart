import 'dart:async';
import 'package:better_player_plus/better_player_plus.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'free_channels.dart';

const _kNeon = Color(0xFF2D6BFF);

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

  final List<String> _categories = [
    "Toutes",
    "Algérie",
    "MBC",
    "France",
    "Sports"
  ];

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

  Widget _buildCategoriesColumn() {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF0C101B),
        border: Border(right: BorderSide(color: Colors.white10)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 12, 12),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'DOSSIERS TV GRATUITE',
                    style: TextStyle(
                      color: Colors.white54,
                      fontSize: 12,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.0,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Actualiser',
                  icon: _isLoading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: _kNeon),
                        )
                      : const Icon(Icons.sync_rounded,
                          color: Colors.white70, size: 20),
                  onPressed: _refreshOnlineM3u,
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 16),
              itemCount: _categories.length,
              itemBuilder: (_, i) {
                final cat = _categories[i];
                final sel = _selectedCategory == cat;
                final count = cat == "Toutes"
                    ? _channels.length
                    : _channels.where((c) => c.category == cat).length;

                return Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: InkWell(
                    onTap: () => setState(() => _selectedCategory = cat),
                    borderRadius: BorderRadius.circular(10),
                    child: Builder(
                      builder: (ctx) {
                        final focused = Focus.of(ctx).hasFocus;
                        final active = sel || focused;
                        return AnimatedContainer(
                          duration: const Duration(milliseconds: 130),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            color: focused
                                ? _kNeon
                                : sel
                                    ? _kNeon.withValues(alpha: 0.22)
                                    : Colors.transparent,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: focused
                                  ? Colors.white
                                  : sel
                                      ? _kNeon
                                      : Colors.transparent,
                              width: 1.5,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                i == 0
                                    ? Icons.grid_view_rounded
                                    : Icons.folder_outlined,
                                size: 18,
                                color: active ? Colors.white : Colors.white54,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  cat,
                                  style: TextStyle(
                                    color:
                                        active ? Colors.white : Colors.white70,
                                    fontSize: 14,
                                    fontWeight: active
                                        ? FontWeight.w800
                                        : FontWeight.w500,
                                  ),
                                ),
                              ),
                              Text(
                                '$count',
                                style: TextStyle(
                                  color: focused
                                      ? Colors.white
                                      : (sel ? _kNeon : Colors.white38),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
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

  Widget _buildChannelsColumn(List<FreeChannel> filtered, bool isWide) {
    return Container(
      color: const Color(0xFF0A0D16),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      hintText: "Rechercher (MBC, Echorouk, beIN, France)...",
                      hintStyle: const TextStyle(color: Colors.white38),
                      prefixIcon:
                          const Icon(Icons.search, color: Colors.white54),
                      filled: true,
                      fillColor: const Color(0xFF131826),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: Colors.white10),
                      ),
                      isDense: true,
                    ),
                    onChanged: (val) => setState(() => _searchQuery = val),
                  ),
                ),
                if (!isWide) ...[
                  const SizedBox(width: 8),
                  IconButton(
                    icon: const Icon(Icons.sync, color: Colors.white),
                    onPressed: _refreshOnlineM3u,
                  ),
                ],
              ],
            ),
          ),
          if (!isWide)
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                children: _categories.map((cat) {
                  final sel = _selectedCategory == cat;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(cat),
                      selected: sel,
                      selectedColor: _kNeon,
                      onSelected: (_) =>
                          setState(() => _selectedCategory = cat),
                    ),
                  );
                }).toList(),
              ),
            ),
          Expanded(
            child: _isLoading && filtered.isEmpty
                ? const Center(child: CircularProgressIndicator(color: _kNeon))
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final ch = filtered[index];
                      final numStr = (index + 1).toString().padLeft(2, '0');
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: InkWell(
                          autofocus: index == 0,
                          borderRadius: BorderRadius.circular(11),
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => FreePlayerPage(
                                channels: filtered,
                                initialIndex: index,
                              ),
                            ),
                          ),
                          child: Builder(
                            builder: (ctx) {
                              final focused = Focus.of(ctx).hasFocus;
                              return AnimatedContainer(
                                                                duration: const Duration(milliseconds: 120),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 10),
                                decoration: BoxDecoration(
                                  color: focused
                                      ? _kNeon.withValues(alpha: 0.25)
                                      : const Color(0xFF131826),
                                  borderRadius: BorderRadius.circular(11),
                                  border: Border.all(
                                    color: focused ? _kNeon : Colors.white10,
                                    width: focused ? 2 : 1,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    SizedBox(
                                      width: 30,
                                      child: Text(
                                        numStr,
                                        style: TextStyle(
                                          color: focused
                                              ? Colors.white
                                              : Colors.white54,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                    Container(
                                      width: 52,
                                      height: 34,
                                      padding: const EdgeInsets.all(4),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF1A2236),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: CachedNetworkImage(
                                        imageUrl: ch.logo,
                                        fit: BoxFit.contain,
                                        errorWidget: (_, __, ___) => const Icon(
                                            Icons.live_tv,
                                            size: 20,
                                            color: Colors.white54),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            ch.name,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 14.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          Text(
                                            ch.category,
                                            style: const TextStyle(
                                              color: Color(0xFF93C5FD),
                                              fontSize: 12,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const Icon(Icons.play_arrow_rounded,
                                        color: _kNeon, size: 28),
                                  ],
                                ),
                              );
                            },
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

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.of(context).size.width >= 720;
    final filtered = _channels.where((c) {
      final matchesCat =
          _selectedCategory == "Toutes" || c.category == _selectedCategory;
      final matchesSearch =
          c.name.toLowerCase().contains(_searchQuery.toLowerCase());
      return matchesCat && matchesSearch;
    }).toList();

    return Scaffold(
      backgroundColor: const Color(0xFF0A0D16),
      body: isWide
          ? Row(
              children: [
                Expanded(flex: 1, child: _buildCategoriesColumn()),
                Expanded(
                    flex: 1, child: _buildChannelsColumn(filtered, isWide)),
              ],
            )
          : _buildChannelsColumn(filtered, false),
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
                      colors: [
                        Colors.black87,
                        Colors.transparent,
                        Colors.black87
                      ],
                    ),
                  ),
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          IconButton(
                            icon: const Icon(Icons.arrow_back,
                                color: Colors.white),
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
