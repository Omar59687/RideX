param(
    [Parameter(Mandatory)][string]$Device,
    [Parameter(Mandatory)][string]$ApprovedArchive,
    [string]$Flutter = 'flutter',
    [string]$Adb = 'adb'
)
$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath (Join-Path $PSScriptRoot '..')
$root = (Get-Location).Path
$approved = (Resolve-Path -LiteralPath $ApprovedArchive).Path
if (!$approved.StartsWith("$root\", [StringComparison]::OrdinalIgnoreCase)) {
    throw 'Keep the approved archive inside the RideX checkout.'
}
$evidence = Join-Path $root ('.local\heritage-qa\d2\capture-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
$native = Join-Path $evidence 'native'
$comparisons = Join-Path $evidence 'comparisons'
$refs = Join-Path $evidence 'references'
New-Item -ItemType Directory -Path $native,$comparisons,$refs | Out-Null
$deviceInfo = @(& $Adb -s $Device shell wm size; & $Adb -s $Device shell wm density)
$deviceInfo | Set-Content -LiteralPath (Join-Path $evidence 'device.log')
if (($deviceInfo -match 'Override') -or
    -not ($deviceInfo -match '1080x2400') -or -not ($deviceInfo -match '420')) {
    throw 'Select an Android emulator with native 1080x2400 at 420 dpi and no overrides.'
}
$env:RIDEX_D2_CAPTURE_DIR = $native
try {
    $driverArgs = @('drive','-d',$Device,'--driver=test_driver/driver_heritage_d2_capture_driver.dart','--target=integration_test/driver_heritage_d2_capture_test.dart')
    & $Flutter @driverArgs 2>&1 | Tee-Object -FilePath (Join-Path $evidence 'flutter-drive.log')
    if ($LASTEXITCODE -ne 0) { throw 'Native D2 capture failed.' }
} finally {
    Remove-Item Env:RIDEX_D2_CAPTURE_DIR
}
if (@(Get-ChildItem -LiteralPath $native -Filter '*.png').Count -ne 12) {
    throw 'Expected twelve native PNG files.'
}

Add-Type -AssemblyName System.IO.Compression.FileSystem,System.Drawing
$zip = [IO.Compression.ZipFile]::OpenRead($approved)
try {
    foreach ($mode in @('light-en','dark-ar')) {
        $brightness,$locale = $mode.Split('-')
        foreach ($stage in @('03-navigate-to-pickup','04-passenger-pickup','05-active-trip')) {
            $entry = $zip.GetEntry("ui-lab/screenshots/driver-complete/$mode/$stage.png")
            if (!$entry) { throw "Approved reference missing for $mode/$stage." }
            $referencePath = Join-Path $refs "${stage}_${mode}.png"
            [IO.Compression.ZipFileExtensions]::ExtractToFile($entry,$referencePath)
            $nativePath = Join-Path $native "${stage}_${brightness}_${locale}.png"
            $left = [Drawing.Image]::FromFile($referencePath)
            $right = [Drawing.Image]::FromFile($nativePath)
            try {
                $leftWidth = [int]($left.Width * $right.Height / $left.Height)
                $canvas = [Drawing.Bitmap]::new($leftWidth + $right.Width,$right.Height + 82)
                $graphics = [Drawing.Graphics]::FromImage($canvas)
                $font = [Drawing.Font]::new('Segoe UI',23)
                try {
                    $graphics.Clear([Drawing.Color]::White)
                    $graphics.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
                    $graphics.DrawString('LEFT: Original Approved UI/UX Reference',$font,[Drawing.Brushes]::Black,12,20)
                    $graphics.DrawString('RIGHT: Current Native Flutter Implementation',$font,[Drawing.Brushes]::Black,($leftWidth + 12),20)
                    $graphics.DrawImage($left,0,82,$leftWidth,$right.Height)
                    $graphics.DrawImageUnscaled($right,$leftWidth,82)
                    $canvas.Save((Join-Path $comparisons "${stage}_${mode}.png"),[Drawing.Imaging.ImageFormat]::Png)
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
} finally {
    $zip.Dispose()
}
if (@(Get-ChildItem -LiteralPath $comparisons -Filter '*.png').Count -ne 6) {
    throw 'Expected six approved-reference comparisons.'
}
Get-FileHash -LiteralPath $approved -Algorithm SHA256 |
    Select-Object Algorithm,Hash | ConvertTo-Json |
    Set-Content -LiteralPath (Join-Path $refs 'approved-archive-sha256.json')
$review = "$evidence.zip"
[IO.Compression.ZipFile]::CreateFromDirectory($evidence,$review)
Get-FileHash -LiteralPath $review -Algorithm SHA256
