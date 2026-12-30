# Addeline - instalador para WoW Colombia (4.3.4) y WoW Forever (1.60)
# Elige los addons segun la version del juego: AddOns o AddOns-Forever.
# Uso:
#   powershell -ExecutionPolicy Bypass -File .\install.ps1 -WowPath "C:\Ruta\a\WOW COLOMBIA"
# Si no se indica -WowPath, intenta encontrar la carpeta del juego (la que tiene Wow.exe).
#
# Solo copia / reemplaza carpetas "Addeline*" dentro de Interface\AddOns.
# No toca otros addons, ni la carpeta WTF, ni archivos de cuenta.

param(
    [string]$WowPath
)

$ErrorActionPreference = "Stop"
$repo = Split-Path -Parent $MyInvocation.MyCommand.Path

function Test-WowFolder([string]$p) {
    return ($p -and (Test-Path (Join-Path $p "Wow.exe")))
}

# version del cliente, ej. "4.3.4" (WoW Colombia) o "1.60.1" (WoW Forever)
function Get-WowVersion([string]$p) {
    $v = (Get-Item (Join-Path $p "Wow.exe")).VersionInfo.FileVersion
    return (("$v" -split "[,. ]+") | Select-Object -First 3) -join "."
}

# carpeta de addons que corresponde a esa version ($null = no compatible)
function Get-AddonSource([string]$ver) {
    if ($ver -eq "4.3.4") { return "AddOns" }
    if ($ver -like "1.60.*") { return "AddOns-Forever" }
    return $null
}

if (-not $WowPath) {
    Write-Host "Buscando la carpeta de WoW (la que tiene Wow.exe)..."
    $roots = @(
        (Join-Path $env:USERPROFILE "Desktop"),
        (Join-Path $env:USERPROFILE "Documents"),
        (Join-Path $env:USERPROFILE "Downloads"),
        "C:\", "D:\", "E:\"
    ) | Where-Object { Test-Path $_ }
    $found = @()
    foreach ($r in $roots) {
        try {
            $found += Get-ChildItem -Path $r -Filter "Wow.exe" -File -Recurse -Depth 4 -ErrorAction SilentlyContinue |
                ForEach-Object { $_.DirectoryName }
        } catch { }
    }
    $found = @($found | Select-Object -Unique | Where-Object { Get-AddonSource (Get-WowVersion $_) })
    if ($found.Count -eq 0) {
        Write-Host "No encontre un WoW compatible (4.3.4 o Forever). Ejecuta de nuevo con -WowPath ""C:\Ruta\a\WOW COLOMBIA""" -ForegroundColor Yellow
        exit 1
    }
    if ($found.Count -gt 1) {
        Write-Host "Encontre varias carpetas de WoW:" -ForegroundColor Yellow
        $found | ForEach-Object { Write-Host "  $_" }
        Write-Host "Ejecuta de nuevo indicando cual con -WowPath ""<ruta>""" -ForegroundColor Yellow
        exit 1
    }
    $WowPath = $found[0]
}

if (-not (Test-WowFolder $WowPath)) {
    Write-Host "La carpeta '$WowPath' no tiene Wow.exe." -ForegroundColor Red
    exit 1
}

$ver = Get-WowVersion $WowPath
$source = Get-AddonSource $ver
if (-not $source) {
    Write-Host "Ese cliente es $ver y no hay addons para esa version: no se instalo nada." -ForegroundColor Red
    exit 1
}
$src = Join-Path $repo $source
Write-Host "Cliente $ver -> se instala $source"

if (Get-Process -Name "Wow" -ErrorAction SilentlyContinue) {
    Write-Host "El WoW esta abierto. Cierralo y vuelve a ejecutar el instalador." -ForegroundColor Yellow
    exit 1
}

$dest = Join-Path $WowPath "Interface\AddOns"
if (-not (Test-Path $dest)) { New-Item -ItemType Directory -Path $dest -Force | Out-Null }

# carpetas de versiones antiguas (antes de separar los modulos)
$legacy = @("AddelineRevive", "AddelineQuienMeMato", "AddelineSanadores", "AddelineTiempos")
foreach ($l in $legacy) {
    $p = Join-Path $dest $l
    if (Test-Path $p) { Remove-Item -Path $p -Recurse -Force; Write-Host "Borrada version antigua: $l" }
}

$folders = Get-ChildItem -Path $src -Directory | Where-Object { $_.Name -like "Addeline*" }
foreach ($f in $folders) {
    $target = Join-Path $dest $f.Name
    if (Test-Path $target) { Remove-Item -Path $target -Recurse -Force }
    Copy-Item -Path $f.FullName -Destination $target -Recurse -Force
    Write-Host "Instalado: $($f.Name)" -ForegroundColor Green
}

# verificacion
$ok = $true
foreach ($f in $folders) {
    $toc = Join-Path (Join-Path $dest $f.Name) ($f.Name + ".toc")
    if (-not (Test-Path $toc)) { Write-Host "Falta $toc" -ForegroundColor Red; $ok = $false }
}
if ($source -eq "AddOns" -and -not (Test-Path (Join-Path $dest "Addeline\media\healer.tga"))) { Write-Host "Faltan los iconos del nucleo" -ForegroundColor Red; $ok = $false }

if ($ok) {
    Write-Host ""
    Write-Host "Listo. Abre el WoW > pantalla de personajes > Accesorios y activa los <Addeline> que quieras." -ForegroundColor Cyan
    Write-Host "En el juego escribe /addeline para ver que partes estan activas."
} else {
    exit 1
}
