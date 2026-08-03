param(
    [string]$ProjectRoot = "",
    [string]$DestinationRoot = "E:\\DigitalCOTCache\\i6a",
    [string]$FutureTempRoot = "E:\\Temp\\zengruize"
)

$ErrorActionPreference = "Stop"

if ([string]::IsNullOrWhiteSpace($ProjectRoot)) {
    $ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\\..")).Path
} else {
    $ProjectRoot = (Resolve-Path -LiteralPath $ProjectRoot).Path
}

$source = [IO.Path]::GetFullPath((Join-Path $ProjectRoot `
    "results\\ton_code_only_vivado_cosim_i6a\\case_bank"))
$destinationRootFull = [IO.Path]::GetFullPath($DestinationRoot)
$destination = [IO.Path]::GetFullPath((Join-Path `
    $destinationRootFull "case_bank"))
$futureTempFull = [IO.Path]::GetFullPath($FutureTempRoot)
$expectedSourcePrefix = [IO.Path]::GetFullPath((Join-Path `
    $ProjectRoot "results\\ton_code_only_vivado_cosim_i6a"))

if (-not $source.StartsWith($expectedSourcePrefix,
        [StringComparison]::OrdinalIgnoreCase)) {
    throw "Refusing unexpected source path: $source"
}
if (-not $destination.StartsWith("E:\",
        [StringComparison]::OrdinalIgnoreCase)) {
    throw "DestinationRoot must resolve to drive E:."
}
if (-not $futureTempFull.StartsWith("E:\",
        [StringComparison]::OrdinalIgnoreCase)) {
    throw "FutureTempRoot must resolve to drive E:."
}
if (-not (Test-Path -LiteralPath $source -PathType Container)) {
    throw "i6A case bank is missing: $source"
}

$sourceItem = Get-Item -LiteralPath $source -Force
if ($sourceItem.LinkType -eq "Junction") {
    $target = [IO.Path]::GetFullPath([string]$sourceItem.Target)
    if (-not $target.Equals($destination,
            [StringComparison]::OrdinalIgnoreCase)) {
        throw "Existing junction points to an unexpected target: $target"
    }
    Write-Output "I6A_CACHE_RELOCATION_ALREADY_APPLIED=1"
    Write-Output "I6A_CACHE_JUNCTION=$source"
    Write-Output "I6A_CACHE_TARGET=$target"
    exit 0
}

$active = @(Get-CimInstance Win32_Process | Where-Object {
    ($_.CommandLine -like "*run_resumable_transient_matrix_i6a.ps1*") -or
    ($_.CommandLine -like "*validate_ton_transient_matrix_i6a*design_i6a*") -or
    ($_.CommandLine -like "*design_i6a*validate_ton_transient_matrix_i6a*")
})
if ($active.Count -gt 0) {
    $ids = ($active.ProcessId | Sort-Object -Unique) -join ","
    throw "Refusing to move an active i6A case bank; process IDs: $ids"
}
if (Test-Path -LiteralPath $destination) {
    throw "Destination already exists and is not an approved junction target: $destination"
}

function Get-ContentManifest {
    param([string]$Root)

    $rootFull = [IO.Path]::GetFullPath($Root)
    $rows = foreach ($file in Get-ChildItem -LiteralPath $rootFull `
            -Recurse -File -Force | Sort-Object FullName) {
        [pscustomobject]@{
            RelativePath = [IO.Path]::GetRelativePath(
                $rootFull, $file.FullName).Replace('\\', '/')
            Length = [long]$file.Length
            SHA256 = (Get-FileHash -LiteralPath $file.FullName `
                -Algorithm SHA256).Hash
        }
    }
    return @($rows)
}

function Test-ManifestsEqual {
    param($Left, $Right)

    if ($Left.Count -ne $Right.Count) {
        return $false
    }
    for ($index = 0; $index -lt $Left.Count; $index++) {
        if ($Left[$index].RelativePath -ne $Right[$index].RelativePath -or
                $Left[$index].Length -ne $Right[$index].Length -or
                $Left[$index].SHA256 -ne $Right[$index].SHA256) {
            return $false
        }
    }
    return $true
}

$sourceManifest = Get-ContentManifest -Root $source
$sourceBytes = [long](($sourceManifest | Measure-Object Length -Sum).Sum)
New-Item -ItemType Directory -Force -Path $destinationRootFull | Out-Null
New-Item -ItemType Directory -Path $destination | Out-Null

try {
    Get-ChildItem -LiteralPath $source -Force | ForEach-Object {
        Copy-Item -LiteralPath $_.FullName -Destination $destination `
            -Recurse -Force
    }
    $destinationManifest = Get-ContentManifest -Root $destination
    if (-not (Test-ManifestsEqual $sourceManifest $destinationManifest)) {
        throw "Source and destination content manifests differ."
    }

    # Both absolute paths were validated above. Delete only after byte hashes
    # prove that every source file has an identical destination copy.
    Remove-Item -LiteralPath $source -Recurse -Force
    New-Item -ItemType Junction -Path $source -Target $destination | Out-Null
} catch {
    throw
}

$junction = Get-Item -LiteralPath $source -Force
$junctionTarget = [IO.Path]::GetFullPath([string]$junction.Target)
if ($junction.LinkType -ne "Junction" -or
        -not $junctionTarget.Equals($destination,
        [StringComparison]::OrdinalIgnoreCase)) {
    throw "The final case-bank junction did not validate."
}

New-Item -ItemType Directory -Force -Path $futureTempFull | Out-Null
[Environment]::SetEnvironmentVariable("TEMP", $futureTempFull, "User")
[Environment]::SetEnvironmentVariable("TMP", $futureTempFull, "User")

Write-Output "I6A_CACHE_RELOCATION_PASS=1"
Write-Output "I6A_CACHE_FILE_COUNT=$($sourceManifest.Count)"
Write-Output "I6A_CACHE_BYTES=$sourceBytes"
Write-Output "I6A_CACHE_JUNCTION=$source"
Write-Output "I6A_CACHE_TARGET=$destination"
Write-Output "USER_TEMP=$futureTempFull"
Write-Output "USER_TMP=$futureTempFull"
