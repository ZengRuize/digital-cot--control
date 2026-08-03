param(
    [string]$ProjectRoot = "",
    [string]$Commit = "HEAD"
)

$ErrorActionPreference = "Stop"
if ([string]::IsNullOrWhiteSpace($ProjectRoot)) {
    $ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
}

function Invoke-GitText {
    param([string[]]$Arguments)

    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = "git"
    $start.WorkingDirectory = $ProjectRoot
    $start.UseShellExecute = $false
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    foreach ($argument in $Arguments) {
        $null = $start.ArgumentList.Add($argument)
    }
    $process = [Diagnostics.Process]::Start($start)
    $stdout = $process.StandardOutput.ReadToEnd()
    $stderr = $process.StandardError.ReadToEnd()
    $process.WaitForExit()
    if ($process.ExitCode -ne 0) {
        throw "git $($Arguments -join ' ') failed: $stderr"
    }
    return $stdout
}

function Get-GitBlobBytes {
    param([string]$ObjectSpec)

    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = "git"
    $start.WorkingDirectory = $ProjectRoot
    $start.UseShellExecute = $false
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $null = $start.ArgumentList.Add("cat-file")
    $null = $start.ArgumentList.Add("blob")
    $null = $start.ArgumentList.Add($ObjectSpec)
    $process = [Diagnostics.Process]::Start($start)
    $stderrTask = $process.StandardError.ReadToEndAsync()
    $stream = [IO.MemoryStream]::new()
    try {
        $process.StandardOutput.BaseStream.CopyTo($stream)
        $process.WaitForExit()
        $stderr = $stderrTask.Result
        if ($process.ExitCode -ne 0) {
            throw "git cat-file blob $ObjectSpec failed: $stderr"
        }
        # Prevent PowerShell from enumerating a byte array into pipeline
        # elements.  In particular, preserve an empty Git blob as byte[0]
        # instead of converting it to a null pipeline result.
        return ,$stream.ToArray()
    }
    finally {
        $stream.Dispose()
        $process.Dispose()
    }
}

function Get-Sha256Hex {
    param(
        [Parameter(Mandatory = $false)]
        [AllowNull()]
        [AllowEmptyCollection()]
        [byte[]]$Bytes
    )

    $algorithm = [Security.Cryptography.SHA256]::Create()
    try {
        if ($null -eq $Bytes) {
            $Bytes = [byte[]]::new(0)
        }
        return [Convert]::ToHexString(
            $algorithm.ComputeHash(
                $Bytes, 0, $Bytes.Length)).ToLowerInvariant()
    }
    finally {
        $algorithm.Dispose()
    }
}

$resolvedCommit = (Invoke-GitText @(
    "rev-parse", "--verify", "$Commit^{commit}")).Trim()
$checksumRelative = "results/ton_code_only_vivado_cosim_i6a/SHA256SUMS.txt"
$normativeRelative = "results/ton_code_only_vivado_cosim_i6a/NORMATIVE_ARTIFACTS.txt"
$utf8 = [Text.UTF8Encoding]::new($false, $true)

$checksumBytes = Get-GitBlobBytes "${resolvedCommit}:$checksumRelative"
$checksumText = $utf8.GetString($checksumBytes)
$expected = [ordered]@{}
foreach ($line in $checksumText -split "`r?`n") {
    if ([string]::IsNullOrWhiteSpace($line)) {
        continue
    }
    if ($line -notmatch '^([0-9a-fA-F]{64})  (.+)$') {
        throw "Invalid SHA256SUMS line in commit $resolvedCommit`: $line"
    }
    $relative = $Matches[2]
    if ($expected.Contains($relative)) {
        throw "Duplicate SHA256SUMS entry in commit: $relative"
    }
    $expected[$relative] = $Matches[1].ToLowerInvariant()
}
if ($expected.Count -eq 0) {
    throw "The committed SHA256SUMS.txt contains no entries."
}

$normativeBytes = Get-GitBlobBytes "${resolvedCommit}:$normativeRelative"
$normativeText = $utf8.GetString($normativeBytes)
$listed = @($normativeText -split "`r?`n" |
    Where-Object { $_ -and -not $_.StartsWith("#") } |
    Sort-Object -Unique)
$expectedListed = @(@($expected.Keys) + $checksumRelative |
    Sort-Object -Unique)
$manifestDifference = Compare-Object $listed $expectedListed
if ($manifestDifference) {
    throw "Committed NORMATIVE_ARTIFACTS.txt does not match SHA256SUMS.txt."
}

foreach ($relative in $expected.Keys) {
    $bytes = Get-GitBlobBytes "${resolvedCommit}:$relative"
    $actual = Get-Sha256Hex $bytes
    if ($actual -ne $expected[$relative]) {
        throw "Committed blob SHA256 mismatch: $relative"
    }
}

Write-Output "I6A_COMMIT_ARTIFACT_VERIFY=PASS"
Write-Output "I6A_COMMIT=$resolvedCommit"
Write-Output "I6A_COMMIT_ARTIFACT_COUNT=$($expected.Count)"
