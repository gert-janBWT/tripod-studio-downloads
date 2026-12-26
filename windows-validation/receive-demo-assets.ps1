$ErrorActionPreference = 'Stop'
$branch = 'refs/heads/demo-053-encrypted-transport'
$workspace = Join-Path $env:RUNNER_TEMP 'bwt-transfer'
$archive = Join-Path $env:RUNNER_TEMP 'bwt-transfer.tar'
$keyFile = Join-Path $env:RUNNER_TEMP 'bwt-transfer-private.json'
$feed = Get-Content -Raw -LiteralPath (Join-Path $PSScriptRoot 'demo-053-feed.json') | ConvertFrom-Json
$expected = @{}
foreach ($entry in @($feed.release) + @($feed.release.patches)) {
    $expected[([Uri]::new($entry.url)).Segments[-1]] = $entry.sha256
}

New-Item -ItemType Directory -Force -Path $workspace | Out-Null
$deadline = (Get-Date).AddMinutes(11)
do {
    $tip = git ls-remote origin $branch
    if ($LASTEXITCODE) { throw 'Unable to find the release transfer branch' }
    if ($tip) { break }
    Start-Sleep -Seconds 10
} while ((Get-Date) -lt $deadline)
if (!$tip) { throw 'The encrypted transfer did not arrive' }

git fetch --depth=1 origin $branch
if ($LASTEXITCODE) { throw 'Unable to fetch encrypted release assets' }
git archive --format=tar --output=$archive FETCH_HEAD transfer
if ($LASTEXITCODE) { throw 'Unable to collect encrypted release assets' }
tar -xf $archive -C $workspace
if ($LASTEXITCODE) { throw 'Unable to unpack encrypted release assets' }

$transfer = Join-Path $workspace 'transfer'
$manifest = Get-Content -Raw -LiteralPath (Join-Path $transfer 'manifest.json') | ConvertFrom-Json
if ($manifest.run -ne $env:GITHUB_RUN_ID -or $manifest.files.Count -ne $expected.Count) { throw 'Transfer does not match this release run' }

$rsa = [System.Security.Cryptography.RSA]::Create()
try {
    $parts = Get-Content -Raw -LiteralPath $keyFile | ConvertFrom-Json
    $parameters = [System.Security.Cryptography.RSAParameters]::new()
    foreach ($name in 'Modulus','Exponent','D','P','Q','DP','DQ','InverseQ') {
        $parameters.$name = [Convert]::FromBase64String($parts.$name)
    }
    $rsa.ImportParameters($parameters)
    $key = $rsa.Decrypt([Convert]::FromBase64String($manifest.key), [System.Security.Cryptography.RSAEncryptionPadding]::OaepSHA256)
} finally {
    $rsa.Dispose()
    Remove-Item -LiteralPath $keyFile -Force
}

$aes = [System.Security.Cryptography.AesGcm]::new($key, 16)
$paths = @()
try {
    foreach ($asset in $manifest.files) {
        $name = $asset.name
        if (!$expected.ContainsKey($name) -or $asset.parts -lt 1 -or $asset.parts -gt 12) { throw 'Unexpected release asset' }
        $encryptedPath = Join-Path $workspace 'payload.enc'
        $output = [IO.File]::Open($encryptedPath, [IO.FileMode]::Create)
        try {
            for ($part=0; $part -lt $asset.parts; $part++) {
                $partName = '{0}.{1:D2}.enc' -f $name, $part
                $inputFile = [IO.File]::OpenRead((Join-Path $transfer $partName))
                try { $inputFile.CopyTo($output) } finally { $inputFile.Dispose() }
            }
        } finally { $output.Dispose() }
        $cipher = [IO.File]::ReadAllBytes($encryptedPath)
        $plain = [byte[]]::new($cipher.Length)
        $nonce = [Convert]::FromBase64String($asset.nonce)
        $tag = [Convert]::FromBase64String($asset.tag)
        $aad = [Text.Encoding]::UTF8.GetBytes($name)
        $aes.Decrypt($nonce,$cipher,$tag,$plain,$aad)
        $path = Join-Path $workspace $name
        [IO.File]::WriteAllBytes($path, $plain)
        if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant() -ne $expected[$name]) { throw "Release hash mismatch: $name" }
        $expected.Remove($name)
        $paths += $path
    }
} finally {
    $aes.Dispose()
}
if ($expected.Count) { throw 'A release asset was missing from the transfer' }
if ((gh api "repos/$env:GITHUB_REPOSITORY/releases" --jq '.[]|select(.tag_name=="demolition-demolition-0.2.53")|.draft') -ne 'true') {throw 'Expected unpublished Demolition 053'}
gh release upload demolition-demolition-0.2.53 --repo $env:GITHUB_REPOSITORY @paths
if ($LASTEXITCODE) { throw 'GitHub rejected the draft release upload' }
Write-Output "Verified and uploaded $($paths.Count) draft release assets."
