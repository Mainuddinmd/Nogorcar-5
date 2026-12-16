import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_model.dart';
import '../../core/constants.dart';
import '../../core/services/auth_service.dart';
import '../../core/services/firestore_service.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../auth/auth_popups.dart';

String referralLink(Map<String, dynamic>? cfg, String code, String tag) =>
    '$kReferralBaseUrl?ref=$code&tag=$tag';

String referralMessage(Map<String, dynamic>? cfg, String code, String tag) {
  final link = referralLink(cfg, code, tag);
  final template = cfg?['shareMessage'] as String?;
  if (template != null && template.isNotEmpty) {
    return template.replaceAll('{link}', link).replaceAll('{code}', code);
  }
  return 'NogorCar-এ যোগ দিন এবং GPS/Auction সেবা নিন: $link';
}

Future<void> showDeleteAccountDialog(
  BuildContext context,
  AppModel model,
) async {
  final passCtrl = TextEditingController();
  final formKey = GlobalKey<FormState>();
  var busy = false;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) => AlertDialog(
        title: const Text('অ্যাকাউন্ট মুছে ফেলুন'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'সতর্কতা: অ্যাকাউন্ট মুছে ফেললে GPS সাবস্ক্রিপশন বন্ধ হয়ে যাবে এবং কোনো টাকা ফেরত দেওয়া হবে না। এই কাজ ফেরানো যাবে না।',
                style: TextStyle(color: NogorColors.danger),
              ),
              const SizedBox(height: 12),
              PasswordField(
                controller: passCtrl,
                label: 'Password নিশ্চিত করুন',
                validator: passwordValidator,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.of(ctx).pop(),
            child: const Text('বাতিল'),
          ),
          TextButton(
            onPressed: busy
                ? null
                : () async {
                    if (!formKey.currentState!.validate()) return;
                    setDialogState(() => busy = true);
                    try {
                      await AuthService.deleteAccount(passCtrl.text);
                      if (ctx.mounted) {
                        Navigator.of(ctx).pop();
                        model.goHome();
                        showSnack(context, 'অ্যাকাউন্ট মুছে ফেলা হয়েছে');
                      }
                    } catch (e) {
                      if (ctx.mounted) {
                        showSnack(ctx, AuthService.fnError(e), isError: true);
                        setDialogState(() => busy = false);
                      }
                    }
                  },
            style: TextButton.styleFrom(foregroundColor: NogorColors.danger),
            child: busy ? const Text('মুছছি…') : const Text('মুছে ফেলুন'),
          ),
        ],
      ),
    ),
  );
  passCtrl.dispose();
}

class ProfileMenuScreen extends StatelessWidget {
  const ProfileMenuScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final model = context.watch<AppModel>();
    if (!model.isLoggedIn) {
      return EmptyState(
        icon: Icons.person_outline,
        title: 'লগইন করা হয়নি',
        subtitle: 'প্রোফাইল দেখতে লগইন করুন।',
        actionLabel: 'লগইন করুন',
        onAction: () => showLoginPopup(context, model: model),
      );
    }

    final uid = model.uid!;
    final user = model.userData ?? <String, dynamic>{};
    final name = (user['name'] as String?) ?? 'ব্যবহারকারী';
    final mobile = (user['mobile'] as String?) ?? '';
    final profession = (user['profession'] as String?) ?? '';
    final code = model.referralCode ?? '';
    final joinDate = FirestoreService.tsToDate(user['joinDate']);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 28,
                  backgroundColor: NogorColors.primary,
                  child: Text(
                    name.isNotEmpty ? name.characters.first : '?',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        '$mobile${profession.isNotEmpty ? ' • $profession' : ''}',
                        style: const TextStyle(color: NogorColors.muted),
                      ),
                      if (joinDate != null)
                        Text(
                          'যোগ দিয়েছেন: ${fmtDateBn(joinDate)}',
                          style: const TextStyle(
                            color: NogorColors.muted,
                            fontSize: 12,
                          ),
                        ),
                    ],
                  ),
                ),
                if (model.isAdmin)
                  const Chip(
                    avatar: Icon(Icons.admin_panel_settings, size: 16),
                    label: Text('Admin'),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        SectionCard(
          title: 'আমার Referral Code',
          icon: Icons.card_giftcard_outlined,
          trailing: code.isEmpty
              ? null
              : IconButton(
                  tooltip: 'কপি করুন',
                  icon: const Icon(Icons.copy),
                  onPressed: () => copyToClipboard(context, code),
                ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                code.isEmpty ? '—' : code,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.5,
                ),
              ),
              const SizedBox(height: 8),
              StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: FirestoreService.db
                    .collection('referrals')
                    .where('referrerUid', isEqualTo: uid)
                    .orderBy('createdAt', descending: true)
                    .snapshots(),
                builder: (context, snap) {
                  final docs = snap.data?.docs ?? const [];
                  int count(String s) => docs
                      .where((d) => (d.data()['status'] as String?) == s)
                      .length;
                  final rewarded = docs
                      .where((d) => d.data()['rewardGiven'] == true)
                      .length;
                  return Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Chip(label: Text('মোট: ${docs.length}')),
                      Chip(label: Text('Pending: ${count('pending')}')),
                      Chip(label: Text('Confirmed: ${count('confirmed')}')),
                      Chip(label: Text('Rejected: ${count('rejected')}')),
                      Chip(
                        avatar: const Icon(Icons.verified, size: 16),
                        label: Text('পুরস্কার পেয়েছেন: $rewarded'),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: NogorButton(
                      label: 'GPS Link শেয়ার',
                      icon: Icons.share,
                      expand: false,
                      onPressed: code.isEmpty
                          ? null
                          : () => shareViaSheet(
                              context,
                              referralMessage(model.homeConfig, code, 'gps'),
                              subject: 'NogorCar GPS',
                            ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: NogorButton(
                      label: 'Auction Link শেয়ার',
                      icon: Icons.share,
                      color: NogorColors.accent,
                      expand: false,
                      onPressed: code.isEmpty
                          ? null
                          : () => shareViaSheet(
                              context,
                              referralMessage(
                                model.homeConfig,
                                code,
                                'auction',
                              ),
                              subject: 'NogorCar Auction',
                            ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.description_outlined),
                title: const Text('My Applications'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => model.go(AppRoute.myApplications),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.manage_accounts_outlined),
                title: const Text('My Account'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => model.go(AppRoute.myAccount),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.notifications_outlined),
                title: const Text('Notices'),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (model.unreadCount > 0)
                      Badge(label: Text('${model.unreadCount}')),
                    const SizedBox(width: 4),
                    const Icon(Icons.chevron_right),
                  ],
                ),
                onTap: () => model.go(AppRoute.notices),
              ),
              if (model.isAdmin) ...[
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.admin_panel_settings_outlined),
                  title: const Text('Admin Panel'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => model.go(AppRoute.adminPanel),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.logout, color: NogorColors.danger),
                title: const Text(
                  'Logout',
                  style: TextStyle(color: NogorColors.danger),
                ),
                onTap: () async {
                  final ok = await showConfirmDialog(
                    context,
                    title: 'Logout করবেন?',
                    body:
                        'সব ডিভাইস থেকে লগআউট হবে এবং GPS session বন্ধ হয়ে যাবে।',
                    confirmLabel: 'Logout',
                    danger: true,
                  );
                  if (!ok) return;
                  await AuthService.logout();
                  model.goHome();
                },
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(
                  Icons.delete_forever_outlined,
                  color: NogorColors.danger,
                ),
                title: const Text(
                  'Account Delete',
                  style: TextStyle(color: NogorColors.danger),
                ),
                onTap: () => showDeleteAccountDialog(context, model),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class MyAccountScreen extends StatefulWidget {
  const MyAccountScreen({super.key});

  @override
  State<MyAccountScreen> createState() => _MyAccountScreenState();
}

class _MyAccountScreenState extends State<MyAccountScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _mobileCtrl = TextEditingController();
  final _oldPassCtrl = TextEditingController();
  final _newPassCtrl = TextEditingController();
  final _confirmPassCtrl = TextEditingController();
  String? _profession;
  bool _busy = false;
  bool _seeded = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _mobileCtrl.dispose();
    _oldPassCtrl.dispose();
    _newPassCtrl.dispose();
    _confirmPassCtrl.dispose();
    super.dispose();
  }

  void _seed(AppModel model) {
    if (_seeded) return;
    _seeded = true;
    final user = model.userData ?? <String, dynamic>{};
    _nameCtrl.text = (user['name'] as String?) ?? '';
    _mobileCtrl.text = (user['mobile'] as String?) ?? '';
    final p = user['profession'] as String?;
    _profession = (p != null && kProfessions.contains(p))
        ? p
        : kProfessions.first;
  }

  Future<void> _saveProfile() async {
    if (_busy || !_formKey.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await AuthService.updateProfile({
        'name': _nameCtrl.text.trim(),
        'mobile': _mobileCtrl.text.trim(),
        'profession': _profession,
      });
      if (mounted) showSnack(context, 'সংরক্ষণ করা হয়েছে');
    } catch (e) {
      if (mounted) showSnack(context, AuthService.fnError(e), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _changePassword(AppModel model) async {
    if (_busy) return;
    final oldPw = _oldPassCtrl.text;
    final newPw = _newPassCtrl.text;
    if (oldPw.isEmpty || newPw.length < 6) {
      showSnack(
        context,
        'সঠিক Password দিন (নতুনটি কমপক্ষে ৬ অক্ষর)',
        isError: true,
      );
      return;
    }
    if (newPw != _confirmPassCtrl.text) {
      showSnack(context, 'নতুন Password মিলছে না', isError: true);
      return;
    }
    setState(() => _busy = true);
    try {
      await AuthService.changePassword(oldPassword: oldPw, newPassword: newPw);
      await AuthService.logout();
      if (mounted) {
        model.goHome();
        showSnack(context, 'Password বদলানো হয়েছে — আবার লগইন করুন');
      }
    } catch (e) {
      if (mounted) {
        showSnack(context, AuthService.fnError(e), isError: true);
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final model = context.watch<AppModel>();
    _seed(model);
    if (!model.isLoggedIn) {
      return const EmptyState(
        title: 'লগইন করা হয়নি',
        subtitle: 'My Account দেখতে লগইন করুন।',
      );
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SectionCard(
          title: 'ব্যক্তিগত তথ্য',
          icon: Icons.person_outline,
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                NogorField(
                  controller: _nameCtrl,
                  label: 'নাম',
                  prefixIcon: Icons.person_outline,
                  validator: nameValidator,
                ),
                const SizedBox(height: 12),
                NogorField(
                  controller: _mobileCtrl,
                  label: 'মোবাইল নম্বর',
                  hint: '01XXXXXXXXX',
                  prefixIcon: Icons.phone_outlined,
                  keyboardType: TextInputType.phone,
                  validator: mobileValidator,
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _profession,
                  decoration: const InputDecoration(
                    labelText: 'পেশা',
                    prefixIcon: Icon(Icons.work_outline),
                  ),
                  items: kProfessions
                      .map((p) => DropdownMenuItem(value: p, child: Text(p)))
                      .toList(),
                  onChanged: (v) => setState(() => _profession = v),
                ),
                const SizedBox(height: 16),
                NogorButton(
                  label: 'সংরক্ষণ করুন',
                  icon: Icons.save_outlined,
                  loading: _busy,
                  onPressed: _saveProfile,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        SectionCard(
          title: 'Password বদলান',
          icon: Icons.lock_outline,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PasswordField(
                controller: _oldPassCtrl,
                label: 'পুরনো Password',
                validator: passwordValidator,
              ),
              const SizedBox(height: 12),
              PasswordField(
                controller: _newPassCtrl,
                label: 'নতুন Password',
                validator: passwordValidator,
              ),
              const SizedBox(height: 12),
              PasswordField(
                controller: _confirmPassCtrl,
                label: 'নতুন Password আবার লিখুন',
                validator: passwordValidator,
              ),
              const SizedBox(height: 16),
              NogorButton(
                label: 'Password বদলান',
                icon: Icons.key_outlined,
                loading: _busy,
                onPressed: () => _changePassword(model),
              ),
              const SizedBox(height: 8),
              const Text(
                'Password বদলালে সব ডিভাইস থেকে লগআউট হবে।',
                style: TextStyle(color: NogorColors.muted, fontSize: 12),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SectionCard(
          title: 'বিপজ্জনক এলাকা',
          icon: Icons.warning_amber_rounded,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'অ্যাকাউন্ট মুছে ফেললে GPS সাবস্ক্রিপশন বন্ধ হয়ে যাবে এবং টাকা ফেরত দেওয়া হবে না।',
                style: TextStyle(color: NogorColors.danger),
              ),
              const SizedBox(height: 12),
              NogorButton(
                label: 'Account Delete করুন',
                icon: Icons.delete_forever_outlined,
                color: NogorColors.danger,
                onPressed: () => showDeleteAccountDialog(context, model),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class NoticesScreen extends StatelessWidget {
  const NoticesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final model = context.watch<AppModel>();
    if (!model.isLoggedIn) {
      return const EmptyState(
        icon: Icons.notifications_off_outlined,
        title: 'লগইন করা হয়নি',
        subtitle: 'নোটিস দেখতে লগইন করুন।',
      );
    }
    final uid = model.uid!;

    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: FirestoreService.noticesStream(uid),
      builder: (context, snap) {
        if (snap.hasError) {
          return ErrorRetry(
            message: 'নোটিস লোড করা যায়নি। সংযোগ যাচাই করুন।',
            onRetry: () {},
          );
        }
        if (!snap.hasData) return const SkeletonCardList(count: 3);
        final notices = snap.data!;
        if (notices.isEmpty) {
          return const EmptyState(
            icon: Icons.notifications_none,
            title: 'কোনো নোটিস নেই',
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: notices.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, i) {
            final n = notices[i];
            final readBy = (n['readBy'] as List?) ?? const [];
            final unread = !readBy.contains(uid);
            final created = FirestoreService.tsToDate(n['createdAt']);
            final imageUrl = n['imageUrl'] as String?;
            return Card(
              child: ListTile(
                leading: Icon(
                  unread
                      ? Icons.mark_email_unread_outlined
                      : Icons.mail_outline,
                  color: unread ? NogorColors.primary : NogorColors.muted,
                ),
                title: Text(
                  '${n['title'] ?? ''}',
                  style: TextStyle(
                    fontWeight: unread ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (imageUrl != null && imageUrl.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: CachedNetworkImage(
                          imageUrl: imageUrl,
                          height: 140,
                          width: double.infinity,
                          fit: BoxFit.cover,
                          errorWidget: (_, _, _) => const SizedBox.shrink(),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    Text('${n['body'] ?? ''}'),
                    if (created != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        fmtDateTimeBn(created),
                        style: const TextStyle(
                          color: NogorColors.muted,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
                onTap: unread
                    ? () => FirestoreService.markNoticeRead('${n['id']}', uid)
                    : null,
              ),
            );
          },
        );
      },
    );
  }
}
