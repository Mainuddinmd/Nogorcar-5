import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../../core/app_model.dart';
import '../../core/constants.dart';
import '../../core/services/firestore_service.dart';
import '../../core/services/gps_service.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../auth/auth_popups.dart';
import 'gps_login_screen.dart';
import 'gps_website_screen.dart';
import 'gps_panels.dart';

/// Status → (label, marker color). Single source for map + panels.
({String label, Color color}) statusMetaFor(String status) {
  switch (status) {
    case 'move':
      return (label: 'Move', color: const Color(0xFF16A34A));
    case 'idle':
      return (label: 'Idle', color: const Color(0xFFFFB800));
    case 'stop':
      return (label: 'Stop', color: Colors.orange);
    case 'offline':
      return (label: 'Offline', color: Colors.grey);
    case 'inactive':
      return (label: 'Inactive', color: const Color(0xFFE53935));
    case 'never':
      return (label: 'Never connected', color: Colors.black);
    default:
      return (label: 'Unknown', color: const Color(0xFF64748B));
  }
}

class GpsTool {
  const GpsTool({
    required this.key,
    required this.label,
    required this.icon,
    this.order = 0,
    this.on = true,
    this.action,
  });

  final String key;
  final String label;
  final String icon;
  final int order;
  final bool on;
  final String? action;

  factory GpsTool.fromMap(Map<dynamic, dynamic> m) {
    return GpsTool(
      key: '${m['key'] ?? ''}',
      label: '${m['label'] ?? m['key'] ?? ''}',
      icon: '${m['icon'] ?? 'widgets'}',
      order: (m['order'] as num?)?.toInt() ?? 0,
      on: m['on'] != false,
      action: (m['action'] == null || '${m['action']}'.isEmpty)
          ? null
          : '${m['action']}',
    );
  }
}

const List<GpsTool> _defaultTools = [
  GpsTool(key: 'all', label: 'All', icon: 'public', order: 1),
  GpsTool(key: 'move', label: 'Move', icon: 'directions_car', order: 2),
  GpsTool(key: 'idle', label: 'Idle', icon: 'hourglass_top', order: 3),
  GpsTool(key: 'stop', label: 'Stop', icon: 'stop_circle', order: 4),
  GpsTool(key: 'offline', label: 'Offline', icon: 'cloud_off', order: 5),
  GpsTool(key: 'inactive', label: 'Inactive', icon: 'car_crash', order: 6),
  GpsTool(key: 'never', label: 'Never connected', icon: 'help_outline', order: 7),
  GpsTool(key: 'objects', label: 'Objects', icon: 'list', order: 8),
  GpsTool(key: 'events', label: 'Events', icon: 'event_note', order: 9),
  GpsTool(key: 'history', label: 'History', icon: 'history', order: 10),
  GpsTool(key: 'ungrouped', label: 'Ungrouped', icon: 'group_work', order: 11),
];

const Set<String> _filterKeys = {
  'all',
  'move',
  'idle',
  'stop',
  'offline',
  'inactive',
  'never',
};

const Set<String> _panelKeys = {
  'objects',
  'events',
  'history',
  'ungrouped',
  'reports',
  'maintenance',
  'sharing',
  'command',
  'sensors',
  'drivers',
  'address',
};

const Map<String, String> _panelTitles = {
  'objects': 'Objects — সব গাড়ি',
  'events': 'Events',
  'history': 'History',
  'ungrouped': 'Ungrouped',
  'reports': 'Reports',
  'maintenance': 'Maintenance',
  'sharing': 'Sharing',
  'command': 'Engine Command',
  'sensors': 'Sensors',
  'drivers': 'Drivers',
  'address': 'Address',
};

IconData iconForName(String name) {
  switch (name) {
    case 'public':
      return Icons.public;
    case 'directions_car':
    case 'directions_car_filled':
      return Icons.directions_car;
    case 'hourglass_top':
      return Icons.hourglass_top;
    case 'stop_circle':
      return Icons.stop_circle_outlined;
    case 'cloud_off':
      return Icons.cloud_off_outlined;
    case 'car_crash':
      return Icons.car_crash_outlined;
    case 'help_outline':
      return Icons.help_outline;
    case 'list':
      return Icons.list;
    case 'event_note':
      return Icons.event_note_outlined;
    case 'history':
      return Icons.history;
    case 'group_work':
      return Icons.group_work_outlined;
    case 'map':
      return Icons.map_outlined;
    case 'bar_chart':
    case 'assessment':
      return Icons.assessment_outlined;
    case 'build':
      return Icons.build_outlined;
    case 'share':
      return Icons.share_outlined;
    case 'power_settings_new':
      return Icons.power_settings_new;
    case 'sensors':
      return Icons.sensors_outlined;
    case 'person':
      return Icons.person_outline;
    case 'place':
      return Icons.place_outlined;
    case 'link':
      return Icons.link;
    case 'speed':
      return Icons.speed;
    case 'gps_fixed':
      return Icons.gps_fixed;
    case 'dashboard':
      return Icons.dashboard_outlined;
    case 'tune':
      return Icons.tune;
    case 'apps':
      return Icons.apps;
    case 'bolt':
      return Icons.bolt_outlined;
    default:
      return Icons.widgets_outlined;
  }
}

List<GpsTool> parseTools(Map<String, dynamic>? cfg) {
  final raw = cfg?['gpsTools'];
  if (raw is List && raw.isNotEmpty) {
    final tools = raw
        .whereType<Map>()
        .map(GpsTool.fromMap)
        .where((t) => t.on && t.key.isNotEmpty)
        .toList()
      ..sort((a, b) => a.order.compareTo(b.order));
    if (tools.isNotEmpty) return tools;
  }
  return _defaultTools;
}

class LiveMapScreen extends StatefulWidget {
  const LiveMapScreen({super.key, this.initialView = 'map'});

  final String initialView;

  @override
  State<LiveMapScreen> createState() => _LiveMapScreenState();
}

class _LiveMapScreenState extends State<LiveMapScreen>
    with WidgetsBindingObserver {
  final GpsService _service = GpsService.live();
  final MapController _mapController = MapController();

  List<Map<String, dynamic>> _devices = const [];
  bool _loading = true;
  bool _noSub = false;
  String? _noSubMessage;
  bool _needLogin = false;
  String? _error;
  bool _busy = false;

  String _filter = 'all';
  String? _panel;
  String? _selectedId;
  String? _selectedAddress;
  String _view = 'map';
  String? _dashDeviceId;
  String? _preselectId;

  Timer? _timer;
  bool _resumed = true;
  bool _visible = true;
  bool _cameraInit = false;
  LatLng? _pendingCenter;

  // History playback
  List<Map<String, dynamic>> _histPoints = const [];
  int _histIndex = 0;
  bool _histPlaying = false;
  Timer? _histTimer;
  String _histDeviceName = '';

  AppModel? _model;
  late final bool Function() _backHandler = _handleBack;

  @override
  void initState() {
    super.initState();
    _view = widget.initialView;
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _model = context.read<AppModel>();
      _model?.pushBackHandler(_backHandler);
      _bootstrap();
    });
  }

  bool _handleBack() {
    if (_panel != null) {
      setState(() => _panel = null);
      return true;
    }
    if (_histPoints.isNotEmpty) {
      _clearHistory();
      return true;
    }
    if (_view != 'map') {
      setState(() => _view = 'map');
      return true;
    }
    return false;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _histTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _model?.popBackHandler(_backHandler);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _resumed = state == AppLifecycleState.resumed;
    if (_resumed) {
      _restartTimer();
      _loadDevices();
    } else {
      _timer?.cancel();
    }
  }

  void _restartTimer() {
    _timer?.cancel();
    if (_resumed && _visible && !_needLogin && !_noSub && !_loading) {
      _timer = Timer.periodic(
        const Duration(seconds: 15),
        (_) => _loadDevices(),
      );
    }
  }

  Future<void> _bootstrap() async {
    final model = _model;
    if (model == null || !model.isLoggedIn) {
      setState(() {
        _loading = false;
        _noSub = true;
        _noSubMessage = 'GPS দেখতে লগইন করুন।';
      });
      return;
    }
    try {
      final active = await FirestoreService.hasActiveGps(model.uid!);
      if (!mounted) return;
      if (!active) {
        setState(() {
          _loading = false;
          _noSub = true;
          _noSubMessage = 'আপনার কোনো Active GPS সাবস্ক্রিপশন নেই।';
        });
        return;
      }
    } catch (_) {
      // fall through: gpsObjects will surface the real error
    }
    await _loadDevices(first: true);
    _restartTimer();
  }

  Future<void> _loadDevices({bool first = false}) async {
    if (_busy) return;
    _busy = true;
    try {
      final devices = await _service.fetchDevices();
      if (!mounted) return;
      setState(() {
        _devices = devices;
        _error = null;
        _needLogin = false;
        _noSub = false;
        _loading = false;
      });
      if (!_cameraInit) {
        for (final d in devices) {
          final lat = (d['lat'] as num?)?.toDouble();
          final lng = (d['lng'] as num?)?.toDouble();
          if (lat != null && lng != null) {
            _pendingCenter = LatLng(lat, lng);
            break;
          }
        }
      }
    } catch (e) {
      if (!mounted) return;
      if (gpsIsUnauthenticated(e)) {
        setState(() {
          _needLogin = true;
          _loading = false;
          _timer?.cancel();
        });
      } else if (e is ApiException && e.code == 'permission-denied') {
        setState(() {
          _noSub = true;
          _noSubMessage = e.message.isNotEmpty ? e.message : 'GPS-এর মেয়াদ শেষ';
          _loading = false;
          _timer?.cancel();
        });
      } else {
        setState(() {
          _error = 'সংযোগ নেই — পুরনো তথ্য দেখানো হচ্ছে';
          _loading = false;
        });
      }
    } finally {
      _busy = false;
    }
  }

  List<Map<String, dynamic>> get _matching => _devices
      .where((d) => _filter == 'all' || '${d['status'] ?? 'unknown'}' == _filter)
      .toList();

  Map<String, dynamic>? get _selected {
    for (final d in _devices) {
      if (deviceIdOf(d) == _selectedId) return d;
    }
    return null;
  }

  void _selectDevice(DeviceMap d) {
    setState(() {
      _selectedId = deviceIdOf(d);
      _selectedAddress = null;
    });
    final lat = (d['lat'] as num?)?.toDouble();
    final lng = (d['lng'] as num?)?.toDouble();
    if (lat != null && lng != null) {
      try {
        _mapController.move(LatLng(lat, lng), _mapController.camera.zoom);
      } catch (_) {}
      _service.addressOf(lat, lng).then((addr) {
        if (mounted && _selectedId == deviceIdOf(d)) {
          setState(() => _selectedAddress = addr);
        }
      }).catchError((_) {});
    }
  }

  void _fitAll() {
    final pts = <LatLng>[];
    for (final d in _matching) {
      final lat = (d['lat'] as num?)?.toDouble();
      final lng = (d['lng'] as num?)?.toDouble();
      if (lat != null && lng != null) pts.add(LatLng(lat, lng));
    }
    if (pts.isEmpty) return;
    try {
      _mapController.fitCamera(
        CameraFit.bounds(
          bounds: LatLngBounds.fromPoints(pts),
          padding: const EdgeInsets.all(48),
        ),
      );
    } catch (_) {}
  }

  void _startPlayback(String deviceId, List<Map<String, dynamic>> points) {
    _histTimer?.cancel();
    final dev = _devices.where((d) => deviceIdOf(d) == deviceId).firstOrNull;
    setState(() {
      _histPoints = points;
      _histIndex = 0;
      _histPlaying = false;
      _histDeviceName = dev == null ? deviceId : deviceNameOf(dev);
      _panel = null;
    });
    final first = points.isNotEmpty ? points.first : null;
    final lat = (first?['lat'] as num?)?.toDouble();
    final lng = (first?['lng'] as num?)?.toDouble();
    if (lat != null && lng != null) {
      try {
        _mapController.fitCamera(
          CameraFit.bounds(
            bounds: LatLngBounds.fromPoints(
              points
                  .map(
                    (p) => LatLng(
                      (p['lat'] as num).toDouble(),
                      (p['lng'] as num).toDouble(),
                    ),
                  )
                  .toList(),
            ),
            padding: const EdgeInsets.all(48),
          ),
        );
      } catch (_) {}
    }
  }

  void _clearHistory() {
    _histTimer?.cancel();
    setState(() {
      _histPoints = const [];
      _histIndex = 0;
      _histPlaying = false;
    });
  }

  void _togglePlay() {
    if (_histPoints.isEmpty) return;
    if (_histPlaying) {
      _histTimer?.cancel();
      setState(() => _histPlaying = false);
      return;
    }
    setState(() => _histPlaying = true);
    _histTimer?.cancel();
    _histTimer = Timer.periodic(const Duration(milliseconds: 700), (_) {
      if (!mounted) return;
      if (_histIndex >= _histPoints.length - 1) {
        _histTimer?.cancel();
        setState(() => _histPlaying = false);
        return;
      }
      setState(() => _histIndex++);
    });
  }

  String _panelKeyFor(GpsTool t) =>
      _panelKeys.contains(t.key) ? t.key : (t.action ?? t.key);

  void _onToolTap(GpsTool tool) {
    if (_filterKeys.contains(tool.key)) {
      setState(() {
        _filter = tool.key;
        _panel = null;
      });
    } else {
      setState(() => _panel = _panelKeyFor(tool));
    }
  }

  Widget _panelContent(String key) {
    switch (key) {
      case 'objects':
        return ObjectsPanel(
          devices: _devices,
          onSelect: (d) {
            _selectDevice(d);
            setState(() => _panel = null);
          },
        );
      case 'ungrouped':
        return UngroupedPanel(
          devices: _devices,
          onSelect: (d) {
            _selectDevice(d);
            setState(() => _panel = null);
          },
        );
      case 'events':
        return EventsPanel(service: _service, devices: _devices);
      case 'history':
        return HistoryPanel(
          service: _service,
          devices: _devices,
          initialDeviceId: _preselectId ?? _selectedId,
          onPlay: _startPlayback,
        );
      case 'reports':
        return ReportsPanel(service: _service, devices: _devices);
      case 'maintenance':
        return SimpleDeviceListPanel(
          title: 'Maintenance',
          service: _service,
          devices: _devices,
          initialDeviceId: _preselectId ?? _selectedId,
          loader: (s, id) => s.services(id),
        );
      case 'sensors':
        return SimpleDeviceListPanel(
          title: 'Sensors',
          service: _service,
          devices: _devices,
          initialDeviceId: _preselectId ?? _selectedId,
          loader: (s, id) => s.sensors(id),
        );
      case 'drivers':
        return DriversPanel(service: _service);
      case 'address':
        return AddressPanel(
          service: _service,
          onPoint: (lat, lng, label) {
            try {
              _mapController.move(LatLng(lat, lng), 15);
            } catch (_) {}
            setState(() => _panel = null);
          },
        );
      case 'sharing':
        return SharingPanel(
          service: _service,
          devices: _devices,
          initialDeviceId: _preselectId ?? _selectedId,
        );
      case 'command':
        return CommandPanel(
          service: _service,
          devices: _devices,
          initialDeviceId: _preselectId ?? _selectedId,
        );
      default:
        return const EmptyState(title: 'কোনো তথ্য নেই');
    }
  }

  Widget _vehicleCard(DeviceMap d) {
    final meta = statusMetaFor('${d['status'] ?? 'unknown'}');
    final lastUpdate = d['lastUpdate'] as String?;
    final lat = d['lat'];
    final lng = d['lng'];
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: meta.color,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.directions_car,
                    color: Colors.white,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    deviceNameOf(d),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Chip(
                  backgroundColor: meta.color.withValues(alpha: 0.15),
                  label: Text(
                    meta.label,
                    style: TextStyle(color: meta.color, fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  tooltip: 'বন্ধ করুন',
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: () => setState(() => _selectedId = null),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'গতি: ${d['speed'] == null ? '—' : '${d['speed']} km/h'}'
              '${lastUpdate != null && lastUpdate.isNotEmpty ? ' • শেষ update: $lastUpdate' : ''}',
            ),
            if (lat != null && lng != null)
              Text('অবস্থান: $lat, $lng', style: const TextStyle(color: NogorColors.muted)),
            Text(
              _selectedAddress == null
                  ? 'ঠিকানা লোড হচ্ছে…'
                  : 'ঠিকানা: $_selectedAddress',
              style: const TextStyle(color: NogorColors.muted),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => setState(() {
                      _view = 'dashboard';
                      _dashDeviceId = deviceIdOf(d);
                    }),
                    icon: const Icon(Icons.dashboard_outlined, size: 18),
                    label: const Text('Dashboard'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => setState(() {
                      _preselectId = deviceIdOf(d);
                      _panel = 'history';
                    }),
                    icon: const Icon(Icons.history, size: 18),
                    label: const Text('History'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => setState(() {
                      _preselectId = deviceIdOf(d);
                      _panel = 'sharing';
                    }),
                    icon: const Icon(Icons.share_outlined, size: 18),
                    label: const Text('Share'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => setState(() {
                      _preselectId = deviceIdOf(d);
                      _panel = 'command';
                    }),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: NogorColors.danger,
                      side: const BorderSide(color: NogorColors.danger),
                    ),
                    icon: const Icon(Icons.power_settings_new, size: 18),
                    label: const Text('Engine'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _bottomNav(AppModel model, bool isMobile) {
    if (!isMobile) return const SizedBox.shrink();
    Widget item(String key, IconData icon, String label, VoidCallback onTap) {
      final active = (key == 'map' && _view == 'map') ||
          (key == 'dashboard' && _view == 'dashboard');
      final color = active ? NogorColors.primary : NogorColors.muted;
      return Expanded(
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 56,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, color: color, size: 23),
                Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontSize: 11,
                    fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Material(
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            item('map', Icons.map_outlined, 'Live Map', () {
              setState(() => _view = 'map');
            }),
            item('dashboard', Icons.dashboard_outlined, 'Dashboard', () {
              setState(() => _view = 'dashboard');
            }),
            item('profile', Icons.person_outline, 'Profile', () {
              model.go(AppRoute.profile);
            }),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final model = context.watch<AppModel>();
    final isMobile = MediaQuery.sizeOf(context).width < 600;
    final cfg = model.homeConfig;
    final tileUrl = (cfg?['tileUrl'] as String?)?.isNotEmpty == true
        ? cfg!['tileUrl'] as String
        : kDefaultTileUrl;
    final tools = parseTools(cfg);

    if (_pendingCenter != null && !_cameraInit) {
      final target = _pendingCenter!;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        try {
          _mapController.move(target, 13);
        } catch (_) {}
        _cameraInit = true;
      });
    }

    Widget body;
    if (_loading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_noSub) {
      body = Column(
        children: [
          Expanded(
            child: EmptyState(
              icon: Icons.gps_off_outlined,
              title: 'GPS সাবস্ক্রিপশন নেই',
              subtitle: _noSubMessage ?? 'GPS চালু করতে আবেদন করুন।',
              actionLabel: model.isLoggedIn ? 'GPS Apply করুন' : 'লগইন করুন',
              onAction: () async {
                if (!model.isLoggedIn) {
                  model.pendingAction = PendingAction.goGps;
                  await showRegistrationPopup(context, model: model);
                } else {
                  model.go(AppRoute.gpsApplyForm);
                }
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            child: OutlinedButton.icon(
              onPressed: () => openGpsWebsite(context),
              icon: const Icon(Icons.open_in_new),
              label: const Text('GPS Website-এ লগইন করুন (autofastgps)'),
            ),
          ),
        ],
      );
    } else if (_needLogin) {
      body = GpsLoginForm(
        service: _service,
        onSuccess: () {
          setState(() => _needLogin = false);
          _loadDevices(first: true);
          _restartTimer();
        },
      );
    } else if (_view == 'dashboard') {
      body = Column(
        children: [
          Expanded(
            child: DashboardView(
              service: _service,
              devices: _devices,
              initialDeviceId: _dashDeviceId,
            ),
          ),
          _bottomNav(model, isMobile),
        ],
      );
    } else {
      final matching = _matching;
      final markers = <Marker>[];
      for (final d in matching) {
        final lat = (d['lat'] as num?)?.toDouble();
        final lng = (d['lng'] as num?)?.toDouble();
        if (lat == null || lng == null) continue;
        final meta = statusMetaFor('${d['status'] ?? 'unknown'}');
        final id = deviceIdOf(d);
        markers.add(
          Marker(
            point: LatLng(lat, lng),
            width: 48,
            height: 48,
            child: GestureDetector(
              onTap: () => _selectDevice(d),
              child: Container(
                decoration: BoxDecoration(
                  color: meta.color,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2.5),
                  boxShadow: const [
                    BoxShadow(color: Colors.black26, blurRadius: 6),
                  ],
                ),
                child: Icon(
                  _selectedId == id
                      ? Icons.directions_car_filled
                      : Icons.directions_car,
                  color: Colors.white,
                  size: 24,
                ),
              ),
            ),
          ),
        );
      }

      final histLatLngs = <LatLng>[];
      for (final p in _histPoints) {
        final lat = (p['lat'] as num?)?.toDouble();
        final lng = (p['lng'] as num?)?.toDouble();
        if (lat != null && lng != null) histLatLngs.add(LatLng(lat, lng));
      }
      if (_histPoints.isNotEmpty &&
          _histIndex >= 0 &&
          _histIndex < _histPoints.length) {
        markers.add(
          Marker(
            point: histLatLngs[_histIndex.clamp(0, histLatLngs.length - 1)],
            width: 44,
            height: 44,
            child: const CircleAvatar(
              backgroundColor: NogorColors.accent,
              child: Icon(Icons.play_arrow, color: Colors.white, size: 24),
            ),
          ),
        );
      }

      final selected = _selected;
      body = Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                RepaintBoundary(
                  child: FlutterMap(
                    mapController: _mapController,
                    options: MapOptions(
                      initialCenter: const LatLng(23.8103, 90.4125),
                      initialZoom: 12,
                      minZoom: 3,
                      maxZoom: 19,
                      onTap: (_, __) {
                        if (_selectedId != null) {
                          setState(() => _selectedId = null);
                        }
                      },
                    ),
                    children: [
                      TileLayer(
                        urlTemplate: tileUrl,
                        userAgentPackageName: 'com.nogorcar.app',
                        maxNativeZoom: 19,
                      ),
                      if (histLatLngs.length > 1)
                        PolylineLayer(
                          polylines: [
                            Polyline(
                              points: histLatLngs,
                              color: NogorColors.primary,
                              strokeWidth: 4,
                            ),
                          ],
                        ),
                      MarkerLayer(markers: markers),
                    ],
                  ),
                ),
                if (_error != null)
                  Positioned(
                    top: 10,
                    left: 12,
                    right: 12,
                    child: Material(
                      color: NogorColors.accent.withValues(alpha: 0.95),
                      borderRadius: BorderRadius.circular(10),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.wifi_off_rounded, size: 18),
                            const SizedBox(width: 8),
                            Expanded(child: Text('$_error')),
                          ],
                        ),
                      ),
                    ),
                  ),
                // Vertical tool bar (right-center)
                Positioned(
                  right: 8,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: MediaQuery.sizeOf(context).height * 0.78,
                      ),
                      child: Material(
                        elevation: 4,
                        borderRadius: BorderRadius.circular(26),
                        color: NogorColors.surface,
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (final t in tools)
                                Tooltip(
                                  message: t.label,
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(999),
                                    onTap: () => _onToolTap(t),
                                    child: Container(
                                      width: 46,
                                      height: 46,
                                      margin: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color:
                                            (_filterKeys.contains(t.key) &&
                                                    _filter == t.key &&
                                                    _panel == null) ||
                                                (_panel != null &&
                                                    _panel ==
                                                        _panelKeyFor(t))
                                            ? NogorColors.primary
                                            : NogorColors.surface,
                                      ),
                                      child: Icon(
                                        iconForName(t.icon),
                                        size: 22,
                                        color:
                                            (_filterKeys.contains(t.key) &&
                                                    _filter == t.key &&
                                                    _panel == null) ||
                                                (_panel != null &&
                                                    _panel ==
                                                        _panelKeyFor(t))
                                            ? Colors.white
                                            : NogorColors.text,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                // Fit-all button (bottom-right, above nav)
                Positioned(
                  right: 12,
                  bottom: _histPoints.isNotEmpty ? 150 : 76,
                  child: FloatingActionButton.small(
                    heroTag: 'fit-all',
                    tooltip: 'সব গাড়ি দেখুন',
                    onPressed: _fitAll,
                    child: const Icon(Icons.my_location),
                  ),
                ),
                // Side panel
                if (_panel != null)
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: MediaQuery.sizeOf(context).width < 600
                        ? MediaQuery.sizeOf(context).width * 0.86
                        : 360,
                    child: Material(
                      elevation: 8,
                      color: NogorColors.surface,
                      child: Column(
                        children: [
                          Container(
                            height: 52,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            decoration: BoxDecoration(
                              border: Border(
                                bottom: BorderSide(
                                  color: NogorColors.muted.withValues(alpha: 0.2),
                                ),
                              ),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    _panelTitles[_panel] ?? _panel!,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 16,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'বন্ধ করুন',
                                  icon: const Icon(Icons.close),
                                  onPressed: () => setState(() => _panel = null),
                                ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.all(14),
                              child: RepaintBoundary(
                                child: _panelContent(_panel!),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                // History playback bar
                if (_histPoints.isNotEmpty)
                  Positioned(
                    left: 12,
                    right: 12,
                    bottom: 12,
                    child: Card(
                      margin: EdgeInsets.zero,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              children: [
                                IconButton(
                                  tooltip: _histPlaying ? 'বিরতি' : 'চালান',
                                  icon: Icon(
                                    _histPlaying
                                        ? Icons.pause
                                        : Icons.play_arrow,
                                  ),
                                  onPressed: _togglePlay,
                                ),
                                Expanded(
                                  child: Slider(
                                    value: _histIndex.toDouble(),
                                    min: 0,
                                    max: (_histPoints.length - 1)
                                        .toDouble()
                                        .clamp(0, double.infinity),
                                    divisions: _histPoints.length > 1
                                        ? _histPoints.length - 1
                                        : null,
                                    onChanged: (v) {
                                      _histTimer?.cancel();
                                      setState(() {
                                        _histIndex = v.toInt();
                                        _histPlaying = false;
                                      });
                                    },
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'বন্ধ করুন',
                                  icon: const Icon(Icons.close),
                                  onPressed: _clearHistory,
                                ),
                              ],
                            ),
                            Padding(
                              padding:
                                  const EdgeInsets.only(left: 12, right: 4),
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  '$_histDeviceName • পয়েন্ট ${_histIndex + 1}/${_histPoints.length}'
                                  '${_histPoints[_histIndex]['t'] != null ? ' • ${_histPoints[_histIndex]['t']}' : ''}'
                                  '${_histPoints[_histIndex]['speed'] != null ? ' • ${_histPoints[_histIndex]['speed']} km/h' : ''}',
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                else if (selected != null)
                  Positioned(
                    left: 12,
                    right: 12,
                    bottom: 12,
                    child: RepaintBoundary(child: _vehicleCard(selected)),
                  ),
              ],
            ),
          ),
          _bottomNav(model, isMobile),
        ],
      );
    }

    return VisibilityDetector(
      key: const ValueKey('nogorcar-gps-screen'),
      onVisibilityChanged: (info) {
        final visible = info.visibleFraction > 0.05;
        if (visible != _visible) {
          _visible = visible;
          if (visible) {
            _restartTimer();
          } else {
            _timer?.cancel();
          }
        }
      },
      child: body,
    );
  }
}
