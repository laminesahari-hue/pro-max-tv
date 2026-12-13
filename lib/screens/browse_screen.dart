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

  Future<_Data> _load({bool refresh = false}) async {
    final cats = await app.repo.categories(widget.kind, refresh: refresh);
    final items = await app.repo.items(widget.kind, refresh: refresh);
    final by = <String, List<Item>>{};
    for (final i in items) {
      by.putIfAbsent(i.cat, () => []).add(i);
    }
    _ck = null;
    _cl = null;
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
    app.epg.forChannel(ch, limit: 2).then((list) {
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

  Widget _logo(Item it, {double width = 54, double height = 34}) {
    final url = it.image.trim();
    return Container(
      width: width,
      height: height,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFF1A2236),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white10),
      ),
      child: url.isEmpty
          ? const Icon(Icons.live_tv_rounded, size: 20, color: Colors.white54)
          : CachedNetworkImage(
              imageUrl: url,
              fit: BoxFit.contain,
              memCacheWidth: 180,
              placeholder: (_, __) => const Icon(Icons.live_tv_rounded,
                  size: 18, color: Colors.white24),
              errorWidget: (_, __, ___) => const Icon(Icons.live_tv_rounded,
                  size: 20, color: Colors.white54),
            ),
    );
  }

  // --- COLONNE CATÉGORIES STYLE TIVIMATE ---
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
            padding: const EdgeInsets.fromLTRB(18, 18, 12, 12),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'CATÉGORIES',
                    style: TextStyle(
                      color: Colors.white54,
                      fontSize: 12,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.1,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Actualiser',
                  icon: const Icon(Icons.refresh_rounded,
                      color: Colors.white60, size: 20),
                  onPressed: () => setState(() => _f = _load(refresh: true)),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 16),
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
                  padding: const EdgeInsets.only(bottom: 4),
                  child: InkWell(
                    onTap: () => setState(() => _cat = id),
                    borderRadius: BorderRadius.circular(10),
                    child: Builder(
                      builder: (ctx) {
                        final focused = Focus.of(ctx).hasFocus;
                        final active = selected || focused;
                        return AnimatedContainer(
                          duration: const Duration(milliseconds: 130),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            color: focused
                                ? accent
                                : selected
                                    ? accent.withValues(alpha: 0.22)
                                    : Colors.transparent,
                            borderRadius: BorderRadius.circular(10),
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
                                size: 18,
                                color: i == 1
                                    ? const Color(0xFFFBBF24)
                                    : (active ? Colors.white : Colors.white54),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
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
                              const SizedBox(width: 8),
                              Text(
                                '$count',
                                style: TextStyle(
                                  color: focused
                                      ? Colors.white
                                      : (selected ? accent : Colors.white38),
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
    // --- COLONNE CHAÎNES STYLE TIVIMATE ---
  Widget _buildTiviMateChannelsColumn(
      _Data d, List<Item> list, Color accent, bool isWide) {
    final catTitle = _cat == 'all'
        ? 'Toutes les chaînes'
        : _cat == 'fav'
            ? 'Favoris'
            : d.cats.firstWhere((c) => c.id == _cat,
                orElse: () => Cat(_cat, 'Chaînes')).name;

    return Container(
      color: const Color(0xFF0A0D16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 14, 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '$catTitle (${list.length})',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                _buildSortMenu(),
                if (!isWide)
                  IconButton(
                    tooltip: 'Actualiser',
                    icon: const Icon(Icons.refresh_rounded,
                        color: Colors.white70, size: 20),
                    onPressed: () => setState(() => _f = _load(refresh: true)),
                  ),
              ],
            ),
          ),
          if (!isWide) _buildCategoryChips(d, accent),
          Expanded(
            child: list.isEmpty
                ? const Center(
                    child: Text(
                      'Aucune chaîne dans cette catégorie',
                      style: TextStyle(color: Colors.white60, fontSize: 14),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 0, 14, 24),
                    itemCount: list.length,
                    itemBuilder: (_, i) {
                      final it = list[i];
                      final fav = app.store.isFav(it);
                      final cachedProgs = _epgCache[it.id.toString()];
                      final curProg =
                          (cachedProgs != null && cachedProgs.isNotEmpty)
                              ? cachedProgs.first
                              : null;
                      final ratio = _progRatio(curProg);
                      final numStr = (i + 1).toString().padLeft(2, '0');

                      if (cachedProgs == null && i < 25) {
                        _prefetchEpg(it);
                      }

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: InkWell(
                          autofocus: i == 0,
                          onTap: () => openItem(context, it, channels: list),
                          onLongPress: () =>
                              setState(() => app.store.toggleFav(it)),
                          borderRadius: BorderRadius.circular(11),
                          child: Builder(
                            builder: (ctx) {
                              final focused = Focus.of(ctx).hasFocus;
                              return AnimatedContainer(
                                duration: const Duration(milliseconds: 120),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 10),
                                decoration: BoxDecoration(
                                  color: focused
                                      ? accent.withValues(alpha: 0.25)
                                      : const Color(0xFF131826),
                                  borderRadius: BorderRadius.circular(11),
                                  border: Border.all(
                                    color: focused ? accent : Colors.white10,
                                    width: focused ? 2 : 1,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    SizedBox(
                                      width: 32,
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
                                    _logo(it),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            it.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 14.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            curProg != null
                                                ? curProg.title
                                                : 'Pas d\'information',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: curProg != null
                                                  ? const Color(0xFF93C5FD)
                                                  : Colors.white38,
                                              fontSize: 12,
                                            ),
                                          ),
                                          if (curProg != null) ...[
                                            const SizedBox(height: 5),
                                            ClipRRect(
                                              borderRadius:
                                                  BorderRadius.circular(3),
                                              child: LinearProgressIndicator(
                                                value: ratio,
                                                minHeight: 3,
                                                backgroundColor: Colors.white10,
                                                valueColor:
                                                    AlwaysStoppedAnimation<
                                                        Color>(accent),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    IconButton(
                                      icon: Icon(
                                        fav
                                            ? Icons.star_rounded
                                            : Icons.star_border_rounded,
                                        color: fav
                                            ? const Color(0xFFFBBF24)
                                            : Colors.white30,
                                        size: 20,
                                      ),
                                      onPressed: () => setState(
                                          () => app.store.toggleFav(it)),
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
      tooltip: 'Trier',
      icon: const Icon(Icons.sort_rounded, color: Colors.white70, size: 20),
      initialValue: _sort,
      onSelected: (v) => setState(() => _sort = v),
      itemBuilder: (_) => [
        for (var i = 0; i < _sortLabels.length; i++)
          PopupMenuItem(value: i, child: Text(_sortLabels[i])),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final isWide = MediaQuery.of(context).size.width >= 720;

    return FutureBuilder<_Data>(
      future: _f,
      builder: (_, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError || !snap.hasData) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Impossible de charger le catalogue'),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () => setState(() => _f = _load(refresh: true)),
                  child: const Text('Réessayer'),
                ),
              ],
            ),
          );
        }

        final d = snap.data!;
        final list = _list(d);

        if (widget.kind == Kind.live) {
          if (isWide) {
            return Row(
              children: [
                Expanded(
                  flex: 1,
                  child: _buildTiviMateCategoriesColumn(d, accent),
                ),
                Expanded(
                  flex: 1,
                  child: _buildTiviMateChannelsColumn(d, list, accent, isWide),
                ),
              ],
            );
          }
          return _buildTiviMateChannelsColumn(d, list, accent, false);
        }

        return Column(
          children: [
            Row(
              children: [
                Expanded(child: _buildCategoryChips(d, accent)),
                _buildSortMenu(),
                IconButton(
                  tooltip: 'Actualiser',
                  icon: const Icon(Icons.refresh_rounded),
                  onPressed: () => setState(() => _f = _load(refresh: true)),
                ),
              ],
            ),
            Expanded(child: _vodGrid(list)),
          ],
        );
      },
    );
  }
}
