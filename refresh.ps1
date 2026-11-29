<#
  refresh.ps1 - Australia macro dashboard data refresh
  ----------------------------------------------------
  Pulls every series directly from its primary source (ABS Data API, RBA statistical
  tables), applies the documented transformations, and writes:
      data/data.json   machine-readable output
      data/data.js     same data wrapped for index.html (works from file://)
      data/raw/*.csv   the raw source responses from this run (audit trail)
      logs/refresh.log one line per series per run + a run summary
  If a source fails, that series keeps its previous values and is flagged "stale";
  the "last successful refresh" time only advances when every series succeeds.

  Runs on Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux/macOS, e.g. GitHub Actions).
#>
param(
  [string]$Root = $PSScriptRoot,
  [string]$SampleStart = '2015-01-01',
  [string]$TriggeredBy = 'manual'   # 'scheduler' when run by Task Scheduler, 'github-actions' in CI
)

$ErrorActionPreference = 'Stop'
[Threading.Thread]::CurrentThread.CurrentCulture = [Globalization.CultureInfo]::InvariantCulture
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch {}
$Inv = [Globalization.CultureInfo]::InvariantCulture

$DataDir = Join-Path $Root 'data'
$RawDir  = Join-Path $DataDir 'raw'
$LogDir  = Join-Path $Root 'logs'
foreach ($d in @($DataDir, $RawDir, $LogDir)) { if (-not (Test-Path $d)) { New-Item -ItemType Directory -Path $d | Out-Null } }
$LogFile  = Join-Path $LogDir 'refresh.log'
$JsonFile = Join-Path $DataDir 'data.json'
$JsFile   = Join-Path $DataDir 'data.js'

$RunStart = Get-Date
$RunId = $RunStart.ToUniversalTime().ToString('yyyyMMddTHHmmssZ')
function Write-Log([string]$msg) {
  $line = '{0}  [{1}]  {2}' -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss zzz'), $RunId, $msg
  Add-Content -Path $LogFile -Value $line -Encoding UTF8
  Write-Host $line
}

# ---------------------------------------------------------------- HTTP helpers
function Get-SourceText([string]$Url, [string]$Accept = '*/*', [string]$RawName) {
  $headers = @{ Accept = $Accept; 'User-Agent' = 'au-macro-dashboard/1.0 (PowerShell)' }
  $resp = $null
  for ($i = 1; $i -le 3; $i++) {
    try { $resp = Invoke-WebRequest -Uri $Url -Headers $headers -UseBasicParsing -TimeoutSec 120; break }
    catch { if ($i -eq 3) { throw }; Start-Sleep -Seconds (5 * $i) }
  }
  $text = [Text.Encoding]::UTF8.GetString($resp.RawContentStream.ToArray()).TrimStart([char]0xFEFF)
  if ($RawName) { Set-Content -Path (Join-Path $RawDir $RawName) -Value $text -Encoding UTF8 }
  return $text
}

# ABS period string -> plotting date (first day of the period's final month)
function Convert-AbsPeriod([string]$p) {
  if ($p -match '^(\d{4})-Q([1-4])$') { return ('{0}-{1:D2}-01' -f $matches[1], ([int]$matches[2] * 3)) }
  if ($p -match '^(\d{4})-(\d{2})$')   { return ('{0}-{1}-01' -f $matches[1], $matches[2]) }
  throw "Unrecognised ABS period '$p'"
}

# ABS Data API (SDMX 2.1, CSV). Returns sorted @{ period; date; value }.
function Get-AbsSeries([string]$Flow, [string]$Key, [string]$StartPeriod, [string]$RawName) {
  $url = "https://data.api.abs.gov.au/rest/data/$Flow/$Key" + "?startPeriod=$StartPeriod"
  $csv = Get-SourceText -Url $url -Accept 'application/vnd.sdmx.data+csv' -RawName $RawName | ConvertFrom-Csv
  $pts = foreach ($r in $csv) {
    if ([string]::IsNullOrWhiteSpace($r.OBS_VALUE)) { continue }
    [pscustomobject]@{ period = $r.TIME_PERIOD; date = (Convert-AbsPeriod $r.TIME_PERIOD); value = [double]::Parse($r.OBS_VALUE, $Inv) }
  }
  $pts = @($pts | Sort-Object date)
  if ($pts.Count -eq 0) { throw "ABS returned no observations for $Flow/$Key" }
  return @{ url = $url; points = $pts; publication = $null }
}

# RBA statistical table CSV. Finds the column by Series ID.
function Get-RbaSeries([string]$Table, [string]$SeriesId, [string]$From, [string]$RawName) {
  $url = "https://www.rba.gov.au/statistics/tables/csv/$Table-data.csv"
  $lines = (Get-SourceText -Url $url -RawName $RawName) -split "`r?`n"
  $idRow = $lines | Where-Object { $_ -like 'Series ID,*' } | Select-Object -First 1
  if (-not $idRow) { throw "No 'Series ID' row in RBA table $Table" }
  $col = [array]::IndexOf(($idRow -split ','), $SeriesId)
  if ($col -lt 1) { throw "Series $SeriesId not found in RBA table $Table" }
  $pubRow = $lines | Where-Object { $_ -like 'Publication date,*' } | Select-Object -First 1
  $pub = if ($pubRow) { ($pubRow -split ',')[$col] } else { $null }
  $fromDate = [datetime]::ParseExact($From, 'yyyy-MM-dd', $Inv)
  $fmts = [string[]]@('dd/MM/yyyy', 'dd-MMM-yyyy', 'd/MM/yyyy', 'd-MMM-yyyy')
  $pts = foreach ($ln in $lines) {
    if ($ln -notmatch '^\d') { continue }
    $f = $ln -split ','
    if ($f.Count -le $col -or [string]::IsNullOrWhiteSpace($f[$col])) { continue }
    $dt = [datetime]::ParseExact($f[0].Trim(), $fmts, $Inv, [Globalization.DateTimeStyles]::None)
    if ($dt -lt $fromDate) { continue }
    [pscustomobject]@{ period = $dt.ToString('yyyy-MM-dd'); date = $dt.ToString('yyyy-MM-dd'); value = [double]::Parse($f[$col], $Inv) }
  }
  $pts = @($pts | Sort-Object date)
  if ($pts.Count -eq 0) { throw "RBA table $Table returned no observations for $SeriesId" }
  return @{ url = $url; points = $pts; publication = $pub }
}

# Percentage change over $lag periods (e.g. lag 4 on quarterly = year-ended growth)
function Get-PctChange($pts, [int]$lag) {
  $out = for ($i = $lag; $i -lt $pts.Count; $i++) {
    [pscustomobject]@{ period = $pts[$i].period; date = $pts[$i].date; value = [math]::Round(100 * ($pts[$i].value / $pts[$i - $lag].value - 1), 2) }
  }
  return @($out)
}
function Select-From($pts, [string]$from) { @($pts | Where-Object { $_.date -ge $from }) }

# ---------------------------------------------------------------- indicator definitions
$absStart = ([datetime]::ParseExact($SampleStart, 'yyyy-MM-dd', $Inv)).AddYears(-2).ToString('yyyy')

$Indicators = @(
  @{
    id = 'gdp'; title = 'Real GDP growth'
    units = 'Per cent change'; frequency = 'Quarterly'; adjustment = 'Seasonally adjusted, chain volume measures'
    source = 'Australian Bureau of Statistics, Australian National Accounts: National Income, Expenditure and Product (cat. 5206.0)'
    sourcePage = 'https://www.abs.gov.au/statistics/economy/national-accounts/australian-national-accounts-national-income-expenditure-and-product/latest-release'
    seriesKey = 'ABS Data API: ANA_AGG 1.0.0, key M1.GPM.20.AUS.Q (GDP, chain volume, $m, SA)'
    transformation = 'Computed from the chain volume level: year-ended growth = level(t) / level(t-4) - 1; quarterly growth = level(t) / level(t-1) - 1. ABS publishes these rates too; ours may differ by rounding.'
    quotation = $null; reference = @{ type = 'zero' }
    fetch = {
      $s = Get-AbsSeries 'ABS,ANA_AGG,1.0.0' 'M1.GPM.20.AUS.Q' "$absStart-Q1" 'abs_gdp.csv'
      @{ url = $s.url; publication = $null; levelLatest = $s.points[-1]
         series = @(
           @{ name = 'Year-ended'; kind = 'line'; points = (Select-From (Get-PctChange $s.points 4) $SampleStart) },
           @{ name = 'Quarter-on-quarter'; kind = 'bar'; points = (Select-From (Get-PctChange $s.points 1) $SampleStart) }) }
    }
  },
  @{
    id = 'cpi'; title = 'Headline CPI inflation'
    units = 'Per cent, year-ended'; frequency = 'Quarterly to Sep qtr 2025; monthly from Apr 2025'; adjustment = 'Original (not seasonally adjusted)'
    source = 'Australian Bureau of Statistics, Consumer Price Index, Australia (cat. 6401.0)'
    sourcePage = 'https://www.abs.gov.au/statistics/economy/price-indexes-and-inflation/consumer-price-index-australia/latest-release'
    seriesKey = 'ABS Data API: CPI 1.1.0 key 3.10001.10.50.Q (quarterly, 8 capitals) and CPI 2.0.0 key 3.10001.10.50.M (complete monthly CPI, Australia)'
    transformation = 'None - year-ended % change as published by the ABS. The ABS replaced the quarterly CPI with a complete monthly CPI from late 2025, so the two series are shown separately where they overlap. Shaded band = RBA 2-3% target.'
    quotation = $null; reference = @{ type = 'band'; lo = 2; hi = 3; label = 'RBA target 2-3%' }
    fetch = {
      $q = Get-AbsSeries 'ABS,CPI,1.1.0' '3.10001.10.50.Q' "$absStart-Q1" 'abs_cpi_quarterly.csv'
      $m = Get-AbsSeries 'ABS,CPI,2.0.0' '3.10001.10.50.M' "$absStart-01" 'abs_cpi_monthly.csv'
      @{ url = "$($q.url) ; $($m.url)"; publication = $null
         series = @(
           @{ name = 'Quarterly CPI'; kind = 'line'; points = (Select-From $q.points $SampleStart) },
           @{ name = 'Monthly CPI'; kind = 'line'; points = (Select-From $m.points $SampleStart) }) }
    }
  },
  @{
    id = 'unemp'; title = 'Unemployment rate'
    units = 'Per cent of labour force'; frequency = 'Monthly'; adjustment = 'Seasonally adjusted'
    source = 'Australian Bureau of Statistics, Labour Force, Australia (cat. 6202.0)'
    sourcePage = 'https://www.abs.gov.au/statistics/labour/employment-and-unemployment/labour-force-australia/latest-release'
    seriesKey = 'ABS Data API: LF 1.0.0, key M13.3.1599.20.AUS.M (persons, 15+)'
    transformation = 'None (rounded to 1 decimal for display; ABS headline figures are rounded the same way).'
    quotation = $null; reference = $null
    fetch = {
      $s = Get-AbsSeries 'ABS,LF,1.0.0' 'M13.3.1599.20.AUS.M' "$absStart-01" 'abs_unemployment.csv'
      @{ url = $s.url; publication = $null; series = @(@{ name = 'Unemployment rate'; kind = 'line'; points = (Select-From $s.points $SampleStart) }) }
    }
  },
  @{
    id = 'wpi'; title = 'Wage Price Index growth'
    units = 'Per cent, year-ended'; frequency = 'Quarterly'; adjustment = 'Seasonally adjusted'
    source = 'Australian Bureau of Statistics, Wage Price Index, Australia (cat. 6345.0)'
    sourcePage = 'https://www.abs.gov.au/statistics/economy/price-indexes-and-inflation/wage-price-index-australia/latest-release'
    seriesKey = 'ABS Data API: WPI 1.2.0, key 3.THRPEB.7.TOT.20.AUS.Q (total hourly rates of pay excl. bonuses, private and public, all industries)'
    transformation = 'None - year-ended % change as published by the ABS.'
    quotation = $null; reference = $null
    fetch = {
      $s = Get-AbsSeries 'ABS,WPI,1.2.0' '3.THRPEB.7.TOT.20.AUS.Q' "$absStart-Q1" 'abs_wpi.csv'
      @{ url = $s.url; publication = $null; series = @(@{ name = 'WPI, year-ended'; kind = 'line'; points = (Select-From $s.points $SampleStart) }) }
    }
  },
  @{
    id = 'cash'; title = 'RBA cash rate target'
    units = 'Per cent per annum'; frequency = 'Daily (business days)'; adjustment = 'Not applicable'
    source = 'Reserve Bank of Australia, Statistical Table F1 Interest Rates and Yields - Money Market - Daily'
    sourcePage = 'https://www.rba.gov.au/statistics/cash-rate/'
    seriesKey = 'RBA F1, series FIRMMCRTD'
    transformation = 'None. Daily target, drawn as a step line; a decision takes effect the day after the announcement.'
    quotation = $null; reference = $null
    fetch = {
      $s = Get-RbaSeries 'f1' 'FIRMMCRTD' $SampleStart 'rba_f1.csv'
      @{ url = $s.url; publication = $s.publication; series = @(@{ name = 'Cash rate target'; kind = 'step'; points = $s.points }) }
    }
  },
  @{
    id = 'bond10'; title = '10-year government bond yield'
    units = 'Per cent per annum'; frequency = 'Daily (business days)'; adjustment = 'Not applicable'
    source = 'Reserve Bank of Australia, Statistical Table F2 Capital Market Yields - Government Bonds - Daily'
    sourcePage = 'https://www.rba.gov.au/statistics/tables/#interest-rates'
    seriesKey = 'RBA F2, series FCMYGBAG10D'
    transformation = 'None.'
    quotation = $null; reference = $null
    fetch = {
      $s = Get-RbaSeries 'f2' 'FCMYGBAG10D' $SampleStart 'rba_f2.csv'
      @{ url = $s.url; publication = $s.publication; series = @(@{ name = '10-year yield'; kind = 'line'; points = $s.points }) }
    }
  },
  @{
    id = 'audusd'; title = 'Australian dollar vs US dollar'
    units = 'US dollars per A$1'; frequency = 'Monthly (end of month); daily since the latest month-end'; adjustment = 'Not applicable'
    source = 'Reserve Bank of Australia, Statistical Tables F11 (monthly) and F11.1 (daily) Exchange Rates'
    sourcePage = 'https://www.rba.gov.au/statistics/frequency/exchange-rates.html'
    seriesKey = 'RBA F11 and F11.1, series FXRUSD'
    transformation = 'None. Daily observations are appended only after the last month-end observation.'
    quotation = 'Quoted as US$ per A$1 (A$1 = USD x). A rise means the Australian dollar has appreciated. RBA rates are observed at 4 pm Sydney time.'
    reference = $null
    fetch = {
      $m = Get-RbaSeries 'f11' 'FXRUSD' $SampleStart 'rba_f11.csv'
      $d = Get-RbaSeries 'f11.1' 'FXRUSD' $SampleStart 'rba_f11.1.csv'
      $lastM = $m.points[-1].date
      $tail = @($d.points | Where-Object { $_.date -gt $lastM })
      @{ url = "$($m.url) ; $($d.url)"; publication = $d.publication
         series = @(
           @{ name = 'Month-end'; kind = 'line'; points = $m.points },
           @{ name = 'Daily, since latest month-end'; kind = 'line'; points = $tail }) }
    }
  }
)

# ---------------------------------------------------------------- run
$previous = $null
if (Test-Path $JsonFile) { try { $previous = Get-Content $JsonFile -Raw -Encoding UTF8 | ConvertFrom-Json } catch { $previous = $null } }

Write-Log "Refresh started (sample from $SampleStart, triggered by: $TriggeredBy)"
$okCount = 0; $failCount = 0
$out = foreach ($ind in $Indicators) {
  $meta = [ordered]@{}
  foreach ($k in @('id','title','units','frequency','adjustment','source','sourcePage','seriesKey','transformation','quotation','reference')) { $meta[$k] = $ind[$k] }
  try {
    $r = & $ind.fetch
    $series = foreach ($s in $r.series) {
      [ordered]@{ name = $s.name; kind = $s.kind; points = @($s.points | ForEach-Object { , @($_.date, $_.period, $_.value) }) }
    }
    # headline = latest observation across this indicator's series (first series wins ties)
    $latest = $null
    foreach ($s in $r.series) { if ($s.points.Count -gt 0 -and ($null -eq $latest -or $s.points[-1].date -gt $latest.date)) { $latest = $s.points[-1]; $latestName = $s.name } }
    $meta['dataUrl'] = $r.url
    $meta['rbaPublicationDate'] = $r.publication
    $meta['latest'] = [ordered]@{ series = $latestName; period = $latest.period; date = $latest.date; value = $latest.value }
    $meta['series'] = @($series)
    $meta['status'] = 'ok'
    $meta['lastSuccessUtc'] = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    $meta['error'] = $null
    $n = ($r.series | ForEach-Object { $_.points.Count } | Measure-Object -Sum).Sum
    Write-Log ("OK    {0,-7} latest {1} = {2} ({3})  obs={4}" -f $ind.id, $latest.period, $latest.value, $latestName, $n)
    $okCount++
  } catch {
    $failCount++
    $msg = $_.Exception.Message
    Write-Log ("FAIL  {0,-7} {1}" -f $ind.id, $msg)
    $prev = if ($previous) { $previous.indicators | Where-Object { $_.id -eq $ind.id } } else { $null }
    if ($prev) {
      foreach ($k in @('dataUrl','rbaPublicationDate','latest','series','lastSuccessUtc')) { $meta[$k] = $prev.$k }
      $meta['status'] = 'stale'
    } else { $meta['series'] = @(); $meta['latest'] = $null; $meta['status'] = 'missing'; $meta['lastSuccessUtc'] = $null }
    $meta['error'] = $msg
  }
  [pscustomobject]$meta
}

$nowUtc = (Get-Date).ToUniversalTime()
$allOk = ($failCount -eq 0)
$lastSuccess = if ($allOk) { $nowUtc.ToString('yyyy-MM-ddTHH:mm:ssZ') } elseif ($previous) { $previous.lastSuccessfulRefreshUtc } else { $null }

$doc = [ordered]@{
  title = 'Australia: is inflation returning to target without a hard landing?'
  lastRefreshAttemptUtc = $nowUtc.ToString('yyyy-MM-ddTHH:mm:ssZ')
  lastSuccessfulRefreshUtc = $lastSuccess
  refreshStatus = if ($allOk) { 'success' } else { "partial: $failCount of $($Indicators.Count) series failed" }
  runId = $RunId
  triggeredBy = $TriggeredBy
  sampleStart = $SampleStart
  indicators = @($out)
}
$json = $doc | ConvertTo-Json -Depth 12 -Compress
Set-Content -Path $JsonFile -Value $json -Encoding UTF8
Set-Content -Path $JsFile -Value ("window.DASHBOARD_DATA = " + $json + ";") -Encoding UTF8

$secs = [math]::Round(((Get-Date) - $RunStart).TotalSeconds, 1)
Write-Log ("Refresh finished: {0} ok, {1} failed, {2}s. Status: {3}" -f $okCount, $failCount, $secs, $doc.refreshStatus)
if (-not $allOk) { exit 1 }
