# puzzle-generator

Erzeugt jede Nacht neue Rätselkarten für ein Kisten-Schiebe-Rätsel. Jede Karte wird
per Breitensuche mit den echten Regeln gelöst; nur lösbare, ausreichend knifflige
Karten werden behalten. Ergebnisse landen in `results/`.

- Aufträge: `jobs.json` (ein Eintrag = ein Rechner, darauf ein Helfer je Kern)
- Ablauf: `.github/workflows/nightly.yml` (täglich, oder von Hand über „Run workflow“)
