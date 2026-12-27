param(
    [Parameter(Mandatory)][string]$Device,
    [string]$ApprovedArchive,
    [string]$Flutter = 'flutter'
)
$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath (Join-Path $PSScriptRoot '..')
$root = (Get-Location).Path
if ($ApprovedArchive) {
    $approved = (Resolve-Path -LiteralPath $ApprovedArchive).Path
    if ((Get-FileHash -LiteralPath $approved -Algorithm SHA256).Hash -ne 'A59EEA0B36EFB7A53C10083D92267E1DE050BC47D7F5A2F015E328F6DC98150F') {
        throw 'Approved reference archive checksum mismatch.'
    }
}
$evidence = Join-Path $root ('.local\heritage-qa\a3\capture-' + [guid]::NewGuid().ToString())
$native = Join-Path $evidence 'native'
New-Item -ItemType Directory -Force -Path $native | Out-Null
$previousCapture = $env:RIDEX_A3_CAPTURE_DIR
$env:RIDEX_A3_CAPTURE_DIR = $native
try {
    $previousErrorPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $PSNativeCommandUseErrorActionPreference = $false
    $LASTEXITCODE = $null
    try {
        & $Flutter drive --no-pub -d $Device --driver=test_driver/admin_heritage_a3_capture_driver.dart --target=integration_test/admin_heritage_a3_capture_test.dart 2>&1 |
            ForEach-Object { $_.ToString() } |
            Tee-Object -FilePath (Join-Path $evidence 'flutter-drive.log')
        $flutterExit = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previousErrorPreference
    }
    if ($null -eq $flutterExit -or $flutterExit -ne 0) {
        throw "Android capture failed with exit code $flutterExit. Logs are in $evidence"
    }
} finally {
    $env:RIDEX_A3_CAPTURE_DIR = $previousCapture
}
$images = @(Get-ChildItem -LiteralPath $native -Filter '*.png' -File)
if ($images.Count -ne 8 -or -not (Test-Path -LiteralPath (Join-Path $native 'manifest.json'))) {
    throw 'Expected eight native screenshots and a manifest.'
}
if ($ApprovedArchive) {
    Add-Type -AssemblyName System.IO.Compression,System.IO.Compression.FileSystem,System.Drawing
    $comparisons = Join-Path $evidence 'comparisons'
    New-Item -ItemType Directory -Path $comparisons | Out-Null
    $zipFile = [IO.Compression.ZipFile]::OpenRead($approved)
    try {
        foreach ($stage in @('06-admin-trips','07-admin-finances')) {
            foreach ($mode in @('light-en','dark-ar')) {
                $brightness,$locale = $mode.Split('-')
                $entry = $zipFile.GetEntry("ui-lab/screenshots/admin-complete/$mode/$stage.png")
                if (!$entry) { throw "Missing reference $mode/$stage" }
                $referencePath = Join-Path $evidence ('reference-' + $stage + '-' + $mode + '.png')
                [IO.Compression.ZipFileExtensions]::ExtractToFile($entry,$referencePath)
                $nativePath = Join-Path $native ($stage + '_' + $brightness + '_' + $locale + '.png')
                $left = [Drawing.Image]::FromFile($referencePath)
                $right = [Drawing.Image]::FromFile($nativePath)
                try {
                    $leftWidth = [int]($left.Width * $right.Height / $left.Height)
                    $canvas = [Drawing.Bitmap]::new($leftWidth + $right.Width, $right.Height + 70)
                    $graphics = [Drawing.Graphics]::FromImage($canvas)
                    $font = [Drawing.Font]::new('Segoe UI', 20)
                    try {
                        $graphics.Clear([Drawing.Color]::White)
                        $graphics.DrawString('Approved reference', $font, [Drawing.Brushes]::Black, 12, 16)
                        $graphics.DrawString('Native Flutter', $font, [Drawing.Brushes]::Black, ($leftWidth + 12), 16)
                        $graphics.DrawImage($left, 0, 70, $leftWidth, $right.Height)
                        $graphics.DrawImageUnscaled($right, $leftWidth, 70)
                        $canvas.Save((Join-Path $comparisons ($stage + '_' + $mode + '.png')), [Drawing.Imaging.ImageFormat]::Png)
                    } finally {
                        $font.Dispose()
                        $graphics.Dispose()
                        $canvas.Dispose()
                    }
                } finally {
                    $right.Dispose()
                    $left.Dispose()
                }
            }
        }
    } finally { $zipFile.Dispose() }
}
$archive = $evidence + '.zip'
$paths = @($native)
if ($ApprovedArchive) { $paths += $comparisons }
$paths += (Join-Path $evidence 'flutter-drive.log')
Compress-Archive -LiteralPath $paths -DestinationPath $archive
Get-Item -LiteralPath $archive | Select-Object FullName, Length
Get-FileHash -LiteralPath $archive -Algorithm SHA256
