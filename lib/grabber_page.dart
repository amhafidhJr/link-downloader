import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'downloader.dart';

const kMobileUserAgent =
    'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) '
    'Chrome/124.0.0.0 Mobile Safari/537.36';

class _Found {
  _Found(this.url, this.isPhoto, this.label);
  final String url;
  final bool isPhoto;
  final String label;
}

/// Opens the post in an in-app browser and watches for video/photo files it
/// loads. The user picks one and the page returns it as a [MediaItem].
class GrabberPage extends StatefulWidget {
  const GrabberPage({super.key, required this.link});
  final String link;

  @override
  State<GrabberPage> createState() => _GrabberPageState();
}

class _GrabberPageState extends State<GrabberPage> {
  final _found = <String, _Found>{};
  InAppWebViewController? _web;
  Timer? _timer;
  double _loading = 0;

  static final _videoExt = RegExp(r'\.(mp4|webm|mov|m4v)(\?|$)', caseSensitive: false);

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  /// Removes byte-range parameters (Instagram/Facebook load videos in chunks).
  String _clean(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return url;
    if (!uri.queryParameters.containsKey('bytestart') &&
        !uri.queryParameters.containsKey('byteend')) return url;
    final q = Map<String, String>.from(uri.queryParameters)
      ..remove('bytestart')
      ..remove('byteend');
    return uri.replace(queryParameters: q.isEmpty ? null : q).toString();
  }

  void _consider(String url, {bool fromPlayer = false}) {
    if (!url.startsWith('http')) return;
    final l = url.toLowerCase();
    final isVideo = _videoExt.hasMatch(Uri.tryParse(l)?.path ?? l) ||
        l.contains('mime_type=video') ||
        l.contains('video.twimg.com') && l.contains('.mp4');
    if (!isVideo) return;
    final clean = _clean(url);
    final key = clean.split('?').first;
    if (_found.containsKey(key)) return;
    if (!mounted) return;
    setState(() => _found[key] = _Found(
        clean, false, fromPlayer ? 'Video (playing now)' : 'Video ${_found.length + 1}'));
  }

  Future<void> _scanPage() async {
    final c = _web;
    if (c == null) return;
    try {
      final res = await c.evaluateJavascript(source: r'''
        (function(){
          var out = {videos: [], image: null};
          document.querySelectorAll('video, video source').forEach(function(v){
            var s = v.currentSrc || v.src;
            if (s && s.indexOf('blob:') !== 0) out.videos.push(s);
          });
          var ov = document.querySelector('meta[property="og:video"], meta[property="og:video:secure_url"]');
          if (ov && ov.content) out.videos.push(ov.content);
          var oi = document.querySelector('meta[property="og:image"]');
          if (oi && oi.content) out.image = oi.content;
          return out;
        })();
      ''');
      if (res is Map) {
        for (final v in (res['videos'] as List? ?? [])) {
          final s = v.toString();
          if (s.startsWith('http')) {
            final key = _clean(s).split('?').first;
            if (!_found.containsKey(key) && mounted) {
              setState(() => _found[key] = _Found(_clean(s), false, 'Video (playing now)'));
            }
          }
        }
        final img = res['image'];
        if (img is String && img.startsWith('http') && !_found.containsKey('photo') && mounted) {
          setState(() => _found['photo'] = _Found(img, true, 'Cover photo'));
        }
      }
    } catch (_) {}
  }

  Future<void> _pick(_Found f) async {
    final cookies = await CookieManager.instance().getCookies(url: WebUri(f.url));
    final pageCookies = await CookieManager.instance().getCookies(url: WebUri(widget.link));
    final all = {
      for (final c in [...pageCookies, ...cookies]) c.name: c.value,
    };
    final headers = <String, String>{
      'User-Agent': kMobileUserAgent,
      'Referer': widget.link,
      if (all.isNotEmpty) 'Cookie': all.entries.map((e) => '${e.key}=${e.value}').join('; '),
    };
    final name =
        '${Downloader.detectPlatform(widget.link).replaceAll(RegExp(r'[^A-Za-z]'), '')}_'
        '${DateTime.now().millisecondsSinceEpoch}.${f.isPhoto ? 'jpg' : 'mp4'}';
    if (mounted) {
      Navigator.pop(context, [MediaItem(url: f.url, filename: name, headers: headers)]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final items = _found.values.toList()
      ..sort((a, b) => a.label.contains('playing') ? -1 : (b.label.contains('playing') ? 1 : 0));
    final videos = items.where((f) => !f.isPhoto).toList();
    final photos = items.where((f) => f.isPhoto).toList();
    final shown = videos.isNotEmpty ? [...videos, ...photos] : photos;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Find media'),
        bottom: _loading < 1
            ? PreferredSize(
                preferredSize: const Size.fromHeight(3),
                child: LinearProgressIndicator(value: _loading))
            : null,
        actions: [
          IconButton(
              tooltip: 'Reload',
              icon: const Icon(Icons.refresh),
              onPressed: () => _web?.reload()),
        ],
      ),
      body: Column(children: [
        Expanded(
          child: InAppWebView(
            initialUrlRequest: URLRequest(url: WebUri(widget.link)),
            initialSettings: InAppWebViewSettings(
              userAgent: kMobileUserAgent,
              javaScriptEnabled: true,
              mediaPlaybackRequiresUserGesture: false,
              allowsInlineMediaPlayback: true,
              useShouldInterceptRequest: true,
              useOnLoadResource: true,
              thirdPartyCookiesEnabled: true,
            ),
            onWebViewCreated: (c) {
              _web = c;
              _timer = Timer.periodic(const Duration(seconds: 2), (_) => _scanPage());
            },
            onProgressChanged: (_, p) => setState(() => _loading = p / 100),
            onLoadStop: (_, __) => _scanPage(),
            onLoadResource: (_, r) => _consider(r.url.toString()),
            shouldInterceptRequest: (_, req) async {
              _consider(req.url.toString());
              return null;
            },
          ),
        ),
        Material(
          color: scheme.surfaceContainerHigh,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: shown.isEmpty
                  ? Row(children: [
                      const SizedBox(
                          width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                      const SizedBox(width: 12),
                      Expanded(
                          child: Text('Looking for the video… If nothing appears, tap play on the '
                              'video or log in if the site asks.',
                              style: Theme.of(context).textTheme.bodySmall)),
                    ])
                  : ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 200),
                      child: ListView(shrinkWrap: true, children: [
                        Text('Found ${shown.length} — tap one to download',
                            style: Theme.of(context).textTheme.titleSmall),
                        for (final f in shown)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(f.isPhoto ? Icons.image : Icons.movie),
                            title: Text(f.label),
                            subtitle: Text(Uri.parse(f.url).host,
                                maxLines: 1, overflow: TextOverflow.ellipsis),
                            trailing: FilledButton.tonalIcon(
                                onPressed: () => _pick(f),
                                icon: const Icon(Icons.download),
                                label: const Text('Save')),
                          ),
                      ]),
                    ),
            ),
          ),
        ),
      ]),
    );
  }
}
