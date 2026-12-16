import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_model.dart';
import '../../core/services/auth_service.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

class AdminLoginScreen extends StatefulWidget {
  const AdminLoginScreen({super.key});

  @override
  State<AdminLoginScreen> createState() => _AdminLoginScreenState();
}

class _AdminLoginScreenState extends State<AdminLoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _userCtrl = TextEditingController(text: 'mainuddin');
  final _passCtrl = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (!_formKey.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await AuthService.adminLogin(
        username: _userCtrl.text.trim(),
        password: _passCtrl.text,
      );
      final user = FirebaseAuth.instance.currentUser;
      final isAdmin = await AuthService.hasAdminClaim(user);
      if (!mounted) return;
      if (!isAdmin) {
        showSnack(context, 'এই অ্যাকাউন্টে Admin অনুমতি নেই', isError: true);
        await AuthService.logout();
        setState(() => _busy = false);
        return;
      }
      context.read<AppModel>().go(AppRoute.adminPanel);
    } catch (e) {
      if (mounted) {
        showSnack(context, AuthService.fnError(e), isError: true);
        setState(() => _busy = false);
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
                      Icons.admin_panel_settings_outlined,
                      size: 48,
                      color: NogorColors.primary,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Admin Login',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 16),
                    NogorField(
                      controller: _userCtrl,
                      label: 'Username',
                      prefixIcon: Icons.person_outline,
                      validator: requiredValidator,
                      textInputAction: TextInputAction.next,
                    ),
                    const SizedBox(height: 12),
                    PasswordField(
                      controller: _passCtrl,
                      label: 'Password',
                      validator: requiredValidator,
                      textInputAction: TextInputAction.done,
                    ),
                    const SizedBox(height: 16),
                    NogorButton(
                      label: 'Admin লগইন করুন',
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
