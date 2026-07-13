[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$ResultsDir = Join-Path $ProjectRoot 'results\theory_validation'
$CsvPath = Join-Path $ResultsDir 'q_timing_rtl.csv'
$StatusPath = Join-Path $ResultsDir 'q_timing_rtl_status.txt'
$LogPath = Join-Path $ResultsDir 'q_timing_modelsim.log'
New-Item -ItemType Directory -Force -Path $ResultsDir | Out-Null

$VsimCommand = Get-Command vsim -ErrorAction SilentlyContinue
if ($VsimCommand) {
    $VsimExe = $VsimCommand.Source
} else {
    $Fallback = 'D:\modelsim\win64\vsim.exe'
    if (-not (Test-Path -LiteralPath $Fallback)) {
        throw 'vsim.exe not found on PATH or at D:\modelsim\win64\vsim.exe'
    }
    $VsimExe = $Fallback
}

$OldCsv = $env:DCOT_Q_TIMING_CSV
$OldStatus = $env:DCOT_Q_TIMING_STATUS
$env:DCOT_Q_TIMING_CSV = $CsvPath
$env:DCOT_Q_TIMING_STATUS = $StatusPath

try {
    Push-Location $ProjectRoot
    try {
        $DoPath = (Join-Path $PSScriptRoot 'run_q_timing.do').Replace('\', '/')
        & $VsimExe -c -l $LogPath -do "do {$DoPath}"
        if ($LASTEXITCODE -ne 0) {
            throw "ModelSim Q timing run failed with exit code $LASTEXITCODE. See $LogPath"
        }
    } finally {
        Pop-Location
    }
} finally {
    $env:DCOT_Q_TIMING_CSV = $OldCsv
    $env:DCOT_Q_TIMING_STATUS = $OldStatus
}

if (-not (Test-Path -LiteralPath $CsvPath)) {
    throw "Missing Q timing CSV: $CsvPath"
}
if (-not (Test-Path -LiteralPath $StatusPath)) {
    throw "Missing Q timing status: $StatusPath"
}

$Status = (Get-Content -Raw -LiteralPath $StatusPath).Trim()
if (-not $Status.StartsWith('PASS ')) {
    throw "Q timing status is not PASS: $Status"
}
$LineCount = (Get-Content -LiteralPath $CsvPath | Measure-Object -Line).Lines
if ($LineCount -ne 141) {
    throw "Q timing CSV contains $LineCount lines; expected 141."
}

Write-Host "Q_TIMING_RTL_PASS=1"
Write-Host $Status
Write-Host "CSV=$CsvPath"
Write-Host "LOG=$LogPath"
