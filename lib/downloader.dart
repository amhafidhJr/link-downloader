import 'dart:convert';
import 'dart:io';

import 'package:gal/gal.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

/// A single file that can be downloaded.
class MediaItem {
  MediaItem({required this.url, required this.filename, this.headers});
  final String url;
  final String filename;
  final Map<String, String>? headers;
}

typedef ProgressCallback = void Function(double? progress, String status);

class DownloadException implements Exception {
  DownloadException(this.message);
  final String message;
  @override
  String toString() => message;
}

class Downloader {
  Downloader({required this.serverUrl, this.apiKey});

  /// URL of a cobalt-compatible API server (https://github.com/imputnet/cobalt).
  final String serverUrl;
  final String? apiKey;

  static String detectPlatform(String link) {
    final l = link.toLowerCase();
    if (l.contains('youtube.com') || l.contains('youtu.be')) return 'YouTube';
    if (l.contains('tiktok.com')) return 'TikTok';
    if (l.contains('instagram.com')) return 'Instagram';
    if (l.contains('facebook.com') || l.contains('fb.watch')) return 'Facebook';
    if (l.contains('twitter.com') || l.contains('x.com')) return 'X / Twitter';
    if (l.contains('reddit.com')) return 'Reddit';
    if (l.contains('pinterest.')) return 'Pinterest';
    if (l.contains('vimeo.com')) return 'Vimeo';
    if (l.contains('soundcloud.com')) return 'SoundCloud';
    if (RegExp(r'\.(mp4|mov|webm|mkv|mp3|m4a|jpg|jpeg|png|gif|webp)(\?|$)')
        .hasMatch(l)) return 'Direct file';
    return 'Link';
  }

  /// Turns a pasted link into one or more downloadable files.
  Future<List<MediaItem>> resolve(String link) async {
    final platform = detectPlatform(link);
    if (platform == 'Direct file') {
      final name = Uri.parse(link).pathSegments.isNotEmpty
          ? Uri.parse(link).pathSegments.last
          : 'download';
      return [MediaItem(url: link, filename: name)];
    }
    if (platform == 'YouTube') {
      try {
        return [await _resolveYouTube(link)];
      } catch (_) {
        // Fall through to the server if on-device extraction fails.
      }
    }
    return _resolveWithServer(link);
  }

  Future<MediaItem> _resolveYouTube(String link) async {
    final yt = YoutubeExplode();
    try {
      final video = await yt.videos.get(link);
      final manifest = await yt.videos.streamsClient.getManifest(video.id);
      final stream = manifest.muxed.withHighestBitrate();
      final safeTitle = video.title.replaceAll(RegExp(r'[^\w\s-]'), '').trim();
      return MediaItem(
        url: stream.url.toString(),
        filename: '${safeTitle.isEmpty ? video.id : safeTitle}.${stream.container.name}',
      );
    } finally {
      yt.close();
    }
  }

  Future<List<MediaItem>> _resolveWithServer(String link) async {
    if (serverUrl.trim().isEmpty) {
      throw DownloadException(
          'This link needs a download server. Open Settings (top right) and add a cobalt server URL.');
    }
    final headers = {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      if (apiKey != null && apiKey!.trim().isNotEmpty)
        'Authorization': 'Api-Key ${apiKey!.trim()}',
    };
    final res = await http
        .post(Uri.parse(serverUrl.trim()),
            headers: headers, body: jsonEncode({'url': link}))
        .timeout(const Duration(seconds: 45));
    Map<String, dynamic> data;
    try {
      data = jsonDecode(res.body) as Map<String, dynamic>;
    } catch (_) {
      throw DownloadException('Server returned an unexpected response (${res.statusCode}).');
    }
    switch (data['status']) {
      case 'tunnel':
      case 'redirect':
      case 'stream':
        return [
          MediaItem(
              url: data['url'] as String,
              filename: (data['filename'] as String?) ?? 'download.mp4')
        ];
      case 'picker':
        final items = (data['picker'] as List).cast<Map<String, dynamic>>();
        return [
          for (var i = 0; i < items.length; i++)
            MediaItem(
              url: items[i]['url'] as String,
              filename: 'item_${i + 1}.${items[i]['type'] == 'photo' ? 'jpg' : 'mp4'}',
            )
        ];
      case 'error':
        final code = (data['error'] is Map) ? data['error']['code'] : data['text'];
        throw DownloadException('Server could not process this link: $code');
      default:
        throw DownloadException('Unsupported server response: ${data['status']}');
    }
  }

  /// Downloads [item] and saves it to the gallery (videos/images) or Downloads.
  Future<String> download(MediaItem item, ProgressCallback onProgress) async {
    final client = http.Client();
    try {
      final req = http.Request('GET', Uri.parse(item.url));
      req.headers['User-Agent'] =
          'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/124 Mobile Safari/537.36';
      if (item.headers != null) req.headers.addAll(item.headers!);
      final res = await client.send(req);
      if (res.statusCode >= 400) {
        throw DownloadException('Download failed (HTTP ${res.statusCode}).');
      }
      final total = res.contentLength;
      final tmp = await getTemporaryDirectory();
      final filename = _withExtension(item.filename, res.headers['content-type']);
      final file = File('${tmp.path}/$filename');
      final sink = file.openWrite();
      var received = 0;
      await for (final chunk in res.stream) {
        sink.add(chunk);
        received += chunk.length;
        onProgress(total != null && total > 0 ? received / total : null,
            'Downloading ${_mb(received)}${total != null ? ' / ${_mb(total)}' : ''}');
      }
      await sink.close();

      onProgress(null, 'Saving…');
      return await _save(file);
    } finally {
      client.close();
    }
  }

  Future<String> _save(File file) async {
    final ext = file.path.split('.').last.toLowerCase();
    const videos = {'mp4', 'mov', 'webm', 'mkv', '3gp'};
    const images = {'jpg', 'jpeg', 'png', 'gif', 'webp'};
    if (videos.contains(ext) || images.contains(ext)) {
      if (!await Gal.hasAccess()) await Gal.requestAccess();
      if (videos.contains(ext)) {
        await Gal.putVideo(file.path, album: 'Link Downloader');
      } else {
        await Gal.putImage(file.path, album: 'Link Downloader');
      }
      await file.delete();
      return 'Saved to Gallery › Link Downloader';
    }
    // Audio or other files go to the public Download folder.
    final dir = Directory('/storage/emulated/0/Download/LinkDownloader');
    await dir.create(recursive: true);
    final name = file.uri.pathSegments.last;
    await file.copy('${dir.path}/$name');
    await file.delete();
    return 'Saved to Download/LinkDownloader/$name';
  }

  static String _withExtension(String name, String? contentType) {
    if (name.contains('.')) return name;
    final ct = contentType ?? '';
    if (ct.contains('video')) return '$name.mp4';
    if (ct.contains('jpeg')) return '$name.jpg';
    if (ct.contains('png')) return '$name.png';
    if (ct.contains('audio')) return '$name.mp3';
    return '$name.bin';
  }

  static String _mb(int bytes) => '${(bytes / 1048576).toStringAsFixed(1)} MB';
}
