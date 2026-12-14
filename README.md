# Bautagebuch

Eigene App für Bestandsaufnahme und Baudokumentation: Fotos werden mit Standort und
Blickrichtung auf dem Grundriss verortet. Läuft auf Android und Windows, komplett offline,
Abgleich zwischen Handy und PC per WLAN (ab Etappe 4).

## Herunterladen

Unter **Releases → „Neueste Version“** liegen nach jedem Build:

- `Bautagebuch-Android.apk`: aufs Handy laden, antippen, Installation aus dieser Quelle erlauben.
- `Bautagebuch-Windows.zip`: entpacken, `bautagebuch.exe` starten. Beim ersten Start zeigt
  Windows SmartScreen eine Warnung („Weitere Informationen“ → „Trotzdem ausführen“).

Updates: Das Programm prüft bei jedem Start, ob es eine neue Version gibt. Unter Windows lädt es
sie nach einem Klick auf „Aktualisieren“ selbst, ersetzt sich und startet neu (ab Build 13). Dafür den
entpackten Ordner an einer Stelle ablegen, an der du schreiben darfst (z. B. `C:\Users\<Name>\Bautagebuch`,
nicht unter `C:\Programme`).

Projektdaten liegen auf Windows unter `Dokumente\Bautagebuch`, auf Android im App-Speicher.

## Stand

| Etappe | Inhalt | Status |
| --- | --- | --- |
| 1 | Projekte, Pläne (Grundrisse, Anlagengrafiken), Mehrfach-Import (Bild/PDF), Zoomen | fertig |
| 2 | Fotos verorten: Foto, Antippen, Blickrichtung, Notiz, Drag & Drop am PC | fertig |
| 3 | Schlagworte, Pins nach Zustand einfärben, Filter | fertig |
| 4 | WLAN-Abgleich Handy ↔ PC (QR-Kopplung, jüngste Änderung gewinnt) | fertig |
| 5 | PDF-Bericht | offen |
| 6 | Backup | offen |

## Entwicklung

Flutter 3.50 (Dart 3.14). `flutter test` führt die Tests aus.
Die Builds laufen über GitHub Actions (`.github/workflows/build.yml`).

## WLAN-Abgleich

Das Windows-Programm wartet auf Port 47811 im lokalen Netz auf das Handy. Beim ersten
Start fragt die Windows-Firewall nach; „Private Netzwerke“ erlauben. Gekoppelt wird über
den QR-Code auf der Abgleich-Seite des PCs. Übertragen werden alle Projekte (Zeilen mit
Zeitstempel, jüngste Änderung gewinnt, Löschungen als Markierung) und fehlende Dateien.

## Mehrere PCs und Foto-Ablage

Unter Einstellungen → „Abgleich mehrerer PCs und Foto-Ablage“ (nur am PC):

- **Abgleichordner**: einen gemeinsamen Ordner wählen, z. B. in Google Drive. Jeder PC arbeitet
  weiter lokal und legt dort im Unterordner `Bautagebuch-Abgleich` seinen Stand und neue Dateien ab.
  Alle PCs mit demselben Ordner gleichen sich so ab (beim Start, alle 5 Minuten, beim Beenden,
  nach jedem WLAN-Abgleich und mit „Jetzt“). Pro Pin, Foto und Plan gilt die neueste Änderung.
  Nicht die Ablage selbst (`Dokumente\Bautagebuch`) in Drive legen.
- **Foto-Export**: lesbare Kopie aller Fotos in `Bautagebuch-Fotos\<Projekt>\<Plan>\Pin 012 – Gewerk – Datum.jpg`.
  Der Ordner wird gespiegelt, also nichts von Hand darin ablegen.

## PDF-Bericht

Im Projekt oben rechts auf das PDF-Symbol tippen, Pläne auswählen, „Erstellen“. Der Bericht enthält
ein Deckblatt, je Plan eine Seite mit den nummerierten Pins (Farbe = Zustand, Kegel = Blickrichtung)
und danach je Pin Schlagworte, Blickrichtung, Notiz und Fotos. Am PC wird gespeichert und geöffnet,
am Handy kann man teilen/öffnen oder speichern. Schrift: Liberation Sans (SIL Open Font License).

## Mängel / Aufgaben und Excel-Export

- Auf der Pin-Seite unter „Mängel / Aufgaben“ beliebig viele Einträge mit Titel, Beschreibung,
  Zuständig und Frist anlegen und abhaken. Pins mit offenen Mängeln tragen im Plan ein rotes „!“.
- Im Projekt das Listen-Symbol: Übersicht aller Mängel (offen, überfällig, erledigt, alle; Filter nach Zuständigem).
- Im Projekt das Tabellen-Symbol: Excel-Datei mit Blatt „Pins“ (alle Attribute) und Blatt „Mängel“.
- Mängel stehen auch im PDF-Bericht und werden beim Abgleich mit übertragen.

## Einträge ohne Plan

Im Projekt unter den Plänen: „Ohne Plan“. Dort landen Fotos, Notizen, Schlagworte und Mängel, die
zu keinem Plan oder keiner Stelle gehören. Über das Menü eines Eintrags „Auf Plan setzen“ (Plan
wählen, dann auf die Stelle tippen); umgekehrt bei jedem Pin „Vom Plan lösen“. Einträge ohne Plan
erscheinen im PDF-Bericht, in Excel, im Foto-Export (Ordner „Ohne Plan“) und im Abgleich.
