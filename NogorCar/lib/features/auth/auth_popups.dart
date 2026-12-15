import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../core/app_model.dart';
import '../../core/constants.dart';
import '../../core/services/auth_service.dart';
import '../../core/services/firestore_service.dart';
import '../../core/services/notification_service.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

/// Shows the registration popup; on success runs the post-login flow.
Future<void> showRegistrationPopup(
  BuildContext context, {
  required AppModel model,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _RegistrationDialog(model: model),
  );
  if (ok == true && context.mounted) {
    await afterLoginFlow(context, model);
  }
}

/// Shows the login popup (decides registration vs login via the switch action).
Future<void> showLoginPopup(
  BuildContext context, {
  required AppModel model,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _LoginDialog(model: model),
  );
  if (ok == true && context.mounted) {
    await afterLoginFlow(context, model);
  }
}

/// Post-login order (prompt step 2): unseen popup once → notification
/// permission → remembered pending form.
Future<void> afterLoginFlow(BuildContext context, AppModel model) async {
  final uid = model.uid;
  if (uid == null) return;

  try {
    final popup = await FirestoreService.fetchUnseenPopup(uid);
    if (popup != null && context.mounted) {
      await showUnseenPopup(context, popup, uid);
    }
  } catch (_) {
    // popup is best-effort
  }

  if (!context.mounted) return;
  await NotificationService.requestPermissionAndRegister();
  if (!context.mounted) return;

  final action = model.pendingAction;
  model.pendingAction = PendingAction.none;
  switch (action) {
    case PendingAction.gpsApply:
      model.go(AppRoute.gpsApplyForm);
    case PendingAction.auctionApply:
      model.go(AppRoute.auctionForm);
    case PendingAction.goGps:
      model.go(AppRoute.gpsLiveMap);
    case PendingAction.none:
      break;
  }
}

Future<void> showUnseenPopup(
  BuildContext context,
  Map<String, dynamic> popup,
  String uid,
) async {
  final imageUrl = popup['imageUrl'] as String?;
  final text = (popup['text'] as String?) ?? '';
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (imageUrl != null && imageUrl.isNotEmpty)
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: CachedNetworkImage(
                  imageUrl: imageUrl,
                  height: 180,
                  fit: BoxFit.cover,
                  errorWidget: (_, __, ___) => const SizedBox.shrink(),
                ),
              ),
            if (text.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(text),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('ঠিক আছে'),
        ),
      ],
    ),
  );
  // Any dismissal (button or barrier) marks this version seen for the user.
  FirestoreService.markPopupSeen('${popup['id']}', uid).catchError((_) {});
}

class _RegistrationDialog extends StatefulWidget {
  const _RegistrationDialog({required this.model});

  final AppModel model;

  @override
  State<_RegistrationDialog> createState() => _RegistrationDialogState();
}

class _RegistrationDialogState extends State<_RegistrationDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _mobileCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _refCtrl = TextEditingController();
  String _profession = kProfessions.first;
  String _tag = 'gps';
  bool _terms = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _refCtrl.text = widget.model.referralCodeFrom ?? '';
    final captured = widget.model.referralTag;
    if (captured == 'gps' || captured == 'auction') {
      _tag = captured!;
    } else if (widget.model.pendingAction == PendingAction.auctionApply) {
      _tag = 'auction';
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _mobileCtrl.dispose();
    _passCtrl.dispose();
    _refCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (!_formKey.currentState!.validate()) return;
    if (!_terms) {
      showSnack(context, 'শর্তাবলীতে সম্মত হতে হবে', isError: true);
      return;
    }
    setState(() => _busy = true);
    try {
      await AuthService.register(
        name: _nameCtrl.text.trim(),
        mobile: _mobileCtrl.text.trim(),
        profession: _profession,
        password: _passCtrl.text,
        referralCodeFrom: _refCtrl.text.trim().isEmpty
            ? null
            : _refCtrl.text.trim(),
        referralTag: _refCtrl.text.trim().isEmpty ? null : _tag,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        showSnack(context, AuthService.fnError(e), isError: true);
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _switchToLogin() async {
    Navigator.of(context).pop(false);
    if (mounted) {
      await showLoginPopup(context, model: widget.model);
    }
  }

  Future<void> _openDoc(String key) async {
    final url = widget.model.homeConfig?[key] as String?;
    if (url == null || url.isEmpty) {
      showSnack(context, 'শীঘ্রই আসছে');
      return;
    }
    await openExternalUrl(context, url);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('নিবন্ধন করুন'),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              NogorField(
                controller: _nameCtrl,
                label: 'আপনার নাম',
                prefixIcon: Icons.person_outline,
                validator: nameValidator,
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 12),
              NogorField(
                controller: _mobileCtrl,
                label: 'মোবাইল নম্বর',
                hint: '01XXXXXXXXX',
                prefixIcon: Icons.phone_outlined,
                keyboardType: TextInputType.phone,
                validator: mobileValidator,
                textInputAction: TextInputAction.next,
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
                onChanged: (v) => setState(() => _profession = v ?? _profession),
              ),
              const SizedBox(height: 12),
              PasswordField(
                controller: _passCtrl,
                label: 'Password',
                hint: 'কমপক্ষে ৬ অক্ষর',
                validator: passwordValidator,
                textInputAction: TextInputAction.done,
              ),
              const SizedBox(height: 12),
              NogorField(
                controller: _refCtrl,
                label: 'Referral Code (ঐচ্ছিক)',
                prefixIcon: Icons.card_giftcard_outlined,
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const Text('Referral ধরন:'),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: const Text('GPS'),
                    selected: _tag == 'gps',
                    onSelected: (_) => setState(() => _tag = 'gps'),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: const Text('Auction'),
                    selected: _tag == 'auction',
                    onSelected: (_) => setState(() => _tag = 'auction'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Checkbox(
                    value: _terms,
                    onChanged: (v) => setState(() => _terms = v ?? false),
                  ),
                  Expanded(
                    child: Wrap(
                      children: [
                        const Text('আমি '),
                        InkWell(
                          onTap: () => _openDoc('termsUrl'),
                          child: const Text(
                            'Terms',
                            style: TextStyle(
                              color: NogorColors.primary,
                              fontWeight: FontWeight.w700,
                              decoration: TextDecoration.underline,
                            ),
                          ),
                        ),
                        const Text(' ও '),
                        InkWell(
                          onTap: () => _openDoc('privacyUrl'),
                          child: const Text(
                            'Privacy Policy',
                            style: TextStyle(
                              color: NogorColors.primary,
                              fontWeight: FontWeight.w700,
                              decoration: TextDecoration.underline,
                            ),
                          ),
                        ),
                        const Text(' মেনে চলতে সম্মত আছি।'),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              NogorButton(
                label: 'নিবন্ধন করুন',
                icon: Icons.app_registration_outlined,
                loading: _busy,
                onPressed: _submit,
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: _busy ? null : _switchToLogin,
                child: const Text('অ্যাকাউন্ট আছে? লগইন করুন'),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: const Text('বন্ধ করুন'),
        ),
      ],
    );
  }
}

class _LoginDialog extends StatefulWidget {
  const _LoginDialog({required this.model});

  final AppModel model;

  @override
  State<_LoginDialog> createState() => _LoginDialogState();
}

class _LoginDialogState extends State<_LoginDialog> {
  final _formKey = GlobalKey<FormState>();
  final _mobileCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _mobileCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (!_formKey.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await AuthService.login(
        mobile: _mobileCtrl.text.trim(),
        password: _passCtrl.text,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        showSnack(context, AuthService.fnError(e), isError: true);
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _forgot() async {
    final number = widget.model.homeConfig?['whatsapp'] as String?;
    if (number == null || number.isEmpty) {
      showSnack(context, 'WhatsApp নম্বর এখনো সেট করা হয়নি', isError: true);
      return;
    }
    final mobile = _mobileCtrl.text.trim();
    final msg =
        'আসসালামু আলাইকুম, আমি আমার NogorCar Password ভুলে গেছি।${mobile.isNotEmpty ? ' আমার নম্বর: $mobile' : ''}';
    await openWhatsApp(context, number, msg);
  }

  Future<void> _switchToRegister() async {
    Navigator.of(context).pop(false);
    if (mounted) {
      await showRegistrationPopup(context, model: widget.model);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('লগইন করুন'),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              NogorField(
                controller: _mobileCtrl,
                label: 'মোবাইল নম্বর',
                hint: '01XXXXXXXXX',
                prefixIcon: Icons.phone_outlined,
                keyboardType: TextInputType.phone,
                validator: mobileValidator,
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 12),
              PasswordField(
                controller: _passCtrl,
                label: 'Password',
                validator: passwordValidator,
                textInputAction: TextInputAction.done,
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: _forgot,
                  child: const Text('Password ভুলে গেছেন?'),
                ),
              ),
              NogorButton(
                label: 'লগইন করুন',
                icon: Icons.login,
                loading: _busy,
                onPressed: _submit,
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _busy
                    ? null
                    : () {
                        Navigator.of(context).pop(false);
                        widget.model.go(AppRoute.adminLogin);
                      },
                icon: const Icon(Icons.admin_panel_settings_outlined),
                label: const Text('Admin Login'),
              ),
              TextButton(
                onPressed: _busy ? null : _switchToRegister,
                child: const Text('নতুন অ্যাকাউন্ট? নিবন্ধন করুন'),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: const Text('বন্ধ করুন'),
        ),
      ],
    );
  }
}
