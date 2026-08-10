param([string]$Commit='cd586ef2358426c6c26b325f17e8e3d87941d1c2')
$ErrorActionPreference='Stop'
$verificationDir=Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot=(Resolve-Path (Join-Path $verificationDir '..\..')).Path
$files=@(
 'results/ton_prospective_validation_i6b4/prospective_validation_protocol_i6b4.json',
 'results/ton_prospective_validation_i6b4/PROSPECTIVE_VALIDATION_PROTOCOL_I6B4.md'
)
function Get-GitSha256([string]$Spec){
 $psi=[Diagnostics.ProcessStartInfo]::new();$psi.FileName=(Get-Command git).Source
 $psi.WorkingDirectory=$repoRoot;$psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
 $psi.RedirectStandardOutput=$true;$psi.RedirectStandardError=$true
 [void]$psi.ArgumentList.Add('show');[void]$psi.ArgumentList.Add($Spec)
 $p=[Diagnostics.Process]::new();$p.StartInfo=$psi;[void]$p.Start()
 $alg=[Security.Cryptography.SHA256]::Create();try{$hash=$alg.ComputeHash($p.StandardOutput.BaseStream)}finally{$alg.Dispose()}
 $p.WaitForExit();if($p.ExitCode){throw $p.StandardError.ReadToEnd()}
 ([BitConverter]::ToString($hash)).Replace('-','')
}
$records=@()
foreach($rel in $files){
 git diff --quiet $Commit -- $rel;if($LASTEXITCODE){throw "Protocol mutation: $rel"}
 $commitSha=Get-GitSha256 "$Commit`:$rel";$indexSha=Get-GitSha256 ":$rel"
 if($commitSha -ne $indexSha){throw "Protocol blob SHA mismatch: $rel"}
 $records += [ordered]@{path=$rel;commit_sha256=$commitSha;current_index_sha256=$indexSha;match=$true}
}
$record=[ordered]@{schema_version='i6b4.protocol_commit_record.v1';protocol_commit_sha=$Commit;protocol_mutation_count=0;scientific_protocol_unchanged=$true;files=$records;pass=$true}
$out=Join-Path $repoRoot 'results/ton_prospective_validation_i6b4/protocol_commit_record.json'
$record|ConvertTo-Json -Depth 8|Set-Content -LiteralPath $out -Encoding utf8
Write-Output "I6B4_PROTOCOL_COMMIT=$Commit"
Write-Output 'I6B4_PROTOCOL_MUTATION_COUNT=0'
Write-Output 'I6B4_PROTOCOL_IMMUTABILITY=PASS'
