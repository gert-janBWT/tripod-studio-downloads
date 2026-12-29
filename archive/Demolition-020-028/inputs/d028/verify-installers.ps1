$ErrorActionPreference = 'Stop'
function Test-PreviousUpdater {
$ErrorActionPreference='Stop'
$f=$env:TRIPOD_UPDATE_FILE
if((Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash.ToLowerInvariant() -cne $env:TRIPOD_UPDATE_SHA256){throw 'Hash mismatch'}
$s=Get-AuthenticodeSignature -LiteralPath $f
if($env:TRIPOD_UPDATE_TRUST -ceq 'unsigned-preview') {
 if($s.Status -ne 'NotSigned'){throw 'Expected an unsigned preview installer'}
} else {
 if($env:TRIPOD_UPDATE_TRUST -cne 'signed' -or $s.Status -ne 'Valid' -or $null -eq $s.SignerCertificate -or $s.SignerCertificate.Subject -cne $env:TRIPOD_UPDATE_PUBLISHER -or $null -eq $s.TimeStamperCertificate){throw 'Publisher verification failed'}
}
$v=(Get-Item -LiteralPath $f).VersionInfo
if($v.ProductName -cne 'Tripod Studio Demolition' -or $v.ProductVersion -cne $env:TRIPOD_UPDATE_DISPLAY_VERSION -or $v.FileVersion -cne ($env:TRIPOD_UPDATE_VERSION+'.0')){throw 'Installer identity mismatch'}
if($env:TRIPOD_UPDATE_TRUST -ceq 'unsigned-preview' -and $v.FileDescription -cne ('Tripod Studio Demolition '+$env:TRIPOD_UPDATE_DISPLAY_VERSION+' '+$env:TRIPOD_UPDATE_KIND)){throw 'Wrong preview installer identity'}
}
function Test-CurrentUpdater {
$ErrorActionPreference='Stop'
$f=$env:TRIPOD_UPDATE_FILE
if((Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash.ToLowerInvariant() -cne $env:TRIPOD_UPDATE_SHA256){throw 'Hash mismatch'}
$s=Get-AuthenticodeSignature -LiteralPath $f
if($env:TRIPOD_UPDATE_TRUST -ceq 'unsigned-preview') {
 if($s.Status -ne 'NotSigned'){throw 'Expected an unsigned preview installer'}
} else {
 if($env:TRIPOD_UPDATE_TRUST -cne 'signed' -or $s.Status -ne 'Valid' -or $null -eq $s.SignerCertificate -or $s.SignerCertificate.Subject -cne $env:TRIPOD_UPDATE_PUBLISHER -or $null -eq $s.TimeStamperCertificate){throw 'Publisher verification failed'}
}
$v=(Get-Item -LiteralPath $f).VersionInfo
$installerName=$v.ProductName
if($installerName -cnotin @('Tripod Studio Demolition','BWT Studios Demolition') -or $v.ProductVersion -cne $env:TRIPOD_UPDATE_DISPLAY_VERSION -or $v.FileVersion -cne ($env:TRIPOD_UPDATE_VERSION+'.0')){throw 'Installer identity mismatch'}
if($env:TRIPOD_UPDATE_TRUST -ceq 'unsigned-preview' -and $v.FileDescription -cne ($installerName+' '+$env:TRIPOD_UPDATE_DISPLAY_VERSION+' '+$env:TRIPOD_UPDATE_KIND)){throw 'Wrong preview installer identity'}
}
$feed = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'feed-template.json') -Raw | ConvertFrom-Json
$env:TRIPOD_UPDATE_TRUST = 'unsigned-preview'
$env:TRIPOD_UPDATE_VERSION = '0.1.28'
$env:TRIPOD_UPDATE_DISPLAY_VERSION = 'd.1.028'
$env:TRIPOD_UPDATE_KIND = 'Update'
foreach ($patch in $feed.release.patches) {
  $env:TRIPOD_UPDATE_FILE = Join-Path $PSScriptRoot ([IO.Path]::GetFileName($patch.url))
  $env:TRIPOD_UPDATE_SHA256 = $patch.sha256
  Test-PreviousUpdater
  Test-CurrentUpdater
  Write-Output "Both updaters accepted the patch from $($patch.baseVersion)."
}
