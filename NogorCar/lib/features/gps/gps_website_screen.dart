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
  /// 2. Hide the left vertical menu rail (#sidebarMenu — Reports,
  ///    Send command, Show point, Show address, Maintenance,
  ///    Sharing, Setup) completely, and center the always-visible
  ///    status/objects panel (#sidebar: status counters, Objects/
  ///    Events/History tabs, search, object list) centered on
  ///    screen — desktop/web: both axes (top:50% +
  ///    translate(-50%,-50%), height capped to the viewport);
  ///    mobile app (<768px): full-screen fit (100vw × 100%,
  ///    square edges) — with .content's left reserve removed.
  ///    The panel stays visible, interactive and API-connected:
  ///    live counters/objects/search/tabs load from the site's
  ///    API, and a top pill shows a loading state plus a
  ///    tap-to-reload error state if the object list never arrives.
  /// 3. On app-shell pages only (header/navbar present), pin
  ///    .content to the full viewport height starting at the very
  ///    top (header hidden)
  ///    and lock page-level scrolling — internal panels keep their
  ///    own scrolling, so there is no page-level horizontal/
  ///    vertical drag on mobile or desktop widths. Non-shell
  ///    pages (e.g. login) are untouched.
  /// 4. Add a centered floating bottom navbar with a Dashboard
  ///    button. Clicking it loads the site's Dashboard through the
  ///    site's own authenticated session/API (its dashboard init +
  ///    in-page dashboard link), with a spinner while loading and a
  ///    tap-to-retry error pill on failure. The bar is centered and
  ///    safe-area aware, so it sits correctly on desktop and mobile
  ///    with no overflow.
  /// 5. Locked viewport (app-shell pages): html/body are fixed to
  ///    the inset-0 viewport at 100dvh (100vh fallback) with
  ///    overflow hidden and overscroll-behavior none, so the outer
  ///    screen cannot drag, pan, bounce or overscroll; the viewport
  ///    meta is locked without user scaling and iOS gesturestart
  ///    (page pinch-zoom) is blocked. Only inner areas (the object
  ///    list / tab panes) scroll, with overscroll containment.
  ///    All panels, status cards, tabs, search, Dashboard button
  ///    and live API behaviour are unchanged.
  /// No URLs, forms or API calls are rewritten, so the site's API
  /// connection stays intact.
  static const String _layoutJs = """
(function(){try{
var id='nc-gps-layout';
if(document.getElementById(id))return;
var s=document.createElement('style');
s.id=id;
var shell=!!document.querySelector('#header,.main-navbar');
var css='#header,.main-navbar{display:none!important}'
+'#sidebarMenu{display:none!important}'
+'#sidebar{left:50%!important;right:auto!important;transform:translateX(-50%)!important;max-width:94vw!important;margin-left:0!important}'
+'body{padding-top:0!important;margin-top:0!important}'
+'.content{margin-top:0!important;margin-left:0!important}';
if(shell){
css+='.content{height:100vh!important;height:100dvh!important;max-height:100vh!important;max-height:100dvh!important;overscroll-behavior:none!important}'
+'@media (max-width:767px){#sidebar{width:100vw!important;max-width:100vw!important;top:0!important;height:100%!important;max-height:100%!important;border-radius:0!important}}'
+'@media (min-width:768px){#sidebar{top:50%!important;transform:translate(-50%,-50%)!important;max-height:calc(100vh - 32px)!important;max-height:calc(100dvh - 32px)!important}}'
+'html,body{position:fixed!important;inset:0!important;width:100%!important;height:100vh!important;height:100dvh!important;max-width:100%!important;overflow:hidden!important;overscroll-behavior:none!important;-webkit-touch-callout:none!important}'
+'#sidebar .tab-pane-body,#sidebar .sidebar-content{overscroll-behavior:contain!important;-webkit-overflow-scrolling:touch}';
}
css+='#nc-bottomnav{position:fixed;left:50%;transform:translateX(-50%);bottom:calc(14px + env(safe-area-inset-bottom,0px));z-index:99999;background:rgba(15,23,42,0.94);border-radius:999px;padding:7px;box-shadow:0 10px 30px rgba(0,0,0,0.35)}'
+'#nc-dash-btn{display:flex;align-items:center;gap:9px;background:#E52D27;color:#fff;border:0;border-radius:999px;padding:12px 26px;font-size:15px;font-weight:800;cursor:pointer;letter-spacing:0.2px;font-family:inherit}'
+'#nc-dash-btn:active{transform:scale(0.97)}'
+'#nc-dash-btn svg{display:block}'
+'.nc-spin{width:17px;height:17px;border-radius:50%;border:2.5px solid rgba(255,255,255,0.35);border-top-color:#fff;animation:ncspin 0.7s linear infinite}'
+'@keyframes ncspin{to{transform:rotate(360deg)}}'
+'#nc-dash-error{position:fixed;left:50%;transform:translateX(-50%);bottom:calc(92px + env(safe-area-inset-bottom,0px));z-index:99999;background:#DC2626;color:#fff;padding:11px 18px;border-radius:12px;font-size:13px;font-weight:700;box-shadow:0 8px 24px rgba(0,0,0,0.35);display:none;cursor:pointer;max-width:92vw;text-align:center;font-family:inherit}'
+'#nc-data-pill{position:fixed;left:50%;transform:translateX(-50%);top:calc(10px + env(safe-area-inset-top,0px));z-index:99999;background:rgba(15,23,42,0.92);color:#fff;padding:8px 16px;border-radius:999px;font-size:12.5px;font-weight:700;font-family:inherit;box-shadow:0 8px 24px rgba(0,0,0,0.3);max-width:92vw;text-align:center}'
+'#nc-data-pill.nc-err{background:#DC2626;cursor:pointer}';
s.textContent=css;
(document.head||document.documentElement).appendChild(s);
try{
var mv=document.querySelector('meta[name="viewport"]');
if(!mv){mv=document.createElement('meta');mv.setAttribute('name','viewport');(document.head||document.documentElement).appendChild(mv);}
mv.setAttribute('content','width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no, viewport-fit=cover');
}catch(err2){}
document.addEventListener('gesturestart',function(e){e.preventDefault();},{passive:false});

var ICON='<svg width="19" height="19" viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="3" width="7" height="9" rx="1"/><rect x="14" y="3" width="7" height="5" rx="1"/><rect x="14" y="12" width="7" height="9" rx="1"/><rect x="3" y="16" width="7" height="5" rx="1"/></svg>';
function showError(btn){
var e=document.getElementById('nc-dash-error');
if(!e){
e=document.createElement('div');e.id='nc-dash-error';
e.textContent='Dashboard লোড করা যায়নি। আবার চেষ্টা করতে tap করুন।';
document.body.appendChild(e);
e.addEventListener('click',function(){
e.style.display='none';
var b=document.getElementById('nc-dash-btn');
if(b)loadDashboard(b);
});
}
e.style.display='block';
setTimeout(function(){e.style.display='none';},5000);
}
function setLoading(btn,on){
var label=btn.querySelector('.nc-label');
if(on){
btn.dataset.loading='1';
if(!btn.querySelector('.nc-spin')){
var sp=document.createElement('span');sp.className='nc-spin';
btn.insertBefore(sp,btn.firstChild);
}
if(label)label.textContent='Loading…';
}else{
delete btn.dataset.loading;
var sp=btn.querySelector('.nc-spin');
if(sp)sp.remove();
if(label)label.textContent='Dashboard';
}
}
function loadDashboard(btn){
if(btn.dataset.loading)return;
setLoading(btn,true);
var done=false;
function finish(ok){
if(done)return;done=true;
setLoading(btn,false);
if(!ok)showError(btn);
}
try{
if(window.app&&app.dashboard&&typeof app.dashboard.init==='function'){
app.dashboard.init();
}
}catch(err){}
var link=document.querySelector('#sidebarMenuInner a[href*="/dashboard"],#sidebarMenu a[href*="/dashboard"]');
if(link){try{link.click();}catch(err){}}
var tries=0;
var iv=setInterval(function(){
tries++;
var dash=document.getElementById('dashboard');
var ready=false;
if(dash){
var cs=getComputedStyle(dash);
ready=cs.display!=='none'&&cs.visibility!=='hidden'&&dash.offsetParent!==null;
}
if(ready){clearInterval(iv);finish(true);}
else if(tries>=40){clearInterval(iv);finish(false);}
},250);
}
if(!document.getElementById('nc-bottomnav')){
var bar=document.createElement('div');
bar.id='nc-bottomnav';
bar.innerHTML='<button id="nc-dash-btn" type="button">'+ICON+'<span class="nc-label">Dashboard</span></button>';
document.body.appendChild(bar);
bar.querySelector('#nc-dash-btn').addEventListener('click',function(){
loadDashboard(this);
});
}
if(shell&&document.getElementById('ajax-items')&&!document.getElementById('nc-data-pill')){
var pill=document.createElement('div');
pill.id='nc-data-pill';
pill.textContent='অবজেক্ট লোড হচ্ছে…';
document.body.appendChild(pill);
var ptries=0;
var piv=setInterval(function(){
ptries++;
var box=document.getElementById('ajax-items');
if(box&&box.children.length>0){
clearInterval(piv);
pill.remove();
}else if(ptries>=30){
clearInterval(piv);
pill.textContent='ডেটা লোড করা যায়নি। আবার চেষ্টা করতে tap করুন।';
pill.className='nc-err';
pill.addEventListener('click',function(){location.reload();});
}
},500);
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
