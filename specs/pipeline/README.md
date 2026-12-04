# Development pipeline (esteira)

Each cycle runs these stages; every stage leaves a file in `specs/pipeline/<date>/`.

| Stage | Role | Output |
|---|---|---|
| 1 Leadership | Sets the goal, constraints and gates; decides go/no-go between stages | `00-charter.md`, `99-decision-log.md` |
| 2 Prospecting | Finds improvements and features (gaps against other editors, UX audit, risk audit) | `01-prospecting-*.md` |
| 3 Analysis | Scores and picks items (value, effort, risk), writes acceptance criteria | `02-analysis.md` |
| 4 Development | One agent per picked item; code + unit tests, warnings-as-errors | commits + `03-dev-*.md` |
| 5 QA | Reviews the diff, runs unit and UI tests, adds missing tests, files defects | `04-qa.md` |
| 6 Publishing | Docs, local unsigned IPA, release, notes | release + `05-release.md` |

Gates: a stage starts only when the previous one's file exists; QA failures go back to development.
