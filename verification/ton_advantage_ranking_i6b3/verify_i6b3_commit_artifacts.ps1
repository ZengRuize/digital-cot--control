param([string]$Commit='')
$ErrorActionPreference='Stop'
$verificationDir=Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot=(Resolve-Path (Join-Path $verificationDir '..\..')).Path
$manifest=Join-Path $repoRoot 'results/ton_advantage_ranking_i6b3/SHA256SUMS_I6B3.txt'
if(-not (Test-Path -LiteralPath $manifest)){throw 'SHA256SUMS_I6B3.txt missing'}
function Get-GitObjectSha256([string]$spec){
  $psi=[Diagnostics.ProcessStartInfo]::new();$psi.FileName=(Get-Command git).Source
  $psi.WorkingDirectory=$repoRoot;$psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
  $psi.RedirectStandardOutput=$true;$psi.RedirectStandardError=$true
  [void]$psi.ArgumentList.Add('show');[void]$psi.ArgumentList.Add($spec)
  $p=[Diagnostics.Process]::new();$p.StartInfo=$psi;[void]$p.Start()
  $alg=[Security.Cryptography.SHA256]::Create()
  try{$hash=$alg.ComputeHash($p.StandardOutput.BaseStream)}finally{$alg.Dispose()}
  $p.WaitForExit();$err=$p.StandardError.ReadToEnd()
  if($p.ExitCode -ne 0){throw "git show failed for $spec : $err"}
  return ([BitConverter]::ToString($hash)).Replace('-','')
}
$count=0
foreach($line in Get-Content -LiteralPath $manifest){
  if($line -notmatch '^([0-9A-Fa-f]{64})  (.+)$'){throw "Malformed SHA line: $line"}
  $expected=$Matches[1].ToUpperInvariant();$rel=$Matches[2];$path=Join-Path $repoRoot $rel
  if(-not (Test-Path -LiteralPath $path)){throw "Missing artifact: $rel"}
  $spec=if($Commit){"$Commit`:$rel"}else{":$rel"}
  $actual=Get-GitObjectSha256 $spec
  if($actual -ne $expected){throw "SHA mismatch: $rel"};$count++
}
Push-Location $repoRoot
try{
  $base='8c180dc1e1172edbc035c54d349a750a5b80a265'
  $changed=@(git diff --name-only $base;git ls-files --others --exclude-standard) | Where-Object {$_}
  $bad=@($changed | Where-Object {$_ -notlike 'verification/ton_advantage_ranking_i6b3/*' -and $_ -notlike 'results/ton_advantage_ranking_i6b3/*'})
  if($bad.Count){throw "Protected path changes: $($bad -join ', ')"}
  if($Commit){
    git cat-file -e "$Commit^{commit}" 2>$null;if($LASTEXITCODE){throw "Commit not found: $Commit"}
    $tree=@(git ls-tree -r --name-only $Commit)
    foreach($line in Get-Content -LiteralPath (Join-Path $repoRoot 'results/ton_advantage_ranking_i6b3/NORMATIVE_ARTIFACTS_I6B3.txt')){if($line -and $line -notin $tree){throw "Commit missing artifact: $line"}}
    $commitDiff=@(git diff --name-only $Commit -- verification/ton_advantage_ranking_i6b3 results/ton_advantage_ranking_i6b3)
    if($commitDiff.Count){throw "Working files differ from commit: $($commitDiff -join ', ')"}
  }
} finally {Pop-Location}
Write-Output "I6B3_SHA_VERIFY=PASS"
Write-Output "I6B3_SHA_RECORD_COUNT=$count"
Write-Output "I6B3_COMMIT_ARTIFACT_VERIFY=PASS"
