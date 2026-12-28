# Plan: LuLu plus eigener Monitor

Schritte 1 bis 3 sind erledigt.

## Aufgabenteilung

| Aufgabe | Werkzeug |
|---|---|
| Ausgehend pro App blockieren, freigeben, nachfragen | LuLu |
| Eingehend blockieren | macOS-Firewall |
| Anzeigen, protokollieren, suchen, exportieren | eigene App |

Die eigene App ändert keine LuLu-Regeln. Ein Knopf öffnet LuLu.

## Technik

- Swift-Paket: `MonitorCore` (Logik, testbar) und `Netzwerkmonitor` (SwiftUI, Menüleiste plus Fenster). Keine Fremdpakete.
- Verbindungen: ein dauerhaft laufender Prozess `nettop -L 0 -s 2 -x -n`, gestartet über `/usr/bin/script`. Kein Root nötig.
  - `script` stellt ein Terminal bereit. Durch eine Pipe kommt die Ausgabe in 16-KB-Blöcken und viele Sekunden zu spät. Außerdem endet `nettop` so mit der App; allein liefe er nach einem Absturz mit rund 130 % CPU weiter.
  - stdin muss eine offene Pipe sein. Gemessen über 6 s: 0,15 s CPU mit offener Pipe, 7,8 s mit `/dev/null`.
  - Prozessnamen sind abgeschnitten (`AirPlay Receive.1345`). PID nach dem letzten Punkt lesen, vollen Pfad über `proc_pidpath` holen.
- Blockierungen: `log stream --style ndjson --predicate 'subsystem == "com.objective-see.lulu" AND eventMessage BEGINSWITH "blocked"'`.
  - Auch über `/usr/bin/script` gestartet, damit der Prozess mit der App endet.
  - Format laut LuLu-Quellcode: `blocked <Pfad> -> <Ziel> (rule: <Regel>)`.
- Eingehend oder ausgehend: `nettop` nennt keine Richtung. Eingehend, wenn der lokale Port zu einem Socket im Zustand `Listen` gehört.
- Speicher: SQLite (`libsqlite3` aus macOS) in `~/Library/Application Support/Netzwerkmonitor/`, nur für den Benutzer lesbar. Eine Zeile je Verbindung mit Beginn, Ende, App, Ziel, Port, Protokoll, Richtung, Bytes, Status. Einträge älter als 30 Tage löschen.

## Schritte

1. ✅ LuLu einrichten
   1. Den Filter einer anderen Firewall wie Little Snitch ausschalten.
   2. LuLu von GitHub laden, installieren, System Extension und Filter in macOS erlauben.
   3. Testregel: eine App blockieren, prüfen, wieder freigeben.
   - Fertig, wenn die Blockierung wirkt und im Systemlog mit dem erwarteten Format steht.
2. ✅ Kern: Parser für `nettop` und LuLu-Log, Verbindungen zusammenführen, SQLite, Unit-Tests.
   - Fertig, wenn Tests mit echten, anonymisierten Ausgaben bestehen.
3. ✅ Oberfläche: Live-Liste, Protokoll mit Suche und Filter, CSV-Export, Durchsatz in der Menüleiste, Panel mit 5-Minuten-Verlauf nach dem Vorbild von Little Snitch.
   - Gemessen: App ohne `nettop` 0,6 % eines Kerns nur mit Menüleiste, 3,8 % mit offenem Fenster. `nettop` braucht zusätzlich rund 1 %.
   - Fertig, wenn Hell- und Dunkel-Ansicht geprüft sind und die CPU-Last im Leerlauf unter 5 % eines Kerns liegt.
4. Umstieg: eine Woche parallel zum Alltag nutzen, danach über die alte Firewall und die macOS-Firewall entscheiden.

## Bekannte Grenzen

- Karte: Das Land ist eine Schätzung nach DB-IP Lite. Große Anbieter nutzen eine Adresse oft in mehreren Ländern. Die Daten altern, neue erzeugt `tools/make_map.py`.
- Karte: Die Linien beginnen in dem Land, das in den Systemeinstellungen als Region steht, nicht am echten Standort.
- Verbindungen, die zwischen zwei Abfragen beginnen und enden, können fehlen.
- Ziele erscheinen als IP-Adresse. Den Domainnamen wie bei Little Snitch gibt es nicht; Reverse-DNS liefert oft nur den CDN-Namen.
- Das Protokoll läuft nur, solange die App läuft.
- UDP-Sockets ohne feste Gegenstelle (z. B. DNS über `mDNSResponder`, mDNS) stehen nicht im Protokoll, weil `nettop` dafür kein Ziel nennt.
- Blockierungen, die LuLu meldet, während die App nicht läuft, trägt sie beim nächsten Start nach, höchstens für 7 Tage.
- `nettop` und das LuLu-Logformat sind keine stabilen Schnittstellen und können sich mit Updates ändern.

## Nicht enthalten

Eigene Regelverwaltung, Sperrlisten (kann LuLu selbst).
