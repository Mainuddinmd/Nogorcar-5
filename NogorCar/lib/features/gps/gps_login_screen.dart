import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_model.dart';
import '../../core/services/firestore_service.dart';
import '../../core/services/gps_service.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

/// First-time GPS login: administrator-assigned autofastgps credentials.
/// The session (api hash / cookie) is stored server-side only.
class GpsLoginForm extends StatefulWidget {
  const GpsLoginForm({
    super.key,
    required this.service,
    required this.onSuccess,
  });

  final GpsService service;
  final VoidCallback onSuccess;

  @override
  State<GpsLoginForm> createState() => _GpsLoginFormState();
}

class _GpsLoginFormState extends State<GpsLoginForm> {
  final _formKey = GlobalKey<FormState>();
  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final model = context.read<AppModel>();
      final uid = model.uid;
      if (uid == null) return;
      try {
        final creds = await FirestoreService.getDoc('gps_credentials/$uid');
        final username = creds?['username'] as String?;
        final password = creds?['password'] as String?;
        if (mounted && username != null && username.isNotEmpty) {
          _userCtrl.text = username;
        }
        if (mounted && password != null && password.isNotEmpty) {
          _passCtrl.text = password;
        }
      } catch (_) {
        // prefill is best-effort
      }
    });
  }

  @override
  void dispose() {
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.service.login(_userCtrl.text.trim(), _passCtrl.text);
      if (mounted) widget.onSuccess();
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
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Form(
                key: _formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(
                      Icons.gps_fixed,
                      size: 48,
                      color: NogorColors.primary,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'GPS লগইন',
                      textAlign: TextAlign.center,
                      style: Theme.of(context)
                          .textTheme
                          .titleLarge
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Admin-এর দেওয়া GPS username ও password দিন। একবার লগইন করলেই পরের বার লাগবে না।',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: NogorColors.muted),
                    ),
                    const SizedBox(height: 16),
                    NogorField(
                      controller: _userCtrl,
                      label: 'GPS Username',
                      prefixIcon: Icons.person_outline,
                      validator: requiredValidator,
                      textInputAction: TextInputAction.next,
                    ),
                    const SizedBox(height: 12),
                    PasswordField(
                      controller: _passCtrl,
                      label: 'GPS Password',
                      validator: requiredValidator,
                      textInputAction: TextInputAction.done,
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: NogorColors.danger.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          _error!,
                          style: const TextStyle(color: NogorColors.danger),
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    NogorButton(
                      label: 'GPS লগইন করুন',
                      icon: Icons.login,
                      loading: _busy,
                      onPressed: _submit,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
