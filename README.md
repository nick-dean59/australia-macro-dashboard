# Australia macro dashboard

**Question:** Is Australian inflation returning to the RBA's 2–3% target without a hard landing?

**Live dashboard:** https://nick-dean59.github.io/australia-macro-dashboard/ (refreshed twice a day by GitHub Actions, see `.github/workflows/refresh.yml`)

| # | Indicator | Source (primary) | Frequency | Units / transformation |
|---|---|---|---|---|
| 1 | Real GDP growth | ABS National Accounts (ANA_AGG) | Quarterly | % change, year-ended and quarterly, computed from SA chain-volume GDP |
| 2 | Headline CPI inflation | ABS CPI (quarterly to Sep 2025; complete monthly CPI from Apr 2025) | Quarterly / Monthly | % change from a year earlier, as published |
| 3 | Unemployment rate | ABS Labour Force (LF) | Monthly | % of labour force, SA |
| 4 | Wage Price Index growth | ABS WPI | Quarterly | % change from a year earlier, SA, as published |
| 5 | Cash rate target | RBA Table F1 (FIRMMCRTD) | Daily | % per annum |
| 6 | 10-year government bond yield | RBA Table F2 (FCMYGBAG10D) | Daily | % per annum |
| 7 | AUD/USD | RBA Tables F11 / F11.1 (FXRUSD) | Month-end + recent daily | US$ per A$1 (a rise = AUD appreciation) |

Sample period: January 2015 to latest. The page has buttons to zoom to the last 5 or 2 years.

## Files

* `index.html` – the dashboard. It reads `data/data.js` and re-reads it every 15 minutes while open.
* `refresh.ps1` – fetches all series and writes `data/data.json`, `data/data.js`, `data/raw/*.csv` (raw source copies) and `logs/refresh.log`.
* `register-schedule.ps1` – registers the Windows Task Scheduler job (daily 06:00 and 20:00).
* `.github/workflows/refresh.yml` – optional: the same refresh on GitHub Actions, if you want to host the page on GitHub Pages.
* `serve.ps1` – optional local web server (http://localhost:8765/).
* `PROMPT.md`, `VERIFICATION.md`, `evidence/` – submission material.

## Run

```powershell
powershell -ExecutionPolicy Bypass -File .\refresh.ps1
```

Then open `index.html` in a browser. Some browsers block local files; if the page is blank, run `serve.ps1` and open http://localhost:8765/.

Schedule (re-run after moving the folder):

```powershell
powershell -ExecutionPolicy Bypass -File .\register-schedule.ps1
```
