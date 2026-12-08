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

  Widget _logo(Item it, {double width = 84, double height = 46}) {
    final url = it.image.trim();
    return SizedBox(
      width: width,
      height: height,
      child: url.isEmpty
          ? Icon(Icons.live_tv_rounded,
              size: height * 0.68, color: Colors.white54)
          : CachedNetworkImage(
              imageUrl: url,
              fit: BoxFit.contain,
              memCacheWidth: 240,
              placeholder: (_, __) => Icon(Icons.live_tv_rounded,
                  size: height * 0.65, color: Colors.white24),
              errorWidget: (_, __, ___) => Icon(Icons.live_tv_rounded,
                  size: height * 0.68, color: Colors.white54),
            ),
    );
  }

  // --- BARRE SUPÉRIEURE DE CATÉGORIES (THÈME ROUGE & NOIR NETFLIX) ---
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
                                    : const Color(0xFF181818)),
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
                                      color: accent.withValues(alpha: 0.30),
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
                                  color: Colors.white,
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
                                      ? Colors.white
                                      : (selected ? accent : Colors.white54),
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

  // --- BANNIÈRE EN DIRECT EN HAUT (STYLE NETFLIX ROUGE & NOIR) ---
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
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
                        const Color(0xFF1A1A1A),
            const Color(0xFF121212),
            accent.withValues(alpha: 0.18),
          ],
        ),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.12),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.55),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 132,
            height: 86,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF222222),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
            ),
            child: Center(child: _logo(ch, width: 104, height: 60)),
          ),
          const SizedBox(width: 22),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.22),
                        borderRadius: BorderRadius.circular(6),
                        border:
                            Border.all(color: accent.withValues(alpha: 0.85)),
                      ),
                      child: Text(
                        'CH $channelNum',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        ch.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  nowProg != null
                      ? nowProg.title
                      : 'Diffusion en direct • Appuyez sur OK pour regarder',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: nowProg != null ? Colors.white : Colors.white70,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    if (nowProg != null) ...[
                      Text(
                        '${_hm(nowProg.start)} - ${_hm(nowProg.end)}',
                        style: const TextStyle(
                          color: Colors.white60,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 14),
                      SizedBox(
                        width: 180,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 4,
                            backgroundColor: Colors.white12,
                            valueColor: AlwaysStoppedAnimation<Color>(accent),
                          ),
                        ),
                      ),
                    ],
                    if (nextProg != null) ...[
                      const SizedBox(width: 18),
                      Expanded(
                        child: Text(
                          'À suivre (${_hm(nextProg.start)}) : ${nextProg.title}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: accent,
              borderRadius: BorderRadius.circular(8),
              boxShadow: [
                BoxShadow(
                  color: accent.withValues(alpha: 0.45),
                  blurRadius: 10,
                ),
              ],
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.circle, size: 8, color: Colors.white),
                SizedBox(width: 7),
                Text(
                  'EN DIRECT',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCanalCardsGrid(List<Item> list, Color accent, bool isWide) {
    if (list.isEmpty) {
      return const Center(
        child: Text(
          'Aucune chaîne dans ce dossier',
          style: TextStyle(color: Colors.white70, fontSize: 15),
        ),
      );
    }

    if (_focusedChannel == null ||
        !list.any((x) => x.id == _focusedChannel!.id)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _selectChannelForHero(list.first);
      });
    }

    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: isWide ? 245 : 210,
        childAspectRatio: 1.42,
        crossAxisSpacing: 14,
        mainAxisSpacing: 14,
      ),
      itemCount: list.length,
      itemBuilder: (_, i) {
        final it = list[i];
        final fav = app.store.isFav(it);
        final cachedProgs = _epgCache[it.id.toString()];
        final curProg = (cachedProgs != null && cachedProgs.isNotEmpty)
            ? cachedProgs.first
            : null;
        final ratio = _progRatio(curProg);

        if (cachedProgs == null && i < 24) {
          _prefetchCardEpg(it);
        }

        return InkWell(
          autofocus: i == 0,
          onTap: () => openItem(context, it, channels: list),
          onLongPress: () => setState(() => app.store.toggleFav(it)),
          onFocusChange: (hasFocus) {
            if (hasFocus) _selectChannelForHero(it);
          },
          onHover: (hovering) {
            if (hovering) _selectChannelForHero(it);
          },
          borderRadius: BorderRadius.circular(14),
          child: Builder(
            builder: (ctx) {
              final hasFocus = Focus.of(ctx).hasFocus;
              return AnimatedContainer(
                duration: const Duration(milliseconds: 130),
                transform: hasFocus
                    ? (Matrix4.identity()..scale(1.035))
                    : Matrix4.identity(),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: hasFocus
                        ? [
                            const Color(0xFF261214),
                            accent.withValues(alpha: 0.25),
                          ]
                        : [
                            const Color(0xFF1A1A1A),
                            const Color(0xFF121212),
                          ],
                  ),
                  border: Border.all(
                    color: hasFocus
                        ? accent
                        : Colors.white.withValues(alpha: 0.08),
                    width: hasFocus ? 2.5 : 1,
                  ),
                  boxShadow: hasFocus
                      ? [
                          BoxShadow(
                            color: accent.withValues(alpha: 0.40),
                            blurRadius: 16,
                            spreadRadius: 1,
                          )
                        ]
                      : null,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: hasFocus
                                ? accent
                                : Colors.white.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                                                      '${i + 1}',
                          style: TextStyle(
                            color: hasFocus ? Colors.white : Colors.white70,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const Spacer(),
                      if (fav)
                        Icon(Icons.favorite_rounded, size: 15, color: accent)
                      else
                        const Icon(Icons.favorite_border_rounded,
                            size: 15, color: Colors.white24),
                    ],
                  ),
                  Expanded(
                    child: Center(
                      child: _logo(it, width: 92, height: 48),
                    ),
                  ),
                  Text(
                    it.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 13.5,
                    ),
                  ),
                  if (curProg != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      curProg.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white60,
                        fontSize: 11.5,
                      ),
                    ),
                    const SizedBox(height: 5),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(
                        value: ratio,
                        minHeight: 3,
                        backgroundColor: Colors.white12,
                        valueColor: AlwaysStoppedAnimation<Color>(accent),
                      ),
                    ),
                  ] else ...[
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: hasFocus ? accent : Colors.white38,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        const Text(
                          'Direct TV',
                          style: TextStyle(
                            color: Colors.white54,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      );
    },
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
      icon: const Icon(Icons.sort_rounded, color: Colors.white70),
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
    final isWide = MediaQuery.of(context).size.width >= 760;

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
          return Column(
            children: [
              _buildCanalCategoryBar(d, accent),
              if (isWide) _buildCanalHeroBanner(list, accent),
              Expanded(
                child: _buildCanalCardsGrid(list, accent, isWide),
              ),
            ],
          );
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
