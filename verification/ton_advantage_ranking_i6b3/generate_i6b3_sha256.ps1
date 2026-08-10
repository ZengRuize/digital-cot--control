param([switch]$UseIndex)
$ErrorActionPreference='Stop'
$verificationDir=Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot=(Resolve-Path (Join-Path $verificationDir '..\..')).Path
$resultRel='results/ton_advantage_ranking_i6b3'
$verifyRel='verification/ton_advantage_ranking_i6b3'
$resultDir=Join-Path $repoRoot $resultRel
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
$paths=@()
$paths += Get-ChildItem -LiteralPath $resultDir -Recurse -File | Where-Object { $_.Name -notin @('SHA256SUMS_I6B3.txt','NORMATIVE_ARTIFACTS_I6B3.txt') } | ForEach-Object { $_.FullName.Substring($repoRoot.Length+1).Replace('\','/') }
$paths += Get-ChildItem -LiteralPath (Join-Path $repoRoot $verifyRel) -File | ForEach-Object { $_.FullName.Substring($repoRoot.Length+1).Replace('\','/') }
$paths=$paths | Sort-Object -Unique
$norm=Join-Path $resultDir 'NORMATIVE_ARTIFACTS_I6B3.txt'
[IO.File]::WriteAllLines($norm,$paths,[Text.UTF8Encoding]::new($false))
$paths += "$resultRel/NORMATIVE_ARTIFACTS_I6B3.txt"
if($UseIndex){
  Push-Location $repoRoot
  try{git add -- $paths;if($LASTEXITCODE){throw 'Failed to stage normative artifacts before index hashing'}}finally{Pop-Location}
}
$lines=foreach($rel in ($paths|Sort-Object -Unique)) {
  $hash=if($UseIndex){Get-GitObjectSha256 ":$rel"}else{(Get-FileHash -LiteralPath (Join-Path $repoRoot $rel) -Algorithm SHA256).Hash}
  "$hash  $rel"
}
[IO.File]::WriteAllLines((Join-Path $resultDir 'SHA256SUMS_I6B3.txt'),$lines,[Text.UTF8Encoding]::new($false))
if($UseIndex){Push-Location $repoRoot;try{git add -- "$resultRel/SHA256SUMS_I6B3.txt";if($LASTEXITCODE){throw 'Failed to stage SHA manifest'}}finally{Pop-Location}}
Write-Output "I6B3_SHA_RECORD_COUNT=$($lines.Count)"
