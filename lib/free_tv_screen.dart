import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'core/models.dart';
import 'free_channels.dart';
import 'screens/player_screen.dart';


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

  String _cleanName(String raw) {
    return raw
        .replaceAll(RegExp(r'\s*\[[^\]]*\]'), '')
        .replaceAll(
          RegExp(
            r'\s*\((?:1080p|720p|480p|360p|HD|FHD|SD|4K)[^)]*\)',
            caseSensitive: false,
          ),
          '',
        )
        .trim();
  }

  void _openInMainPlayer(List<FreeChannel> list, int index) {
    final items = List<Item>.generate(list.length, (i) {
      final c = list[i];
      return Item(Kind.live, {
        'stream_id': '${900000 + i}',
        'num': '${i + 1}',
        'name': _cleanName(c.name),
        'stream_icon': c.logo,
        'category_id': c.category,
        'direct_url': c.url.trim(),
             if (c.userAgent != null) 'user_agent': c.userAgent!,
     if (c.referer != null) 'referer': c.referer!,
        
      });
    });

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PlayerScreen.live(
          channels: items,
          index: index,
        ),
      ),
    );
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
                            strokeWidth: 2,
                            color: _kNeon,
                          ),
                        )
                      : const Icon(
                          Icons.sync_rounded,
                          color: Colors.white70,
                          size: 20,
                        ),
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
                            horizontal: 14,
                            vertical: 12,
                          ),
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
                          onTap: () => _openInMainPlayer(filtered, index),
                          child: Builder(
                            builder: (ctx) {
                              final focused = Focus.of(ctx).hasFocus;
                              return AnimatedContainer(
                                duration: const Duration(milliseconds: 120),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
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
                                          color: Colors.white54,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            _cleanName(ch.name),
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
                  flex: 2,
                  child: _buildChannelsColumn(filtered, isWide),
                ),
              ],
            )
          : _buildChannelsColumn(filtered, false),
    );
  }
}
