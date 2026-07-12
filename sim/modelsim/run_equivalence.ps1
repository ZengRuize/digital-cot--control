[CmdletBinding()]
param(
    [ValidateRange(10000, 2147483647)]
    [int]$Cycles = 12000,

    [ValidateRange(1, 4294967295)]
    [uint32]$Seed = 324508639,

    [switch]$CompileOnly
)

$ErrorActionPreference = 'Stop'
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot = (Resolve-Path (Join-Path $scriptDir '..\..')).Path
$resultsDir = Join-Path $repoRoot 'results'
New-Item -ItemType Directory -Force -Path $resultsDir | Out-Null

$vsimCommand = Get-Command vsim -ErrorAction SilentlyContinue
if (-not $vsimCommand) {
    $fallback = 'D:\modelsim\win64\vsim.exe'
    if (-not (Test-Path -LiteralPath $fallback)) {
        throw 'vsim.exe not found on PATH or at D:\modelsim\win64\vsim.exe'
    }
    $vsimExe = $fallback
} else {
    $vsimExe = $vsimCommand.Source
}

$oldCycles = $env:DCOT_EQ_CYCLES
$oldSeed = $env:DCOT_EQ_SEED
$env:DCOT_EQ_CYCLES = [string]$Cycles
$env:DCOT_EQ_SEED = [string]$Seed

try {
    Push-Location $repoRoot
    try {
        if ($CompileOnly) {
            $doCommand = 'do sim/modelsim/compile_equivalence.do; quit -code 0'
            $logPath = Join-Path $resultsDir 'modelsim_equivalence_compile.log'
        } else {
            $doCommand = 'do sim/modelsim/run_equivalence.do'
            $logPath = Join-Path $resultsDir 'modelsim_equivalence.log'
        }

        & $vsimExe -c -l $logPath -do $doCommand
        if ($LASTEXITCODE -ne 0) {
            throw "ModelSim equivalence run failed with exit code $LASTEXITCODE. See $logPath"
        }
    } finally {
        Pop-Location
    }
} finally {
    $env:DCOT_EQ_CYCLES = $oldCycles
    $env:DCOT_EQ_SEED = $oldSeed
}

if ($CompileOnly) {
    Write-Host "COMPILE_PASS log=$logPath"
} else {
    $statusPath = Join-Path $resultsDir 'rtl_equivalence_status.txt'
    $csvPath = Join-Path $resultsDir 'rtl_equivalence_trace.csv'
    if (-not (Test-Path -LiteralPath $statusPath)) {
        throw "Missing ModelSim PASS status: $statusPath"
    }
    Write-Host ((Get-Content -Raw $statusPath).Trim())
    Write-Host "CSV=$csvPath"
}
