param(
    [Parameter(Mandatory = $true)][string]$GameDir,
    [Parameter(Mandatory = $true)][string]$BundleDir
)

$ErrorActionPreference = 'Stop'
$log = Join-Path $GameDir 'zniw-fr-install.log'
$originalCreated = $false
$original = $null

function Info([string]$Message) {
    $line = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') info: $Message"
    Write-Output $line
    Add-Content -LiteralPath $log -Value $line -Encoding UTF8
}

try {
    # Steam: data/CTGAME.ags ; GOG: game/data/CTGAME.ags
    $agsFile = Get-ChildItem -LiteralPath $GameDir -Filter '*.ags' -File -Recurse |
        Select-Object -First 1
    if ($null -eq $agsFile) {
        throw "Cannot find AGS file in $GameDir"
    }
    $ags = $agsFile.FullName
    $data = $agsFile.DirectoryName
    $prefix = [System.IO.Path]::GetFileNameWithoutExtension($ags)
    $original = Join-Path $data 'original.bin'
    $xdelta = Join-Path $BundleDir 'xdelta3.exe'
    $checksums = Join-Path $BundleDir 'checksums.sha256'
    $assetsDir = Join-Path $BundleDir 'assets'
    $videos = @('cavefire_pl', 'endcut_pl', 'intro_a_pl')

    # The original game uses CTGAME.ags, CTGAME.001, CTGAME.002, ...
    $volumes = @(Get-ChildItem -LiteralPath $data -File |
        Where-Object { $_.Name -match ('^{0}\.0[0-9]+$' -f [regex]::Escape($prefix)) } |
        Sort-Object Name |
        ForEach-Object { $_.FullName })
    if ($volumes.Count -eq 0) {
        throw 'Missing original AGS volumes (CTGAME.001, ...).'
    }
    $sources = @($ags) + $volumes
    $videoPaths = @($videos | ForEach-Object { Join-Path $data "$_.ogv" })
    $assets = @(Get-ChildItem -LiteralPath $assetsDir -File)
    if ($assets.Count -eq 0) { throw 'No assets found.' }

    $assetTargets = @($assets | ForEach-Object { Join-Path $data $_.Name })
    $toBackup = @($sources) + @($videoPaths) + @($assetTargets)
    foreach ($file in $toBackup) {
        if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
            throw "Missing original file: $file"
        }
        if (Test-Path -LiteralPath "$file.bak") {
            throw "Backup already exists: $file.bak"
        }
    }

    $newFiles = @("$ags.new") + @($videoPaths | ForEach-Object { "$_.new" })
    foreach ($file in $newFiles) {
        if (Test-Path -LiteralPath $file) {
            throw "Temporary output already exists: $file"
        }
    }
    if (Test-Path -LiteralPath $original) {
        throw "Temporary original.bin already exists: $original"
    }

    # Read the sha256sum-generated checksums file.
    $hashes = @{}
    foreach ($line in (Get-Content -LiteralPath $checksums)) {
        if ($line -match '^([0-9a-fA-F]{64})\s+\*?(.+)$') {
            $name = [System.IO.Path]::GetFileName($Matches[2])
            $hashes[$name] = $Matches[1]
        }
    }

    function Verify-Hash([string]$Path, [string]$Name) {
        if (-not $hashes.ContainsKey($Name)) {
            throw "Missing expected SHA-256 for $Name"
        }
        $actual = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
        if ($actual -ne $hashes[$Name]) {
            throw "SHA-256 mismatch: $Name"
        }
    }

    Info 'Preparing original AGS archive'
    $output = [System.IO.File]::Open($original, [System.IO.FileMode]::CreateNew,
        [System.IO.FileAccess]::Write)
    $originalCreated = $true
    try {
        foreach ($file in $sources) {
            $input = [System.IO.File]::OpenRead($file)
            try { $input.CopyTo($output) }
            finally { $input.Dispose() }
        }
    }
    finally { $output.Dispose() }

    Info 'Detecting game version'
    $sourceChecksum = (Get-FileHash -LiteralPath $original -Algorithm SHA256).Hash.ToLowerInvariant()
    switch ($sourceChecksum) {
        '2ab04134bc2ce3777df55258bf2d746eaf625a3faf539b29d06cab21d9252152' {
            $patchVersion = 'steam'
            Info 'Steam version detected'
        }
        'f859633199dad582db3bdb9a9cba222a052ebcc62e7f434c0284b1672ccdc7b9' {
            $patchVersion = 'gog'
            Info 'GOG version detected'
        }
        default { throw 'Unsupported game version' }
    }

    Info 'Patching AGS archive'
    $agsPatch = Join-Path $BundleDir "patches\CTGAME.$patchVersion.xdelta"
    & $xdelta -d -s $original $agsPatch "$ags.new"
    if ($LASTEXITCODE -ne 0) { throw "xdelta3 failed on $prefix.ags ($LASTEXITCODE)" }

    # Same lookup as grep "$PATCH_VERSION.ags" in install.sh.
    $agsHashNames = @($hashes.Keys | Where-Object { $_ -like "*$patchVersion.ags" })
    if ($agsHashNames.Count -ne 1) {
        throw "Expected exactly one SHA-256 entry for $patchVersion.ags"
    }
    Verify-Hash "$ags.new" $agsHashNames[0]

    foreach ($video in $videos) {
        Info "Patching video $video"
        $source = Join-Path $data "$video.ogv"
        $patch = Join-Path $BundleDir "patches\$video.xdelta"
        & $xdelta -d -s $source $patch "$source.new"
        if ($LASTEXITCODE -ne 0) { throw "xdelta3 failed on $video ($LASTEXITCODE)" }
        Verify-Hash "$source.new" "$video.ogv"
    }

    # Do not change any original until all four outputs have passed SHA-256.
    Info 'Backing up original files'
    foreach ($file in $sources) {
        Move-Item -LiteralPath $file -Destination "$file.bak"
    }
    Move-Item -LiteralPath "$ags.new" -Destination $ags

    foreach ($source in $videoPaths) {
        Move-Item -LiteralPath $source -Destination "$source.bak"
        Move-Item -LiteralPath "$source.new" -Destination $source
    }

    Info 'Copying translated assets'
    foreach ($asset in $assets) {
        $target = Join-Path $data $asset.Name
        Move-Item -LiteralPath $target -Destination "$target.bak"
        Copy-Item -LiteralPath $asset.FullName -Destination $target
    }

    Info 'French patch successfully applied'
}
catch {
    $line = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') error: $($_.Exception.Message)"
    [Console]::Error.WriteLine($line)
    try { Add-Content -LiteralPath $log -Value $line -Encoding UTF8 } catch { }
    exit 1
}
finally {
    if ($originalCreated -and (Test-Path -LiteralPath $original)) {
        Remove-Item -LiteralPath $original -Force -ErrorAction SilentlyContinue
    }
}
