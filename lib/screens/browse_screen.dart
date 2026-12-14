import 'package:better_player_plus/better_player_plus.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../core/models.dart';
import '../core/scope.dart';
import '../data/catalog_repository.dart';
import '../widgets/carousel.dart';
import 'detail_screen.dart';

class _Data {
  final List<Cat> cats;
  final List<Item> items;
  final Map<String, List<Item>> by;
  _Data(this.cats, this.items, this.by);
}

class BrowsePage extends StatefulWidget {
  final Kind kind;
  const BrowsePage({super.key, required this.kind});

  @override
  State<BrowsePage> createState() => _BrowsePageState();
}

class _BrowsePageState extends State<BrowsePage> {
  late final AppScope app;
  late Future<_Data> _f;
  String _cat = 'all';
  int _sort = 0;
  String? _ck;
  List<Item>? _cl;

  // --- Lecteur PiP intégré (BetterPlayerPlus) ---
  BetterPlayerController? _pipController;
  Item? _previewItem;
  Item? _focusedItem;
  int _previewGen = 0;

  final Map<String, List<Programme>> _epgCache = <String, List<Programme>>{};
  final Set<String> _epgPending = <String>{};

  static const _sortLabels = ['Par défaut', 'Récents', 'A → Z', 'Mieux notés'];
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      app = AppScope.of(context);
      _f = _load();
    }
  }

  @override
  void dispose() {
    _pipController?.dispose();
    super.dispose();
  }

  Future<void> _startPreview(Item it) async {
    final gen = ++_previewGen;
    setState(() {
      _previewItem = it;
      _focusedItem = it;
    });
    _prefetchEpg(it);

    try {
      final streamUrl = await app.api.liveStream(
        it,
        ext: app.store.get<String>('live_ext', 'm3u8'),
      );
      if (!mounted || gen != _previewGen) return;

      final old = _pipController;
      _pipController = null;
      old?.dispose();

      final cleanUrl = streamUrl.trim();
      final isHls = cleanUrl.toLowerCase().contains('.m3u8');

      final dataSource = BetterPlayerDataSource(
        BetterPlayerDataSourceType.network,
        cleanUrl,
        liveStream: true,
        videoFormat: isHls ? BetterPlayerVideoFormat.hls : null,
        useAsmsSubtitles: false,
        useAsmsTracks: false,
        headers: const {
          'User-Agent': 'VLC/3.0.18 LibVLC/3.0.18',
          'Connection': 'keep-alive',
        },
      );

      final ctrl = BetterPlayerController(
        const BetterPlayerConfiguration(
          autoPlay: true,
          aspectRatio: 16 / 9,
          fit: BoxFit.contain,
          controlsConfiguration: BetterPlayerControlsConfiguration(
            showControls: false,
          ),
        ),
        betterPlayerDataSource: dataSource,
      );

      if (!mounted || gen != _previewGen) {
        ctrl.dispose();
        return;
      }
      setState(() => _pipController = ctrl);
    } catch (_) {}
  }

  void _openFullScreen(Item it, List<Item> list) {
    _previewGen++;
    final old = _pipController;
    _pipController = null;
    old?.dispose();
    setState(() => _previewItem = null);
    openItem(context, it, channels: list);
  }

  Future<_Data> _load({bool refresh = false}) async {
    final cats = await app.repo.categories(widget.kind, refresh: refresh);
    final items = await app.repo.items(widget.kind, refresh: refresh);
    final by = <String, List<Item>>{};
    for (final i in items) {
      by.putIfAbsent(i.cat, () => []).add(i);
    }
    _ck = null;
    _cl = null;
    if (widget.kind == Kind.live && items.isNotEmpty && _focusedItem == null) {
      _focusedItem = items.first;
      _prefetchEpg(items.first);
    }
    return _Data(cats.where((c) => by.containsKey(c.id)).toList(), items, by);
  }

  List<Item> _list(_Data d) {
    final key = '$_cat|$_sort';
    if (_cat != 'fav' && key == _ck && _cl != null) return _cl!;
    final base = _cat == 'all'
        ? d.items
        : _cat == 'fav'
            ? app.store.favorites(kind: widget.kind)
            : (d.by[_cat] ?? <Item>[]);
    final c = [...base];
    switch (_sort) {
      case 1:
        c.sort((a, b) => b.added.compareTo(a.added));
        break;
      case 2:
        c.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        break;
      case 3:
        c.sort((a, b) => b.rating5.compareTo(a.rating5));
        break;
    }
    _ck = key;
    _cl = c;
    return c;
  }

  void _prefetchEpg(Item ch) {
    final key = ch.id.toString();
    if (_epgCache.containsKey(key) || _epgPending.contains(key)) return;

    _epgPending.add(key);
    app.epg.forChannel(ch, limit: 3).then((list) {
      _epgPending.remove(key);
      _epgCache[key] = list;
      if (mounted) setState(() {});
    }).catchError((_) {
      _epgPending.remove(key);
    });
  }

  double _progRatio(Programme? p) {
    if (p == null) return 0.0;
    final total = p.end.difference(p.start).inSeconds;
    final elapsed = DateTime.now().difference(p.start).inSeconds;
    if (total <= 0) return 0.0;
    return (elapsed / total).clamp(0.0, 1.0);
  }

  String _fmtTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  Widget _logo(Item it, {double width = 44, double height = 30}) {
    final url = it.image.trim();
    return Container(
      width: width,
      height: height,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: const Color(0xFF1A2236),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: Colors.white10),
      ),
      child: url.isEmpty
          ? const Icon(Icons.live_tv_rounded, size: 16, color: Colors.white54)
          : CachedNetworkImage(
              imageUrl: url,
              fit: BoxFit.contain,
              memCacheWidth: 160,
              placeholder: (_, __) => const Icon(Icons.live_tv_rounded,
                  size: 15, color: Colors.white24),
              errorWidget: (_, __, ___) => const Icon(Icons.live_tv_rounded,
                  size: 16, color: Colors.white54),
            ),
    );
  }
    // --- 1. COLONNE CATÉGORIES ---
  Widget _buildTiviMateCategoriesColumn(_Data d, Color accent) {
    final favCount = app.store.favorites(kind: widget.kind).length;
    final totalItems = d.cats.length + 2;

    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF0C101B),
        border: Border(right: BorderSide(color: Colors.white10)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 8, 8),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'CATÉGORIES',
                    style: TextStyle(
                      color: Colors.white54,
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.0,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Actualiser',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  icon: const Icon(Icons.refresh_rounded,
                      color: Colors.white60, size: 18),
                  onPressed: () => setState(() => _f = _load(refresh: true)),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
              itemCount: totalItems,
              itemBuilder: (_, i) {
                final id = i == 0
                    ? 'all'
                    : i == 1
                        ? 'fav'
                        : d.cats[i - 2].id;
                final label = i == 0
                    ? 'Toutes les chaînes'
                    : i == 1
                        ? 'Favoris'
                        : d.cats[i - 2].name;
                final count = i == 0
                    ? d.items.length
                    : i == 1
                        ? favCount
                        : (d.by[id]?.length ?? 0);
                final selected = _cat == id;

                return Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: InkWell(
                    onTap: () => setState(() => _cat = id),
                    borderRadius: BorderRadius.circular(8),
                    child: Builder(
                      builder: (ctx) {
                        final focused = Focus.of(ctx).hasFocus;
                        final active = selected || focused;
                        return AnimatedContainer(
                          duration: const Duration(milliseconds: 120),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 10),
                          decoration: BoxDecoration(
                            color: focused
                                ? accent
                                : selected
                                    ? accent.withValues(alpha: 0.22)
                                    : Colors.transparent,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: focused
                                  ? Colors.white
                                  : selected
                                      ? accent
                                      : Colors.transparent,
                              width: 1.5,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                i == 1
                                    ? Icons.star_rounded
                                    : i == 0
                                        ? Icons.grid_view_rounded
                                        : Icons.folder_outlined,
                                size: 16,
                                color: i == 1
                                    ? const Color(0xFFFBBF24)
                                    : (active ? Colors.white : Colors.white54),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color:
                                        active ? Colors.white : Colors.white70,
                                    fontSize: 13,
                                    fontWeight: active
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
                                  fontSize: 11,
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
    // --- 2. COLONNE CHAÎNES ---
  Widget _buildTiviMateChannelsColumn(
      _Data d, List<Item> list, Color accent, bool isWide) {
    final catTitle = _cat == 'all'
        ? 'Toutes les chaînes'
        : _cat == 'fav'
            ? 'Favoris'
            : d.cats.firstWhere((c) => c.id == _cat,
                orElse: () => Cat(_cat, 'Chaînes')).name;

    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF0A0D16),
        border: Border(right: BorderSide(color: Colors.white10)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 10, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '$catTitle (${list.length})',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                _buildSortMenu(),
              ],
            ),
          ),
          if (!isWide) _buildCategoryChips(d, accent),
          Expanded(
            child: list.isEmpty
                ? const Center(
                    child: Text(
                      'Aucune chaîne',
                      style: TextStyle(color: Colors.white60, fontSize: 13),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(10, 0, 10, 20),
                    itemCount: list.length,
                    itemBuilder: (_, i) {
                      final it = list[i];
                      final fav = app.store.isFav(it);
                      final isPreviewing = _previewItem?.id == it.id;
                      final cachedProgs = _epgCache[it.id.toString()];
                      final curProg =
                          (cachedProgs != null && cachedProgs.isNotEmpty)
                              ? cachedProgs.first
                              : null;
                      final numStr = (i + 1).toString().padLeft(2, '0');

                      if (cachedProgs == null && i < 25) {
                        _prefetchEpg(it);
                      }

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 5),
                        child: InkWell(
                          autofocus: i == 0,
                          onFocusChange: (hasFocus) {
                            if (hasFocus && _focusedItem?.id != it.id) {
                              setState(() => _focusedItem = it);
                              _prefetchEpg(it);
                            }
                          },
                          onTap: () {
                            if (isWide) {
                              if (_previewItem?.id == it.id) {
                                _openFullScreen(it, list);
                              } else {
                                _startPreview(it);
                              }
                            } else {
                              openItem(context, it, channels: list);
                            }
                          },
                          onLongPress: () =>
                              setState(() => app.store.toggleFav(it)),
                          borderRadius: BorderRadius.circular(9),
                          child: Builder(
                            builder: (ctx) {
                              final focused = Focus.of(ctx).hasFocus;
                              return AnimatedContainer(
                                duration: const Duration(milliseconds: 110),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 8),
                                decoration: BoxDecoration(
                                  color: focused
                                      ? accent.withValues(alpha: 0.28)
                                      : isPreviewing
                                          ? const Color(0xFF1A243B)
                                          : const Color(0xFF131826),
                                  borderRadius: BorderRadius.circular(9),
                                  border: Border.all(
                                    color: focused
                                        ? Colors.white
                                        : isPreviewing
                                            ? accent
                                            : Colors.white10,
                                    width: focused ? 1.8 : 1,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    SizedBox(
                                      width: 28,
                                      child: Text(
                                        numStr,
                                        style: TextStyle(
                                          color: focused
                                              ? Colors.white
                                              : Colors.white54,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                    _logo(it),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            it.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          if (curProg != null) ...[
                                            const SizedBox(height: 2),
                                            Text(
                                              curProg.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: Color(0xFF93C5FD),
                                                fontSize: 11,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    if (isPreviewing)
                                      Padding(
                                        padding:
                                            const EdgeInsets.only(right: 4),
                                        child: Icon(Icons.equalizer_rounded,
                                            color: accent, size: 18),
                                      ),
                                    if (fav)
                                      const Icon(Icons.star_rounded,
                                          color: Color(0xFFFBBF24), size: 16),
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
  // --- 3. COLONNE DE DROITE : APERÇU VIDÉO PiP (BETTER PLAYER) + EPG ---
  Widget _buildTiviMatePreviewColumn(List<Item> list, Color accent) {
    final activeCh = _previewItem ?? _focusedItem;
    final progs =
        activeCh != null ? (_epgCache[activeCh.id.toString()] ?? []) : [];
    final curProg = progs.isNotEmpty ? progs.first : null;
    final nextProg = progs.length > 1 ? progs[1] : null;
    final ratio = _progRatio(curProg);

    return Container(
      color: const Color(0xFF080B12),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Container(
              decoration: BoxDecoration(
                color: Colors.black,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white12, width: 1.5),
              ),
              clipBehavior: Clip.antiAlias,
              child: _previewItem != null && _pipController != null
                  ? Stack(
                      fit: StackFit.expand,
                      children: [
                        BetterPlayer(controller: _pipController!),
                        Positioned(
                          top: 8,
                          right: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.7),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              'OK = Plein écran',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ],
                    )
                  : Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.play_circle_outline_rounded,
                              size: 42, color: accent.withValues(alpha: 0.85)),
                          const SizedBox(height: 8),
                          const Text(
                            'Appuyez sur OK pour prévisualiser',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 16),
          if (activeCh != null) ...[
            Row(
              children: [
                _logo(activeCh, width: 48, height: 32),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    activeCh.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (curProg != null) ...[
              Text(
                'EN COURS : ${curProg.title}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Text(
                    '${_fmtTime(curProg.start)} - ${_fmtTime(curProg.end)}',
                    style: const TextStyle(color: Colors.white60, fontSize: 12),
                  ),
                  const Spacer(),
                  Text(
                    '${(ratio * 100).round()}%',
                    style: TextStyle(
                        color: accent,
                        fontSize: 12,
                        fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: ratio,
                  minHeight: 5,
                  backgroundColor: Colors.white12,
                  valueColor: AlwaysStoppedAnimation<Color>(accent),
                ),
              ),
              if (nextProg != null) ...[
                const Divider(color: Colors.white10, height: 24),
                Text(
                  'À SUIVRE (${_fmtTime(nextProg.start)})',
                  style: const TextStyle(
                    color: Colors.white54,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  nextProg.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                ),
              ],
            ] else ...[
              const Text(
                'Guide des programmes indisponible.',
                style: TextStyle(color: Colors.white38, fontSize: 12.5),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _vodGrid(List<Item> list) {
    if (list.isEmpty) {
      return const Center(child: Text('Aucun contenu'));
    }
    return GridView.builder(
      padding: const EdgeInsets.all(12),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 150,
        childAspectRatio: 0.5,
        crossAxisSpacing: 8,
        mainAxisSpacing: 8,
      ),
      itemCount: list.length,
      itemBuilder: (_, i) =>
          PosterCard(item: list[i], onTap: () => openItem(context, list[i])),
    );
  }

  Widget _buildCategoryChips(_Data d, Color accent) {
    final ids = <String>['all', 'fav', ...d.cats.map((c) => c.id)];
    String labelOf(String id) {
      if (id == 'all') return 'Tous';
      if (id == 'fav') return '★ Favoris';
      return d.cats.firstWhere((c) => c.id == id).name;
    }

    return SizedBox(
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        itemCount: ids.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final id = ids[i];
          return ChoiceChip(
            label: Text(labelOf(id)),
            selected: _cat == id,
            selectedColor: accent.withValues(alpha: 0.3),
            onSelected: (_) => setState(() => _cat = id),
          );
        },
      ),
    );
  }

  Widget _buildSortMenu() {
    return PopupMenuButton<int>(
      initialValue: _sort,
      tooltip: 'Trier',
      icon: const Icon(Icons.sort_rounded, color: Colors.white70, size: 20),
      onSelected: (v) => setState(() => _sort = v),
      itemBuilder: (_) => List.generate(
        _sortLabels.length,
        (i) => PopupMenuItem(value: i, child: Text(_sortLabels[i])),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final isWide = MediaQuery.of(context).size.width >= 760;

    return Scaffold(
      backgroundColor: const Color(0xFF0A0D16),
      body: FutureBuilder<_Data>(
        future: _f,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return Center(
              child: Text('Erreur: ${snap.error}',
                  style: const TextStyle(color: Colors.white70)),
            );
          }
          final d = snap.data!;
          final list = _list(d);

          if (widget.kind == Kind.live && isWide) {
            return Row(
              children: [
                Expanded(
                  flex: 2,
                  child: _buildTiviMateCategoriesColumn(d, accent),
                ),
                Expanded(
                  flex: 3,
                  child: _buildTiviMateChannelsColumn(d, list, accent, isWide),
                ),
                Expanded(
                  flex: 4,
                  child: _buildTiviMatePreviewColumn(list, accent),
                ),
              ],
            );
          }

          return Column(
            children: [
              _buildCategoryChips(d, accent),
              Expanded(
                child: widget.kind == Kind.live
                    ? _buildTiviMateChannelsColumn(d, list, accent, false)
                    : _vodGrid(list),
              ),
            ],
          );
        },
      ),
    );
  }
}

  
