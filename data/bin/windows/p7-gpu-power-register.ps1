# name  = p7-gpu-power-register.ps1
# descr = register the elevated scheduled task 'protocol-7 gpu-power'
#
# run once, elevated, by bin/p7-deps install-gpu-power [ the one uac
# confirmation ]. re-running replaces the task [ -Force ] : idempotent.
# the task runs p7-gpu-power.cmd from the same directory as the
# installing user, with highest privileges, only while that user is
# logged on [ interactive : no stored password ].

$ErrorActionPreference = 'Stop'

$dir    = Split-Path -Parent $MyInvocation.MyCommand.Path
$script = Join-Path $dir 'p7-gpu-power.cmd'
$user   = $args[0]
if ( -not $user ) { $user = "$env:USERDOMAIN\$env:USERNAME" }

## conhost --headless : no console window on any run. cmd.exe, not   ##
## powershell : powershell took 97 s to start under a model load      ##
$action = New-ScheduledTaskAction -Execute 'conhost.exe' -Argument (
    "--headless cmd.exe /d /c `"`"$script`"`"" )
$principal = New-ScheduledTaskPrincipal -UserId $user `
    -LogonType Interactive -RunLevel Highest
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries -ExecutionTimeLimit ( New-TimeSpan -Minutes 2 ) `
    -MultipleInstances IgnoreNew

Register-ScheduledTask -TaskName 'protocol-7 gpu-power' -Action $action `
    -Principal $principal -Settings $settings -Force | Out-Null

Write-Output 'registered : protocol-7 gpu-power'

#,,,,,,,.,...,,.,,.,,,...,...,,,,,...,,,.,.,,,..,,...,...,,,.,.,,,,.,,.,,,,..,
#VFZJ7ETEURANT5DIXYNHAQHEO4Z5W2X47UDDMCOYPBN6GWXYGUKAA2YVDDWCZ5P4EWNJF5UYTPCTM
#\\\|VOCZ2RSNN63FRUKV4NBUTXQKDWFZLBU3GQRC6JEVPLJQHE5XLEN \ / AMOS7 \ YOURUM ::
#\[7]CVDIMK452GKLZ6RYQ4JBGHLSDYVCWDRRPFSKXSJNT644YVTWSQBQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
