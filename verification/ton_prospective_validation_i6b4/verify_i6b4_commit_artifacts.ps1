[CmdletBinding()]
param([string]$Commit = '')

$ErrorActionPreference = 'Stop'
$verificationDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot = (Resolve-Path (Join-Path $verificationDir '..\..')).Path
$resultRel = 'results/ton_prospective_validation_i6b4'
$manifest = Join-Path $repoRoot "$resultRel/SHA256SUMS_I6B4.txt"
$normative = Join-Path $repoRoot "$resultRel/NORMATIVE_ARTIFACTS_I6B4.txt"
if (-not (Test-Path -LiteralPath $manifest)) { throw 'SHA256SUMS_I6B4.txt missing.' }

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

$count = 0
foreach ($line in Get-Content -LiteralPath $manifest) {
    if ($line -notmatch '^([0-9A-Fa-f]{64})  (.+)$') { throw "Malformed SHA line: $line" }
    $expected = $Matches[1].ToUpperInvariant()
    $relative = $Matches[2]
    $path = Join-Path $repoRoot $relative
    if (-not (Test-Path -LiteralPath $path)) { throw "Missing artifact: $relative" }
    $spec = if ($Commit) { "$Commit`:$relative" } else { ":$relative" }
    $actual = Get-GitObjectSha256 $spec
    if ($actual -ne $expected) { throw "SHA mismatch: $relative" }
    $count++
}

Push-Location $repoRoot
try {
    $base = 'a270a52e1ee4a66dc879df5e596b0ab4250b7a2d'
    $changed = @(
        git diff --name-only $base
        git ls-files --others --exclude-standard
    ) | Where-Object { $_ } | Sort-Object -Unique
    $bad = @($changed | Where-Object {
        $_ -notlike 'verification/ton_prospective_validation_i6b4/*' -and
        $_ -notlike 'results/ton_prospective_validation_i6b4/*'
    })
    if ($bad.Count) { throw "Protected path changes: $($bad -join ', ')" }
    if ($Commit) {
        git cat-file -e "$Commit^{commit}" 2>$null
        if ($LASTEXITCODE) { throw "Commit not found: $Commit" }
        $tree = @(git ls-tree -r --name-only $Commit)
        foreach ($line in Get-Content -LiteralPath $normative) {
            if ($line -and $line -notin $tree) { throw "Commit missing artifact: $line" }
        }
        $commitDiff = @(git diff --name-only $Commit -- `
            verification/ton_prospective_validation_i6b4 `
            results/ton_prospective_validation_i6b4)
        if ($commitDiff.Count) { throw "Working files differ from commit: $($commitDiff -join ', ')" }
    }
}
finally { Pop-Location }

Write-Output 'I6B4_SHA_VERIFY=PASS'
Write-Output "I6B4_SHA_RECORD_COUNT=$count"
Write-Output 'I6B4_COMMIT_ARTIFACT_VERIFY=PASS'
