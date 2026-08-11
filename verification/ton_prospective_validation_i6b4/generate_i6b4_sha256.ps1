[CmdletBinding()]
param([switch]$UseIndex)

$ErrorActionPreference = 'Stop'
$verificationDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot = (Resolve-Path (Join-Path $verificationDir '..\..')).Path
$resultRel = 'results/ton_prospective_validation_i6b4'
$verifyRel = 'verification/ton_prospective_validation_i6b4'
$resultDir = Join-Path $repoRoot $resultRel

function Get-GitObjectSha256([string]$spec) {
    $psi = [Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = (Get-Command git).Source
    $psi.WorkingDirectory = $repoRoot
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    [void]$psi.ArgumentList.Add('show')
    [void]$psi.ArgumentList.Add($spec)
    $process = [Diagnostics.Process]::new()
    $process.StartInfo = $psi
    [void]$process.Start()
    $algorithm = [Security.Cryptography.SHA256]::Create()
    try { $hash = $algorithm.ComputeHash($process.StandardOutput.BaseStream) }
    finally { $algorithm.Dispose() }
    $process.WaitForExit()
    $errorText = $process.StandardError.ReadToEnd()
    if ($process.ExitCode -ne 0) { throw "git show failed for $spec : $errorText" }
    return ([BitConverter]::ToString($hash)).Replace('-', '')
}

$paths = @()
$paths += Get-ChildItem -LiteralPath $resultDir -Recurse -File |
    Where-Object { $_.Name -notin @('SHA256SUMS_I6B4.txt', 'NORMATIVE_ARTIFACTS_I6B4.txt') } |
    ForEach-Object { $_.FullName.Substring($repoRoot.Length + 1).Replace('\', '/') }
$paths += Get-ChildItem -LiteralPath (Join-Path $repoRoot $verifyRel) -File |
    ForEach-Object { $_.FullName.Substring($repoRoot.Length + 1).Replace('\', '/') }
$paths = $paths | Sort-Object -Unique
$normativePath = Join-Path $resultDir 'NORMATIVE_ARTIFACTS_I6B4.txt'
[IO.File]::WriteAllLines($normativePath, $paths, [Text.UTF8Encoding]::new($false))
$paths += "$resultRel/NORMATIVE_ARTIFACTS_I6B4.txt"

if ($UseIndex) {
    Push-Location $repoRoot
    try {
        git add -- $paths
        if ($LASTEXITCODE) { throw 'Failed to stage normative i6B-4 artifacts.' }
    }
    finally { Pop-Location }
}

$lines = foreach ($relative in ($paths | Sort-Object -Unique)) {
    $hash = if ($UseIndex) {
        Get-GitObjectSha256 ":$relative"
    }
    else {
        (Get-FileHash -LiteralPath (Join-Path $repoRoot $relative) -Algorithm SHA256).Hash
    }
    "$hash  $relative"
}
$shaPath = Join-Path $resultDir 'SHA256SUMS_I6B4.txt'
[IO.File]::WriteAllLines($shaPath, $lines, [Text.UTF8Encoding]::new($false))
if ($UseIndex) {
    Push-Location $repoRoot
    try {
        git add -- "$resultRel/SHA256SUMS_I6B4.txt"
        if ($LASTEXITCODE) { throw 'Failed to stage i6B-4 SHA manifest.' }
    }
    finally { Pop-Location }
}
Write-Output "I6B4_SHA_RECORD_COUNT=$($lines.Count)"
