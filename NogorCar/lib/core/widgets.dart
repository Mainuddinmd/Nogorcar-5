import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shimmer/shimmer.dart';
import 'package:url_launcher/url_launcher.dart';

import 'constants.dart';
import 'theme.dart';

// ---------------------------------------------------------------------------
// Validators (Bengali messages)
// ---------------------------------------------------------------------------

String? nameValidator(String? v) {
  if (v == null || v.trim().length < 3) return 'নাম কমপক্ষে ৩ অক্ষরের হতে হবে';
  return null;
}

String? mobileValidator(String? v) {
  if (v == null || !mobileRe.hasMatch(v.trim())) {
    return 'সঠিক মোবাইল নম্বর দিন (01XXXXXXXXX)';
  }
  return null;
}

String? txnValidator(String? v) {
  if (v == null || !txnRe.hasMatch(v.trim())) {
    return 'সঠিক Transaction ID দিন (৬–২০ অক্ষর/সংখ্যা, English)';
  }
  return null;
}

String? chassisValidator(String? v) {
  if (v == null || !chassisRe.hasMatch(v.trim())) {
    return 'সঠিক Chassis Number দিন (কমপক্ষে ৬ অক্ষর, English)';
  }
  return null;
}

String? passwordValidator(String? v) {
  if (v == null || v.length < 6) return 'Password কমপক্ষে ৬ অক্ষরের হতে হবে';
  return null;
}

String? requiredValidator(String? v) {
  if (v == null || v.trim().isEmpty) return 'এই ঘরটি পূরণ করুন';
  return null;
}

// ---------------------------------------------------------------------------
// Buttons & fields
// ---------------------------------------------------------------------------

class NogorButton extends StatelessWidget {
  const NogorButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.color,
    this.loading = false,
    this.expand = true,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final Color? color;
  final bool loading;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final child = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (loading)
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2.4,
              color: Colors.white,
            ),
          )
        else if (icon != null) ...[
          Icon(icon, size: 20),
          const SizedBox(width: 8),
        ],
        if (!loading) Text(label),
      ],
    );
    final btn = ElevatedButton(
      onPressed: loading ? null : onPressed,
      style: color == null
          ? null
          : ElevatedButton.styleFrom(backgroundColor: color),
      child: child,
    );
    return expand ? SizedBox(width: double.infinity, child: btn) : btn;
  }
}

class NogorField extends StatelessWidget {
  const NogorField({
    super.key,
    required this.controller,
    required this.label,
    this.hint,
    this.prefixIcon,
    this.suffixIcon,
    this.obscureText = false,
    this.keyboardType,
    this.validator,
    this.onChanged,
    this.maxLines = 1,
    this.enabled = true,
    this.helperText,
    this.inputFormatters,
    this.textInputAction,
  });

  final TextEditingController controller;
  final String label;
  final String? hint;
  final IconData? prefixIcon;
  final Widget? suffixIcon;
  final bool obscureText;
  final TextInputType? keyboardType;
  final String? Function(String?)? validator;
  final ValueChanged<String>? onChanged;
  final int maxLines;
  final bool enabled;
  final String? helperText;
  final List<TextInputFormatter>? inputFormatters;
  final TextInputAction? textInputAction;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      obscureText: obscureText,
      keyboardType: keyboardType,
      validator: validator,
      onChanged: onChanged,
      maxLines: maxLines,
      enabled: enabled,
      inputFormatters: inputFormatters,
      textInputAction: textInputAction,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        helperText: helperText,
        prefixIcon: prefixIcon == null ? null : Icon(prefixIcon),
        suffixIcon: suffixIcon,
      ),
    );
  }
}

/// Password field with visibility eye toggle (stateful helper).
class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    required this.controller,
    required this.label,
    this.hint,
    this.validator,
    this.onChanged,
    this.textInputAction,
  });

  final TextEditingController controller;
  final String label;
  final String? hint;
  final String? Function(String?)? validator;
  final ValueChanged<String>? onChanged;
  final TextInputAction? textInputAction;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _show = false;

  @override
  Widget build(BuildContext context) {
    return NogorField(
      controller: widget.controller,
      label: widget.label,
      hint: widget.hint,
      prefixIcon: Icons.lock_outline,
      obscureText: !_show,
      validator: widget.validator,
      onChanged: widget.onChanged,
      textInputAction: widget.textInputAction,
      suffixIcon: IconButton(
        icon: Icon(_show ? Icons.visibility_off : Icons.visibility),
        onPressed: () => setState(() => _show = !_show),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// States: empty / error / skeleton
// ---------------------------------------------------------------------------

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    this.icon = Icons.inbox_outlined,
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 56,
              color: NogorColors.muted.withValues(alpha: 0.6),
            ),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 6),
              Text(
                subtitle!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: NogorColors.muted),
              ),
            ],
            if (actionLabel != null) ...[
              const SizedBox(height: 16),
              NogorButton(
                label: actionLabel!,
                onPressed: onAction,
                expand: false,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class ErrorRetry extends StatelessWidget {
  const ErrorRetry({super.key, required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.wifi_off_rounded,
              size: 48,
              color: NogorColors.danger,
            ),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            NogorButton(
              label: 'আবার চেষ্টা করুন',
              icon: Icons.refresh,
              onPressed: onRetry,
              expand: false,
            ),
          ],
        ),
      ),
    );
  }
}

class NogorSkeletonBox extends StatelessWidget {
  const NogorSkeletonBox({
    super.key,
    this.height = 16,
    this.width,
    this.radius = 8,
  });

  final double height;
  final double? width;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Shimmer.fromColors(
      baseColor: const Color(0xFFE2E8F0),
      highlightColor: Colors.white,
      child: Container(
        height: height,
        width: width,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(radius),
        ),
      ),
    );
  }
}

class SkeletonCardList extends StatelessWidget {
  const SkeletonCardList({super.key, this.count = 4});

  final int count;

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: count,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (_, _) => const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              NogorSkeletonBox(height: 18, width: 140),
              SizedBox(height: 10),
              NogorSkeletonBox(height: 14, width: 220),
              SizedBox(height: 8),
              NogorSkeletonBox(height: 14, width: 170),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Status chip & section card
// ---------------------------------------------------------------------------

Color statusColor(String status) {
  switch (status) {
    case 'active':
    case 'done':
    case 'confirmed':
      return NogorColors.success;
    case 'approved':
    case 'paid':
      return NogorColors.primary;
    case 'pending':
      return NogorColors.accent;
    case 'processing':
      return Colors.orange;
    case 'rejected':
    case 'notfound':
      return NogorColors.danger;
    case 'expired':
      return NogorColors.muted;
    default:
      return NogorColors.muted;
  }
}

class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final c = statusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: c.withValues(alpha: 0.4)),
      ),
      child: Text(
        kStatusBn[status] ?? status,
        style: TextStyle(color: c, fontWeight: FontWeight.w700, fontSize: 12),
      ),
    );
  }
}

class SectionCard extends StatelessWidget {
  const SectionCard({
    super.key,
    required this.title,
    this.icon,
    this.trailing,
    required this.child,
  });

  final String title;
  final IconData? icon;
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (icon != null) ...[
                  Icon(icon, color: NogorColors.primary, size: 22),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                ?trailing,
              ],
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Clipboard / share / links helpers
// ---------------------------------------------------------------------------

Future<void> copyToClipboard(
  BuildContext context,
  String text, {
  String message = 'কপি করা হয়েছে',
}) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) showSnack(context, message);
}

Future<void> shareViaSheet(
  BuildContext context,
  String text, {
  String? subject,
}) async {
  await SharePlus.instance.share(ShareParams(text: text, subject: subject));
}

String waNumber(String raw) {
  var n = raw.replaceAll(RegExp(r'[^0-9]'), '');
  if (n.startsWith('0')) n = '880$n';
  return n;
}

Future<void> openWhatsApp(
  BuildContext context,
  String number,
  String message,
) async {
  final n = waNumber(number);
  if (n.isEmpty) {
    showSnack(context, 'WhatsApp নম্বর সেট করা হয়নি', isError: true);
    return;
  }
  final uri = Uri.parse(
    'https://wa.me/$n?text=${Uri.encodeComponent(message)}',
  );
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}

Future<void> openExternalUrl(BuildContext context, String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null) {
    showSnack(context, 'লিংক পাওয়া যায়নি', isError: true);
    return;
  }
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}

void showSnack(BuildContext context, String message, {bool isError = false}) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(message),
      backgroundColor: isError ? NogorColors.danger : null,
    ),
  );
}

Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String body,
  String confirmLabel = 'হ্যাঁ',
  String cancelLabel = 'না',
  bool danger = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(cancelLabel),
        ),
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          style: danger
              ? TextButton.styleFrom(foregroundColor: NogorColors.danger)
              : null,
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}

// ---------------------------------------------------------------------------
// Brand / navigation bars (pure UI; taps wired by the shell)
// ---------------------------------------------------------------------------

class LogoBadge extends StatelessWidget {
  const LogoBadge({super.key, this.size = 38});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [NogorColors.primary, Color(0xFF38BDF8)],
        ),
        borderRadius: BorderRadius.circular(size * 0.28),
      ),
      child: Icon(
        Icons.directions_car_filled,
        color: Colors.white,
        size: size * 0.58,
      ),
    );
  }
}

class NogorTopBar extends StatelessWidget {
  const NogorTopBar({
    super.key,
    required this.isLoggedIn,
    required this.isAdmin,
    required this.unreadCount,
    required this.onHome,
    required this.onProfile,
    required this.onGps,
    required this.onApplications,
    required this.onAdmin,
  });

  final bool isLoggedIn;
  final bool isAdmin;
  final int unreadCount;
  final VoidCallback onHome;
  final VoidCallback onProfile;
  final VoidCallback onGps;
  final VoidCallback onApplications;
  final VoidCallback onAdmin;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: NogorColors.surface,
      elevation: 1,
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: 60,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                InkWell(
                  onTap: onHome,
                  borderRadius: BorderRadius.circular(12),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      LogoBadge(),
                      SizedBox(width: 10),
                      Text(
                        'NogorCar',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: NogorColors.text,
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: onGps,
                  icon: const Icon(Icons.gps_fixed, size: 19),
                  label: const Text('GPS Live'),
                ),
                if (isLoggedIn)
                  TextButton.icon(
                    onPressed: onApplications,
                    icon: const Icon(Icons.description_outlined, size: 19),
                    label: const Text('আবেদনসমূহ'),
                  ),
                if (isAdmin)
                  TextButton.icon(
                    onPressed: onAdmin,
                    icon: const Icon(
                      Icons.admin_panel_settings_outlined,
                      size: 19,
                    ),
                    label: const Text('Admin'),
                  ),
                FilledButton.tonalIcon(
                  onPressed: onProfile,
                  icon: Badge(
                    isLabelVisible: unreadCount > 0,
                    label: Text('$unreadCount'),
                    child: const Icon(Icons.person_outline, size: 19),
                  ),
                  label: Text(isLoggedIn ? 'প্রোফাইল' : 'লগইন'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class NogorBottomNav extends StatelessWidget {
  const NogorBottomNav({
    super.key,
    required this.current,
    required this.isLoggedIn,
    required this.isAdmin,
    required this.unreadCount,
    required this.onTap,
  });

  /// One of: home, gps, applications, profile, admin
  final String current;
  final bool isLoggedIn;
  final bool isAdmin;
  final int unreadCount;
  final void Function(String key) onTap;

  @override
  Widget build(BuildContext context) {
    Widget item(String key, IconData icon, String label, {int badge = 0}) {
      final selected = current == key;
      final color = selected ? NogorColors.primary : NogorColors.muted;
      return Expanded(
        child: InkWell(
          onTap: () => onTap(key),
          child: SizedBox(
            height: 58,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Badge(
                  isLabelVisible: badge > 0,
                  label: Text('$badge'),
                  child: Icon(icon, color: color, size: 23),
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontSize: 11,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Material(
      color: NogorColors.surface,
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            item('home', Icons.home_outlined, 'হোম'),
            item('gps', Icons.gps_fixed, 'GPS Live'),
            if (isLoggedIn)
              item('applications', Icons.description_outlined, 'আবেদন'),
            if (isAdmin)
              item('admin', Icons.admin_panel_settings_outlined, 'Admin'),
            item(
              'profile',
              Icons.person_outline,
              isLoggedIn ? 'প্রোফাইল' : 'লগইন',
              badge: unreadCount,
            ),
          ],
        ),
      ),
    );
  }
}
