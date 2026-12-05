@echo off
rem name  = p7-gpu-power.cmd
rem descr = set the nvidia power limit from a target file [ elevated task ]
rem
rem installed by bin/p7-deps install-gpu-power into
rem %LOCALAPPDATA%\protocol-7\ and run by the scheduled task
rem 'protocol-7 gpu-power' [ highest privileges : nvidia-smi -pl needs
rem admin, wsl cannot set it even as root ]. the caller writes
rem '<watts> <request id>' into gpu-power.target beside this script, then
rem starts the task [ schtasks /run ]. the result line goes to
rem gpu-power.result : '<request id> ok : <limit now> W' or
rem '<request id> error : <reason>'.
rem
rem cmd.exe, not powershell : powershell took 97 s to start under a model
rem load [ 2026-12-05 ], cmd starts at once. the range policy belongs to
rem the caller, nvidia-smi refuses a value outside the card range itself

setlocal
set "D=%~dp0"
set "R=%D%gpu-power.result"
set "SMI=%SystemRoot%\System32\nvidia-smi.exe"
set "W="
set "ID=-"

if not exist "%D%gpu-power.target" (
    > "%R%" echo - error : no target file
    exit /b 1
)
for /f "usebackq tokens=1,2" %%a in ("%D%gpu-power.target") do (
    set "W=%%a"
    if not "%%b"=="" set "ID=%%b"
)

rem a wattage only : digits with an optional decimal part
echo(%W%| findstr /r /x "[0-9][0-9]*[.]*[0-9]*" > nul
if errorlevel 1 (
    > "%R%" echo %ID% error : target not a wattage
    exit /b 1
)

"%SMI%" -pl %W% > nul 2>&1
if errorlevel 1 (
    > "%R%" echo %ID% error : nvidia-smi -pl %W% refused
    exit /b 1
)

set "NOW=?"
for /f "usebackq delims=" %%p in (`""%SMI%" --query-gpu=power.limit --format=csv,noheader,nounits"`) do set "NOW=%%p"
> "%R%" echo %ID% ok : %NOW% W
exit /b 0

#,,,.,.,,,,.,,,.,,...,,,.,...,,,.,.,,,...,,,.,..,,...,...,,..,.,,,...,...,.,.,
#KAAW3XXYZVGKEQKDGCWSHCAWPIUCCBAGSOJKPEQGRDJ6WICYEXNKBYOR4RORD46FUOYZ2TGJITNBI
#\\\|HQFCKB54PHVI7MHCNRJHK6IJOFKY3GY67BECBJJJRQG5HZ5UVY2 \ / AMOS7 \ YOURUM ::
#\[7]XIBPPJ5FOQG6LTASVOTX3EZHM4HHCIV3BPAXQZNF6SKMJ4PWXCDI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
