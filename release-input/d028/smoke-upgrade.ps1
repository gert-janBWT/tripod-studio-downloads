$ErrorActionPreference = 'Stop'
$baseline = Join-Path $env:RUNNER_TEMP 'demolition-027.exe'
Invoke-WebRequest -UseBasicParsing -Uri 'https://github.com/gert-janBWT/tripod-studio-downloads/releases/download/demolition-demolition-0.1.27/demolition-demolition-0.1.27-win-x64.exe' -OutFile $baseline
if ((Get-FileHash -LiteralPath $baseline).Hash.ToLowerInvariant() -cne 'c45807b2c4fba051a1ac95302e4793c49dd6610e98e6605e2bc317b89cae5d6c') { throw 'Baseline download hash mismatch' }
$installDir = Join-Path $env:LOCALAPPDATA 'Programs\Tripod Studio Demolition'
$inventory = Join-Path $installDir 'App\resources\app\update-installation.json'
$profile = Join-Path $env:APPDATA 'Tripod Studio Demolition'
function Install-Silently($file) {
  $process = Start-Process -FilePath $file -ArgumentList '/S' -Wait -PassThru
  if ($process.ExitCode -ne 0) { throw "Installer exit code: $($process.ExitCode)" }
}
Install-Silently $baseline
if ((Get-Content -LiteralPath $inventory -Raw | ConvertFrom-Json).version -cne '0.1.27') { throw 'Baseline did not install' }
New-Item -ItemType Directory -Force -Path $profile | Out-Null
$marker = Join-Path $profile 'audit-local-profile.txt'
Set-Content -LiteralPath $marker -Value 'preserve-profile'
$markerHash = (Get-FileHash -LiteralPath $marker).Hash
$patch = Join-Path $PSScriptRoot 'demolition-demolition-0.1.28-from-0.1.27-patch-win-x64.exe'
Install-Silently $patch
if ((Get-FileHash -LiteralPath $inventory).Hash.ToLowerInvariant() -cne '9a09b5a6e3dfd8bcf197c60998530abc5bca4f2a0f02fb604b394db7c6db1eb8') { throw 'Installed target inventory hash mismatch' }
if ((Get-FileHash -LiteralPath $marker).Hash -cne $markerHash) { throw 'Preview profile data changed' }
$displayName = (Get-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\TripodStudioDemolition').DisplayName
if ($displayName -cne 'BWT Studios Demolition') { throw 'Unexpected Windows app display name' }
Write-Output 'Installed d.1.027 and applied d.1.028 on Windows. The target inventory and preview profile marker match.'
