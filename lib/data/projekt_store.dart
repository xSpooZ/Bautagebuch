import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:sqflite_common/sqlite_api.dart';
import 'package:sqflite_common/utils/utils.dart' show firstIntValue;
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:uuid/uuid.dart';

import 'foto_verarbeitung.dart';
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
  static const _schemaVersion = 3;

  /// Kann in Tests durch `databaseFactoryFfi` ersetzt werden.
  static DatabaseFactory? factoryOverride;

  final String ordner;
  final Database _db;
  final String _geraetId;

  String get grundrisseOrdner => p.join(ordner, 'grundrisse');
  String get fotosOrdner => p.join(ordner, 'fotos');
  String get vorschauOrdner => p.join(ordner, 'vorschau');

  static DatabaseFactory get _factory => factoryOverride ?? sqflite.databaseFactory;

  static Future<ProjektStore> oeffnen(String ordner, String geraetId) async {
    final db = await _factory.openDatabase(
      p.join(ordner, dbName),
      options: OpenDatabaseOptions(version: _schemaVersion, onCreate: _schemaAnlegen, onUpgrade: _schemaAktualisieren),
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
      for (final e in {'id': id, 'name': name, 'adresse': adresse, 'angelegt_am': jetzt, 'geloescht': '0'}.entries) {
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
    await _schemaV2(db);
    await _schemaV3(db);
  }

  static Future<void> _schemaAktualisieren(Database db, int alt, int neu) async {
    if (alt < 2) await _schemaV2(db);
    if (alt < 3) await _schemaV3(db);
  }

  /// Etappe 3: Schlagworte am Pin.
  static Future<void> _schemaV3(Database db) async {
    for (final k in Kategorie.values) {
      await db.execute('ALTER TABLE pins ADD COLUMN ${k.spalte} TEXT');
    }
  }

  /// Etappe 2: Pins und Fotos.
  static Future<void> _schemaV2(Database db) async {
    await db.execute(
      'CREATE TABLE pins ('
      'id TEXT PRIMARY KEY, geschoss_id TEXT NOT NULL, nummer INTEGER NOT NULL, '
      'x REAL NOT NULL, y REAL NOT NULL, richtung REAL, notiz TEXT NOT NULL DEFAULT \'\', '
      'erstellt_am TEXT NOT NULL, geaendert_am TEXT NOT NULL, geaendert_von TEXT NOT NULL, '
      'geloescht INTEGER NOT NULL DEFAULT 0)',
    );
    await db.execute(
      'CREATE TABLE fotos ('
      'id TEXT PRIMARY KEY, pin_id TEXT NOT NULL, datei TEXT NOT NULL, '
      'aufgenommen_am TEXT NOT NULL, sortierung INTEGER NOT NULL, '
      'geaendert_am TEXT NOT NULL, geaendert_von TEXT NOT NULL, '
      'geloescht INTEGER NOT NULL DEFAULT 0)',
    );
    await db.execute('CREATE INDEX pins_geschoss ON pins (geschoss_id)');
    await db.execute('CREATE INDEX fotos_pin ON fotos (pin_id)');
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

  Future<void> _metaSetzen(String schluessel, String wert) =>
      _db.insert('meta', _meta(schluessel, wert, _jetzt()), conflictAlgorithm: ConflictAlgorithm.replace);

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
    await _geschossAendern(geschossId, {'plan_datei': datei, 'plan_breite': breite, 'plan_hoehe': hoehe});
    return (await _geschoss(geschossId))!;
  }

  String planPfad(Geschoss g) => p.join(grundrisseOrdner, g.planDatei!);

  // -------------------------------------------------------------------- Pins

  Map<String, Object?> _stempel() => {'geaendert_am': _jetzt(), 'geaendert_von': _geraetId};

  Future<List<Pin>> pins(String geschossId) async {
    final zeilen = await _db.query(
      'pins',
      where: 'geschoss_id = ? AND geloescht = 0',
      whereArgs: [geschossId],
      orderBy: 'nummer',
    );
    return zeilen.map(Pin.ausZeile).toList();
  }

  Future<Pin?> pin(String id) async {
    final zeilen = await _db.query('pins', where: 'id = ?', whereArgs: [id]);
    return zeilen.isEmpty ? null : Pin.ausZeile(zeilen.first);
  }

  Future<Pin> pinAnlegen(String geschossId, {required double x, required double y}) async {
    final max = firstIntValue(await _db.rawQuery('SELECT MAX(nummer) FROM pins')) ?? 0;
    final id = const Uuid().v4();
    await _db.insert('pins', {
      'id': id,
      'geschoss_id': geschossId,
      'nummer': max + 1,
      'x': x.clamp(0.0, 1.0),
      'y': y.clamp(0.0, 1.0),
      'erstellt_am': _jetzt(),
      ..._stempel(),
    });
    return (await pin(id))!;
  }

  Future<void> _pinAendern(String id, Map<String, Object?> werte) =>
      _db.update('pins', {...werte, ..._stempel()}, where: 'id = ?', whereArgs: [id]);

  Future<void> pinVerschieben(String id, double x, double y) =>
      _pinAendern(id, {'x': x.clamp(0.0, 1.0), 'y': y.clamp(0.0, 1.0)});

  /// [grad] null entfernt die Blickrichtung.
  Future<void> pinRichtung(String id, double? grad) => _pinAendern(id, {'richtung': grad == null ? null : grad % 360});

  Future<void> pinNotiz(String id, String notiz) => _pinAendern(id, {'notiz': notiz});

  /// Setzt Schlagworte. Nur übergebene Kategorien werden geändert; ein leerer Text entfernt das Schlagwort.
  Future<void> pinSchlagworte(String id, Map<Kategorie, String?> werte) {
    if (werte.isEmpty) return Future.value();
    return _pinAendern(id, {
      for (final e in werte.entries)
        e.key.spalte: (e.value == null || e.value!.trim().isEmpty) ? null : e.value!.trim(),
    });
  }

  Future<void> pinLoeschen(String id) async {
    await _db.transaction((tx) async {
      await tx.update('pins', {'geloescht': 1, ..._stempel()}, where: 'id = ?', whereArgs: [id]);
      await tx.update('fotos', {'geloescht': 1, ..._stempel()}, where: 'pin_id = ?', whereArgs: [id]);
    });
  }

  // ------------------------------------------------------------------- Fotos

  Future<List<Foto>> fotos(String pinId) async {
    final zeilen = await _db.query(
      'fotos',
      where: 'pin_id = ? AND geloescht = 0',
      whereArgs: [pinId],
      orderBy: 'sortierung, aufgenommen_am',
    );
    return zeilen.map(Foto.ausZeile).toList();
  }

  /// Anzahl Fotos je Pin eines Geschosses.
  Future<Map<String, int>> fotoAnzahl(String geschossId) async => {
    for (final e in (await pinInfos(geschossId)).entries) e.key: e.value.fotoAnzahl,
  };

  /// Fotoanzahl und ältestes Aufnahmedatum je Pin eines Geschosses (nur Pins mit Fotos).
  Future<Map<String, PinInfo>> pinInfos(String geschossId) async {
    final zeilen = await _db.rawQuery(
      'SELECT f.pin_id AS pin_id, COUNT(*) AS anzahl, MIN(f.aufgenommen_am) AS erstes FROM fotos f '
      'JOIN pins p ON p.id = f.pin_id '
      'WHERE p.geschoss_id = ? AND f.geloescht = 0 AND p.geloescht = 0 '
      'GROUP BY f.pin_id',
      [geschossId],
    );
    return {
      for (final z in zeilen)
        z['pin_id'] as String: PinInfo(
          fotoAnzahl: z['anzahl'] as int,
          erstesFoto: DateTime.tryParse(z['erstes'] as String? ?? '')?.toLocal(),
        ),
    };
  }

  /// Speichert ein Foto zum Pin: Original nach `fotos/`, Vorschau nach `vorschau/`.
  /// Das Aufnahmedatum kommt aus den EXIF-Daten, sonst aus [ersatzDatum], sonst jetzt.
  Future<Foto> fotoHinzufuegen(
    String pinId, {
    required Uint8List bytes,
    required String dateiname,
    DateTime? ersatzDatum,
  }) async {
    final verarbeitet = await FotoVerarbeitung.verarbeiten(bytes);
    final id = const Uuid().v4();
    var endung = p.extension(dateiname).toLowerCase().replaceFirst('.', '');
    if (endung.isEmpty) endung = 'jpg';
    final datei = '$id.$endung';
    await Directory(fotosOrdner).create(recursive: true);
    await Directory(vorschauOrdner).create(recursive: true);
    await File(p.join(fotosOrdner, datei)).writeAsBytes(bytes, flush: true);
    await File(p.join(vorschauOrdner, '$id.jpg')).writeAsBytes(verarbeitet.vorschauJpg, flush: true);
    final max = firstIntValue(await _db.rawQuery('SELECT MAX(sortierung) FROM fotos WHERE pin_id = ?', [pinId])) ?? 0;
    final aufgenommen = verarbeitet.aufgenommenAm ?? ersatzDatum ?? DateTime.now();
    await _db.insert('fotos', {
      'id': id,
      'pin_id': pinId,
      'datei': datei,
      'aufgenommen_am': aufgenommen.toUtc().toIso8601String(),
      'sortierung': max + 1,
      ..._stempel(),
    });
    final zeilen = await _db.query('fotos', where: 'id = ?', whereArgs: [id]);
    return Foto.ausZeile(zeilen.first);
  }

  Future<void> fotoLoeschen(String id) =>
      _db.update('fotos', {'geloescht': 1, ..._stempel()}, where: 'id = ?', whereArgs: [id]);

  String fotoPfad(Foto f) => p.join(fotosOrdner, f.datei);
  String vorschauPfad(Foto f) => p.join(vorschauOrdner, '${f.id}.jpg');
}
