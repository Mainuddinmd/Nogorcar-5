import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_model.dart';
import '../../core/constants.dart';
import '../../core/services/firestore_service.dart';
import '../../core/services/gps_service.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'live_map_screen.dart' show statusMetaFor;

typedef DeviceMap = Map<String, dynamic>;

String deviceIdOf(DeviceMap d) => '${d['id'] ?? ''}';
String deviceNameOf(DeviceMap d) => '${d['name'] ?? deviceIdOf(d)}';

double? _num(dynamic v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v);
  return null;
}

Future<DateTime?> pickDate(BuildContext context, DateTime initial) {
  return showDatePicker(
    context: context,
    initialDate: initial,
    firstDate: DateTime(2020),
    lastDate: DateTime.now().add(const Duration(days: 1)),
  );
}

class DateField extends StatelessWidget {
  const DateField({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String label;
  final DateTime value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: const Icon(Icons.calendar_month_outlined),
        ),
        child: Text(fmtDateBn(value)),
      ),
    );
  }
}

class DeviceDropdown extends StatelessWidget {
  const DeviceDropdown({
    super.key,
    required this.devices,
    required this.value,
    required this.onChanged,
    this.allLabel,
  });

  final List<DeviceMap> devices;
  final String? value;
  final ValueChanged<String?> onChanged;
  final String? allLabel;

  @override
  Widget build(BuildContext context) {
    final ids = devices.map(deviceIdOf).toList();
    final current = (value != null && ids.contains(value)) ? value : null;
    return DropdownButtonFormField<String?>(
      initialValue: current,
      decoration: const InputDecoration(
        labelText: 'গাড়ি বাছাই করুন',
        prefixIcon: Icon(Icons.directions_car_outlined),
      ),
      items: [
        if (allLabel != null)
          DropdownMenuItem<String?>(value: null, child: Text(allLabel!)),
        for (final d in devices)
          DropdownMenuItem<String?>(
            value: deviceIdOf(d),
            child: Text(deviceNameOf(d), overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: onChanged,
    );
  }
}

/// Renders provider rows (scalar fields only) as a simple list.
class KvListView extends StatelessWidget {
  const KvListView({
    super.key,
    required this.rows,
    this.emptyText = 'কোনো তথ্য নেই',
  });

  final List<Map<String, dynamic>> rows;
  final String emptyText;

  static const _titleKeys = [
    'name',
    'title',
    'type',
    'event',
    'message',
    'device_name',
    'driver_name',
    'label',
  ];

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return EmptyState(title: emptyText);
    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: rows.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, i) {
        final row = rows[i];
        String? titleKey;
        for (final k in _titleKeys) {
          if (row[k] != null && '${row[k]}'.isNotEmpty) {
            titleKey = k;
            break;
          }
        }
        final title = titleKey != null ? '${row[titleKey]}' : 'তথ্য ${i + 1}';
        final parts = <String>[];
        for (final e in row.entries) {
          if (e.key == titleKey) continue;
          final v = e.value;
          if (v == null || v is Map || v is List) continue;
          parts.add('${e.key}: $v');
          if (parts.length >= 3) break;
        }
        return ListTile(
          title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: parts.isEmpty ? null : Text(parts.join(' • ')),
        );
      },
    );
  }
}

class _PanelLoader<T> extends StatefulWidget {
  const _PanelLoader({
    super.key,
    required this.loader,
    required this.builder,
    this.autoLoad = false,
  });

  final Future<T> Function() loader;
  final Widget Function(BuildContext context, T data) builder;
  final bool autoLoad;

  @override
  State<_PanelLoader<T>> createState() => _PanelLoaderState<T>();
}

class _PanelLoaderState<T> extends State<_PanelLoader<T>> {
  T? _data;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.autoLoad) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    }
  }

  Future<void> _load() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final data = await widget.loader();
      if (mounted) {
        setState(() {
          _data = data;
          _busy = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = gpsFnError(e);
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_busy)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_error != null)
          ErrorRetry(message: _error!, onRetry: _load)
        else if (_data != null)
          widget.builder(context, _data as T)
        else
          const EmptyState(title: 'লোড করতে বোতাম চাপুন'),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Panels
// ---------------------------------------------------------------------------

class ObjectsPanel extends StatelessWidget {
  const ObjectsPanel({
    super.key,
    required this.devices,
    required this.onSelect,
  });

  final List<DeviceMap> devices;
  final void Function(DeviceMap device) onSelect;

  @override
  Widget build(BuildContext context) {
    if (devices.isEmpty) return const EmptyState(title: 'কোনো গাড়ি নেই');
    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: devices.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, i) {
        final d = devices[i];
        final meta = statusMetaFor('${d['status'] ?? 'unknown'}');
        return ListTile(
          leading: CircleAvatar(radius: 10, backgroundColor: meta.color),
          title: Text(deviceNameOf(d)),
          subtitle: Text(
            d['speed'] == null
                ? meta.label
                : '${meta.label} • ${d['speed']} km/h',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => onSelect(d),
        );
      },
    );
  }
}

class UngroupedPanel extends StatelessWidget {
  const UngroupedPanel({
    super.key,
    required this.devices,
    required this.onSelect,
  });

  final List<DeviceMap> devices;
  final void Function(DeviceMap device) onSelect;

  @override
  Widget build(BuildContext context) {
    final ungrouped = devices
        .where((d) => d['groupId'] == null || '${d['groupId']}'.isEmpty)
        .toList();
    if (ungrouped.isEmpty) {
      return const EmptyState(
        icon: Icons.group_work_outlined,
        title: 'Ungrouped গাড়ি নেই',
      );
    }
    return ObjectsPanel(devices: ungrouped, onSelect: onSelect);
  }
}

class EventsPanel extends StatefulWidget {
  const EventsPanel({super.key, required this.service, required this.devices});

  final GpsService service;
  final List<DeviceMap> devices;

  @override
  State<EventsPanel> createState() => _EventsPanelState();
}

class _EventsPanelState extends State<EventsPanel> {
  DateTime _from = DateTime.now().subtract(const Duration(days: 7));
  DateTime _to = DateTime.now();
  String? _deviceId;
  int _tick = 0;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DeviceDropdown(
          devices: widget.devices,
          value: _deviceId,
          allLabel: 'সব গাড়ি',
          onChanged: (v) => setState(() => _deviceId = v),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: DateField(
                label: 'শুরু',
                value: _from,
                onTap: () async {
                  final picked = await pickDate(context, _from);
                  if (picked != null) setState(() => _from = picked);
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: DateField(
                label: 'শেষ',
                value: _to,
                onTap: () async {
                  final picked = await pickDate(context, _to);
                  if (picked != null) setState(() => _to = picked);
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _PanelLoader<List<Map<String, dynamic>>>(
          key: ValueKey(_tick),
          loader: () => widget.service.events(
            deviceId: _deviceId,
            from: _from,
            to: _to.add(const Duration(days: 1)),
          ),
          builder: (context, rows) => KvListView(rows: rows),
        ),
        const SizedBox(height: 12),
        NogorButton(
          label: 'Events লোড করুন',
          icon: Icons.event_note,
          onPressed: () => setState(() => _tick++),
        ),
      ],
    );
  }
}

double haversineKm(double lat1, double lng1, double lat2, double lng2) {
  const r = 6371.0;
  final dLat = (lat2 - lat1) * math.pi / 180;
  final dLng = (lng2 - lng1) * math.pi / 180;
  final a =
      math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(lat1 * math.pi / 180) *
          math.cos(lat2 * math.pi / 180) *
          math.sin(dLng / 2) *
          math.sin(dLng / 2);
  return 2 * r * math.asin(math.sqrt(a));
}

class HistoryPanel extends StatefulWidget {
  const HistoryPanel({
    super.key,
    required this.service,
    required this.devices,
    required this.initialDeviceId,
    required this.onPlay,
  });

  final GpsService service;
  final List<DeviceMap> devices;
  final String? initialDeviceId;
  final void Function(String deviceId, List<Map<String, dynamic>> points)
  onPlay;

  @override
  State<HistoryPanel> createState() => _HistoryPanelState();
}

class _HistoryPanelState extends State<HistoryPanel> {
  DateTime _from = DateTime.now().subtract(const Duration(days: 1));
  DateTime _to = DateTime.now();
  String? _deviceId;
  bool _busy = false;
  String? _error;
  String? _summary;

  @override
  void initState() {
    super.initState();
    _deviceId = widget.initialDeviceId;
  }

  Future<void> _load() async {
    final id = _deviceId;
    if (id == null || _busy) {
      if (id == null) showSnack(context, 'আগে গাড়ি বাছাই করুন', isError: true);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final points = await widget.service.historyPoints(
        id,
        _from,
        _to.add(const Duration(days: 1)),
      );
      if (!mounted) return;
      if (points.isEmpty) {
        setState(() {
          _busy = false;
          _summary = 'এই সময়ে কোনো Route পাওয়া যায়নি।';
        });
        return;
      }
      var dist = 0.0;
      for (var i = 1; i < points.length; i++) {
        final a = points[i - 1];
        final b = points[i];
        final la1 = _num(a['lat']), lo1 = _num(a['lng']);
        final la2 = _num(b['lat']), lo2 = _num(b['lng']);
        if (la1 != null && lo1 != null && la2 != null && lo2 != null) {
          dist += haversineKm(la1, lo1, la2, lo2);
        }
      }
      setState(() {
        _busy = false;
        _summary =
            'মোট পয়েন্ট: ${points.length} • আনুমানিক দূরত্ব: ${dist.toStringAsFixed(1)} km';
      });
      widget.onPlay(id, points);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = gpsFnError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DeviceDropdown(
          devices: widget.devices,
          value: _deviceId,
          onChanged: (v) => setState(() => _deviceId = v),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: DateField(
                label: 'থেকে',
                value: _from,
                onTap: () async {
                  final picked = await pickDate(context, _from);
                  if (picked != null) setState(() => _from = picked);
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: DateField(
                label: 'পর্যন্ত',
                value: _to,
                onTap: () async {
                  final picked = await pickDate(context, _to);
                  if (picked != null) setState(() => _to = picked);
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        NogorButton(
          label: 'Route দেখুন ও Play করুন',
          icon: Icons.route_outlined,
          loading: _busy,
          onPressed: _load,
        ),
        if (_error != null) ...[
          const SizedBox(height: 10),
          Text(_error!, style: const TextStyle(color: NogorColors.danger)),
        ],
        if (_summary != null) ...[const SizedBox(height: 10), Text(_summary!)],
      ],
    );
  }
}

class DashboardView extends StatefulWidget {
  const DashboardView({
    super.key,
    required this.service,
    required this.devices,
    this.initialDeviceId,
  });

  final GpsService service;
  final List<DeviceMap> devices;
  final String? initialDeviceId;

  @override
  State<DashboardView> createState() => _DashboardViewState();
}

class _DashboardViewState extends State<DashboardView> {
  String? _deviceId;
  Map<String, dynamic>? _data;
  String? _error;
  bool _busy = false;

  static const _fields = <String, (String, IconData)>{
    'totalDistance': ('মোট দূরত্ব (km)', Icons.straighten),
    'engineHours': ('Engine Hours', Icons.timer_outlined),
    'fuel': ('Fuel', Icons.local_gas_station_outlined),
    'ignition': ('Ignition', Icons.power_settings_new),
    'mileage': ('Mileage', Icons.speed),
    'idleTime': ('Idle Time', Icons.hourglass_top),
    'maxSpeed': ('সর্বোচ্চ গতি (km/h)', Icons.bolt_outlined),
  };

  @override
  void initState() {
    super.initState();
    _deviceId = widget.initialDeviceId;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didUpdateWidget(DashboardView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialDeviceId != null &&
        widget.initialDeviceId != oldWidget.initialDeviceId) {
      _deviceId = widget.initialDeviceId;
      _load();
    }
  }

  Future<void> _load() async {
    final id = _deviceId;
    if (id == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final data = await widget.service.dashboard(id);
      if (mounted) {
        setState(() {
          _data = data;
          _busy = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = gpsFnError(e);
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final summary = (_data?['summary'] as Map?)?.cast<String, dynamic>() ?? {};
    final device = (_data?['device'] as Map?)?.cast<String, dynamic>();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        DeviceDropdown(
          devices: widget.devices,
          value: _deviceId,
          onChanged: (v) {
            setState(() => _deviceId = v);
            _load();
          },
        ),
        const SizedBox(height: 12),
        if (_busy)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: CircularProgressIndicator(),
            ),
          )
        else if (_error != null)
          ErrorRetry(message: _error!, onRetry: _load)
        else if (_data != null) ...[
          if (device != null)
            Card(
              child: ListTile(
                leading: const Icon(
                  Icons.directions_car,
                  color: NogorColors.primary,
                ),
                title: Text(deviceNameOf(device)),
                subtitle: Text(
                  device['speed'] == null
                      ? statusMetaFor('${device['status']}').label
                      : '${statusMetaFor('${device['status']}').label} • ${device['speed']} km/h',
                ),
                trailing: StatusChip(
                  status: '${device['status'] ?? 'unknown'}',
                ),
              ),
            ),
          const SizedBox(height: 12),
          if (summary.isEmpty)
            const EmptyState(
              icon: Icons.dashboard_outlined,
              title: 'Dashboard তথ্য পাওয়া যায়নি',
              subtitle: 'এই গাড়ির জন্য API Dashboard data দেয়নি।',
            )
          else
            GridView.count(
              crossAxisCount: MediaQuery.sizeOf(context).width < 600 ? 2 : 4,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 1.5,
              children: [
                for (final e in _fields.entries)
                  if (summary[e.key] != null)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(e.value.$2, color: NogorColors.primary),
                            const SizedBox(height: 6),
                            Text(
                              '${summary[e.key]}',
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              e.value.$1,
                              style: const TextStyle(
                                color: NogorColors.muted,
                                fontSize: 12,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    ),
              ],
            ),
        ] else
          const EmptyState(title: 'গাড়ি বাছাই করুন'),
      ],
    );
  }
}

class SimpleDeviceListPanel extends StatefulWidget {
  const SimpleDeviceListPanel({
    super.key,
    required this.title,
    required this.service,
    required this.devices,
    required this.initialDeviceId,
    required this.loader,
  });

  final String title;
  final GpsService service;
  final List<DeviceMap> devices;
  final String? initialDeviceId;
  final Future<List<Map<String, dynamic>>> Function(
    GpsService service,
    String deviceId,
  )
  loader;

  @override
  State<SimpleDeviceListPanel> createState() => _SimpleDeviceListPanelState();
}

class _SimpleDeviceListPanelState extends State<SimpleDeviceListPanel> {
  String? _deviceId;
  int _tick = 0;

  @override
  void initState() {
    super.initState();
    _deviceId = widget.initialDeviceId;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DeviceDropdown(
          devices: widget.devices,
          value: _deviceId,
          onChanged: (v) => setState(() => _deviceId = v),
        ),
        const SizedBox(height: 12),
        _PanelLoader<List<Map<String, dynamic>>>(
          key: ValueKey(_tick),
          loader: () async {
            final id = _deviceId;
            if (id == null) {
              widget.service; // keep analyzer quiet about unused in closure
              throw Exception('আগে গাড়ি বাছাই করুন');
            }
            return widget.loader(widget.service, id);
          },
          builder: (context, rows) => KvListView(rows: rows),
        ),
        const SizedBox(height: 12),
        NogorButton(
          label: '${widget.title} লোড করুন',
          icon: Icons.download_outlined,
          onPressed: () {
            if (_deviceId == null) {
              showSnack(context, 'আগে গাড়ি বাছাই করুন', isError: true);
              return;
            }
            setState(() => _tick++);
          },
        ),
      ],
    );
  }
}

class DriversPanel extends StatelessWidget {
  const DriversPanel({super.key, required this.service});

  final GpsService service;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PanelLoader<List<Map<String, dynamic>>>(
          loader: service.drivers,
          builder: (context, rows) => KvListView(rows: rows),
        ),
        const SizedBox(height: 12),
        const _ReloadButtonHint(),
      ],
    );
  }
}

class _ReloadButtonHint extends StatelessWidget {
  const _ReloadButtonHint();

  @override
  Widget build(BuildContext context) {
    // Panel re-opens reload the loader via a fresh widget key in LiveMap.
    return const SizedBox.shrink();
  }
}

class AddressPanel extends StatefulWidget {
  const AddressPanel({super.key, required this.service, required this.onPoint});

  final GpsService service;
  final void Function(double lat, double lng, String label) onPoint;

  @override
  State<AddressPanel> createState() => _AddressPanelState();
}

class _AddressPanelState extends State<AddressPanel> {
  final _latCtrl = TextEditingController(text: '23.8103');
  final _lngCtrl = TextEditingController(text: '90.4125');
  final _searchCtrl = TextEditingController();
  String? _address;
  String? _foundLabel;
  bool _busy = false;

  @override
  void dispose() {
    _latCtrl.dispose();
    _lngCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _reverse() async {
    final lat = double.tryParse(_latCtrl.text.trim());
    final lng = double.tryParse(_lngCtrl.text.trim());
    if (lat == null || lng == null || _busy) return;
    setState(() => _busy = true);
    try {
      final a = await widget.service.addressOf(lat, lng);
      if (mounted) setState(() => _address = a ?? 'ঠিকানা পাওয়া যায়নি');
    } catch (e) {
      if (mounted) setState(() => _address = gpsFnError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _search() async {
    final q = _searchCtrl.text.trim();
    if (q.isEmpty || _busy) return;
    setState(() => _busy = true);
    try {
      final r = await widget.service.pointOf(q);
      if (!mounted) return;
      final lat = _num(r?['lat']);
      final lng = _num(r?['lng']);
      if (lat == null || lng == null) {
        setState(() => _foundLabel = 'স্থান পাওয়া যায়নি');
      } else {
        setState(() => _foundLabel = '${r?['label'] ?? q}');
        widget.onPoint(lat, lng, '${r?['label'] ?? q}');
      }
    } catch (e) {
      if (mounted) setState(() => _foundLabel = gpsFnError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Coordinate থেকে ঠিকানা',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: NogorField(controller: _latCtrl, label: 'Latitude'),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: NogorField(controller: _lngCtrl, label: 'Longitude'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        NogorButton(
          label: 'ঠিকানা খুঁজুন',
          icon: Icons.place_outlined,
          loading: _busy,
          onPressed: _reverse,
        ),
        if (_address != null) ...[const SizedBox(height: 10), Text(_address!)],
        const Divider(height: 24),
        const Text(
          'ঠিকানা খুঁজে ম্যাপে যান',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        NogorField(
          controller: _searchCtrl,
          label: 'স্থানের নাম',
          hint: 'যেমন: Gulshan, Dhaka',
          prefixIcon: Icons.search,
        ),
        const SizedBox(height: 10),
        NogorButton(
          label: 'খুঁজুন ও ম্যাপে দেখুন',
          icon: Icons.map_outlined,
          onPressed: _search,
        ),
        if (_foundLabel != null) ...[
          const SizedBox(height: 10),
          Text(_foundLabel!),
        ],
      ],
    );
  }
}

class ReportsPanel extends StatefulWidget {
  const ReportsPanel({super.key, required this.service, required this.devices});

  final GpsService service;
  final List<DeviceMap> devices;

  @override
  State<ReportsPanel> createState() => _ReportsPanelState();
}

class _ReportsPanelState extends State<ReportsPanel> {
  List<Map<String, dynamic>> _types = const [];
  String? _type;
  String _range = '7d';
  int _tick = 0;
  bool _generate = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        final types = await widget.service.reportTypes();
        if (mounted && types.isNotEmpty) {
          setState(() => _types = types);
        }
      } catch (_) {
        // fallback chips below stay available
      }
    });
  }

  (DateTime, DateTime) get _rangeDates {
    final now = DateTime.now();
    switch (_range) {
      case 'today':
        return (DateTime(now.year, now.month, now.day), now);
      case '30d':
        return (now.subtract(const Duration(days: 30)), now);
      default:
        return (now.subtract(const Duration(days: 7)), now);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fallbackTypes = _types.isEmpty
        ? const [
            {'name': 'Daily'},
            {'name': 'Weekly'},
            {'name': 'Monthly'},
          ]
        : _types;
    final (from, to) = _rangeDates;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Report ধরন', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final t in fallbackTypes)
              ChoiceChip(
                label: Text(
                  '${t['name'] ?? t['type'] ?? t['label'] ?? 'Report'}',
                ),
                selected:
                    _type == '${t['name'] ?? t['type'] ?? t['label'] ?? ''}',
                onSelected: (_) => setState(
                  () => _type = '${t['name'] ?? t['type'] ?? t['label'] ?? ''}',
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _range,
          decoration: const InputDecoration(labelText: 'সময়সীমা'),
          items: const [
            DropdownMenuItem(value: 'today', child: Text('আজ')),
            DropdownMenuItem(value: '7d', child: Text('গত ৭ দিন')),
            DropdownMenuItem(value: '30d', child: Text('গত ৩০ দিন')),
          ],
          onChanged: (v) => setState(() => _range = v ?? '7d'),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: NogorButton(
                label: 'Report দেখুন',
                icon: Icons.assessment_outlined,
                expand: false,
                onPressed: () {
                  _generate = false;
                  setState(() => _tick++);
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: NogorButton(
                label: 'Report তৈরি করুন',
                icon: Icons.picture_as_pdf_outlined,
                expand: false,
                onPressed: () {
                  _generate = true;
                  setState(() => _tick++);
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _PanelLoader<List<Map<String, dynamic>>>(
          key: ValueKey(_tick),
          loader: () => _generate
              ? widget.service.generateReport(type: _type, from: from, to: to)
              : widget.service.reports(type: _type, from: from, to: to),
          builder: (context, rows) => KvListView(
            rows: rows,
            emptyText: _tick == 0
                ? 'Report লোড করতে বোতাম চাপুন'
                : 'কোনো Report নেই',
          ),
        ),
      ],
    );
  }
}

class SharingPanel extends StatefulWidget {
  const SharingPanel({
    super.key,
    required this.service,
    required this.devices,
    required this.initialDeviceId,
  });

  final GpsService service;
  final List<DeviceMap> devices;
  final String? initialDeviceId;

  @override
  State<SharingPanel> createState() => _SharingPanelState();
}

class _SharingPanelState extends State<SharingPanel> {
  String? _deviceId;
  int _hours = 24;
  bool _busy = false;
  String? _resultText;
  String? _link;
  Map<String, dynamic>? _resultMap;
  int _listTick = 0;

  @override
  void initState() {
    super.initState();
    _deviceId = widget.initialDeviceId;
  }

  Future<void> _create() async {
    final id = _deviceId;
    if (id == null || _busy) {
      if (id == null) showSnack(context, 'আগে গাড়ি বাছাই করুন', isError: true);
      return;
    }
    setState(() => _busy = true);
    try {
      final res = await widget.service.createShare(id, _hours);
      if (!mounted) return;
      String? link;
      if (res != null) {
        for (final v in res.values) {
          if (v is String && v.startsWith('http')) {
            link = v;
            break;
          }
        }
      }
      setState(() {
        _resultMap = res;
        _link = link;
        _resultText = link != null
            ? 'Share link তৈরি হয়েছে। মেয়াদ: $_hours ঘণ্টা।'
            : 'সার্ভার থেকে উত্তর এসেছে, কিন্তু link field পাওয়া যায়নি।';
        _busy = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _resultText = gpsFnError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DeviceDropdown(
          devices: widget.devices,
          value: _deviceId,
          onChanged: (v) => setState(() => _deviceId = v),
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField<int>(
          initialValue: _hours,
          decoration: const InputDecoration(labelText: 'মেয়াদ (ঘণ্টা)'),
          items: const [
            DropdownMenuItem(value: 1, child: Text('১ ঘণ্টা')),
            DropdownMenuItem(value: 6, child: Text('৬ ঘণ্টা')),
            DropdownMenuItem(value: 24, child: Text('২৪ ঘণ্টা')),
            DropdownMenuItem(value: 168, child: Text('৭ দিন')),
            DropdownMenuItem(value: 720, child: Text('৩০ দিন')),
          ],
          onChanged: (v) => setState(() => _hours = v ?? 24),
        ),
        const SizedBox(height: 12),
        NogorButton(
          label: 'Share Link তৈরি করুন',
          icon: Icons.link,
          loading: _busy,
          onPressed: _create,
        ),
        if (_resultText != null) ...[
          const SizedBox(height: 10),
          Text(_resultText!),
        ],
        if (_link != null) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: SelectableText(
                  _link!,
                  style: const TextStyle(color: NogorColors.primary),
                ),
              ),
              IconButton(
                tooltip: 'কপি করুন',
                icon: const Icon(Icons.copy),
                onPressed: () => copyToClipboard(context, _link!),
              ),
            ],
          ),
        ],
        if (_resultMap != null && _link == null)
          KvListView(rows: [_resultMap!]),
        const Divider(height: 24),
        const Text(
          'আগের Sharing তালিকা',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        _PanelLoader<List<Map<String, dynamic>>>(
          key: ValueKey(_listTick),
          loader: widget.service.sharingList,
          builder: (context, rows) => KvListView(rows: rows),
        ),
        const SizedBox(height: 12),
        NogorButton(
          label: 'Sharing তালিকা লোড করুন',
          icon: Icons.list_alt,
          onPressed: () => setState(() => _listTick++),
        ),
      ],
    );
  }
}

class CommandPanel extends StatefulWidget {
  const CommandPanel({
    super.key,
    required this.service,
    required this.devices,
    required this.initialDeviceId,
  });

  final GpsService service;
  final List<DeviceMap> devices;
  final String? initialDeviceId;

  @override
  State<CommandPanel> createState() => _CommandPanelState();
}

class _CommandPanelState extends State<CommandPanel> {
  String? _deviceId;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _deviceId = widget.initialDeviceId;
  }

  DeviceMap? get _selected {
    for (final d in widget.devices) {
      if (deviceIdOf(d) == _deviceId) return d;
    }
    return null;
  }

  Future<void> _send(String command) async {
    final dev = _selected;
    if (dev == null || _busy) return;
    final deviceId = deviceIdOf(dev);

    // Re-enter GPS password (fresh proof) before any engine command.
    final passCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final confirmedPass = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('GPS Password দিন'),
        content: Form(
          key: formKey,
          child: PasswordField(
            controller: passCtrl,
            label: 'GPS Password',
            validator: requiredValidator,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('বাতিল'),
          ),
          TextButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.of(ctx).pop(true);
              }
            },
            child: const Text('নিশ্চিত করুন'),
          ),
        ],
      ),
    );
    if (confirmedPass != true || !mounted) return;

    final ok = await showConfirmDialog(
      context,
      title: command == 'engine_off'
          ? 'Engine OFF পাঠাবেন?'
          : 'Engine ON পাঠাবেন?',
      body:
          '${deviceNameOf(dev)} গাড়িতে ${command == 'engine_off' ? 'Engine OFF' : 'Engine ON'} command পাঠানো হবে।',
      confirmLabel: 'পাঠান',
      danger: command == 'engine_off',
    );
    if (!ok || !mounted) return;

    setState(() => _busy = true);
    try {
      // Refresh the GPS session with the re-entered password first.
      final model = context.read<AppModel>();
      String username = '';
      final creds = await FirestoreService.getDoc(
        'gps_credentials/${model.uid}',
      );
      username = (creds?['username'] as String?) ?? '';
      await widget.service.login(username, passCtrl.text);

      final res = await widget.service.sendCommand(deviceId, command);
      if (!mounted) return;
      final confirmed = res['confirmed'] == true;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Command পাঠানো হয়েছে'),
          content: Text(
            confirmed
                ? 'ডিভাইস থেকে নিশ্চিতকরণ পাওয়া গেছে।'
                : 'Command পাঠানো হয়েছে, তবে নিশ্চিতকরণ পাওয়া যায়নি। কিছুক্ষণ পর গাড়ির অবস্থা দেখুন।',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('ঠিক আছে'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) showSnack(context, gpsFnError(e), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
      passCtrl.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final dev = _selected;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DeviceDropdown(
          devices: widget.devices,
          value: _deviceId,
          onChanged: (v) => setState(() => _deviceId = v),
        ),
        const SizedBox(height: 10),
        if (dev != null)
          Text(
            'অবস্থা: ${statusMetaFor('${dev['status'] ?? 'unknown'}').label}'
            '${dev['speed'] != null ? ' • গতি ${dev['speed']} km/h' : ''}',
          ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: NogorColors.danger.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Text(
            'Engine command শুধু গাড়ি স্থির (Speed 0) ও তথ্য টাটকা থাকলেই পাঠানো যাবে। Password আবার চাওয়া হবে।',
            style: TextStyle(fontSize: 13),
          ),
        ),
        const SizedBox(height: 12),
        NogorButton(
          label: 'Engine OFF পাঠান',
          icon: Icons.power_settings_new,
          color: NogorColors.danger,
          loading: _busy,
          onPressed: _deviceId == null ? null : () => _send('engine_off'),
        ),
        const SizedBox(height: 10),
        NogorButton(
          label: 'Engine ON পাঠান',
          icon: Icons.power_settings_new,
          color: NogorColors.success,
          loading: _busy,
          onPressed: _deviceId == null ? null : () => _send('engine_on'),
        ),
      ],
    );
  }
}
