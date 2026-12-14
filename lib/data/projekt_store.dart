import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:sqflite_common/sqlite_api.dart';
import 'package:sqflite_common/utils/utils.dart' show firstIntValue;
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:uuid/uuid.dart';

import 'models.dart';

/// Zugriff auf einen Projektordner.
///
/// Aufbau:
/// ```
/// <projekt>/
///   projekt.db    SQLite: Metadaten, Geschosse (später Pins, Fotos, Schlagworte)
///   grundrisse/   importierte Pläne als PNG/JPG
///   fotos/        Originalfotos (ab Etappe 2)
///   vorschau/     verkleinerte Fotos (ab Etappe 2)
/// ```
///
/// Jeder Datensatz trägt `geaendert_am`, `geaendert_von` (Geräte-ID) und `geloescht`,
/// damit der WLAN-Abgleich (Etappe 4) Änderungen und Löschungen weitergeben kann.
class ProjektStore {
  ProjektStore._(this.ordner, this._db, this._geraetId);

  static const dbName = 'projekt.db';
  static const _schemaVersion = 1;

  /// Kann in Tests durch `databaseFactoryFfi` ersetzt werden.
  static DatabaseFactory? factoryOverride;

  final String ordner;
  final Database _db;
  final String _geraetId;

  String get grundrisseOrdner => p.join(ordner, 'grundrisse');

  static DatabaseFactory get _factory => factoryOverride ?? sqflite.databaseFactory;

  static Future<ProjektStore> oeffnen(String ordner, String geraetId) async {
    final db = await _factory.openDatabase(
      p.join(ordner, dbName),
      options: OpenDatabaseOptions(version: _schemaVersion, onCreate: _schemaAnlegen),
    );
    return ProjektStore._(ordner, db, geraetId);
  }

  static Future<ProjektStore> anlegen(
    String ordner,
    String geraetId, {
    required String id,
    required String name,
    String adresse = '',
  }) async {
    for (final unter in ['', 'grundrisse', 'fotos', 'vorschau']) {
      await Directory(p.join(ordner, unter)).create(recursive: true);
    }
    final store = await oeffnen(ordner, geraetId);
    final jetzt = _jetzt();
    await store._db.transaction((tx) async {
      for (final e in {
        'id': id,
        'name': name,
        'adresse': adresse,
        'angelegt_am': jetzt,
        'geloescht': '0',
      }.entries) {
        await tx.insert('meta', store._meta(e.key, e.value, jetzt));
      }
    });
    return store;
  }

  static Future<void> _schemaAnlegen(Database db, int version) async {
    await db.execute('''
      CREATE TABLE meta (
        schluessel TEXT PRIMARY KEY,
        wert TEXT NOT NULL,
        geaendert_am TEXT NOT NULL,
        geaendert_von TEXT NOT NULL
      )''');
    await db.execute('''
      CREATE TABLE geschosse (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        sortierung INTEGER NOT NULL,
        plan_datei TEXT,
        plan_breite INTEGER,
        plan_hoehe INTEGER,
        geaendert_am TEXT NOT NULL,
        geaendert_von TEXT NOT NULL,
        geloescht INTEGER NOT NULL DEFAULT 0
      )''');
  }

  static String _jetzt() => DateTime.now().toUtc().toIso8601String();

  Map<String, Object?> _meta(String schluessel, String wert, String jetzt) => {
        'schluessel': schluessel,
        'wert': wert,
        'geaendert_am': jetzt,
        'geaendert_von': _geraetId,
      };

  Future<void> schliessen() => _db.close();

  // ---------------------------------------------------------------- Projekt

  Future<Map<String, String>> _metaLesen() async {
    final zeilen = await _db.query('meta');
    return {for (final z in zeilen) z['schluessel'] as String: z['wert'] as String};
  }

  Future<ProjektInfo> info() async {
    final m = await _metaLesen();
    return ProjektInfo(
      id: m['id'] ?? p.basename(ordner),
      name: m['name'] ?? 'Ohne Namen',
      adresse: m['adresse'] ?? '',
      angelegtAm: DateTime.tryParse(m['angelegt_am'] ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0),
      ordner: ordner,
    );
  }

  Future<bool> istGeloescht() async => (await _metaLesen())['geloescht'] == '1';

  Future<void> _metaSetzen(String schluessel, String wert) => _db.insert(
        'meta',
        _meta(schluessel, wert, _jetzt()),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  Future<void> umbenennen({required String name, required String adresse}) async {
    await _metaSetzen('name', name);
    await _metaSetzen('adresse', adresse);
  }

  /// Markiert das Projekt als gelöscht. Der Ordner bleibt erhalten (Abgleich, Wiederherstellung).
  Future<void> loeschen() => _metaSetzen('geloescht', '1');

  // --------------------------------------------------------------- Geschosse

  Future<List<Geschoss>> geschosse() async {
    final zeilen = await _db.query('geschosse', where: 'geloescht = 0', orderBy: 'sortierung, name');
    return zeilen.map(Geschoss.ausZeile).toList();
  }

  Future<Geschoss> geschossAnlegen(String name) async {
    final max = firstIntValue(await _db.rawQuery('SELECT MAX(sortierung) FROM geschosse')) ?? 0;
    final id = const Uuid().v4();
    await _db.insert('geschosse', {
      'id': id,
      'name': name,
      'sortierung': max + 1,
      'geaendert_am': _jetzt(),
      'geaendert_von': _geraetId,
    });
    return (await _geschoss(id))!;
  }

  Future<Geschoss?> _geschoss(String id) async {
    final zeilen = await _db.query('geschosse', where: 'id = ?', whereArgs: [id]);
    return zeilen.isEmpty ? null : Geschoss.ausZeile(zeilen.first);
  }

  Future<void> _geschossAendern(String id, Map<String, Object?> werte) => _db.update(
        'geschosse',
        {...werte, 'geaendert_am': _jetzt(), 'geaendert_von': _geraetId},
        where: 'id = ?',
        whereArgs: [id],
      );

  Future<void> geschossUmbenennen(String id, String name) => _geschossAendern(id, {'name': name});

  Future<void> geschossLoeschen(String id) => _geschossAendern(id, {'geloescht': 1});

  /// Speichert einen Grundriss (PNG/JPG-Bytes) für ein Geschoss.
  /// Ein vorhandener Plan wird ersetzt; die alte Datei bleibt liegen, bis Pins
  /// (Etappe 2) sicher umgezogen werden können.
  Future<Geschoss> planSpeichern(
    String geschossId, {
    required Uint8List bytes,
    required String endung,
    required int breite,
    required int hoehe,
  }) async {
    await Directory(grundrisseOrdner).create(recursive: true);
    final datei = '${const Uuid().v4()}.$endung';
    await File(p.join(grundrisseOrdner, datei)).writeAsBytes(bytes, flush: true);
    await _geschossAendern(geschossId, {
      'plan_datei': datei,
      'plan_breite': breite,
      'plan_hoehe': hoehe,
    });
    return (await _geschoss(geschossId))!;
  }

  String planPfad(Geschoss g) => p.join(grundrisseOrdner, g.planDatei!);
}
