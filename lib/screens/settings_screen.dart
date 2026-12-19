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
            backgroundColor: const Color(0xFF111520),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: Colors.white12),
            ),
            title: Text(title,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w800)),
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
                  _choice<String>(
          'ui_mode',
          'Mode d\'interface',
          const {
            'full': 'Interface complète (Accueil, Films, Séries)',
            'decoder': 'Mode Décodeur TV (Zapping direct)',
          },
          'full',
        ),
          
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
                    child: CircularProgressIndicator(color: Colors.white70),
                  ),
                );
              }
              if (snap.hasError || snap.data == null) {
                return Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10141D),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.white10),
                  ),
                  child: const Text(
                    'Informations de compte indisponibles',
                    style: TextStyle(color: Colors.white60),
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
                      width: 240,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: const Color(0xFF10141D),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: Colors.white10),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              e.key.toUpperCase(),
                              style: const TextStyle(
                                color: Colors.white54,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.8,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              e.value,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 14.5,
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
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFF10141D),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.white10),
            ),
            child: const Row(
              children: [
                Icon(Icons.live_tv_rounded, color: Colors.white70, size: 28),
                SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'MYTVMAX PRO',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Version 2.0 (Android TV & Mobile)',
                        style: TextStyle(color: Colors.white54, fontSize: 12.5),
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
    final isWide = MediaQuery.of(context).size.width >= 720;

    return Scaffold(
      backgroundColor: const Color(0xFF080A0F),
      body: ValueListenableBuilder(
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
                      style: const TextStyle(
                        color: Colors.white60,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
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
              // Menu gauche sobre façon TiviMate
              Container(
                width: 245,
                decoration: const BoxDecoration(
                  color: Color(0xFF0B0E16),
                  border: Border(right: BorderSide(color: Colors.white10)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.fromLTRB(18, 22, 16, 12),
                      child: Text(
                        'PARAMÈTRES',
                        style: TextStyle(
                          color: Colors.white38,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.2,
                        ),
                      ),
                    ),
                    Expanded(
                      child: ListView.builder(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        itemCount: _sections.length,
                        itemBuilder: (_, i) {
                          final sec = _sections[i];
                          final selected = _section == i;

                          return Padding(
                            padding: const EdgeInsets.only(bottom: 3),
                            child: InkWell(
                              autofocus: i == 0,
                              onTap: () => setState(() => _section = i),
                              onFocusChange: (f) {
                                if (f && _section != i) {
                                  setState(() => _section = i);
                                }
                              },
                              borderRadius: BorderRadius.circular(8),
                              child: Builder(
                                builder: (ctx) {
                                  final focused = Focus.of(ctx).hasFocus;
                                  return Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12, vertical: 11),
                                    decoration: BoxDecoration(
                                      color: focused
                                          ? Colors.white.withValues(alpha: 0.14)
                                          : selected
                                              ? Colors.white
                                                  .withValues(alpha: 0.06)
                                              : Colors.transparent,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: focused
                                            ? Colors.white70
                                            : Colors.transparent,
                                        width: 1.2,
                                                                              ),
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          sec.icon,
                                          size: 18,
                                          color: (selected || focused)
                                              ? Colors.white
                                              : Colors.white54,
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Text(
                                            sec.title,
                                            style: TextStyle(
                                              color: (selected || focused)
                                                  ? Colors.white
                                                  : Colors.white70,
                                              fontSize: 13.5,
                                              fontWeight: (selected || focused)
                                                  ? FontWeight.w700
                                                  : FontWeight.w500,
                                            ),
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
              ),

              // Contenu à droite
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(26, 22, 26, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            current.title,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            current.subtitle,
                            style: const TextStyle(
                                color: Colors.white54, fontSize: 12.5),
                          ),
                        ],
                      ),
                    ),
                    const Divider(color: Colors.white10, height: 1),
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(26, 16, 26, 28),
                        children: _buildSectionItems(st),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
