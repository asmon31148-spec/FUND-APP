import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

class AppUpdateInfo {
  const AppUpdateInfo({
    required this.latestVersion,
    required this.downloadUrl,
    required this.notes,
  });

  final String latestVersion;
  final String downloadUrl;
  final String notes;
}

/// Checks GitHub Releases for a newer Orbit APK and downloads/installs in-app.
abstract final class AppUpdateService {
  static const String currentVersion = String.fromEnvironment(
    'APP_VERSION',
    defaultValue: '1.0.0',
  );
  static const String _latestReleaseApi =
      'https://api.github.com/repos/asmon31148-spec/FUND-APP/releases/latest';
  static const String fallbackReleaseUrl =
      'https://github.com/asmon31148-spec/FUND-APP/releases/latest';

  static Future<AppUpdateInfo?> checkForUpdate({http.Client? client}) async {
    final httpClient = client ?? http.Client();
    try {
      final response = await httpClient
          .get(
            Uri.parse(_latestReleaseApi),
            headers: const {'Accept': 'application/vnd.github+json'},
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode != 200) return null;
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final rawTag = (data['tag_name'] as String?) ?? '';
      final normalized = rawTag.replaceFirst(RegExp(r'^v'), '').trim();
      if (normalized.isEmpty ||
          normalized == 'latest' ||
          !_isNewerVersion(normalized, currentVersion)) {
        return null;
      }

      var downloadUrl = (data['html_url'] as String?) ?? fallbackReleaseUrl;
      final assets = (data['assets'] as List<dynamic>?) ?? const [];
      for (final raw in assets) {
        final asset = raw as Map<String, dynamic>;
        final name = (asset['name'] as String?) ?? '';
        if (name.endsWith('.apk')) {
          downloadUrl =
              (asset['browser_download_url'] as String?) ?? downloadUrl;
          break;
        }
      }

      return AppUpdateInfo(
        latestVersion: normalized,
        downloadUrl: downloadUrl,
        notes:
            (data['body'] as String?)?.trim() ??
            'A newer version of Orbit is ready to install.',
      );
    } catch (_) {
      return null;
    } finally {
      if (client == null) httpClient.close();
    }
  }

  /// Downloads the APK inside the app with live progress and launches Android installer.
  static Future<void> downloadAndInstall(
    String url, {
    void Function(double progress)? onProgress,
  }) async {
    if (kIsWeb || !Platform.isAndroid || !url.endsWith('.apk')) {
      await openDownload(url);
      return;
    }

    final client = http.Client();
    try {
      final request = http.Request('GET', Uri.parse(url));
      final streamed = await client.send(request);
      if (streamed.statusCode != 200) {
        throw StateError('Download failed (${streamed.statusCode}).');
      }

      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/orbit-update.apk');
      final sink = file.openWrite();
      final total = streamed.contentLength ?? 0;
      var received = 0;

      await for (final chunk in streamed.stream) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0 && onProgress != null) {
          onProgress((received / total).clamp(0.0, 1.0));
        }
      }
      await sink.flush();
      await sink.close();

      await OpenFilex.open(
        file.path,
        type: 'application/vnd.android.package-archive',
      );
    } finally {
      client.close();
    }
  }

  static Future<void> openDownload(String url) async {
    final uri = Uri.parse(url);
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  static bool _isNewerVersion(String latest, String current) {
    final a = latest.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final b = current.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    for (var i = 0; i < 3; i++) {
      final av = i < a.length ? a[i] : 0;
      final bv = i < b.length ? b[i] : 0;
      if (av > bv) return true;
      if (av < bv) return false;
    }
    return false;
  }
}
