import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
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
  await Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const GpsWebsiteScreen()));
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

  /// Provider-site UI cleanup injected on every page finish (CSS-only
  /// for layout; the Dashboard button triggers the site's own
  /// dashboard via its rail item, so data still loads through the
  /// site's own API/session — connection untouched):
  /// 1. Hide the top navbar/logo bar (#header/.main-navbar) and pull
  ///    the content up (no empty strip at the top).
  /// 2. Hide the vertical sidebar completely (#sidebarMenu rail +
  ///    #sidebar panel) and reset .content's 85px left reserve so the
  ///    map/view is full-width with no gap.
  /// 3. Hide the device-info widget (.widget-device: Address/Time/
  ///    Stop duration/Driver rows), the Sensors widget
  ///    (.widget-sensors) and the Services widget (.widget-services).
  ///    All three are siblings inside .widgets-content, so display:none
  ///    removes them from flow — the remaining widgets collapse up
  ///    with no empty gap, scroll or overflow.
  /// 4. Add a centered floating bottom navbar with a Dashboard button.
  ///    Clicking it activates the site's own dashboard rail item
  ///    (app.dashboard.init()), showing spinner + disabled state while
  ///    the site loads dashboard data, a success state when the
  ///    dashboard appears, and an inline retry message on failure.
  static const String _dashboardUiJs = """
(function(){try{
var sid='nc-dashboard-ui';
var st=document.getElementById(sid);
if(!st){
st=document.createElement('style');
st.id=sid;
st.textContent='#header,.main-navbar{display:none!important}'
+'#sidebarMenu,#sidebar{display:none!important}'
+'#widgets .widget-device,#widgets .widget-sensors,#widgets .widget-services{display:none!important}'
+'.content{margin-left:0!important;margin-top:0!important}'
+'body{padding-top:0!important}'
+'html,body{max-width:100%!important;overflow-x:hidden!important}'
+'#nc-bottomnav{position:fixed;left:0;right:0;bottom:calc(env(safe-area-inset-bottom,0px) + 10px);z-index:10001;display:flex;justify-content:center;pointer-events:none;padding:0 12px}'
+'#nc-bottomnav .nc-inner{pointer-events:auto;display:flex;align-items:center;gap:10px;background:rgba(20,36,79,0.96);border-radius:999px;padding:8px 10px;box-shadow:0 10px 28px rgba(0,0,0,0.38);max-width:100%}'
+'#nc-dash-btn{display:flex;align-items:center;gap:8px;border:0;border-radius:999px;padding:11px 22px;font-size:15px;font-weight:700;color:#ffffff;background:#2563eb;cursor:pointer;font-family:inherit;white-space:nowrap}'
+'#nc-dash-btn:active{transform:scale(0.97)}'
+'#nc-dash-btn:disabled{opacity:0.65;cursor:wait}'
+'#nc-dash-btn.nc-active{background:#16a34a}'
+'#nc-dash-msg{color:#fecaca;font-size:12px;max-width:44vw;line-height:1.25}'
+'#nc-dash-msg:empty{display:none}'
+'.nc-spin{width:16px;height:16px;border-radius:50%;border:2px solid rgba(255,255,255,0.4);border-top-color:#ffffff;animation:ncspin 0.7s linear infinite;display:inline-block}'
+'@keyframes ncspin{to{transform:rotate(360deg)}}'
+'#dashboard{padding-top:0!important}'
+'#dashboard .container{width:96%!important;max-width:1200px!important;margin-left:auto!important;margin-right:auto!important}';
(document.head||document.documentElement).appendChild(st);
}
if(!document.getElementById('nc-bottomnav')){
var bar=document.createElement('div');
bar.id='nc-bottomnav';
bar.innerHTML='<div class="nc-inner"><button id="nc-dash-btn" type="button"><span class="nc-spin" hidden></span><svg class="nc-ico" width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><rect x="3" y="3" width="7" height="9" rx="1"/><rect x="14" y="3" width="7" height="5" rx="1"/><rect x="14" y="12" width="7" height="9" rx="1"/><rect x="3" y="16" width="7" height="5" rx="1"/></svg><span class="nc-lbl">Dashboard</span></button><div id="nc-dash-msg" role="status"></div></div>';
(document.body||document.documentElement).appendChild(bar);
}
var btn=document.getElementById('nc-dash-btn');
if(btn&&!btn.dataset.ncBound){
btn.dataset.ncBound='1';
btn.addEventListener('click',function(){
var msg=document.getElementById('nc-dash-msg');
var lbl=btn.querySelector('.nc-lbl');
var ico=btn.querySelector('.nc-ico');
var spin=btn.querySelector('.nc-spin');
var target=document.querySelector('#sidebarMenuInner a[href*="/dashboard"]')||document.querySelector('a .icon.dashboard');
if(!target){if(msg)msg.textContent='Dashboard পাওয়া যায়নি — পেজ রিলোড করুন';return;}
btn.disabled=true;
btn.classList.remove('nc-active');
if(lbl)lbl.textContent='লোড হচ্ছে…';
if(ico)ico.style.display='none';
if(spin)spin.hidden=false;
if(msg)msg.textContent='';
try{target.click();}catch(e){}
var tries=0;
var t=setInterval(function(){
tries++;
var d=document.querySelector('#dashboard');
var vis=false,loaded=false;
if(d){
var cs=getComputedStyle(d);
vis=cs.display!=='none'&&cs.visibility!=='hidden';
loaded=!!d.querySelector('.dashboard-block,.panel,.container');
}
if(vis&&loaded){
clearInterval(t);
btn.disabled=false;
btn.classList.add('nc-active');
if(lbl)lbl.textContent='Dashboard';
if(ico)ico.style.display='';
if(spin)spin.hidden=true;
}else if(tries>=50){
clearInterval(t);
btn.disabled=false;
if(lbl)lbl.textContent='Dashboard';
if(ico)ico.style.display='';
if(spin)spin.hidden=true;
if(msg)msg.textContent='লোড ব্যর্থ হয়েছে — আবার চেষ্টা করুন';
}
},200);
});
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
            _controller.runJavaScript(_dashboardUiJs);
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
                          _controller.loadRequest(Uri.parse(kGpsWebsiteUrl));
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
