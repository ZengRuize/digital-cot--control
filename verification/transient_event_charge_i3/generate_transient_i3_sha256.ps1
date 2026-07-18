[CmdletBinding()]
param(
    [switch]$Verify
)

$ErrorActionPreference = 'Stop'
$ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$ResultsRoot = Join-Path $ProjectRoot 'results\transient_event_charge_i3'
$VerificationRoot = Join-Path $ProjectRoot 'verification\transient_event_charge_i3'
$ManifestPath = Join-Path $ResultsRoot 'SHA256SUMS.txt'

function Get-RelativePath {
    param([Parameter(Mandatory)][string]$Path)
    $relative = [IO.Path]::GetRelativePath($ProjectRoot, $Path)
    return $relative.Replace('\', '/')
}

function Add-PathValue {
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()]
        [Collections.Generic.HashSet[string]]$Set,
        [AllowNull()][object]$Value
    )
    if ($null -eq $Value -or $Value -isnot [string]) {
        return
    }
    $candidate = $Value.Replace('/', [IO.Path]::DirectorySeparatorChar)
    if ([IO.Path]::IsPathRooted($candidate)) {
        $absolute = $candidate
    }
    else {
        $absolute = Join-Path $ProjectRoot $candidate
    }
    if (-not (Test-Path -LiteralPath $absolute -PathType Leaf)) {
        return
    }
    $relative = Get-RelativePath -Path (Resolve-Path -LiteralPath $absolute).Path
    if ($relative -notmatch '^(results/transient_event_charge_i3|verification/transient_event_charge_i3)/') {
        return
    }
    if ($relative -match '(^|/)(logs|smoke|cache|replay_debug|event_debug|charge_debug)(/|$)' -or
        $relative -match '(^|/)[^/]*progress[^/]*\.json$' -or
        $relative -match '\.lock$' -or
        $relative -eq 'results/transient_event_charge_i3/SHA256SUMS.txt') {
        return
    }
    [void]$Set.Add($relative)
}

function Collect-ReferencedPaths {
    param(
        [AllowNull()][object]$Node,
        [Parameter(Mandatory)][AllowEmptyCollection()]
        [Collections.Generic.HashSet[string]]$Set
    )
    if ($null -eq $Node) {
        return
    }
    if ($Node -is [string]) {
        return
    }
    if ($Node -is [Collections.IDictionary]) {
        foreach ($key in $Node.Keys) {
            $value = $Node[$key]
            if ($key -in @('path', 'case_mat')) {
                Add-PathValue -Set $Set -Value $value
            }
            Collect-ReferencedPaths -Node $value -Set $Set
        }
        return
    }
    if ($Node -is [Collections.IEnumerable] -and $Node -isnot [pscustomobject]) {
        foreach ($item in $Node) {
            Collect-ReferencedPaths -Node $item -Set $Set
        }
        return
    }
    if ($Node -is [pscustomobject]) {
        foreach ($property in $Node.PSObject.Properties) {
            if ($property.Name -in @('path', 'case_mat')) {
                Add-PathValue -Set $Set -Value $property.Value
            }
            Collect-ReferencedPaths -Node $property.Value -Set $Set
        }
    }
}

function Get-NormativeFiles {
    $set = [Collections.Generic.HashSet[string]]::new(
        [StringComparer]::OrdinalIgnoreCase)

    Get-ChildItem -LiteralPath $VerificationRoot -File -Recurse |
        Where-Object {
            $_.Extension -in @('.m', '.md', '.ps1', '.slx') -and
            $_.FullName -notmatch '[\\/]slprj[\\/]'
        } |
        ForEach-Object { [void]$set.Add((Get-RelativePath -Path $_.FullName)) }

    Get-ChildItem -LiteralPath $ResultsRoot -File |
        Where-Object {
            $_.Name -ne 'SHA256SUMS.txt' -and
            $_.Name -notmatch 'progress' -and
            $_.Extension -ne '.lock'
        } |
        ForEach-Object { [void]$set.Add((Get-RelativePath -Path $_.FullName)) }

    $figureRoot = Join-Path $ResultsRoot 'figures'
    if (Test-Path -LiteralPath $figureRoot) {
        Get-ChildItem -LiteralPath $figureRoot -File -Recurse -Filter '*.png' |
            ForEach-Object { [void]$set.Add((Get-RelativePath -Path $_.FullName)) }
    }

    Get-ChildItem -LiteralPath $ResultsRoot -File -Filter '*.json' |
        Where-Object { $_.Name -notmatch 'progress' } |
        ForEach-Object {
            $json = Get-Content -LiteralPath $_.FullName -Raw | ConvertFrom-Json
            Collect-ReferencedPaths -Node $json -Set $set
        }

    return @($set) | Sort-Object
}

function Get-HashLine {
    param([Parameter(Mandatory)][string]$RelativePath)
    $absolute = Join-Path $ProjectRoot $RelativePath.Replace(
        '/', [IO.Path]::DirectorySeparatorChar)
    $hash = (Get-FileHash -LiteralPath $absolute -Algorithm SHA256).Hash.ToLowerInvariant()
    return "$hash  $RelativePath"
}

$expectedFiles = @(Get-NormativeFiles)
if ($expectedFiles.Count -eq 0) {
    throw 'No normative i3 files were found.'
}

if ($Verify) {
    if (-not (Test-Path -LiteralPath $ManifestPath -PathType Leaf)) {
        throw "SHA manifest is missing: $ManifestPath"
    }
    $lines = @(Get-Content -LiteralPath $ManifestPath |
        Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    $manifest = [Collections.Generic.Dictionary[string,string]]::new(
        [StringComparer]::OrdinalIgnoreCase)
    foreach ($line in $lines) {
        if ($line -notmatch '^([0-9a-fA-F]{64})  (.+)$') {
            throw "Malformed SHA line: $line"
        }
        if ($manifest.ContainsKey($Matches[2])) {
            throw "Duplicate SHA path: $($Matches[2])"
        }
        $manifest.Add($Matches[2], $Matches[1].ToLowerInvariant())
    }
    $expectedSet = [Collections.Generic.HashSet[string]]::new(
        [StringComparer]::OrdinalIgnoreCase)
    $expectedSet.UnionWith([string[]]$expectedFiles)
    $manifestSet = [Collections.Generic.HashSet[string]]::new(
        [StringComparer]::OrdinalIgnoreCase)
    $manifestSet.UnionWith([string[]]$manifest.Keys)
    if (-not $expectedSet.SetEquals($manifestSet)) {
        $missing = @($expectedSet | Where-Object { -not $manifestSet.Contains($_) })
        $extra = @($manifestSet | Where-Object { -not $expectedSet.Contains($_) })
        throw "SHA path set mismatch. Missing=[$($missing -join ', ')] Extra=[$($extra -join ', ')]"
    }
    foreach ($relative in $expectedFiles) {
        $actual = (Get-HashLine -RelativePath $relative).Substring(0, 64)
        if ($actual -ne $manifest[$relative]) {
            throw "SHA mismatch: $relative"
        }
    }
    "TRANSIENT_I3_SHA256_VERIFY_PASS=1"
    "TRANSIENT_I3_SHA256_FILE_COUNT=$($expectedFiles.Count)"
    exit 0
}

$output = foreach ($relative in $expectedFiles) {
    Get-HashLine -RelativePath $relative
}
$tempPath = "$ManifestPath.tmp"
[IO.File]::WriteAllText(
    $tempPath,
    (($output -join "`n") + "`n"),
    [Text.UTF8Encoding]::new($false))
Move-Item -LiteralPath $tempPath -Destination $ManifestPath -Force
"TRANSIENT_I3_SHA256_GENERATE_PASS=1"
"TRANSIENT_I3_SHA256_FILE_COUNT=$($expectedFiles.Count)"
"TRANSIENT_I3_SHA256_PATH=$(Get-RelativePath -Path $ManifestPath)"
