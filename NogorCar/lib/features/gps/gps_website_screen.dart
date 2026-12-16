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

  /// Layout fix injected on every page finish (the <style> persists
  /// across the site's in-page navigation):
  /// 1. Hide the site's top navbar (#header / .main-navbar) completely
  ///    and remove the space reserved for it (body padding-top and
  ///    .content margin-top), so the main content starts at the very
  ///    top with no empty gap.
  /// 2. On app-shell pages only (header/navbar present), pin
  ///    .content to the full viewport height and lock page-level
  ///    scrolling — internal panels keep their own scrolling, so
  ///    there is no page-level horizontal/vertical drag on mobile
  ///    or desktop widths. Non-shell pages (e.g. login) are untouched.
  /// 3. Keep the existing behaviour of moving the site's left icon
  ///    rail (#sidebarMenu) and panel (#sidebar) to the right edge.
  /// No URLs, forms or API calls are touched, so the site's API
  /// connection stays intact.
  static const String _layoutJs = """
(function(){try{
var id='nc-hide-navbar';
if(!document.getElementById(id)){
var s=document.createElement('style');
s.id=id;
var shell=!!document.querySelector('#header,.main-navbar');
var css='#header,.main-navbar{display:none!important}'
+'body{padding-top:0!important;margin-top:0!important}'
+'.content{margin-top:0!important}';
if(shell){
css+='.content{height:100vh!important;max-height:100vh!important}'
+'html,body{height:100%!important;max-width:100%!important;overflow-x:hidden!important;overflow-y:hidden!important}';
}
css+='#sidebarMenu{left:auto!important;right:5px!important}'
+'#sidebar{left:auto!important;right:110px!important}'
+'#sidebar .btn-collapse,.btn-collapse.collapse-left{left:auto!important;right:100%!important;border-radius:5px 0 0 5px!important;box-shadow:-3px 0 7px rgba(0,0,0,0.175)!important}';
s.textContent=css;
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
            _controller.runJavaScript(_layoutJs);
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
