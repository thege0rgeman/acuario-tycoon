# Resumen de un log de tests/sim_calendar.gd: tabla de días, espera más larga,
# peor semana, dinero parado y días de cada expedición.
param([string]$Log)
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
if (-not (Test-Path $Log)) { Write-Host "No existe $Log. Lanza antes tools\simular.bat."; exit }
$lines = Get-Content $Log -Encoding UTF8
$inTable = $false
foreach ($l in $lines) {
    if ($l -match '^===== Expedici') { Write-Host ""; Write-Host $l -ForegroundColor Cyan; continue }
    if ($l -match "^sala`t(cu|precio)") { $inTable = $true; Write-Host $l; continue }
    if ($inTable) {
        if ($l -match "^\d+`t") { Write-Host $l; continue } else { $inTable = $false }
    }
    if ($l -match '^(Espera más larga|Peor semana|Dinero parado|Días con compra importante|Expedición \d+:)') { Write-Host $l }
}
if (-not ($lines -match '^Simulación: ')) { Write-Host ""; Write-Host "La simulación aún no ha terminado (último día: $(($lines -match '^\[día' | Select-Object -Last 1)))" -ForegroundColor Yellow }
