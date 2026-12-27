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
$referenceHash = 'A59EEA0B36EFB7A53C10083D92267E1DE050BC47D7F5A2F015E328F6DC98150F'
if ((Get-FileHash -LiteralPath $approved -Algorithm SHA256).Hash -ne $referenceHash) {
    throw 'Approved design archive checksum mismatch.'
}
$evidence = Join-Path $root ('.local\heritage-qa\a2\capture-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
$native = Join-Path $evidence 'native'
$comparisons = Join-Path $evidence 'comparisons'
$refs = Join-Path $evidence 'references'
New-Item -ItemType Directory -Path $native,$comparisons,$refs | Out-Null
$size = & $Adb -s $Device shell wm size
if ($LASTEXITCODE -ne 0) { throw 'Could not read device dimensions.' }
$density = & $Adb -s $Device shell wm density
if ($LASTEXITCODE -ne 0) { throw 'Could not read device density.' }
$deviceInfo = @($size; $density)
$deviceInfo | Set-Content -LiteralPath (Join-Path $evidence 'device.log')
if (($deviceInfo -match 'Override') -or
    -not ($deviceInfo -match '1080x2400') -or -not ($deviceInfo -match '420')) {
    throw 'Select an Android emulator with native 1080x2400 at 420 dpi and no overrides.'
}
$temp = Join-Path $evidence 'tool-temp'
New-Item -ItemType Directory -Path $temp | Out-Null
$previousTemp = $env:TEMP
$previousTmp = $env:TMP
$env:TEMP = $temp
$env:TMP = $temp
$env:RIDEX_A2_CAPTURE_DIR = $native
try {
    $driverArgs = @('drive','--no-pub','-d',$Device,'--driver=test_driver/admin_heritage_a2_capture_driver.dart','--target=integration_test/admin_heritage_a2_capture_test.dart')
    # Windows PowerShell can turn redirected native stderr into ErrorRecords.
    # Continue collecting the stream and use the actual process exit code.
    $previousErrorPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $PSNativeCommandUseErrorActionPreference = $false
    $LASTEXITCODE = $null
    try {
        & $Flutter @driverArgs 2>&1 | ForEach-Object { $_.ToString() } |
            Tee-Object -FilePath (Join-Path $evidence 'flutter-drive.log')
        $flutterExit = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previousErrorPreference
    }
    if ($null -eq $flutterExit -or $flutterExit -ne 0) {
        throw "Native A2 capture failed (exit code $flutterExit)."
    }
} finally {
    Remove-Item Env:RIDEX_A2_CAPTURE_DIR
    $env:TEMP = $previousTemp
    $env:TMP = $previousTmp
}
if (@(Get-ChildItem -LiteralPath $native -Filter '*.png').Count -ne 20) {
    throw 'Expected twenty native PNG files.'
}
Add-Type -AssemblyName System.IO.Compression,System.IO.Compression.FileSystem,System.Drawing
foreach ($png in Get-ChildItem -LiteralPath $native -Filter '*.png') {
    $image = [Drawing.Image]::FromFile($png.FullName)
    try {
        if ($image.Width -ne 1080 -or $image.Height -ne 2400) {
            throw "Unexpected native screenshot dimensions for $($png.Name)."
        }
    } finally { $image.Dispose() }
}
$zip = [IO.Compression.ZipFile]::OpenRead($approved)
try {
    $stages = @(
        '00-admin-manage-hub',
        '03-admin-riders',
        '04-admin-drivers',
        '05-admin-driver-verification',
        '05b-admin-application-review'
    )
    foreach ($stage in $stages) {
        $modes = if ($stage -in @('00-admin-manage-hub','05b-admin-application-review')) {
            @('light-en')
        } else { @('light-en','dark-ar') }
        foreach ($mode in $modes) {
            $brightness,$locale = $mode.Split('-')
            $entry = $zip.GetEntry("ui-lab/screenshots/admin-complete/$mode/$stage.png")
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
                    $graphics.DrawString('LEFT: Approved reference',$font,[Drawing.Brushes]::Black,12,20)
                    $graphics.DrawString('RIGHT: Native Flutter',$font,[Drawing.Brushes]::Black,($leftWidth + 12),20)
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
} finally { $zip.Dispose() }
if (@(Get-ChildItem -LiteralPath $comparisons -Filter '*.png').Count -ne 8) {
    throw 'Expected eight approved-reference comparisons.'
}
Get-FileHash -LiteralPath $approved -Algorithm SHA256 |
    Select-Object Algorithm,Hash | ConvertTo-Json |
    Set-Content -LiteralPath (Join-Path $refs 'approved-archive-sha256.json')
$review = "$evidence.zip"
$reviewZip = [IO.Compression.ZipFile]::Open($review,[IO.Compression.ZipArchiveMode]::Create)
try {
    Get-ChildItem -LiteralPath $evidence -Recurse -File | ForEach-Object {
        $relative = $_.FullName.Substring($evidence.Length + 1)
        if (!$relative.StartsWith('tool-temp\',[StringComparison]::OrdinalIgnoreCase)) {
            $null = [IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
                $reviewZip,$_.FullName,$relative.Replace('\','/'))
        }
    }
} finally {
    $reviewZip.Dispose()
}
Get-FileHash -LiteralPath $review -Algorithm SHA256
