import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import '../core/models.dart';
import '../core/scope.dart';
import '../data/catalog_repository.dart';
import '../widgets/carousel.dart';
import 'detail_screen.dart';

class _G {
  final List<Cat> cats;
  final List<Item> items;
  final Map<String, List<Item>> by;
  _G(this.cats, this.items, this.by);
}

class GuidePage extends StatefulWidget {
  const GuidePage({super.key});

  @override
  State<GuidePage> createState() => _GuidePageState();
}

class _GuidePageState extends State<GuidePage> {
  late final AppScope app;
  late Future<_G> _f;
  String _cat = 'all';
  bool _inited = false;

  VideoPlayerController? _pipController;
  Item? _previewChannel;
  Programme? _focusedProg;
  Item? _focusedChannel;
  Timer? _pipDebounce;

  final Map<String, List<Programme>> _epgCache = <String, List<Programme>>{};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_inited) {
      _inited = true;
      app = AppScope.of(context);
      _f = _load();
    }
  }

  @override
  void dispose() {
    _pipDebounce?.cancel();
    _pipController?.dispose();
    super.dispose();
  }

  Future<_G> _load() async {
    final cats = await app.repo.categories(Kind.live);
    final items = await app.repo.items(Kind.live);
    final by = <String, List<Item>>{};
    for (final i in items) {
      by.putIfAbsent(i.cat, () => []).add(i);
    }
    return _G(cats.where((c) => by.containsKey(c.id)).toList(), items, by);
  }

  void _onFocusProgram(Item ch, Programme? p) {
    if (_focusedChannel?.id != ch.id || _focusedProg?.title != p?.title) {
      setState(() {
        _focusedChannel = ch;
        _focusedProg = p;
      });
    }
    if (_previewChannel?.id != ch.id) {
      _previewChannel = ch;
      _pipDebounce?.cancel();
      _pipDebounce = Timer(const Duration(milliseconds: 550), () async {
        if (!mounted || _previewChannel?.id != ch.id) return;
        try {
          final url = await app.api.liveStream(
            ch,
            ext: app.store.get<String>('live_ext', 'm3u8'),
          );
          if (!mounted || _previewChannel?.id != ch.id) return;
          final old = _pipController;
          _pipController = null;
          await old?.dispose();

          final ctrl = VideoPlayerController.networkUrl(
            Uri.parse(url),
            httpHeaders: const <String, String>{
              'User-Agent': 'IPTVSmartersPro',
            },
          );
          await ctrl.initialize();
          if (!mounted || _previewChannel?.id != ch.id) {
            await ctrl.dispose();
            return;
          }
          await ctrl.play();
          setState(() => _pipController = ctrl);
        } catch (_) {}
      });
    }
  }

  String _hm(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  Widget _buildGroupsSidebar(_G d, Color accent, int favCount) {
    final total = d.cats.length + 2;
    return Container(
      width: 215,
      decoration: const BoxDecoration(
        color: Color(0xFF101010),
        border: Border(right: BorderSide(color: Colors.white10)),
      ),
      child: ListView.builder(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        itemCount: total,
        itemBuilder: (_, i) {
          final id = i == 0 ? 'all' : i == 1 ? 'fav' : d.cats[i - 2].id;
          final label = i == 0
              ? 'TOUTES LES CHAÎNES'
              : i == 1
                  ? '★ FAVORIS'
                  : d.cats[i - 2].name.toUpperCase();
          final count = i == 0
              ? d.items.length
              : i == 1
                  ? favCount
                  : (d.by[id]?.length ?? 0);
          final selected = _cat == id;

          return Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: InkWell(
              onTap: () => setState(() => _cat = id),
              borderRadius: BorderRadius.circular(8),
              child: Builder(
                builder: (ctx) {
                  final focused = Focus.of(ctx).hasFocus;
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: focused
                          ? accent
                          : (selected
                              ? accent.withValues(alpha: 0.20)
                              : Colors.transparent),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: focused
                            ? Colors.white
                            : (selected ? accent : Colors.transparent),
                        width: 1.4,
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: (selected || focused)
                                  ? FontWeight.w800
                                  : FontWeight.w500,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '$count',
                          style: TextStyle(
                            color: focused
                                ? Colors.white
                                : (selected ? accent : Colors.white38),
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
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
    );
  }

  Widget _buildTopInfoAndPip(List<Item> list, Color accent, bool isWide) {
    final ch = _focusedChannel ?? (list.isNotEmpty ? list.first : null);
    if (ch == null) return const SizedBox.shrink();

    final p = _focusedProg;
    final pct = p != null ? (p.progress * 100).round() : 0;
    final pipReady =
        _pipController != null && _pipController!.value.isInitialized;

    return Container(
      height: isWide ? 185 : 135,
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
      decoration: const BoxDecoration(
        color: Color(0xFF141414),
        border: Border(bottom: BorderSide(color: Colors.white10)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    if (ch.image.trim().isNotEmpty)
                      Container(
                        width: 44,
                        height: 28,
                        margin: const EdgeInsets.only(right: 10),
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          color: const Color(0xFF222222),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: CachedNetworkImage(
                          imageUrl: ch.image.trim(),
                          fit: BoxFit.contain,
                          errorWidget: (_, __, ___) =>
                              const Icon(Icons.tv, size: 16),
                        ),
                      ),
                    Expanded(
                      child: Text(
                        ch.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  p?.title ?? 'Programme en direct',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 6),
                if (p != null)
                  Row(
                    children: [
                      if (p.isNow)
                        Container(
                          margin: const EdgeInsets.only(right: 8),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: accent,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: const Text(
                            'EN DIRECT',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                                            Text(
                        '${_hm(p.start)} - ${_hm(p.end)} ($pct%)',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  )
                else
                  const Text(
                    'Appuyez sur OK pour ouvrir la chaîne en plein écran',
                    style: TextStyle(color: Colors.white54, fontSize: 12.5),
                  ),
              ],
            ),
          ),
          if (isWide) ...[
            const SizedBox(width: 16),
            InkWell(
              onTap: () => openItem(context, ch, channels: list),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                width: 285,
                height: 160,
                decoration: BoxDecoration(
                  color: Colors.black,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.white24, width: 1.2),
                  boxShadow: const [
                    BoxShadow(color: Colors.black54, blurRadius: 12),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: pipReady
                    ? FittedBox(
                        fit: BoxFit.contain,
                        child: SizedBox(
                          width: _pipController!.value.size.width > 0
                              ? _pipController!.value.size.width
                              : 285,
                          height: _pipController!.value.size.height > 0
                              ? _pipController!.value.size.height
                              : 160,
                          child: VideoPlayer(_pipController!),
                        ),
                      )
                    : const Center(
                        child: Icon(Icons.play_circle_outline,
                            color: Colors.white38, size: 42),
                      ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTimelineHeader(Color accent) {
    final now = DateTime.now();
    final baseHour = DateTime(now.year, now.month, now.day, now.hour);
    final slots = List.generate(
      6,
      (i) => baseHour.add(Duration(minutes: i * 30)),
    );

    return Container(
      height: 36,
      decoration: const BoxDecoration(
        color: Color(0xFF181818),
        border: Border(bottom: BorderSide(color: Colors.white12)),
      ),
      child: Row(
        children: [
          Container(
            width: 165,
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: const BoxDecoration(
              border: Border(right: BorderSide(color: Colors.white12)),
            ),
            child: Text(
              "AUJOURD'HUI · ${_hm(now)}",
              style: TextStyle(
                color: accent,
                fontSize: 11,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.5,
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: slots.length,
              itemBuilder: (_, i) => Container(
                width: 140,
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.only(left: 10),
                decoration: const BoxDecoration(
                  border: Border(left: BorderSide(color: Colors.white10)),
                ),
                child: Text(
                  _hm(slots[i]),
                  style: const TextStyle(
                    color: Colors.white60,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final isWide = MediaQuery.of(context).size.width >= 760;

    return FutureBuilder<_G>(
      future: _f,
      builder: (_, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return ErrorView(
            message: '${snap.error}',
            onRetry: () => setState(() => _f = _load()),
          );
        }

        final d = snap.data!;
        final favCount = app.store.favorites(kind: Kind.live).length;
        final list = _cat == 'all'
            ? d.items
            : _cat == 'fav'
                ? app.store.favorites(kind: Kind.live)
                : (d.by[_cat] ?? <Item>[]);

        if (list.isNotEmpty &&
            (_focusedChannel == null ||
                !list.any((x) => x.id == _focusedChannel!.id))) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              final cached = _epgCache[list.first.id.toString()];
              _onFocusProgram(
                  list.first,
                  (cached != null && cached.isNotEmpty)
                      ? cached.first
                      : null);
            }
          });
        }

        return Row(
          children: [
            if (isWide) _buildGroupsSidebar(d, accent, favCount),
            Expanded(
              child: Column(
                children: [
                  _buildTopInfoAndPip(list, accent, isWide),
                  _buildTimelineHeader(accent),
                  Expanded(
                    child: list.isEmpty
                        ? const Center(
                            child: Text('Aucune chaîne dans ce groupe',
                                style: TextStyle(color: Colors.white60)))
                        : ListView.builder(
                            itemExtent: 64,
                            itemCount: list.length,
                            itemBuilder: (_, i) => _TiviMateGuideRow(
                              key: ValueKey(list[i].key),
                              app: app,
                              ch: list[i],
                              index: i + 1,
                              accent: accent,
                              epgCache: _epgCache,
                              onFocusProg: (p) => _onFocusProgram(list[i], p),
                              onTap: () =>
                                  openItem(context, list[i], channels: list),
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _TiviMateGuideRow extends StatefulWidget {
  final AppScope app;
  final Item ch;
  final int index;
  final Color accent;
  final Map<String, List<Programme>> epgCache;
  final ValueChanged<Programme?> onFocusProg;
  final VoidCallback onTap;

  const _TiviMateGuideRow({
    super.key,
    required this.app,
    required this.ch,
    required this.index,
    required this.accent,
    required this.epgCache,
    required this.onFocusProg,
    required this.onTap,
  });

  @override
  State<_TiviMateGuideRow> createState() => _TiviMateGuideRowState();
}

class _TiviMateGuideRowState extends State<_TiviMateGuideRow> {
  late final Future<List<Programme>> _f;

  @override
  void initState() {
    super.initState();
    final key = widget.ch.id.toString();
    if (widget.epgCache.containsKey(key)) {
      _f = Future.value(widget.epgCache[key]!);
    } else {
      _f = widget.app.epg.forChannel(widget.ch, limit: 8).then((list) {
        widget.epgCache[key] = list;
        return list;
      });
    }
  }

  String _hm(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  Widget _programCell(Programme p) {
    final w = (p.end.difference(p.start).inMinutes * 4.5)
        .clamp(140.0, 420.0)
        .toDouble();
    final now = p.isNow;

    return InkWell(
      onTap: widget.onTap,
      onFocusChange: (hasFocus) {
        if (hasFocus) widget.onFocusProg(p);
      },
      child: Builder(
        builder: (ctx) {
          final focused = Focus.of(ctx).hasFocus;
          return Container(
            width: w,
            margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: focused
                  ? widget.accent.withValues(alpha: 0.25)
                  : (now ? const Color(0xFF202020) : const Color(0xFF161616)),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: focused
                    ? widget.accent
                    : (now ? Colors.white24 : Colors.white10),
                width: focused ? 2.2 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  p.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight:
                        (now || focused) ? FontWeight.w800 : FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${_hm(p.start)} - ${_hm(p.end)}',
                  style: const TextStyle(color: Colors.white54, fontSize: 10.5),
                ),
              ],
                          ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Colors.white10)),
      ),
      child: Row(
        children: [
          InkWell(
            onTap: widget.onTap,
            onFocusChange: (hasFocus) {
              if (hasFocus) widget.onFocusProg(null);
            },
            child: Container(
              width: 165,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: const BoxDecoration(
                color: Color(0xFF121212),
                border: Border(right: BorderSide(color: Colors.white12)),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 26,
                    child: Text(
                      '${widget.index}',
                      style: const TextStyle(
                        color: Colors.white38,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  if (widget.ch.image.trim().isNotEmpty)
                    Container(
                      width: 30,
                      height: 22,
                      margin: const EdgeInsets.only(right: 8),
                      child: CachedNetworkImage(
                        imageUrl: widget.ch.image.trim(),
                        fit: BoxFit.contain,
                        errorWidget: (_, __, ___) =>
                            const Icon(Icons.tv, size: 14),
                      ),
                    ),
                  Expanded(
                    child: Text(
                      widget.ch.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: FutureBuilder<List<Programme>>(
              future: _f,
              builder: (_, snap) {
                final progs = snap.data ?? <Programme>[];
                if (progs.isEmpty) {
                  return InkWell(
                    onTap: widget.onTap,
                    onFocusChange: (f) {
                      if (f) widget.onFocusProg(null);
                    },
                    child: Container(
                      alignment: Alignment.centerLeft,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: const Text(
                        'Aucune information EPG disponible',
                        style: TextStyle(color: Colors.white38, fontSize: 12),
                      ),
                    ),
                  );
                }
                return ListView.builder(
                  scrollDirection: Axis.horizontal,
                  itemCount: progs.length,
                  itemBuilder: (_, i) => _programCell(progs[i]),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

