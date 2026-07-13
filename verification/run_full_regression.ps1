[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$ProjectRoot = Split-Path -Parent $PSScriptRoot
$Matlab = (Get-Command matlab -ErrorAction Stop).Source

function Invoke-MatlabBatch {
    param([Parameter(Mandatory)][string]$Command)

    # MATLAB's Windows launcher may detach when this script is itself
    # invoked from a MATLAB system() call. Start-Process -Wait follows the
    # launched process tree, so the four regression stages remain serialized.
    $BatchArgument = '"' + $Command.Replace('"', '\"') + '"'
    $Process = Start-Process -FilePath $Matlab `
        -ArgumentList @('-batch', $BatchArgument) `
        -NoNewWindow -Wait -PassThru
    if ($Process.ExitCode -ne 0) {
        throw "MATLAB batch command failed with exit code $($Process.ExitCode)."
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
