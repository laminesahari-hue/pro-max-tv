import '../free_tv_screen.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:qr_flutter/qr_flutter.dart';
import '../core/profile.dart';
import '../services/source.dart';
import '../widgets/tv_field.dart';
import 'shell.dart';

class ProfileFormScreen extends StatefulWidget {
  final void Function(Profile) onSave;
  final bool first;
  const ProfileFormScreen({super.key, required this.onSave, this.first = false});

  @override
  State<ProfileFormScreen> createState() => _ProfileFormScreenState();
}

class _ProfileFormScreenState extends State<ProfileFormScreen> {
  static const String _projectId = 'mytvpromax-pro';
  static final String _portalUrl =
      'https://' + 'laminesahari-hue.github' + '.io/pro-max-tv/';

  String _deviceId = '';
  String _deviceKey = '';
  bool _checkingCloud = false;
  bool _showManual = false;
  Timer? _pollTimer;

  String _type = 'xtream';
  String _name = '', _url = '', _user = '', _pass = '', _mac = '';
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _initCloudDevice();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Uri _firestoreDocUri(String id) {
    final host = 'firestore.googleapis' + '.com';
    return Uri.parse(
        'https://$host/v1/projects/$_projectId/databases/(default)/documents/devices/$id');
  }

  Future<void> _initCloudDevice() async {
    final box = await Hive.openBox('ibo_device_auth');
    var id = box.get('device_id')?.toString() ?? '';
    var key = box.get('device_key')?.toString() ?? '';

    if (id.isEmpty || key.isEmpty) {
      final rand = Random();
      id = List.generate(
              4, (_) => rand.nextInt(256).toRadixString(16).padLeft(2, '0'))
          .join(':')
          .toUpperCase();
      key = (100000 + rand.nextInt(900000)).toString();
      await box.put('device_id', id);
      await box.put('device_key', key);
    }

    if (mounted) {
      setState(() {
        _deviceId = id;
        _deviceKey = key;
      });
    }

    await _registerOrSyncCloud(silent: true);
    _pollTimer = Timer.periodic(const Duration(seconds: 6), (_) {
      if (!_loading && !_showManual) _registerOrSyncCloud(silent: true);
    });
  }

  Future<void> _registerOrSyncCloud({bool silent = false}) async {
    if (_deviceId.isEmpty) return;
    if (!silent && mounted) {
      setState(() {
        _checkingCloud = true;
        _error = null;
      });
    }

    try {
      final res = await http
          .get(_firestoreDocUri(_deviceId))
          .timeout(const Duration(seconds: 8));

      if (res.statusCode == 404) {
        final host = 'firestore.googleapis' + '.com';
        final createUri = Uri.parse(
            'https://$host/v1/projects/$_projectId/databases/(default)/documents/devices?documentId=$_deviceId');
        await http.post(
          createUri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'fields': {
              'deviceKey': {'stringValue': _deviceKey},
            }
          }),
        );
        if (!silent && mounted) {
          setState(() => _error = 'Aucune playlist reçue pour le moment.');
        }
      } else if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final fields = data['fields'] as Map<String, dynamic>?;
        final serverUrl = fields?['serverUrl']?['stringValue']?.toString() ?? '';
        final username = fields?['username']?['stringValue']?.toString() ?? '';
        final password = fields?['password']?['stringValue']?.toString() ?? '';
        final updatedAt = fields?['updatedAt']?['integerValue']?.toString() ?? '';

        final box = await Hive.openBox('ibo_device_auth');
        final lastApplied = box.get('last_updated_at')?.toString() ?? '';

        if (serverUrl.isNotEmpty &&
            username.isNotEmpty &&
            password.isNotEmpty &&
            updatedAt != lastApplied) {
          var cleanUrl = serverUrl.trim();
          if (!cleanUrl.startsWith('http://') &&
              !cleanUrl.startsWith('https://')) {
            cleanUrl = 'http://$cleanUrl';
          }
          final h = Uri.tryParse(cleanUrl)?.host ?? '';
          final p = Profile(
            id: DateTime.now().microsecondsSinceEpoch.toString(),
            name: h.isEmpty ? 'Pro Max TV' : h,
            type: 'xtream',
            url: cleanUrl,
            user: username.trim(),
            pass: password.trim(),
          );

          if (mounted) setState(() => _loading = true);
          await buildSource(p).validate();
          await box.put('last_updated_at', updatedAt);
          _pollTimer?.cancel();
          if (mounted) _completeSave(p);
          return;
        } else if (!silent && mounted) {
          setState(() => _error = 'En attente de l’envoi depuis le site web...');
        }
      }
    } catch (e) {
      if (!silent && mounted) {
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) {
        setState(() {
          _checkingCloud = false;
          _loading = false;
        });
      }
    }
  }

  String _defaultName() {
    final h = Uri.tryParse(_url.trim())?.host ?? '';
    return h.isEmpty ? 'Ma source' : h;
  }

  void _completeSave(Profile p) {
    widget.onSave(p);
    if (!mounted) return;
    if (widget.first) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const Shell()),
      );
    } else {
      Navigator.of(context).pop();
    }
  }

  Future<void> _submit() async {
    final mac = _mac.trim().toUpperCase();
    var url = _url.trim();
    if (url.isEmpty) {
      setState(() => _error = "L'adresse est obligatoire");
      return;
    }
    if (!url.startsWith('/') &&
        !url.startsWith('file://') &&
        !url.startsWith('http://') &&
        !url.startsWith('https://')) {
      url = 'http://$url';
    }
    if (_type == 'xtream' && (_user.trim().isEmpty || _pass.isEmpty)) {
      setState(() => _error = 'Utilisateur et mot de passe obligatoires');
      return;
    }
    if (_type == 'mag' && (mac.length != 17 || !mac.contains(':'))) {
      setState(() => _error = 'Adresse MAC invalide (00:1A:79:XX:XX:XX)');
      return;
    }
    final p = Profile(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      name: _name.trim().isEmpty ? _defaultName() : _name.trim(),
      type: _type,
      url: url,
      user: _user.trim(),
      pass: _pass,
      mac: mac,
    );
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await buildSource(p).validate();
      _completeSave(p);
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Widget _buildIboActivationCard(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: const Color(0xFF161B22),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'PRO MAX TV',
            style: TextStyle(
              color: Color(0xFFE50914),
              fontWeight: FontWeight.w900,
              fontSize: 26,
              letterSpacing: 2,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Scannez le QR Code ou ouvrez le site sur votre téléphone pour ajouter votre playlist :',
            style: TextStyle(color: Colors.white70, fontSize: 13),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
            ),
            child: QrImageView(
              data: _portalUrl,
              version: QrVersions.auto,
              size: 150,
              backgroundColor: Colors.white,
            ),
          ),
          const SizedBox(height: 10),
          SelectableText(
            _portalUrl,
            style: const TextStyle(
              color: Color(0xFF69F028),
              fontSize: 13,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 18),
            decoration: BoxDecoration(
              color: const Color(0xFF0D1015),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white10),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                Column(
                  children: [
                    const Text('DEVICE ID',
                        style: TextStyle(color: Colors.white54, fontSize: 11)),
                    const SizedBox(height: 4),
                    Text(
                      _deviceId.isEmpty ? '...' : _deviceId,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.5,
                      ),
                    ),
                  ],
                ),
                Container(width: 1, height: 34, color: Colors.white12),
                Column(
                  children: [
                    const Text('DEVICE KEY',
                        style: TextStyle(color: Colors.white54, fontSize: 11)),
                                        const SizedBox(height: 4),
                    Text(
                      _deviceKey.isEmpty ? '...' : _deviceKey,
                      style: const TextStyle(
                        color: Color(0xFFE50914),
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 2,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (_error != null) ...[
            Text(_error!,
                textAlign: TextAlign.center,
                style:
                    const TextStyle(color: Colors.orangeAccent, fontSize: 13)),
            const SizedBox(height: 10),
          ],
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: (_checkingCloud || _loading)
                      ? null
                      : () => _registerOrSyncCloud(silent: false),
                  icon: (_checkingCloud || _loading)
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.refresh),
                  label: Text(_loading ? 'Connexion...' : 'Actualiser'),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton(
                onPressed: () => setState(() {
                  _showManual = true;
                  _error = null;
                }),
                child: const Text('Manuel'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildManualForm(BuildContext context) {
    return FocusTraversalGroup(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('Saisie manuelle',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            TextButton.icon(
              onPressed: () => setState(() {
                _showManual = false;
                _error = null;
              }),
              icon: const Icon(Icons.qr_code),
              label: const Text('Code TV'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'xtream', label: Text('Xtream')),
            ButtonSegment(value: 'm3u', label: Text('M3U')),
            ButtonSegment(value: 'mag', label: Text('MAG')),
          ],
          selected: {_type},
          onSelectionChanged: (s) => setState(() {
            _type = s.first;
            _error = null;
          }),
        ),
        const SizedBox(height: 12),
        TvField(
          label: 'Nom (facultatif)',
          value: _name,
          onChanged: (v) => setState(() => _name = v),
        ),
        TvField(
          label: _type == 'm3u'
              ? 'URL de la playlist'
              : _type == 'mag'
                  ? 'URL du portail'
                  : 'URL du serveur',
          hint: 'http://exemple.com:8080',
          value: _url,
          keyboardType: TextInputType.url,
          onChanged: (v) => setState(() => _url = v),
        ),
        if (_type == 'xtream') ...[
          TvField(
            label: 'Utilisateur',
            value: _user,
            onChanged: (v) => setState(() => _user = v),
          ),
          TvField(
            label: 'Mot de passe',
            value: _pass,
            obscure: true,
            onChanged: (v) => setState(() => _pass = v),
          ),
        ],
        if (_type == 'mag')
          TvField(
            label: 'Adresse MAC',
            hint: '00:1A:79:XX:XX:XX',
            value: _mac,
            onChanged: (v) => setState(() => _mac = v),
          ),
        const SizedBox(height: 12),
        if (_error != null)
          Text(_error!, style: const TextStyle(color: Colors.redAccent)),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: _loading ? null : _submit,
            child: _loading
                ? const SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Ajouter'),
          ),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar:
          widget.first ? null : AppBar(title: const Text('Ajouter une source')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _showManual
                    ? _buildManualForm(context)
                    : _buildIboActivationCard(context),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Color(0xFFE50914), width: 1.5),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    icon: const Icon(Icons.live_tv, color: Color(0xFFE50914)),
                    label: const Text(
                      'Chaînes Gratuites (Algérie, MBC, France, Sports)',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const FreeTvScreen(),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
