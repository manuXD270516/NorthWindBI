<#
Prueba de la carga incremental del paquete SSIS (requiere haber corrido antes la carga inicial con deploy\ejecutar_etl.ps1).
  1. Corre el ETL sin cambios en el origen: no debe agregar ni modificar filas.
  2. Aplica cambios controlados en NorthWindOLTP: un cliente nuevo, un cliente modificado, un pedido nuevo de 2 líneas
     y una línea existente modificada (cantidad y fecha de envío).
  3. Corre el ETL: el DW debe reflejar exactamente esos cambios (altas por Dim*/FactOrders, cambios por staging + DW_Merge*).
Los cambios quedan en las bases de prueba; para volver al estado original: deploy\preparar_para_etl.ps1 y deploy\ejecutar_etl.ps1.
Uso (desde la carpeta NorthWindBI):  .\tests\04_prueba_incremental.ps1 [-Servidor localhost]
#>
param([string]$Servidor = "localhost")
$ErrorActionPreference = "Stop"
$sqlcmd = "C:\Program Files\Microsoft SQL Server\Client SDK\ODBC\170\Tools\Binn\SQLCMD.EXE"
$etl = Join-Path $PSScriptRoot "..\deploy\ejecutar_etl.ps1"

function Valor([string]$Base, [string]$Consulta) {
    $r = & $sqlcmd -S $Servidor -E -C -b -d $Base -h-1 -W -Q "SET NOCOUNT ON; $Consulta"
    if ($LASTEXITCODE -ne 0) { throw "Falló: $Consulta" }
    return ($r | Where-Object { $_ -ne "" } | Select-Object -First 1).Trim()
}
function Estado {
    [ordered]@{
        Clientes  = [int](Valor NorthWindDW "SELECT COUNT(*) FROM dbo.DimCustomer WHERE CustomerSK > 0")
        Productos = [int](Valor NorthWindDW "SELECT COUNT(*) FROM dbo.DimProduct WHERE ProductSK > 0")
        Lineas    = [int](Valor NorthWindDW "SELECT COUNT(*) FROM dbo.FactOrders")
        Neto      = (Valor NorthWindDW "SELECT CONCAT(SUM(NetAmount), '') FROM dbo.FactOrders")
    }
}
function Comprobar([bool]$Cond, [string]$Texto) {
    if (-not $Cond) { throw "FALLA: $Texto" }
    Write-Host "OK  $Texto"
}
function Etl {
    & $etl -Servidor $Servidor | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "dtexec falló" }
}

Write-Host "== 1. ETL sin cambios en el origen"
# Primera corrida: se pone al día con lo que haya cambiado desde la última carga (por ejemplo, la prueba de humo
# modifica y revierte ALFKI y el pedido 10248, lo que cambia su rowversion). La segunda no debe encontrar nada.
Etl
$antes = Estado
Etl
$despues = Estado
Comprobar ($antes.Clientes -eq $despues.Clientes -and $antes.Lineas -eq $despues.Lineas -and $antes.Neto -eq $despues.Neto) `
    "sin cambios: $($despues.Clientes) clientes, $($despues.Lineas) líneas, neto $($despues.Neto) (igual que antes)"
Comprobar ([int](Valor NorthWindDW "SELECT (SELECT COUNT(*) FROM staging.customer) + (SELECT COUNT(*) FROM staging.employee) + (SELECT COUNT(*) FROM staging.product) + (SELECT COUNT(*) FROM staging.shipper) + (SELECT COUNT(*) FROM staging.orders)") -eq 0) `
    "staging vacío: no hubo filas modificadas"

Write-Host "== 2. Cambios controlados en NorthWindOLTP"
& $sqlcmd -S $Servidor -E -C -b -d NorthWindOLTP -Q @"
SET NOCOUNT ON; SET XACT_ABORT ON;
BEGIN TRANSACTION;
INSERT dbo.Customers (CustomerID, CompanyName, ContactName, City, Country)
VALUES (N'ZPRUE', N'Prueba ETL SRL', N'Ana Prueba', N'Santa Cruz', N'Bolivia');
-- Dos perfiles demográficos: GetCustomerChangesByRowVersion devuelve ZPRUE dos veces (el paquete deja una fila).
INSERT dbo.CustomerDemographics (CustomerTypeID, CustomerDesc) VALUES (N'ETL-A', N'Prueba A'), (N'ETL-B', N'Prueba B');
INSERT dbo.CustomerCustomerDemo (CustomerID, CustomerTypeID) VALUES (N'ZPRUE', N'ETL-A'), (N'ZPRUE', N'ETL-B');
UPDATE dbo.Customers SET ContactName = N'Maria Anders (ETL)' WHERE CustomerID = N'ALFKI';
DECLARE @id INT;
INSERT dbo.Orders (CustomerID, EmployeeID, OrderDate, RequiredDate, ShippedDate, ShipVia, Freight, ShipName, ShipCity, ShipCountry)
VALUES (N'ZPRUE', 1, '1998-05-06', '1998-06-03', '1998-05-08', 2, 30.00, N'Prueba ETL SRL', N'Santa Cruz', N'Bolivia');
SET @id = SCOPE_IDENTITY();
INSERT dbo.OrderDetails (OrderID, ProductID, UnitPrice, Quantity, Discount) VALUES (@id, 1, 18.00, 10, 0), (@id, 2, 19.00, 5, 0.1);
UPDATE dbo.OrderDetails SET Quantity = 13 WHERE OrderID = 10248 AND ProductID = 11;
UPDATE dbo.Orders SET ShippedDate = '1996-07-17' WHERE OrderID = 10248;
COMMIT;
SELECT 'pedido nuevo' AS cambio, @id AS OrderID;
"@
if ($LASTEXITCODE -ne 0) { throw "No se pudieron aplicar los cambios" }
$nuevo = [int](Valor NorthWindOLTP "SELECT MAX(OrderID) FROM dbo.Orders WHERE CustomerID = N'ZPRUE'")

Write-Host "== 3. ETL con cambios"
Etl
$fin = Estado
Comprobar ($fin.Clientes -eq $despues.Clientes + 1) "cliente nuevo ZPRUE agregado una sola vez a DimCustomer aunque el origen lo devuelve 2 veces ($($fin.Clientes))"
Comprobar ((Valor NorthWindDW "SELECT ContactName FROM dbo.DimCustomer WHERE CustomerID = N'ALFKI'") -eq "Maria Anders (ETL)") `
    "ALFKI actualizado por staging.customer + DW_MergeDimCustomer (tipo 1)"
Comprobar ($fin.Lineas -eq $despues.Lineas + 2) "pedido ${nuevo}: 2 líneas nuevas en FactOrders ($($fin.Lineas))"
Comprobar ([int](Valor NorthWindDW "SELECT COUNT(*) FROM dbo.FactOrders f JOIN dbo.DimCustomer c ON c.CustomerSK = f.CustomerSK WHERE f.OrderID = $nuevo AND c.CustomerID = N'ZPRUE'") -eq 2) `
    "las líneas nuevas apuntan al cliente nuevo (el paquete de la dimensión corre antes que el del hecho)"
Comprobar ((Valor NorthWindDW "SELECT CONCAT(Quantity, '|', ShippedDateKey) FROM dbo.FactOrders WHERE OrderID = 10248 AND ProductID = 11") -eq "13|19960717") `
    "línea 10248/11 actualizada por staging.orders + DW_MergeFactOrders (cantidad 13, envío 1996-07-17)"
$netoOltp = (Valor NorthWindOLTP "SELECT CONCAT(CONVERT(DECIMAL(19,4), SUM(CONVERT(DECIMAL(19,4), Quantity * UnitPrice * (1 - CONVERT(DECIMAL(4,2), Discount))))), '') FROM dbo.OrderDetails")
Comprobar ($fin.Neto -eq $netoOltp) "ventas netas del DW = OLTP después de los cambios ($($fin.Neto))"
$flete = Valor NorthWindDW "SELECT CONCAT(SUM(FreightAllocated), '') FROM dbo.FactOrders WHERE OrderID = $nuevo"
Comprobar ([decimal]$flete -eq 30) "flete del pedido nuevo repartido entre sus líneas: $flete"
Write-Host "PRUEBA INCREMENTAL OK"
