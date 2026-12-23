# Installs Crystall for Windows, opens it, updates it while it is open and removes it again (on a GitHub machine)
param([string]$Setup)
$ErrorActionPreference = 'Stop'
$home1 = "$env:LOCALAPPDATA\Programs\Crystall"; $menu = "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\Crystall.lnk"
function Check($ok, $what) { if ($ok) { "ok      $what" } else { "::error::$what"; $script:bad = 1 } }
function Run($file, $arguments) { $p = Start-Process $file $arguments -PassThru; if (-not $p.WaitForExit(120000)) { throw "$file does not end" }; $p.ExitCode }
$bad = 0
Check ((Run $Setup '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /LOG=install.log') -eq 0) 'installs'
Check (Test-Path "$home1\Crystall.exe") 'the program is there'
Check (Test-Path $menu) 'it is in the start menu'
$app = Start-Process "$home1\Crystall.exe" -PassThru
Start-Sleep 8
Check (-not $app.HasExited) 'it opens and stays open'
if (-not $app.HasExited) { [void]$app.CloseMainWindow() } # as the app does for an update
Check ((Run $Setup '/SILENT /SUPPRESSMSGBOXES /NORESTART /fromapp=1 /LOG=update.log') -eq 0) 'updates'
Start-Sleep 6
$again = Get-Process Crystall -ErrorAction SilentlyContinue
Check ($null -ne $again) 'and opens again'
$again | ForEach-Object { [void]$_.CloseMainWindow() }
Start-Sleep 2
Check ((Run "$home1\unins000.exe" '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART') -eq 0) 'removes itself'
Start-Sleep 3
Check (-not (Test-Path "$home1\Crystall.exe")) 'nothing is left of the program'
Check (-not (Test-Path $menu)) 'nor in the start menu'
if ($bad) { Get-Content install.log, update.log -Tail 30 }
exit $bad
