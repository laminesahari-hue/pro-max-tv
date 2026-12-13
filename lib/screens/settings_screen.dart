import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import '../core/scope.dart';
import '../core/store.dart';
import '../widgets/tv_settings_items.dart';
import 'remote_settings_screen.dart';
import 'sources_screen.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final AppScope app;
  late final Future<Map<String, String>> _acc;
  int _section = 0;

  static const _sections = <({IconData icon, String title, String subtitle})>[
    (
      icon: Icons.dns_rounded,
      title: 'Sources & EPG',
      subtitle: 'Playlists Xtream, M3U et guides TV XMLTV'
    ),
    (
      icon: Icons.live_tv_rounded,
      title: 'Live TV & Lecture',
      subtitle: 'Format de flux, lecteur vidéo, reconnexion et tampon'
    ),
    (
      icon: Icons.dashboard_customize_rounded,
      title: 'Apparence',
      subtitle: 'Onglets affichés, contenu adulte et limites catalogue'
    ),
    (
      icon: Icons.settings_remote_rounded,
      title: 'Télécommande',
      subtitle: 'Configurer les touches et appuis longs'
    ),
    (
      icon: Icons.storage_rounded,
      title: 'Données & Cache',
      subtitle: 'Vider le cache, historique et favoris'
    ),
    (
          (
      icon: Icons.person_rounded,
      title: 'Compte',
      subtitle: 'Détails et expiration de votre abonnement'
    ),
    (
      icon: Icons.info_outline_rounded,
      title: 'À propos',
      subtitle: 'Version de l’application MYTVMAX PRO'
    ),
      
  ];

  @override
  void initState() {
    super.initState();
    app = AppScope.of(context);
    _acc = app.api.account();
  }

  Widget _sw(String key, String title, String sub, {bool def = true}) =>
      TvSwitchTile(
        title: title,
        subtitle: sub,
        value: app.store.get<bool>(key, def),
        onChanged: (v) => app.store.set(key, v),
      );

  Widget _choice<T>(String key, String title, Map<T, String> opts, T def) {
    final cur = app.store.get<T>(key, def);
    return TvNavTile(
      title: title,
      subtitle: opts[cur] ?? '',
      onTap: () async {
        final v = await showDialog<T>(
          context: context,
          builder: (ctx) => SimpleDialog(
            backgroundColor: const Color(0xFF131826),
            title: Text(title),
            children: [
              for (final e in opts.entries)
                TvNavTile(
                  autofocus: e.key == cur,
                  icon: e.key == cur
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                  title: e.value,
                  onTap: () => Navigator.pop(ctx, e.key),
                ),
            ],
          ),
        );
        if (v != null) app.store.set(key, v);
      },
    );
  }

  Widget _link(IconData icon, String title, String sub, Widget page,
          {bool autofocus = false}) =>
      TvNavTile(
        icon: icon,
        title: title,
        subtitle: sub,
        autofocus: autofocus,
        onTap: () =>
            Navigator.push(context, MaterialPageRoute(builder: (_) => page)),
      );

  Widget _action(IconData icon, String title, String sub,
          Future<void> Function() run, String done) =>
      TvNavTile(
        icon: icon,
        title: title,
        subtitle: sub.isEmpty ? null : sub,
        onTap: () async {
          await run();
          if (mounted) {
            ScaffoldMessenger.of(context)
                .showSnackBar(SnackBar(content: Text(done)));
          }
        },
      );

  List<Widget> _buildSectionItems(Store st) {
    switch (_section) {
      case 0: // Sources & EPG
        return [
          _link(Icons.dns_rounded, 'Sources & playlists',
              'Source active : ${app.profile.name}', const SourcesScreen()),
          _link(Icons.event_note_rounded, 'Sources EPG',
              'Guides des programmes (XMLTV)', const EpgSourcesScreen()),
          _sw('epg_arabic_free', 'EPG arabe gratuit',
              'Guide automatique des chaînes arabes (MENA / Maghreb)'),
          _choice<String>(
              'update_mode',
              'Mise à jour des listes',
              const {
                'start': 'Au démarrage',
                'daily': 'Toutes les 24 heures',
                'manual': 'Manuelle',
              },
              'daily'),
        ];
      case 1: // Live TV & Lecture
        return [
          _choice<String>(
              'start_tab',
              'Au démarrage',
              const {
                'home': 'Accueil',
                'live': 'Live TV',
                'last': 'Reprendre la dernière chaîne',
              },
              'home'),
          _choice<String>(
              'live_ext',
              'Format des chaînes (Xtream)',
              const {
                'm3u8': 'HLS (.m3u8) - Recommandé',
                'ts': 'MPEG-TS (.ts)',
              },
              'm3u8'),
          _choice<String>(
              'default_player',
              'Lecteur vidéo',
              const {
                'internal': 'Interne (ExoPlayer - Recommandé)',
                'external': 'Externe (VLC / MX Player)',
              },
              'internal'),
          _sw('auto_reconnect', 'Reconnexion automatique',
              'Relance le flux si la connexion se coupe'),
          _sw('hwdec', 'Décodage matériel (HW)',
              "Plus fluide sur Android TV, désactive-le si l'image bug"),
          _choice<int>(
              'buffer',
              'Taille du tampon',
              const {
                0: 'Court (zapping rapide)',
                1: 'Normal (Anti-coupure)',
                2: 'Long (FHD / 4K ou connexion instable)',
              },
              1),
          _choice<int>(
              'fit',
              "Format de l'image par défaut",
              const {
                0: 'Adapté (barres noires)',
                1: 'Remplir (recadré)',
                2: 'Étirer',
              },
              0),
          _choice<int>(
              'overlay_secs',
              'Masquage des commandes',
              const {
                3: 'Après 3 secondes',
                6: 'Après 6 secondes',
                10: 'Après 10 secondes',
              },
              6),
          _sw('resume', 'Reprendre la lecture VOD',
              "Reprend les films et épisodes où tu t'es arrêté"),
        ];
              case 2: // Apparence
        return [
          _sw('show_live', 'Live TV', 'Afficher les onglets Live et Guide'),
          _sw('show_vod', 'Films', "Afficher l'onglet Films"),
          _sw('show_series', 'Séries', "Afficher l'onglet Séries"),
          _sw('show_hero', 'Bannière à la une',
              "Contenus mis en avant sur l'accueil"),
          _sw('hide_adult', 'Masquer le contenu adulte',
              'Cache les catégories adultes (XXX, 18+...)'),
          _choice<int>(
              'vod_limit',
              'Limite Films et Séries',
              const {
                -1: 'Désactivé (Live TV uniquement)',
                500: '500 plus récents (ultra rapide)',
                1000: '1 000 plus récents (recommandé)',
                2500: '2 500 plus récents',
                0: 'Tout charger (peut ralentir)',
              },
              1000),
        ];
      case 3: // Télécommande
        return [
          _link(
              Icons.settings_remote_rounded,
              'Configuration des touches',
              'Personnaliser les boutons OK, Flèches et appuis longs',
              const RemoteSettingsScreen()),
        ];
      case 4: // Données & Cache
        return [
          _action(Icons.refresh_rounded, 'Vider le cache et recharger',
              'Actualise les chaînes, films et séries', () async {
            app.repo.clearMemory();
            await st.clearCatalog();
            await st.set('refresh', DateTime.now().millisecondsSinceEpoch);
          }, 'Catalogue rechargé'),
          _action(
              Icons.history_rounded,
              "Effacer l'historique",
              'Reprise de lecture et chaînes récentes',
              st.clearHistory,
              'Historique effacé'),
          _action(Icons.favorite_border_rounded, 'Effacer les favoris',
              'Supprime toutes vos chaînes et vidéos favorites',
              st.clearFavorites, 'Favoris effacés'),
        ];
            case 5: // Compte
        return [
          FutureBuilder<Map<String, String>>(
            future: _acc,
            builder: (_, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Padding(
                  padding: EdgeInsets.all(20),
                  child: Center(
                    child: CircularProgressIndicator(color: Color(0xFF2D6BFF)),
                  ),
                );
              }
              if (snap.hasError || snap.data == null) {
                return Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFF131826),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.white10),
                  ),
                  child: const Text(
                    'Informations de compte indisponibles',
                    style: TextStyle(color: Colors.white70),
                  ),
                );
              }
              final entries = snap.data!.entries.toList();
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final e in entries)
                    SizedBox(
                      width: 260,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 14),
                        decoration: BoxDecoration(
                          color: const Color(0xFF131826),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.white10),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              e.key.toUpperCase(),
                              style: const TextStyle(
                                color: Color(0xFF60A5FA),
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.8,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              e.value,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ];
            case 6: // À propos
      default:
        return [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  const Color(0xFF2D6BFF).withValues(alpha: 0.22),
                  const Color(0xFF131826),
                ],
              ),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: const Color(0xFF2D6BFF).withValues(alpha: 0.45),
                width: 1.5,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                    color: const Color(0xFF2D6BFF),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.live_tv_rounded,
                      color: Colors.white, size: 30),
                ),
                const SizedBox(width: 16),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'MYTVMAX PRO',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 19,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.8,
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Version 2.0 (Édition Android TV & Mobile)',
                        style: TextStyle(
                          color: Color(0xFF60A5FA),
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ];
    }
  }
      
      

  @override
  Widget build(BuildContext context) {
    final Store st = app.store;
    final accent = Theme.of(context).colorScheme.primary;
    final isWide = MediaQuery.of(context).size.width >= 720;

    return ValueListenableBuilder(
      valueListenable: st.settings.listenable(),
      builder: (_, __, ___) {
        if (!isWide) {
          return ListView(
            padding: const EdgeInsets.all(12),
            children: [
              for (int i = 0; i < _sections.length; i++) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 16, 8, 6),
                  child: Text(
                    _sections[i].title.toUpperCase(),
                    style: TextStyle(
                      color: accent,
                      fontSize: 12,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1,
                    ),
                  ),
                ),
                ...(() {
                  _section = i;
                  return _buildSectionItems(st);
                })(),
              ],
            ],
          );
        }

        final current = _sections[_section];

        return Row(
          children: [
            Container(
              width: 280,
              decoration: const BoxDecoration(
                color: Color(0xFF0D111C),
                border: Border(right: BorderSide(color: Colors.white10)),
              ),
              child: ListView.builder(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
                itemCount: _sections.length,
                itemBuilder: (_, i) {
                  final sec = _sections[i];
                  final selected = _section == i;

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: InkWell(
                      autofocus: i == 0,
                      onTap: () => setState(() => _section = i),
                      onFocusChange: (f) {
                        if (f && _section != i) {
                          setState(() => _section = i);
                        }
                      },
                      borderRadius: BorderRadius.circular(10),
                      child: Builder(
                        builder: (ctx) {
                          final focused = Focus.of(ctx).hasFocus;
                          return AnimatedContainer(
                            duration: const Duration(milliseconds: 130),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 12),
                            decoration: BoxDecoration(
                              color: focused
                                  ? accent
                                  : (selected
                                      ? accent.withValues(alpha: 0.22)
                                      : Colors.transparent),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: focused
                                    ? Colors.white
                                    : (selected ? accent : Colors.transparent),
                                width: 1.5,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  sec.icon,
                                  size: 20,
                                  color: (selected || focused)
                                      ? Colors.white
                                      : Colors.white60,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    sec.title,
                                    style: TextStyle(
                                      color: (selected || focused)
                                          ? Colors.white
                                          : Colors.white70,
                                      fontSize: 14.5,
                                      fontWeight: (selected || focused)
                                          ? FontWeight.w800
                                          : FontWeight.w500,
                                    ),
                                  ),
                                ),
                                if (selected || focused)
                                  Container(
                                    width: 6,
                                    height: 6,
                                    decoration: const BoxDecoration(
                                      color: Colors.white,
                                      shape: BoxShape.circle,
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
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(28, 20, 28, 16),
                    decoration: const BoxDecoration(
                      color: Color(0xFF0A0D16),
                      border: Border(bottom: BorderSide(color: Colors.white10)),
                    ),
                    child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          current.title.toUpperCase(),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.6,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          current.subtitle,
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(24, 16, 28, 32),
                      children: _buildSectionItems(st),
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
