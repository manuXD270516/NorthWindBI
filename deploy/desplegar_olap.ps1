<#
.SYNOPSIS
Despliega y procesa el modelo tabular NorthWindOLAP en Analysis Services (Tarea 4.2).

.DESCRIPTION
1. Da a la cuenta de servicio de SSAS permiso de lectura en NorthWindDW (idempotente).
2. Despliega NorthWindOLAP\NorthWind.bim con TMSL createOrReplace a través de TOM.
3. Procesa la base completa (refresh full) y muestra las filas por tabla.

Usa la librería TOM (Microsoft.AnalysisServices.Tabular.dll) que instala SQL Server con
Integration Services. Corre en Windows PowerShell 5.1 o en PowerShell 7.

.EXAMPLE
.\deploy\desplegar_olap.ps1
.\deploy\desplegar_olap.ps1 -ServidorSql localhost -ServidorAs localhost -Base NorthWindOLAP
#>
param(
    [string]$ServidorSql = 'localhost',
    [string]$ServidorAs = 'localhost',
    [string]$Base = 'NorthWindOLAP',
    [string]$CuentaServicio = 'NT Service\MSSQLServerOLAPService',
    [string]$Tom = 'C:\Program Files\Microsoft SQL Server\170\DTS\Binn\Microsoft.AnalysisServices.Tabular.dll',
    [string]$Sqlcmd = 'C:\Program Files\Microsoft SQL Server\Client SDK\ODBC\170\Tools\Binn\SQLCMD.EXE'
)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$bim = Join-Path $repo 'NorthWindOLAP\NorthWind.bim'
if (-not (Test-Path $bim)) { throw "No existe $bim. Generalo con: python NorthWindOLAP\generador\generar_bim.py" }
if (-not (Test-Path $Tom)) { throw "No se encontró TOM en $Tom (se instala con SQL Server Integration Services)." }

Write-Host "1/3 Permiso de lectura en NorthWindDW para $CuentaServicio"
$sql = @"
SET NOCOUNT ON;
IF SUSER_ID(N'$CuentaServicio') IS NULL CREATE LOGIN [$CuentaServicio] FROM WINDOWS;
USE NorthWindDW;
IF USER_ID(N'$CuentaServicio') IS NULL CREATE USER [$CuentaServicio] FOR LOGIN [$CuentaServicio];
IF IS_ROLEMEMBER('db_datareader', N'$CuentaServicio') = 0 ALTER ROLE db_datareader ADD MEMBER [$CuentaServicio];
SELECT 'lectura=' + CAST(IS_ROLEMEMBER('db_datareader', N'$CuentaServicio') AS varchar(1));
"@
& $Sqlcmd -S $ServidorSql -E -C -b -h -1 -W -Q $sql
if ($LASTEXITCODE -ne 0) { throw "sqlcmd terminó con código $LASTEXITCODE" }

[void][Reflection.Assembly]::LoadFrom($Tom)
$modelo = Get-Content $bim -Raw -Encoding UTF8 | ConvertFrom-Json
$modelo.name = $Base
$modelo | Add-Member -NotePropertyName id -NotePropertyValue $Base -Force
$tmsl = [ordered]@{ createOrReplace = [ordered]@{ object = @{ database = $Base }; database = $modelo } } |
    ConvertTo-Json -Depth 100

$srv = New-Object Microsoft.AnalysisServices.Tabular.Server
$srv.Connect("DataSource=$ServidorAs")
try {
    function Invoke-Tmsl([string]$comando, [string]$etiqueta) {
        $res = $srv.Execute($comando)
        $errores = foreach ($r in $res) { foreach ($m in $r.Messages) { if ($m -is [Microsoft.AnalysisServices.XmlaError]) { $m.Description } } }
        if ($errores) { throw "$etiqueta falló:`n$($errores -join "`n")" }
    }
    Write-Host "2/3 Despliegue de $Base en $ServidorAs (compatibilidad $($modelo.compatibilityLevel))"
    Invoke-Tmsl $tmsl 'createOrReplace'
    Write-Host "3/3 Procesamiento completo"
    $t0 = Get-Date
    Invoke-Tmsl (@{ refresh = @{ type = 'full'; objects = @(@{ database = $Base }) } } | ConvertTo-Json -Depth 5) 'refresh'
    Write-Host ("   procesado en {0:N1} s" -f ((Get-Date) - $t0).TotalSeconds)

    $srv.Refresh($true)
    $db = $srv.Databases.FindByName($Base)
    Write-Host "Base $($db.Name), compatibilidad $($db.CompatibilityLevel)"
    $malas = 0
    foreach ($t in $db.Model.Tables) {
        foreach ($p in $t.Partitions) {
            Write-Host ("   {0,-14} partición {1,-6} medidas={2,2} jerarquías={3}" -f $t.Name, $p.State, $t.Measures.Count, $t.Hierarchies.Count)
            if ($p.State -ne 'Ready') { $malas++; Write-Host "      $($p.ErrorMessage)" }
        }
    }
    if ($malas) { throw "$malas particiones sin procesar" }
} finally {
    $srv.Disconnect()
}
Write-Host "Listo. Verificá el modelo con .\tests\05_prueba_olap.ps1"
