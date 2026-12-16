import 'package:material_ui/material_ui.dart';

import '../../core/services/gps_service.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'gps_panels.dart';

/// Left-side GPS Tracker panel (modelled on the provider website's
/// objects sidebar): 7 colour-coded status counter cards, an
/// Objects/Events/History tab bar, a search + actions row, and a
/// grouped, collapsible object list with live device data (the parent
/// screen polls devices every 15s and rebuilds this panel).
class GpsTrackerPanel extends StatefulWidget {
  const GpsTrackerPanel({
    super.key,
    required this.devices,
    required this.service,
    required this.filter,
    required this.selectedId,
    required this.onFilterChanged,
    required this.onSelectDevice,
    required this.onOpenDashboard,
    required this.onOpenPanel,
    required this.onPlayHistory,
    required this.onFitChecked,
  });

  final List<DeviceMap> devices;
  final GpsService service;
  final String filter;
  final String? selectedId;
  final ValueChanged<String> onFilterChanged;
  final void Function(DeviceMap device) onSelectDevice;
  final void Function(String deviceId) onOpenDashboard;
  final void Function(String panelKey, String deviceId) onOpenPanel;
  final void Function(String deviceId, List<Map<String, dynamic>> points)
  onPlayHistory;
  final void Function(Set<String> ids) onFitChecked;

  @override
  State<GpsTrackerPanel> createState() => _GpsTrackerPanelState();
}

const Color _kTabBarBlue = Color(0xFF1B3A6B);
const Color _kGroupBlue = Color(0xFF24457A);

({String label, Color bg, Color fg, Color dot}) _statusStyle(String status) {
  switch (status) {
    case 'move':
      return (
        label: 'Move',
        bg: const Color(0xFF16A34A),
        fg: Colors.white,
        dot: const Color(0xFF16A34A),
      );
    case 'idle':
      return (
        label: 'Idle',
        bg: const Color(0xFFF59E0B),
        fg: Colors.white,
        dot: const Color(0xFFF59E0B),
      );
    case 'stop':
      return (
        label: 'Stop',
        bg: const Color(0xFFDC2626),
        fg: Colors.white,
        dot: const Color(0xFFDC2626),
      );
    case 'offline':
      return (
        label: 'Offline',
        bg: const Color(0xFF6B7280),
        fg: Colors.white,
        dot: const Color(0xFF9CA3AF),
      );
    case 'inactive':
      return (
        label: 'Inactive',
        bg: const Color(0xFFDDD6FE),
        fg: const Color(0xFF4C1D95),
        dot: const Color(0xFF8B5CF6),
      );
    case 'never':
      return (
        label: 'Never connected',
        bg: const Color(0xFFFEF3C7),
        fg: const Color(0xFF92400E),
        dot: const Color(0xFFDC2626),
      );
    default:
      return (
        label: 'Unknown',
        bg: const Color(0xFF64748B),
        fg: Colors.white,
        dot: const Color(0xFF64748B),
      );
  }
}

/// Effective status for counting/filtering: server status first, with a
/// client-side fallback derivation when it is missing/unknown.
String trackerStatusOf(DeviceMap d) {
  final s = '${d['status'] ?? 'unknown'}'.trim().toLowerCase();
  if (s.isNotEmpty && s != 'unknown') return s;
  final lat = (d['lat'] as num?)?.toDouble();
  final lng = (d['lng'] as num?)?.toDouble();
  if (lat == null || lng == null) return 'never';
  final lu = DateTime.tryParse('${d['lastUpdate'] ?? ''}');
  if (lu != null && DateTime.now().difference(lu.toLocal()).inMinutes > 30) {
    return 'offline';
  }
  final speed = (d['speed'] as num?)?.toDouble() ?? 0;
  if (speed > 0) return 'move';
  if (d['engineOn'] == false) return 'stop';
  return 'idle';
}

double? _speedOf(DeviceMap d) {
  final v = d['speed'];
  if (v is num) return v.toDouble();
  return double.tryParse('$v');
}

class _GpsTrackerPanelState extends State<GpsTrackerPanel> {
  String _tab = 'objects';
  String _query = '';
  bool _compact = false;
  final Set<String> _checked = {};
  final Set<String> _collapsed = {};

  static const List<String> _cardKeys = [
    'all',
    'move',
    'idle',
    'stop',
    'offline',
    'inactive',
    'never',
  ];

  Map<String, int> get _counts {
    final c = <String, int>{for (final k in _cardKeys) k: 0};
    c['all'] = widget.devices.length;
    for (final d in widget.devices) {
      final s = trackerStatusOf(d);
      if (c.containsKey(s)) c[s] = c[s]! + 1;
    }
    return c;
  }

  List<DeviceMap> get _visible {
    var list = widget.devices;
    if (widget.filter != 'all') {
      list = list.where((d) => trackerStatusOf(d) == widget.filter).toList();
    }
    final q = _query.trim().toLowerCase();
    if (q.isNotEmpty) {
      list = list.where((d) {
        final hay = [
          deviceNameOf(d),
          '${d['imei'] ?? ''}',
          deviceIdOf(d),
          '${d['groupId'] ?? ''}',
        ].join(' ').toLowerCase();
        return hay.contains(q);
      }).toList();
    }
    return list;
  }

  String _groupKey(DeviceMap d) {
    final g = '${d['groupId'] ?? ''}'.trim();
    return (g.isEmpty || g == '0') ? 'ungrouped' : g;
  }

  String _groupTitle(String key, List<DeviceMap> members) {
    if (key == 'ungrouped') return 'Ungrouped';
    for (final d in members) {
      final t = '${d['groupTitle'] ?? d['groupName'] ?? ''}'.trim();
      if (t.isNotEmpty) return t;
    }
    return 'Group $key';
  }

  String _subStatus(DeviceMap d, String status) {
    if (status == 'never') return 'Not connected';
    final label = _statusStyle(status).label;
    final lu = '${d['lastUpdate'] ?? ''}'.trim();
    if (lu.isNotEmpty) {
      final short = lu.length > 16 ? lu.substring(0, 16) : lu;
      return '$label • $short';
    }
    return label;
  }

  void _toggleChecked(String id, bool? value) {
    setState(() {
      if (value == true) {
        _checked.add(id);
      } else {
        _checked.remove(id);
      }
    });
  }

  Widget _statusCards() {
    final counts = _counts;
    return Container(
      color: _kTabBarBlue,
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (var i = 0; i < _cardKeys.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              _card(_cardKeys[i], counts[_cardKeys[i]] ?? 0),
            ],
          ],
        ),
      ),
    );
  }

  Widget _card(String key, int count) {
    final style = key == 'all'
        ? (
            label: 'All',
            bg: const Color(0xFF2563EB),
            fg: Colors.white,
            dot: const Color(0xFF2563EB),
          )
        : _statusStyle(key);
    final selected = widget.filter == key;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => widget.onFilterChanged(key),
      child: Container(
        width: 66,
        height: 64,
        decoration: BoxDecoration(
          color: style.bg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? Colors.white : Colors.transparent,
            width: 2.5,
          ),
          boxShadow: selected
              ? const [BoxShadow(color: Colors.black38, blurRadius: 6)]
              : null,
        ),
        child: Stack(
          children: [
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$count',
                    style: TextStyle(
                      color: style.fg,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      height: 1.1,
                    ),
                  ),
                  Text(
                    style.label,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: style.fg,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      height: 1.05,
                    ),
                  ),
                ],
              ),
            ),
            if (selected)
              Positioned(
                top: 4,
                right: 4,
                child: Icon(Icons.check_circle, size: 15, color: style.fg),
              ),
          ],
        ),
      ),
    );
  }

  Widget _tabBar() {
    Widget tab(String key, String label, IconData icon) {
      final active = _tab == key;
      return Expanded(
        child: InkWell(
          onTap: () => setState(() => _tab = key),
          child: Container(
            height: 46,
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: active ? const Color(0xFF38BDF8) : Colors.transparent,
                  width: 3,
                ),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 17,
                  color: active ? Colors.white : Colors.white60,
                ),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    color: active ? Colors.white : Colors.white60,
                    fontSize: 14,
                    fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      color: _kTabBarBlue,
      child: Row(
        children: [
          tab('objects', 'Objects', Icons.list),
          tab('events', 'Events', Icons.event_note_outlined),
          tab('history', 'History', Icons.history),
        ],
      ),
    );
  }

  Widget _searchRow() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 4),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              onChanged: (v) => setState(() => _query = v),
              decoration: InputDecoration(
                hintText: 'Search objects…',
                isDense: true,
                prefixIcon: const Icon(Icons.search, size: 20),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close, size: 18),
                        tooltip: 'Clear search',
                        onPressed: () => setState(() => _query = ''),
                      ),
                filled: true,
                fillColor: NogorColors.surface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(
                    color: NogorColors.muted.withValues(alpha: 0.35),
                  ),
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: _compact ? 'স্বাভাবিক লিস্ট' : 'কমপ্যাক্ট লিস্ট',
            onPressed: () => setState(() => _compact = !_compact),
            icon: Icon(_compact ? Icons.view_list : Icons.view_module),
            style: IconButton.styleFrom(
              backgroundColor: NogorColors.muted.withValues(alpha: 0.15),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: 'নতুন ডিভাইস যোগ',
            onPressed: () => showSnack(
              context,
              'নতুন ডিভাইস যোগ করতে অ্যাডমিনের সাথে যোগাযোগ করুন',
            ),
            icon: const Icon(Icons.add, color: Colors.white),
            style: IconButton.styleFrom(
              backgroundColor: const Color(0xFF374151),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _groupHeader(
    String key,
    String title,
    List<DeviceMap> members,
    bool collapsed,
  ) {
    final ids = members.map(deviceIdOf).toList();
    final checkedCount = ids.where(_checked.contains).length;
    final bool? headerValue = checkedCount == 0
        ? false
        : (checkedCount == ids.length ? true : null);
    return Container(
      height: 42,
      color: _kGroupBlue,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        children: [
          Checkbox(
            value: headerValue,
            onChanged: (v) {
              setState(() {
                if (v == true) {
                  _checked.addAll(ids);
                } else {
                  _checked.removeWhere(ids.contains);
                }
              });
            },
            visualDensity: VisualDensity.compact,
            checkColor: _kGroupBlue,
            fillColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.selected)
                  ? Colors.white
                  : Colors.white70,
            ),
          ),
          Expanded(
            child: Text(
              '$title (${members.length})',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 14,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          IconButton(
            tooltip: collapsed ? 'খুলুন' : 'বন্ধ করুন',
            onPressed: () => setState(() {
              if (collapsed) {
                _collapsed.remove(key);
              } else {
                _collapsed.add(key);
              }
            }),
            icon: Icon(
              collapsed ? Icons.add : Icons.remove,
              color: Colors.white,
              size: 20,
            ),
            visualDensity: VisualDensity.compact,
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert, color: Colors.white, size: 20),
            onSelected: (v) {
              setState(() {
                switch (v) {
                  case 'expand-all':
                    _collapsed.removeWhere(
                      (k) => _visible.map(_groupKey).contains(k),
                    );
                  case 'collapse-all':
                    _collapsed.addAll(_visible.map(_groupKey).toSet());
                  case 'select-group':
                    _checked.addAll(ids);
                  case 'clear':
                    _checked.removeWhere(ids.contains);
                }
              });
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'expand-all', child: Text('সব গ্রুপ খুলুন')),
              PopupMenuItem(
                value: 'collapse-all',
                child: Text('সব গ্রুপ বন্ধ করুন'),
              ),
              PopupMenuItem(
                value: 'select-group',
                child: Text('সব নির্বাচন করুন'),
              ),
              PopupMenuItem(
                value: 'clear',
                child: Text('নির্বাচন পরিষ্কার করুন'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _objectRow(DeviceMap d) {
    final id = deviceIdOf(d);
    final status = trackerStatusOf(d);
    final style = _statusStyle(status);
    final speed = _speedOf(d);
    final selected = widget.selectedId == id;
    return InkWell(
      onTap: () => widget.onSelectDevice(d),
      child: Container(
        color: selected
            ? NogorColors.primary.withValues(alpha: 0.08)
            : NogorColors.surface,
        padding: EdgeInsets.symmetric(
          horizontal: 6,
          vertical: _compact ? 5 : 9,
        ),
        child: Row(
          children: [
            Checkbox(
              value: _checked.contains(id),
              onChanged: (v) => _toggleChecked(id, v),
              visualDensity: VisualDensity.compact,
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    deviceNameOf(d),
                    style: TextStyle(
                      color: NogorColors.primary,
                      fontSize: _compact ? 13 : 15,
                      fontWeight: FontWeight.w700,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (!_compact)
                    Text(
                      _subStatus(d, status),
                      style: const TextStyle(
                        color: NogorColors.muted,
                        fontSize: 12,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
            Text(
              '${speed == null ? 0 : speed.round()} kph',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: NogorColors.text,
              ),
            ),
            const SizedBox(width: 10),
            Container(
              width: 11,
              height: 11,
              decoration: BoxDecoration(
                color: style.dot,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 1.5),
              ),
            ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert, size: 20),
              onSelected: (v) {
                switch (v) {
                  case 'dashboard':
                    widget.onOpenDashboard(id);
                  case 'history':
                    widget.onOpenPanel('history', id);
                  case 'share':
                    widget.onOpenPanel('sharing', id);
                  case 'command':
                    widget.onOpenPanel('command', id);
                  case 'center':
                    widget.onSelectDevice(d);
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'dashboard', child: Text('Dashboard')),
                PopupMenuItem(value: 'history', child: Text('History')),
                PopupMenuItem(value: 'share', child: Text('Share')),
                PopupMenuItem(value: 'command', child: Text('Engine Command')),
                PopupMenuItem(value: 'center', child: Text('মানচিত্রে দেখুন')),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _objectsBody() {
    final visible = _visible;
    if (widget.devices.isEmpty) {
      return const Expanded(
        child: EmptyState(
          icon: Icons.directions_car_outlined,
          title: 'কোনো গাড়ি নেই',
        ),
      );
    }
    if (visible.isEmpty) {
      return const Expanded(
        child: EmptyState(
          icon: Icons.search_off,
          title: 'কোনো অবজেক্ট পাওয়া যায়নি',
          subtitle: 'অন্য স্ট্যাটাস বা সার্চ শব্দ চেষ্টা করুন',
        ),
      );
    }
    final groups = <String, List<DeviceMap>>{};
    for (final d in visible) {
      groups.putIfAbsent(_groupKey(d), () => []).add(d);
    }
    final keys = groups.keys.toList()
      ..sort((a, b) {
        if (a == 'ungrouped') return -1;
        if (b == 'ungrouped') return 1;
        return _groupTitle(a, groups[a]!).compareTo(_groupTitle(b, groups[b]!));
      });
    for (final members in groups.values) {
      members.sort((a, b) => deviceNameOf(a).compareTo(deviceNameOf(b)));
    }

    final children = <Widget>[];
    for (final key in keys) {
      final members = groups[key]!;
      final collapsed = _collapsed.contains(key);
      children.add(
        _groupHeader(key, _groupTitle(key, members), members, collapsed),
      );
      if (!collapsed) {
        for (var i = 0; i < members.length; i++) {
          children.add(_objectRow(members[i]));
          if (i != members.length - 1) {
            children.add(
              Divider(
                height: 1,
                indent: 46,
                color: NogorColors.muted.withValues(alpha: 0.18),
              ),
            );
          }
        }
      }
    }

    return Expanded(
      child: ListView(padding: EdgeInsets.zero, children: children),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _statusCards(),
        _tabBar(),
        if (_tab == 'objects') ...[
          _searchRow(),
          _objectsBody(),
          if (_checked.isNotEmpty)
            Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(
                    color: NogorColors.muted.withValues(alpha: 0.25),
                  ),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${_checked.length}টি নির্বাচিত',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() => _checked.clear()),
                    child: const Text('পরিষ্কার'),
                  ),
                  FilledButton.icon(
                    onPressed: () =>
                        widget.onFitChecked(Set<String>.from(_checked)),
                    icon: const Icon(Icons.my_location, size: 18),
                    label: const Text('মানচিত্রে দেখুন'),
                  ),
                ],
              ),
            ),
        ] else if (_tab == 'events')
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(14),
              child: EventsPanel(
                service: widget.service,
                devices: widget.devices,
              ),
            ),
          )
        else
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(14),
              child: HistoryPanel(
                service: widget.service,
                devices: widget.devices,
                initialDeviceId: widget.selectedId,
                onPlay: widget.onPlayHistory,
              ),
            ),
          ),
      ],
    );
  }
}
