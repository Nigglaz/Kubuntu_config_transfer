# Kubuntu-Konfiguration übertragen

Dieses kleine Bash-Projekt exportiert ausgewählte KDE-/Anwendungseinstellungen
in ein Archiv und importiert sie in ein anderes Benutzerkonto. Es kopiert kein
gesamtes Home-Verzeichnis. Vorhandene Zieleinstellungen werden vor dem Import
in einem Zeitstempel-Ordner gesichert.

## Inhalt

```text
Kubuntu_config_transfer/
├── kubuntu-config-transfer.sh
├── README.md
└── modules/
    ├── dolphin.list
    ├── firefox.list
    ├── haruna.list
    └── plasma.list
```

Jede `.list`-Datei ist ein eigenständiges Modul. Sie enthält einen
Konfigurationspfad pro Zeile, jeweils relativ zum Home-Verzeichnis. Leere
Zeilen und Zeilen mit `#` am Anfang werden ignoriert. So kann man Programme
einzeln exportieren, weglassen oder erweitern, ohne die Skriptlogik zu ändern.

## Aktuell enthaltene Einstellungen

- **Dolphin:** Dolphin-Konfiguration, Ansichten, lokale Daten und
  Werkzeugleisten-Anpassungen (`dolphinui.rc`)
- **Plasma/KWin:** Panel- und Desktop-Layout, Fensterverhalten und globale
  Tastenkürzel
- **Haruna:** Konfigurationsdateien und -verzeichnis
- **Firefox:** Einstellungen, Erweiterungen und Themes aus dem Standardprofil

Firefox-Passwörter, Cookies, Verlauf, Lesezeichen und Sitzungen sind nicht
Bestandteil der Firefox-Modulliste und werden nicht übertragen. Firefox muss
im Quell- und Zielkonto bereits einmal gestartet worden sein, damit ein Profil
vorhanden ist. Unterstützt werden Profile unter `~/.mozilla/firefox`, im
Firefox-Snap-Verzeichnis `~/snap/firefox/common/.mozilla/firefox` und im
Firefox-Flatpak-Verzeichnis `~/.var/app/org.mozilla.firefox/.mozilla/firefox`.
Das Skript verwendet das Standardprofil, sofern eines markiert ist.

## Voraussetzungen

- Kubuntu/Linux mit Bash
- `tar`, `python3` und `pgrep` (üblicherweise bereits installiert)
- Skript als normaler Benutzer ausführen, **nicht** mit `sudo`

## Verwendung

1. Schließe vor Export und Import Dolphin, Haruna und Firefox.
2. Im Quellkonto exportieren:

   ```bash
   cd /pfad/zu/Kubuntu_config_transfer
   chmod +x kubuntu-config-transfer.sh
   ./kubuntu-config-transfer.sh export
   ```

   Ohne Archivpfad wird eine Datei `kubuntu-config-DATUM-UHRZEIT.tar.gz` im
   Home-Verzeichnis erstellt. Alternativ kann ein Pfad angegeben werden:

   ```bash
   ./kubuntu-config-transfer.sh export /pfad/zum/backup.tar.gz
   ```

3. Übertrage das Archiv zum Zielkonto (z. B. per USB-Stick oder gemeinsamem
   Ordner).
4. Im Zielkonto importieren:

   ```bash
   ./kubuntu-config-transfer.sh import /pfad/zum/backup.tar.gz
   ```

Vorhandene Einstellungen werden in einem eindeutig benannten Ordner nach dem
Muster `~/kubuntu-config-vor-import-DATUM-UHRZEIT.ZUFALL/` gesichert. Nach einem
Plasma-Import ist eine Ab- und Anmeldung empfehlenswert.

## Neues Programm oder neue Einstellungen hinzufügen

1. Lege unter `modules/` eine neue Datei mit der Endung `.list` an, zum
   Beispiel `kate.list`.
2. Trage pro Zeile einen Pfad relativ zum Home-Verzeichnis ein:

   ```text
   # Kate-Einstellungen
   .config/katerc
   .local/share/kate
   ```

3. Speichere die Datei. Das Skript erkennt alle `.list`-Dateien automatisch
   beim nächsten Export und Import.

Ändere eine bestehende Liste, um einen Pfad hinzuzufügen oder zu entfernen.
Verwende nur relative Pfade ohne `..`. Für Firefox-Pfade gilt eine Ausnahme:
Die Einträge in `firefox.list` beziehen sich auf das Firefox-Profil statt auf
das Home-Verzeichnis. Das Skript wählt das als Standard markierte Profil,
andernfalls das erste vorhandene Profil.

## Verhalten und Grenzen

- Importarchive werden geprüft: absolute Pfade, `..`, Links und nicht
  konfigurierte Inhalte werden abgewiesen.
- Der Import überschreibt ausgewählte Zieleinstellungen; deren vorherige
  Versionen werden zuvor gesichert.
- Nicht installierte Themes, Plasma-Erweiterungen oder Anwendungsversionen
  werden nicht mitinstalliert. Die passenden Programme und Erweiterungen müssen
  im Zielkonto vorhanden sein.
- Es werden nur die in den Modullisten eingetragenen Pfade übertragen.
