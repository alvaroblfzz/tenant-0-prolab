#Requires -Version 5
<#
  lab.ps1 repeats `vagrant up/provision` (at most twice) when a run stopped on something
  temporary, and never when a task really failed; and it writes down a configuration only
  when it has finished (until then `up` carries it on). Uses a fake vagrant.cmd (no VMs) and a
  prefix that matches no VM, so the freeze watchdog it starts has nothing to watch.
  Windows only (lab.ps1 drives cmd.exe):   powershell -File tools\tests\test-wrapper-retry.ps1
#>
$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSEdition -ne 'Desktop' -and -not $IsWindows) { Write-Host 'skipped: Windows only'; exit 0 }
$Root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$T = Join-Path ([IO.Path]::GetTempPath()) ("ptl-retry-test-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force "$T\lab\tools", "$T\bin" | Out-Null
Copy-Item "$Root\lab.ps1" "$T\lab\lab.ps1"
Copy-Item "$Root\tools\diagnose.tsv" "$T\lab\tools\"
Copy-Item "$Root\tools\ptl-watchdog.ps1", "$Root\tools\ptl-vmware.ps1" "$T\lab\tools\"
@'
@echo off
set n=0
if exist "%PTL_TEST_COUNT%" set /p n=<"%PTL_TEST_COUNT%"
set /a n+=1
>"%PTL_TEST_COUNT%" echo %n%
if "%PTL_TEST_MODE%"=="transient-once" if %n%==1 ( echo fatal: [dc01]: UNREACHABLE! =^> No route to host& echo dc01 : ok=3 unreachable=1 failed=0& exit /b 2 )
if "%PTL_TEST_MODE%"=="transient-always" ( echo fatal: [dc01]: UNREACHABLE! =^> No route to host& echo dc01 : ok=3 unreachable=1 failed=0& exit /b 2 )
if "%PTL_TEST_MODE%"=="adapters-once" if %n%==1 ( echo An error was encountered while generating the current list of& echo available VMware adapters in use on this system.& exit /b 1 )
if "%PTL_TEST_MODE%"=="hard" ( echo fatal: [dc01]: FAILED! =^> boom& echo dc01 : ok=3 unreachable=0 failed=1& exit /b 2 )
echo dc01 : ok=9 unreachable=0 failed=0
'@ | Set-Content -Encoding ASCII "$T\bin\vagrant.cmd"

$script:fails = 0
function Run($mode) {
    $env:PTL_TEST_MODE = $mode
    $env:PTL_TEST_COUNT = Join-Path $T "count-$mode.txt"
    Remove-Item $env:PTL_TEST_COUNT -ErrorAction SilentlyContinue
    $env:PTL_PREFIX = 'NOSUCHVM'; $env:PTL_RETRY_PAUSE = '0'
    $oldPath = $env:Path; $env:Path = "$T\bin;$oldPath"
    try {
        & powershell -NoProfile -ExecutionPolicy Bypass -File "$T\lab\lab.ps1" provision *> $null
        $rc = $LASTEXITCODE
    } finally { $env:Path = $oldPath }
    $calls = if (Test-Path $env:PTL_TEST_COUNT) { (Get-Content $env:PTL_TEST_COUNT -Raw).Trim() } else { '0' }
    "$rc $calls"
}
function Expect($name, $want, $got) {
    if ($want -eq $got) { Write-Host "  ok   $name" } else { Write-Host "  FAIL $name (got '$got', wanted '$want')" -ForegroundColor Red; $script:fails++ }
}
Expect 'a temporary failure is repeated once and then succeeds (exit 0, 2 calls)' '0 2' (Run 'transient-once')
Expect 'a persistent temporary failure stops after 2 repeats (exit 1, 3 calls)' '1 3' (Run 'transient-always')
Expect 'VMware not answering Vagrant about its networks gets another try (exit 0, 2 calls)' '0 2' (Run 'adapters-once')
Expect 'a real task failure is NOT repeated (exit 1, 1 call)' '1 1' (Run 'hard')
$mark = "$T\lab\.vagrant\ptl\configured"
Remove-Item $mark -ErrorAction SilentlyContinue
[void](Run 'hard')
Expect 'a configuration that failed is not written down as finished' 'False' "$(Test-Path $mark)"
[void](Run 'transient-once')
Expect 'a configuration that finished is written down, with its profile' 'lite' "$(if (Test-Path $mark) { (Get-Content $mark -TotalCount 1).Trim() })"
Remove-Item $T -Recurse -Force -ErrorAction SilentlyContinue
if ($script:fails) { exit 1 }
Write-Host 'wrapper retry (PowerShell): all checks passed' -ForegroundColor Green
