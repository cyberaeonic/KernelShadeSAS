param([string]$OutputPath = (Join-Path $PSScriptRoot '.build\CodexScreenBar.exe'))
$ErrorActionPreference = 'Stop'
$taskCompiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (!(Test-Path -LiteralPath $taskCompiler)) { throw 'The 64-bit .NET Framework C# compiler is required.' }
$taskOutput = [IO.Path]::GetFullPath($OutputPath)
New-Item -ItemType Directory -Path ([IO.Path]::GetDirectoryName($taskOutput)) -Force | Out-Null
& $taskCompiler /nologo /target:winexe ('/out:' + $taskOutput) /reference:System.Windows.Forms.dll /reference:System.Drawing.dll (Join-Path $PSScriptRoot 'src\ScreenBar.cs')
if ($LASTEXITCODE) { throw 'C# compilation failed.' }
Write-Output $taskOutput
