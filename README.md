# Netzwerkmonitor

macOS-Netzwerkmonitor als Ersatz für Little Snitch: Verkehr anzeigen, protokollieren, Verbindungen blockieren und freigeben.

Bauen, nach `~/Applications` installieren und starten: `./build.sh`. Bilder der Oberfläche mit Beispieldaten: `MONITOR_SNAPSHOT=<Ordner> dist/Netzwerkmonitor.app/Contents/MacOS/Netzwerkmonitor`.

Icon: `Icon/AppIcon.icon` (Icon Composer), `build.sh` kompiliert es. Vorschau aller Varianten: `tools/icon_review.sh`.

Karte: `Map/` enthält Länderumrisse und die Zuordnung von IP-Adressen zu Ländern, die App fragt dafür nichts im Internet ab. Aktualisieren: `tools/make_map.py`.

Status: Version 0.1.0. Tests: `swift test`, mit echtem Netzwerk `LIVE=1 swift test`. Siehe [PLAN.md](PLAN.md).

Lizenz: [MIT](LICENSE). `Map/countries.bin` ist abgeleitet aus [IP to Country Lite von DB-IP.com](https://db-ip.com) (Stand Dezember 2026, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)), `Map/world.json` aus [Natural Earth](https://www.naturalearthdata.com) (gemeinfrei). Inoffizielles Projekt, keine Verbindung zu LuLu oder Little Snitch.
