<#
Crea NorthWindOLTP y NorthWindDW desde los scripts del proyecto, copia los datos de NorthWind (restaurada
desde NorthWind.bak) y corre la carga de prueba y la prueba de humo.
Uso (desde la carpeta NorthWindBI):
  .\deploy\desplegar_y_probar.ps1 -Servidor "(localdb)\MSSQLLocalDB" -Origen NorthWind
Requisito: la base de origen restaurada desde NorthWind.bak en el mismo servidor.
#>
param(
    [string]$Servidor = "(localdb)\MSSQLLocalDB",
    [string]$Origen = "NorthWind"
)
$ErrorActionPreference = "Stop"
Set-Location (Split-Path $PSScriptRoot -Parent)

function Invoke-Sql([string]$Base, [string]$Archivo, [string[]]$Variables = @()) {
    $sqlArgs = @("-S", $Servidor, "-E", "-C", "-b", "-f", "65001", "-d", $Base, "-i", $Archivo)   # -f 65001: scripts en UTF-8
    if ($Variables) { $sqlArgs += "-v"; $sqlArgs += $Variables }
    & sqlcmd @sqlArgs
    if ($LASTEXITCODE -ne 0) { throw "Falló $Archivo (código $LASTEXITCODE)" }
}

if ($Servidor -like "(localdb)\*") { & sqllocaldb start ($Servidor -replace '^\(localdb\)\\', '') | Out-Null }  # LocalDB se apaga sola

foreach ($db in "NorthWindDW", "NorthWindOLTP") {
    & sqlcmd -S $Servidor -E -C -b -Q "IF DB_ID('$db') IS NOT NULL BEGIN ALTER DATABASE [$db] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE [$db]; END; CREATE DATABASE [$db] COLLATE Modern_Spanish_CI_AS;"  # misma intercalación que NorthWind
    if ($LASTEXITCODE -ne 0) { throw "No se pudo crear $db" }
}

Write-Host "== 1. Esquema OLTP"            ; Invoke-Sql "NorthWindOLTP" "deploy\deploy_oltp.sql"
Write-Host "== 2. Esquema DW"              ; Invoke-Sql "NorthWindDW"   "deploy\deploy_dw.sql"
Write-Host "== 3. Datos OLTP desde $Origen"; Invoke-Sql "NorthWindOLTP" "tests\01_copiar_datos_oltp.sql" @("ORIGEN=$Origen")
Write-Host "== 4. Carga inicial del DW"    ; Invoke-Sql "NorthWindDW"   "tests\02_carga_inicial_dw.sql"  @("ORIGEN=NorthWindOLTP")
Write-Host "== 5. Prueba de humo"          ; Invoke-Sql "NorthWindDW"   "tests\03_smoke_test.sql"        @("ORIGEN=NorthWindOLTP", "BACKUP=$Origen")

