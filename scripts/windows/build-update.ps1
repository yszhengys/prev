# Build an offline per-user updater using the .NET Framework Windows ships with.
$ErrorActionPreference = "Stop"
$compiler = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
$viewer = "dist\Preview.exe"
$package = "packages\Preview-Windows-x64.zip"
$updater = "packages\Preview-Update-x64.exe"
$hash = (Get-FileHash -LiteralPath $viewer -Algorithm SHA256).Hash
New-Item -ItemType Directory -Force packages | Out-Null
Compress-Archive -Path dist\* -DestinationPath $package
$source = Get-Content -LiteralPath "$PSScriptRoot\PreviewUpdate.cs" -Raw
$source.Replace("VIEWER_SHA256", $hash) | Set-Content -Encoding utf8 "PreviewUpdate.g.cs"
& $compiler /nologo /optimize+ /target:winexe /platform:x64 /out:$updater /reference:System.Windows.Forms.dll /reference:System.IO.Compression.dll "/resource:$package,Preview.zip" "PreviewUpdate.g.cs" "$PSScriptRoot\PreviewIcon.cs"
if ($LASTEXITCODE -ne 0) { throw "Updater compilation failed" }
Get-FileHash $viewer, $package, $updater | Format-List
