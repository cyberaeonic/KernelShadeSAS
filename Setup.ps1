param(
    [ValidateSet('Install','Start','Stop','Disable','Uninstall')][string]$Mode = 'Install',
    [switch]$RogKey,
    [ValidateSet('window','screen')][string]$CaptureMethod = 'window',
    [string]$CodexPath
)
$ErrorActionPreference = 'Stop'
$taskLocal = Join-Path $env:LOCALAPPDATA 'CodexScreenBar'
$taskShared = Join-Path $env:ProgramData 'CodexScreenBar'
$taskBin = Join-Path $env:ProgramFiles 'CodexScreenBar'
$taskWorker = Join-Path $taskLocal 'CodexScreenBar.exe'
$taskRenderer = Join-Path $taskBin 'CodexSecureBar.exe'
$taskConfiguration = Join-Path $taskLocal 'configuration.json'
$taskControl = Join-Path $taskShared 'control.txt'
$taskSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$taskDesktop = [Environment]::GetFolderPath('Desktop')
$taskTaskNames = @('CodexScreenBar-Worker','CodexScreenBar-SecureRenderer')

function Test-TaskProcess([string]$Name) {
    $taskSessionId = [Diagnostics.Process]::GetCurrentProcess().SessionId
    return [bool](Get-Process -Name $Name -ErrorAction SilentlyContinue | Where-Object { $_.SessionId -eq $taskSessionId } | Select-Object -First 1)
}

function Get-CodexExecutable {
    if ($CodexPath) {
        $taskResolved = (Resolve-Path -LiteralPath $CodexPath).Path
        if ([IO.Path]::GetFileName($taskResolved) -ne 'codex.exe') { throw '-CodexPath must name the native codex.exe executable.' }
        return $taskResolved
    }
    $taskNative = Get-Command codex.exe -ErrorAction SilentlyContinue
    if ($taskNative) { return $taskNative.Source }
    $taskWrapper = Get-Command codex.cmd -ErrorAction SilentlyContinue
    $taskCandidates = @()
    if ($taskWrapper) {
        $taskCandidates += Join-Path (Split-Path $taskWrapper.Source) 'node_modules\@openai\codex\node_modules\@openai\codex-win32-x64\vendor\x86_64-pc-windows-msvc\bin\codex.exe'
    }
    $taskCandidates += Join-Path $env:APPDATA 'npm\node_modules\@openai\codex\node_modules\@openai\codex-win32-x64\vendor\x86_64-pc-windows-msvc\bin\codex.exe'
    foreach ($taskCandidate in $taskCandidates) { if (Test-Path -LiteralPath $taskCandidate) { return $taskCandidate } }
    throw 'Install and authenticate the Codex CLI, or provide -CodexPath with its native codex.exe path.'
}

function Set-TaskPermissions([string]$Path,[string]$Access) {
    & icacls.exe $Path /grant:r ("*${taskSid}:" + $Access) | Out-Null
    if ($LASTEXITCODE) { throw ('Could not set permissions on ' + $Path) }
}

function Register-TaskStartup {
    $taskSettings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -ExecutionTimeLimit ([TimeSpan]::Zero)
    $taskTrigger = New-ScheduledTaskTrigger -AtLogOn -User $taskSid
    $taskTrigger.Delay = 'PT2S'
    $taskPrincipal = New-ScheduledTaskPrincipal -UserId $taskSid -LogonType Interactive -RunLevel Limited
    Register-ScheduledTask -TaskName $taskTaskNames[0] -Action (New-ScheduledTaskAction -Execute $taskWorker -Argument '--agent') -Trigger $taskTrigger -Principal $taskPrincipal -Settings $taskSettings -Force | Out-Null
    $taskSecureSettings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Minutes 1)
    $taskSecureTrigger = New-ScheduledTaskTrigger -AtLogOn -User $taskSid
    $taskSecureTrigger.Delay = 'PT10S'
    $taskSecurePrincipal = New-ScheduledTaskPrincipal -UserId SYSTEM -LogonType ServiceAccount -RunLevel Highest
    Register-ScheduledTask -TaskName $taskTaskNames[1] -Action (New-ScheduledTaskAction -Execute $taskRenderer -Argument '--broker') -Trigger $taskSecureTrigger -Principal $taskSecurePrincipal -Settings $taskSecureSettings -Force | Out-Null
}

function Set-RogBinding([bool]$Restore) {
    $taskGConfig = Join-Path $env:APPDATA 'GHelper\config.json'
    $taskBackup = Join-Path $taskLocal 'ghelper-key-backup.json'
    if (!(Test-Path -LiteralPath $taskGConfig)) { throw 'G-Helper config.json was not found in your roaming profile. Run G-Helper first.' }
    $taskGTask = Get-ScheduledTask -TaskName ('GHelper_' + $taskSid) -ErrorAction Stop
    Get-Process -Name GHelper -ErrorAction SilentlyContinue | Stop-Process -Force
    try {
        Start-Sleep -Milliseconds 500
        $taskConfig = Get-Content -LiteralPath $taskGConfig -Raw | ConvertFrom-Json
        if (!$Restore -and !(Test-Path -LiteralPath $taskBackup)) {
            [pscustomobject]@{HasM4=[bool]$taskConfig.PSObject.Properties['m4']; M4=$taskConfig.m4; HasCustom=[bool]$taskConfig.PSObject.Properties['m4_custom']; Custom=$taskConfig.m4_custom} | ConvertTo-Json | Set-Content -LiteralPath $taskBackup -Encoding UTF8
        }
        if ($Restore) {
            if (!(Test-Path -LiteralPath $taskBackup)) { throw 'The original ROG-key backup was not found.' }
            $taskOriginal = Get-Content -LiteralPath $taskBackup -Raw | ConvertFrom-Json
            $taskConfig.PSObject.Properties.Remove('m4')
            $taskConfig.PSObject.Properties.Remove('m4_custom')
            if ($taskOriginal.HasM4) { $taskConfig | Add-Member -NotePropertyName m4 -NotePropertyValue $taskOriginal.M4 }
            if ($taskOriginal.HasCustom) { $taskConfig | Add-Member -NotePropertyName m4_custom -NotePropertyValue $taskOriginal.Custom }
        } else {
            $taskConfig | Add-Member -NotePropertyName m4 -NotePropertyValue custom -Force
            $taskConfig | Add-Member -NotePropertyName m4_custom -NotePropertyValue ('"' + $taskWorker + '"') -Force
            $taskLogon = @($taskGTask.Triggers | Where-Object { $_.CimClass.CimClassName -eq 'MSFT_TaskLogonTrigger' -and $_.Enabled })
            if (!$taskLogon.Count) { Set-ScheduledTask -TaskName $taskGTask.TaskName -Trigger (@($taskGTask.Triggers) + (New-ScheduledTaskTrigger -AtLogOn -User $taskSid)) | Out-Null }
        }
        $taskConfig | ConvertTo-Json -Depth 30 | Set-Content -LiteralPath $taskGConfig -Encoding UTF8
    } finally {
        Enable-ScheduledTask -TaskName $taskGTask.TaskName | Out-Null
        Start-ScheduledTask -TaskName $taskGTask.TaskName
    }
}

function New-TaskShortcut([string]$Name,[string]$Target,[string]$Arguments) {
    $taskShell = New-Object -ComObject WScript.Shell
    $taskLink = $taskShell.CreateShortcut((Join-Path $taskDesktop ($Name + '.lnk')))
    $taskLink.TargetPath = $Target
    $taskLink.Arguments = $Arguments
    $taskLink.WindowStyle = 7
    $taskLink.Save()
}

function Stop-TaskComponents {
    if (Test-Path -LiteralPath $taskControl) { [IO.File]::WriteAllText($taskControl,'disabled') }
    Start-Sleep -Milliseconds 1000
    Get-Process -Name CodexScreenBar,CodexSecureBar -ErrorAction SilentlyContinue | Stop-Process -Force
}

if ($Mode -eq 'Stop') {
    if (Test-Path -LiteralPath $taskWorker) {
        $taskStop = Start-Process -FilePath $taskWorker -ArgumentList '--stop' -WindowStyle Hidden -PassThru
        $taskStop.WaitForExit()
        if ($taskStop.ExitCode) { throw 'The stop request failed.' }
    }
    return
}

$taskIsAdmin = (New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (!$taskIsAdmin) {
    $taskArguments = '-NoProfile -ExecutionPolicy Bypass -File "' + $PSCommandPath + '" -Mode ' + $Mode + ' -CaptureMethod ' + $CaptureMethod
    if ($RogKey) { $taskArguments += ' -RogKey' }
    if ($CodexPath) { $taskArguments += ' -CodexPath "' + $CodexPath + '"' }
    $taskElevated = Start-Process -FilePath powershell.exe -Verb RunAs -WindowStyle Hidden -ArgumentList $taskArguments -PassThru
    $taskElevated.WaitForExit()
    if ($taskElevated.ExitCode) { throw 'The administrator step did not complete. Review setup-result.txt in the runtime folder.' }
    return
}

try {
    $taskConfig = $null
    if (Test-Path -LiteralPath $taskConfiguration) { $taskConfig = Get-Content -LiteralPath $taskConfiguration -Raw | ConvertFrom-Json }
    if ($Mode -in @('Disable','Uninstall')) {
        Stop-TaskComponents
        foreach ($taskName in $taskTaskNames) { if (Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue) { Unregister-ScheduledTask -TaskName $taskName -Confirm:$false } }
        Remove-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -Name CodexScreenBar -ErrorAction SilentlyContinue
        if ($taskConfig -and $taskConfig.RogKey) { Set-RogBinding $true }
        foreach ($taskName in @('Start Codex Screenshots','Stop Codex Screenshots','Fresh Codex Context')) { Remove-Item -LiteralPath (Join-Path $taskDesktop ($taskName + '.lnk')) -ErrorAction SilentlyContinue }
        if ($Mode -eq 'Uninstall') {
            foreach ($taskTarget in @($taskBin,$taskLocal,$taskShared)) {
                if (Test-Path -LiteralPath $taskTarget) {
                    $taskResolved = (Resolve-Path -LiteralPath $taskTarget).Path
                    if ($taskResolved -ne [IO.Path]::GetFullPath($taskTarget) -or [IO.Path]::GetFileName($taskResolved) -ne 'CodexScreenBar') { throw 'Unexpected uninstall target.' }
                    if ((Get-Item -LiteralPath $taskResolved).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Refusing to remove a linked installation directory.' }
                    Remove-Item -LiteralPath $taskResolved -Recurse -Force
                }
            }
        }
        Write-Output ($Mode + ' completed. G-Helper binding restored when configured.')
        return
    }

    if ($Mode -eq 'Install') {
        $taskCodex = Get-CodexExecutable
        $taskPreviousPreference = $ErrorActionPreference
        try {
            $ErrorActionPreference = 'Continue'
            & $taskCodex login status 2>&1 | Out-Null
            $taskLoginCode = $LASTEXITCODE
        } finally { $ErrorActionPreference = $taskPreviousPreference }
        if ($taskLoginCode) { throw 'Run codex login under this Windows account before installing.' }
        if ($RogKey) {
            if (!(Test-Path -LiteralPath (Join-Path $env:APPDATA 'GHelper\config.json'))) { throw 'Run G-Helper first, or install without -RogKey.' }
            Get-ScheduledTask -TaskName ('GHelper_' + $taskSid) -ErrorAction Stop | Out-Null
        }
        $taskBuildFolder = Join-Path $env:TEMP ('CodexScreenBar-build-' + [guid]::NewGuid().ToString('N'))
        $taskBuilt = Join-Path $taskBuildFolder 'CodexScreenBar.exe'
        try {
            & (Join-Path $PSScriptRoot 'Build.ps1') -OutputPath $taskBuilt | Out-Null
            Stop-TaskComponents
            New-Item -ItemType Directory -Path $taskLocal,$taskShared,$taskBin -Force | Out-Null
            & icacls.exe $taskBin /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-32-545:(OI)(CI)RX' | Out-Null
            if ($LASTEXITCODE) { throw 'Could not protect the SYSTEM executable directory.' }
            & icacls.exe $taskShared /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' "*${taskSid}:(OI)(CI)RX" | Out-Null
            if ($LASTEXITCODE) { throw 'Could not protect shared state.' }
            Copy-Item -LiteralPath $taskBuilt -Destination $taskWorker -Force
            Copy-Item -LiteralPath $taskBuilt -Destination $taskRenderer -Force
            foreach ($taskName in @('Setup.ps1','Build.ps1')) { $taskDestination = Join-Path $taskBin $taskName; if ([IO.Path]::GetFullPath((Join-Path $PSScriptRoot $taskName)) -ne $taskDestination) { Copy-Item -LiteralPath (Join-Path $PSScriptRoot $taskName) -Destination $taskDestination -Force } }
            New-Item -ItemType Directory -Path (Join-Path $taskBin 'src') -Force | Out-Null
            if ([IO.Path]::GetFullPath((Join-Path $PSScriptRoot 'src\ScreenBar.cs')) -ne (Join-Path $taskBin 'src\ScreenBar.cs')) { Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'src\ScreenBar.cs') -Destination (Join-Path $taskBin 'src\ScreenBar.cs') -Force }
        } finally {
            if (Test-Path -LiteralPath $taskBuilt) { Remove-Item -LiteralPath $taskBuilt -Force }
            if (Test-Path -LiteralPath $taskBuildFolder) { Remove-Item -LiteralPath $taskBuildFolder -Force }
        }
        foreach ($taskName in @('answer.txt','control.txt','context.txt')) {
            $taskPath = Join-Path $taskShared $taskName
            if (!(Test-Path -LiteralPath $taskPath)) {
                $taskInitial = ''
                if ($taskName -eq 'context.txt') { $taskInitial = [guid]::NewGuid().ToString() + "`n`n" }
                [IO.File]::WriteAllText($taskPath,$taskInitial)
            }
            Set-TaskPermissions $taskPath 'M'
        }
        [IO.File]::WriteAllText((Join-Path $taskLocal 'codex-path.txt'),$taskCodex)
        [IO.File]::WriteAllText((Join-Path $taskLocal 'capture-method.txt'),$CaptureMethod)
        $taskUseRog = [bool]$RogKey -or ($taskConfig -and [bool]$taskConfig.RogKey)
        [pscustomobject]@{RogKey=[bool]$taskUseRog; CaptureMethod=$CaptureMethod} | ConvertTo-Json | Set-Content -LiteralPath $taskConfiguration -Encoding UTF8
        if ($taskUseRog) { Set-RogBinding $false }
    }
    if (!(Test-Path -LiteralPath $taskWorker) -or !(Test-Path -LiteralPath $taskRenderer)) { throw 'Run Install before Start.' }
    if ($Mode -eq 'Start' -and $taskConfig -and $taskConfig.RogKey) { Set-RogBinding $false }
    Register-TaskStartup
    [IO.File]::WriteAllText($taskControl,'enabled')
    Start-ScheduledTask -TaskName $taskTaskNames[0]
    Start-ScheduledTask -TaskName $taskTaskNames[1]
    $taskInstalledSetup = Join-Path $taskBin 'Setup.ps1'
    New-TaskShortcut 'Start Codex Screenshots' (Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe') ('-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $taskInstalledSetup + '" -Mode Start')
    New-TaskShortcut 'Stop Codex Screenshots' $taskWorker '--stop'
    New-TaskShortcut 'Fresh Codex Context' $taskWorker '--fresh-context'
    'READY - starts automatically at sign-in. Capture with ROG if configured, or Ctrl+Alt+F10.' | Set-Content -LiteralPath (Join-Path $taskLocal 'setup-result.txt')
} catch {
    if (Test-Path -LiteralPath $taskLocal) { $_ | Out-String | Set-Content -LiteralPath (Join-Path $taskLocal 'setup-result.txt') }
    throw
}
