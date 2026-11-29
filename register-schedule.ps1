# register-schedule.ps1 - registers a Windows Task Scheduler job that runs refresh.ps1 automatically.
# Run once from the dashboard folder (no admin rights needed):
#     powershell -ExecutionPolicy Bypass -File .\register-schedule.ps1
# Re-run it if you move the folder. Remove with:  Unregister-ScheduledTask -TaskName 'AU Macro Dashboard Refresh'
#
# Timing: the ABS releases at 11:30 am Canberra time and RBA tables update during the Sydney business day,
# so two runs a day (06:00 and 20:00 local time) pick up a new release within hours wherever you are.
param(
  [string]$TaskName = 'AU Macro Dashboard Refresh',
  [string[]]$Times = @('06:00', '20:00')
)
$script = Join-Path $PSScriptRoot 'refresh.ps1'
if (-not (Test-Path $script)) { throw "refresh.ps1 not found next to this script" }

$action   = New-ScheduledTaskAction -Execute 'powershell.exe' `
              -Argument "-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$script`" -TriggeredBy scheduler" `
              -WorkingDirectory $PSScriptRoot
$triggers = foreach ($t in $Times) { New-ScheduledTaskTrigger -Daily -At $t }
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
              -ExecutionTimeLimit (New-TimeSpan -Minutes 15) -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 10)

Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $triggers -Settings $settings `
  -Description 'Fetches ABS and RBA data and rebuilds the Australia macro dashboard data files.' -Force | Out-Null

Get-ScheduledTask -TaskName $TaskName | Get-ScheduledTaskInfo | Select-Object TaskName, NextRunTime, LastRunTime, LastTaskResult | Format-List
Write-Host "Registered '$TaskName' to run daily at $($Times -join ' and '). 'StartWhenAvailable' runs a missed refresh when the PC next wakes."
