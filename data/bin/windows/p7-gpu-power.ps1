# name  = p7-gpu-power.ps1
# descr = set the nvidia power limit from a target file [ elevated task ]
#
# installed by bin/p7-deps install-gpu-power into
# %LOCALAPPDATA%\protocol-7\ and run by the scheduled task
# 'protocol-7 gpu-power' [ highest privileges : nvidia-smi -pl needs
# admin, wsl cannot set it even as root ]. the caller writes the wanted
# watts into gpu-power.target beside this script, then starts the task
# [ schtasks /run ]. the result line goes to gpu-power.result.
#
# the range is the card's own [ power.min_limit .. power.max_limit ] ;
# the ceiling policy belongs to the caller [ data/tasks/gpu-power-curve.md ]

$ErrorActionPreference = 'Stop'

$dir    = Split-Path -Parent $MyInvocation.MyCommand.Path
$target = Join-Path $dir 'gpu-power.target'
$result = Join-Path $dir 'gpu-power.result'

function Write-Result ( [string] $line ) {
    $stamp = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    Set-Content -Path $result -Value "$stamp $line" -Encoding ascii
}

try {
    if ( -not ( Test-Path $target ) ) {
        Write-Result 'error : no target file'
        exit 1
    }
    $want = ( Get-Content -Path $target -TotalCount 1 ).Trim()
    if ( $want -notmatch '^\d{2,3}(\.\d{1,2})?$' ) {
        Write-Result "error : target not a wattage [ $want ]"
        exit 1
    }
    $watts = [double]::Parse( $want, [Globalization.CultureInfo]::InvariantCulture )

    $smi = Join-Path $env:SystemRoot 'System32\nvidia-smi.exe'
    if ( -not ( Test-Path $smi ) ) { $smi = 'nvidia-smi.exe' }

    $range = & $smi --query-gpu=power.min_limit,power.max_limit `
        --format=csv,noheader,nounits
    $min, $max = ( $range -split ',' ) | ForEach-Object {
        [double]::Parse( $_.Trim(), [Globalization.CultureInfo]::InvariantCulture )
    }
    if ( $watts -lt $min -or $watts -gt $max ) {
        Write-Result "error : $watts W outside the card range [ $min .. $max ]"
        exit 1
    }

    $out = & $smi -pl $want 2>&1 | Out-String
    if ( $LASTEXITCODE -ne 0 ) {
        Write-Result ( 'error : nvidia-smi : ' + ( $out -replace '\s+', ' ' ).Trim() )
        exit 1
    }
    $now = ( & $smi --query-gpu=power.limit --format=csv,noheader,nounits ).Trim()
    Write-Result "ok : $now W"
    exit 0
} catch {
    Write-Result ( 'error : ' + ( $_.Exception.Message -replace '\s+', ' ' ) )
    exit 1
}

#,,,.,..,,.,,,,,.,.,.,.,,,,,.,.,,,.,.,.,.,,.,,..,,...,...,,.,,,,,,,..,,..,.,,,
#ZF57DPLLSUO27KGCKLU46GZH6DDDCUTG6HETCA2CEWFX2X6RKYLFRVYGKLSSJIKSVQUWZJBZALQ3S
#\\\|EATOE54O5N7MOBLE4PXOWC4VZ7P3HU27XIQR2J53KG7S6SD4TM7 \ / AMOS7 \ YOURUM ::
#\[7]AXL35TF72SDAOPTR46HD5AZBZTCQHQDF3NNE5JICKFM2Y5VQMGDI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
