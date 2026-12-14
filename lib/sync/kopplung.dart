import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

/// Port, auf dem das PC-Programm im WLAN auf das Handy wartet.
const abgleichPort = 47811;

/// Header mit dem Kopplungscode.
const schluesselHeader = 'x-bautagebuch-code';

const _zeichen = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

String neuerCode() {
  final r = Random.secure();
  return List.generate(8, (_) => _zeichen[r.nextInt(_zeichen.length)]).join();
}

/// „ABCD-EFGH“ → „ABCDEFGH“, tolerant gegenüber Leerzeichen und Kleinschreibung.
String codeNormalisieren(String eingabe) => eingabe.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');

String codeAnzeigen(String code) => code.length == 8 ? '${code.substring(0, 4)}-${code.substring(4)}' : code;

/// PC-Seite: der Code, den gekoppelte Handys mitschicken müssen.
class PcKopplung {
  PcKopplung(this.code);

  final String code;

  static Future<PcKopplung> laden(String wurzel) async {
    final datei = File(p.join(wurzel, 'abgleich_pc.json'));
    if (await datei.exists()) {
      try {
        final json = jsonDecode(await datei.readAsString()) as Map<String, dynamic>;
        return PcKopplung(json['code'] as String);
      } catch (_) {}
    }
    final k = PcKopplung(neuerCode());
    await datei.writeAsString(jsonEncode({'code': k.code}));
    return k;
  }

  /// IPv4-Adressen dieses Rechners im lokalen Netz.
  static Future<List<String>> adressen() async {
    final liste = <String>[];
    for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
      for (final a in i.addresses) {
        if (!a.isLoopback && !a.isLinkLocal) liste.add(a.address);
      }
    }
    // Typische Heimnetze zuerst.
    liste.sort((a, b) => (a.startsWith('192.168.') ? 0 : 1).compareTo(b.startsWith('192.168.') ? 0 : 1));
    return liste;
  }

  /// Inhalt des QR-Codes.
  String qrInhalt(List<String> adressen) =>
      'bautagebuch:${base64Url.encode(utf8.encode(jsonEncode({'a': adressen, 'p': abgleichPort, 'c': code})))}';
}

/// Handy-Seite: wo der PC zu finden ist.
class Partner {
  Partner({required this.adressen, required this.port, required this.code, this.name = 'PC'});

  final List<String> adressen;
  final int port;
  final String code;
  final String name;

  static File _datei(String wurzel) => File(p.join(wurzel, 'abgleich_partner.json'));

  static Future<Partner?> laden(String wurzel) async {
    final datei = _datei(wurzel);
    if (!await datei.exists()) return null;
    try {
      final j = jsonDecode(await datei.readAsString()) as Map<String, dynamic>;
      return Partner(
        adressen: (j['adressen'] as List).cast<String>(),
        port: j['port'] as int,
        code: j['code'] as String,
        name: (j['name'] as String?) ?? 'PC',
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> speichern(String wurzel) =>
      _datei(wurzel).writeAsString(jsonEncode({'adressen': adressen, 'port': port, 'code': code, 'name': name}));

  static Future<void> entfernen(String wurzel) async {
    final d = _datei(wurzel);
    if (await d.exists()) await d.delete();
  }

  /// Aus dem QR-Code, oder null wenn es kein Bautagebuch-Code ist.
  static Partner? ausQr(String inhalt) {
    if (!inhalt.startsWith('bautagebuch:')) return null;
    try {
      final j = jsonDecode(utf8.decode(base64Url.decode(inhalt.substring(12)))) as Map<String, dynamic>;
      return Partner(adressen: (j['a'] as List).cast<String>(), port: j['p'] as int, code: j['c'] as String);
    } catch (_) {
      return null;
    }
  }

  /// Aus manueller Eingabe „192.168.178.20“ und „ABCD-EFGH“.
  static Partner? ausEingabe(String adresse, String code) {
    final a = adresse.trim();
    final c = codeNormalisieren(code);
    if (InternetAddress.tryParse(a) == null || c.length != 8) return null;
    return Partner(adressen: [a], port: abgleichPort, code: c);
  }
}
