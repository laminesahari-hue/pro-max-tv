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

  Item? _focusedChannel;
  List<Programme> _focusedEpg = const <Programme>[];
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

  void _prefetchCardEpg(Item ch) {
    final key = ch.id.toString();
    if (_epgCache.containsKey(key) || _epgPending.contains(key)) return;
    _epgPending.add(key);
    app.epg.forChannel(ch, limit: 3).then((list) {
      _epgPending.remove(key);
      _epgCache[key] = list;
      if (mounted) {
        if (_focusedChannel?.id == ch.id) {
          setState(() => _focusedEpg = list);
        } else {
          setState(() {});
        }
      }
    }).catchError((_) {
      _epgPending.remove(key);
    });
  }

  void _selectChannelForHero(Item ch) {
    if (_focusedChannel?.id == ch.id) return;
    final key = ch.id.toString();
    setState(() {
      _focusedChannel = ch;
      _focusedEpg = _epgCache[key] ?? const <Programme>[];
    });
    _prefetchCardEpg(ch);
  }

  String _hm(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  double _progRatio(Programme? p) {
    if (p == null) return 0.0;
    final total = p.end.difference(p.start).inSeconds;
    final elapsed = DateTime.now().difference(p.start).inSeconds;
    if (total <= 0) return 0.0;
    return (elapsed / total).clamp(0.0, 1.0);
  }

  Widget _logo(Item it, {double width = 76, double height = 42}) => SizedBox(
        width: width,
        height: height,
        child: it.image.isEmpty
            ? Icon(Icons.live_tv_rounded,
                size: height * 0.72, color: Colors.white60)
            : CachedNetworkImage(
                imageUrl: it.image,
                fit: BoxFit.contain,
                memCacheWidth: 200,
                errorWidget: (_, __, ___) => Icon(Icons.live_tv_rounded,
                    size: height * 0.72, color: Colors.white60),
              ),
      );

  // --- BARRE SUPÉRIEURE DE DOSSIERS (PILULES STYLE CANAL+ / FREE) ---
  Widget _buildCanalCategoryBar(_Data d, Color accent) {
    final favCount = app.store.favorites(kind: widget.kind).length;
    final totalItems = d.cats.length + 2;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 16, 10),
      child: Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 42,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: totalItems,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (_, i) {
                  final id = i == 0
                      ? 'all'
                      : i == 1
                          ? 'fav'
                          : d.cats[i - 2].id;
                  final label = i == 0
                      ? 'Toutes les chaînes'
                      : i == 1
                          ? '★ Favoris'
                          : d.cats[i - 2].name;
                  final count = i == 0
                      ? d.items.length
                      : i == 1
                          ? favCount
                          : (d.by[id]?.length ?? 0);
                  final selected = _cat == id;

                  return InkWell(
                    onTap: () => setState(() => _cat = id),
                    borderRadius: BorderRadius.circular(24),
                    child: Builder(
                      builder: (ctx) {
                        final hasFocus = Focus.of(ctx).hasFocus;
                        return AnimatedContainer(
                          duration: const Duration(milliseconds: 140),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 18, vertical: 8),
                          decoration: BoxDecoration(
                            color: hasFocus
                                ? accent
                                : (selected
                                    ? accent.withValues(alpha: 0.22)
                                    : const Color(0xFF141926)),
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                              color: hasFocus
                                  ? Colors.white
                                  : (selected
                                      ? accent
                                      : Colors.white.withValues(alpha: 0.14)),
                              width: hasFocus ? 2 : 1.2,
                            ),
                            boxShadow: (selected || hasFocus)
                                ? [
                                    BoxShadow(
                                      color: accent.withValues(alpha: 0.28),
                                      blurRadius: 12,
                                      spreadRadius: 1,
                                    )
                                  ]
                                : null,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                label,
                                style: TextStyle(
                                  color: hasFocus
                                      ? Colors.black
                                      : (selected
                                          ? Colors.white
                                          : Colors.white70),
                                  fontWeight: (selected || hasFocus)
                                      ? FontWeight.w800
                                      : FontWeight.w500,
                                  fontSize: 13.5,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '$count',
                                style: TextStyle(
                                  color: hasFocus
                                      ? Colors.black87
                                      : (selected ? accent : Colors.white38),
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  );
                },
              ),
            ),
          ),
          const SizedBox(width: 8),
          _buildSortMenu(),
          IconButton(
            tooltip: 'Actualiser',
            icon: const Icon(Icons.refresh_rounded, color: Colors.white70),
            onPressed: () => setState(() => _f = _load(refresh: true)),
          ),
        ],
      ),
    );
  }

  // --- BANNIÈRE EN DIRECT EN HAUT (HERO BANNER STYLE CANAL+ / OQEE) ---
  Widget _buildCanalHeroBanner(List<Item> list, Color accent) {
    final ch = _focusedChannel ?? (list.isNotEmpty ? list.first : null);
    if (ch == null) return const SizedBox.shrink();

    final idx = list.indexWhere((x) => x.id == ch.id);
    final channelNum = idx >= 0 ? idx + 1 : 1;
    final nowProg = _focusedEpg.isNotEmpty ? _focusedEpg.first : null;
    final nextProg = _focusedEpg.length > 1 ? _focusedEpg[1] : null;
    final progress = _progRatio(nowProg);

    return Container(
      margin: const EdgeInsets.fromLTRB(20, 2, 20, 14),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(
