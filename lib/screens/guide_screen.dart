import 'dart:async';
import 'package:better_player_plus/better_player_plus.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../core/models.dart';
import '../core/scope.dart';
import '../data/catalog_repository.dart';
import '../widgets/carousel.dart';
import 'detail_screen.dart';

class GuidePage extends StatefulWidget {
  const GuidePage({super.key});

  @override
  State<GuidePage> createState() => _GuidePageState();
}

class _GuidePageState extends State<GuidePage> {
  late final AppScope app;
  bool _inited = false;
  List<Cat> _cats = [];
  List<Item> _items = [];
  String _cat = 'all';
  bool _loading = true;
  String? _err;

  BetterPlayerController? _pipCtrl;
  Item? _focusedCh;
  Programme? _focusedProg;
  Timer? _debounce;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_inited) {
      _inited = true;
      app = AppScope.of(context);
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _err = null;
    });
    try {
      final cats = await app.repo.categories(Kind.live);
      final items = await app.repo.items(Kind.live);
      if (!mounted) return;
      setState(() {
        _cats = [const Cat('all', 'Toutes'), ...cats];
        _items = items;
        _loading = false;
      });
      if (items.isNotEmpty) _onFocusChannel(items.first);
    } catch (e) {
      if (mounted) setState(() {
        _err = '$e';
        _loading = false;
      });
    }
  }

  void _onFocusChannel(Item ch) {
    if (_focusedCh?.id == ch.id) return;
    setState(() {
      _focusedCh = ch;
      _focusedProg = null;
    });
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), () async {
      if (!mounted || _focusedCh?.id != ch.id) return;
      try {
        final epg = await app.epg.forChannel(ch, limit: 1);
        if (mounted && _focusedCh?.id == ch.id && epg.isNotEmpty) {
          setState(() => _focusedProg = epg.first);
        }
        final url = await app.api.liveStream(
          ch,
          ext: app.store.get<String>('live_ext', 'm3u8'),
        );
        if (!mounted || _focusedCh?.id != ch.id) return;
        final old = _pipCtrl;
        _pipCtrl = null;
        old?.dispose(forceDispose: true);

        final ctrl = BetterPlayerController(
          const BetterPlayerConfiguration(
            autoPlay: true,
            fit: BoxFit.contain,
            controlsConfiguration:
                BetterPlayerControlsConfiguration(showControls: false),
          ),
          betterPlayerDataSource: BetterPlayerDataSource(
            BetterPlayerDataSourceType.network,
            url.trim(),
            liveStream: true,
            headers: const {'User-Agent': 'VLC/3.0.18 LibVLC/3.0.18'},
          ),
        );
        if (mounted && _focusedCh?.id == ch.id) {
          setState(() => _pipCtrl = ctrl);
        } else {
          ctrl.dispose(forceDispose: true);
        }
      } catch (_) {}
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _pipCtrl?.dispose(forceDispose: true);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_err != null) {
      return ErrorView(message: _err!, onRetry: _load);
    }

    final accent = Theme.of(context).colorScheme.primary;
    final list = _cat == 'all'
        ? _items
        : _items.where((c) => c.cat == _cat).toList();

    return Column(
      children: [
        Container(
          height: 170,
          padding: const EdgeInsets.all(14),
          color: const Color(0xFF141414),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      _focusedCh?.name ?? '',
                      style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 15,
                          fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _focusedProg?.title ?? 'Programme en direct',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 19,
                          fontWeight: FontWeight.w900),
                    ),
                  ],
                ),
              ),
              if (_pipCtrl != null)
                SizedBox(
                  width: 250,
                  height: 140,
                  child: BetterPlayer(controller: _pipCtrl!),
                ),
            ],
          ),
        ),
        SizedBox(
          height: 46,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            itemCount: _cats.length,
            itemBuilder: (_, i) {
              final c = _cats[i];
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: ChoiceChip(
                  label: Text(c.name),
                  selected: c.id == _cat,
                  selectedColor: accent,
                  onSelected: (_) => setState(() => _cat = c.id),
                ),
              );
            },
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: list.length,
            itemBuilder: (_, i) {
              final ch = list[i];
              return ListTile(
                leading: ch.image.isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl: ch.image,
                        width: 36,
                        height: 36,
                        errorWidget: (_, __, ___) => const Icon(Icons.tv),
                      )
                    : const Icon(Icons.tv),
                title: Text(ch.name,
                    style: const TextStyle(color: Colors.white)),
                onFocusChange: (f) {
                  if (f) _onFocusChannel(ch);
                },
                onTap: () => openItem(context, ch, channels: list),
              );
            },
          ),
        ),
      ],
    );
  }
}
