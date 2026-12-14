import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

/// Informationen über die neueste veröffentlichte Version.
class VerfuegbaresUpdate {
  VerfuegbaresUpdate({required this.build, required this.apkUrl, required this.zipUrl, required this.seite});

  final int build;
  final String apkUrl;
  final String zipUrl;
  final String seite;
}

/// Prüft auf GitHub, ob es eine neuere Version gibt.
///
/// Der Build-Workflow legt bei jedem Build eine `version.json` in das Release
/// „neueste-version“. Die Build-Nummer dort wird mit der eigenen verglichen.
class UpdatePruefer {
  static const repo = 'xSpooZ/Bautagebuch';
  static const releaseSeite = 'https://github.com/$repo/releases/tag/neueste-version';
  static const versionUrl = 'https://github.com/$repo/releases/download/neueste-version/version.json';

  /// Eigene Build-Nummer (bei lokalen Builds 1).
  static Future<int> eigeneBuildNummer() async {
    final info = await PackageInfo.fromPlatform();
    return int.tryParse(info.buildNumber) ?? 0;
  }

  /// Gibt das Update zurück, wenn es neuer ist als die installierte Version, sonst null.
  /// Wirft bei Netzwerkfehlern eine Exception.
  static Future<VerfuegbaresUpdate?> pruefen({http.Client? client}) async {
    final c = client ?? http.Client();
    try {
      final antwort = await c.get(Uri.parse(versionUrl)).timeout(const Duration(seconds: 15));
      if (antwort.statusCode != 200) {
        throw HttpException('Server antwortet mit ${antwort.statusCode}');
      }
      final update = ausJson(jsonDecode(antwort.body) as Map<String, dynamic>);
      final eigene = await eigeneBuildNummer();
      return update.build > eigene ? update : null;
    } finally {
      if (client == null) c.close();
    }
  }

  static VerfuegbaresUpdate ausJson(Map<String, dynamic> json) => VerfuegbaresUpdate(
        build: (json['build'] as num).toInt(),
        apkUrl: json['apk'] as String,
        zipUrl: json['zip'] as String,
        seite: (json['seite'] as String?) ?? releaseSeite,
      );
}
