<div align="center">

<img src="docs/images/icon.png" width="144" alt="App-Icon von Netzwerkmonitor">

# Netzwerkmonitor

**Sehen, welche App womit verbunden ist.**<br>
Netzwerkverkehr auf dem Mac anzeigen und protokollieren, zusammen mit LuLu als Firewall.

Version 0.1.0 · macOS 15 oder neuer · Apple Silicon · [MIT-Lizenz](LICENSE)

[**Neueste Version laden**](https://github.com/Dub76/netzwerkmonitor/releases/latest)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/map-dark.png">
  <img src="docs/images/map-light.png" width="820" alt="Fenster mit einer Weltkarte aus Punkten, Balken für gesendete und empfangene Daten je Land und einer Länderleiste">
</picture>

</div>

## Funktionen

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/panel-dark.png">
  <img src="docs/images/panel-light.png" width="250" align="right" alt="Panel der Menüleiste mit Datenraten, Verlauf und zuletzt aktiven Apps">
</picture>

- **Menüleiste:** aktuelle Sende- und Empfangsrate mit kleinem Diagramm
- **Panel:** Verlauf über 5 Minuten, zuletzt aktive und zuletzt blockierte Apps
- **Aktiv:** alle offenen Verbindungen mit App, Gegenstelle, Port und Datenmenge
- **Protokoll:** 30 Tage Verlauf mit Suche und CSV-Export
- **Blockiert:** was LuLu blockiert hat, auch während die App beendet war (bis zu 7 Tage)
- **Karte:** offene Verbindungen nach Ländern, ohne Abfrage im Internet
- **Farben:** Vorgaben oder eigene Farben für Menüleiste und Panel

Das Protokoll bleibt auf dem Mac. Root-Rechte braucht die App nicht.

### Aufgabenteilung

| Aufgabe | Werkzeug |
|---|---|
| Anzeigen, protokollieren, suchen, exportieren | Netzwerkmonitor |
| Ausgehende Verbindungen blockieren und freigeben | [LuLu](https://github.com/objective-see/LuLu) |
| Eingehende Verbindungen blockieren | macOS-Firewall |

<br clear="right">

## Installieren

1. DMG aus dem [neuesten Release](https://github.com/Dub76/netzwerkmonitor/releases/latest) laden und die App in den Ordner „Programme“ ziehen.
2. App öffnen, sie erscheint in der Menüleiste. Sie ist nicht von Apple notarisiert, deshalb blockiert macOS den ersten Start. Freigeben: Systemeinstellungen → Datenschutz & Sicherheit → „Trotzdem öffnen“.
3. Zum Blockieren zusätzlich [LuLu](https://github.com/objective-see/LuLu) installieren.

### Selbst bauen

Voraussetzung ist Xcode 26 oder neuer. `./build.sh` baut die App, installiert sie nach `~/Applications` und startet sie.

## Entwicklung

| Zweck | Befehl |
|---|---|
| Tests | `swift test` |
| DMG für ein Release nach `dist` | `./build.sh --dmg` |
| Tests mit echtem Netzwerk | `LIVE=1 swift test` |
| Bilder der Oberfläche mit Beispieldaten | `MONITOR_SNAPSHOT=<Ordner> dist/Netzwerkmonitor.app/Contents/MacOS/Netzwerkmonitor` |
| Vorschau aller Icon-Varianten | `tools/icon_review.sh` |
| Kartendaten aktualisieren | `tools/make_map.py` |

Das Icon liegt in `Icon/AppIcon.icon` (Icon Composer), `build.sh` kompiliert es. `Map/` enthält die Länderumrisse und die Zuordnung von IP-Adressen zu Ländern. Technik, Messwerte und bekannte Grenzen stehen in [PLAN.md](PLAN.md).

## Lizenz und Daten

Der Code steht unter der [MIT-Lizenz](LICENSE).

- `Map/countries.bin` ist abgeleitet aus [IP to Country Lite von DB-IP.com](https://db-ip.com) (Stand Dezember 2026, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)).
- `Map/world.json` stammt aus [Natural Earth](https://www.naturalearthdata.com) (gemeinfrei).

Inoffizielles Projekt, keine Verbindung zu LuLu oder Little Snitch.
