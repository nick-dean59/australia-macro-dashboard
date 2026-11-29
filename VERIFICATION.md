# Evidence of verification

Checked 29 November 2026 (US Central time, UTC-6). For each series, at least one value on the dashboard was compared with the value the agency itself publishes. Where possible this was the agency's human-readable release page, which is a separate route from the API/CSV files the dashboard reads.

## 1. Data checks against original sources

| Indicator | Dashboard value | Original source checked | Published value | Result |
|---|---|---|---|---|
| Real GDP, year-ended growth | 2.14% (Jun qtr 2026) | ABS, *Australian National Accounts*, June 2026 release (published 2 Sep 2026), "Through the year, Jun 25 to Jun 26" | 2.1% | ✓ matches (the dashboard computes this from chain-volume levels; rounds to 2.1) |
| Real GDP, quarterly growth | 0.42 / 0.29 / 0.91% (Jun 26 / Mar 26 / Dec 25 qtrs) | Same ABS table, quarterly % changes | 0.4 / 0.3 / 0.9% | ✓ all three match after rounding |
| CPI, monthly year-ended | 4.9% (Oct 2026) | ABS, *Consumer Price Index, Australia*, October 2026 (published 25 Nov 2026), key statistics | 4.9% | ✓ |
| CPI, quarterly year-ended | 3.2% (Sep qtr 2025) | ABS, *CPI, Australia*, September Quarter 2025 release (published 29 Oct 2025) | 3.2% | ✓ |
| Unemployment rate (SA) | 4.865% → shown as 4.9% (Oct 2026) | ABS, *Labour Force, Australia*, October 2026 (published 19 Nov 2026) | 4.9% (Sep 2026: 4.7%, dashboard 4.742) | ✓ both months |
| Wage Price Index, year-ended (SA) | 3.5% (Sep qtr 2026) | ABS, *Wage Price Index, Australia*, September 2026 (published 18 Nov 2026) | 3.5% | ✓ |
| Wage Price Index, historical | 1.9% (Sep qtr 2016) | Same ABS release, annual movement table, Sep-16 | 1.9% | ✓ |
| RBA cash rate target | 4.85% (27 Nov 2026) | RBA *Cash Rate Target* page, table of decisions | 4.85%, effective 4 Nov 2026 (+0.25) | ✓ after fix (see below) |
| 10-year government bond yield | 4.823% (25 Nov 2026) | RBA Statistical Table F2 raw row `25-Nov-2026,4.586,4.474,4.503,4.823,2.605` (10-yr is the 4th column) | 4.823% | ✓ correct column selected |
| 10-year bond yield, consistency check | Average of the dashboard's 21 daily values in Oct 2026 = 5.265% | RBA Table F2.1 (monthly), 31-Oct-2026, 10-year column | 5.265% | ✓ daily and monthly tables agree |
| AUD/USD (US$ per A$1) | 0.6594 / 0.6644 / 0.6661 (25 / 26 / 27 Nov 2026) | RBA *Exchange Rates* page, United States dollar row | 0.6594 / 0.6644 / 0.6661 | ✓ all three days |
| AUD/USD month-end | 0.7040 (30 Oct 2026) | RBA F11 (monthly) and F11.1 (daily) both list 30-Oct-2026 | 0.7040 in both | ✓ |

### Problem the checks found, and the fix

The first version used the RBA's **monthly** table F1.1, where the latest observation was the October 2026 average (4.60%). The RBA's cash-rate page showed the Board had **raised the target to 4.85%, effective 4 November 2026**, so the dashboard was a month behind on the most important policy variable. I switched the series to the RBA's **daily** table F1 (series FIRMMCRTD). For the same reason the bond yield moved from the monthly F2.1 table to the daily F2 table. After the change the dashboard shows 4.85%, and the raw F1 rows confirm the step: `03-Nov-2026` 4.60, `04-Nov-2026` 4.85 (change +0.25).

### Notes on definitions

* **CPI series break.** The ABS made the complete monthly CPI the headline measure from the October 2025 reference month. The quarterly series (ABS Data API `CPI 1.1.0`) ends in September quarter 2025. The monthly series (`CPI 2.0.0`) starts in April 2025. The chart shows both lines rather than splicing them. The API labels the monthly region code 50 "Australia", while the release page calls the same headline figure "Weighted average of eight capital cities". The values are identical.
* **Exchange-rate convention.** The rate is quoted as US dollars per one Australian dollar (A$1 = USD x), using the RBA's 4 pm Sydney observation. A higher number means a stronger Australian dollar.

## 2. Successful automated refresh

The refresh runs as the Windows Task Scheduler job **"AU Macro Dashboard Refresh"** (created by `register-schedule.ps1`). It runs daily at 06:00 and 20:00 local time, and missed runs are made up when the PC next wakes. I started the job once through Task Scheduler (not by hand) to show it working.

Task Scheduler status after the run (`evidence/scheduled-task-status.txt`):

```
TaskName       : AU Macro Dashboard Refresh
LastRunTime    : 11/29/2026 5:16:46 PM
LastTaskResult : 0          <- 0 = success
NextRunTime    : 11/29/2026 8:00:00 PM
```

Log of that run (`logs/refresh.log`; the line says `triggered by: scheduler`):

```
2026-11-29 17:16:47 -06:00  [20261129T231647Z]  Refresh started (sample from 2015-01-01, triggered by: scheduler)
2026-11-29 17:16:48 -06:00  [20261129T231647Z]  OK    gdp     latest 2026-Q2 = 2.14 (Year-ended)  obs=92
2026-11-29 17:16:48 -06:00  [20261129T231647Z]  OK    cpi     latest 2026-10 = 4.9 (Monthly CPI)  obs=62
2026-11-29 17:16:49 -06:00  [20261129T231647Z]  OK    unemp   latest 2026-10 = 4.86483265 (Unemployment rate)  obs=142
2026-11-29 17:16:49 -06:00  [20261129T231647Z]  OK    wpi     latest 2026-Q3 = 3.5 (WPI, year-ended)  obs=47
2026-11-29 17:16:50 -06:00  [20261129T231647Z]  OK    cash    latest 2026-11-27 = 4.85 (Cash rate target)  obs=3016
2026-11-29 17:16:51 -06:00  [20261129T231647Z]  OK    bond10  latest 2026-11-25 = 4.823 (10-year yield)  obs=2997
2026-11-29 17:16:52 -06:00  [20261129T231647Z]  OK    audusd  latest 2026-11-27 = 0.6661 (Daily, since latest month-end)  obs=162
2026-11-29 17:16:52 -06:00  [20261129T231647Z]  Refresh finished: 7 ok, 0 failed, 5.2s. Status: success
```

The dashboard screenshot `evidence/dashboard-full.png` was taken after this run. Its status bar shows **Last successful refresh: Nov 29, 2026, 5:16 PM CST (2026-11-29 23:16:52 UTC)**, matching the log. That refresh time is shown separately from each chart's **latest observation** date (e.g. GDP Jun qtr 2026; cash rate 27 Nov 2026). The values did not change between runs because neither agency released new data in between, which is expected.

How failures are handled: if a source cannot be reached, that series keeps its previous values and the chart shows a "stale" warning. The log records `FAIL` and the script exits with code 1, so Task Scheduler records a failure. "Last successful refresh" does not advance until every series succeeds.
