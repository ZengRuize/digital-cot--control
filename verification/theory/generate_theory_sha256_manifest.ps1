[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$ResultsRoot = Join-Path $ProjectRoot 'results\theory_validation'
$Output = Join-Path $ResultsRoot 'SHA256SUMS.txt'

if (-not (Test-Path -LiteralPath $ResultsRoot -PathType Container)) {
    throw "Theory result directory is missing: $ResultsRoot"
}

$Files = @(
    Get-ChildItem -LiteralPath $PSScriptRoot -File
    Get-ChildItem -LiteralPath $ResultsRoot -File |
        Where-Object { $_.FullName -ne $Output }
) | Sort-Object FullName

if ($Files.Count -eq 0) {
    throw 'No theory validation files were found to hash.'
}

$TextExtensions = @(
    '.m', '.v', '.sv', '.do', '.ps1', '.md', '.json', '.cfg',
    '.tcl', '.csv', '.log', '.txt', '.bat'
)
$Utf8NoBom = [System.Text.UTF8Encoding]::new($false)
foreach ($File in $Files) {
    $Extension = [System.IO.Path]::GetExtension($File.FullName).ToLowerInvariant()
    if ($TextExtensions -contains $Extension) {
        $Original = [System.IO.File]::ReadAllText($File.FullName)
        $Normalized = $Original.Replace("`r`n", "`n").Replace("`r", "`n")
        $Normalized = [System.Text.RegularExpressions.Regex]::Replace(
            $Normalized,
            '[ \t]+(?=\n|$)',
            ''
        )
        $Normalized = $Normalized.TrimEnd("`n") + "`n"
        if ($Normalized -cne $Original) {
            [System.IO.File]::WriteAllText(
                $File.FullName,
                $Normalized,
                $Utf8NoBom
            )
        }
    }
}

$Lines = foreach ($File in $Files) {
    $Prefix = $ProjectRoot.TrimEnd('\') + '\'
    if (-not $File.FullName.StartsWith(
        $Prefix,
        [System.StringComparison]::OrdinalIgnoreCase
    )) {
        throw "Refusing to hash a file outside the project: $($File.FullName)"
    }
    $Relative = $File.FullName.Substring($Prefix.Length).Replace('\', '/')
    $Hash = (Get-FileHash -LiteralPath $File.FullName `
        -Algorithm SHA256).Hash.ToLowerInvariant()
    "$Hash *$Relative"
}

[System.IO.File]::WriteAllText(
    $Output,
    ($Lines -join "`n") + "`n",
    $Utf8NoBom
)

Write-Host "THEORY_SHA256_MANIFEST=$Output"
Write-Host "THEORY_SHA256_FILE_COUNT=$($Lines.Count)"
