$ErrorActionPreference = 'Stop'
$taskRoot = Split-Path $PSScriptRoot -Parent
foreach ($taskFile in Get-ChildItem -LiteralPath $taskRoot -Filter '*.ps1' -Recurse) {
    $taskErrors = $null
    [void][Management.Automation.Language.Parser]::ParseFile($taskFile.FullName,[ref]$null,[ref]$taskErrors)
    if ($taskErrors) { throw ('PowerShell syntax error in ' + $taskFile.FullName + ': ' + ($taskErrors | Out-String)) }
}
$taskFolder = Join-Path $env:TEMP ('CodexScreenBar-smoke-' + [guid]::NewGuid().ToString('N'))
$taskBinary = Join-Path $taskFolder 'CodexScreenBar.exe'
try {
    & (Join-Path $taskRoot 'Build.ps1') -OutputPath $taskBinary | Out-Null
    if (!(Test-Path -LiteralPath $taskBinary)) { throw 'Build output is missing.' }
    if ((Get-Item -LiteralPath $taskBinary).Length -eq 0) { throw 'Build output is empty.' }
    'PASS - all PowerShell scripts parse and the C# application compiles. Installation and Codex network requests were not run.'
} finally {
    if (Test-Path -LiteralPath $taskBinary) { Remove-Item -LiteralPath $taskBinary -Force }
    if (Test-Path -LiteralPath $taskFolder) { Remove-Item -LiteralPath $taskFolder -Force }
}
