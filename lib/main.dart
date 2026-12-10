import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'downloader.dart';
import 'grabber_page.dart';

void main() => runApp(const LinkDownloaderApp());

class LinkDownloaderApp extends StatelessWidget {
  const LinkDownloaderApp({super.key});

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF3F51B5);
    return MaterialApp(
      title: 'Link Downloader',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: seed, useMaterial3: true),
      darkTheme: ThemeData(
          colorSchemeSeed: seed, brightness: Brightness.dark, useMaterial3: true),
      home: const HomePage(),
    );
  }
}

class HistoryEntry {
  HistoryEntry(this.link, this.platform, this.result, this.ok);
  final String link, platform, result;
  final bool ok;
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _controller = TextEditingController();
  final _history = <HistoryEntry>[];
  String _serverUrl = '';
  String _apiKey = '';
  bool _busy = false;
  double? _progress;
  String _status = '';

  @override
  void initState() {
    super.initState();
    _controller.addListener(() => setState(() {}));
    SharedPreferences.getInstance().then((p) => setState(() {
          _serverUrl = p.getString('serverUrl') ?? '';
          _apiKey = p.getString('apiKey') ?? '';
        }));
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (data?.text != null) _controller.text = data!.text!.trim();
  }

  Future<void> _download() async {
    final link = _controller.text.trim();
    if (Uri.tryParse(link)?.hasScheme != true) {
      _snack('Please paste a valid link (starting with https://)');
      return;
    }
    FocusScope.of(context).unfocus();
    final platform = Downloader.detectPlatform(link);
    setState(() {
      _busy = true;
      _progress = null;
      _status = 'Finding media…';
    });
    final dl = Downloader(serverUrl: _serverUrl, apiKey: _apiKey);
    try {
      final simple = platform == 'YouTube' || platform == 'Direct file';
      List<MediaItem> items;
      if (simple || _serverUrl.isNotEmpty) {
        try {
          items = await dl.resolve(link);
        } catch (e) {
          if (simple) rethrow;
          items = await _openBrowser(link);
        }
      } else {
        items = await _openBrowser(link);
      }
      if (items.isEmpty) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      String result = '';
      for (var i = 0; i < items.length; i++) {
        final prefix = items.length > 1 ? '(${i + 1}/${items.length}) ' : '';
        result = await dl.download(items[i], (p, s) {
          if (mounted) setState(() {
            _progress = p;
            _status = '$prefix$s';
          });
        });
      }
      if (items.length > 1) result = '${items.length} files · $result';
      _history.insert(0, HistoryEntry(link, platform, result, true));
      _controller.clear();
      _snack(result);
    } catch (e) {
      _history.insert(0, HistoryEntry(link, platform, '$e', false));
      _snack('$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<List<MediaItem>> _openBrowser(String link) async {
    if (mounted) setState(() => _status = 'Opening the post…');
    final picked = await Navigator.push<List<MediaItem>>(
        context, MaterialPageRoute(builder: (_) => GrabberPage(link: link)));
    return picked ?? [];
  }

  void _snack(String msg) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating));

  Future<void> _openSettings() async {
    final url = TextEditingController(text: _serverUrl);
    final key = TextEditingController(text: _apiKey);
    final saved = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        icon: const Icon(Icons.dns_outlined),
        title: const Text('Download server'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text(
              'TikTok, Instagram, Facebook, X and others need a cobalt-compatible server. '
              'YouTube and direct file links work without one.'),
          const SizedBox(height: 16),
          TextField(
              controller: url,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                  labelText: 'Server URL',
                  hintText: 'https://your-cobalt-server.com/',
                  border: OutlineInputBorder())),
          const SizedBox(height: 12),
          TextField(
              controller: key,
              decoration: const InputDecoration(
                  labelText: 'API key (optional)', border: OutlineInputBorder())),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Save')),
        ],
      ),
    );
    if (saved == true) {
      final p = await SharedPreferences.getInstance();
      await p.setString('serverUrl', url.text.trim());
      await p.setString('apiKey', key.text.trim());
      setState(() {
        _serverUrl = url.text.trim();
        _apiKey = key.text.trim();
      });
    }
  }

  IconData _iconFor(String platform) => switch (platform) {
        'YouTube' => Icons.smart_display,
        'TikTok' => Icons.music_note,
        'Instagram' => Icons.camera_alt,
        'Facebook' => Icons.facebook,
        'X / Twitter' => Icons.tag,
        'Reddit' => Icons.forum,
        'Direct file' => Icons.insert_drive_file,
        _ => Icons.link,
      };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final link = _controller.text.trim();
    final platform = link.isEmpty ? null : Downloader.detectPlatform(link);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Link Downloader'),
        actions: [
          IconButton(
              tooltip: 'Settings',
              icon: const Icon(Icons.settings_outlined),
              onPressed: _openSettings),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            elevation: 0,
            color: scheme.surfaceContainerHighest,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('Paste a link', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 12),
                TextField(
                  controller: _controller,
                  enabled: !_busy,
                  keyboardType: TextInputType.url,
                  decoration: InputDecoration(
                    hintText: 'https://…',
                    filled: true,
                    fillColor: scheme.surface,
                    border: const OutlineInputBorder(),
                    prefixIcon: const Icon(Icons.link),
                    suffixIcon: link.isEmpty
                        ? IconButton(
                            tooltip: 'Paste',
                            icon: const Icon(Icons.content_paste),
                            onPressed: _busy ? null : _paste)
                        : IconButton(
                            tooltip: 'Clear',
                            icon: const Icon(Icons.close),
                            onPressed: _busy ? null : _controller.clear),
                  ),
                  onSubmitted: (_) => _download(),
                ),
                if (platform != null) ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Chip(
                        avatar: Icon(_iconFor(platform), size: 18),
                        label: Text(platform)),
                  ),
                ],
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _busy || link.isEmpty ? null : _download,
                  icon: const Icon(Icons.download),
                  label: const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Text('Download')),
                ),
                if (_busy) ...[
                  const SizedBox(height: 16),
                  LinearProgressIndicator(value: _progress),
                  const SizedBox(height: 8),
                  Text(_status, style: Theme.of(context).textTheme.bodySmall),
                ],
              ]),
            ),
          ),
          if (_serverUrl.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: ListTile(
                leading: Icon(Icons.info_outline, color: scheme.primary),
                title: const Text('TikTok, Instagram, Facebook and X open in a built-in browser. '
                    'Tap play if the video is not found straight away.'),
                onTap: _openSettings,
              ),
            ),
          if (_history.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('Recent', style: Theme.of(context).textTheme.titleMedium),
            for (final h in _history)
              ListTile(
                leading: CircleAvatar(
                  backgroundColor: h.ok ? scheme.primaryContainer : scheme.errorContainer,
                  child: Icon(h.ok ? Icons.check : Icons.error_outline,
                      color: h.ok ? scheme.onPrimaryContainer : scheme.onErrorContainer),
                ),
                title: Text(h.link, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text('${h.platform} · ${h.result}', maxLines: 2),
              ),
          ],
        ],
      ),
    );
  }
}
