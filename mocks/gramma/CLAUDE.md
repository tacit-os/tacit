@AGENTS.md

# Arbeitsregeln für gràmma

- Direkt in den Dateien arbeiten. Nie committen oder pushen.
- Nach jeder Änderung die betroffenen Checks aus AGENTS.md laufen lassen. Kein Test darf failen.
- Tests nur nach Rückfrage ändern oder löschen: vorher kurz zusammenfassen, was geändert/gelöscht werden muss und warum.
- Antworten auf Deutsch, direkt und knapp. Code, Kommentare und UI-Texte auf Englisch (britisch), wie im Repo.
- Ziel: ein natives Mailprogramm für TacitOS, das sich nahtlos ins OS einbettet und mehr Freude macht als Gmail oder Apple Mail.

## Wo was steht

- Designregeln des OS: `../../CONTRIBUTING.md` (Design rules), `../../AGENTS.md` (Code- und Shell-Regeln)
- Kit: `../../../tacit-kit` — App-Regeln in `docs/agents.md`, Tokens in `generated/tables.md`, Spezifikation jeder Komponente im ersten Kommentar von `qml/Tacit/Kit/<Part>.qml`
- Design-Guide: https://design.tacitos.co (vor allem Principles, Writing, Asking, Motion)
- Architektur: `ARCHITECTURE.md`, `frontend/FRONTEND.md`, `backend/README.md`, `backend/API.md`, `tests/QUERY_TEST_COVERAGE.md`
- Mac-Entwicklung: `frontend/mac-preview/run.sh` baut grammad und die Vorschau und startet beides

## Kernregeln aus Kit und Design-Guide (Kurzfassung)

- Dark only. Farben, Größen, Radien, Motion nur aus `Kit.tokens`; nie Farbwerte von Hand. Text wird über Ink (`inkMain/Sec/Meta/Faint`) leiser, nie über Opacity.
- Accent markiert Ort, sichere Hauptaktion, Fokus; nie Text. Riskantes mit `risk` + Warnsymbol, zuletzt.
- Keine Dialoge: Umkehrbares sofort tun und Undo in einer `Notice` anbieten; Unumkehrbares bestätigt sich selbst (`confirm` auf Slab/WordAction).
- Aktionen sind Wörter, Symbole für Arten und Orte. Sentence case, keine Ausrufezeichen, kein „OK“, jede Tatsache nur einmal.
- Nichts öffnet sich unter einem vorbeiziehenden Zeiger. Große Dinge landen und stehen (arrive 300 ms, leave 200 ms); Tastaturauswahl springt.
- Jede Zeigeraktion hat eine Taste; Fokusring erst nach Tastendruck. Motion über `Kit.ms(...)`, damit reduced motion greift.

## Stand und offene Punkte (2026-12-05)

- Checks: node 15/15, QML 436/436 grün. `test_proxyProgressCountsOriginRequestsOnly` scheitert unter Last gelegentlich (flaky; einzeln grün).
- Erledigt seit dem Onboarding: README, `backend/API.md` und Go-Version stimmen; `client_secret_*.json` und `backend/.env` sind gitignored.
- Später, Später senden und Erinnerungen sind seit 2026-12-05 entfernt: Erinnerungen gehören in einen Kalender- oder To-do-Dienst (oder zum Agenten), der auf eine Mail oder einen Entwurf verweist und per Klick dorthin springt. Die Konzepte liegen in `tests/council/later/`. Datenbankschritt 10 entfernt ihre Tabellen.
- Der Tag-und-Uhrzeit-Wähler und `frontend/kit-pending/` sind seit 2026-12-16 entfernt. Die Datums- und Zeitfelder liegen im Kit auf dem Branch `gramma-pending`. Notices stehen unter der zuletzt benutzten Spalte.
- Design-Council: `tests/council/` (README dort). Offen fürs Kit: deaktivierter Slab, Slab-Höhe neben Feldern, Risk- vs. Accent-Ton.
- Übersetzungen: `frontend/i18n/gramma_{de,hi,id}.ts` von Hand gepflegt; neue `qsTr`-Texte in alle drei eintragen. Nach Änderungen die Vorschau neu bauen (`frontend/mac-preview/run.sh`), sonst zeigt sie alte Texte.
- Testdaten: das Fixture `frontend/tests/fixtures/mailbox.js` hat feste englische Tagesnamen („Monday“, „Yesterday“); echte Mails gehen über `threadDay` und sind übersetzt.
- Der Slab-Stil (gefüllte Hauptaktion) ist ins Kit gewandert: Branch `gramma-pending` in `tacit-kit` (nicht committet). Die Mac-Vorschau braucht diesen Branch; `frontend/kit-style/` ist gelöscht.
- Anhänge über `QtQuick.Dialogs.FileDialog`: auf Tacit soll die Auswahl über das Portal in Tacits eigenem Files (Pinax) landen.
- Die nächsten Aufgaben gibt Lorenz vor.
