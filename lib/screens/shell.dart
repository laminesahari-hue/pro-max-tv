import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';
import '../core/models.dart';
import '../core/scope.dart';
import 'browse_screen.dart';
import 'detail_screen.dart';
import 'guide_screen.dart';
import 'home_screen.dart';
import 'search_screen.dart';
import 'settings_screen.dart';
import '../free_tv_screen.dart';

class _Tab {
  final String label;
  final Widget page;
  _Tab(this.label, this.page);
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
  DateTime? _lastBack;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      final app = AppScope.of(context);
      final start = app.store.get<String>('start_tab', 'home');
      _sel = start == 'home' ? 'Accueil' : 'TV Live';
      if (start == 'last' && !_auto) {
        _auto = true;
        WidgetsBinding.instance.addPostFrameCallback((_) => _resumeLast(app));
      }
    }
  }

  Future<void> _resumeLast(AppScope app) async {
    final recents = app.store.recentLive();
    if (recents.isEmpty || !mounted) return;
    var list = recents;
    try {
      list = await app.repo.items(Kind.live);
    } catch (_) {}
    if (!mounted) return;
    final ok = list.any((c) => c.id == recents.first.id);
    openItem(context, recents.first, channels: ok ? list : recents);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final st = app.store;
    const electricBlue = Color(0xFF2D6BFF);
    const bgDark = Color(0xFF0A0D16);

    return ValueListenableBuilder(
      valueListenable: st.settings.listenable(),
      builder: (_, __, ___) {
        final tabs = <_Tab>[
          _Tab('Accueil', const HomePage()),
          if (st.get('show_live', true))
            _Tab('TV Live', const BrowsePage(kind: Kind.live)),
          if (st.get('show_live', true))
            _Tab('TV Gratuite', const FreeTvScreen()),
          _Tab('Guide', const GuidePage()),
          if (st.get('show_vod', true) && app.api.hasVod)
            _Tab('Films', const BrowsePage(kind: Kind.vod)),
          if (st.get('show_series', true) && app.api.hasSeries)
            _Tab('Séries', const BrowsePage(kind: Kind.series)),
        ];

        final isSettings = _sel == 'Réglages';
        var i = tabs.indexWhere((t) => t.label == _sel);
        if (i < 0) i = 0;

        final tick = st.get<int>('refresh', 0);
        final page = isSettings
            ? KeyedSubtree(
                key: ValueKey('Réglages$tick'),
                child: const SettingsPage(),
              )
            : KeyedSubtree(
                key: ValueKey('${tabs[i].label}$tick'),
                child: tabs[i].page,
              );

        final isHome = !isSettings && tabs[i].label == 'Accueil';
        final topPad = MediaQuery.of(context).padding.top + 68;

                return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            if (_sel != 'Accueil') {
              setState(() => _sel = 'Accueil');
              return;
            }
            final now = DateTime.now();
            if (_lastBack == null ||
                now.difference(_lastBack!) > const Duration(seconds: 2)) {
              _lastBack = now;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Appuyez encore sur Retour pour quitter'),
                  duration: Duration(seconds: 2),
                ),
              );
            } else {
              SystemNavigator.pop();
            }
          },
          child: Scaffold(
            backgroundColor: bgDark,
            
          body: Stack(
            children: [
              Positioned.fill(
                child: Padding(
                  padding: EdgeInsets.only(top: isHome ? 0 : topPad),
                  child: page,
                ),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: Container(
                  color: isHome ? Colors.transparent : bgDark,
                  child: SafeArea(
                    bottom: false,
                    child: _FloatingTopBar(
                      tabs: tabs,
                      selectedLabel: _sel,
                      accent: electricBlue,
                      opaque: !isHome,
                      onSelectLabel: (lbl) => setState(() => _sel = lbl),
                      onSearch: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => Scaffold(
                            backgroundColor: bgDark,
                            appBar: AppBar(
                              backgroundColor: bgDark,
                              title: const Text('Recherche'),
                            ),
                            body: const SearchPage(),
                          ),
                        ),
                      ),
                    ),
                  ),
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

class _FloatingTopBar extends StatelessWidget {
  final List<_Tab> tabs;
  final String selectedLabel;
  final Color accent;
  final bool opaque;
  final ValueChanged<String> onSelectLabel;
  final VoidCallback onSearch;

  const _FloatingTopBar({
    required this.tabs,
    required this.selectedLabel,
    required this.accent,
    this.opaque = false,
    required this.onSelectLabel,
    required this.onSearch,
  });

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.of(context).size.width >= 680;

    return Container(
      height: 68,
      padding: EdgeInsets.symmetric(horizontal: isWide ? 32 : 14),
      decoration: opaque
          ? BoxDecoration(
              color: const Color(0xFF0A0D16),
              border: Border(
                bottom: BorderSide(color: accent.withOpacity(0.28), width: 1),
              ),
            )
          : BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  const Color(0xFF0A0D16).withOpacity(0.92),
                  const Color(0xFF0A0D16).withOpacity(0.50),
                  Colors.transparent,
                ],
              ),
            ),
      child: Row(
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const Text(
                'MYTVMAX',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  color: Colors.white,
                  letterSpacing: 1.0,
                ),
              ),
              const SizedBox(width: 7),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(5),
                ),
                child: const Text(
                  'PRO',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
            ],
          ),
          const Spacer(),
          Flexible(
            flex: 4,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final t in tabs) ...[
                    _NavTabPill(
                      label: t.label,
                      selected: selectedLabel == t.label,
                      accent: accent,
                      onTap: () => onSelectLabel(t.label),
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
          ),
          const Spacer(),
          _CircleActionBtn(
            icon: Icons.search_rounded,
            accent: accent,
            selected: false,
            onTap: onSearch,
          ),
          const SizedBox(width: 10),
          _CircleActionBtn(
            icon: Icons.person_outline_rounded,
            accent: accent,
            selected: selectedLabel == 'Réglages',
            onTap: () => onSelectLabel('Réglages'),
          ),
        ],
      ),
    );
  }
}

class _NavTabPill extends StatefulWidget {
  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  const _NavTabPill({
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  @override
  State<_NavTabPill> createState() => _NavTabPillState();
}

class _NavTabPillState extends State<_NavTabPill> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: widget.onTap,
      onFocusChange: (f) => setState(() => _focused = f),
      borderRadius: BorderRadius.circular(8),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: widget.selected
              ? widget.accent.withOpacity(0.20)
              : _focused
                  ? widget.accent.withOpacity(0.32)
                  : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border(
            bottom: BorderSide(
              color: (widget.selected || _focused)
                  ? widget.accent
                  : Colors.transparent,
              width: 2.5,
            ),
          ),
        ),
        child: Text(
          widget.label,
          style: TextStyle(
            fontSize: 15,
            fontWeight: (widget.selected || _focused)
                ? FontWeight.w800
                : FontWeight.w500,
            color: (widget.selected || _focused)
                ? Colors.white
                : Colors.white70,
          ),
        ),
      ),
    );
  }
}

class _CircleActionBtn extends StatefulWidget {
  final IconData icon;
  final Color accent;
  final bool selected;
    final VoidCallback onTap;

  const _CircleActionBtn({
    required this.icon,
    required this.accent,
    required this.selected,
    required this.onTap,
  });

  @override
  State<_CircleActionBtn> createState() => _CircleActionBtnState();
}

class _CircleActionBtnState extends State<_CircleActionBtn> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: widget.onTap,
      onFocusChange: (f) => setState(() => _focused = f),
      borderRadius: BorderRadius.circular(10),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          color: widget.selected
              ? widget.accent.withOpacity(0.28)
              : const Color(0xFF131826),
          border: Border.all(
            color: (_focused || widget.selected)
                ? widget.accent
                : Colors.white12,
            width: 1.5,
          ),
        ),
        child: Icon(
          widget.icon,
          color: (_focused || widget.selected) ? Colors.white : Colors.white70,
          size: 20,
        ),
      ),
    );
  }
}
