# Netzwerkmonitor

macOS-Netzwerkmonitor als Ersatz für Little Snitch: Verkehr anzeigen, protokollieren, Verbindungen blockieren und freigeben.

Bauen, nach `~/Applications` installieren und starten: `./build.sh`. Bilder der Oberfläche mit Beispieldaten: `MONITOR_SNAPSHOT=<Ordner> dist/Netzwerkmonitor.app/Contents/MacOS/Netzwerkmonitor`.

Icon: `Icon/AppIcon.icon` (Icon Composer), `build.sh` kompiliert es. Vorschau aller Varianten: `tools/icon_review.sh`.

Status: Version 0.1.0. Tests: `swift test`, mit echtem Netzwerk `LIVE=1 swift test`. Siehe [PLAN.md](PLAN.md).

Lizenz: [MIT](LICENSE). Inoffizielles Projekt, keine Verbindung zu LuLu oder Little Snitch.
