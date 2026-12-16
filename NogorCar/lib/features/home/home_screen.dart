import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_model.dart';
import '../../core/constants.dart';
import '../../core/services/firestore_service.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../auth/auth_popups.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final model = context.watch<AppModel>();
    return StreamBuilder<Map<String, dynamic>>(
      stream: FirestoreService.configStream(),
      initialData: model.homeConfig,
      builder: (context, snap) {
        final cfg = snap.data ?? model.homeConfig ?? <String, dynamic>{};
        return _HomeBody(cfg: cfg, offline: snap.hasError, model: model);
      },
    );
  }
}

class _HomeBody extends StatefulWidget {
  const _HomeBody({
    required this.cfg,
    required this.offline,
    required this.model,
  });

  final Map<String, dynamic> cfg;
  final bool offline;
  final AppModel model;

  @override
  State<_HomeBody> createState() => _HomeBodyState();
}

class _HomeBodyState extends State<_HomeBody> {
  int _sliderIndex = 0;
  int _retryTick = 0;

  Map<String, dynamic> get cfg => widget.cfg;
  AppModel get model => widget.model;

  List<String> get _sliderImages {
    final v = cfg['sliderImages'];
    if (v is List) {
      return v.whereType<String>().where((s) => s.isNotEmpty).toList();
    }
    return const [];
  }

  String? get _adminText {
    final v = cfg['adminText'];
    return v is String && v.trim().isNotEmpty ? v : null;
  }

  String? get _whatsapp {
    final v = cfg['whatsapp'];
    return v is String && v.trim().isNotEmpty ? v : null;
  }

  bool get _gpsReady =>
      cfg['gpsPrice'] != null &&
      (cfg['gpsBkash'] as String?)?.isNotEmpty == true;
  bool get _auctionReady =>
      cfg['auctionPrice'] != null &&
      (cfg['auctionBkash'] as String?)?.isNotEmpty == true;

  Future<void> _applyGps() async {
    if (!model.isLoggedIn) {
      model.pendingAction = PendingAction.gpsApply;
      await showRegistrationPopup(context, model: model);
    } else {
      model.go(AppRoute.gpsApplyForm);
    }
  }

  Future<void> _applyAuction() async {
    if (!model.isLoggedIn) {
      model.pendingAction = PendingAction.auctionApply;
      await showRegistrationPopup(context, model: model);
    } else {
      model.go(AppRoute.auctionForm);
    }
  }

  Future<void> _openGps() async {
    if (!model.isLoggedIn) {
      model.pendingAction = PendingAction.goGps;
      await showRegistrationPopup(context, model: model);
    } else {
      model.go(AppRoute.gpsLiveMap);
    }
  }

  Future<void> _refresh() async {
    try {
      final snap = await FirestoreService.db.doc('config/public').get();
      final data = snap.data();
      if (data != null) {
        model.setHomeConfig(data);
        await FirestoreService.cacheConfig(data);
      }
    } catch (_) {
      if (mounted) {
        showSnack(
          context,
          'আপডেট করা যায়নি — সংযোগ যাচাই করুন',
          isError: true,
        );
      }
    }
  }

  Widget _priceBlock(String prefix) {
    final price = cfg['${prefix}Price'];
    final bkash = cfg['${prefix}Bkash'] as String?;
    final rows = <Widget>[];
    if (price != null) {
      rows.add(
        Row(
          children: [
            const Icon(
              Icons.payments_outlined,
              size: 18,
              color: NogorColors.muted,
            ),
            const SizedBox(width: 8),
            Text(
              'মূল্য: ${fmtTaka(price)} / ৩০ দিন',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
        ),
      );
    }
    if (bkash != null && bkash.isNotEmpty) {
      rows.add(const SizedBox(height: 8));
      rows.add(
        Row(
          children: [
            const Icon(Icons.phone_android, size: 18, color: NogorColors.muted),
            const SizedBox(width: 8),
            Expanded(child: Text('bKash (Payment): $bkash')),
            IconButton(
              tooltip: 'কপি করুন',
              icon: const Icon(Icons.copy, size: 18),
              onPressed: () => copyToClipboard(context, bkash),
            ),
          ],
        ),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: rows);
  }

  @override
  Widget build(BuildContext context) {
    final images = _sliderImages;
    final whatsapp = _whatsapp;

    return Scaffold(
      floatingActionButton: whatsapp == null
          ? null
          : FloatingActionButton(
              backgroundColor: const Color(0xFF25D366),
              foregroundColor: Colors.white,
              tooltip: 'WhatsApp-এ মেসেজ করুন',
              onPressed: () => openWhatsApp(
                context,
                whatsapp,
                'আসসালামু আলাইকুম, আমার একটি প্রশ্ন আছে।',
              ),
              child: const Icon(Icons.chat_bubble_outline),
            ),
      body: Column(
        children: [
          if (widget.offline)
            Container(
              width: double.infinity,
              color: NogorColors.accent.withValues(alpha: 0.25),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  const Icon(
                    Icons.wifi_off_rounded,
                    size: 18,
                    color: NogorColors.text,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'আপনি offline আছেন — শেষ সংরক্ষিত তথ্য দেখানো হচ্ছে।',
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() => _retryTick++),
                    child: const Text('আবার চেষ্টা'),
                  ),
                ],
              ),
            ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                key: ValueKey(_retryTick),
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                children: [
                  if (images.isNotEmpty) ...[
                    SizedBox(
                      height: 200,
                      child: PageView.builder(
                        itemCount: images.length,
                        onPageChanged: (i) => setState(() => _sliderIndex = i),
                        itemBuilder: (context, i) {
                          return ClipRRect(
                            borderRadius: BorderRadius.circular(16),
                            child: CachedNetworkImage(
                              imageUrl: images[i],
                              fit: BoxFit.cover,
                              placeholder: (_, _) => const NogorSkeletonBox(
                                height: 200,
                                radius: 16,
                              ),
                              errorWidget: (_, _, _) => Container(
                                color: NogorColors.primary.withValues(
                                  alpha: 0.1,
                                ),
                                alignment: Alignment.center,
                                child: const Icon(
                                  Icons.directions_car_filled,
                                  size: 56,
                                  color: NogorColors.primary,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var i = 0; i < images.length; i++)
                          Container(
                            width: i == _sliderIndex ? 20 : 8,
                            height: 8,
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            decoration: BoxDecoration(
                              color: i == _sliderIndex
                                  ? NogorColors.primary
                                  : NogorColors.muted.withValues(alpha: 0.4),
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (_adminText != null) ...[
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(_adminText!),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  SectionCard(
                    title: 'GPS Tracker Subscription',
                    icon: Icons.gps_fixed,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _priceBlock('gps'),
                        const SizedBox(height: 12),
                        NogorButton(
                          label: _gpsReady
                              ? 'GPS Apply করুন'
                              : 'GPS Apply করুন',
                          icon: Icons.speed,
                          onPressed: _gpsReady ? _applyGps : null,
                        ),
                        if (!_gpsReady)
                          const Padding(
                            padding: EdgeInsets.only(top: 8),
                            child: Text(
                              'শীঘ্রই আসছে',
                              style: TextStyle(color: NogorColors.muted),
                            ),
                          ),
                        if (model.isLoggedIn) ...[
                          const SizedBox(height: 8),
                          StreamBuilder<List<Map<String, dynamic>>>(
                            stream: FirestoreService.activeGpsStream(
                              model.uid!,
                            ),
                            builder: (context, snap) {
                              final hasActive =
                                  (snap.data?.isNotEmpty ?? false);
                              if (!hasActive) return const SizedBox.shrink();
                              return NogorButton(
                                label: 'Go to GPS',
                                icon: Icons.map_outlined,
                                color: NogorColors.success,
                                onPressed: _openGps,
                              );
                            },
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  SectionCard(
                    title: 'Auction Sheet Verification',
                    icon: Icons.fact_check_outlined,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _priceBlock('auction'),
                        const SizedBox(height: 4),
                        const Text(
                          'Chassis Number দিলে যাচাই করে Auction Sheet আপনার WhatsApp-এ পাঠানো হবে।',
                          style: TextStyle(color: NogorColors.muted),
                        ),
                        const SizedBox(height: 12),
                        NogorButton(
                          label: 'Auction Sheet যাচাই করুন',
                          icon: Icons.verified_outlined,
                          color: NogorColors.accent,
                          onPressed: _auctionReady ? _applyAuction : null,
                        ),
                        if (!_auctionReady)
                          const Padding(
                            padding: EdgeInsets.only(top: 8),
                            child: Text(
                              'শীঘ্রই আসছে',
                              style: TextStyle(color: NogorColors.muted),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (whatsapp != null) ...[
                    const SizedBox(height: 16),
                    Card(
                      child: ListTile(
                        leading: const Icon(
                          Icons.chat_bubble_outline,
                          color: Color(0xFF25D366),
                        ),
                        title: const Text('সাহায্য দরকার?'),
                        subtitle: Text('WhatsApp: $whatsapp'),
                        trailing: const Icon(Icons.open_in_new),
                        onTap: () => openWhatsApp(
                          context,
                          whatsapp,
                          'আসসালামু আলাইকুম।',
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
