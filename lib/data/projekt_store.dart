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
  static const _schemaVersion = 4;

  /// Kann in Tests durch `databaseFactoryFfi` ersetzt werden.
  static DatabaseFactory? factoryOverride;

  final String ordner;
  final Database _db;
  final String _geraetId;

  String get grundrisseOrdner => p.join(ordner, 'grundrisse');
  String get fotosOrdner => p.join(ordner, 'fotos');
  String get vorschauOrdner => p.join(ordner, 'vorschau');

  static DatabaseFactory get _factory => factoryOverride ?? sqflite.databaseFactory;

  /// Offene Datenbanken mit Anzahl der Nutzer. Oberfläche und Abgleich können dasselbe
  /// Projekt gleichzeitig geöffnet haben; geschlossen wird erst, wenn der letzte fertig ist.
  static final _offen = <String, ({Future<Database> db, int nutzer})>{};

  static Future<ProjektStore> oeffnen(String ordner, String geraetId) async {
    final pfad = p.normalize(p.absolute(ordner, dbName));
    final vorhanden = _offen[pfad];
    if (vorhanden != null) {
      _offen[pfad] = (db: vorhanden.db, nutzer: vorhanden.nutzer + 1);
      return ProjektStore._(ordner, await vorhanden.db, geraetId);
    }
    final future = _factory.openDatabase(
      pfad,
      options: OpenDatabaseOptions(version: _schemaVersion, onCreate: _schemaAnlegen, onUpgrade: _schemaAktualisieren),
    );
    _offen[pfad] = (db: future, nutzer: 1);
    try {
      return ProjektStore._(ordner, await future, geraetId);
    } catch (_) {
      _offen.remove(pfad);
      rethrow;
    }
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
    await _schemaV4(db);
  }

  static Future<void> _schemaAktualisieren(Database db, int alt, int neu) async {
    if (alt < 2) await _schemaV2(db);
    if (alt < 3) await _schemaV3(db);
    if (alt < 4) await _schemaV4(db);
  }

  /// Mängel und Aufgaben an Pins.
  static Future<void> _schemaV4(Database db) async {
    await db.execute(
      'CREATE TABLE maengel ('
      'id TEXT PRIMARY KEY, pin_id TEXT NOT NULL, titel TEXT NOT NULL, '
      "beschreibung TEXT NOT NULL DEFAULT '', frist TEXT, zustaendig TEXT NOT NULL DEFAULT '', "
      'erledigt INTEGER NOT NULL DEFAULT 0, erledigt_am TEXT, erstellt_am TEXT NOT NULL, '
      'geaendert_am TEXT NOT NULL, geaendert_von TEXT NOT NULL, '
      'geloescht INTEGER NOT NULL DEFAULT 0)',
    );
    await db.execute('CREATE INDEX maengel_pin ON maengel (pin_id)');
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

  bool _geschlossen = false;

  Future<void> schliessen() async {
    if (_geschlossen) return;
    _geschlossen = true;
    final pfad = p.normalize(p.absolute(ordner, dbName));
    final eintrag = _offen[pfad];
    if (eintrag == null) return;
    if (eintrag.nutzer > 1) {
      _offen[pfad] = (db: eintrag.db, nutzer: eintrag.nutzer - 1);
      return;
    }
    _offen.remove(pfad);
    await _db.close();
  }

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

  /// Plan-ID für Einträge, die keinem Plan und keiner Stelle zugeordnet sind.
  static const ohnePlanId = '';

  /// Schein-Plan für „Ohne Plan“ (für Anzeige, Bericht, Export).
  static Geschoss get ohnePlan => Geschoss(id: ohnePlanId, name: 'Ohne Plan', sortierung: 1 << 30);

  /// Ordnet einen Pin einem anderen Plan zu (oder mit [ohnePlanId] keinem).
  Future<void> pinZuordnen(String id, String geschossId, {double x = 0, double y = 0}) =>
      _pinAendern(id, {'geschoss_id': geschossId, 'x': x.clamp(0.0, 1.0), 'y': y.clamp(0.0, 1.0)});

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
      await tx.update('maengel', {'geloescht': 1, ..._stempel()}, where: 'pin_id = ?', whereArgs: [id]);
    });
  }

  // ------------------------------------------------------------------ Mängel

  static String? _datum(DateTime? d) => d == null
      ? null
      : '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<List<Mangel>> maengel(String pinId) async {
    final zeilen = await _db.query(
      'maengel',
      where: 'pin_id = ? AND geloescht = 0',
      whereArgs: [pinId],
      orderBy: 'erledigt, frist IS NULL, frist, erstellt_am',
    );
    return zeilen.map(Mangel.ausZeile).toList();
  }

  Future<Mangel> mangelAnlegen(
    String pinId, {
    required String titel,
    String beschreibung = '',
    DateTime? frist,
    String zustaendig = '',
  }) async {
    final jetzt = _jetzt();
    final zeile = {
      'id': const Uuid().v4(),
      'pin_id': pinId,
      'titel': titel.trim(),
      'beschreibung': beschreibung.trim(),
      'frist': _datum(frist),
      'zustaendig': zustaendig.trim(),
      'erledigt': 0,
      'erledigt_am': null,
      'erstellt_am': jetzt,
      'geaendert_am': jetzt,
      'geaendert_von': _geraetId,
      'geloescht': 0,
    };
    await _db.insert('maengel', zeile);
    return Mangel.ausZeile(zeile);
  }

  Future<void> mangelAendern(
    String id, {
    required String titel,
    required String beschreibung,
    required DateTime? frist,
    required String zustaendig,
  }) => _db.update(
    'maengel',
    {
      'titel': titel.trim(),
      'beschreibung': beschreibung.trim(),
      'frist': _datum(frist),
      'zustaendig': zustaendig.trim(),
      ..._stempel(),
    },
    where: 'id = ?',
    whereArgs: [id],
  );

  Future<void> mangelErledigt(String id, bool erledigt) => _db.update(
    'maengel',
    {'erledigt': erledigt ? 1 : 0, 'erledigt_am': erledigt ? _jetzt() : null, ..._stempel()},
    where: 'id = ?',
    whereArgs: [id],
  );

  Future<void> mangelLoeschen(String id) =>
      _db.update('maengel', {'geloescht': 1, ..._stempel()}, where: 'id = ?', whereArgs: [id]);

  /// Anzahl offener Mängel je Pin eines Plans.
  Future<Map<String, int>> offeneMaengel(String geschossId) async {
    final zeilen = await _db.rawQuery(
      'SELECT m.pin_id AS pin_id, COUNT(*) AS anzahl FROM maengel m JOIN pins p ON p.id = m.pin_id '
      'WHERE p.geschoss_id = ? AND m.geloescht = 0 AND m.erledigt = 0 AND p.geloescht = 0 GROUP BY m.pin_id',
      [geschossId],
    );
    return {for (final z in zeilen) z['pin_id'] as String: z['anzahl'] as int};
  }

  /// Alle Mängel des Projekts mit Pin und Plan.
  Future<List<MangelEintrag>> alleMaengel() async {
    final plaene = {for (final g in await geschosse()) g.id: g, ohnePlanId: ohnePlan};
    final pins = <String, Pin>{};
    for (final g in plaene.values) {
      for (final p in await this.pins(g.id)) {
        pins[p.id] = p;
      }
    }
    final zeilen = await _db.query(
      'maengel',
      where: 'geloescht = 0',
      orderBy: 'erledigt, frist IS NULL, frist, erstellt_am',
    );
    return [
      for (final z in zeilen)
        if (pins[z['pin_id']] case final pin?)
          if (plaene[pin.geschossId] case final plan?) MangelEintrag(Mangel.ausZeile(z), pin, plan),
    ];
  }

  /// Bisher verwendete Zuständige, für Vorschläge.
  Future<List<String>> zustaendige() async {
    final zeilen = await _db.rawQuery(
      "SELECT DISTINCT zustaendig FROM maengel WHERE geloescht = 0 AND zustaendig != '' ORDER BY zustaendig",
    );
    return [for (final z in zeilen) z['zustaendig'] as String];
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

  // ------------------------------------------------------------------ Abgleich

  /// Tabellen, die beim Abgleich übertragen werden, mit ihrem Schlüssel.
  static const abgleichTabellen = {
    'meta': 'schluessel',
    'geschosse': 'id',
    'pins': 'id',
    'fotos': 'id',
    'maengel': 'id',
  };

  /// Alle Zeilen aller Abgleich-Tabellen, inklusive gelöschter.
  Future<Map<String, List<Map<String, Object?>>>> alleZeilen() async => {
    for (final t in abgleichTabellen.keys) t: await _db.query(t),
  };

  /// Übernimmt fremde Zeilen, wenn sie neuer sind als die eigenen (oder fehlen).
  /// Bei gleichem Zeitstempel entscheidet die Geräte-ID, damit beide Seiten gleich entscheiden.
  /// Gibt die Anzahl übernommener Zeilen zurück.
  Future<int> zeilenUebernehmen(Map<String, List<Map<String, Object?>>> fremd) async {
    var anzahl = 0;
    await _db.transaction((tx) async {
      for (final MapEntry(key: tabelle, value: schluessel) in abgleichTabellen.entries) {
        final zeilen = fremd[tabelle];
        if (zeilen == null || zeilen.isEmpty) continue;
        final spalten = {for (final z in await tx.rawQuery('PRAGMA table_info($tabelle)')) z['name'] as String};
        for (final zeile in zeilen) {
          final id = zeile[schluessel];
          if (id == null) continue;
          final eigen = await tx.query(
            tabelle,
            columns: ['geaendert_am', 'geaendert_von'],
            where: '$schluessel = ?',
            whereArgs: [id],
          );
          if (eigen.isNotEmpty && !istNeuer(zeile, eigen.first)) continue;
          final werte = {
            for (final e in zeile.entries)
              if (spalten.contains(e.key)) e.key: e.value,
          };
          await tx.insert(tabelle, werte, conflictAlgorithm: ConflictAlgorithm.replace);
          anzahl++;
        }
      }
    });
    return anzahl;
  }

  /// Ist Zeile [a] neuer als Zeile [b]?
  static bool istNeuer(Map<String, Object?> a, Map<String, Object?> b) {
    final c = (a['geaendert_am'] as String? ?? '').compareTo(b['geaendert_am'] as String? ?? '');
    if (c != 0) return c > 0;
    return (a['geaendert_von'] as String? ?? '').compareTo(b['geaendert_von'] as String? ?? '') > 0;
  }

  /// Dateien, die laut Datenbank zum Projekt gehören: Unterordner → Dateinamen.
  Future<Map<String, Set<String>>> benoetigteDateien() async {
    final plaene = await _db.query('geschosse', columns: ['plan_datei'], where: 'plan_datei IS NOT NULL');
    final fotos = await _db.query('fotos', columns: ['id', 'datei']);
    return {
      'grundrisse': {for (final z in plaene) z['plan_datei'] as String},
      'fotos': {for (final z in fotos) z['datei'] as String},
      'vorschau': {for (final z in fotos) '${z['id']}.jpg'},
    };
  }

  /// Dateien, die tatsächlich im Projektordner liegen.
  Future<Map<String, Set<String>>> vorhandeneDateien() async {
    final ergebnis = <String, Set<String>>{};
    for (final ordnerName in abgleichOrdner) {
      final dir = Directory(p.join(ordner, ordnerName));
      ergebnis[ordnerName] = {
        if (await dir.exists())
          await for (final e in dir.list())
            if (e is File && !p.basename(e.path).endsWith('.teil')) p.basename(e.path),
      };
    }
    return ergebnis;
  }

  static const abgleichOrdner = ['grundrisse', 'fotos', 'vorschau'];

  /// Sicherer Pfad einer Projektdatei, oder null bei ungültigem Namen.
  String? dateiPfad(String unterordner, String name) {
    if (!abgleichOrdner.contains(unterordner)) return null;
    if (name.isEmpty || name.contains('/') || name.contains('\\') || name.contains('..')) return null;
    return p.join(ordner, unterordner, name);
  }

  /// Öffnet einen Projektordner zum Abgleich und legt ihn an, falls er fehlt.
  static Future<ProjektStore> fuerAbgleich(String ordner, String geraetId) async {
    for (final unter in ['', ...abgleichOrdner]) {
      await Directory(p.join(ordner, unter)).create(recursive: true);
    }
    return oeffnen(ordner, geraetId);
  }
}
