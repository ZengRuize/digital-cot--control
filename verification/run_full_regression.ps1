[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$ProjectRoot = Split-Path -Parent $PSScriptRoot
$Matlab = (Get-Command matlab -ErrorAction Stop).Source

function Invoke-MatlabBatch {
    param([Parameter(Mandatory)][string]$Command)

    & $Matlab -batch $Command
    if ($LASTEXITCODE -ne 0) {
        throw "MATLAB batch command failed with exit code $LASTEXITCODE."
    }
}

Push-Location $ProjectRoot
try {
    & (Join-Path $ProjectRoot 'sim\modelsim\run_equivalence.ps1')
    if ($LASTEXITCODE -ne 0) {
        throw "ModelSim equivalence failed with exit code $LASTEXITCODE."
    }

    $Prefix = "cd('$($ProjectRoot.Replace('\', '/'))'); " +
        "addpath(fullfile(pwd,'verification')); "
    Invoke-MatlabBatch ($Prefix + 'compare_native_to_rtl_trace();')
    Invoke-MatlabBatch ($Prefix + 'run_joint_cosim_equivalence();')
    Invoke-MatlabBatch ($Prefix + 'run_closed_loop_ab();')
    Invoke-MatlabBatch ($Prefix + 'audit_final_models();')

    & (Join-Path $PSScriptRoot 'generate_sha256_manifest.ps1')
    if ($LASTEXITCODE -ne 0) {
        throw "SHA-256 manifest generation failed with exit code $LASTEXITCODE."
    }

    Write-Host 'FULL_REGRESSION_PASS=1'
}
finally {
    Pop-Location
}
