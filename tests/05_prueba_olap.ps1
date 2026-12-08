<#
Prueba del modelo tabular NorthWindOLAP (Tarea 4.2): concilia las medidas DAX con SQL sobre NorthWindDW.
  1. Filas de cada tabla del modelo contra su tabla del DW.
  2. Totales: líneas, órdenes, ventas brutas, descuento, netas, flete y cantidad.
  3. Ventas netas por año, por categoría (jerarquía de producto), por país (geografía) y por región de ventas.
  4. Inteligencia de tiempo: YTD a mitad de año, año anterior y crecimiento interanual.
  5. Relación inactiva por fecha de envío, pedidos sin enviar y enviados tarde.
Requiere haber desplegado el modelo con deploy\desplegar_olap.ps1. Las consultas DAX van por el proveedor OLE DB
MSOLAP, que instala Analysis Services.
Uso (desde la carpeta NorthWindBI):  .\tests\05_prueba_olap.ps1 [-ServidorSql localhost] [-ServidorAs localhost]
#>
param([string]$ServidorSql = 'localhost', [string]$ServidorAs = 'localhost', [string]$Base = 'NorthWindOLAP')
$ErrorActionPreference = 'Stop'
$script:fallas = 0
$script:pruebas = 0

function Dax([string]$Consulta) {
    $cn = New-Object System.Data.OleDb.OleDbConnection "Provider=MSOLAP;Data Source=$ServidorAs;Initial Catalog=$Base"
    $da = New-Object System.Data.OleDb.OleDbDataAdapter $Consulta, $cn
    $dt = New-Object System.Data.DataTable
    [void]$da.Fill($dt)
    $cn.Dispose()
    return , $dt
}
function Sql([string]$Consulta) {
    $cn = New-Object System.Data.SqlClient.SqlConnection "Server=$ServidorSql;Database=NorthWindDW;Integrated Security=true;TrustServerCertificate=true"
    $da = New-Object System.Data.SqlClient.SqlDataAdapter $Consulta, $cn
    $dt = New-Object System.Data.DataTable
    [void]$da.Fill($dt)
    $cn.Dispose()
    return , $dt
}
function Num($v) { if ($v -is [DBNull] -or $null -eq $v) { return $null } return [decimal]$v }
function Igual($a, $b, [decimal]$Tolerancia = 0.005) {
    if ($null -eq $a -or $null -eq $b) { return ($null -eq $a -and $null -eq $b) }
    return [math]::Abs([decimal]$a - [decimal]$b) -le $Tolerancia
}
function Comprobar([bool]$Cond, [string]$Texto) {
    $script:pruebas++
    if ($Cond) { Write-Host "OK    $Texto" } else { $script:fallas++; Write-Host "FALLA $Texto" }
}
# Compara dos tablas clave -> valor (primera columna clave, segunda valor)
function Mapa($dt) { $m = @{}; foreach ($r in $dt.Rows) { $m["$($r[0])"] = Num $r[1] }; return $m }
function CompararMapas($dax, $sql, [string]$Texto) {
    $claves = @($sql.Keys) + @($dax.Keys) | Sort-Object -Unique
    $dif = @($claves | Where-Object { -not (Igual $dax[$_] $sql[$_]) })
    Comprobar ($dif.Count -eq 0) "$Texto ($($sql.Count) valores$(if ($dif) { '; difieren: ' + ($dif -join ', ') }))"
}

Write-Host "== 1. Filas por tabla"
$filasDax = (Dax "EVALUATE ROW(""Cliente"", COUNTROWS(Cliente), ""Empleado"", COUNTROWS(Empleado), ""Producto"", COUNTROWS(Producto), ""Transportista"", COUNTROWS(Transportista), ""Fecha"", COUNTROWS(Fecha), ""Ventas"", COUNTROWS(Ventas))").Rows[0]
$filasSql = (Sql "SELECT (SELECT COUNT(*) FROM DimCustomer), (SELECT COUNT(*) FROM DimEmployee), (SELECT COUNT(*) FROM DimProduct), (SELECT COUNT(*) FROM DimShipper), (SELECT COUNT(*) FROM DimDate), (SELECT COUNT(*) FROM FactOrders)").Rows[0]
$nombres = 'Cliente', 'Empleado', 'Producto', 'Transportista', 'Fecha', 'Ventas'
for ($i = 0; $i -lt 6; $i++) { Comprobar ((Num $filasDax[$i]) -eq (Num $filasSql[$i])) "$($nombres[$i]): $($filasDax[$i]) filas (DW: $($filasSql[$i]))" }

Write-Host "== 2. Totales"
$t = (Dax "EVALUATE ROW(""a"", [Líneas], ""b"", [Órdenes], ""c"", [Ventas Brutas], ""d"", [Descuento], ""e"", [Ventas Netas], ""f"", [Flete], ""g"", [Cantidad])").Rows[0]
$s = (Sql "SELECT COUNT(*), COUNT(DISTINCT OrderID), SUM(GrossAmount), SUM(DiscountAmount), SUM(NetAmount), SUM(FreightAllocated), SUM(Quantity) FROM FactOrders").Rows[0]
$medidas = 'Líneas', 'Órdenes', 'Ventas Brutas', 'Descuento', 'Ventas Netas', 'Flete', 'Cantidad'
for ($i = 0; $i -lt 7; $i++) { Comprobar (Igual (Num $t[$i]) (Num $s[$i])) ("{0} = {1:N4} (DW: {2:N4})" -f $medidas[$i], (Num $t[$i]), (Num $s[$i])) }
$ticket = Num (Dax "EVALUATE ROW(""t"", [Ticket Promedio])").Rows[0][0]
Comprobar (Igual $ticket ((Num $s[4]) / (Num $s[1]))) ("Ticket Promedio = {0:N4} (netas / órdenes)" -f $ticket)

Write-Host "== 3. Cortes por dimensión"
$anioDax = Mapa (Dax "EVALUATE FILTER(SUMMARIZECOLUMNS(Fecha[CalendarYear], ""v"", [Ventas Netas]), NOT ISBLANK([v]))")
$anioSql = Mapa (Sql "SELECT d.CalendarYear, SUM(f.NetAmount) FROM FactOrders f JOIN DimDate d ON d.DateKey = f.OrderDateKey GROUP BY d.CalendarYear")
CompararMapas $anioDax $anioSql 'Ventas netas por año de pedido'
CompararMapas (Mapa (Dax "EVALUATE SUMMARIZECOLUMNS(Producto[CategoryName], ""v"", [Ventas Netas])")) `
    (Mapa (Sql "SELECT p.CategoryName, SUM(f.NetAmount) FROM FactOrders f JOIN DimProduct p ON p.ProductSK = f.ProductSK GROUP BY p.CategoryName")) `
    'Ventas netas por categoría (jerarquía Categoría - Producto)'
CompararMapas (Mapa (Dax "EVALUATE SUMMARIZECOLUMNS(Cliente[Country], ""v"", [Ventas Netas])")) `
    (Mapa (Sql "SELECT c.Country, SUM(f.NetAmount) FROM FactOrders f JOIN DimCustomer c ON c.CustomerSK = f.CustomerSK GROUP BY c.Country")) `
    'Ventas netas por país (jerarquía Geografía)'
CompararMapas (Mapa (Dax "EVALUATE SUMMARIZECOLUMNS(Empleado[SalesRegion], ""v"", [Ventas Netas])")) `
    (Mapa (Sql "SELECT e.SalesRegion, SUM(f.NetAmount) FROM FactOrders f JOIN DimEmployee e ON e.EmployeeSK = f.EmployeeSK GROUP BY e.SalesRegion")) `
    'Ventas netas por región de ventas (jerarquía Región - Empleado)'
CompararMapas (Mapa (Dax "EVALUATE SUMMARIZECOLUMNS(Transportista[CompanyName], ""v"", [Órdenes])")) `
    (Mapa (Sql "SELECT s.CompanyName, COUNT(DISTINCT f.OrderID) FROM FactOrders f JOIN DimShipper s ON s.ShipperSK = f.ShipperSK GROUP BY s.CompanyName")) `
    'Órdenes por transportista'

Write-Host "== 4. Inteligencia de tiempo"
$ytd = Num (Dax "EVALUATE ROW(""v"", CALCULATE([Ventas Netas YTD], Fecha[FullDate] = DATE(1997, 6, 30)))").Rows[0][0]
$ytdSql = Num (Sql "SELECT SUM(NetAmount) FROM FactOrders WHERE OrderDate BETWEEN '1997-01-01' AND '1997-06-30'").Rows[0][0]
Comprobar (Igual $ytd $ytdSql) ("Ventas Netas YTD al 30/06/1997 = {0:N4} (SQL: {1:N4})" -f $ytd, $ytdSql)
$aa = Num (Dax "EVALUATE ROW(""v"", CALCULATE([Ventas Netas Año Anterior], Fecha[CalendarYear] = 1998))").Rows[0][0]
Comprobar (Igual $aa $anioSql['1997']) ("Ventas Netas Año Anterior para 1998 = {0:N4} (ventas 1997: {1:N4})" -f $aa, $anioSql['1997'])
$crec = Num (Dax "EVALUATE ROW(""v"", CALCULATE([Crecimiento Interanual %], Fecha[CalendarYear] = 1997))").Rows[0][0]
$crecSql = ($anioSql['1997'] - $anioSql['1996']) / $anioSql['1996']
Comprobar (Igual $crec $crecSql 0.000001) ("Crecimiento Interanual 1997 = {0:P2} (SQL: {1:P2}; 1996 es parcial: julio a diciembre)" -f $crec, $crecSql)

$ultima = [datetime](Sql "SELECT MAX(OrderDate) FROM FactOrders WHERE YEAR(OrderDate) = 1998").Rows[0][0]
$comp = (Dax "EVALUATE ROW(""a"", CALCULATE([Ventas Netas Año Anterior Comparable], Fecha[CalendarYear] = 1998), ""b"", CALCULATE([Crecimiento Comparable %], Fecha[CalendarYear] = 1998))").Rows[0]
$compSql = Num (Sql ("SELECT SUM(NetAmount) FROM FactOrders WHERE OrderDate BETWEEN '1997-01-01' AND '{0:yyyy-MM-dd}'" -f $ultima.AddYears(-1))).Rows[0][0]
Comprobar (Igual (Num $comp[0]) $compSql) ("Año Anterior Comparable para 1998 = {0:N4} (SQL 01/01/1997 a {1:dd/MM/yyyy}: {2:N4})" -f (Num $comp[0]), $ultima.AddYears(-1), $compSql)
Comprobar (Igual (Num $comp[1]) (($anioSql['1998'] - $compSql) / $compSql) 0.000001) ("Crecimiento Comparable 1998 = {0:P2}" -f (Num $comp[1]))
# El corte del comparable es la última venta del modelo, no la del contexto: un mes o un producto no lo mueven.
$ene = Num (Dax "EVALUATE ROW(""v"", CALCULATE([Ventas Netas Año Anterior Comparable], Fecha[CalendarYear] = 1998, Fecha[MonthNumberOfYear] = 1))").Rows[0][0]
$eneSql = Num (Sql "SELECT SUM(NetAmount) FROM FactOrders WHERE OrderDate BETWEEN '1997-01-01' AND '1997-01-31'").Rows[0][0]
Comprobar (Igual $ene $eneSql) ("Año Anterior Comparable de enero de 1998 = {0:N4} (todo enero de 1997: {1:N4})" -f $ene, $eneSql)
$porProd = Dax "EVALUATE CALCULATETABLE(SUMMARIZECOLUMNS(Producto[ProductName], ""v"", [Ventas Netas Año Anterior Comparable]), Fecha[CalendarYear] = 1998)"
$sumaProd = [decimal]0; foreach ($r in $porProd.Rows) { if ($r[1] -isnot [DBNull]) { $sumaProd += [decimal]$r[1] } }
Comprobar (Igual $sumaProd (Num $comp[0])) ("Comparable aditivo: suma por producto {0:N4} = total {1:N4}" -f $sumaProd, (Num $comp[0]))
$tot = (Dax "EVALUATE ROW(""a"", [Ventas Netas Año Anterior Comparable], ""b"", [Crecimiento Comparable %])").Rows[0]
Comprobar (($tot[0] -is [DBNull]) -and ($tot[1] -is [DBNull])) 'Comparable en blanco en el total general (varios años)'
$fut = (Dax "EVALUATE ROW(""a"", CALCULATE([Ventas Netas YTD], Fecha[FullDate] = DATE(1998, 12, 31)), ""b"", CALCULATE([Ventas Netas YTD], Fecha[FullDate] = DATE(1998, 5, 6)), ""c"", CALCULATE([Ventas Netas Año Anterior], Fecha[CalendarYear] = 0))").Rows[0]
Comprobar (($fut[0] -is [DBNull]) -and (Igual (Num $fut[1]) $anioSql['1998']) -and ($fut[2] -is [DBNull])) `
    ("YTD {0:N4} al 06/05/1998 (última venta), en blanco al 31/12/1998 y año 0 en blanco" -f (Num $fut[1]))

Write-Host "== 5. Envíos"
CompararMapas (Mapa (Dax "EVALUATE FILTER(SUMMARIZECOLUMNS(Fecha[CalendarYear], ""v"", [Ventas Netas por Fecha de Envío]), NOT ISBLANK([v]))")) `
    (Mapa (Sql "SELECT d.CalendarYear, SUM(f.NetAmount) FROM FactOrders f JOIN DimDate d ON d.DateKey = f.ShippedDateKey GROUP BY d.CalendarYear")) `
    'Ventas netas por año de envío (relación inactiva; 0 = sin enviar)'
$env = (Dax "EVALUATE ROW(""a"", [Órdenes Sin Enviar], ""b"", [Órdenes Enviadas Tarde])").Rows[0]
$envSql = (Sql "SELECT COUNT(DISTINCT CASE WHEN ShippedDateKey = 0 THEN OrderID END), COUNT(DISTINCT CASE WHEN ShippedDateKey <> 0 AND ShippedDate > RequiredDate THEN OrderID END) FROM FactOrders").Rows[0]
Comprobar ((Num $env[0]) -eq (Num $envSql[0])) "Órdenes Sin Enviar = $($env[0]) (SQL: $($envSql[0]))"
Comprobar ((Num $env[1]) -eq (Num $envSql[1])) "Órdenes Enviadas Tarde = $($env[1]) (SQL: $($envSql[1]))"

Write-Host ""
if ($script:fallas) { Write-Host "PRUEBA OLAP CON FALLAS: $($script:fallas) de $($script:pruebas)"; exit 1 }
Write-Host "PRUEBA OLAP OK: $($script:pruebas) comprobaciones"
