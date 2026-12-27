<#
.SYNOPSIS
    Reads the text out of the README and store pictures, for scripts/check_pictures.py to check (ID-954).

.DESCRIPTION
    Uses the text recognition built into Windows, so nothing leaves this PC and no picture has to be shown. Writes one line of
    JSON for each picture: its path and its text. Run by Windows PowerShell (powershell.exe), since PowerShell 7 can't
    load the Windows Runtime types it uses.

.EXAMPLE
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/read-pictures.ps1
#>
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
Add-Type -AssemblyName System.Runtime.WindowsRuntime
$null = [Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime]
$null = [Windows.Media.Ocr.OcrEngine, Windows.Foundation, ContentType = WindowsRuntime]
$null = [Windows.Graphics.Imaging.BitmapDecoder, Windows.Graphics, ContentType = WindowsRuntime]
$asTask = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
        $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]

function Wait-Operation($Operation, $Type) {
    $task = $asTask.MakeGenericMethod($Type).Invoke($null, @($Operation))
    $task.Wait()
    $task.Result
}

$engine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages()
if (-not $engine) { throw 'Windows has no text recognition for your language.' }
$root = Split-Path $PSScriptRoot -Parent
foreach ($f in Get-ChildItem "$root\images\*.png", "$root\images\??\*.png", "$root\images\zh_Hant\*.png", "$root\play-store\screenshots\*\*.png", "$root\app-store\screenshots\*\*.png",
        "$root\play-store\??\screenshots\*\*.png", "$root\app-store\??\screenshots\*\*.png",
        "$root\play-store\zh_Hant\screenshots\*\*.png", "$root\app-store\zh_Hant\screenshots\*\*.png") {
    $file = Wait-Operation ([Windows.Storage.StorageFile]::GetFileFromPathAsync($f.FullName)) ([Windows.Storage.StorageFile])
    $stream = Wait-Operation ($file.OpenAsync([Windows.Storage.FileAccessMode]::Read)) ([Windows.Storage.Streams.IRandomAccessStream])
    $decoder = Wait-Operation ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($stream)) ([Windows.Graphics.Imaging.BitmapDecoder])
    # Read at twice its size (ID-977): at its own size an email's small digits were misread, "build 620" as "build 628".
    $twice = [Windows.Graphics.Imaging.BitmapTransform]::new()
    $twice.ScaledWidth = $decoder.PixelWidth * 2
    $twice.ScaledHeight = $decoder.PixelHeight * 2
    $twice.InterpolationMode = [Windows.Graphics.Imaging.BitmapInterpolationMode]::Fant
    $bitmap = Wait-Operation ($decoder.GetSoftwareBitmapAsync([Windows.Graphics.Imaging.BitmapPixelFormat]::Bgra8,
            [Windows.Graphics.Imaging.BitmapAlphaMode]::Premultiplied, $twice,
            [Windows.Graphics.Imaging.ExifOrientationMode]::IgnoreExifOrientation,
            [Windows.Graphics.Imaging.ColorManagementMode]::DoNotColorManage)) ([Windows.Graphics.Imaging.SoftwareBitmap])
    $text = (Wait-Operation ($engine.RecognizeAsync($bitmap)) ([Windows.Media.Ocr.OcrResult])).Text
    $stream.Dispose()
    @{ path = $f.FullName.Substring($root.Length + 1).Replace('\', '/'); text = $text } | ConvertTo-Json -Compress
}
