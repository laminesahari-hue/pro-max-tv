import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import '../core/models.dart';
import '../core/scope.dart';
import 'browse_screen.dart';
import 'detail_screen.dart';
import 'favorites_recents_screen.dart';
import 'home_screen.dart';
import 'search_screen.dart';
import 'settings_screen.dart';
import '../free_channels.dart';

import '../free_tv_screen.dart';

class _Tab {
  final String label;
  final IconData icon;
  final Widget page;
  _Tab(this.label, this.icon, this.page);
}

class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  static bool _auto = false;
  late String _sel;
  bool _initialized = false;
  late Timer _clockTimer;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _clockTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _clockTimer.cancel();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      final app = AppScope.of(context);
      final start = app.store.get<String>('start_tab', 'home');
            _sel = 'Accueil';
      if ((start == 'last' || start == 'live') && !_auto) {
        _auto = true;
        WidgetsBinding.instance.addPostFrameCallback((_) => _openDirectLive(app));
      }
    } 
  }
      Future<void> _openDirectLive(AppScope app) async {
    try {
      final list = await app.repo.items(Kind.live);
      final isDecoder = app.store.get<String>('ui_mode', 'full') == 'decoder';
      final combined = <Item>[...list];

      if (isDecoder) {
        final free = await fetchM3uFromGithub();
        for (var i = 0; i < free.length; i++) {
          final c = free[i];
          final clean = c.name
              .replaceAll(RegExp(r'\s*\[[^\]]*\]'), '')
              .replaceAll(
                RegExp(
                  r'\s*\((?:1080p|720p|480p|360p|HD|FHD|SD|4K)[^)]*\)',
                  caseSensitive: false,
                ),
                '',
              )
              .trim();
          combined.add(Item(Kind.live, {
            'stream_id': '${900000 + i}',
            'num': '${combined.length + 1}',
            'name': clean,
            'stream_icon': c.logo,
            'category_id': 'Free TV - ${c.category}',
            'direct_url': c.url.trim(),
            if (c.userAgent != null) 'user_agent': c.userAgent!,
            if (c.referer != null) 'referer': c.referer!,
          }));
        }
      }

      if (!mounted || combined.isEmpty) return;
      final recents = app.store.recentLive();
      Item target = combined.first;
      if (recents.isNotEmpty) {
        final found = combined.where((c) => c.id == recents.first.id);
        if (found.isNotEmpty) target = found.first;
      }
      openItem(context, target, channels: combined);
    } catch (_) {}
  }

      

  String _formatDateTime() {
    const days = ['lun.', 'mar.', 'mer.', 'jeu.', 'ven.', 'sam.', 'dim.'];
    const months = [
      'janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin',
      'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.'
    ];
    final d = days[_now.weekday - 1];
    final m = months[_now.month - 1];
    final hh = _now.hour.toString().padLeft(2, '0');
    final mm = _now.minute.toString().padLeft(2, '0');
    return '$d ${_now.day} $m, $hh:$mm';
  }

  void _openSearch() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: const Color(0xFF0A0D16),
          appBar: AppBar(
            backgroundColor: const Color(0xFF0A0D16),
            title: const Text('Recherche'),
          ),
          body: const SearchPage(),
        ),
      ),
    );
  }
  Future<bool> _confirmExit() async {
    final res = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF10141D),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: Colors.white12),
        ),
        title: const Text(
          'Quitter MYTVMAX PRO ?',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
        ),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Non', style: TextStyle(color: Colors.white70)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Quitter',
                style: TextStyle(
                    color: Color(0xFFEF4444), fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
    return res ?? false;
  }
  
  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final st = app.store;
    const electricBlue = Color(0xFFE2E8F0);
    
    const bgDark = Color(0xFF0A0D16);
    final isWide = MediaQuery.of(context).size.width >= 720;

    return ValueListenableBuilder(
      valueListenable: st.settings.listenable(),
      builder: (_, __, ___) {
                final isDecoder = st.get<String>('ui_mode', 'full') == 'decoder';
        if (isDecoder) {
          if (!_auto) {
            _auto = true;
            WidgetsBinding.instance
                .addPostFrameCallback((_) => _openDirectLive(app));
          }
          return PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) async {
              if (didPop) return;
              final quit = await _confirmExit();
              if (quit && context.mounted) SystemNavigator.pop();
            },
            child: Scaffold(
              backgroundColor: bgDark,
              body: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ElevatedButton.icon(
                      autofocus: true,
                      onPressed: () => _openDirectLive(app),
                      icon: const Icon(Icons.live_tv_rounded),
                      label: const Text('Lancer la TV en direct'),
                    ),
                    const SizedBox(height: 12),
                    TextButton.icon(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const SettingsPage()),
                      ),
                      icon: const Icon(Icons.settings_outlined,
                          color: Colors.white70),
                      label: const Text(
                        'Paramètres (Changer de mode)',
                        style: TextStyle(color: Colors.white70),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        final tabs = <_Tab>[
          _Tab('Accueil', Icons.home_rounded, const HomePage()),
          if (st.get('show_live', true))
            _Tab('TV Live', Icons.live_tv_rounded,
                const BrowsePage(kind: Kind.live)),
          if (st.get('show_live', true))
            _Tab('TV Gratuite', Icons.card_giftcard_rounded,
                const FreeTvScreen()),
          _Tab('Favoris & Récents', Icons.star_rounded, const FavoritesRecentsPage()),
          if (st.get('show_vod', true) && app.api.hasVod)
            _Tab('Films', Icons.movie_outlined,
                const BrowsePage(kind: Kind.vod)),
          if (st.get('show_series', true) && app.api.hasSeries)
            _Tab('Séries', Icons.tv_rounded,
                const BrowsePage(kind: Kind.series)),
        ];

        final isSettings = _sel == 'Paramètres';
        var i = tabs.indexWhere((t) => t.label == _sel);
        if (i < 0) i = 0;

        final tick = st.get<int>('refresh', 0);
        final page = isSettings
            ? KeyedSubtree(
                key: ValueKey('Paramètres$tick'),
                child: const SettingsPage(),
              )
            : KeyedSubtree(
                key: ValueKey('${tabs[i].label}$tick'),
                child: tabs[i].page,
              );

        // Mode Mobile (écran étroit)
        if (!isWide) {
          return Scaffold(
            backgroundColor: bgDark,
            appBar: AppBar(
              backgroundColor: bgDark,
              title: Row(
                children: [
                  const Text('MYTVMAX',
                      style: TextStyle(
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                          fontSize: 18)),
                  const SizedBox(width: 6),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: electricBlue,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Text('PRO',
                        style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w900,
                            color: Colors.white)),
                  ),
                ],
              ),
              actions: [
                IconButton(
                  icon: const Icon(Icons.search_rounded),
                  onPressed: _openSearch,
                ),
                IconButton(
                  icon: Icon(Icons.settings_outlined,
                      color: isSettings ? electricBlue : Colors.white),
                  onPressed: () => setState(() => _sel = 'Paramètres'),
                ),
              ],
            ),
            body: page,
            bottomNavigationBar: BottomNavigationBar(
              backgroundColor: const Color(0xFF0D111C),
              selectedItemColor: electricBlue,
              unselectedItemColor: Colors.white60,
              type: BottomNavigationBarType.fixed,
              currentIndex: isSettings ? 0 : i,
                            onTap: (idx) {
                if (tabs[idx].label == 'TV Live') {
                  _openDirectLive(app);
                } else {
                  setState(() => _sel = tabs[idx].label);
                }
              },
              
              items: [
                for (final t in tabs)
                  BottomNavigationBarItem(
                    icon: Icon(t.icon),
                    label: t.label,
                  ),
              ],
            ),
          );
        }

        // Mode Android TV (Barre latérale gauche style TiviMate)
                return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) async {
            if (didPop) return;
            if (_sel != 'Accueil') {
              setState(() => _sel = 'Accueil');
              return;
            }
            final quit = await _confirmExit();
            if (quit && context.mounted) SystemNavigator.pop();
          },
          child: Scaffold(
            
          backgroundColor: bgDark,
          body: Row(
            children: [
              Container(
                width: 68,
                decoration: const BoxDecoration(
                  color: Color(0xFF0D111C),
                  border: Border(right: BorderSide(color: Colors.white10)),
                ),
                child: SafeArea(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                                            const Padding(
                        padding: EdgeInsets.symmetric(vertical: 16),
                        child: Icon(
                          Icons.live_tv_rounded,
                          color: electricBlue,
                          size: 26,
                        ),
                      ),

                        
                                
                      _SideNavItem(
                        icon: Icons.search_rounded,
                        label: 'Rechercher',
                        selected: false,
                        accent: electricBlue,
                        onTap: _openSearch,
                      ),
                      const Padding(
                        padding:
                            EdgeInsets.symmetric(horizontal: 18, vertical: 6),
                        child: Divider(color: Colors.white10, height: 1),
                      ),
                      Expanded(
                        child: ListView(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          children: [
                            for (final t in tabs)
                              _SideNavItem(   
                            
                              icon: t.icon,
                                label: t.label,
                                selected: !isSettings && _sel == t.label,
                                accent: electricBlue,
                                                                onTap: () {
                                  if (t.label == 'TV Live') {
                                    _openDirectLive(app);
                                  } else {
                                    setState(() => _sel = t.label);
                                  }
                                },
                                
                          
                              ),
                          ],
                        ),
                      ),
                      const Padding(
                        padding:
                            EdgeInsets.symmetric(horizontal: 18, vertical: 6),
                        child: Divider(color: Colors.white10, height: 1),
                      ),
                      _SideNavItem(
                        icon: Icons.settings_outlined,
                        label: 'Paramètres',
                        selected: isSettings,
                        accent: electricBlue,
                        onTap: () => setState(() => _sel = 'Paramètres'),
                      ),
                                            _SideNavItem(
                        icon: Icons.exit_to_app_rounded,
                        label: 'Quitter',
                        selected: false,
                        accent: const Color(0xFFEF4444),
                        onTap: () async {
                          final quit = await _confirmExit();
                          if (quit) SystemNavigator.pop();
                        },
                      ),
                      
                      const SizedBox(height: 12),
                    ],
                  ),
                ),
              ),
              Expanded(child: page),
            ],
          ),
                  ),
                  
        );          
      },
    );
  }
}

class _SideNavItem extends StatefulWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  const _SideNavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  @override
  State<_SideNavItem> createState() => _SideNavItemState();
}

class _SideNavItemState extends State<_SideNavItem> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final active = widget.selected || _focused;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      child: InkWell(
        onTap: widget.onTap,
        onFocusChange: (f) => setState(() => _focused = f),
        borderRadius: BorderRadius.circular(10),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: _focused
                ? widget.accent
                : widget.selected
                    ? widget.accent.withValues(alpha: 0.24)
                    : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: _focused
                  ? Colors.white
                  : widget.selected
                      ? widget.accent
                      : Colors.transparent,
              width: 1.5,
            ),
          ),
                              child: Center(
            child: Icon(
              widget.icon,
              size: 22,
                            color: _focused
                  ? const Color(0xFF0F172A)
                  : active
                      ? Colors.white
                      : Colors.white60,
              
            ),
          ),
        ),
      ),
    );
      }
}

    
