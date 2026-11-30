# puzzle-generator

Erzeugt auf Anfrage neue Rätselkarten für ein Kisten-Schiebe-Rätsel. Jede Karte wird
per Breitensuche mit den echten Regeln gelöst; nur lösbare, ausreichend knifflige
Karten werden behalten. Ergebnisse landen in `results/`.

- Aufträge: `jobs.json` (ein Eintrag = ein Rechner, darauf ein Helfer je Kern)
- Ablauf: `.github/workflows/levelbau.yml` – startet, wenn `jobs.json` oder `run.json` hochgeladen werden (Laufzeit in `run.json`), oder von Hand über „Run workflow“
