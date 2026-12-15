$ErrorActionPreference = 'Stop'
$root = Join-Path $env:LOCALAPPDATA 'Programs\Tripod Studio Accounts'
$download = Join-Path $env:RUNNER_TEMP 'bwt-installers'
$inventoryPath = 'App/resources/app/update-installation.json'
$repo = 'gert-janBWT/tripod-studio-downloads'
New-Item -ItemType Directory -Path $download -Force | Out-Null

function Fetch([string]$version, [string]$name, [string]$hash) {
    $file = Join-Path $download $name
    gh release download "accounts-accounts-$version" --repo $repo --pattern $name --dir $download
    if ($LASTEXITCODE) { throw "Download failed for $name" }
    if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant() -ne $hash) { throw "Hash mismatch for $name" }
    return $file
}

function Install([string]$file) {
    $process = Start-Process -FilePath $file -ArgumentList '/S' -Wait -PassThru
    if ($process.ExitCode) { throw "Setup exited $($process.ExitCode) for $file" }
}

function Assert-Installation([string]$version) {
    $inventory = Get-Content -Raw -LiteralPath (Join-Path $root $inventoryPath) | ConvertFrom-Json
    if ($inventory.product -ne 'accounts' -or $inventory.edition -ne 'accounts' -or $inventory.version -ne $version) { throw 'Wrong product or version installed' }
    foreach ($entry in $inventory.files) {
        $path = Join-Path $root $entry.path
        $file = Get-Item -LiteralPath $path
        if ($file.Length -ne $entry.size) { throw "Wrong file length: $($entry.path)" }
        if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant() -ne $entry.sha256) { throw "Wrong file hash: $($entry.path)" }
    }
    $key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\TripodStudioAccounts'
    $entry = Get-ItemProperty $key
    if ($entry.InstallLocation -ne $root -or $entry.DisplayName -ne 'BWT Studios') { throw 'Wrong installed product identity' }
    $shortcut = Join-Path ([Environment]::GetFolderPath('Programs')) 'BWT Studios\BWT Studios.lnk'
    if (!(Test-Path -LiteralPath $shortcut)) { throw 'Program shortcut missing' }
    $association = Get-ItemProperty 'HKCU:\Software\Classes\BWTStudios.Document\shell\open\command'
    if ($association.'(default)' -notlike '*BWT Studios.exe*') { throw 'Native .studio handler missing' }
    Write-Output "Verified $version, $(@($inventory.files).Count) files, Windows registration and shortcuts."
}

$base = Fetch '1.1.16' 'accounts-accounts-1.1.16-win-x64.exe' 'dabe78b1835fcf75b3e32b45e000093493e5b07b174c0ef3926e4e4227eb2bdb'
Install $base
Assert-Installation '1.1.16'
