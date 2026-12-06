param(
    [Parameter(Mandatory = $true)][string]$GameDir,
    [Parameter(Mandatory = $true)][string]$BundleDir
)

$ErrorActionPreference = 'Stop'
$log = Join-Path $GameDir 'zniw-fr-install.log'
$original = $null
$originalCreated = $false
$patchSuccessfullyApplied = $false

function Info([string]$Message) {
    $line = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') info: $Message"
    Write-Output $line
    Add-Content -LiteralPath $log -Value $line -Encoding UTF8
}

try {
    if (-not (Test-Path -LiteralPath $GameDir -PathType Container)) {
        throw "Game directory not found: $GameDir"
    }

    $xdelta = Join-Path $BundleDir 'xdelta3.exe'
    $checksums = Join-Path $BundleDir 'checksums.sha256'
    $assetsDir = Join-Path $BundleDir 'assets'
    $patchesDir = Join-Path $BundleDir 'patches'
    $videos = @('cavefire_pl', 'endcut_pl', 'intro_a_pl')

    foreach ($required in @($xdelta, $checksums)) {
        if (-not (Test-Path -LiteralPath $required -PathType Leaf)) {
            throw "Missing installer file: $required"
        }
    }
    if (-not (Test-Path -LiteralPath $assetsDir -PathType Container)) {
        throw "Missing assets directory: $assetsDir"
    }

    # Windows editions use CTGAME.exe + CTGAME.001 ... CTGAME.007.
    # Locate the executable recursively, as the selected directory may be a parent.
    $executables = @(Get-ChildItem -LiteralPath $GameDir -Filter 'CTGAME.exe' -File -Recurse)
    if ($executables.Count -ne 1) {
        throw "Expected exactly one CTGAME.exe in $GameDir (found $($executables.Count))"
    }
    $exe = $executables[0].FullName
    $data = $executables[0].DirectoryName
    Info "Found Windows AGS executable: $exe"

    $sources = @($exe)
    foreach ($number in 1..7) {
        $volume = Join-Path $data ('CTGAME.{0:000}' -f $number)
        if (-not (Test-Path -LiteralPath $volume -PathType Leaf)) {
            throw "Missing original AGS volume: $volume"
        }
        $sources += $volume
    }

    $original = Join-Path $data 'original.bin'
    $newExe = "$exe.new"
    $videoPaths = @($videos | ForEach-Object { Join-Path $data "$_.ogv" })

    # Assets are flat in the patch bundle, but .cdf files are stored in
    # static/<scene>/local/ on Windows. Find the exact filename recursively.
    $assets = @(Get-ChildItem -LiteralPath $assetsDir -File)
    if ($assets.Count -eq 0) { throw 'No assets found in patch bundle' }
    $assetCopies = @()
    foreach ($asset in $assets) {
        $destinations = @(Get-ChildItem -LiteralPath $GameDir -Filter $asset.Name -File -Recurse |
            Where-Object { $_.Name -eq $asset.Name })
        if ($destinations.Count -ne 1) {
            throw "Expected one destination for $($asset.Name) (found $($destinations.Count))"
        }
        $assetCopies += [pscustomobject]@{
            Source = $asset.FullName
            Target = $destinations[0].FullName
        }
    }

    $toBackup = @($sources) + @($videoPaths) + @($assetCopies | ForEach-Object { $_.Target })
    foreach ($file in $toBackup) {
        if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
            throw "Missing original file: $file"
        }
        if (Test-Path -LiteralPath "$file.bak") {
            throw "Backup already exists: $file.bak"
        }
    }
    $newFiles = @($newExe) + @($videoPaths | ForEach-Object { "$_.new" })
    foreach ($file in $newFiles) {
        if (Test-Path -LiteralPath $file) {
            throw "Temporary output already exists: $file"
        }
    }
    if (Test-Path -LiteralPath $original) {
        throw "Temporary original.bin already exists: $original"
    }

    # All expected output hashes (Windows EXE and videos) come from checksums.sha256.
    $hashes = @{}
    foreach ($line in (Get-Content -LiteralPath $checksums)) {
        if ($line -match '^([0-9a-fA-F]{64})\s+\*?(.+?)\s*$') {
            $name = [System.IO.Path]::GetFileName($Matches[2].Trim())
            if ($hashes.ContainsKey($name)) {
                throw "Duplicate SHA-256 for $name in checksums.sha256"
            }
            $hashes[$name] = $Matches[1].ToLowerInvariant()
        }
    }
    function Get-ExpectedHash([string]$FileName) {
        if (-not $hashes.ContainsKey($FileName)) {
            throw "Missing SHA-256 for $FileName in checksums.sha256"
        }
        return $hashes[$FileName]
    }
    function Verify-Hash([string]$Path, [string]$Expected, [string]$Description) {
        $actual = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
        if ($actual -ne $Expected) {
            throw "SHA-256 mismatch for $Description (actual: $actual)"
        }
    }

    Info 'Preparing original Windows AGS binary'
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
        '0d34cf42815b69d761ecf6b28127503379c68286b62788af248c18c0382aa6a1' {
            $patchVersion = 'steam'
            Info 'Windows Steam version detected'
        }
        '343161b87f385042f2b1c2daa270e029604f25ff301994fce769add854de32cd' {
            $patchVersion = 'gog'
            Info 'Windows GOG version detected'
        }
        default { throw "Unsupported Windows game version (SHA-256: $sourceChecksum)" }
    }

    Info 'Patching Windows AGS executable'
    $exePatch = Join-Path $patchesDir "CTGAME.${patchVersion}-windows.xdelta"
    if (-not (Test-Path -LiteralPath $exePatch -PathType Leaf)) {
        throw "Missing patch: $exePatch"
    }
    # Capture xdelta diagnostics in the persistent installer log, including on failure.
    # PowerShell 5.1 can promote native stderr to a terminating error with Stop.
    $xdeltaErrorLog = Join-Path $data 'xdelta3-error.log'
    $previousPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        & $xdelta -v -d -s $original $exePatch $newExe 2> $xdeltaErrorLog
        $exitCode = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $previousPreference
    }
    if (Test-Path -LiteralPath $xdeltaErrorLog -PathType Leaf) {
        foreach ($message in (Get-Content -LiteralPath $xdeltaErrorLog)) {
            Info "xdelta3: $message"
        }
    }
    if ($exitCode -ne 0) {
        throw "xdelta3 failed on CTGAME.exe ($exitCode); see $xdeltaErrorLog"
    }
    Verify-Hash $newExe (Get-ExpectedHash "$patchVersion.exe") 'CTGAME.exe'

    foreach ($video in $videos) {
        Info "Patching video $video"
        $source = Join-Path $data "$video.ogv"
        $patch = Join-Path $patchesDir "$video.xdelta"
        if (-not (Test-Path -LiteralPath $patch -PathType Leaf)) {
            throw "Missing patch: $patch"
        }
        & $xdelta -d -s $source $patch "$source.new"
        if ($LASTEXITCODE -ne 0) { throw "xdelta3 failed on $video ($LASTEXITCODE)" }
        Verify-Hash "$source.new" (Get-ExpectedHash "$video.ogv") "$video.ogv"
    }

    # Originals are untouched until all generated files have passed SHA-256.
    Info 'Backing up original files'
    foreach ($file in $sources) {
        Move-Item -LiteralPath $file -Destination "$file.bak"
    }
    Move-Item -LiteralPath $newExe -Destination $exe

    foreach ($source in $videoPaths) {
        Move-Item -LiteralPath $source -Destination "$source.bak"
        Move-Item -LiteralPath "$source.new" -Destination $source
    }

    Info 'Copying translated assets'
    foreach ($asset in $assetCopies) {
        Move-Item -LiteralPath $asset.Target -Destination "$($asset.Target).bak"
        Copy-Item -LiteralPath $asset.Source -Destination $asset.Target
    }

    $patchSuccessfullyApplied = $true
    Info 'French Windows patch successfully applied'
}
catch {
    $line = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') error: $($_.Exception.Message)"
    [Console]::Error.WriteLine($line)
    try { Add-Content -LiteralPath $log -Value $line -Encoding UTF8 } catch { }
    exit 1
}
finally {
    # Keep original.bin for troubleshooting if decoding, verification or installation failed.
    if ($patchSuccessfullyApplied -and $originalCreated -and $null -ne $original -and
        (Test-Path -LiteralPath $original -PathType Leaf)) {
        Remove-Item -LiteralPath $original -Force -ErrorAction SilentlyContinue
    }
}
