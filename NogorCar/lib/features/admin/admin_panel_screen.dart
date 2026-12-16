import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../core/app_model.dart';
import '../../core/constants.dart';
import '../../core/services/auth_service.dart';
import '../../core/services/firestore_service.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

const List<String> _tabLabels = [
  'GPS আবেদন',
  'Auction',
  'Referral',
  'Users',
  'Popup/Notice/Reminder',
  'Price & bKash',
  'GPS Members',
  'GPS Tools',
];

Future<bool> _adminCall(
  BuildContext context,
  String fn,
  Map<String, dynamic> data, {
  String okMessage = 'সম্পন্ন হয়েছে',
}) async {
  try {
    await FirestoreService.callFn(fn, data);
    if (context.mounted) showSnack(context, okMessage);
    return true;
  } catch (e) {
    if (context.mounted) {
      showSnack(context, AuthService.fnError(e), isError: true);
    }
    return false;
  }
}

Future<String?> _reasonDialog(
  BuildContext context, {
  required String title,
  String hint = 'কারণ লিখুন',
}) async {
  final ctrl = TextEditingController();
  final result = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: ctrl,
        decoration: InputDecoration(hintText: hint),
        maxLines: 3,
        autofocus: true,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('বাতিল'),
        ),
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
          child: const Text('নিশ্চিত করুন'),
        ),
      ],
    ),
  );
  ctrl.dispose();
  if (result == null || result.isEmpty) return null;
  return result;
}

class _UserMobileText extends StatelessWidget {
  const _UserMobileText(this.uid);

  final String uid;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, dynamic>?>(
      future: FirestoreService.getDoc('users/$uid'),
      builder: (context, snap) {
        final user = snap.data;
        if (user == null) {
          return Text(
            'uid: ${uid.substring(0, uid.length > 10 ? 10 : uid.length)}…',
          );
        }
        final mobile = user['mobile'] as String?;
        final blocked = user['blocked'] == true;
        return Text(
          '${user['name'] ?? ''} • ${mobile ?? ''}${blocked ? ' • BLOCKED' : ''}',
          style: TextStyle(
            color: blocked ? NogorColors.danger : null,
            fontWeight: blocked ? FontWeight.w700 : null,
          ),
        );
      },
    );
  }
}

class AdminPanelScreen extends StatefulWidget {
  const AdminPanelScreen({super.key});

  @override
  State<AdminPanelScreen> createState() => _AdminPanelScreenState();
}

class _AdminPanelScreenState extends State<AdminPanelScreen> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final model = context.watch<AppModel>();
    if (!model.isLoggedIn) {
      return EmptyState(
        icon: Icons.admin_panel_settings_outlined,
        title: 'Admin লগইন দরকার',
        subtitle: 'Admin Panel খুলতে Admin হিসেবে লগইন করুন।',
        actionLabel: 'Admin Login',
        onAction: () => model.go(AppRoute.adminLogin),
      );
    }
    if (!model.isAdmin) {
      return EmptyState(
        icon: Icons.lock_outline,
        title: 'অনুমতি নেই',
        subtitle:
            'এই অ্যাকাউন্ট Admin নয়। Admin username/password দিয়ে লগইন করুন।',
        actionLabel: 'Admin Login',
        onAction: () => model.go(AppRoute.adminLogin),
      );
    }

    return Column(
      children: [
        SizedBox(
          height: 52,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            itemCount: _tabLabels.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, i) => ChoiceChip(
              label: Text(_tabLabels[i]),
              selected: _tab == i,
              onSelected: (_) => setState(() => _tab = i),
            ),
          ),
        ),
        const Divider(height: 1),
        Expanded(child: _tabBody(model)),
      ],
    );
  }

  Widget _tabBody(AppModel model) {
    switch (_tab) {
      case 0:
        return const _GpsApplicationsTab();
      case 1:
        return const _AuctionTab();
      case 2:
        return const _ReferralsTab();
      case 3:
        return const _UsersTab();
      case 4:
        return const _PopupNoticeTab();
      case 5:
        return const _PriceTab();
      case 6:
        return const _GpsMembersTab();
      default:
        return const _ToolsTab();
    }
  }
}

Query<Map<String, dynamic>> _appsQuery(String type) => FirestoreService.db
    .collection('applications')
    .where('type', isEqualTo: type)
    .orderBy('submittedAt', descending: true)
    .limit(100);

class _GpsApplicationsTab extends StatelessWidget {
  const _GpsApplicationsTab();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _appsQuery('gps').snapshots(),
      builder: (context, snap) {
        if (snap.hasError) {
          return const ErrorRetry(message: 'আবেদন লোড করা যায়নি।');
        }
        if (!snap.hasData) return const SkeletonCardList();
        final docs = snap.data!.docs;
        if (docs.isEmpty) {
          return const EmptyState(
            icon: Icons.gps_fixed,
            title: 'কোনো GPS আবেদন নেই',
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: docs.length,
          separatorBuilder: (_, _) => const SizedBox(height: 12),
          itemBuilder: (context, i) {
            final app = FirestoreService.withId(docs[i]);
            final status = '${app['status'] ?? 'pending'}';
            final submitted = FirestoreService.tsToDate(app['submittedAt']);
            final overdue =
                status == 'pending' &&
                submitted != null &&
                DateTime.now().difference(submitted).inHours >= 24;
            return Card(
              color: overdue
                  ? NogorColors.danger.withValues(alpha: 0.06)
                  : null,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${app['carName'] ?? 'GPS'}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                            ),
                          ),
                        ),
                        StatusChip(status: status),
                        if (overdue) ...[
                          const SizedBox(width: 6),
                          const Chip(
                            avatar: Icon(
                              Icons.warning_amber,
                              size: 15,
                              color: NogorColors.danger,
                            ),
                            label: Text('২৪ ঘণ্টা+'),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 6),
                    _UserMobileText('${app['uid']}'),
                    Text(
                      'bKash: ${app['bkashNumber'] ?? ''} • Txn: ${app['transactionId'] ?? ''} • ${fmtTaka(app['amount'])}',
                    ),
                    if (submitted != null)
                      Text(
                        'জমা: ${fmtDateTimeBn(submitted)}',
                        style: const TextStyle(color: NogorColors.muted),
                      ),
                    if (app['deviceId'] != null)
                      Text('Device: ${app['deviceId']}'),
                    if (status == 'rejected')
                      Text(
                        'কারণ: ${app['rejectReason'] ?? ''}',
                        style: const TextStyle(color: NogorColors.danger),
                      ),
                    const SizedBox(height: 10),
                    if (status == 'pending')
                      Row(
                        children: [
                          Expanded(
                            child: NogorButton(
                              label: 'Approve',
                              icon: Icons.check,
                              expand: false,
                              onPressed: () => _adminCall(
                                context,
                                'adminApproveGps',
                                {'appId': app['id']},
                                okMessage: 'অনুমোদন করা হয়েছে',
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: NogorButton(
                              label: 'Reject',
                              icon: Icons.close,
                              color: NogorColors.danger,
                              expand: false,
                              onPressed: () async {
                                final reason = await _reasonDialog(
                                  context,
                                  title: 'আবেদন Reject করুন',
                                );
                                if (reason == null || !context.mounted) return;
                                await _adminCall(
                                  context,
                                  'adminRejectApplication',
                                  {'appId': app['id'], 'reason': reason},
                                  okMessage: 'Reject করা হয়েছে',
                                );
                              },
                            ),
                          ),
                        ],
                      )
                    else if (status == 'approved' || status == 'active')
                      NogorButton(
                        label: status == 'active'
                            ? 'Renew / Run করুন'
                            : 'Run করুন',
                        icon: Icons.play_arrow,
                        expand: false,
                        onPressed: () => showAdminRunDialog(context, app),
                      )
                    else if (status == 'expired' && app['deviceId'] != null)
                      const Text(
                        'কাজ: autofastgps panel-এ এই device/account বন্ধ করুন।',
                        style: TextStyle(color: NogorColors.danger),
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

Future<void> showAdminRunDialog(
  BuildContext context,
  Map<String, dynamic> app,
) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _RunDialog(app: app),
  );
}

class _RunDialog extends StatefulWidget {
  const _RunDialog({required this.app});

  final Map<String, dynamic> app;

  @override
  State<_RunDialog> createState() => _RunDialogState();
}

class _RunDialogState extends State<_RunDialog> {
  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  List<Map<String, dynamic>> _devices = const [];
  String? _deviceId;
  bool _verifying = false;
  bool _running = false;
  String? _error;
  bool _seeded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        final creds = await FirestoreService.getDoc(
          'gps_credentials/${widget.app['uid']}',
        );
        if (!mounted || _seeded) return;
        _seeded = true;
        setState(() {
          _userCtrl.text = (creds?['username'] as String?) ?? '';
          _passCtrl.text = (creds?['password'] as String?) ?? '';
        });
        if (_userCtrl.text.isNotEmpty && _passCtrl.text.isNotEmpty) {
          _verify();
        }
      } catch (_) {}
    });
  }

  @override
  void dispose() {
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    if (_verifying) return;
    setState(() {
      _verifying = true;
      _error = null;
    });
    try {
      final res = await FirestoreService.callFn('adminListGpsDevices', {
        'username': _userCtrl.text.trim(),
        'password': _passCtrl.text,
      });
      final list = (res?['devices'] as List?) ?? const [];
      final devices = list
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      if (!mounted) return;
      setState(() {
        _devices = devices;
        _verifying = false;
        final current = '${widget.app['deviceId'] ?? ''}';
        _deviceId = devices.any((d) => '${d['id']}' == current)
            ? current
            : (devices.isNotEmpty ? '${devices.first['id']}' : null);
        if (devices.isEmpty) _error = 'এই account-এ কোনো ডিভাইস পাওয়া যায়নি।';
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _verifying = false;
          _error = AuthService.fnError(e);
        });
      }
    }
  }

  Future<void> _run() async {
    if (_running || _deviceId == null) return;
    setState(() => _running = true);
    try {
      final res = await FirestoreService.callFn('adminRunGps', {
        'appId': widget.app['id'],
        'deviceId': _deviceId,
        'gpsUsername': _userCtrl.text.trim(),
        'gpsPassword': _passCtrl.text,
      });
      if (!mounted) return;
      final expiry = res?['expiresAt'] as String?;
      Navigator.of(context).pop();
      if (context.mounted) {
        showSnack(
          context,
          expiry == null
              ? 'Run সম্পন্ন হয়েছে'
              : 'Run সম্পন্ন — মেয়াদ শেষ: ${expiry.substring(0, 10)}',
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _running = false;
          _error = AuthService.fnError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('GPS Run করুন'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('গাড়ি: ${widget.app['carName'] ?? ''}'),
            const SizedBox(height: 4),
            _UserMobileText('${widget.app['uid']}'),
            const SizedBox(height: 12),
            NogorField(
              controller: _userCtrl,
              label: 'GPS Username (Admin তৈরি করেছেন)',
              prefixIcon: Icons.person_outline,
            ),
            const SizedBox(height: 10),
            PasswordField(controller: _passCtrl, label: 'GPS Password'),
            const SizedBox(height: 12),
            NogorButton(
              label: 'ডিভাইস যাচাই করুন',
              icon: Icons.search,
              loading: _verifying,
              expand: false,
              onPressed: _verify,
            ),
            const SizedBox(height: 12),
            if (_devices.isNotEmpty)
              DropdownButtonFormField<String>(
                initialValue: _deviceId,
                decoration: const InputDecoration(
                  labelText: 'Device বাছাই করুন',
                ),
                items: _devices
                    .map(
                      (d) => DropdownMenuItem(
                        value: '${d['id']}',
                        child: Text(
                          '${d['name'] ?? d['id']} (${d['status'] ?? ''})',
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (v) => setState(() => _deviceId = v),
              ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: const TextStyle(color: NogorColors.danger)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _running ? null : () => Navigator.of(context).pop(),
          child: const Text('বাতিল'),
        ),
        TextButton(
          onPressed: (_running || _deviceId == null) ? null : _run,
          child: Text(_running ? 'Run হচ্ছে…' : 'Run দিন'),
        ),
      ],
    );
  }
}

class _AuctionTab extends StatelessWidget {
  const _AuctionTab();

  Future<void> _notFoundDialog(
    BuildContext context,
    Map<String, dynamic> app,
  ) async {
    String refundStatus = 'pending';
    final noteCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Not Found করুন'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                initialValue: refundStatus,
                decoration: const InputDecoration(labelText: 'Refund Status'),
                items: const [
                  DropdownMenuItem(value: 'pending', child: Text('Pending')),
                  DropdownMenuItem(value: 'refunded', child: Text('Refunded')),
                  DropdownMenuItem(value: 'adjusted', child: Text('সমন্বয়')),
                ],
                onChanged: (v) =>
                    setDialogState(() => refundStatus = v ?? 'pending'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: noteCtrl,
                decoration: const InputDecoration(labelText: 'Note (কারণ)'),
                maxLines: 3,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('বাতিল'),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('সংরক্ষণ করুন'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    await _adminCall(context, 'adminSetAuctionStatus', {
      'appId': app['id'],
      'status': 'notfound',
      'refundStatus': refundStatus,
      'refundNote': noteCtrl.text.trim(),
    }, okMessage: 'Not Found করা হয়েছে');
    noteCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _appsQuery('auction').snapshots(),
      builder: (context, snap) {
        if (snap.hasError) {
          return const ErrorRetry(message: 'আবেদন লোড করা যায়নি।');
        }
        if (!snap.hasData) return const SkeletonCardList();
        final docs = snap.data!.docs;
        if (docs.isEmpty) {
          return const EmptyState(
            icon: Icons.fact_check_outlined,
            title: 'কোনো Auction আবেদন নেই',
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: docs.length,
          separatorBuilder: (_, _) => const SizedBox(height: 12),
          itemBuilder: (context, i) {
            final app = FirestoreService.withId(docs[i]);
            final status = '${app['status'] ?? 'pending'}';
            final submitted = FirestoreService.tsToDate(app['submittedAt']);
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Chassis: ${app['chassisNumber'] ?? ''}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                            ),
                          ),
                        ),
                        StatusChip(status: status),
                      ],
                    ),
                    const SizedBox(height: 6),
                    _UserMobileText('${app['uid']}'),
                    Text(
                      'WhatsApp: ${app['whatsapp'] ?? ''} • bKash: ${app['bkashNumber'] ?? ''}',
                    ),
                    Text(
                      'Txn: ${app['transactionId'] ?? ''} • ${fmtTaka(app['amount'])}'
                      '${submitted != null ? ' • ${fmtDateTimeBn(submitted)}' : ''}',
                      style: const TextStyle(color: NogorColors.muted),
                    ),
                    if (status == 'notfound')
                      Text(
                        'Refund: ${app['refundStatus'] ?? ''} — ${app['refundNote'] ?? ''}',
                        style: const TextStyle(color: NogorColors.danger),
                      ),
                    if (status == 'rejected')
                      Text(
                        'কারণ: ${app['rejectReason'] ?? ''}',
                        style: const TextStyle(color: NogorColors.danger),
                      ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (status == 'pending')
                          _ActionBtn(
                            label: 'Paid করুন',
                            onTap: () => _adminCall(
                              context,
                              'adminSetAuctionStatus',
                              {'appId': app['id'], 'status': 'paid'},
                              okMessage: 'Paid করা হয়েছে',
                            ),
                          ),
                        if (status == 'paid')
                          _ActionBtn(
                            label: 'Processing করুন',
                            onTap: () => _adminCall(
                              context,
                              'adminSetAuctionStatus',
                              {'appId': app['id'], 'status': 'processing'},
                              okMessage: 'Processing করা হয়েছে',
                            ),
                          ),
                        if (status == 'processing') ...[
                          _ActionBtn(
                            label: 'Done করুন',
                            color: NogorColors.success,
                            onTap: () => _adminCall(
                              context,
                              'adminSetAuctionStatus',
                              {'appId': app['id'], 'status': 'done'},
                              okMessage: 'Done করা হয়েছে',
                            ),
                          ),
                          _ActionBtn(
                            label: 'Not Found',
                            color: NogorColors.danger,
                            onTap: () => _notFoundDialog(context, app),
                          ),
                        ],
                        if (['pending', 'paid', 'processing'].contains(status))
                          _ActionBtn(
                            label: 'Reject',
                            color: NogorColors.danger,
                            onTap: () async {
                              final reason = await _reasonDialog(
                                context,
                                title: 'আবেদন Reject করুন',
                              );
                              if (reason == null || !context.mounted) return;
                              await _adminCall(
                                context,
                                'adminRejectApplication',
                                {'appId': app['id'], 'reason': reason},
                                okMessage: 'Reject করা হয়েছে',
                              );
                            },
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _ActionBtn extends StatelessWidget {
  const _ActionBtn({required this.label, required this.onTap, this.color});

  final String label;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return ElevatedButton(
      onPressed: onTap,
      style: color == null
          ? null
          : ElevatedButton.styleFrom(backgroundColor: color),
      child: Text(label),
    );
  }
}

class _ReferralsTab extends StatelessWidget {
  const _ReferralsTab();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirestoreService.db
          .collection('referrals')
          .orderBy('createdAt', descending: true)
          .limit(200)
          .snapshots(),
      builder: (context, snap) {
        if (snap.hasError) {
          return const ErrorRetry(message: 'Referral লোড করা যায়নি।');
        }
        if (!snap.hasData) return const SkeletonCardList();
        final docs = snap.data!.docs;
        if (docs.isEmpty) {
          return const EmptyState(
            icon: Icons.card_giftcard_outlined,
            title: 'কোনো Referral নেই',
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: docs.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, i) {
            final r = FirestoreService.withId(docs[i]);
            final status = '${r['status'] ?? 'pending'}';
            final created = FirestoreService.tsToDate(r['createdAt']);
            final rewardDate = FirestoreService.tsToDate(r['rewardDate']);
            final rewarded = r['rewardGiven'] == true;
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Chip(
                          label: Text(
                            r['tag'] == 'auction' ? 'Auction' : 'GPS',
                          ),
                        ),
                        const SizedBox(width: 8),
                        StatusChip(status: status),
                        const Spacer(),
                        if (created != null)
                          Text(
                            fmtDateBn(created),
                            style: const TextStyle(color: NogorColors.muted),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text('Referrer: ${r['referrerMobile'] ?? ''}'),
                    Text('Referred: ${r['referredMobile'] ?? ''}'),
                    const SizedBox(height: 10),
                    if (rewarded)
                      Chip(
                        avatar: const Icon(Icons.verified, size: 16),
                        label: Text(
                          'পুরস্কার দেওয়া হয়েছে${rewardDate != null ? ' • ${fmtDateBn(rewardDate)}' : ''}',
                        ),
                      )
                    else if (status == 'confirmed')
                      NogorButton(
                        label: 'পুরস্কার দেওয়া হয়েছে',
                        icon: Icons.card_giftcard,
                        expand: false,
                        onPressed: () async {
                          final ok = await showConfirmDialog(
                            context,
                            title: 'পুরস্কার নিশ্চিত করুন',
                            body: 'এই Referral-এর পুরস্কার দেওয়া হয়েছে বলে চিহ্নিত হবে।',
                            confirmLabel: 'দেওয়া হয়েছে',
                          );
                          if (!ok || !context.mounted) return;
                          await _adminCall(context, 'adminRewardReferral', {
                            'refId': r['id'],
                          }, okMessage: 'পুরস্কার দেওয়া হয়েছে');
                        },
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _UsersTab extends StatefulWidget {
  const _UsersTab();

  @override
  State<_UsersTab> createState() => _UsersTabState();
}

class _UsersTabState extends State<_UsersTab> {
  final _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _resetPasswordDialog(
    BuildContext context,
    Map<String, dynamic> user,
  ) async {
    final ctrl = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Password Reset করুন'),
        content: Form(
          key: formKey,
          child: PasswordField(
            controller: ctrl,
            label: 'নতুন Password (কমপক্ষে ৬ অক্ষর)',
            validator: passwordValidator,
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
            child: const Text('Reset করুন'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    await _adminCall(context, 'adminResetPassword', {
      'uid': user['id'],
      'newPassword': ctrl.text,
    }, okMessage: 'Password reset করা হয়েছে');
    ctrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: NogorField(
            controller: _searchCtrl,
            label: 'নাম বা মোবাইল দিয়ে খুঁজুন',
            prefixIcon: Icons.search,
            onChanged: (_) => setState(() {}),
          ),
        ),
        Expanded(
          child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: FirestoreService.db
                .collection('users')
                .orderBy('joinDate', descending: true)
                .limit(200)
                .snapshots(),
            builder: (context, snap) {
              if (snap.hasError) {
                return const ErrorRetry(message: 'Users লোড করা যায়নি।');
              }
              if (!snap.hasData) return const SkeletonCardList();
              final q = _searchCtrl.text.trim();
              final users = snap.data!.docs
                  .map(FirestoreService.withId)
                  .where(
                    (u) =>
                        q.isEmpty ||
                        '${u['mobile'] ?? ''}'.contains(q) ||
                        '${u['name'] ?? ''}'.contains(q),
                  )
                  .toList();
              if (users.isEmpty) {
                return const EmptyState(
                  icon: Icons.person_off_outlined,
                  title: 'কোনো User পাওয়া যায়নি',
                );
              }
              return ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                itemCount: users.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, i) {
                  final u = users[i];
                  final blocked = u['blocked'] == true;
                  final join = FirestoreService.tsToDate(u['joinDate']);
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${u['name'] ?? ''}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 16,
                                  ),
                                ),
                              ),
                              if (blocked)
                                const Chip(
                                  avatar: Icon(Icons.block, size: 15),
                                  label: Text('Blocked'),
                                  backgroundColor: Color(0xFFFDECEC),
                                ),
                            ],
                          ),
                          Text(
                            '${u['mobile'] ?? ''} • ${u['profession'] ?? ''}'
                            '${join != null ? ' • যোগ: ${fmtDateBn(join)}' : ''}',
                            style: const TextStyle(color: NogorColors.muted),
                          ),
                          Text('Referral Code: ${u['referralCode'] ?? '—'}'),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              _ActionBtn(
                                label: blocked ? 'Unblock করুন' : 'Block করুন',
                                color: blocked
                                    ? NogorColors.success
                                    : NogorColors.danger,
                                onTap: () async {
                                  final ok = await showConfirmDialog(
                                    context,
                                    title: blocked
                                        ? 'Unblock করবেন?'
                                        : 'Block করবেন?',
                                    body: blocked
                                        ? 'ব্যবহারকারী আবার লগইন ও GPS ব্যবহার করতে পারবেন।'
                                        : 'ব্যবহারকারী লগইন করতে পারবেন না, সব session revoke হবে এবং GPS বন্ধ দেখাবে।',
                                    confirmLabel: blocked ? 'Unblock' : 'Block',
                                    danger: !blocked,
                                  );
                                  if (!ok || !context.mounted) return;
                                  await _adminCall(
                                    context,
                                    'adminBlockUser',
                                    {'uid': u['id'], 'blocked': !blocked},
                                    okMessage: blocked
                                        ? 'Unblock করা হয়েছে'
                                        : 'Block করা হয়েছে',
                                  );
                                },
                              ),
                              _ActionBtn(
                                label: 'Password Reset',
                                onTap: () => _resetPasswordDialog(context, u),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class _PopupNoticeTab extends StatelessWidget {
  const _PopupNoticeTab();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const _ReminderEditor(),
        const SizedBox(height: 16),
        SectionCard(
          title: 'Popup তালিকা',
          icon: Icons.web_asset_outlined,
          trailing: TextButton.icon(
            onPressed: () => _showPopupEditor(context, null),
            icon: const Icon(Icons.add),
            label: const Text('নতুন Popup'),
          ),
          child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: FirestoreService.db
                .collection('popups')
                .orderBy('createdAt', descending: true)
                .limit(20)
                .snapshots(),
            builder: (context, snap) {
              if (snap.hasError) {
                return const Text('Popup লোড করা যায়নি।');
              }
              if (!snap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final docs = snap.data!.docs;
              if (docs.isEmpty) return const Text('কোনো Popup নেই।');
              return Column(
                children: [
                  for (final doc in docs) ...[
                    Builder(
                      builder: (context) {
                        final p = FirestoreService.withId(doc);
                        final seen = (p['seenBy'] as List?) ?? const [];
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            '${p['text'] ?? ''}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            'লক্ষ্য: ${p['target'] ?? 'broadcast'} • Version: ${p['version'] ?? 1} • দেখেছেন: ${seen.length} জন • ${p['on'] == false ? 'OFF' : 'ON'}',
                          ),
                          trailing: IconButton(
                            tooltip: 'সম্পাদনা',
                            icon: const Icon(Icons.edit_outlined),
                            onPressed: () => _showPopupEditor(context, p),
                          ),
                        );
                      },
                    ),
                    const Divider(height: 1),
                  ],
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 16),
        const _NoticeSender(),
        const SizedBox(height: 16),
        SectionCard(
          title: 'সাম্প্রতিক Notice',
          icon: Icons.notifications_outlined,
          child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: FirestoreService.db
                .collection('notices')
                .orderBy('createdAt', descending: true)
                .limit(20)
                .snapshots(),
            builder: (context, snap) {
              if (snap.hasError) return const Text('Notice লোড করা যায়নি।');
              if (!snap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final docs = snap.data!.docs;
              if (docs.isEmpty) return const Text('কোনো Notice নেই।');
              return Column(
                children: [
                  for (final doc in docs) ...[
                    Builder(
                      builder: (context) {
                        final n = FirestoreService.withId(doc);
                        final created = FirestoreService.tsToDate(
                          n['createdAt'],
                        );
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text('${n['title'] ?? ''}'),
                          subtitle: Text(
                            '${n['body'] ?? ''}${created != null ? '\n${fmtDateTimeBn(created)}' : ''}',
                          ),
                        );
                      },
                    ),
                    const Divider(height: 1),
                  ],
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Future<void> _showPopupEditor(
    BuildContext context,
    Map<String, dynamic>? popup,
  ) {
    return showDialog<void>(
      context: context,
      builder: (_) => _PopupEditorDialog(popup: popup),
    );
  }
}

class _ReminderEditor extends StatefulWidget {
  const _ReminderEditor();

  @override
  State<_ReminderEditor> createState() => _ReminderEditorState();
}

class _ReminderEditorState extends State<_ReminderEditor> {
  final _d7 = TextEditingController();
  final _d3 = TextEditingController();
  final _d1 = TextEditingController();
  final _d0 = TextEditingController();
  bool _seeded = false;
  bool _busy = false;

  @override
  void dispose() {
    _d7.dispose();
    _d3.dispose();
    _d1.dispose();
    _d0.dispose();
    super.dispose();
  }

  void _seed(Map<String, dynamic>? privateCfg) {
    if (_seeded || privateCfg == null) return;
    _seeded = true;
    final rt =
        (privateCfg['reminderText'] as Map?)?.cast<String, dynamic>() ??
        const {};
    _d7.text = '${rt['d7'] ?? ''}';
    _d3.text = '${rt['d3'] ?? ''}';
    _d1.text = '${rt['d1'] ?? ''}';
    _d0.text = '${rt['d0'] ?? ''}';
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    final ok = await _adminCall(context, 'adminSaveReminderText', {
      'd7': _d7.text.trim(),
      'd3': _d3.text.trim(),
      'd1': _d1.text.trim(),
      'd0': _d0.text.trim(),
    }, okMessage: 'Reminder লেখা সংরক্ষণ করা হয়েছে');
    if (mounted) setState(() => _busy = false);
    if (ok) return;
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirestoreService.db.doc('config/private').snapshots(),
      builder: (context, snap) {
        _seed(snap.data?.data());
        return SectionCard(
          title: 'Reminder বার্তা (৭/৩/১ দিন ও মেয়াদ শেষ)',
          icon: Icons.alarm_outlined,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              NogorField(controller: _d7, label: '৭ দিন আগে', maxLines: 2),
              const SizedBox(height: 10),
              NogorField(controller: _d3, label: '৩ দিন আগে', maxLines: 2),
              const SizedBox(height: 10),
              NogorField(controller: _d1, label: '১ দিন আগে', maxLines: 2),
              const SizedBox(height: 10),
              NogorField(
                controller: _d0,
                label: 'মেয়াদ শেষ (বন্ধের বার্তা)',
                maxLines: 2,
              ),
              const SizedBox(height: 12),
              NogorButton(
                label: 'Reminder সংরক্ষণ করুন',
                icon: Icons.save_outlined,
                loading: _busy,
                onPressed: _save,
              ),
            ],
          ),
        );
      },
    );
  }
}

class _PopupEditorDialog extends StatefulWidget {
  const _PopupEditorDialog({this.popup});

  final Map<String, dynamic>? popup;

  @override
  State<_PopupEditorDialog> createState() => _PopupEditorDialogState();
}

class _PopupEditorDialogState extends State<_PopupEditorDialog> {
  late final _targetCtrl = TextEditingController(
    text: '${widget.popup?['target'] ?? 'broadcast'}',
  );
  late final _textCtrl = TextEditingController(
    text: '${widget.popup?['text'] ?? ''}',
  );
  String? _imageUrl;
  bool _on = true;
  bool _busy = false;
  bool _uploading = false;

  @override
  void initState() {
    super.initState();
    _imageUrl = widget.popup?['imageUrl'] as String?;
    _on = widget.popup?['on'] != false;
  }

  @override
  void dispose() {
    _targetCtrl.dispose();
    _textCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    if (_uploading) return;
    final file = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (file == null) return;
    setState(() => _uploading = true);
    try {
      final bytes = await file.readAsBytes();
      final url = await FirestoreService.uploadImage(
        bytes,
        'popups/${DateTime.now().millisecondsSinceEpoch}.jpg',
      );
      if (mounted) setState(() => _imageUrl = url);
    } catch (e) {
      if (mounted) showSnack(context, 'ছবি আপলোড ব্যর্থ: $e', isError: true);
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    if (_textCtrl.text.trim().isEmpty && (_imageUrl == null)) {
      showSnack(context, 'Popup-এ লেখা বা ছবি দরকার', isError: true);
      return;
    }
    setState(() => _busy = true);
    final ok = await _adminCall(context, 'adminSavePopup', {
      'popupId': widget.popup?['id'],
      'target': _targetCtrl.text.trim().isEmpty
          ? 'broadcast'
          : _targetCtrl.text.trim(),
      'imageUrl': _imageUrl ?? '',
      'text': _textCtrl.text.trim(),
      'on': _on,
    }, okMessage: 'Popup সংরক্ষণ করা হয়েছে');
    if (ok && mounted) Navigator.of(context).pop();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.popup == null ? 'নতুন Popup' : 'Popup সম্পাদনা'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            NogorField(
              controller: _targetCtrl,
              label: 'লক্ষ্য (broadcast অথবা user এর uid)',
              helperText: 'সবার জন্য broadcast লিখুন',
            ),
            const SizedBox(height: 10),
            if (_imageUrl != null) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: CachedNetworkImage(
                  imageUrl: _imageUrl!,
                  height: 140,
                  fit: BoxFit.cover,
                  errorWidget: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
              const SizedBox(height: 8),
            ],
            NogorButton(
              label: _uploading ? 'আপলোড হচ্ছে…' : 'ছবি আপলোড করুন',
              icon: Icons.image_outlined,
              expand: false,
              onPressed: _uploading ? null : _pickImage,
            ),
            const SizedBox(height: 12),
            NogorField(controller: _textCtrl, label: 'Popup লেখা', maxLines: 4),
            const SizedBox(height: 8),
            SwitchListTile(
              title: const Text('Popup চালু'),
              value: _on,
              onChanged: (v) => setState(() => _on = v),
            ),
            const Text(
              'সংরক্ষণ করলে নতুন version হবে — যারা আগেরটি দেখেছেন তারাও আবার দেখবেন।',
              style: TextStyle(color: NogorColors.muted, fontSize: 12),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('বাতিল'),
        ),
        TextButton(
          onPressed: _busy ? null : _save,
          child: Text(_busy ? 'সংরক্ষণ হচ্ছে…' : 'সংরক্ষণ করুন'),
        ),
      ],
    );
  }
}

class _NoticeSender extends StatefulWidget {
  const _NoticeSender();

  @override
  State<_NoticeSender> createState() => _NoticeSenderState();
}

class _NoticeSenderState extends State<_NoticeSender> {
  final _uidCtrl = TextEditingController();
  final _titleCtrl = TextEditingController();
  final _bodyCtrl = TextEditingController();
  final _imageCtrl = TextEditingController();
  String _target = 'broadcast';
  bool _busy = false;

  @override
  void dispose() {
    _uidCtrl.dispose();
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    _imageCtrl.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_busy) return;
    if (_titleCtrl.text.trim().isEmpty || _bodyCtrl.text.trim().isEmpty) {
      showSnack(context, 'শিরোনাম ও বার্তা দরকার', isError: true);
      return;
    }
    if (_target == 'user' && _uidCtrl.text.trim().isEmpty) {
      showSnack(context, 'User uid দিন', isError: true);
      return;
    }
    setState(() => _busy = true);
    final ok = await _adminCall(context, 'adminSendNotice', {
      'targetUid': _target == 'broadcast' ? 'broadcast' : _uidCtrl.text.trim(),
      'title': _titleCtrl.text.trim(),
      'body': _bodyCtrl.text.trim(),
      'imageUrl': _imageCtrl.text.trim(),
    }, okMessage: 'Notice পাঠানো হয়েছে');
    if (mounted) {
      setState(() => _busy = false);
      if (ok) {
        _titleCtrl.clear();
        _bodyCtrl.clear();
        _imageCtrl.clear();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: 'নতুন Notice পাঠান',
      icon: Icons.send_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _target,
            decoration: const InputDecoration(labelText: 'কার কাছে যাবে'),
            items: const [
              DropdownMenuItem(
                value: 'broadcast',
                child: Text('সবার জন্য (Broadcast)'),
              ),
              DropdownMenuItem(value: 'user', child: Text('নির্দিষ্ট User')),
            ],
            onChanged: (v) => setState(() => _target = v ?? 'broadcast'),
          ),
          if (_target == 'user') ...[
            const SizedBox(height: 10),
            NogorField(controller: _uidCtrl, label: 'User UID'),
          ],
          const SizedBox(height: 10),
          NogorField(controller: _titleCtrl, label: 'শিরোনাম'),
          const SizedBox(height: 10),
          NogorField(controller: _bodyCtrl, label: 'বার্তা', maxLines: 3),
          const SizedBox(height: 10),
          NogorField(
            controller: _imageCtrl,
            label: 'ছবির URL (ঐচ্ছিক)',
            prefixIcon: Icons.link,
          ),
          const SizedBox(height: 12),
          NogorButton(
            label: 'Notice পাঠান',
            icon: Icons.send,
            loading: _busy,
            onPressed: _send,
          ),
        ],
      ),
    );
  }
}

class _PriceTab extends StatefulWidget {
  const _PriceTab();

  @override
  State<_PriceTab> createState() => _PriceTabState();
}

class _PriceTabState extends State<_PriceTab> {
  final _gpsPrice = TextEditingController();
  final _gpsBkash = TextEditingController();
  final _auctionPrice = TextEditingController();
  final _auctionBkash = TextEditingController();
  final _whatsapp = TextEditingController();
  final _tileUrl = TextEditingController();
  final _termsUrl = TextEditingController();
  final _privacyUrl = TextEditingController();
  final _shareMessage = TextEditingController();
  final _adminText = TextEditingController();
  List<String> _images = const [];
  bool _seeded = false;
  bool _busy = false;
  bool _uploading = false;

  @override
  void dispose() {
    _gpsPrice.dispose();
    _gpsBkash.dispose();
    _auctionPrice.dispose();
    _auctionBkash.dispose();
    _whatsapp.dispose();
    _tileUrl.dispose();
    _termsUrl.dispose();
    _privacyUrl.dispose();
    _shareMessage.dispose();
    _adminText.dispose();
    super.dispose();
  }

  void _seed(Map<String, dynamic>? cfg) {
    if (_seeded || cfg == null) return;
    _seeded = true;
    _gpsPrice.text = cfg['gpsPrice'] == null ? '' : '${cfg['gpsPrice']}';
    _gpsBkash.text = '${cfg['gpsBkash'] ?? ''}';
    _auctionPrice.text = cfg['auctionPrice'] == null
        ? ''
        : '${cfg['auctionPrice']}';
    _auctionBkash.text = '${cfg['auctionBkash'] ?? ''}';
    _whatsapp.text = '${cfg['whatsapp'] ?? ''}';
    _tileUrl.text = '${cfg['tileUrl'] ?? ''}';
    _termsUrl.text = '${cfg['termsUrl'] ?? ''}';
    _privacyUrl.text = '${cfg['privacyUrl'] ?? ''}';
    _shareMessage.text = '${cfg['shareMessage'] ?? ''}';
    _adminText.text = '${cfg['adminText'] ?? ''}';
    final imgs = cfg['sliderImages'];
    _images = imgs is List ? imgs.whereType<String>().toList() : const [];
  }

  num? _parsePrice(String s) {
    final t = s.trim();
    if (t.isEmpty) return null;
    return num.tryParse(t);
  }

  Future<void> _addImage() async {
    if (_uploading) return;
    final file = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (file == null) return;
    setState(() => _uploading = true);
    try {
      final bytes = await file.readAsBytes();
      final url = await FirestoreService.uploadImage(
        bytes,
        'sliders/${DateTime.now().millisecondsSinceEpoch}.jpg',
      );
      if (mounted) setState(() => _images = [..._images, url]);
    } catch (e) {
      if (mounted) showSnack(context, 'ছবি আপলোড ব্যর্থ: $e', isError: true);
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    final ok = await _adminCall(context, 'adminSavePublicConfig', {
      'gpsPrice': _parsePrice(_gpsPrice.text),
      'gpsBkash': _gpsBkash.text.trim(),
      'auctionPrice': _parsePrice(_auctionPrice.text),
      'auctionBkash': _auctionBkash.text.trim(),
      'whatsapp': _whatsapp.text.trim(),
      'tileUrl': _tileUrl.text.trim(),
      'termsUrl': _termsUrl.text.trim(),
      'privacyUrl': _privacyUrl.text.trim(),
      'shareMessage': _shareMessage.text.trim(),
      'adminText': _adminText.text.trim(),
      'sliderImages': _images,
    }, okMessage: 'সংরক্ষণ করা হয়েছে');
    if (mounted) setState(() => _busy = false);
    if (ok) return;
  }

  @override
  Widget build(BuildContext context) {
    final model = context.watch<AppModel>();
    _seed(model.homeConfig);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SectionCard(
          title: 'দাম ও bKash',
          icon: Icons.payments_outlined,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              NogorField(
                controller: _gpsPrice,
                label: 'GPS দাম (৳, ৩০ দিন) — খালি রাখলে সেবা বন্ধ',
                keyboardType: TextInputType.number,
              ),
              const SizedBox(height: 10),
              NogorField(
                controller: _gpsBkash,
                label: 'GPS bKash Payment নম্বর',
                keyboardType: TextInputType.phone,
              ),
              const SizedBox(height: 10),
              NogorField(
                controller: _auctionPrice,
                label: 'Auction দাম (৳) — খালি রাখলে সেবা বন্ধ',
                keyboardType: TextInputType.number,
              ),
              const SizedBox(height: 10),
              NogorField(
                controller: _auctionBkash,
                label: 'Auction bKash Payment নম্বর',
                keyboardType: TextInputType.phone,
              ),
              const SizedBox(height: 10),
              NogorField(
                controller: _whatsapp,
                label: 'Support WhatsApp নম্বর',
                keyboardType: TextInputType.phone,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SectionCard(
          title: 'Home Slider ছবি',
          icon: Icons.image_outlined,
          trailing: TextButton.icon(
            onPressed: _uploading ? null : _addImage,
            icon: const Icon(Icons.add),
            label: Text(_uploading ? 'আপলোড হচ্ছে…' : 'ছবি যোগ করুন'),
          ),
          child: _images.isEmpty
              ? const Text('কোনো ছবি নেই — যোগ করলে Home-এ slider দেখাবে।')
              : Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (var i = 0; i < _images.length; i++)
                      Stack(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: CachedNetworkImage(
                              imageUrl: _images[i],
                              width: 120,
                              height: 80,
                              fit: BoxFit.cover,
                              errorWidget: (_, _, _) => Container(
                                width: 120,
                                height: 80,
                                color: NogorColors.background,
                                child: const Icon(Icons.broken_image_outlined),
                              ),
                            ),
                          ),
                          Positioned(
                            top: 2,
                            right: 2,
                            child: IconButton(
                              tooltip: 'মুছে ফেলুন',
                              icon: const Icon(Icons.delete, size: 18),
                              style: IconButton.styleFrom(
                                backgroundColor: Colors.black54,
                                foregroundColor: Colors.white,
                              ),
                              onPressed: () => setState(
                                () => _images = [
                                  for (var j = 0; j < _images.length; j++)
                                    if (j != i) _images[j],
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
        ),
        const SizedBox(height: 16),
        SectionCard(
          title: 'লেখা ও লিংক',
          icon: Icons.text_fields_outlined,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              NogorField(
                controller: _adminText,
                label: 'Admin Text (Home ও GPS form-এ দেখাবে)',
                maxLines: 3,
              ),
              const SizedBox(height: 10),
              NogorField(
                controller: _shareMessage,
                label: 'Share বার্তা ({link} ও {code} ব্যবহার করুন)',
                maxLines: 3,
              ),
              const SizedBox(height: 10),
              NogorField(
                controller: _tileUrl,
                label: 'Map Tile URL (খালি হলে OpenStreetMap)',
              ),
              const SizedBox(height: 10),
              NogorField(controller: _termsUrl, label: 'Terms URL'),
              const SizedBox(height: 10),
              NogorField(controller: _privacyUrl, label: 'Privacy URL'),
            ],
          ),
        ),
        const SizedBox(height: 16),
        NogorButton(
          label: 'সব সংরক্ষণ করুন',
          icon: Icons.save_outlined,
          loading: _busy,
          onPressed: _save,
        ),
      ],
    );
  }
}

class _GpsMembersTab extends StatelessWidget {
  const _GpsMembersTab();

  Widget _memberCard(
    BuildContext context,
    Map<String, dynamic> app, {
    required bool expired,
  }) {
    final expires = FirestoreService.tsToDate(app['expiresAt']);
    final days = expires == null ? null : dhakaDaysUntil(expires);
    final red = !expired && days != null && days <= 7;
    return Card(
      color: red ? NogorColors.danger.withValues(alpha: 0.07) : null,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${app['carName'] ?? ''}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
                ),
                if (red)
                  Chip(
                    avatar: const Icon(
                      Icons.warning_amber,
                      size: 15,
                      color: NogorColors.danger,
                    ),
                    label: Text('$days দিন বাকি'),
                    backgroundColor: NogorColors.danger.withValues(alpha: 0.12),
                  )
                else
                  StatusChip(status: '${app['status'] ?? ''}'),
              ],
            ),
            const SizedBox(height: 6),
            _UserMobileText('${app['uid']}'),
            Text(
              'Device: ${app['deviceId'] ?? '—'}'
              '${expires != null ? ' • শেষ: ${fmtDateBn(expires)}' : ''}',
              style: const TextStyle(color: NogorColors.muted),
            ),
            const SizedBox(height: 10),
            if (!expired)
              NogorButton(
                label: 'Renew / Run করুন',
                icon: Icons.play_arrow,
                expand: false,
                onPressed: () => showAdminRunDialog(context, app),
              )
            else if (app['deviceId'] != null)
              const Text(
                'কাজ: autofastgps panel-এ এই device/account বন্ধ করুন, নাহলে user সরাসরি ওই সাইটে ঢুকতে পারবে।',
                style: TextStyle(color: NogorColors.danger),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'Active GPS (মেয়াদের ক্রমে) — ৭ দিনের মধ্যে শেষ হলে লাল',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: FirestoreService.db
              .collection('applications')
              .where('status', isEqualTo: 'active')
              .orderBy('expiresAt')
              .limit(200)
              .snapshots(),
          builder: (context, snap) {
            if (snap.hasError) return const Text('লোড করা যায়নি।');
            if (!snap.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final apps = snap.data!.docs
                .map(FirestoreService.withId)
                .where((a) => a['type'] == 'gps')
                .toList();
            if (apps.isEmpty) return const Text('Active GPS নেই।');
            return Column(
              children: [
                for (final app in apps) ...[
                  _memberCard(context, app, expired: false),
                  const SizedBox(height: 10),
                ],
              ],
            );
          },
        ),
        const Divider(height: 32),
        const Text(
          'মেয়াদ শেষ (Expired)',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: FirestoreService.db
              .collection('applications')
              .where('status', isEqualTo: 'expired')
              .orderBy('expiresAt', descending: true)
              .limit(100)
              .snapshots(),
          builder: (context, snap) {
            if (snap.hasError) return const Text('লোড করা যায়নি।');
            if (!snap.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final apps = snap.data!.docs
                .map(FirestoreService.withId)
                .where((a) => a['type'] == 'gps')
                .toList();
            if (apps.isEmpty) return const Text('Expired GPS নেই।');
            return Column(
              children: [
                for (final app in apps) ...[
                  _memberCard(context, app, expired: true),
                  const SizedBox(height: 10),
                ],
              ],
            );
          },
        ),
      ],
    );
  }
}

class _ToolsTab extends StatefulWidget {
  const _ToolsTab();

  @override
  State<_ToolsTab> createState() => _ToolsTabState();
}

class _ToolsTabState extends State<_ToolsTab> {
  List<Map<String, dynamic>>? _tools;
  bool _busy = false;

  static const _fixedKeys = [
    'all',
    'move',
    'idle',
    'stop',
    'offline',
    'inactive',
    'never',
    'objects',
    'events',
    'history',
    'ungrouped',
  ];

  static const _actions = [
    'reports',
    'maintenance',
    'sharing',
    'command',
    'sensors',
    'drivers',
    'address',
  ];

  List<Map<String, dynamic>> _defaults() {
    return [
      for (var i = 0; i < _fixedKeys.length; i++)
        {
          'key': _fixedKeys[i],
          'label': _fixedKeys[i],
          'icon': 'widgets',
          'order': i + 1,
          'on': true,
          'action': null,
        },
      {
        'key': 'custom1',
        'label': '',
        'icon': 'widgets',
        'order': 12,
        'on': false,
        'action': null,
      },
      {
        'key': 'custom2',
        'label': '',
        'icon': 'widgets',
        'order': 13,
        'on': false,
        'action': null,
      },
    ];
  }

  void _seed(Map<String, dynamic>? cfg) {
    if (_tools != null) return;
    final raw = cfg?['gpsTools'];
    if (raw is List && raw.isNotEmpty) {
      final parsed = raw
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
      // Ensure the two configurable slots exist.
      for (final extra in ['custom1', 'custom2']) {
        if (!parsed.any((t) => t['key'] == extra)) {
          parsed.add({
            'key': extra,
            'label': '',
            'icon': 'widgets',
            'order': 11 + parsed.length + 1,
            'on': false,
            'action': null,
          });
        }
      }
      parsed.sort(
        (a, b) => ((a['order'] as num?)?.toInt() ?? 0).compareTo(
          (b['order'] as num?)?.toInt() ?? 0,
        ),
      );
      _tools = parsed;
    } else {
      _tools = _defaults();
    }
  }

  Future<void> _save() async {
    if (_busy || _tools == null) return;
    setState(() => _busy = true);
    final cleaned = <Map<String, dynamic>>[];
    for (var i = 0; i < _tools!.length; i++) {
      final t = _tools![i];
      cleaned.add({
        'key': '${t['key'] ?? ''}',
        'label': '${t['label'] ?? ''}',
        'icon': '${t['icon'] ?? 'widgets'}',
        'order': i + 1,
        'on': t['on'] == true,
        'action': t['action'],
      });
    }
    final ok = await _adminCall(context, 'adminSavePublicConfig', {
      'gpsTools': cleaned,
    }, okMessage: 'GPS Tools সংরক্ষণ করা হয়েছে');
    if (mounted) setState(() => _busy = false);
    if (ok) return;
  }

  @override
  Widget build(BuildContext context) {
    final model = context.watch<AppModel>();
    _seed(model.homeConfig);
    final tools = _tools ?? const [];

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'ডান পাশের ১৩টি tool slot: ১১টি স্থির + শেষের ২টিতে Action বাছা যাবে। নাম, icon (material icon নাম) ও on/off এখান থেকে বদলানো যাবে।',
          style: TextStyle(color: NogorColors.muted),
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < tools.length; i++)
          _ToolRowEditor(
            key: ValueKey('${tools[i]['key']}-$i'),
            initial: tools[i],
            isCustom: !_fixedKeys.contains('${tools[i]['key']}'),
            actions: _actions,
            onChanged: (updated) {
              setState(() => tools[i] = updated);
            },
          ),
        const SizedBox(height: 16),
        NogorButton(
          label: 'GPS Tools সংরক্ষণ করুন',
          icon: Icons.save_outlined,
          loading: _busy,
          onPressed: _save,
        ),
      ],
    );
  }
}

class _ToolRowEditor extends StatefulWidget {
  const _ToolRowEditor({
    super.key,
    required this.initial,
    required this.isCustom,
    required this.actions,
    required this.onChanged,
  });

  final Map<String, dynamic> initial;
  final bool isCustom;
  final List<String> actions;
  final ValueChanged<Map<String, dynamic>> onChanged;

  @override
  State<_ToolRowEditor> createState() => _ToolRowEditorState();
}

class _ToolRowEditorState extends State<_ToolRowEditor> {
  late final _labelCtrl = TextEditingController(
    text: '${widget.initial['label'] ?? ''}',
  );
  late final _iconCtrl = TextEditingController(
    text: '${widget.initial['icon'] ?? 'widgets'}',
  );
  late bool _on = widget.initial['on'] != false;
  String? _action;

  @override
  void initState() {
    super.initState();
    final a = widget.initial['action'] as String?;
    _action = (a != null && widget.actions.contains(a)) ? a : null;
  }

  @override
  void dispose() {
    _labelCtrl.dispose();
    _iconCtrl.dispose();
    super.dispose();
  }

  void _emit() {
    widget.onChanged({
      'key': '${widget.initial['key'] ?? ''}',
      'label': _labelCtrl.text.trim(),
      'icon': _iconCtrl.text.trim().isEmpty ? 'widgets' : _iconCtrl.text.trim(),
      'order': (widget.initial['order'] as num?)?.toInt() ?? 0,
      'on': _on,
      'action': _action,
    });
  }

  @override
  Widget build(BuildContext context) {
    final key = '${widget.initial['key'] ?? ''}';
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Chip(label: Text(key)),
                const Spacer(),
                const Text('চালু'),
                Switch(
                  value: _on,
                  onChanged: (v) {
                    setState(() => _on = v);
                    _emit();
                  },
                ),
              ],
            ),
            const SizedBox(height: 8),
            NogorField(
              controller: _labelCtrl,
              label: 'Label',
              onChanged: (_) => _emit(),
            ),
            const SizedBox(height: 10),
            NogorField(
              controller: _iconCtrl,
              label: 'Icon নাম (যেমন: directions_car)',
              onChanged: (_) => _emit(),
            ),
            if (widget.isCustom) ...[
              const SizedBox(height: 10),
              DropdownButtonFormField<String?>(
                initialValue: _action,
                decoration: const InputDecoration(labelText: 'Action বাছুন'),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('— কোনোটিই নয় —'),
                  ),
                  for (final a in widget.actions)
                    DropdownMenuItem<String?>(value: a, child: Text(a)),
                ],
                onChanged: (v) {
                  setState(() => _action = v);
                  _emit();
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}
