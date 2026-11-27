$ErrorActionPreference = "Stop"

$projectRoot = Split-Path -Parent $PSScriptRoot
$watchdog = Join-Path $PSScriptRoot "background_services.ps1"
$launcher = Join-Path $PSScriptRoot "background_services.vbs"
$taskName = "INGPCE Dashboard and Cloudflare Tunnel"
$account = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
$wscript = Join-Path $env:SystemRoot "System32\wscript.exe"

if (-not (Test-Path (Join-Path $projectRoot ".venv\Scripts\pythonw.exe"))) {
    throw "Project venv is missing. Create it and install requirements before setting up the background task."
}
if (-not (Test-Path (Join-Path $projectRoot ".env"))) {
    throw "Project .env is missing. Configure the app before setting up the background task."
}
if (-not (Test-Path $watchdog)) {
    throw "Background watchdog script not found: $watchdog"
}
if (-not (Test-Path $launcher)) {
    throw "Background launcher script not found: $launcher"
}

$action = New-ScheduledTaskAction `
    -Execute $wscript `
    -Argument "//B //NoLogo `"$launcher`"" `
    -WorkingDirectory $projectRoot
$logonTrigger = New-ScheduledTaskTrigger -AtLogOn -User $account
$recoveryTrigger = New-ScheduledTaskTrigger `
    -Once `
    -At (Get-Date).AddMinutes(1) `
    -RepetitionInterval (New-TimeSpan -Minutes 1) `
    -RepetitionDuration (New-TimeSpan -Days 3650)
$trigger = @($logonTrigger, $recoveryTrigger)
$principal = New-ScheduledTaskPrincipal -UserId $account -LogonType Interactive -RunLevel Limited
$settings = New-ScheduledTaskSettingsSet `
    -MultipleInstances IgnoreNew `
    -ExecutionTimeLimit ([TimeSpan]::Zero) `
    -RestartCount 5 `
    -RestartInterval (New-TimeSpan -Minutes 1) `
    -StartWhenAvailable `
    -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries

$existingTask = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
if ($existingTask -and $existingTask.State -in @("Running", "Stopping")) {
    Stop-ScheduledTask -TaskName $taskName
    $stopDeadline = (Get-Date).AddSeconds(30)
    do {
        Start-Sleep -Seconds 1
        $existingTask = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
    } while ($existingTask -and
        $existingTask.State -in @("Running", "Stopping") -and
        (Get-Date) -lt $stopDeadline)
    if ($existingTask -and $existingTask.State -in @("Running", "Stopping")) {
        throw "The existing background task did not stop within 30 seconds."
    }
}

Register-ScheduledTask `
    -TaskName $taskName `
    -Action $action `
    -Trigger $trigger `
    -Principal $principal `
    -Settings $settings `
    -Description "Keeps the INGPCE dashboard on localhost:8080 and its Cloudflare quick tunnel running outside VS Code." `
    -Force | Out-Null

Start-ScheduledTask -TaskName $taskName
Start-Sleep -Seconds 3
$task = Get-ScheduledTask -TaskName $taskName
Write-Output "Installed and started: $($task.TaskName)"
Write-Output "Run as: $account (starts when this Windows account signs in)"
Write-Output "Task state: $($task.State)"
Write-Output "Dashboard target: http://127.0.0.1:8080"
Write-Output "Cloudflare output and watchdog logs: $env:LOCALAPPDATA\INGPCE\logs"
