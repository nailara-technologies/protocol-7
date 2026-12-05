# name  = p7-gpu-power-register.ps1
# descr = register the elevated scheduled task 'protocol-7 gpu-power'
#
# run once, elevated, by bin/p7-deps install-gpu-power [ the one uac
# confirmation ]. re-running replaces the task [ -Force ] : idempotent.
# the task runs p7-gpu-power.ps1 from the same directory as the
# installing user, with highest privileges, only while that user is
# logged on [ interactive : no stored password ].

$ErrorActionPreference = 'Stop'

$dir    = Split-Path -Parent $MyInvocation.MyCommand.Path
$script = Join-Path $dir 'p7-gpu-power.ps1'
$user   = $args[0]
if ( -not $user ) { $user = "$env:USERDOMAIN\$env:USERNAME" }

## conhost --headless : powershell.exe started directly flashes its console ##
## before -WindowStyle Hidden applies [ a blue window on every run ]       ##
$action = New-ScheduledTaskAction -Execute 'conhost.exe' -Argument (
    '--headless powershell.exe -NoProfile -NonInteractive ' +
    "-ExecutionPolicy Bypass -WindowStyle Hidden -File `"$script`"" )
$principal = New-ScheduledTaskPrincipal -UserId $user `
    -LogonType Interactive -RunLevel Highest
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries -ExecutionTimeLimit ( New-TimeSpan -Minutes 2 ) `
    -MultipleInstances IgnoreNew

Register-ScheduledTask -TaskName 'protocol-7 gpu-power' -Action $action `
    -Principal $principal -Settings $settings -Force | Out-Null

Write-Output 'registered : protocol-7 gpu-power'

#,,,,,,.,,.,,,,,,,,.,,.,.,..,,...,.,.,..,,...,..,,...,...,..,,,,,,,,.,,,,,.,,,
#O4MKHWEUIU6RODIU46TC346MT46A2GJRGWIACBFVSAO2DORR4VZ3BY6D5II4EU2LCUWOCPGUB2GNA
#\\\|MJXJITJCS4JSKGJSW2F7AZDVV2TNGF2J2473L5Z5WX5QKERICTM \ / AMOS7 \ YOURUM ::
#\[7]56I6INYZP6HBDDAIXRJNU7STU77XRTWTFPEBRFONJHK2YV5D52AA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
