import 'dart:math';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_model.dart';
import '../../core/constants.dart';
import '../../core/services/auth_service.dart';
import '../../core/services/draft_store.dart';
import '../../core/services/firestore_service.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../auth/auth_popups.dart';

String newUuidV4() {
  final rnd = Random.secure();
  final bytes = List<int>.generate(16, (_) => rnd.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

/// Admin text + price + bKash header shown on top of both apply forms.
class ApplyHeader extends StatelessWidget {
  const ApplyHeader({super.key, required this.cfg, required this.prefix});

  final Map<String, dynamic>? cfg;
  final String prefix; // 'gps' | 'auction'

  @override
  Widget build(BuildContext context) {
    final adminText = cfg?['adminText'] as String?;
    final price = cfg?['${prefix}Price'];
    final bkash = cfg?['${prefix}Bkash'] as String?;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (adminText != null && adminText.isNotEmpty) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(adminText),
            ),
          ),
          const SizedBox(height: 12),
        ],
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (price != null)
                  Text(
                    'মূল্য: ${fmtTaka(price)} / ৩০ দিন',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  )
                else
                  const Text('দাম এখনো নির্ধারণ করা হয়নি — শীঘ্রই আসছে'),
                if (bkash != null && bkash.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: Text('bKash (Payment): $bkash')),
                      IconButton(
                        tooltip: 'কপি করুন',
                        icon: const Icon(Icons.copy, size: 18),
                        onPressed: () => copyToClipboard(context, bkash),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
      ],
    );
  }
}

abstract class _ApplyFormBaseState<T extends StatefulWidget> extends State<T> {
  final formKey = GlobalKey<FormState>();
  final carNameCtrl = TextEditingController();
  final chassisCtrl = TextEditingController();
  final bkashCtrl = TextEditingController();
  final txnCtrl = TextEditingController();
  final whatsappCtrl = TextEditingController();

  /// Created once when the form opens; retries reuse it (idempotent submit).
  final String requestId = newUuidV4();
  bool busy = false;
  bool draftLoaded = false;

  String get draftForm;

  Future<void> loadDraft(String uid) async {
    final draft = await DraftStore.load(uid, draftForm);
    if (!mounted) return;
    setState(() {
      carNameCtrl.text = draft['carName'] ?? '';
      chassisCtrl.text = draft['chassisNumber'] ?? '';
      bkashCtrl.text = draft['bkashNumber'] ?? '';
      txnCtrl.text = draft['transactionId'] ?? '';
      whatsappCtrl.text = draft['whatsappNumber'] ?? '';
      draftLoaded = true;
    });
  }

  void saveDraft(String uid) {
    if (!draftLoaded) return;
    DraftStore.save(uid, draftForm, {
      'carName': carNameCtrl.text,
      'chassisNumber': chassisCtrl.text,
      'bkashNumber': bkashCtrl.text,
      'transactionId': txnCtrl.text,
      'whatsappNumber': whatsappCtrl.text,
    });
  }

  @override
  void dispose() {
    carNameCtrl.dispose();
    chassisCtrl.dispose();
    bkashCtrl.dispose();
    txnCtrl.dispose();
    whatsappCtrl.dispose();
    super.dispose();
  }
}

class GpsApplyFormScreen extends StatefulWidget {
  const GpsApplyFormScreen({super.key});

  @override
  State<GpsApplyFormScreen> createState() => _GpsApplyFormScreenState();
}

class _GpsApplyFormScreenState extends _ApplyFormBaseState<GpsApplyFormScreen> {
  @override
  String get draftForm => 'gpsApply';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final model = context.read<AppModel>();
      if (model.uid != null) loadDraft(model.uid!);
    });
  }

  Future<void> _submit(AppModel model) async {
    if (busy || model.uid == null) return;
    if (!formKey.currentState!.validate()) return;
    setState(() => busy = true);
    try {
      await FirestoreService.callFn('submitGpsApplication', {
        'carName': carNameCtrl.text.trim(),
        'bkashNumber': bkashCtrl.text.trim(),
        'transactionId': txnCtrl.text.trim(),
        'requestId': requestId,
      });
      await DraftStore.clear(model.uid!, draftForm);
      if (!mounted) return;
      showSnack(context, 'আবেদন জমা দেওয়া হয়েছে');
      model.go(AppRoute.myApplications);
    } catch (e) {
      if (mounted) {
        showSnack(context, AuthService.fnError(e), isError: true);
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final model = context.watch<AppModel>();
    if (!model.isLoggedIn) {
      return EmptyState(
        icon: Icons.person_outline,
        title: 'আগে লগইন করুন',
        subtitle: 'GPS Apply করতে অ্যাকাউন্ট দরকার।',
        actionLabel: 'লগইন করুন',
        onAction: () => showLoginPopup(context, model: model),
      );
    }
    final cfg = model.homeConfig;
    final ready =
        cfg?['gpsPrice'] != null &&
        (cfg?['gpsBkash'] as String?)?.isNotEmpty == true;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        ApplyHeader(cfg: cfg, prefix: 'gps'),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Form(
              key: formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  NogorField(
                    controller: carNameCtrl,
                    label: 'গাড়ির নাম',
                    hint: 'যেমন: Toyota Corolla',
                    prefixIcon: Icons.directions_car_outlined,
                    validator: nameValidator,
                    onChanged: (_) => saveDraft(model.uid!),
                  ),
                  const SizedBox(height: 12),
                  NogorField(
                    controller: bkashCtrl,
                    label: 'bKash নম্বর (যেখান থেকে Payment করেছেন)',
                    hint: '01XXXXXXXXX',
                    prefixIcon: Icons.phone_android_outlined,
                    keyboardType: TextInputType.phone,
                    validator: mobileValidator,
                    onChanged: (_) => saveDraft(model.uid!),
                  ),
                  const SizedBox(height: 12),
                  NogorField(
                    controller: txnCtrl,
                    label: 'Transaction ID',
                    hint: 'bKash Payment-এর নিচে পাবেন',
                    prefixIcon: Icons.receipt_long_outlined,
                    helperText: 'Transaction ID bKash Payment-এর নিচে পাবেন',
                    validator: txnValidator,
                    onChanged: (_) => saveDraft(model.uid!),
                  ),
                  const SizedBox(height: 16),
                  NogorButton(
                    label: 'আবেদন জমা দিন',
                    icon: Icons.send_outlined,
                    loading: busy,
                    onPressed: ready ? () => _submit(model) : null,
                  ),
                  if (!ready) ...[
                    const SizedBox(height: 8),
                    const Text(
                      'শীঘ্রই আসছে — দাম/bKash নির্ধারণ হলে আবেদন করা যাবে।',
                      style: TextStyle(color: NogorColors.muted),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class AuctionFormScreen extends StatefulWidget {
  const AuctionFormScreen({super.key});

  @override
  State<AuctionFormScreen> createState() => _AuctionFormScreenState();
}

class _AuctionFormScreenState extends _ApplyFormBaseState<AuctionFormScreen> {
  @override
  String get draftForm => 'auctionApply';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final model = context.read<AppModel>();
      if (model.uid != null) loadDraft(model.uid!);
    });
  }

  Future<void> _submit(AppModel model) async {
    if (busy || model.uid == null) return;
    if (!formKey.currentState!.validate()) return;
    setState(() => busy = true);
    try {
      await FirestoreService.callFn('submitAuctionApplication', {
        'chassisNumber': chassisCtrl.text.trim(),
        'bkashNumber': bkashCtrl.text.trim(),
        'transactionId': txnCtrl.text.trim(),
        'whatsappNumber': whatsappCtrl.text.trim(),
        'requestId': requestId,
      });
      await DraftStore.clear(model.uid!, draftForm);
      if (!mounted) return;
      showSnack(context, 'আবেদন জমা দেওয়া হয়েছে');
      model.go(AppRoute.myApplications);
    } catch (e) {
      if (mounted) {
        showSnack(context, AuthService.fnError(e), isError: true);
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final model = context.watch<AppModel>();
    if (!model.isLoggedIn) {
      return EmptyState(
        icon: Icons.person_outline,
        title: 'আগে লগইন করুন',
        subtitle: 'Auction Sheet যাচাইয়ে অ্যাকাউন্ট দরকার।',
        actionLabel: 'লগইন করুন',
        onAction: () => showLoginPopup(context, model: model),
      );
    }
    final cfg = model.homeConfig;
    final ready =
        cfg?['auctionPrice'] != null &&
        (cfg?['auctionBkash'] as String?)?.isNotEmpty == true;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        ApplyHeader(cfg: cfg, prefix: 'auction'),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Form(
              key: formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  NogorField(
                    controller: chassisCtrl,
                    label: 'Chassis Number',
                    hint: 'Auction Sheet-এর Chassis Number',
                    prefixIcon: Icons.tag_outlined,
                    validator: chassisValidator,
                    onChanged: (_) => saveDraft(model.uid!),
                  ),
                  const SizedBox(height: 12),
                  NogorField(
                    controller: bkashCtrl,
                    label: 'bKash নম্বর (যেখান থেকে Payment করেছেন)',
                    hint: '01XXXXXXXXX',
                    prefixIcon: Icons.phone_android_outlined,
                    keyboardType: TextInputType.phone,
                    validator: mobileValidator,
                    onChanged: (_) => saveDraft(model.uid!),
                  ),
                  const SizedBox(height: 12),
                  NogorField(
                    controller: txnCtrl,
                    label: 'Transaction ID',
                    hint: 'bKash Payment-এর নিচে পাবেন',
                    prefixIcon: Icons.receipt_long_outlined,
                    helperText: 'Transaction ID bKash Payment-এর নিচে পাবেন',
                    validator: txnValidator,
                    onChanged: (_) => saveDraft(model.uid!),
                  ),
                  const SizedBox(height: 12),
                  NogorField(
                    controller: whatsappCtrl,
                    label: 'WhatsApp নম্বর (Sheet যেখানে যাবে)',
                    hint: '01XXXXXXXXX',
                    prefixIcon: Icons.chat_bubble_outline,
                    keyboardType: TextInputType.phone,
                    validator: mobileValidator,
                    onChanged: (_) => saveDraft(model.uid!),
                  ),
                  const SizedBox(height: 16),
                  NogorButton(
                    label: 'যাচাইয়ের আবেদন জমা দিন',
                    icon: Icons.verified_outlined,
                    color: NogorColors.accent,
                    loading: busy,
                    onPressed: ready ? () => _submit(model) : null,
                  ),
                  if (!ready) ...[
                    const SizedBox(height: 8),
                    const Text(
                      'শীঘ্রই আসছে — দাম/bKash নির্ধারণ হলে আবেদন করা যাবে।',
                      style: TextStyle(color: NogorColors.muted),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// Re-exported helper so callers can show function errors uniformly.
String applyFnError(Object e) {
  if (e is FirebaseFunctionsException) return AuthService.fnError(e);
  return AuthService.fnError(e);
}
