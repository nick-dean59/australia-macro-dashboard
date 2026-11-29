# Prompt used to produce the dashboard

**Tool:** Claude Code (Claude desktop app, Code tab), model Claude Opus 5.5.

**Initial prompt** (the assignment brief, pasted in full with the country choice):

> I am choosing Australia for this project, please see the instructions below:
>
> Use ChatGPT Codex, Claude Code, or another AI coding agent to build a dashboard that helps answer your question and updates automatically as new data become available.
>
> 1. Select and present your data — Choose 4–8 relevant indicators that will help you visualize the country's performance. Use reliable primary sources, such as central banks, national statistical agencies, or international organizations. Avoid secondary sources such as social media. For each chart, report the units, data frequency, source, and latest observation date. Specify exchange rate quotation conventions and explain any transformations, such as growth rates or rebasing an index. Choose a sample period that provides enough context to interpret recent developments.
>
> 2. Automate and verify the refresh — Configure the dashboard to retrieve data and update its charts on a regular schedule. Display the date and time of the last successful refresh separately from the latest observation date. Check at least one observation from each series against its original source. Demonstrate a successful refresh using a screenshot or log. A successful refresh need not produce different values if the source has released no new data.
>
> 3. Submit your work — Submit: your dashboard; your prompt; evidence of verification.

## What the agent did with it

The prompt did not state a question, so the agent framed the dashboard around one: **"Is Australian inflation returning to the RBA's 2–3% target without a hard landing?"** It then:

1. Chose seven indicators with primary sources only. GDP, CPI, unemployment and the Wage Price Index come from the ABS Data API. The cash rate, 10-year bond yield and AUD/USD come from RBA statistical tables. The sample starts in 2015 so the pre-COVID period, the 2022 inflation peak and the current re-acceleration are all in view.
2. Wrote `refresh.ps1` in PowerShell, because the machine had no Python or Node, so the refresh needs nothing installed. It also writes a log and saves the raw source files.
3. Wrote `index.html`, a self-contained page with no external libraries. It shows the last successful refresh separately from each series' latest observation, along with units, frequency, source, series ID, transformation and the exchange-rate quotation convention.
4. Checked each series against the agencies' release pages. This found the cash-rate problem described in VERIFICATION.md (a monthly table lagging the 4 Nov rate rise), which was fixed by switching to the RBA's daily tables.
5. Registered a Windows Task Scheduler job (twice daily) and ran it to produce the refresh log. It also added an optional GitHub Actions workflow for hosting the dashboard in the cloud.
