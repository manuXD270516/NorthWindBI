<#
Ejecuta el ETL completo (Master.dtsx del proyecto NorthWindETL) con dtexec y muestra el estado del DW.
Uso (desde la carpeta NorthWindBI):
  .\deploy\ejecutar_etl.ps1 [-Servidor localhost] [-Paquete Master.dtsx]
Requisitos: SQL Server 2025 con Integration Services y NorthWindETL\bin\Development\NorthWindETL.ispac
(viene en el repo; lo regeneran la compilación del proyecto en Visual Studio y NorthWindETL\generador\generar.ps1).
-Servidor es la instancia de las consultas de control. Las conexiones de los paquetes apuntan a localhost:
para otra instancia, regenerá los paquetes con generar.ps1 -Servidor <instancia> o cambiá sus conexiones en Visual Studio.
#>
param(
    [string]$Servidor = "localhost",
    [string]$Paquete = "Master.dtsx"
)
$ErrorActionPreference = "Stop"
$raiz = Split-Path $PSScriptRoot -Parent
$dtexec = "C:\Program Files\Microsoft SQL Server\170\DTS\Binn\DTExec.exe"
$sqlcmd = "C:\Program Files\Microsoft SQL Server\Client SDK\ODBC\170\Tools\Binn\SQLCMD.EXE"
$ispac = Join-Path $raiz "NorthWindETL\bin\Development\NorthWindETL.ispac"
if (-not (Test-Path $ispac)) { throw "No existe $ispac. Compilá NorthWindETL en Visual Studio o corré NorthWindETL\generador\generar.ps1." }

Write-Host "== dtexec $Paquete ($(Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))"
& $dtexec /Project $ispac /Package $Paquete /Reporting E
$codigo = $LASTEXITCODE
Write-Host "dtexec terminó con código $codigo (0 = correcto)"

Write-Host "== Estado del DW"
& $sqlcmd -S $Servidor -E -C -b -d NorthWindDW -W -s " | " -Q @"
SET NOCOUNT ON;
SELECT 'DimCustomer' AS tabla, COUNT(*) AS filas FROM dbo.DimCustomer WHERE CustomerSK > 0
UNION ALL SELECT 'DimEmployee', COUNT(*) FROM dbo.DimEmployee WHERE EmployeeSK > 0
UNION ALL SELECT 'DimProduct',  COUNT(*) FROM dbo.DimProduct  WHERE ProductSK  > 0
UNION ALL SELECT 'DimShipper',  COUNT(*) FROM dbo.DimShipper  WHERE ShipperSK  > 0
UNION ALL SELECT 'FactOrders',  COUNT(*) FROM dbo.FactOrders;
SELECT TableName, LastRowVersion FROM dbo.PackageConfig ORDER BY TableName;
"@
exit $codigo
