import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_model.dart';
import '../../core/constants.dart';
import '../../core/services/firestore_service.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../auth/auth_popups.dart';
import '../gps/gps_website_screen.dart';

class MyApplicationsScreen extends StatefulWidget {
  const MyApplicationsScreen({super.key});

  @override
  State<MyApplicationsScreen> createState() => _MyApplicationsScreenState();
}

class _MyApplicationsScreenState extends State<MyApplicationsScreen> {
  int _tick = 0;

  @override
  Widget build(BuildContext context) {
    final model = context.watch<AppModel>();
    if (!model.isLoggedIn) {
      return EmptyState(
        icon: Icons.person_outline,
        title: 'লগইন করা হয়নি',
        subtitle: 'আপনার আবেদনসমূহ দেখতে লগইন করুন।',
        actionLabel: 'লগইন করুন',
        onAction: () => showLoginPopup(context, model: model),
      );
    }

    return StreamBuilder<List<Map<String, dynamic>>>(
      key: ValueKey(_tick),
      stream: FirestoreService.myApplicationsStream(model.uid!),
      builder: (context, snap) {
        if (snap.hasError) {
          return ErrorRetry(
            message: 'আবেদন লোড করা যায়নি। সংযোগ যাচাই করুন।',
            onRetry: () => setState(() => _tick++),
          );
        }
        if (!snap.hasData) return const SkeletonCardList();
        final apps = snap.data!;
        if (apps.isEmpty) {
          return const EmptyState(
            icon: Icons.description_outlined,
            title: 'কোনো আবেদন নেই',
            subtitle: 'Home থেকে GPS বা Auction সেবায় আবেদন করুন।',
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: apps.length,
          separatorBuilder: (_, __) => const SizedBox(height: 12),
          itemBuilder: (context, i) =>
              _ApplicationCard(app: apps[i], model: model),
        );
      },
    );
  }
}

class _ApplicationCard extends StatelessWidget {
  const _ApplicationCard({required this.app, required this.model});

  final Map<String, dynamic> app;
  final AppModel model;

  String get _status => (app['status'] as String?) ?? 'pending';
  bool get _isGps => app['type'] == 'gps';

  @override
  Widget build(BuildContext context) {
    final submitted = FirestoreService.tsToDate(app['submittedAt']);
    final title = _isGps
        ? (app['carName'] as String?) ?? 'GPS Subscription'
        : 'Auction Sheet: ${(app['chassisNumber'] as String?) ?? ''}';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  _isGps ? Icons.gps_fixed : Icons.fact_check_outlined,
                  color: NogorColors.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
                StatusChip(status: _status),
              ],
            ),
            const SizedBox(height: 10),
            _kv('মূল্য পরিশোধ', fmtTaka(app['amount'])),
            _kv('bKash নম্বর', '${app['bkashNumber'] ?? ''}'),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Transaction ID: ${app['transactionId'] ?? ''}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  tooltip: 'কপি করুন',
                  icon: const Icon(Icons.copy, size: 17),
                  onPressed: () =>
                      copyToClipboard(context, '${app['transactionId'] ?? ''}'),
                ),
              ],
            ),
            if (!_isGps)
              _kv('WhatsApp (Sheet যাবে)', '${app['whatsapp'] ?? ''}'),
            if (submitted != null)
              _kv('জমার তারিখ', fmtDateTimeBn(submitted)),
            const SizedBox(height: 4),
            _statusBody(context),
          ],
        ),
      ),
    );
  }

  Widget _kv(String k, String v) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Text('$k: $v'),
      );

  Widget _infoBox(String text, IconData icon, Color color) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 20),
            const SizedBox(width: 8),
            Expanded(child: Text(text)),
          ],
        ),
      );

  Widget _statusBody(BuildContext context) {
    final reason = (app['rejectReason'] as String?) ?? '';
    switch (_status) {
      case 'pending':
        return _infoBox(
          'আবেদনটি Admin-এর কাছে আছে। যাচাই শেষ হলে এখানে অবস্থা আপডেট হবে।',
          Icons.hourglass_top,
          NogorColors.accent,
        );
      case 'approved':
        return _infoBox(
          'পেমেন্ট অনুমোদিত হয়েছে। Admin GPS চালু (Run) করলে Go to GPS দেখাবে।',
          Icons.check_circle_outline,
          NogorColors.primary,
        );
      case 'active':
        final expires = FirestoreService.tsToDate(app['expiresAt']);
        final days = expires == null ? null : dhakaDaysUntil(expires);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 4),
            Row(
              children: [
                Chip(
                  avatar: Icon(
                    Icons.schedule,
                    size: 16,
                    color: (days != null && days <= 3)
                        ? NogorColors.danger
                        : NogorColors.success,
                  ),
                  label: Text(
                    days == null
                        ? 'Active'
                        : 'বাকি দিন: $days${expires != null ? ' • শেষ: ${fmtDateBn(expires)}' : ''}',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            NogorButton(
              label: 'Go to GPS',
              icon: Icons.map_outlined,
              color: NogorColors.success,
              onPressed: () => model.go(AppRoute.gpsLiveMap),
            ),
            const SizedBox(height: 10),
            _CredentialsBlock(uid: '${app['uid']}'),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => openGpsWebsite(context),
              icon: const Icon(Icons.open_in_new),
              label: const Text('GPS Website-এ লগইন করুন (autofastgps)'),
            ),
          ],
        );
      case 'expired':
        final whatsapp = model.homeConfig?['whatsapp'] as String?;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _infoBox(
              'GPS মেয়াদ শেষ হয়েছে। Renew করতে Admin-এর সাথে যোগাযোগ করুন।',
              Icons.event_busy_outlined,
              NogorColors.muted,
            ),
            if (whatsapp != null && whatsapp.isNotEmpty) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => openWhatsApp(
                  context,
                  whatsapp,
                  'আসসালামু আলাইকুম, আমার GPS Subscription-এর মেয়াদ শেষ হয়েছে। Renew করতে চাই।',
                ),
                icon: const Icon(Icons.chat_bubble_outline),
                label: const Text('WhatsApp-এ যোগাযোগ করুন'),
              ),
            ],
          ],
        );
      case 'rejected':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _infoBox(
              reason.isEmpty ? 'আবেদনটি বাতিল করা হয়েছে।' : 'কারণ: $reason',
              Icons.cancel_outlined,
              NogorColors.danger,
            ),
            const SizedBox(height: 8),
            NogorButton(
              label: 'আবার Apply করুন',
              icon: Icons.refresh,
              expand: false,
              onPressed: () =>
                  model.go(_isGps ? AppRoute.gpsApplyForm : AppRoute.auctionForm),
            ),
          ],
        );
      case 'paid':
        return _infoBox(
          'পেমেন্ট নিশ্চিত হয়েছে। যাচাই প্রক্রিয়া শুরু হবে।',
          Icons.payments_outlined,
          NogorColors.primary,
        );
      case 'processing':
        return _infoBox(
          'আপনার Chassis Number-এর Auction Sheet যাচাই করা হচ্ছে।',
          Icons.search,
          Colors.orange,
        );
      case 'done':
        return _infoBox(
          'Auction Sheet আপনার WhatsApp নম্বরে পাঠানো হয়েছে।',
          Icons.verified,
          NogorColors.success,
        );
      case 'notfound':
        final rs = (app['refundStatus'] as String?) ?? '';
        final note = (app['refundNote'] as String?) ?? '';
        final rsBn = switch (rs) {
          'pending' => 'Refund Pending',
          'refunded' => 'Refunded',
          'adjusted' => 'সমন্বয় করা হয়েছে',
          _ => rs,
        };
        return _infoBox(
          'Sheet পাওয়া যায়নি। ${note.isNotEmpty ? 'কারণ: $note ' : ''}${rsBn.isNotEmpty ? 'Refund: $rsBn' : ''}',
          Icons.error_outline,
          NogorColors.danger,
        );
      default:
        return const SizedBox.shrink();
    }
  }
}

class _CredentialsBlock extends StatefulWidget {
  const _CredentialsBlock({required this.uid});

  final String uid;

  @override
  State<_CredentialsBlock> createState() => _CredentialsBlockState();
}

class _CredentialsBlockState extends State<_CredentialsBlock> {
  bool _showPassword = false;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Map<String, dynamic>?>(
      stream: FirestoreService.gpsCredentialsStream(widget.uid),
      builder: (context, snap) {
        final creds = snap.data;
        if (creds == null) return const SizedBox.shrink();
        final username = (creds['username'] as String?) ?? '';
        final password = (creds['password'] as String?) ?? '';
        if (username.isEmpty) return const SizedBox.shrink();
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: NogorColors.background,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: NogorColors.muted.withValues(alpha: 0.25),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'আপনার GPS লগইন তথ্য',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(child: Text('Username: $username')),
                  IconButton(
                    tooltip: 'কপি করুন',
                    icon: const Icon(Icons.copy, size: 17),
                    onPressed: () => copyToClipboard(context, username),
                  ),
                ],
              ),
              if (password.isNotEmpty)
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _showPassword
                            ? 'Password: $password'
                            : 'Password: ••••••••',
                      ),
                    ),
                    IconButton(
                      tooltip: _showPassword ? 'লুকান' : 'দেখুন',
                      icon: Icon(
                        _showPassword ? Icons.visibility_off : Icons.visibility,
                        size: 18,
                      ),
                      onPressed: () =>
                          setState(() => _showPassword = !_showPassword),
                    ),
                    IconButton(
                      tooltip: 'কপি করুন',
                      icon: const Icon(Icons.copy, size: 17),
                      onPressed: () => copyToClipboard(context, password),
                    ),
                  ],
                ),
            ],
          ),
        );
      },
    );
  }
}
