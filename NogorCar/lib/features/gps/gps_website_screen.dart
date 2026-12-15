import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/constants.dart';
import '../../core/widgets.dart';

/// Opens the third-party GPS provider website inside the app.
/// On mobile this is a fullscreen WebView page (login with the
/// admin-assigned GPS credentials there); on Flutter Web it falls
/// back to a new browser tab via [openExternalUrl].
Future<void> openGpsWebsite(BuildContext context) async {
  if (kIsWeb) {
    await openExternalUrl(context, kGpsWebsiteUrl);
    return;
  }
  if (!context.mounted) return;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => const GpsWebsiteScreen()),
  );
}

class GpsWebsiteScreen extends StatefulWidget {
  const GpsWebsiteScreen({super.key});

  @override
  State<GpsWebsiteScreen> createState() => _GpsWebsiteScreenState();
}

class _GpsWebsiteScreenState extends State<GpsWebsiteScreen> {
  late final WebViewController _controller;
  int _progress = 0;
  String? _error;

  /// Moves the provider site's left vertical toolbar (#sidebarMenu, the
  /// long icon rail) and its panel (#sidebar) to the right edge via a
  /// CSS-only override. No URLs, forms or API calls are touched, so the
  /// site's API connection stays intact. Injected on every page finish;
  /// the <style> persists across the site's in-page navigation.
  static const String _sidebarRightJs = """
(function(){try{
var id='nc-sidebar-right';
if(!document.getElementById(id)){
var s=document.createElement('style');
s.id=id;
s.textContent='#sidebarMenu{left:auto!important;right:5px!important}'
+'#sidebar{left:auto!important;right:110px!important}'
+'#sidebar .btn-collapse,.btn-collapse.collapse-left{left:auto!important;right:100%!important;border-radius:5px 0 0 5px!important;box-shadow:-3px 0 7px rgba(0,0,0,0.175)!important}';
(document.head||document.documentElement).appendChild(s);
}
}catch(e){}})();
""";

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) {
            if (mounted) setState(() => _progress = p);
          },
          onPageStarted: (_) {
            if (mounted) setState(() => _error = null);
          },
          onPageFinished: (_) {
            _controller.runJavaScript(_sidebarRightJs);
          },
          onWebResourceError: (e) {
            if (mounted) {
              setState(() => _error = 'পেজ লোড করা যায়নি। সংযোগ যাচাই করুন।');
            }
          },
        ),
      )
      ..loadRequest(Uri.parse(kGpsWebsiteUrl));
  }

  Future<void> _handleBack() async {
    if (await _controller.canGoBack()) {
      await _controller.goBack();
    } else if (mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (!didPop) await _handleBack();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('GPS Website (autofastgps)'),
          actions: [
            IconButton(
              tooltip: 'রিলোড',
              icon: const Icon(Icons.refresh),
              onPressed: () {
                setState(() => _error = null);
                _controller.reload();
              },
            ),
          ],
        ),
        body: Stack(
          children: [
            WebViewWidget(controller: _controller),
            if (_progress < 100)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: LinearProgressIndicator(value: _progress / 100),
              ),
            if (_error != null)
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.cloud_off_outlined, size: 48),
                      const SizedBox(height: 12),
                      Text(_error!, textAlign: TextAlign.center),
                      const SizedBox(height: 16),
                      NogorButton(
                        label: 'আবার চেষ্টা করুন',
                        icon: Icons.refresh,
                        expand: false,
                        onPressed: () {
                          setState(() => _error = null);
                          _controller.loadRequest(
                            Uri.parse(kGpsWebsiteUrl),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
