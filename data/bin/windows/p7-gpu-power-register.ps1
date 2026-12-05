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

$action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument (
    '-NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden ' +
    "-File `"$script`"" )
$principal = New-ScheduledTaskPrincipal -UserId $user `
    -LogonType Interactive -RunLevel Highest
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries -ExecutionTimeLimit ( New-TimeSpan -Minutes 2 ) `
    -MultipleInstances IgnoreNew

Register-ScheduledTask -TaskName 'protocol-7 gpu-power' -Action $action `
    -Principal $principal -Settings $settings -Force | Out-Null

Write-Output 'registered : protocol-7 gpu-power'

#,,.,,,,.,.,,,,,.,...,...,...,.,,,.,.,.,,,.,,,..,,...,,.,,.,.,..,,,,,,,.,,.,.,
#Y4ZPGX4OQFORW3QPY5N2TO6XMISKCGXWP3BKDMDGADW6EEIQM7742AM3OPEY7UZJ5GGLT4MAB3ELI
#\\\|TUH64LOEAXUQXLUFVIL4LJRSHJ3BII5OBUVMGMRAS75OCG7HOZT \ / AMOS7 \ YOURUM ::
#\[7]GLD2UIJHP5JRYLLS7NWO7ZYB3OFW2C7BCM5WZSDTO7ABADBEOYDI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
