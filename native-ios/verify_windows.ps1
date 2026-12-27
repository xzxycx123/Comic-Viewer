# Offline fixture/format check. This does not run Swift, UIKit or the iOS simulator.
using namespace System.Drawing
using namespace System.Drawing.Imaging
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$sample = Join-Path $PSScriptRoot 'JMGlass/Sample'
$data = Get-Content -LiteralPath (Join-Path $sample 'catalog.json') -Encoding utf8 -Raw | ConvertFrom-Json
$root = Join-Path $PSScriptRoot ("build/check-" + [Guid]::NewGuid().ToString('N') + "/Documents")
$folder = Join-Path $root 'Pictures'
New-Item -ItemType Directory -Path $folder -Force | Out-Null

function Get-PixelDigest([Bitmap]$Bitmap) {
    $rect = [Rectangle]::new(0,0,$Bitmap.Width,$Bitmap.Height)
    $pixels = $Bitmap.LockBits($rect,[ImageLockMode]::ReadOnly,[PixelFormat]::Format32bppArgb)
    try {
        $buffer = [byte[]]::new($pixels.Stride * $Bitmap.Height)
        [Runtime.InteropServices.Marshal]::Copy($pixels.Scan0,$buffer,0,$buffer.Length)
        $hash = [Security.Cryptography.SHA256]::Create()
        try { return [Convert]::ToBase64String($hash.ComputeHash($buffer)) }
        finally { $hash.Dispose() }
    } finally { $Bitmap.UnlockBits($pixels) }
}

$count = 0
$order = @()
foreach ($book in $data.albums) {
    $cover = [Bitmap]::new((Join-Path $sample "$($book.id)_3x4.jpg"))
    if ($cover.Width -ne 900 -or $cover.Height -ne 1200) { throw 'Cover mismatch' }
    $cover.Dispose()
    $parts = if ($book.series) { $book.series | Sort-Object { [int]$_.sort } } else { @($book) }
    $total = 0
    foreach ($part in $parts) {
        $id = [string]$part.id
        if ($id -notmatch '^[0-9]+$') { throw 'Invalid identifier' }
        $order += $id
        $page = 0
        foreach ($name in $data.chapters.$id.images) {
            if ($name -ne [IO.Path]::GetFileName($name)) { throw 'Invalid leaf' }
            $image = [Bitmap]::new((Join-Path $sample $name))
            $page++
            $stem = 'Sample{0}-{1:d4}' -f $id,$page
            $copies = if ($count -eq 0) { 2 } else { 1 }
            try {
                if ($image.RawFormat.Guid -ne [ImageFormat]::Jpeg.Guid) { throw 'Expected JPEG input' }
                for ($copy=1; $copy -le $copies; $copy++) {
                    $dest = Join-Path $folder "$stem.png"
                    $suffix = 1
                    while (Test-Path -LiteralPath $dest) {
                        $suffix++
                        $dest = Join-Path $folder "$stem-$suffix.png"
                    }
                    $image.Save($dest,[ImageFormat]::Png)
                    if ([BitConverter]::ToString([IO.File]::ReadAllBytes($dest),0,8) -ne '89-50-4E-47-0D-0A-1A-0A') { throw 'Invalid PNG signature' }
                    $read = [Bitmap]::new($dest)
                    try {
                        if ($read.Size -ne $image.Size -or (Get-PixelDigest $read) -ne (Get-PixelDigest $image)) {
                            throw "Pixel mismatch in $dest"
                        }
                    } finally { $read.Dispose() }
                }
            } finally { $image.Dispose() }
            $count++
            $total++
        }
    }
    if ($total -ne [int]$book.total_photos) { throw "Wrong page count for $($book.id)" }
}
if (($order -join ',') -ne '1101,1102,1002,1003,1004' -or $count -ne 14) { throw 'Reader order mismatch' }
if (@(Get-ChildItem -LiteralPath $folder -File -Filter '*.png').Count -ne 15 -or
    !(Test-Path -LiteralPath (Join-Path $folder 'Sample1101-0001-2.png'))) { throw 'Duplicate handling failed' }
Write-Output "PASS: 4 covers, 5 ordered chapters, 14 JPEG pages, 15 PNG signature and pixel round trips (including duplicate)"
Write-Output $folder
