import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import '../core/models.dart';
import '../core/scope.dart';
import 'detail_screen.dart';

const _kNeon = Color(0xFF2D6BFF);

class FavoritesRecentsPage extends StatefulWidget {
  const FavoritesRecentsPage({super.key});

  @override
  State<FavoritesRecentsPage> createState() => _FavoritesRecentsPageState();
}

class _FavoritesRecentsPageState extends State<FavoritesRecentsPage> {
  int _section = 0; // 0 = Favoris, 1 = Récents

  String _kindLabel(Kind k) {
    switch (k) {
      case Kind.live:
        return 'TV Live';
      case Kind.vod:
        return 'Film';
      case Kind.series:
        return 'Série';
    }
  }

  Future<void> _launch(AppScope app, Item item, List<Item> favLive) async {
    if (item.kind == Kind.live) {
      final direct = item.raw['direct_url']?.toString().trim() ?? '';
      if (direct.isNotEmpty) {
        openItem(context, item, channels: [item]);
        return;
      }
      try {
        final all = await app.repo.items(Kind.live);
        if (!mounted) return;
        openItem(context, item, channels: all.isNotEmpty ? all : favLive);
      } catch (_) {
        if (!mounted) return;
        openItem(context, item, channels: favLive);
      }
    } else {
      openItem(context, item);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final st = app.store;

    return ValueListenableBuilder(
      valueListenable: st.user.listenable(),
      builder: (_, __, ___) {
        final favs = st.favorites();
        final recents = st.history().map((e) => e.item).toList();
        final items = _section == 0 ? favs : recents;
        final favLive = favs.where((e) => e.kind == Kind.live).toList();

        return Scaffold(
          backgroundColor: const Color(0xFF0A0D16),
          body: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 20, 24, 14),
                  child: Row(
                    children: [
                      const Text(
                        'FAVORIS & RÉCENTS',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.8,
                        ),
                      ),
                      const Spacer(),
                      _FilterPill(
                        autofocus: true,
                        icon: Icons.star_rounded,
                        label: 'Favoris (${favs.length})',
                        selected: _section == 0,
                        onTap: () => setState(() => _section = 0),
                      ),
                      const SizedBox(width: 12),
                      _FilterPill(
                        icon: Icons.history_rounded,
                        label: 'Récents (${recents.length})',
                        selected: _section == 1,
                        onTap: () => setState(() => _section = 1),
                      ),
                    ],
                  ),
                ),
                const Divider(color: Colors.white10, height: 1),
                Expanded(
                  child: items.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _section == 0
                                    ? Icons.star_border_rounded
                                    : Icons.history_rounded,
                                size: 48,
                                color: Colors.white24,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                _section == 0
                                    ? 'Aucun favori enregistré'
                                    : 'Aucun historique récent',
                                style: const TextStyle(
                                  color: Colors.white54,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(24, 14, 24, 28),
                          itemCount: items.length,
                          itemBuilder: (_, index) {
                            final item = items[index];
                            final numStr =
                                (index + 1).toString().padLeft(2, '0');
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () => _launch(app, item, favLive),
                                child: Builder(
                                  builder: (ctx) {
                                    final focused = Focus.of(ctx).hasFocus;
                                    return AnimatedContainer(
                                      duration:
                                          const Duration(milliseconds: 120),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 11,
                                      ),
                                      decoration: BoxDecoration(
                                        color: focused
                                            ? _kNeon.withValues(alpha: 0.25)
                                            : const Color(0xFF131826),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color:
                                              focused ? _kNeon : Colors.white10,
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
                                          Container(
                                            width: 56,
                                            height: 36,
                                            padding: const EdgeInsets.all(4),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF1A2236),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                            child: item.image.isNotEmpty
                                                ? CachedNetworkImage(
                                                    imageUrl: item.image,
                                                    fit: BoxFit.contain,
                                                    errorWidget: (_, __, ___) =>
                                                        const Icon(
                                                      Icons.live_tv_rounded,
                                                      size: 20,
                                                      color: Colors.white54,
                                                    ),
                                                  )
                                                : const Icon(
                                                    Icons.live_tv_rounded,
                                                    size: 20,
                                                    color: Colors.white54,
                                                  ),
                                          ),
                                          const SizedBox(width: 14),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  item.name,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 15,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                                Text(
                                                  _kindLabel(item.kind),
                                                  style: const TextStyle(
                                                    color: Color(0xFF93C5FD),
                                                    fontSize: 12,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          if (_section == 0)
                                            IconButton(
                                              tooltip: 'Retirer des favoris',
                                              icon: const Icon(
                                                Icons.star_rounded,
                                                color: Color(0xFFFBBF24),
                                              ),
                                              onPressed: () =>
                                                  st.toggleFav(item),
                                            ),
                                          const Icon(
                                            Icons.play_arrow_rounded,
                                            color: _kNeon,
                                            size: 28,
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
          ),
        );
      },
    );
  }
}

class _FilterPill extends StatefulWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final bool autofocus;
  final VoidCallback onTap;

  const _FilterPill({
    required this.icon,
    required this.label,
    required this.selected,
    this.autofocus = false,
    required this.onTap,
  });

  @override
  State<_FilterPill> createState() => _FilterPillState();
}

class _FilterPillState extends State<_FilterPill> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      autofocus: widget.autofocus,
      onTap: widget.onTap,
      onFocusChange: (f) => setState(() => _focused = f),
      borderRadius: BorderRadius.circular(10),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: _focused
              ? _kNeon
              : widget.selected
                  ? _kNeon.withValues(alpha: 0.25)
                  : const Color(0xFF131826),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: _focused
                ? Colors.white
                : widget.selected
                    ? _kNeon
                    : Colors.white12,
            width: 1.5,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(widget.icon, size: 18, color: Colors.white),
            const SizedBox(width: 8),
            Text(
              widget.label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
