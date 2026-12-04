import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

class GithubRelease {
  const GithubRelease({required this.version, required this.apkUrl});

  final String version;
  final String apkUrl;
}

class GithubUpdateService {
  const GithubUpdateService({
    this.repository = const String.fromEnvironment('LOG_RELEASE_REPOSITORY'),
  });

  static const _installerChannel = MethodChannel('com.gglog.mobile/installer');
  static const _maxApkBytes = 300 * 1024 * 1024;
  static const _apkName = 'app-release.apk';

  final String repository;

  bool get isConfigured {
    final parts = repository.split('/');
    return parts.length == 2 &&
        parts.every((part) => RegExp(r'^[A-Za-z0-9_.-]+$').hasMatch(part));
  }

  Future<String> get installedVersion async =>
      (await PackageInfo.fromPlatform()).version;

  Future<GithubRelease?> checkForUpdate() async {
    if (!isConfigured) return null;

    final info = await PackageInfo.fromPlatform();
    final client = HttpClient()..userAgent = 'LOG-Android/${info.version}';
    try {
      final request = await client.getUrl(
        Uri.https('api.github.com', '/repos/$repository/releases/latest'),
      );
      request.headers.set(
        HttpHeaders.acceptHeader,
        'application/vnd.github+json',
      );
      request.headers.set('X-GitHub-Api-Version', '2022-11-28');
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        throw HttpException(
          'GitHub release check failed (${response.statusCode}).',
          uri: request.uri,
        );
      }

      final release = jsonDecode(
        await response.transform(utf8.decoder).join(),
      ) as Map<String, dynamic>;
      final tag = release['tag_name'];
      final assets = release['assets'];
      if (tag is! String || assets is! List<dynamic>) {
        throw const FormatException('GitHub returned an invalid release.');
      }
      final asset = assets
          .whereType<Map<String, dynamic>>()
          .where((item) => item['name'] == _apkName)
          .firstOrNull;
      final url = asset?['browser_download_url'];
      if (url is! String) {
        throw const FormatException(
          'The latest release does not include the Android APK.',
        );
      }

      final currentVersion = info.version;
      if (!isNewerVersion(tag, currentVersion)) return null;
      final uri = Uri.tryParse(url);
      if (uri == null || uri.scheme != 'https' || uri.host != 'github.com') {
        throw const FormatException('The release APK URL is not trusted.');
      }
      return GithubRelease(version: tag, apkUrl: url);
    } finally {
      client.close(force: true);
    }
  }

  Future<String> downloadApk(
    GithubRelease release, {
    required void Function(double? progress) onProgress,
  }) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError('In-app APK updates are available on Android.');
    }

    final uri = Uri.tryParse(release.apkUrl);
    if (uri == null || uri.scheme != 'https' || uri.host != 'github.com') {
      throw const FormatException('The release APK URL is not trusted.');
    }

    final info = await PackageInfo.fromPlatform();
    final client = HttpClient()..userAgent = 'LOG-Android/${info.version}';
    final updateDirectory = Directory(
      '${(await getTemporaryDirectory()).path}/updates',
    );
    await updateDirectory.create(recursive: true);
    final apk = File('${updateDirectory.path}/$_apkName');

    try {
      if (await apk.exists()) await apk.delete();
      final request = await client.getUrl(uri);
      request.headers.set(HttpHeaders.acceptHeader, 'application/octet-stream');
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        throw HttpException(
          'APK download failed (${response.statusCode}).',
          uri: uri,
        );
      }
      if (response.contentLength > _maxApkBytes) {
        await response.drain<void>();
        throw const HttpException('The release APK exceeds the size limit.');
      }

      final output = apk.openWrite();
      var receivedBytes = 0;
      try {
        await for (final chunk in response) {
          receivedBytes += chunk.length;
          if (receivedBytes > _maxApkBytes) {
            throw const HttpException(
              'The release APK exceeds the size limit.',
            );
          }
          output.add(chunk);
          onProgress(
            response.contentLength > 0
                ? receivedBytes / response.contentLength
                : null,
          );
        }
        await output.flush();
      } finally {
        await output.close();
      }
      if (receivedBytes == 0) {
        throw const HttpException('The release APK is empty.');
      }
      return apk.path;
    } catch (_) {
      if (await apk.exists()) await apk.delete();
      rethrow;
    } finally {
      client.close(force: true);
    }
  }

  Future<bool> installApk(String path) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError('In-app APK updates are available on Android.');
    }
    return await _installerChannel.invokeMethod<bool>('installApk', {
          'path': path,
        }) ??
        false;
  }

  static bool isNewerVersion(String candidate, String installed) {
    final candidateVersion = _parseVersion(candidate);
    final installedVersion = _parseVersion(installed);
    if (candidateVersion == null || installedVersion == null) return false;

    return candidateVersion.compareTo(installedVersion) > 0;
  }

  static _SemanticVersion? _parseVersion(String version) {
    final match = RegExp(
      r'^v?(\d+)\.(\d+)\.(\d+)(?:-([0-9A-Za-z.-]+))?(?:\+[0-9A-Za-z.-]+)?$',
    ).firstMatch(version);
    if (match == null) return null;
    return _SemanticVersion(
      int.parse(match.group(1)!),
      int.parse(match.group(2)!),
      int.parse(match.group(3)!),
      match.group(4),
    );
  }
}

class _SemanticVersion implements Comparable<_SemanticVersion> {
  const _SemanticVersion(this.major, this.minor, this.patch, this.prerelease);

  final int major;
  final int minor;
  final int patch;
  final String? prerelease;

  @override
  int compareTo(_SemanticVersion other) {
    for (final comparison in [
      major.compareTo(other.major),
      minor.compareTo(other.minor),
      patch.compareTo(other.patch),
    ]) {
      if (comparison != 0) return comparison;
    }
    if (prerelease == other.prerelease) return 0;
    if (prerelease == null) return 1;
    if (other.prerelease == null) return -1;

    final identifiers = prerelease!.split('.');
    final otherIdentifiers = other.prerelease!.split('.');
    final commonLength = identifiers.length < otherIdentifiers.length
        ? identifiers.length
        : otherIdentifiers.length;
    for (var index = 0; index < commonLength; index++) {
      final identifier = identifiers[index];
      final otherIdentifier = otherIdentifiers[index];
      final number = int.tryParse(identifier);
      final otherNumber = int.tryParse(otherIdentifier);
      if (number != null && otherNumber != null) {
        final comparison = number.compareTo(otherNumber);
        if (comparison != 0) return comparison;
      } else if (number != null) {
        return -1;
      } else if (otherNumber != null) {
        return 1;
      } else {
        final comparison = identifier.compareTo(otherIdentifier);
        if (comparison != 0) return comparison;
      }
    }
    return identifiers.length.compareTo(otherIdentifiers.length);
  }
}
