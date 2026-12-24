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
$evidence = Join-Path $root ('.local\heritage-qa\a4\capture-' + [guid]::NewGuid().ToString())
$native = Join-Path $evidence 'native'
New-Item -ItemType Directory -Force -Path $native | Out-Null
$previousCapture = $env:RIDEX_A4_CAPTURE_DIR
$env:RIDEX_A4_CAPTURE_DIR = $native
try {
    $previousErrorPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $PSNativeCommandUseErrorActionPreference = $false
    try {
        & $Flutter build apk --debug --no-pub --android-skip-build-dependency-validation --target=integration_test/admin_heritage_a4_capture_test.dart 2>&1 |
            ForEach-Object { $_.ToString() } |
            Tee-Object -FilePath (Join-Path $evidence 'flutter-build.log')
        $buildExit = $LASTEXITCODE
        if ($null -eq $buildExit -or $buildExit -ne 0) {
            throw "Android build failed. Logs are in $evidence"
        }
        $apk = Join-Path $root 'build\app\outputs\flutter-apk\app-debug.apk'
        if (!(Test-Path -LiteralPath $apk)) { throw 'Built APK not found.' }
        & $Flutter drive --no-pub -d $Device --driver=test_driver/admin_heritage_a4_capture_driver.dart --target=integration_test/admin_heritage_a4_capture_test.dart "--use-application-binary=$apk" 2>&1 |
            ForEach-Object { $_.ToString() } |
            Tee-Object -FilePath (Join-Path $evidence 'flutter-drive.log')
        $driveExit = $LASTEXITCODE
        if ($null -eq $driveExit -or $driveExit -ne 0) {
            throw "Android capture failed. Logs are in $evidence"
        }
    } finally { $ErrorActionPreference = $previousErrorPreference }
} finally { $env:RIDEX_A4_CAPTURE_DIR = $previousCapture }
$images = @(Get-ChildItem -LiteralPath $native -Filter '*.png' -File)
if ($images.Count -ne 16 -or -not (Test-Path -LiteralPath (Join-Path $native 'manifest.json'))) {
    throw 'Expected sixteen native screenshots and a manifest.'
}
if ($ApprovedArchive) {
    Add-Type -AssemblyName System.IO.Compression,System.IO.Compression.FileSystem,System.Drawing
    $comparisons = Join-Path $evidence 'comparisons'
    New-Item -ItemType Directory -Path $comparisons | Out-Null
    $zipFile = [IO.Compression.ZipFile]::OpenRead($approved)
    try {
        foreach ($stage in @('08-admin-support','09-admin-reports','10-admin-account','10b-admin-preferences')) {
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
                    } finally { $font.Dispose(); $graphics.Dispose(); $canvas.Dispose() }
                } finally { $right.Dispose(); $left.Dispose() }
            }
        }
    } finally { $zipFile.Dispose() }
}
$archive = $evidence + '.zip'
$paths = @($native, (Join-Path $evidence 'flutter-build.log'), (Join-Path $evidence 'flutter-drive.log'))
if ($ApprovedArchive) { $paths += $comparisons }
Compress-Archive -LiteralPath $paths -DestinationPath $archive
Get-Item -LiteralPath $archive | Select-Object FullName, Length
Get-FileHash -LiteralPath $archive -Algorithm SHA256
