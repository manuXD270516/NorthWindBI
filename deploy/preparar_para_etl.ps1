<#
Prepara la instancia SQL Server local (localhost) para el ETL de la Tarea 3.2:
  1. Restaura en localhost un respaldo de NorthWind (la base del docente que P07 adjuntó a LocalDB).
  2. Crea NorthWindOLTP y NorthWindDW con los scripts de despliegue de NorthWindBI.
  3. Copia los datos de NorthWind a NorthWindOLTP.
El DW queda VACÍO (solo DimDate, miembros desconocidos y PackageConfig en 0): lo llena el paquete SSIS.
No necesita permisos de administrador: alcanza con ser sysadmin de la instancia.
Uso (desde la carpeta NorthWindBI):  .\deploy\preparar_para_etl.ps1 [-Servidor localhost] [-SoloDW]
Si no hay respaldo en C:\Users\Public\NorthWindBI\NorthWind.bak, lo toma de NorthWind en LocalDB; también se puede
dejar ahí el NorthWind.bak de la Tarea 1.2.
  -SoloDW recrea solo NorthWindDW (para repetir la carga inicial desde cero).
#>
param(
    [string]$Servidor = "localhost",
    [switch]$SoloDW
)
$ErrorActionPreference = "Stop"
$sqlcmd = "C:\Program Files\Microsoft SQL Server\Client SDK\ODBC\170\Tools\Binn\SQLCMD.EXE"
$repo = Split-Path $PSScriptRoot -Parent
$copia = "C:\Users\Public\NorthWindBI"   # el servicio de SQL Server puede leer el .bak desde aquí
Set-Location $repo                        # los scripts de despliegue incluyen archivos (:r) con rutas relativas al repo

function Sql([string]$Base, [string]$Consulta) {
    & $sqlcmd -S $Servidor -E -C -b -d $Base -Q $Consulta
    if ($LASTEXITCODE -ne 0) { throw "Falló en ${Base}: $Consulta" }
}
function SqlArchivo([string]$Base, [string]$Archivo, [string[]]$Variables = @()) {
    $a = @("-S", $Servidor, "-E", "-C", "-b", "-f", "65001", "-d", $Base, "-i", (Join-Path $repo $Archivo))
    if ($Variables) { $a += "-v"; $a += $Variables }
    & $sqlcmd @a
    if ($LASTEXITCODE -ne 0) { throw "Falló $Archivo (código $LASTEXITCODE)" }
}
function Borrar([string]$Db) {
    Sql "master" "IF DB_ID('$Db') IS NOT NULL BEGIN ALTER DATABASE [$Db] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE [$Db]; END"
}
function Recrear([string]$Db) {
    Borrar $Db
    Sql "master" "CREATE DATABASE [$Db] COLLATE Modern_Spanish_CI_AS;"   # misma intercalación que NorthWind
}

if (-not $SoloDW) {
    Write-Host "== 1. NorthWind: respaldo de la base del docente (LocalDB, adjuntada en P07) restaurado en $Servidor"
    New-Item -ItemType Directory -Force $copia | Out-Null
    $bak = Join-Path $copia "NorthWind.bak"
    if (-not (Test-Path $bak)) {
        # LocalDB puede tardar en arrancar: -l 120 amplía la espera del inicio de sesión.
        & $sqlcmd -S "(localdb)\MSSQLLocalDB" -E -C -b -l 120 -Q "BACKUP DATABASE [NorthWind] TO DISK = N'$bak' WITH INIT, COPY_ONLY"
        if ($LASTEXITCODE -ne 0) { throw "No se pudo respaldar NorthWind desde LocalDB" }
    }
    $datos = (& $sqlcmd -S $Servidor -E -C -h-1 -W -Q "SET NOCOUNT ON; SELECT CONVERT(nvarchar(260), SERVERPROPERTY('InstanceDefaultDataPath'))" | Select-Object -First 1).Trim()
    $lista = & $sqlcmd -S $Servidor -E -C -h-1 -W -s "|" -Q "SET NOCOUNT ON; RESTORE FILELISTONLY FROM DISK = N'$bak'"
    $move = ($lista | Where-Object { $_ -match '\|' } | ForEach-Object {
        $f = $_.Split('|'); $ext = if ($f[2] -eq 'L') { '_log.ldf' } else { '.mdf' }
        "MOVE N'$($f[0])' TO N'${datos}NorthWind$ext'" }) -join ", "
    Borrar "NorthWind"
    Sql "master" "RESTORE DATABASE [NorthWind] FROM DISK = N'$bak' WITH $move, RECOVERY;"

    Write-Host "== 2. NorthWindOLTP: esquema del proyecto y datos de NorthWind"
    Recrear "NorthWindOLTP"
    SqlArchivo "NorthWindOLTP" "deploy\deploy_oltp.sql"
    SqlArchivo "NorthWindOLTP" "tests\01_copiar_datos_oltp.sql" @("ORIGEN=NorthWind")
}

Write-Host "== 3. NorthWindDW vacío (lo carga el paquete SSIS)"
Recrear "NorthWindDW"
SqlArchivo "NorthWindDW" "deploy\deploy_dw.sql"
& $sqlcmd -S $Servidor -E -C -b -d NorthWindDW -W -Q "SET NOCOUNT ON; SELECT 'DimCustomer' t, COUNT(*) n FROM DimCustomer UNION ALL SELECT 'DimEmployee', COUNT(*) FROM DimEmployee UNION ALL SELECT 'DimProduct', COUNT(*) FROM DimProduct UNION ALL SELECT 'DimShipper', COUNT(*) FROM DimShipper UNION ALL SELECT 'DimDate', COUNT(*) FROM DimDate UNION ALL SELECT 'FactOrders', COUNT(*) FROM FactOrders; SELECT TableName, LastRowVersion FROM PackageConfig ORDER BY TableName"
