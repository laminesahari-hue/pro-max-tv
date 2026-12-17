import 'dart:async';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'dart:io' show Platform;
import 'package:android_intent_plus/android_intent.dart';
import 'package:better_player_plus/better_player_plus.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/models.dart';
import '../core/scope.dart';
import '../data/catalog_repository.dart';
import 'settings_screen.dart';

const _kNeon = Color(0xFF2D6BFF);


String _fmt(Duration d) {
  String t(int n) => n.toString().padLeft(2, '0');
  return d.inHours > 0
      ? '${d.inHours}:${t(d.inMinutes % 60)}:${t(d.inSeconds % 60)}'
      : '${t(d.inMinutes)}:${t(d.inSeconds % 60)}';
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
  static const _fits = [BoxFit.contain, BoxFit.cover, BoxFit.fill];
  static const _fitNames = ['Ajuster', 'Zoom', 'Étirer'];
  static final List<_PlayerScreenState> _activePlayers = [];
  static bool _channelBound = false;
  
  late AppScope app;
  bool _inited = false;
  BetterPlayerController? _controller;

  final _focus = FocusNode();
  Timer? _hide, _save, _retryTimer, _zapDebounce, _stallTimer;
    Timer? _numTimer;
  String _numBuf = '';
  int? _lastIdx;
  DateTime? _lastOkTap;
  

  late List<Item> _allChannels;
  List<Cat> _cats = [];
  String _selectedCat = 'all';
  List<Programme> _progs = [];

  late int _idx;
  late int _fit;
  int _gen = 0;
  bool _show = true;
  bool _showDrawerCats = false;
  bool _showDrawerMenu = false;
    DateTime? _lastDrawerTap;
  
  final Map<String, Programme?> _drawerEpg = {};
  
  bool _chanList = false;
  bool _buffering = true;
  String? _error;
  int _retries = 0;
  bool _autoQuality = true;

  bool get _live => widget.channels != null;
  Item get _item => _live ? _allChannels[_idx] : widget.item!;
  String get _title => _live ? _item.name : widget.title;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

        if (_inited) return;
    _inited = true;
    HardwareKeyboard.instance.addHandler(_onGlobalKey);
       WakelockPlus.enable();
    
    
    
    
    app = AppScope.of(context);
    _allChannels = _live ? List<Item>.of(widget.channels!) : [];
    _idx = widget.index;
    _fit = app.store.get<int>('fit', 0).clamp(0, 2);

    SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

    _save = Timer.periodic(const Duration(seconds: 10), (_) => _saveProgress());
    if (_live) _loadFolders();
    _openCurrent();
  }

  Future<void> _loadFolders() async {
    try {
      final c = await app.repo.categories(Kind.live);
      final all = await app.repo.items(Kind.live);
      if (!mounted) return;
      final cur = _item;
      setState(() {
        _cats = [const Cat('all', 'Toutes les chaînes'), ...c];
        if (all.isNotEmpty) {
          _allChannels = all;
          final found = all.indexWhere((x) => x.id == cur.id);
          if (found >= 0) _idx = found;
        }
        if (_item.cat.isNotEmpty) _selectedCat = _item.cat;
      });
    } catch (_) {}
  }
  String _baseChannelName(String name) {
    var s = name.toUpperCase();
    s = s.replaceAll(RegExp(r'\b(AR|FR|EN|UK|US|UHD|4K|FHD|HD|SD|LOW|HEVC|H265|NM|VIP|BACKUP|POST)\b'), ' ');
    s = s.replaceAll(RegExp(r'\b0+(\d+)\b'), r'$1');
    s = s.replaceAll(RegExp(r'[^A-Z0-9]'), '');
    return s;
  }

  String _qualityLabel(String name) {
    final u = name.toUpperCase();
    if (u.contains('UHD') || u.contains('4K') || RegExp(r'\b0[1-9]\b').hasMatch(u)) return 'UHD / 4K';
    if (u.contains('FHD')) return 'FHD';
    if (u.contains('LOW') || u.contains('POST') || name.contains('ضعيف')) return 'Low';
    if (u.contains('SD')) return 'SD';
    return 'HD';
  }

  Map<String, int> _findQualityVariants() {
    if (!_live || _allChannels.isEmpty) return {};
    final base = _baseChannelName(_item.name);
    if (base.isEmpty) return {};

    final variants = <String, int>{};
    for (int i = 0; i < _allChannels.length; i++) {
      final ch = _allChannels[i];
      if (_baseChannelName(ch.name) == base) {
        final q = _qualityLabel(ch.name);
        variants.putIfAbsent(q, () => i);
      }
    }
    const order = ['Low', 'SD', 'HD', 'FHD', 'UHD / 4K'];
    final sorted = <String, int>{};
    for (final key in order) {
      if (variants.containsKey(key)) sorted[key] = variants[key]!;
    }
    return sorted;
  }

  void _downgradeQualityIfPossible() {
    final variants = _findQualityVariants();
    if (variants.length <= 1) return;
    final keys = variants.keys.toList();
    final curQ = _qualityLabel(_item.name);
    final pos = keys.indexOf(curQ);
    if (pos > 0) {
      final lowerIdx = variants[keys[pos - 1]]!;
      if (lowerIdx != _idx && mounted) {
        setState(() => _idx = lowerIdx);
        _openCurrent();
      }
    }
  }
  
  Future<void> _openCurrent() async {
    final st = app.store;
    final gen = ++_gen;
    String streamUrl;
    Duration? start;

    setState(() {
      _error = null;
      _buffering = true;
    });

    if (_live) {
      final ch = _item;
      try {
        streamUrl = await app.api.liveStream(
          ch,
          ext: st.get<String>('live_ext', 'm3u8'),
        );
      } catch (e) {
        if (mounted && gen == _gen) setState(() => _error = '$e');
        return;
      }
      if (!mounted || gen != _gen) return;
      unawaited(st.saveHistory(ch, streamUrl, ch.name, 0, 0));
      unawaited(_loadEpg(ch));
    } else {
      streamUrl = widget.url!;
      if (st.get<bool>('resume', true)) {
        final e = st.entryFor(_item);
        if (e != null &&
            e.url == streamUrl &&
            e.pos > 15000 &&
            e.dur - e.pos > 30000) {
          start = Duration(milliseconds: e.pos);
        }
      }
    }

    if (!mounted || gen != _gen) return;

    if (st.get<String>('default_player', 'internal') == 'external') {
      await _openExternalPlayer(streamUrl);
      if (mounted && Navigator.of(context).canPop()) Navigator.of(context).pop();
      return;
    }
    final old = _controller;
    _controller = null;
    old?.dispose();

    final cleanUrl = streamUrl.trim();
    final isHls = cleanUrl.toLowerCase().contains('.m3u8');
    

        final dataSource = BetterPlayerDataSource(
      BetterPlayerDataSourceType.network,
      cleanUrl,
      liveStream: _live,
      videoFormat: _live ? BetterPlayerVideoFormat.hls : null,
      bufferingConfiguration: const BetterPlayerBufferingConfiguration(
        minBufferMs: 8000,
        maxBufferMs: 30000,
        bufferForPlaybackMs: 1500,
        bufferForPlaybackAfterRebufferMs: 3000,
      ),
      headers: const {
        'User-Agent': 'VLC/3.0.18 LibVLC/3.0.18',
        'Connection': 'keep-alive',
      },
    );

    final ctrl = BetterPlayerController(
      BetterPlayerConfiguration(
        autoPlay: true,
        fit: _fits[_fit],
        allowedScreenSleep: false,
        handleLifecycle: true,
        
        controlsConfiguration: const BetterPlayerControlsConfiguration(
          showControls: false,
          enableSkips: false,
          enableFullscreen: false,
          enablePip: false,
          enablePlayPause: false,
          enableMute: false,
          enableProgressText: false,
          enableProgressBar: false,
        ),
        
        eventListener: (event) {
          if (!mounted || gen != _gen) return;
          final type = event.betterPlayerEventType;
          if ((type == BetterPlayerEventType.exception ||
                  type == BetterPlayerEventType.finished) &&
              _error == null) {
            _stallTimer?.cancel();
            _handlePlayerError('Erreur de lecture du flux');
          } else if (type == BetterPlayerEventType.bufferingStart) {
            setState(() => _buffering = true);
            _stallTimer?.cancel();
            if (_live) {
              _stallTimer = Timer(const Duration(seconds: 6), () {
                if (mounted && gen == _gen && _buffering) {
                  if (_autoQuality && _findQualityVariants().length > 1) {
                    _downgradeQualityIfPossible();
                  } else {
                    _openCurrent();
                  }
                }
              });
            }
          } else if (type == BetterPlayerEventType.bufferingEnd ||
              type == BetterPlayerEventType.play ||
              type == BetterPlayerEventType.initialized) {
            _stallTimer?.cancel();
            _retries = 0;
            setState(() => _buffering = false);
            _focus.requestFocus();
            if (_live && !(_controller?.isPlaying() ?? true)) {
              _controller?.play();
            }
          } else if (type == BetterPlayerEventType.pause && _live) {
            Future.delayed(const Duration(milliseconds: 500), () {
              if (mounted && gen == _gen && _live) {
                _controller?.play();
              }
            });
          }
        },
      ),
      betterPlayerDataSource: dataSource,
    );

    setState(() => _controller = ctrl);
    _bumpControls();
  }

  void _handlePlayerError(String msg) {
    if (_live && _retries < 20 && app.store.get<bool>('auto_reconnect', true)) {
      _retries++;
      _retryTimer?.cancel();
      _retryTimer = Timer(const Duration(seconds: 2), () {
        if (mounted) _openCurrent();
      });
    } else {
      setState(() {
        _buffering = false;
        _error = msg;
      });
    }
  }


  Future<void> _loadEpg(Item ch) async {
    try {
      final l = await app.epg.forChannel(ch, limit: 2);
      if (mounted && ch.id == _item.id) setState(() => _progs = l);
    } catch (_) {}
  }

  void _saveProgress() {
    if (_live || _controller == null) return;
    final vp = _controller!.videoPlayerController;
    if (vp == null || !vp.value.initialized) return;
    
    final pos = vp.value.position.inMilliseconds;
    final dur = vp.value.duration?.inMilliseconds ?? 0;
    if (dur > 0 && pos > 0) {
      app.store.saveHistory(_item, widget.url!, widget.title, pos, dur);
    }
  }

  Future<void> _openExternalPlayer([String? forcedUrl]) async {
    if (kIsWeb || !Platform.isAndroid) return;
    final url = forcedUrl ??
        (_live ? await app.api.liveStream(_item, ext: 'm3u8') : widget.url);
    if (url == null || url.isEmpty) return;
    await _controller?.pause();
    await AndroidIntent(
      action: 'action_view',
      data: url,
      type: 'video/*',
    ).launch();
  }

  void _zap(int delta) {
    if (!_live || _allChannels.isEmpty) return;
    setState(() {
      _lastIdx = _idx;
      _idx = (_idx + delta + _allChannels.length) % _allChannels.length;
      _show = true;
    });
    _bumpControls();
    _zapDebounce?.cancel();
    _zapDebounce = Timer(const Duration(milliseconds: 500), _openCurrent);
  }

    void _bumpControls() {
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 5), () {
      if (mounted && !_chanList) {
        setState(() => _show = false);
        _focus.requestFocus();
      }
    });
    }
  
      void _runRemoteAction(String action) {
    final st = app.store;
    switch (action) {
      case 'show_info':
        setState(() => _show = true);
        _bumpControls();
        break;
      case 'info_then_epg':
        final now = DateTime.now();
        if (_show &&
            _lastOkTap != null &&
            now.difference(_lastOkTap!) < const Duration(seconds: 3)) {
          setState(() {
            _chanList = true;
            _show = false;
          });
        } else {
          _lastOkTap = now;
          setState(() => _show = true);
          _bumpControls();
        }
        break;
      case 'channel_list':
      case 'channel_list_then_folders':
      case 'folder_list':
        if (_live) {
          setState(() {
            _chanList = true;
            _show = false;
          });
        }
        break;
      case 'last_channel':
        if (_live && _lastIdx != null && _lastIdx! < _allChannels.length) {
          final prev = _idx;
          setState(() => _idx = _lastIdx!);
          _lastIdx = prev;
          _openCurrent();
        }
        break;
      case 'channel_up':
        if (_live) _zap(1);
        break;
      case 'channel_down':
        if (_live) _zap(-1);
        break;
      case 'toggle_controls':
        setState(() => _show = !_show);
        if (_show) _bumpControls();
        break;
      case 'play_pause':
        if (_controller != null) {
          final playing = _controller!.isPlaying() ?? false;
          playing ? _controller!.pause() : _controller!.play();
          setState(() => _show = true);
          _bumpControls();
        }
        break;
      case 'seek_back':
      case 'seek_forward':
        if (!_live && _controller != null) {
          final vp = _controller!.videoPlayerController;
          if (vp != null && vp.value.initialized) {
            final step = st.get<int>('seek_step', 10) * 1000;
            final delta = action == 'seek_forward' ? step : -step;
            final target = (vp.value.position.inMilliseconds + delta)
                .clamp(0, vp.value.duration?.inMilliseconds ?? 0);
            _controller!.seekTo(Duration(milliseconds: target));
            setState(() => _show = true);
            _bumpControls();
          }
        }
        break;
      case 'aspect_ratio':
        setState(() => _fit = (_fit + 1) % _fits.length);
        st.set('fit', _fit);
        _controller?.setOverriddenFit(_fits[_fit]);
        setState(() => _show = true);
        _bumpControls();
        break;
      case 'exit_player':
        Navigator.of(context).maybePop();
        break;
    }
  }

  void _onDigit(String digit) {
    if (!_live || _allChannels.isEmpty) return;
    _numTimer?.cancel();
    setState(() {
      if (_numBuf.length >= 4) _numBuf = '';
      _numBuf += digit;
      _show = true;
    });
    _numTimer = Timer(const Duration(milliseconds: 1400), () {
      final n = int.tryParse(_numBuf);
      setState(() => _numBuf = '');
      if (n != null && n >= 1 && n <= _allChannels.length) {
        _lastIdx = _idx;
        setState(() => _idx = n - 1);
        _openCurrent();
      }
    });
  }

    bool _onGlobalKey(KeyEvent event) {
    if (!mounted) return false;
    if (ModalRoute.of(context)?.isCurrent != true) return false;
    return _onKey(_focus, event) == KeyEventResult.handled;
      
    }
    KeyEventResult _onKey(FocusNode node, KeyEvent event) {
      
        if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
        }
    
    final k = event.logicalKey;
    final st = app.store;

     
        if (_chanList) {
      if (k == LogicalKeyboardKey.arrowLeft) {
        final now = DateTime.now();
        if (_lastDrawerTap != null &&
            now.difference(_lastDrawerTap!) < const Duration(milliseconds: 250)) {
          return KeyEventResult.handled;
        }
        _lastDrawerTap = now;
        if (!_showDrawerCats) {
          setState(() => _showDrawerCats = true);
          return KeyEventResult.handled;
        } else if (!_showDrawerMenu) {
          setState(() => _showDrawerMenu = true);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
        
      }
      if (k == LogicalKeyboardKey.arrowRight) {
        final now = DateTime.now();
        if (_lastDrawerTap != null &&
            now.difference(_lastDrawerTap!) < const Duration(milliseconds: 250)) {
          return KeyEventResult.handled;
        }
        _lastDrawerTap = now;
        if (_showDrawerMenu) {
          setState(() => _showDrawerMenu = false);
          return KeyEventResult.handled;
        } else if (_showDrawerCats) {
          setState(() => _showDrawerCats = false);
          return KeyEventResult.handled;
        }
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
        }
      
       
           
       

   
     
    
  

    final digits = <LogicalKeyboardKey, String>{
      LogicalKeyboardKey.digit0: '0', LogicalKeyboardKey.numpad0: '0',
      LogicalKeyboardKey.digit1: '1', LogicalKeyboardKey.numpad1: '1',
      LogicalKeyboardKey.digit2: '2', LogicalKeyboardKey.numpad2: '2',
      LogicalKeyboardKey.digit3: '3', LogicalKeyboardKey.numpad3: '3',
      LogicalKeyboardKey.digit4: '4', LogicalKeyboardKey.numpad4: '4',
      LogicalKeyboardKey.digit5: '5', LogicalKeyboardKey.numpad5: '5',
      LogicalKeyboardKey.digit6: '6', LogicalKeyboardKey.numpad6: '6',
      LogicalKeyboardKey.digit7: '7', LogicalKeyboardKey.numpad7: '7',
      LogicalKeyboardKey.digit8: '8', LogicalKeyboardKey.numpad8: '8',
      LogicalKeyboardKey.digit9: '9', LogicalKeyboardKey.numpad9: '9',
    };
    if (digits.containsKey(k)) {
      _onDigit(digits[k]!);
      return KeyEventResult.handled;
    }

    if (k == LogicalKeyboardKey.channelUp) {
      _runRemoteAction(st.get<String>('rc_ch_up', 'channel_up'));
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.channelDown) {
      _runRemoteAction(st.get<String>('rc_ch_down', 'channel_down'));
      return KeyEventResult.handled;
    }
            if (_show) {
      if (k == LogicalKeyboardKey.arrowLeft ||
          k == LogicalKeyboardKey.arrowRight ||
          k == LogicalKeyboardKey.select ||
          k == LogicalKeyboardKey.enter ||
          k == LogicalKeyboardKey.numpadEnter ||
          k == LogicalKeyboardKey.gameButtonA) {
        _bumpControls();
                        final pf = FocusManager.instance.primaryFocus;
        if (pf != null && pf != _focus) {
          if (k == LogicalKeyboardKey.arrowRight) {
            pf.focusInDirection(TraversalDirection.right);
            return KeyEventResult.handled;
          }
          if (k == LogicalKeyboardKey.arrowLeft) {
            pf.focusInDirection(TraversalDirection.left);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        }
        _focus.nextFocus();
        return KeyEventResult.handled;
        
        
      }
      if (k == LogicalKeyboardKey.arrowUp && _live) {
        setState(() {
          _show = false;
          _chanList = true;
          _showDrawerCats = false;
        });
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.arrowDown) {
        setState(() => _show = false);
        return KeyEventResult.handled;
      }
            }
    
    
    if (k == LogicalKeyboardKey.arrowUp) {
      _runRemoteAction('channel_up');
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowDown) {
      _runRemoteAction('channel_down');
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowLeft) {
      if (_live) {
        setState(() {
          _show = false;
          _chanList = true;
          _showDrawerCats = false;
        });
      } else {
        _runRemoteAction('seek_back');
      }
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowRight) {
      _runRemoteAction(_live ? 'last_channel' : 'seek_forward');
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.select ||
        k == LogicalKeyboardKey.enter ||
        k == LogicalKeyboardKey.numpadEnter ||
        k == LogicalKeyboardKey.gameButtonA) {
      setState(() => _show = true);
      _bumpControls();
      return KeyEventResult.handled;
    }
    
    if (k == LogicalKeyboardKey.mediaPlayPause) {
      _runRemoteAction('play_pause');
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.contextMenu || k == LogicalKeyboardKey.info) {
      _runRemoteAction(st.get<String>('rc_menu', 'toggle_controls'));
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }
    void _handleNativeKey(String key) {
    if (key == 'back') {
            if (_chanList) {
        setState(() {
          if (_showDrawerMenu) {
            _showDrawerMenu = false;
          } else if (_showDrawerCats) {
            _showDrawerCats = false;
          } else {
            _chanList = false;
          }
        });
            
      
      } else if (_show) {
        setState(() => _show = false);
      }
      return;
    }

    if (_chanList) {
      if (key == 'left') {
        final now = DateTime.now();
        if (_lastDrawerTap != null &&
            now.difference(_lastDrawerTap!) < const Duration(milliseconds: 250)) {
          return;
        }
        _lastDrawerTap = now;
        if (!_showDrawerCats) {
          setState(() => _showDrawerCats = true);
        } else if (!_showDrawerMenu) {
          setState(() => _showDrawerMenu = true);
        }
      } else if (key == 'right') {
        final now = DateTime.now();
        if (_lastDrawerTap != null &&
            now.difference(_lastDrawerTap!) < const Duration(milliseconds: 250)) {
          return;
        }
        _lastDrawerTap = now;
        if (_showDrawerMenu) {
          setState(() => _showDrawerMenu = false);
        } else if (_showDrawerCats) {
          setState(() => _showDrawerCats = false);
        }
      }
      return;
    }
  
 
    if (_show) {
      _bumpControls();
      if (key == 'up' && _live) {
        setState(() {
          _show = false;
          _chanList = true;
          _showDrawerCats = false;
        });
      } else if (key == 'down') {
        setState(() => _show = false);
      }
      return;
    }

    switch (key) {
      case 'up':
        _runRemoteAction('channel_up');
        break;
      case 'down':
        _runRemoteAction('channel_down');
        break;
      case 'left':
        if (_live) {
          setState(() {
            _show = false;
            _chanList = true;
            _showDrawerCats = false;
          });
        } else {
          _runRemoteAction('seek_back');
        }
        break;
      case 'right':
        _runRemoteAction(_live ? 'last_channel' : 'seek_forward');
        break;
      case 'ok':
        setState(() => _show = true);
        _bumpControls();
        break;
    }
    }
  
  

  @override
  void dispose() {
    _saveProgress();
    _hide?.cancel();
    _save?.cancel();
    _retryTimer?.cancel();
    _zapDebounce?.cancel();
    _numTimer?.cancel();
    _stallTimer?.cancel();
    _controller?.dispose();
    _focus.dispose();
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _activePlayers.remove(this);  
    HardwareKeyboard.instance.removeHandler(_onGlobalKey);
    WakelockPlus.disable();
    
    super.dispose();
    
    
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = _controller;
        if (!_show && !_chanList) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_show && !_chanList && !_focus.hasFocus) {
          _focus.requestFocus();
        }
      });
        }
    
    return Focus(
      focusNode: _focus,
      autofocus: true,
         onKeyEvent: _onKey,
      
      
            child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) {
          if (didPop) return;
          if (_chanList) {
            setState(() {
              if (_showDrawerCats) {
                _showDrawerCats = false;
              } else {
                _chanList = false;
              }
            });
            return;
          }
          if (_show) {
            setState(() => _show = false);
            return;
          }
          Navigator.of(context).pop();
        },
        child: Scaffold(

        backgroundColor: Colors.black,
        body: GestureDetector(
          onTap: () {
            setState(() {
              if (_chanList) {
                _chanList = false;
              } else {
                _show = !_show;
                if (_show) _bumpControls();
              }
            });
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (ctrl != null) BetterPlayer(controller: ctrl),
              
              
              
              if (_buffering && _error == null)
                const Center(
                  child: CircularProgressIndicator(color: _kNeon),
                ),
              if (_error != null)
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.error_outline, color: _kNeon, size: 48),
                      const SizedBox(height: 12),
                      Text(
                        'Flux indisponible\n$_error',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white70),
                      ),
                      const SizedBox(height: 16),
                      ElevatedButton(
                        onPressed: _openCurrent,
                        child: const Text('Réessayer'),
                      ),
                    ],
                  ),
                ),
                                                if (_show && !_chanList) _buildOverlay(ctrl != null),
          if (_chanList && _live) _buildChannelDrawer(),
              
              
              
            ],
          ),
        ),
      ),
              ),
    );
  }
  
    String _hm(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
     void _openQualityDialog() {
    final variants = _findQualityVariants();
    if (variants.length <= 1) return;
    _hide?.cancel();
    showDialog(
      context: context,
      builder: (ctx) => SimpleDialog(
        backgroundColor: const Color(0xFF10141D),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: Colors.white12),
        ),
        title: const Text(
          'Qualité vidéo',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
        ),
        children: [
          for (final entry in variants.entries)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
              child: InkWell(
                autofocus: entry.value == _idx,
                borderRadius: BorderRadius.circular(8),
                onTap: () {
                  Navigator.pop(ctx);
                  if (entry.value != _idx) {
                    setState(() {
                      _autoQuality = false;
                      _idx = entry.value;
                    });
                    _openCurrent();
                  }
                },
                child: Builder(
                  builder: (bCtx) {
                    final foc = Focus.of(bCtx).hasFocus;
                    final sel = entry.value == _idx;
                    return Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: foc
                            ? _kNeon
                            : sel
                                ? Colors.white10
                                : Colors.transparent,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: foc ? Colors.white : Colors.transparent,
                          width: 1.5,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            sel
                                ? Icons.radio_button_checked
                                : Icons.radio_button_off,
                            color: Colors.white,
                            size: 18,
                          ),
                          const SizedBox(width: 12),
                          Text(
                            entry.key,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
        ],
      ),
    ).then((_) {
      if (mounted) _bumpControls();
    });
     }
    Widget _pillBtn({
    bool autofocus = false,
    required IconData icon,
    required Color iconColor,
    required String label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      autofocus: autofocus,
      onFocusChange: (f) {
        if (f) _bumpControls();
      },
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Builder(
        builder: (ctx) {
          final foc = Focus.of(ctx).hasFocus;
          return AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: foc
                  ? const Color(0xFF2563EB)
                  : const Color(0x2694A3B8),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: foc ? Colors.white : const Color(0x66CBD5E1),
                width: foc ? 1.8 : 1,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: foc ? Colors.white : iconColor, size: 17),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  
     Widget _buildOverlay(bool ready) {
    final ctrl = _controller;
    final vp = ctrl?.videoPlayerController;
    final isPlaying = ctrl?.isPlaying() ?? false;
    final recents = _live ? app.store.recentLive() : const <Item>[];
    final curProg = (_live && _progs.isNotEmpty) ? _progs.first : null;
    double progRatio = 0.0;
    if (curProg != null) {
      final total = curProg.end.difference(curProg.start).inSeconds;
      final elapsed = DateTime.now().difference(curProg.start).inSeconds;
      if (total > 0) progRatio = (elapsed / total).clamp(0.0, 1.0);
    }

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: [0.0, 0.25, 0.55, 1.0],
          colors: [
            Color(0xD905070C),
            Colors.transparent,
            Color(0x8805070C),
            Color(0xF505070C),
          ],
        ),
      ),
      padding: const EdgeInsets.fromLTRB(28, 18, 28, 22),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Barre supérieure
          Row(
            children: [
              IconButton(
                icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
              const SizedBox(width: 8),
              if (_numBuf.isNotEmpty)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  decoration: BoxDecoration(
                    color: _kNeon,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'CH $_numBuf',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              const Spacer(),
              if (_live)
                TextButton.icon(
                  onPressed: () => setState(() {
                    _chanList = true;
                    _show = false;
                  }),
                  icon: const Icon(Icons.list_rounded, color: Colors.white),
                  label: const Text(
                    'Chaînes',
                    style: TextStyle(color: Colors.white),
                  ),
                ),
              if (_live && _findQualityVariants().length > 1)
                TextButton.icon(
                  onPressed: () {
                    final variants = _findQualityVariants();
                    _hide?.cancel();
                    showDialog(
                      context: context,
                      builder: (ctx) => SimpleDialog(
                        backgroundColor: const Color(0xFF131826),
                        title: const Text('Qualité vidéo',
                            style: TextStyle(color: Colors.white)),
                        children: [
                          ListTile(
                            leading: Icon(
                              _autoQuality
                                  ? Icons.radio_button_checked
                                  : Icons.radio_button_off,
                              color: _kNeon,
                            ),
                            title: Text(
                              'Auto (${_qualityLabel(_item.name)})',
                              style: const TextStyle(color: Colors.white),
                            ),
                            onTap: () {
                              setState(() => _autoQuality = true);
                              Navigator.pop(ctx);
                              _bumpControls();
                            },
                          ),
                          for (final entry in variants.entries)
                            ListTile(
                              leading: Icon(
                                (!_autoQuality && entry.value == _idx)
                                    ? Icons.radio_button_checked
                                    : Icons.radio_button_off,
                                color: _kNeon,
                              ),
                              title: Text(
                                entry.key,
                                style: const TextStyle(color: Colors.white),
                              ),
                              onTap: () {
                                Navigator.pop(ctx);
                                setState(() {
                                  _autoQuality = false;
                                  _idx = entry.value;
                                });
                                _openCurrent();
                              },
                            ),
                        ],
                      ),
                    );
                  },
                  icon: const Icon(Icons.hd_outlined, color: Colors.white),
                  label: Text(
                    _autoQuality
                        ? 'Auto (${_qualityLabel(_item.name)})'
                        : _qualityLabel(_item.name),
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
              TextButton.icon(
                onPressed: () {
                  setState(() => _fit = (_fit + 1) % _fits.length);
                  app.store.set('fit', _fit);
                  _controller?.setOverriddenFit(_fits[_fit]);
                  _bumpControls();
                },
                icon:
                    const Icon(Icons.aspect_ratio_rounded, color: Colors.white),
                label: Text(
                  _fitNames[_fit],
                  style: const TextStyle(color: Colors.white),
                ),
              ),
            ],
          ),

          // Barre d'info sans cadre + Paramètres à côté de Historique
                  if (_live)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              decoration: BoxDecoration(
                color: const Color(0xE6161B26),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: const Color(0xFF94A3B8).withValues(alpha: 0.35),
                  width: 1.2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.45),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 66,
                        height: 46,
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: _item.image.trim().isNotEmpty
                            ? CachedNetworkImage(
                                imageUrl: _item.image.trim(),
                                fit: BoxFit.contain,
                                errorWidget: (_, __, ___) => const Icon(
                                  Icons.live_tv_rounded,
                                  size: 28,
                                  color: Color(0xFFCBD5E1),
                                ),
                              )
                            : const Icon(
                                Icons.live_tv_rounded,
                                size: 28,
                                color: Color(0xFFCBD5E1),
                              ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF2563EB),
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Text(
                                    '${_idx + 1}'.padLeft(3, '0'),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    _title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 19,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    curProg != null
                                        ? curProg.title
                                        : 'Diffusion en direct',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Color(0xFFE2E8F0),
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                if (curProg != null) ...[
                                  const SizedBox(width: 12),
                                  Text(
                                    '${_hm(curProg.start)} - ${_hm(curProg.end)}',
                                    style: const TextStyle(
                                      color: Color(0xFF94A3B8),
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            if (curProg != null) ...[
                              const SizedBox(height: 6),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: LinearProgressIndicator(
                                  value: progRatio,
                                  minHeight: 4,
                                  backgroundColor: const Color(0x33CBD5E1),
                                  valueColor: const AlwaysStoppedAnimation(
                                    Color(0xFF3B82F6),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 14),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0x2694A3B8),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: const Color(0xFF60A5FA),
                            width: 1,
                          ),
                        ),
                        child: Text(
                          _qualityLabel(_item.name),
                          style: const TextStyle(
                            color: Color(0xFFDBEAFE),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Divider(
                    height: 1,
                    color: const Color(0xFF94A3B8).withValues(alpha: 0.2),
                  ),
                  const SizedBox(height: 10),
                                    SizedBox(
                    height: 40,
                    child: Row(
                      children: [
                        _pillBtn(
                          autofocus: true,
                          icon: Icons.sensors_rounded,
                          iconColor: const Color(0xFF60A5FA),
                          label: 'Go Live',
                          onTap: () {
                            _bumpControls();
                            _openCurrent();
                          },
                        ),
                        if (_live && _findQualityVariants().length > 1) ...[
                          const SizedBox(width: 10),
                          _pillBtn(
                            icon: Icons.hd_outlined,
                            iconColor: const Color(0xFFCBD5E1),
                            label: _qualityLabel(_item.name),
                            onTap: _openQualityDialog,
                          ),
                        ],
                        const SizedBox(width: 10),
                        _pillBtn(
                          icon: Icons.settings_outlined,
                          iconColor: const Color(0xFFCBD5E1),
                          label: 'Paramètres',
                          onTap: () {
                            _hide?.cancel();
                            Navigator.of(context)
                                .push(
                                  MaterialPageRoute(
                                    builder: (_) => const SettingsPage(),
                                  ),
                                )
                                .then((_) {
                                  if (mounted) _bumpControls();
                                });
                          },
                        ),
                        if (recents.isNotEmpty) ...[
                          const SizedBox(width: 14),
                          const Row(
                            children: [
                              Icon(
                                Icons.history_rounded,
                                color: Color(0xFF94A3B8),
                                size: 17,
                              ),
                              SizedBox(width: 6),
                              Text(
                                'Historique',
                                style: TextStyle(
                                  color: Color(0xFFCBD5E1),
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: recents.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(width: 8),
                              itemBuilder: (_, i) {
                                final r = recents[i];
                                final targetIdx = _allChannels.indexWhere(
                                  (c) => c.id == r.id,
                                );
                                return InkWell(
                                  onFocusChange: (f) {
                                    if (f) _bumpControls();
                                  },
                                  onTap: () {
                                    if (targetIdx >= 0) {
                                      _lastIdx = _idx;
                                      setState(() => _idx = targetIdx);
                                      _openCurrent();
                                    }
                                  },
                                  borderRadius: BorderRadius.circular(20),
                                  child: Builder(
                                    builder: (ctx) {
                                      final foc = Focus.of(ctx).hasFocus;
                                      return AnimatedContainer(
                                        duration: const Duration(
                                          milliseconds: 120,
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 6,
                                        ),
                                        decoration: BoxDecoration(
                                          color: foc
                                              ? const Color(0xFF2563EB)
                                              : const Color(0x2694A3B8),
                                          borderRadius: BorderRadius.circular(
                                            20,
                                          ),
                                          border: Border.all(
                                            color: foc
                                                ? Colors.white
                                                : const Color(0x4D94A3B8),
                                            width: foc ? 1.8 : 1,
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            if (r.image.trim().isNotEmpty) ...[
                                              CachedNetworkImage(
                                                imageUrl: r.image.trim(),
                                                width: 22,
                                                height: 18,
                                                fit: BoxFit.contain,
                                                errorWidget: (_, __, ___) =>
                                                    const Icon(
                                                      Icons.tv,
                                                      size: 15,
                                                      color: Color(0xFFCBD5E1),
                                                    ),
                                              ),
                                              const SizedBox(width: 6),
                                            ],
                                            Text(
                                              r.name,
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w700,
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
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            )
          else if (ready && vp != null && vp.value.initialized)
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Text(
                      _fmt(vp.value.position),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Expanded(
                      child:
                      
            
                
                  
                
                Slider(
                  activeColor: _kNeon,
                  inactiveColor: Colors.white24,
                  value: vp.value.position.inMilliseconds
                      .clamp(0, vp.value.duration?.inMilliseconds ?? 1)
                      .toDouble(),
                  max: (vp.value.duration?.inMilliseconds ?? 1)
                      .clamp(1, 999999999)
                      .toDouble(),
                  onChanged: (v) {
                    ctrl?.seekTo(Duration(milliseconds: v.toInt()));
                    _bumpControls();
                     },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
     }
    Widget _buildChannelDrawer() {
    final favItems = app.store.favorites(kind: Kind.live);
    final filtered = _selectedCat == 'all'
        ? _allChannels
        : _selectedCat == 'fav'
            ? favItems
            : _allChannels.where((c) => c.cat == _selectedCat).toList();

    final groupTitle = _selectedCat == 'all'
        ? 'Toutes les chaînes'
        : _selectedCat == 'fav'
            ? 'Favoris'
            : _cats
                .firstWhere(
                  (c) => c.id == _selectedCat,
                  orElse: () => Cat(_selectedCat, 'Chaînes'),
                )
                .name;

    final drawerCats = <Cat>[
      const Cat('fav', '★ Favoris'),
      ..._cats,
    ];

    final screenW = MediaQuery.of(context).size.width;
        final colW = (screenW * 0.28).clamp(250.0, 380.0);
      
    final openCols = 1 + (_showDrawerCats ? 1 : 0) + (_showDrawerMenu ? 1 : 0);
    final drawerW = colW * openCols;

    final menuItems = <({IconData icon, String label, VoidCallback onTap})>[
      (
        icon: Icons.settings_outlined,
        label: 'Paramètres',
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const SettingsPage()),
          );
        },
      ),
      (
        icon: Icons.star_border_rounded,
        label: 'Favoris',
        onTap: () => setState(() => _selectedCat = 'fav'),
      ),
      (
        icon: Icons.live_tv_rounded,
        label: 'Direct',
        onTap: () => setState(() => _selectedCat = 'all'),
      ),
      (
        icon: Icons.exit_to_app_rounded,
        label: 'Quitter TV',
        onTap: () => Navigator.of(context).maybePop(),
      ),
    ];

    return Align(
      alignment: Alignment.centerLeft,
      child: FocusTraversalGroup(
        policy: ReadingOrderTraversalPolicy(),
        child: Container(
          width: drawerW,
          height: double.infinity,
          decoration: const BoxDecoration(
            color: Color(0xC8070B14),
            border: Border(right: BorderSide(color: Colors.white12)),
          ),
          child: Row(
            children: [
              // --- COLONNE 1 : MENU & PARAMÈTRES (s'ouvre au 2e clic Gauche) ---
              if (_showDrawerMenu)
                Expanded(
                  flex: 1,
                  child: Container(
                    decoration: const BoxDecoration(
                      color: Color(0xB8050810),
                      border: Border(right: BorderSide(color: Colors.white12)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.fromLTRB(16, 18, 14, 10),
                          child: Row(
                            children: [
                              Icon(Icons.settings_rounded,
                                  color: Colors.white70, size: 16),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Paramètres',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Divider(color: Colors.white12, height: 1),
                        Expanded(
                          child: ListView.builder(
                            padding: const EdgeInsets.fromLTRB(10, 8, 10, 18),
                            itemCount: menuItems.length,
                            itemBuilder: (_, i) {
                              final m = menuItems[i];
                              final sel = (i == 1 && _selectedCat == 'fav') ||
                                  (i == 2 && _selectedCat == 'all');
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 3),
                                child: InkWell(
                                  autofocus: _showDrawerMenu && i == 0,
                                  
                                  onTap: m.onTap,
                                  borderRadius: BorderRadius.circular(8),
                                  child: Builder(
                                    builder: (ctx) {
                                      final focused = Focus.of(ctx).hasFocus;
                                      return Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 12, vertical: 10),
                                        decoration: BoxDecoration(
                                          color: focused
                                              ? Colors.white
                                                  .withValues(alpha: 0.22)
                                              : sel
                                                  ? Colors.white
                                                      .withValues(alpha: 0.12)
                                                  : Colors.transparent,
                                          borderRadius:
                                              BorderRadius.circular(8),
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
                                              m.icon,
                                              size: 16,
                                              color: (focused || sel)
                                                  ? Colors.white
                                                  : Colors.white60,
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Text(
                                                m.label,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: (focused || sel)
                                                      ? Colors.white
                                                      : Colors.white70,
                                                  fontSize: 13.5,
                                                  fontWeight: (focused || sel)
                                                      ? FontWeight.w800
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
                ),
                            // --- COLONNE 2 : CATÉGORIES / GROUPES (s'ouvre au 1er clic Gauche) ---
              if (_showDrawerCats)
                Expanded(
                  flex: 1,
                  child: Container(
                    decoration: const BoxDecoration(
                      color: Color(0xB8050810),
                      border: Border(right: BorderSide(color: Colors.white12)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.fromLTRB(16, 18, 14, 10),
                          child: Row(
                            children: [
                              Icon(Icons.folder_outlined,
                                  color: Colors.white60, size: 15),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'CATÉGORIES',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white70,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.8,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Divider(color: Colors.white12, height: 1),
                        Expanded(
                          child: ListView.builder(
                            padding: const EdgeInsets.fromLTRB(10, 8, 10, 18),
                            itemCount: drawerCats.length,
                            itemBuilder: (_, i) {
                              final cat = drawerCats[i];
                              final sel = cat.id == _selectedCat;
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 3),
                                child: InkWell(
                                  autofocus: _showDrawerCats && !_showDrawerMenu && cat.id == _selectedCat,
                                  
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: () => setState(() {
                                    _selectedCat = cat.id;
                                  }),
                                  child: Builder(
                                    builder: (ctx) {
                                      final focused = Focus.of(ctx).hasFocus;
                                      return Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 12, vertical: 10),
                                        decoration: BoxDecoration(
                                          color: focused
                                              ? Colors.white
                                                  .withValues(alpha: 0.22)
                                              : sel
                                                  ? Colors.white
                                                      .withValues(alpha: 0.12)
                                                  : Colors.transparent,
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          border: Border.all(
                                            color: focused
                                                ? Colors.white70
                                                : Colors.transparent,
                                            width: 1.2,
                                          ),
                                        ),
                                        child: Text(
                                          cat.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: (focused || sel)
                                                ? Colors.white
                                                : Colors.white70,
                                            fontSize: 13.5,
                                            fontWeight: (focused || sel)
                                                ? FontWeight.w800
                                                : FontWeight.w500,
                                          ),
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
                ),
                            // --- COLONNE 3 : LISTE DES CHAÎNES (toujours visible à droite) ---
              Expanded(
                flex: 1,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 18, 14, 10),
                      child: Row(
                        children: [
                          const Icon(Icons.tv_rounded,
                              color: Colors.white60, size: 15),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              groupTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (!_showDrawerMenu)
                            Text(
                              !_showDrawerCats ? '◀ Groupes' : '◀ Menu',
                              style: const TextStyle(
                                color: Colors.white38,
                                fontSize: 11,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const Divider(color: Colors.white12, height: 1),
                    Expanded(
                      child: ListView.builder(
                        padding: const EdgeInsets.fromLTRB(10, 8, 10, 18),
                        itemCount: filtered.length,
                        itemBuilder: (_, i) {
                          final ch = filtered[i];
                          final realIdx = _allChannels.indexOf(ch);
                          final active = realIdx == _idx;
                          final fav = app.store.isFav(ch);
                          final chKey = ch.id.toString();

                          if (!_drawerEpg.containsKey(chKey) && i < 25) {
                            _drawerEpg[chKey] = null;
                            app.epg.forChannel(ch, limit: 1).then((l) {
                              if (mounted && l.isNotEmpty) {
                                setState(() => _drawerEpg[chKey] = l.first);
                              }
                            }).catchError((_) {});
                          }
                          final prog = _drawerEpg[chKey];

                          return Padding(
                            padding: const EdgeInsets.only(bottom: 3),
                            child: InkWell(
                              autofocus: !_showDrawerCats && !_showDrawerMenu && (active || i == 0),
                              
                              borderRadius: BorderRadius.circular(8),
                              onTap: () {
                                if (realIdx >= 0) {
                                  _lastIdx = _idx;
                                  setState(() {
                                    _idx = realIdx;
                                    _chanList = false;
                                    _showDrawerCats = false;
                                    _showDrawerMenu = false;
                                  });
                                  _openCurrent();
                                }
                              },
                              onLongPress: () =>
                                  setState(() => app.store.toggleFav(ch)),
                              child: Builder(
                                builder: (ctx) {
                                  final focused = Focus.of(ctx).hasFocus;
                                  return Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 8),
                                    decoration: BoxDecoration(
                                      color: focused
                                          ? Colors.white.withValues(alpha: 0.24)
                                          : active
                                              ? Colors.white
                                                  .withValues(alpha: 0.12)
                                              : Colors.transparent,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: focused
                                            ? Colors.white
                                            : Colors.transparent,
                                        width: 1.5,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        SizedBox(
                                          width: 28,
                                          child: Text(
                                            '${i + 1}',
                                            style: TextStyle(
                                              color: focused
                                                  ? Colors.white
                                                  : Colors.white60,
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                        SizedBox(
                                          width: 34,
                                          height: 22,
                                          child: ch.image.trim().isNotEmpty
                                              ? CachedNetworkImage(
                                                  imageUrl: ch.image.trim(),
                                                  fit: BoxFit.contain,
                                                  errorWidget: (_, __, ___) =>
                                                      const Icon(Icons.tv,
                                                          size: 16,
                                                          color:
                                                              Colors.white54),
                                                )
                                              : const Icon(Icons.tv,
                                                  size: 16,
                                                  color: Colors.white54),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  if (fav) ...[
                                                    const Icon(
                                                        Icons.star_rounded,
                                                        size: 13,
                                                        color: Colors.white),
                                                    const SizedBox(width: 4),
                                                  ],
                                                  Expanded(
                                                    child: Text(
                                                      ch.name,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        color: Colors.white,
                                                        fontSize: 13.5,
                                                        fontWeight: (focused ||
                                                                active)
                                                            ? FontWeight.w800
                                                            : FontWeight.w600,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              if (prog != null) ...[
                                                const SizedBox(height: 2),
                                                Text(
                                                  prog.title,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    color: Colors.white60,
                                                    fontSize: 11.5,
                                                  ),
                                                ),
                                                
                                                                    ],
                                            ],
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
            ],
          ),
        ),
      ),
    );
  }
}

                                                          
