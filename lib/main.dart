import 'dart:io';

import 'dart:ui' show AppExitResponse;

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'data/ablage.dart';
import 'data/projekt_store.dart';
import 'sync/abgleich_server.dart';
import 'sync/kopplung.dart';
import 'sync/pc_abgleich_dienst.dart';
import 'ui/projekte_seite.dart';
import 'update/update_dialog.dart';
import 'update/windows_update.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  // Neue Version, gestartet vom Update der alten: nur sich selbst einspielen.
  if (Platform.isWindows && args.contains(WindowsUpdate.schalter)) {
    runApp(UpdateInstallierenApp(args: args));
    return;
  }

  await pdfrxFlutterInitialize();

  if (Platform.isWindows || Platform.isLinux) {
    sqfliteFfiInit();
    ProjektStore.factoryOverride = databaseFactoryFfi;
  }

  final ablage = Ablage(await _wurzelOrdner());
  await ablage.init();

  // Am PC wartet das Programm im WLAN auf das Handy.
  AbgleichServer? server;
  PcKopplung? kopplung;
  PcAbgleichDienst? dienst;
  if (!Platform.isAndroid) {
    dienst = PcAbgleichDienst.instanz = PcAbgleichDienst(ablage);
    kopplung = await PcKopplung.laden(ablage.wurzel);
    server = AbgleichServer(
      ablage,
      kopplung,
      nachAbgleich: (_) {
        meldungen.currentState?.showSnackBar(const SnackBar(content: Text('Abgleich mit dem Handy abgeschlossen.')));
        // Neues vom Handy gleich an die anderen PCs und in den Foto-Export weitergeben.
        dienst?.jetzt();
      },
    );
    await server.starten();
  }
  runApp(BautagebuchApp(ablage: ablage, server: server, kopplung: kopplung));

  if (dienst != null) {
    final d = dienst;
    d.starten();
    ablage.einstellungen.abgleichOrdner.addListener(d.jetzt);
    ablage.einstellungen.exportOrdner.addListener(d.jetzt);
    // Beim Schließen des Fensters noch einmal abgleichen (höchstens eine Minute).
    AppLifecycleListener(
      onExitRequested: () async {
        d.beenden();
        try {
          await d.jetzt().timeout(const Duration(minutes: 1));
        } catch (_) {}
        return AppExitResponse.exit;
      },
    );
  }
}

/// Android: privater App-Speicher. Windows: Dokumente\Bautagebuch.
Future<String> _wurzelOrdner() async {
  if (Platform.isAndroid) {
    return (await getApplicationDocumentsDirectory()).path;
  }
  return p.join((await getApplicationDocumentsDirectory()).path, 'Bautagebuch');
}

/// Für Meldungen, die nicht von einer bestimmten Seite kommen (z. B. Abgleich am PC).
final meldungen = GlobalKey<ScaffoldMessengerState>();

ThemeData _thema(Brightness helligkeit) => ThemeData(
  colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2E6B4F), brightness: helligkeit),
  useMaterial3: true,
);

class BautagebuchApp extends StatelessWidget {
  const BautagebuchApp({super.key, required this.ablage, this.server, this.kopplung});

  final Ablage ablage;
  final AbgleichServer? server;
  final PcKopplung? kopplung;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: ablage.einstellungen.design,
      builder: (context, modus, _) => MaterialApp(
        title: 'Bautagebuch',
        debugShowCheckedModeBanner: false,
        scaffoldMessengerKey: meldungen,
        themeMode: modus,
        // Deutsch für Kalender, Textauswahl usw.
        locale: const Locale('de', 'DE'),
        supportedLocales: const [Locale('de', 'DE'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: _thema(Brightness.light),
        darkTheme: _thema(Brightness.dark),
        home: ProjekteSeite(ablage: ablage, server: server, kopplung: kopplung),
      ),
    );
  }
}
