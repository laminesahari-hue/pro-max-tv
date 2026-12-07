import 'dart:async';
import 'dart:io' show Platform;
import 'package:android_intent_plus/android_intent.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import '../core/models.dart';
import '../core/scope.dart';
import '../data/catalog_repository.dart';

const _kNeon = Color(0xFF69F028);

String _fmt(Duration d) {
  String t(int n) => n.toString().padLeft(2, '0');
  return d.inHours > 0
      ? '${d.inHours}:${t(d.inMinutes % 60)}:${t(d.inSeconds % 60)}'
      : '${t(d.inMinutes)}:${t(d.inSeconds % 60)}';
}

String _hm(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

String _trackName(String id, String? title, String? lang) {
  if (id == 'auto') return 'Auto';
  if (id == 'no') return 'Désactivé';
  final n = <String>[
    if (title != null && title.isNotEmpty) title,
    if (lang != null && lang.isNotEmpty) lang,
  ].join(' · ');
  return n.isEmpty ? 'Piste $id' : n;
}

String _vLabel(VideoTrack t) {
  if ((t.h ?? 0) > 0) return '${t.h}p';
  if (t.bitrate != null) return '${(t.bitrate! / 1000).round()} kbps';
  return 'Piste ${t.id}';
}

class PlayerScreen extends StatefulWidget {
  final List<Item>? channels;
  final int index;
  final String? url;
  final String title;
  final Item? item;

  const PlayerScreen.live({super.key, required this.channels, this.index = 0})
      : url = null,
        title = '',
        item = null;

  const PlayerScreen.vod({
    super.key,
    required this.url,
    required this.title,
    required this.item,
  })  : channels = null,
        index = 0;

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  static final _fits = List<BoxFit>.of(<BoxFit>[
    BoxFit.contain,
    BoxFit.cover,
    BoxFit.fill,
  ]);
  static const _fitNames = <String>[
    'Ajuster',
    'Zoom (plein écran)',
    'Étirer',
  ];
  static const _panelW = 310.0;

  late AppScope app;
  bool _inited = false;
  late final Player player;
  late final VideoController controller;

  final _subs = <StreamSubscription>[];
  final _focus = FocusNode();
  final _playFocus = FocusNode();
  final _foldersFocus = FocusNode();
  final _channelsFocus = FocusNode();
  final _panelFocus = FocusNode();
  
  Timer? _hide, _save, _info, _abr, _digitTimer, _zapDebounce;
    Timer? _watchdog, _retryTimer;
  Duration _lastPos = Duration.zero;
  int _stuckTicks = 0;
  
  Timer? _longTimer;
  LogicalKeyboardKey? _downKey;
  bool _longHandled = false;
  
  late List<Item> _allChannels;
  List<Cat> _cats = <Cat>[];
  String _selectedCat = 'all';
  final Map<int, Programme> _epgNowProg = <int, Programme>{};
  final Map<int, String> _epgNowTitles = <int, String>{};
  final Set<int> _epgLoading = <int>{};

  late int _idx;
  late int _fit;
  int? _prevIdx;
  int _gen = 0;
  bool _show = false, _showInfo = false, _buffering = true;
      bool _chanList = false;
    bool _focusFolders = false;
  
  bool _panel = false;

  bool _started = false;

  String? _error;
  List<Programme> _progs = <Programme>[];
  int _retries = 0;
  String _digits = '';
  double _rate = 1.0;

  String _q = 'auto';
  int? _vIdx;
  final _stalls = <DateTime>[];
  DateTime _lastChange = DateTime.now();

  bool get _live => widget.channels != null;
  Item get _item => _live ? _allChannels.elementAt(_idx) : widget.item!;
  String get _title => _live ? _item.name : widget.title;
  int get _step => app.store.get<int>('seek_step', 10);
  int get _overlaySecs => app.store.get<int>('overlay_secs', 6);

  List<VideoTrack> get _variants {
    final l = player.state.tracks.video
        .where((t) => t.id != 'auto' && t.id != 'no')
        .toList()
      ..sort((a, b) => (a.h ?? 0).compareTo(b.h ?? 0));
    return l;
  }

  String get _activeResLabel {
    final h = player.state.track.video.h ?? player.state.height ?? 0;
    return h > 0 ? '${h}p' : '';
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_inited) return;
    _inited = true;

    app = AppScope.of(context);
    final st = app.store;
    _allChannels = _live ? List<Item>.of(widget.channels!) : <Item>[];
    _idx = widget.index;
    _fit = st.get<int>('fit', 0).clamp(0, 2);

    SystemChrome.setPreferredOrientations(const <DeviceOrientation>[
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

    final sizes = _live ? <int>[4, 8, 16] : <int>[16, 32, 48];
    final bufIdx = st.get<int>('buffer', 1).clamp(0, 2);
    final useHw = st.get<bool>('hwdec', true);


    player = Player(
      configuration: PlayerConfiguration(
        bufferSize: sizes.elementAt(bufIdx) * 1024 * 1024,
      ),
    );
            controller = VideoController(
      player,
      configuration: VideoControllerConfiguration(
        enableHardwareAcceleration: useHw,
      ),
    );

    if (!kIsWeb) {
      try {
        final dynamic dyn = player.platform;
        dyn.setProperty('hwdec', useHw ? 'mediacodec-copy' : 'no');
        dyn.setProperty('deinterlace', 'auto');
        dyn.setProperty('video-sync', 'audio');
                // Décodage audio complet (FFmpeg + Passthrough AC3 / EAC3 / DTS / TrueHD)
        dyn.setProperty('audio-channels', 'auto');
        dyn.setProperty('ad-lavc-downmix', 'yes');
        dyn.setProperty('audio-normalize-downmix', 'yes');
        if (st.get<bool>('audio_passthrough', false)) {
          dyn.setProperty('audio-spdif', 'ac3,eac3,dts,dts-hd,truehd');
        }
        
        
        dyn.setProperty('reconnect', '1');
        dyn.setProperty('reconnect-streamed', '1');
        dyn.setProperty('reconnect-on-network-error', '1');
        dyn.setProperty('reconnect-delay-max', '3');
        dyn.setProperty('network-timeout', '15');
        dyn.setProperty('tls-verify', 'no');
        
        dyn.setProperty('scale', 'spline36');
        dyn.setProperty('cscale', 'spline36');
        dyn.setProperty('demuxer-readahead-secs', '10');
        
      } catch (_) {}
    }
    
    
    

    _subs.addAll(<StreamSubscription>[
      player.stream.error.listen(_onError),
            player.stream.completed.listen((isCompleted) {
        if (isCompleted && _live && mounted && app.store.get<bool>('auto_reconnect', true)) {
          _scheduleReconnect('Flux interrompu, reconnexion...');
        }
      }),
      
      player.stream.buffering.listen((b) {
        if (b && _started) _stalls.add(DateTime.now());
        if (mounted) setState(() => _buffering = b);
      }),
      player.stream.playing.listen((p) {
        if (p) {
          _retries = 0;
          _started = true;
        }
      }),
      player.stream.tracks.listen((_) {
        if (mounted && _panel) setState(() {});
      }),
      player.stream.track.listen((_) {
            
        
        if (mounted && _panel) setState(() {});
      }),
    ]);

    _save = Timer.periodic(const Duration(seconds: 10), (_) => _saveProgress());
    _abr = Timer.periodic(const Duration(seconds: 15), (_) => _abrTick());
    _watchdog = Timer.periodic(const Duration(seconds: 4), (_) => _watchdogTick());

    if (_live) _loadFolders();
    _openCurrent();
    HardwareKeyboard.instance.addHandler(_onRawKey);
  }

  Future<void> _loadFolders() async {
    try {
      final c = await app.repo.categories(Kind.live);
      final all = await app.repo.items(Kind.live);
      if (!mounted) return;
      final cur = _item;
      setState(() {
        _cats = <Cat>[const Cat('all', 'Toutes les chaînes'), ...c];
        if (all.isNotEmpty) {
          _allChannels = all;
          final found = all.indexWhere((x) => x.id == cur.id);
          if (found >= 0) _idx = found;
        }
        if (_item.cat.isNotEmpty) _selectedCat = _item.cat;
      });
    } catch (_) {}
  }

  Future<void> _openCurrent() async {
    final st = app.store;
    final gen = ++_gen;
    String url;
    Duration? start;
    _q = 'auto';
    _vIdx = null;
    _started = false;
    _stalls.clear();
    _lastChange = DateTime.now();

    if (mounted) {
      setState(() {
        _error = null;
        _buffering = true;
      });
    }

    if (_live) {
      final ch = _item;
      try {
        url = await app.api.liveStream(ch, ext: st.get<String>('live_ext', 'm3u8'));
      } catch (e) {
        if (mounted && gen == _gen) setState(() => _error = '$e');
        return;
      }
      if (!mounted || gen != _gen) return;

      unawaited(st.saveHistory(ch, url, ch.name, 0, 0));
      unawaited(_loadEpg(ch));
    } else {
      url = widget.url!;
      if (st.get<bool>('resume', true)) {
        final e = st.entryFor(_item);
        if (e != null && e.url == url && e.pos > 15000 && e.dur - e.pos > 30000) {
          start = Duration(milliseconds: e.pos);
        }
      }
    }

    if (!mounted || gen != _gen) return;

    if (st.get<String>('default_player', 'internal') == 'external') {
      await _openExternalPlayer(url);
      if (mounted && Navigator.of(context).canPop()) Navigator.of(context).pop();
      return;
    }

    await player.open(
      Media(
        url,
        start: start,
        httpHeaders: const <String, String>{
          'User-Agent': 'VLC/3.0.18 LibVLC/3.0.18',
          'Connection': 'keep-alive',
        },
      ),
      play: true,
    );
  }
  void _watchdogTick() {
    if (!mounted || !_live || _error != null) return;
    if (!app.store.get<bool>('auto_reconnect', true)) return;
    if (_retryTimer?.isActive ?? false) return;

    final pos = player.state.position;
    if (_buffering || (_started && pos == _lastPos && player.state.playing)) {
      _stuckTicks++;
      if (_stuckTicks >= 3) {
        _stuckTicks = 0;
        _scheduleReconnect('Signal figé, reconnexion...');
      }
    } else {
      _stuckTicks = 0;
      _lastPos = pos;
    }
  }

  void _scheduleReconnect(String reason) {
    if (!mounted) return;
    if (_retryTimer?.isActive ?? false) return;

    if (_retries < 10) {
      _retries++;
      setState(() {
        _buffering = true;
      });
      _retryTimer = Timer(const Duration(seconds: 3), () {
        if (mounted) _openCurrent();
      });
    } else {
      setState(() => _error = reason);
    }
  }

  void _onError(String e) {
    if (!mounted) return;
    if (_live && app.store.get<bool>('auto_reconnect', true)) {
      _scheduleReconnect(e);
    } else if (_retries < 3) {
      _retries++;
      _retryTimer?.cancel();
      _retryTimer = Timer(const Duration(seconds: 2), () {
        if (mounted) _openCurrent();
      });
    } else {
      setState(() => _error = e);
    }
  }
  

  Future<void> _loadEpg(Item ch) async {
    try {
      final l = await app.epg.forChannel(ch, limit: 4);
      if (!mounted) return;
      if (l.isNotEmpty) {
        _epgNowTitles[ch.id] = l.first.title;
        _epgNowProg[ch.id] = l.first;
        
      }
      if (ch.id == _item.id) {
        setState(() => _progs = l);
      }
    } catch (_) {}
  }

  void _ensureRowEpg(Item ch) {
    if (_epgNowTitles.containsKey(ch.id) || _epgLoading.contains(ch.id)) return;
    _epgLoading.add(ch.id);
    app.epg.forChannel(ch, limit: 1).then((l) {
      _epgLoading.remove(ch.id);
      if (!mounted) return;
      setState(() {
        _epgNowTitles[ch.id] = l.isNotEmpty ? l.first.title : '';
        if (l.isNotEmpty) _epgNowProg[ch.id] = l.first;
        
      });
    }).catchError((_) {
      _epgLoading.remove(ch.id);
    });
  }

  void _saveProgress() {
    if (_live) return;
    final pos = player.state.position.inMilliseconds;
    final dur = player.state.duration.inMilliseconds;
    if (dur > 0 && pos > 0) {
      app.store.saveHistory(_item, widget.url!, widget.title, pos, dur);
    }
  }

    void _abrTick() {
    if (!mounted || _q != 'auto' || !app.store.get<bool>('abr', true)) return;
    final v = _variants;
    if (v.length < 2) return;
    final now = DateTime.now();
    _stalls.removeWhere((t) => now.difference(t).inSeconds > 60);
    final cur = _vIdx ?? v.length - 1;
    if (_stalls.length >= 2 && cur > 0) {
      _vIdx = cur - 1;
      player.setVideoTrack(v.elementAt(_vIdx!));
      _stalls.clear();
      _lastChange = now;
      if (mounted) setState(() {});
    } else if (_vIdx != null &&
        _stalls.isEmpty &&
        now.difference(_lastChange).inSeconds > 90) {
      if (_vIdx! + 1 >= v.length - 1) {
        _vIdx = null;
        player.setVideoTrack(VideoTrack.auto());
      } else {
        _vIdx = _vIdx! + 1;
        player.setVideoTrack(v.elementAt(_vIdx!));
      }
      _lastChange = now;
      if (mounted) setState(() {});
    }
  }

  void _setQuality(String id) {
    _q = id;
    _stalls.clear();
    _lastChange = DateTime.now();
    if (id == 'auto') {
      _vIdx = null;
      player.setVideoTrack(VideoTrack.auto());
    } else {
      final v = _variants;
      final i = v.indexWhere((x) => x.id == id);
      if (i >= 0) {
        _vIdx = i;
        player.setVideoTrack(v.elementAt(i));
      }
    }
    setState(() {});
  }

  Future<void> _openExternalPlayer([String? forcedUrl]) async {
    if (kIsWeb || !Platform.isAndroid) return;

    final currentUrl = forcedUrl ??
        (player.state.playlist.medias.isNotEmpty
            ? player.state.playlist.medias.first.uri
            : (_live
                ? await app.api.liveStream(
                    _item,
                    ext: app.store.get<String>('live_ext', 'm3u8'),
                  )
                : widget.url));

    if (currentUrl == null || currentUrl.isEmpty) return;

    await player.pause();
    final intent = AndroidIntent(
      action: 'action_view',
      data: currentUrl,
      type: 'video/*',
    );
    await intent.launch();
  }

  void _zap(int delta) {
    if (!_live || _allChannels.isEmpty) return;
    _prevIdx = _idx;
    setState(() {
      _idx = (_idx + delta) % _allChannels.length;
      if (_idx < 0) _idx += _allChannels.length;
      _digits = '';
    });
    _showBanner();
    _zapDebounce?.cancel();
    _zapDebounce = Timer(const Duration(milliseconds: 280), _openCurrent);
  }

  void _jumpToIndex(int newIdx) {
    if (!_live || newIdx < 0 || newIdx >= _allChannels.length) return;
    if (newIdx == _idx) return;
    _prevIdx = _idx;
    setState(() {
      _idx = newIdx;
      _chanList = false;
      _digits = '';
    });
    _showBanner();
    _openCurrent();
  }

  void _shiftCategory(int delta) {
    if (_cats.isEmpty) return;
    final i = _cats.indexWhere((c) => c.id == _selectedCat);
    final next = ((i < 0 ? 0 : i) + delta + _cats.length) % _cats.length;
    setState(() => _selectedCat = _cats[next].id);
  }

  void _onDigit(String d) {
    if (!_live) return;
    setState(() {
      if (_digits.length >= 4) _digits = '';
      _digits += d;
    });
    _digitTimer?.cancel();
    _digitTimer = Timer(const Duration(milliseconds: 1400), () {
      final num = int.tryParse(_digits);
      if (mounted) setState(() => _digits = '');
      if (num != null && num >= 1 && num <= _allChannels.length) {
        _jumpToIndex(num - 1);
      }
    });
  }

  void _showBanner() {
    setState(() {
  _showInfo = true;
  _show = false;
});
    
    _info?.cancel();
    _info = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _showInfo = false);
    });
  }

  void _toggleControls([bool? force]) {
    final next = force ?? !_show;
    setState(() => _show = next);
    _hide?.cancel();
    if (next) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_panel && !_chanList) _playFocus.requestFocus();
      });
      _hide = Timer(Duration(seconds: _overlaySecs), () {
        if (mounted && !_panel && !_chanList) setState(() => _show = false);
      });
    } else {
      _focus.requestFocus();
    }
  }

  void _bumpControls() {
    if (!_show) return;
    _hide?.cancel();
    _hide = Timer(Duration(seconds: _overlaySecs), () {
      if (mounted && !_panel && !_chanList) setState(() => _show = false);
    });
  }

  void _setFit(int idx) {
    setState(() => _fit = idx.clamp(0, _fits.length - 1));
    app.store.set('fit', _fit);
  }

  void _cycleRate() {
    const rates = <double>[1.0, 1.25, 1.5, 2.0];
    final next = rates[(rates.indexOf(_rate) + 1) % rates.length];
    setState(() => _rate = next);
    player.setRate(next);
  }

  void _seekBy(int seconds) {
    if (_live) return;
    final dur = player.state.duration;
    if (dur <= Duration.zero) return;
    final target = player.state.position + Duration(seconds: seconds);
    final clamped = target < Duration.zero
        ? Duration.zero
        : (target > dur ? dur : target);
    player.seek(clamped);
    _bumpControls();
  }
   
     void _runRemoteAction(String action) {
    switch (action) {
      case 'info_then_epg':
        if (_live) {
          if (_showInfo) {
            _info?.cancel();
            setState(() {
              _showInfo = false;
              _chanList = false;
              _panel = true;
            });
          } else {
            _showBanner();
          }
        } else {
          _toggleControls();
        }
        break;
      case 'show_info':
        _showBanner();
        break;
      case 'epg_guide':
        if (_live) {
          setState(() {
            _showInfo = false;
            _chanList = false;
            _panel = true;
          });
        } else {
          _showBanner();
        }
        break;
      case 'channel_list_then_folders':
        if (_live) {
          if (!_chanList && !_panel) {
            setState(() {
              _showInfo = false;
              _show = false;
              _chanList = true;
            });
          } else if (_chanList) {
            _shiftCategory(1);
          } else {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            }
          }
        } else {
          if (Navigator.of(context).canPop()) {
            Navigator.of(context).pop();
          }
        }
        break;
      case 'channel_list':
        if (_live) {
          setState(() {
            _panel = false;
            _chanList = true;
          });
        }
        break;
      case 'folder_list':
        if (_live) {
          setState(() {
            _panel = false;
            _chanList = true;
          });
          _shiftCategory(1);
        }
        break;
      case 'last_channel':
        if (_live && _prevIdx != null) {
          _jumpToIndex(_prevIdx!);
        }
        break;
      case 'channel_up':
        if (_live) _zap(1);
        break;
      case 'channel_down':
        if (_live) _zap(-1);
        break;
      case 'seek_back':
        if (_live) {
          setState(() => _chanList = true);
        } else {
          _seekBy(-_step);
          _toggleControls(true);
        }
        break;
      case 'seek_forward':
        if (!_live) {
          _seekBy(_step);
          _toggleControls(true);
        }
        break;
      case 'toggle_controls':
        _toggleControls(true);
        break;
      case 'play_pause':
        player.playOrPause();
        _toggleControls(true);
        break;
      case 'aspect_ratio':
        _setFit((_fit + 1) % _fits.length);
        break;
      case 'toggle_fav':
        setState(() => _panel = true);
        break;
      case 'exit_player':
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
        break;
    }
  }

  String? _keyPrefix(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.gameButtonA) {
      return 'rc_ok';
    }
    if (key == LogicalKeyboardKey.escape ||
        key == LogicalKeyboardKey.goBack ||
        key == LogicalKeyboardKey.browserBack) {
      return 'rc_back';
    }
    if (key == LogicalKeyboardKey.arrowLeft) return 'rc_left';
    if (key == LogicalKeyboardKey.arrowRight) return 'rc_right';
    if (key == LogicalKeyboardKey.arrowUp) return 'rc_up';
    if (key == LogicalKeyboardKey.arrowDown) return 'rc_down';
    if (key == LogicalKeyboardKey.contextMenu ||
        key == LogicalKeyboardKey.settings) return 'rc_menu';
    if (key == LogicalKeyboardKey.channelUp) return 'rc_ch_up';
    if (key == LogicalKeyboardKey.channelDown) return 'rc_ch_down';
    return null;
  }

  bool _onRawKey(KeyEvent event) {
    if (!mounted) return false;
    final key = event.logicalKey;

    if (event is KeyDownEvent) {
      

                  if (_chanList) {
        if (key == LogicalKeyboardKey.arrowLeft) {
          if (!_focusFolders && _cats.isNotEmpty) {
            setState(() => _focusFolders = true);
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _foldersFocus.requestFocus();
            });
            return true;
          }
        }
        if (key == LogicalKeyboardKey.arrowRight) {
          if (_focusFolders) {
            setState(() => _focusFolders = false);
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _channelsFocus.requestFocus();
            });
            return true;
          }
        }
        return false;
                  }
      

      if (_panel) {
        if (key == LogicalKeyboardKey.arrowLeft) {
          setState(() => _panel = false);
          _focus.requestFocus();
          return true;
        }
        return false;
      }
      

      

      if (_show) {
        _bumpControls();
        return false;
      }

      final prefix = _keyPrefix(key);
      if (prefix != null) {
        _downKey = key;
        _longHandled = false;
        _longTimer?.cancel();
        _longTimer = Timer(const Duration(milliseconds: 500), () {
          if (!mounted || _downKey != key) return;
          _longHandled = true;
          final longAct = app.store.get<String>('${prefix}_long', 'none');
          if (longAct != 'none') _runRemoteAction(longAct);
        });
        return true;
      }
    } else if (event is KeyUpEvent) {
      final prefix = _keyPrefix(key);
      if (prefix != null && _downKey == key) {
        _longTimer?.cancel();
        _downKey = null;
        if (!_longHandled) {
          final defAct = prefix == 'rc_ok'
              ? 'info_then_epg'
              : prefix == 'rc_back'
                  ? 'channel_list_then_folders'
                  : prefix == 'rc_left'
                      ? 'seek_back'
                      : prefix == 'rc_right'
                          ? 'seek_forward'
                          : prefix == 'rc_up'
                              ? 'channel_up'
                              : prefix == 'rc_down'
                                  ? 'channel_down'
                                  : prefix == 'rc_ch_up'
                                      ? 'channel_up'
                                      : prefix == 'rc_ch_down'
                                          ? 'channel_down'
                                          : 'toggle_controls';
          final act = app.store.get<String>(prefix, defAct);
          if (act != 'none') _runRemoteAction(act);
        }
        _longHandled = false;
        return true;
      }
    }

    return false;
  }
 

    
  

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;

    if (_panel || _chanList) return KeyEventResult.ignored;

    final digitMap = <LogicalKeyboardKey, String>{
      LogicalKeyboardKey.digit0: '0',
      LogicalKeyboardKey.numpad0: '0',
      LogicalKeyboardKey.digit1: '1',
      LogicalKeyboardKey.numpad1: '1',
      LogicalKeyboardKey.digit2: '2',
      LogicalKeyboardKey.numpad2: '2',
      LogicalKeyboardKey.digit3: '3',
      LogicalKeyboardKey.numpad3: '3',
      LogicalKeyboardKey.digit4: '4',
      LogicalKeyboardKey.numpad4: '4',
      LogicalKeyboardKey.digit5: '5',
      LogicalKeyboardKey.numpad5: '5',
      LogicalKeyboardKey.digit6: '6',
      LogicalKeyboardKey.numpad6: '6',
      LogicalKeyboardKey.digit7: '7',
      LogicalKeyboardKey.numpad7: '7',
      LogicalKeyboardKey.digit8: '8',
      LogicalKeyboardKey.numpad8: '8',
      LogicalKeyboardKey.digit9: '9',
      LogicalKeyboardKey.numpad9: '9',
    };
    if (digitMap.containsKey(key)) {
      _onDigit(digitMap[key]!);
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.mediaPlayPause ||
        key == LogicalKeyboardKey.space) {
      player.playOrPause();
      _toggleControls(true);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.info) {
      _showBanner();
      return KeyEventResult.handled;
    }

    if (_show) _bumpControls();
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    if (_inited) {
      HardwareKeyboard.instance.removeHandler(_onRawKey);
      _saveProgress();
      player.dispose();
    }
    for (final s in _subs) {
      s.cancel();
    }
    _hide?.cancel();
    _save?.cancel();
    _info?.cancel();
    _abr?.cancel();
    _digitTimer?.cancel();
    _zapDebounce?.cancel();
    _longTimer?.cancel();
        _watchdog?.cancel();
    _retryTimer?.cancel();
    
    
    _focus.dispose();
    _playFocus.dispose();
    _foldersFocus.dispose();
    _channelsFocus.dispose();
    _panelFocus.dispose();
    
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
            onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_panel || _chanList) {
          setState(() {
            _panel = false;
            _chanList = false;
          });
          _focus.requestFocus();
        } else if (_show) {
          _toggleControls(false);
        } else if (_showInfo) {
          setState(() => _showInfo = false);
        } else {
          final backAct = app.store.get<String>(
            'rc_back',
            _live ? 'channel_list_then_folders' : 'exit_player',
          );
                    if (backAct != 'none') {
            _runRemoteAction(backAct);
          }
        }
      },   
      
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Focus(
          focusNode: _focus,
          autofocus: true,
          onKeyEvent: _onKey,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              if (_panel || _chanList) {
                setState(() {
                  _panel = false;
                  _chanList = false;
                });
                _focus.requestFocus();
              } else {
                _toggleControls();
              }
            },
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                const ColoredBox(color: Colors.black),

               // Flux vidéo
                Video(
                  controller: controller,
                  fit: _fits[_fit],
                  fill: Colors.black,
                  controls: NoVideoControls,
                ),

                

                // Chargement
                if (_buffering && _error == null)
                  const Center(
                    child: CircularProgressIndicator(color: _kNeon),
                  ),

                // Erreur + Réessayer / Lecteur externe
                if (_error != null)
                  Center(
                    child: Container(
                      margin: const EdgeInsets.all(24),
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0E1420),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.white24),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          const Icon(Icons.error_outline,
                              color: Colors.redAccent, size: 40),
                          const SizedBox(height: 10),
                          Text(
                            _error!,
                            style: const TextStyle(color: Colors.white),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 14),
                          Wrap(
                            spacing: 12,
                            alignment: WrapAlignment.center,
                            children: <Widget>[
                              FilledButton.icon(
                                autofocus: true,
                                style: FilledButton.styleFrom(
                                  backgroundColor: _kNeon,
                                  foregroundColor: Colors.black,
                                ),
                                onPressed: () {
                                  _retries = 0;
                                  _openCurrent();
                                },
                                icon: const Icon(Icons.refresh),
                                label: const Text('Réessayer'),
                              ),
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  side: const BorderSide(color: Colors.white54),
                                ),
                                onPressed: () => _openExternalPlayer(),
                                icon: const Icon(Icons.open_in_new),
                                label: const Text('Lecteur externe'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),

                // Numéro saisi à la télécommande
                if (_digits.isNotEmpty)
                  Positioned(
                    top: 28,
                    right: 32,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 18, vertical: 10),
                      decoration: BoxDecoration(
                        color: Colors.black87,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: _kNeon, width: 2),
                      ),
                      child: Text(
                        _digits,
                        style: const TextStyle(
                          color: _kNeon,
                          fontSize: 32,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),

                // Bannière info zapping / EPG
                if (_live && (_showInfo || _show) && !_chanList)
                  Positioned(                     left: 0,
                    right: 0,
                    bottom: _show ? 82 : 0,

                    child: _buildLiveHeader(),
                  ),

                // Barre de contrôle en bas
                if (_show && !_chanList)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: _buildBottomControls(),
                  ),

                                
                                  // Double colonne : Dossiers (220px) + Chaînes (360px)
                if (_live && _chanList)
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: _focusFolders ? 580 : 390,
                    child: Row(
                                        children: <Widget>[
                    if (_focusFolders)
                      SizedBox(
                        width: 220,
                        child: FocusTraversalGroup(
                          child: Focus(
                            focusNode: _foldersFocus,
                            child: _buildFoldersColumn(),
                          ),
                        ),
                      ),
                    Expanded(
                      child: FocusTraversalGroup(
                        child: Focus(
                          focusNode: _channelsFocus,
                          child: _buildChannelDrawer(),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            // Panneau latéral droit : Audio, Sous-titres, Qualité & Favoris
            if (_panel)
              Positioned(
                right: 0,
                top: 0,
                bottom: 0,
                width: _panelW,
                child: FocusTraversalGroup(
                  child: Focus(
                    focusNode: _panelFocus,
                    autofocus: true,
                    child: _buildTracksPanel(),
                  ),
                ),
              ),
                
              ],
            ),
          ),
        ),
      ),
    );
  }
  Widget _osdButton({
    required IconData icon,
    required String label,
    VoidCallback? onTap,
    bool active = false,
  }) {
    return Focus(
      onKeyEvent: (_, e) {
        if (onTap != null &&
            e is KeyDownEvent &&
            (e.logicalKey == LogicalKeyboardKey.select ||
                e.logicalKey == LogicalKeyboardKey.enter ||
                e.logicalKey == LogicalKeyboardKey.numpadEnter)) {
          onTap();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Builder(
        builder: (ctx) {
          final focused = Focus.of(ctx).hasFocus;
          return GestureDetector(
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: focused
                    ? Colors.white.withOpacity(0.18)
                    : (active
                        ? Colors.white.withOpacity(0.1)
                        : Colors.white.withOpacity(0.05)),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: focused
                      ? Colors.white
                      : (active ? Colors.white54 : Colors.white12),
                  width: 1.5,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, color: Colors.white, size: 18),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // --- BANNIÈRE INFO CHAÎNE + EPG ---
  Widget _buildLiveHeader() {
    
    final nowProg = _progs.isNotEmpty ? _progs.first : null;
    final nextProg = _progs.length > 1 ? _progs.elementAt(1) : null;
    final isFav = app.store.isFav(_item);

    double progress = 0.0;
    if (nowProg != null) {
      final total = nowProg.end.difference(nowProg.start).inSeconds;
      final elapsed = DateTime.now().difference(nowProg.start).inSeconds;
      if (total > 0) progress = (elapsed / total).clamp(0.0, 1.0);
    }

    final vTrack = player.state.track.video;
    final aTrack = player.state.track.audio;
    final res = _activeResLabel;
    final vCodec = (vTrack.codec ?? '').toUpperCase();
    final aCodec = (aTrack.codec ?? '').toUpperCase();
    final aLang = (aTrack.language ?? '').toUpperCase();

    Widget techBadge(String text) {
      return Container(
        margin: const EdgeInsets.only(right: 6),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: Colors.white10,
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: Colors.white24, width: 0.8),
        ),
        child: Text(
          text,
          style: const TextStyle(
            color: Colors.white70,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
    }

            return Container(
      padding: const EdgeInsets.fromLTRB(32, 48, 32, 24),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: <Color>[
            Color(0xEE000000),
            Color(0x99000000),
            Colors.transparent,
          ],
        ),
      ),
              
          
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          SizedBox(
            width: 68,
            child: Text(
              '${_idx + 1}',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 28,
              ),
            ),
          ),
                              Container(
                      width: 56,
                      height: 56,
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: const Color(0xFF151C2C),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.white12),
                      ),
                      child:_item.image.isNotEmpty
                          ? Image.network(
                             _item.image,
                              fit: BoxFit.contain,
                              errorBuilder: (_, __, ___) => const Icon(
                                Icons.live_tv,
                                color: _kNeon,
                                size: 28,
                              ),
                            )
                          : const Icon(Icons.live_tv, color: _kNeon, size: 28),
                    ),
          
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        _item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 19,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    if (isFav) ...<Widget>[
                      const SizedBox(width: 8),
                      const Icon(Icons.star, color: Colors.amber, size: 18),
                    ],
                  ],
                ),
                if (nowProg != null) ...<Widget>[
                  const SizedBox(height: 5),
                  Row(
                    children: <Widget>[
  Widget _buildLiveHeader() {
    final nowProg = _progs.isNotEmpty ? _progs.first : null;
    final nextProg = _progs.length > 1 ? _progs.elementAt(1) : null;
    final isFav = app.store.isFav(_item);

    double progress = 0.0;
    if (nowProg != null) {
      final total = nowProg.end.difference(nowProg.start).inSeconds;
      final elapsed = DateTime.now().difference(nowProg.start).inSeconds;
      if (total > 0) progress = (elapsed / total).clamp(0.0, 1.0);
    }

    final vTrack = player.state.track.video;
    final aTrack = player.state.track.audio;
    final res = _activeResLabel;
    final vCodec = (vTrack.codec ?? '').toUpperCase();
    final aCodec = (aTrack.codec ?? '').toUpperCase();
    final aLang = (aTrack.language ?? '').toUpperCase();

    final currentCatName = _cats
        .firstWhere(
          (c) => c.id == _item.cat,
          orElse: () => const Cat('all', 'Live TV'),
        )
        .name;

    Widget techBadge(String text) {
      return Container(
        margin: const EdgeInsets.only(left: 6),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: Colors.white10,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: Colors.white38, width: 1),
        ),
        child: Text(
          text,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 10.5,
            fontWeight: FontWeight.bold,
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(32, 36, 32, 22),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: <Color>[
            Color(0xF2121417),
            Color(0xCC121417),
            Colors.transparent,
          ],
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Container(
            width: 64,
            height: 64,
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: const Color(0xFF1D2025),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.white12),
            ),
            child: _item.image.isNotEmpty
                ? Image.network(
                    _item.image,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const Icon(
                      Icons.live_tv,
                      color: Colors.white70,
                      size: 30,
                    ),
                  )
                : const Icon(Icons.live_tv, color: Colors.white70, size: 30),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  '${_idx + 1} • Groupe : $currentCatName',
                  style: const TextStyle(
                    color: Colors.white60,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        _item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 21,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    if (isFav) ...<Widget>[
                      const SizedBox(width: 8),
                      const Icon(Icons.star, color: Colors.amber, size: 18),
                    ],
                    if (res.isNotEmpty) techBadge(res),
                    if (vCodec.isNotEmpty) techBadge(vCodec),
                    if (aCodec.isNotEmpty)
                      techBadge(aLang.isNotEmpty ? '$aLang $aCodec' : aCodec),
                  ],
                ),
                if (nowProg != null) ...<Widget>[
                  const SizedBox(height: 8),
                  Row(
                    children: <Widget>[
                      Text(
                        '${_hm(nowProg.start)} - ${_hm(nowProg.end)}',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          nowProg.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (nextProg != null) ...<Widget>[
                        const SizedBox(width: 16),
                        Text(
                          '${_hm(nextProg.start)} - ${_hm(nextProg.end)}  ${nextProg.title}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 3,
                      backgroundColor: Colors.white24,
                      valueColor:
                          const AlwaysStoppedAnimation<Color>(Colors.white),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
                      
  

  // --- BARRE DE CONTRÔLE EN BAS ---
  Widget _buildBottomControls() {
    final isFav = app.store.isFav(_item);

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: <Color>[Color(0xF2070B14), Colors.transparent],
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (!_live)
            StreamBuilder<Duration>(
              stream: player.stream.position,
              builder: (_, snap) {
                final pos = snap.data ?? player.state.position;
                final dur = player.state.duration;
                final maxMs = dur.inMilliseconds > 0 ? dur.inMilliseconds.toDouble() : 1.0;
                final valMs = pos.inMilliseconds.clamp(0, maxMs.toInt()).toDouble();
                return Row(
                  children: <Widget>[
                    Text(_fmt(pos), style: const TextStyle(color: Colors.white70, fontSize: 12)),
                    Expanded(
                      child: Slider(
                        activeColor: _kNeon,
                        inactiveColor: Colors.white24,
                        value: valMs,
                        max: maxMs,
                        onChanged: (v) {
                          player.seek(Duration(milliseconds: v.toInt()));
                          _bumpControls();
                        },
                      ),
                    ),
                    Text(_fmt(dur), style: const TextStyle(color: Colors.white70, fontSize: 12)),
                  ],
                );
              },
            ),
          Row(
            children: <Widget>[
              if (_live) ...<Widget>[
                _osdButton(
                  icon: Icons.list,
                  label: 'Chaînes',
                  onPressed: () {
                    setState(() {
                      _show = false;
                      _chanList = true;
                    });
                  },
                ),
                const SizedBox(width: 8),
                _osdButton(
                  icon: isFav ? Icons.star : Icons.star_border,
                  label: isFav ? 'Favori' : 'Ajouter',
                  onPressed: () async {
                    await app.store.toggleFav(_item);
                    setState(() {});
                  },
                ),
              ],
              if (!_live) ...<Widget>[
                Expanded(
                  child: Text(
                    _title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                ),
                _osdButton(
                  icon: Icons.replay_10,
                  label: '-${_step}s',
                  onPressed: () => _seekBy(-_step),
                ),
              ] else
                const Spacer(),

              // Bouton Lecture / Pause central
              StreamBuilder<bool>(
                stream: player.stream.playing,
                builder: (_, snap) {
                  final playing = snap.data ?? player.state.playing;
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: IconButton.filled(
                      focusNode: _playFocus,
                      style: IconButton.styleFrom(
                        backgroundColor: _kNeon,
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.all(12),
                      ),
                      icon: Icon(playing ? Icons.pause : Icons.play_arrow, size: 26),
                      onPressed: () {
                        player.playOrPause();
                        _bumpControls();
                      },
                    ),
                  );
                },
              ),

              if (!_live) ...<Widget>[
                _osdButton(
                  icon: Icons.forward_10,
                  label: '+${_step}s',
                  onPressed: () => _seekBy(_step),
                ),
                const Spacer(),
              ] else
                const Spacer(),

              _osdButton(
                icon: Icons.subtitles,
                label: 'Audio & Qualité',
                onPressed: () {
                  setState(() {
                    _show = false;
                    _panel = true;
                  });
                },
              ),
              const SizedBox(width: 8),
              if (!kIsWeb)
                _osdButton(
                  icon: Icons.open_in_new,
                  label: 'Externe',
                  onPressed: () => _openExternalPlayer(),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _osdButton({
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
  }) {
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        foregroundColor: Colors.white,
        side: const BorderSide(color: Colors.white24),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ).copyWith(
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.focused)) return _kNeon;
          return Colors.black54;
        }),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.focused)) return Colors.black;
          return Colors.white;
        }),
      ),
      onPressed: () {
        _bumpControls();
        onPressed();
      },
      icon: Icon(icon, size: 18),
      label: Text(label, style: const TextStyle(fontSize: 13)),
    );
  }

  // --- TIROIR GAUCHE : LISTE COMPACTE (NUMÉRO + LOGO + NOM + EPG EN DESSOUS) ---
  Widget _buildChannelDrawer() {
    final filtered = _selectedCat == 'all'
        ? _allChannels
        : _allChannels.where((c) => c.cat == _selectedCat).toList();

    final currentCatName = _cats
        .firstWhere(
          (c) => c.id == _selectedCat,
          orElse: () => const Cat('all', 'Toutes les chaînes'),
        )
        .name;

    return Container(
      color: const Color(0xF50B0E14),
      child: SafeArea(
        child: Column(
          children: <Widget>[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
              decoration: const BoxDecoration(
                color: Color(0xFF121722),
                border: Border(bottom: BorderSide(color: Colors.white12)),
              ),
              child: Row(
                children: <Widget>[
                  IconButton(
                    focusNode: FocusNode(canRequestFocus: false),
                    
                    icon: const Icon(Icons.chevron_left, color: _kNeon),
                    onPressed: () => _shiftCategory(-1),
                  ),
                  Expanded(
                    child: Text(
                      currentCatName,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                  ),
                  IconButton(
                    focusNode: FocusNode(canRequestFocus: false),
                    
                    icon: const Icon(Icons.chevron_right, color: _kNeon),
                    onPressed: () => _shiftCategory(1),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: filtered.length,
                itemBuilder: (_, i) {
                  
               final ch = filtered[i];
            final realIdx = _allChannels.indexWhere((x) => x.id == ch.id);
            final selected = realIdx == _idx;
            _ensureRowEpg(ch);
            final prog = _epgNowProg[ch.id];
            final epgTitle = prog?.title ?? _epgNowTitles[ch.id] ?? '';
            double? progRatio;
            if (prog != null) {
              final total = prog.end.difference(prog.start).inSeconds;
              final elapsed = DateTime.now().difference(prog.start).inSeconds;
              if (total > 0) progRatio = (elapsed / total).clamp(0.0, 1.0);
            }

            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: Focus(
                autofocus: selected,
                onKeyEvent: (node, event) {
                  if (event is KeyDownEvent &&
                      (event.logicalKey == LogicalKeyboardKey.select ||
                          event.logicalKey == LogicalKeyboardKey.enter ||
                          event.logicalKey == LogicalKeyboardKey.numpadEnter ||
                          event.logicalKey == LogicalKeyboardKey.gameButtonA)) {
                    _jumpToIndex(realIdx);
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },
                child: Builder(
                  builder: (ctx) {
                    final focused = Focus.of(ctx).hasFocus;
                    return GestureDetector(
                      onTap: () => _jumpToIndex(realIdx),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: focused
                              ? Colors.white.withOpacity(0.22)
                              : (selected
                                  ? _kNeon.withOpacity(0.18)
                                  : Colors.transparent),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: focused
                                ? Colors.white
                                : (selected ? _kNeon : Colors.transparent),
                            width: focused ? 2.0 : 1.2,
                          ),
                        ),
                        child: Row(
                          children: <Widget>[
                            Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: Colors.white10,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              clipBehavior: Clip.antiAlias,
                              alignment: Alignment.center,
                              child: ch.image.isNotEmpty
                                  ? Image.network(
                                      ch.image,
                                      width: 34,
                                      height: 34,
                                      fit: BoxFit.contain,
                                      errorBuilder: (_, __, ___) => Icon(
                                        Icons.tv,
                                        color: focused
                                            ? Colors.white
                                            : Colors.white38,
                                        size: 20,
  Widget _buildChannelDrawer() {
    final filtered = _selectedCat == 'all'
        ? _allChannels
        : _allChannels.where((c) => c.cat == _selectedCat).toList();

    final currentCatName = _cats
        .firstWhere(
          (c) => c.id == _selectedCat,
          orElse: () => const Cat('all', 'Toutes les chaînes'),
        )
        .name;

    return Container(
      color: const Color(0xDC121417),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Container(
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 12),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: Colors.white12)),
              ),
              child: Row(
                children: <Widget>[
                  const Icon(Icons.folder_outlined,
                      color: Colors.white60, size: 16),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Groupe : $currentCatName',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontWeight: FontWeight.w600,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: filtered.length,
                itemBuilder: (_, i) {
                  final ch = filtered[i];
                  final realIdx = _allChannels.indexWhere((x) => x.id == ch.id);
                  final selected = realIdx == _idx;
                  _ensureRowEpg(ch);
                  final prog = _epgNowProg[ch.id];
                  final epgTitle = prog?.title ?? _epgNowTitles[ch.id] ?? '';
                  double progRatio = 0.0;
                  if (prog != null) {
                    final total = prog.end.difference(prog.start).inSeconds;
                    final elapsed =
                        DateTime.now().difference(prog.start).inSeconds;
                    if (total > 0) progRatio = (elapsed / total).clamp(0.0, 1.0);
                  }

                  return Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    child: Focus(
                      autofocus: selected,
                      onKeyEvent: (node, event) {
                        if (event is KeyDownEvent &&
                            (event.logicalKey == LogicalKeyboardKey.select ||
                                event.logicalKey == LogicalKeyboardKey.enter ||
                                event.logicalKey ==
                                    LogicalKeyboardKey.numpadEnter ||
                                event.logicalKey ==
                                    LogicalKeyboardKey.gameButtonA)) {
                          _jumpToIndex(realIdx);
                          return KeyEventResult.handled;
                        }
                        return KeyEventResult.ignored;
                      },
                      child: Builder(
                        builder: (ctx) {
                          final focused = Focus.of(ctx).hasFocus;
                          return GestureDetector(
                            onTap: () => _jumpToIndex(realIdx),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 9),
                              decoration: BoxDecoration(
                                color: focused
                                    ? Colors.white.withOpacity(0.12)
                                    : (selected
                                        ? Colors.white.withOpacity(0.06)
                                        : Colors.transparent),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: focused
                                      ? Colors.white
                                      : Colors.transparent,
                                  width: 1.5,
                                ),
                              ),
                              child: Row(
                                children: <Widget>[
                                  SizedBox(
                                    width: 34,
                                    child: Text(
                                      '${realIdx + 1}',
                                      style: TextStyle(
                                        color: focused || selected
                                            ? Colors.white
                                            : Colors.white60,
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  SizedBox(
                                    width: 36,
                                    height: 28,
                                    child: ch.image.isNotEmpty
                                        ? Image.network(
                                            ch.image,
                                            fit: BoxFit.contain,
                                            errorBuilder: (_, __, ___) =>
                                                const Icon(Icons.tv,
                                                    color: Colors.white38,
                                                    size: 20),
                                          )
                                        : const Icon(Icons.tv,
                                            color: Colors.white38, size: 20),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: <Widget>[
                                        Text(
                                          ch.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontWeight: focused || selected
                                                ? FontWeight.bold
                                                : FontWeight.w500,
                                            fontSize: 14,
                                          ),
                                        ),
                                        if (epgTitle.isNotEmpty) ...<Widget>[
                                          const SizedBox(height: 4),
                                          Row(
                                            children: <Widget>[
                                              SizedBox(
                                                width: 36,
                                                child: ClipRRect(
                                                  borderRadius:
                                                      BorderRadius.circular(2),
                                                  child:
                                                      LinearProgressIndicator(
                                                    value: progRatio,
                                                    minHeight: 2.5,
                                                    backgroundColor:
                                                        Colors.white24,
                                                    valueColor:
                                                        const AlwaysStoppedAnimation<
                                                                Color>(
                                                            Colors.white),
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Expanded(
                                                child: Text(
                                                  epgTitle,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    color: Colors.white60,
                                                    fontSize: 11.5,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    
                  
                                      
                                                                      
                                
                                
                              
                            
                          
                        
                      
                    
                  

                          
                        
                      
                    
                  
                
              
            
          
        
      
    
  

  // --- PANNEAU DROIT : AUDIO, SOUS-TITRES, QUALITÉ & FORMAT ---
      Widget _buildFoldersColumn() {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xEC0E1013),
        border: Border(right: BorderSide(color: Colors.white12)),
      ),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
              child: Row(
                children: <Widget>[
                  const Icon(Icons.playlist_play,
                      color: Colors.white70, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      app.profile.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: Colors.white12),
            Expanded(
              child: ListView.builder(
                itemCount: _cats.length,
                itemBuilder: (context, i) {
                  final cat = _cats[i];
                  final selected = cat.id == _selectedCat;
                  return Focus(
                    autofocus: selected,
                    child: Builder(
                      builder: (ctx) {
                        final hasFocus = Focus.of(ctx).hasFocus;
                        return InkWell(
                          onTap: () {
                            setState(() {
                              _selectedCat = cat.id;
                              _focusFolders = false;
                            });
                          },
                          child: Container(
                            margin: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 2),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: hasFocus
                                  ? Colors.white.withOpacity(0.12)
                                  : (selected
                                      ? Colors.white.withOpacity(0.06)
                                      : Colors.transparent),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: hasFocus
                                    ? Colors.white
                                    : Colors.transparent,
                                width: 1.5,
                              ),
                            ),
                            child: Text(
                              cat.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: hasFocus || selected
                                    ? Colors.white
                                    : Colors.white70,
                                fontWeight: hasFocus || selected
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                                fontSize: 13.5,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
      }
                

  Widget _buildTracksPanel() {
    final audios = player.state.tracks.audio
        .where((t) => t.id != 'auto' && t.id != 'no')
        .toList();
    final subs = player.state.tracks.subtitle
        .where((t) => t.id != 'auto')
        .toList();
    final curAudio = player.state.track.audio.id;
    final curSub = player.state.track.subtitle.id;
    final res = _activeResLabel;

    Widget sectionTitle(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
          child: Text(
            t.toUpperCase(),
            style: const TextStyle(
              color: Colors.white54,
              fontSize: 11,
              fontWeight: FontWeight.bold,
              letterSpacing: 1,
            ),
          ),
        );
    Widget radioRow(String label, bool selected, VoidCallback onTap,
        {bool autofocus = false}) {
      return Focus(
        autofocus: autofocus,
        child: Builder(
          builder: (ctx) {
            final hasFocus = Focus.of(ctx).hasFocus;
            return InkWell(
              onTap: onTap,
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: hasFocus ? _kNeon.withOpacity(0.25) : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: hasFocus ? _kNeon : Colors.transparent,
                    width: 1.5,
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        label,
                        style: TextStyle(
                          color: hasFocus || selected ? _kNeon : Colors.white,
                          fontWeight: hasFocus || selected ? FontWeight.bold : FontWeight.normal,
                          fontSize: 14,
                        ),
                      ),
                    ),
                    if (selected)
                      const Icon(Icons.check, color: _kNeon, size: 18),
                  ],
                ),
              ),
            );
          },
        ),
      );
    }
    

    return Container(
      color: const Color(0xF5111726),
      child: SafeArea(
        child: ListView(
          children: <Widget>[
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Text(
                'Audio et sous-titres',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),

            sectionTitle(_live ? 'Direct TV' : 'Lecture'),
            ListTile(
              autofocus: true,
              dense: true,
              leading: const Icon(Icons.pause_circle_outline, color: Colors.white70),
              title: const Text('Mettre en pause / Reprendre',
                  style: TextStyle(color: Colors.white, fontSize: 14)),
              onTap: () {
                player.playOrPause();
                setState(() => _panel = false);
              },
            ),
            if (!kIsWeb)
              ListTile(
                dense: true,
                leading: const Icon(Icons.open_in_new, color: _kNeon),
                title: const Text('Ouvrir dans VLC / MX Player',
                    style: TextStyle(color: _kNeon, fontSize: 14)),
                onTap: () {
                  setState(() => _panel = false);
                  _openExternalPlayer();
                },
              ),

            sectionTitle('Sous-titres'),
            radioRow('Désactivé', curSub == 'no', () {
              player.setSubtitleTrack(SubtitleTrack.no());
              setState(() {});
            }),
            for (final s in subs)
              if (s.id != 'no')
                radioRow(_trackName(s.id, s.title, s.language), curSub == s.id, () {
                  player.setSubtitleTrack(s);
                  setState(() {});
                }),

            sectionTitle('Audio'),
            if (audios.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Text('Piste par défaut',
                    style: TextStyle(color: Colors.white70, fontSize: 13)),
              )
            else
              for (final a in audios)
                radioRow(_trackName(a.id, a.title, a.language), curAudio == a.id, () {
                  player.setAudioTrack(a);
                  setState(() {});
                }),

            sectionTitle('Qualité'),
            radioRow(
              res.isNotEmpty ? 'Auto (now $res)' : 'Auto',
              _q == 'auto',
              () => _setQuality('auto'),
            ),
            for (final v in _variants)
              radioRow(_vLabel(v), _q == v.id, () => _setQuality(v.id)),

            sectionTitle('Format de l\'image'),
            for (int i = 0; i < _fitNames.length; i++)
              radioRow(_fitNames[i], _fit == i, () => _setFit(i)),

            if (!_live) ...<Widget>[
              sectionTitle('Vitesse'),
              ListTile(
                dense: true,
                title: Text('Vitesse : ${_rate}x',
                    style: const TextStyle(color: Colors.white, fontSize: 14)),
                onTap: _cycleRate,
              ),
            ],
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }
}


