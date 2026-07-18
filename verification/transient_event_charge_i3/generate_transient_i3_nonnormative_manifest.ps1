[CmdletBinding()]
param(
    [switch]$Verify
)

$ErrorActionPreference = 'Stop'
$ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$ResultsRoot = Join-Path $ProjectRoot 'results\transient_event_charge_i3'
$ManifestPath = Join-Path $ResultsRoot 'NON_NORMATIVE_ARTIFACTS.json'
$RuntimeDirectories = @(
    'logs',
    'smoke',
    'cache',
    'replay_debug',
    'event_debug',
    'charge_debug',
    'snapshot_bank',
    'replay_bank',
    'event_case_bank',
    'action_snapshot_bank',
    'action_case_bank'
)

function Get-RelativePath {
    param([Parameter(Mandatory)][string]$Path)
    return ([IO.Path]::GetRelativePath($ProjectRoot, $Path)).Replace('\', '/')
}

function Add-ReferencedPath {
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()]
        [Collections.Generic.HashSet[string]]$Set,
        [AllowNull()][object]$Value
    )
    if ($null -eq $Value -or $Value -isnot [string]) {
        return
    }
    $candidate = $Value.Replace('/', [IO.Path]::DirectorySeparatorChar)
    if (-not [IO.Path]::IsPathRooted($candidate)) {
        $candidate = Join-Path $ProjectRoot $candidate
    }
    if (-not (Test-Path -LiteralPath $candidate -PathType Leaf)) {
        return
    }
    $relative = Get-RelativePath -Path (Resolve-Path -LiteralPath $candidate).Path
    if ($relative -notmatch '^results/transient_event_charge_i3/' -or
        $relative -match '(^|/)(logs|smoke|cache|replay_debug|event_debug|charge_debug)(/|$)' -or
        $relative -match '(^|/)[^/]*progress[^/]*\.json$' -or
        $relative -match '\.lock$') {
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
    if ($null -eq $Node -or $Node -is [string]) {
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
                Add-ReferencedPath -Set $Set -Value $property.Value
            }
            Collect-ReferencedPaths -Node $property.Value -Set $Set
        }
    }
}

function Get-AuthoritativeSet {
    $set = [Collections.Generic.HashSet[string]]::new(
        [StringComparer]::OrdinalIgnoreCase)
    Get-ChildItem -LiteralPath $ResultsRoot -File -Filter '*.json' |
        Where-Object {
            $_.Name -notmatch 'progress' -and
            $_.Name -ne 'NON_NORMATIVE_ARTIFACTS.json'
        } |
        ForEach-Object {
            $json = Get-Content -LiteralPath $_.FullName -Raw | ConvertFrom-Json
            Collect-ReferencedPaths -Node $json -Set $set
        }
    return $set
}

function Get-Classification {
    param([Parameter(Mandatory)][string]$RelativePath)
    if ($RelativePath -match '/logs/') {
        return 'HISTORICAL_LOG'
    }
    if ($RelativePath -match '/smoke/') {
        return 'SMOKE_EVIDENCE'
    }
    if ($RelativePath -match '/(replay_debug|event_debug|charge_debug)/') {
        return 'DEBUG_OR_FAILURE_EVIDENCE'
    }
    if ($RelativePath -match 'progress.*\.json$' -or
        $RelativePath -match '\.lock$') {
        return 'RUNTIME_STATE'
    }
    if ($RelativePath -match 'NON_NORMATIVE|QUALIFICATION_FAIL') {
        return 'DECLARED_NON_NORMATIVE_FAILURE'
    }
    return 'NON_AUTHORITATIVE_CONTENT_HASH_ARTIFACT'
}

function Get-CurrentInventory {
    $authoritative = Get-AuthoritativeSet
    $tracked = [Collections.Generic.HashSet[string]]::new(
        [StringComparer]::OrdinalIgnoreCase)
    git -C $ProjectRoot ls-files -- results/transient_event_charge_i3 |
        ForEach-Object { [void]$tracked.Add($_.Replace('\', '/')) }

    $candidates = [Collections.Generic.List[IO.FileInfo]]::new()
    foreach ($directory in $RuntimeDirectories) {
        $path = Join-Path $ResultsRoot $directory
        if (Test-Path -LiteralPath $path -PathType Container) {
            Get-ChildItem -LiteralPath $path -File -Recurse |
                ForEach-Object { $candidates.Add($_) }
        }
    }
    Get-ChildItem -LiteralPath $ResultsRoot -File |
        Where-Object {
            $_.Name -match 'progress' -or $_.Extension -eq '.lock'
        } |
        ForEach-Object { $candidates.Add($_) }

    $rows = [Collections.Generic.List[object]]::new()
    foreach ($file in ($candidates | Sort-Object FullName -Unique)) {
        $relative = Get-RelativePath -Path $file.FullName
        if ($authoritative.Contains($relative)) {
            continue
        }
        $rows.Add([pscustomobject][ordered]@{
            path = $relative
            classification = Get-Classification -RelativePath $relative
            sha256 = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
            bytes = [long]$file.Length
            git_tracked = $tracked.Contains($relative)
            last_write_utc = $file.LastWriteTimeUtc.ToString('o')
        })
    }
    return @($rows)
}

if ($Verify) {
    if (-not (Test-Path -LiteralPath $ManifestPath -PathType Leaf)) {
        throw "Non-normative manifest is missing: $ManifestPath"
    }
    $saved = Get-Content -LiteralPath $ManifestPath -Raw | ConvertFrom-Json
    $current = @(Get-CurrentInventory)
    if ($saved.file_count -ne $current.Count) {
        throw "Non-normative file count changed: saved=$($saved.file_count) current=$($current.Count)"
    }
    $savedMap = @{}
    foreach ($row in $saved.files) {
        $savedMap[$row.path] = $row.sha256
    }
    foreach ($row in $current) {
        if (-not $savedMap.ContainsKey($row.path) -or
            $savedMap[$row.path] -ne $row.sha256) {
            throw "Non-normative artifact changed or is unlisted: $($row.path)"
        }
    }
    'TRANSIENT_I3_NONNORMATIVE_VERIFY_PASS=1'
    "TRANSIENT_I3_NONNORMATIVE_FILE_COUNT=$($current.Count)"
    exit 0
}

$inventory = @(Get-CurrentInventory)
$payload = [ordered]@{
    schema_version = 'transient-i3-nonnormative-manifest-v1'
    generated_at_utc = [DateTime]::UtcNow.ToString('o')
    policy = 'Preserved evidence excluded from normative SHA and scientific aggregation; never deleted to manufacture PASS.'
    normative_manifest = 'results/transient_event_charge_i3/SHA256SUMS.txt'
    file_count = $inventory.Count
    total_bytes = [long](($inventory | Measure-Object -Property bytes -Sum).Sum)
    files = $inventory
}
$tempPath = "$ManifestPath.tmp"
$json = ($payload | ConvertTo-Json -Depth 6) -replace "`r`n", "`n"
[IO.File]::WriteAllText($tempPath, $json + "`n", [Text.UTF8Encoding]::new($false))
Move-Item -LiteralPath $tempPath -Destination $ManifestPath -Force
'TRANSIENT_I3_NONNORMATIVE_GENERATE_PASS=1'
"TRANSIENT_I3_NONNORMATIVE_FILE_COUNT=$($inventory.Count)"
"TRANSIENT_I3_NONNORMATIVE_TOTAL_BYTES=$($payload.total_bytes)"
