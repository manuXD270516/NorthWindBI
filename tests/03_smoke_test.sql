/*
Prueba de humo del DW. Cada verificación lanza un error si falla; al final imprime "SMOKE TEST OK".
  sqlcmd -S "(localdb)\MSSQLLocalDB" -E -C -b -f 65001 -d NorthWindDW -v ORIGEN=NorthWindOLTP BACKUP=NorthWind -i tests\03_smoke_test.sql
*/
:on error exit
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;  -- sqlcmd lo deja en OFF; lo exigen los nombres entre comillas y las columnas persistidas
SET ANSI_NULLS ON;
SET XACT_ABORT ON;

DECLARE @n INT, @m INT, @a DECIMAL(19, 4), @b DECIMAL(19, 4), @msg NVARCHAR(400);

-- T1 (REQ-P07-001) El esquema desplegado desde el proyecto OLTP coincide con la base del .bak.
SELECT @n = COUNT(*) FROM (
    -- Los metadatos usan la intercalación del servidor: se fuerza una común para comparar.
    SELECT TABLE_NAME COLLATE DATABASE_DEFAULT AS t, COLUMN_NAME COLLATE DATABASE_DEFAULT AS c,
           DATA_TYPE COLLATE DATABASE_DEFAULT AS ty, CHARACTER_MAXIMUM_LENGTH AS l,
           -- Única diferencia buscada: rowversion pasa de NULL (en el .bak) a NOT NULL, como en el demo BikeStores.
           CASE WHEN DATA_TYPE = 'timestamp' THEN 'NO' ELSE IS_NULLABLE END COLLATE DATABASE_DEFAULT AS n,
           COLLATION_NAME COLLATE DATABASE_DEFAULT AS co
    FROM [$(BACKUP)].INFORMATION_SCHEMA.COLUMNS
    WHERE TABLE_NAME COLLATE DATABASE_DEFAULT IN (SELECT name COLLATE DATABASE_DEFAULT FROM [$(BACKUP)].sys.tables WHERE name <> 'sysdiagrams')
    EXCEPT
    SELECT TABLE_NAME COLLATE DATABASE_DEFAULT, COLUMN_NAME COLLATE DATABASE_DEFAULT,
           DATA_TYPE COLLATE DATABASE_DEFAULT, CHARACTER_MAXIMUM_LENGTH, IS_NULLABLE COLLATE DATABASE_DEFAULT,
           COLLATION_NAME COLLATE DATABASE_DEFAULT
    FROM [$(ORIGEN)].INFORMATION_SCHEMA.COLUMNS) x;
SELECT @m = COUNT(*) FROM [$(ORIGEN)].sys.tables;
IF @n <> 0 OR @m <> 13 BEGIN SET @msg = CONCAT('T1 FALLA: ', @n, ' columnas distintas, ', @m, ' tablas'); THROW 50001, @msg, 1; END
PRINT 'T1 OK  esquema OLTP = .bak (13 tablas; tipos, largos, nulabilidad e intercalación iguales; rowversion NOT NULL)';

-- T2 (REQ-P07-006) Grano y conteo: una fila por línea de pedido.
SELECT @n = COUNT(*) FROM dbo.FactOrders;
SELECT @m = COUNT(*) FROM [$(ORIGEN)].dbo.OrderDetails;
IF @n <> @m OR @n <> 2155 BEGIN SET @msg = CONCAT('T2 FALLA: hecho ', @n, ' / origen ', @m); THROW 50002, @msg, 1; END
PRINT CONCAT('T2 OK  FactOrders = ', @n, ' líneas = OrderDetails');

-- T3 (REQ-P07-006) Total neto y flete conciliados con el origen.
SELECT @a = SUM(NetAmount) FROM dbo.FactOrders;
SELECT @b = SUM(CONVERT(DECIMAL(19, 4), od.Quantity * od.UnitPrice * (1 - CONVERT(DECIMAL(4, 2), od.Discount))))
FROM [$(ORIGEN)].dbo.OrderDetails od;
IF @a <> @b BEGIN SET @msg = CONCAT('T3 FALLA: neto DW ', @a, ' / origen ', @b); THROW 50003, @msg, 1; END
-- Contraste independiente: la vista histórica [Order Subtotals] de NorthWind redondea cada línea a centavos
-- (CONVERT money .../100*100), así que puede diferir a lo sumo medio centavo por línea.
SELECT @b = SUM(Subtotal) FROM [$(ORIGEN)].dbo.[Order Subtotals];
IF ABS(@a - @b) > 0.005 * 2155 BEGIN SET @msg = CONCAT('T3 FALLA: neto DW ', @a, ' / vista Order Subtotals ', @b); THROW 50003, @msg, 1; END
PRINT CONCAT('T3 OK  ventas netas = ', @a, ' (vista Order Subtotals de NorthWind: ', @b, ')');
SELECT @a = SUM(FreightAllocated) FROM dbo.FactOrders;
SELECT @b = SUM(Freight) FROM [$(ORIGEN)].dbo.Orders;
IF @a <> @b BEGIN SET @msg = CONCAT('T3 FALLA: flete DW ', @a, ' / origen ', @b); THROW 50003, @msg, 1; END
PRINT CONCAT('T3 OK  flete repartido = ', @a, ' (origen ', @b, ')');

-- T4 (REQ-P07-002) Integridad: ninguna fila del hecho sin su dimensión.
SELECT @n = COUNT(*) FROM dbo.FactOrders f
WHERE NOT EXISTS (SELECT 1 FROM dbo.DimCustomer d WHERE d.CustomerSK = f.CustomerSK)
   OR NOT EXISTS (SELECT 1 FROM dbo.DimEmployee d WHERE d.EmployeeSK = f.EmployeeSK)
   OR NOT EXISTS (SELECT 1 FROM dbo.DimProduct  d WHERE d.ProductSK  = f.ProductSK)
   OR NOT EXISTS (SELECT 1 FROM dbo.DimShipper  d WHERE d.ShipperSK  = f.ShipperSK)
   OR NOT EXISTS (SELECT 1 FROM dbo.DimDate     d WHERE d.DateKey    = f.OrderDateKey)
   OR NOT EXISTS (SELECT 1 FROM dbo.DimDate     d WHERE d.DateKey    = f.RequiredDateKey)
   OR NOT EXISTS (SELECT 1 FROM dbo.DimDate     d WHERE d.DateKey    = f.ShippedDateKey);
SELECT @m = COUNT(*) FROM sys.foreign_keys WHERE parent_object_id = OBJECT_ID('dbo.FactOrders') AND is_not_trusted = 0;
IF @n <> 0 OR @m <> 7 BEGIN SET @msg = CONCAT('T4 FALLA: huérfanas ', @n, ', FK confiables ', @m); THROW 50004, @msg, 1; END
PRINT 'T4 OK  0 filas huérfanas; 7 FK confiables';

-- T5 (REQ-P07-003) Desnormalización: atributos de categoría, proveedor y jefe en las dimensiones.
SELECT @n = COUNT(*) FROM dbo.DimProduct WHERE ProductSK > 0 AND (CategoryName IS NULL OR SupplierName IS NULL OR SupplierCountry IS NULL);
SELECT @m = COUNT(*) FROM dbo.DimEmployee
WHERE EmployeeSK > 0 AND ((ReportsToID IS NOT NULL AND ReportsToName IS NULL) OR SalesRegion IS NULL);
IF @n <> 0 OR @m <> 0
   OR (SELECT COUNT(*) FROM dbo.DimProduct WHERE ProductSK > 0) <> 77
   OR (SELECT COUNT(*) FROM dbo.DimEmployee WHERE EmployeeSK > 0) <> 9
   OR (SELECT COUNT(*) FROM dbo.DimEmployee WHERE EmployeeSK > 0 AND ReportsToID IS NULL) <> 1   -- solo el director no tiene jefe
BEGIN SET @msg = CONCAT('T5 FALLA: productos incompletos ', @n, ', empleados incompletos ', @m); THROW 50005, @msg, 1; END
IF (SELECT COUNT(*) FROM dbo.DimCustomer WHERE CustomerSK = -1) + (SELECT COUNT(*) FROM dbo.DimEmployee WHERE EmployeeSK = -1)
 + (SELECT COUNT(*) FROM dbo.DimProduct WHERE ProductSK = -1) + (SELECT COUNT(*) FROM dbo.DimShipper WHERE ShipperSK = -1) <> 4
    THROW 50005, 'T5 FALLA: faltan miembros Desconocido (-1)', 1;
PRINT 'T5 OK  77 productos con categoría, proveedor y país; 9 empleados con región y jefe (salvo el director); miembros -1 presentes';

-- T6 (REQ-P07-004) Calendario completo y miembro "sin fecha" usado por los pedidos no enviados.
SELECT @n = COUNT(*) FROM dbo.DimDate WHERE DateKey <> 0;
SELECT @m = COUNT(DISTINCT OrderID) FROM dbo.FactOrders WHERE ShippedDateKey = 0 AND ShippedDate IS NULL;
IF @n <> DATEDIFF(DAY, '19960101', '20301231') + 1 OR @m <> 21
   OR NOT EXISTS (SELECT 1 FROM dbo.DimDate WHERE DateKey = 19970101 AND DayNameOfWeek = N'Miércoles')
   OR NOT EXISTS (SELECT 1 FROM dbo.DimDate WHERE DateKey = 19960907 AND DayNameOfWeek = N'Sábado')
BEGIN SET @msg = CONCAT('T6 FALLA: días ', @n, ', pedidos sin envío ', @m); THROW 50006, @msg, 1; END
PRINT CONCAT('T6 OK  ', @n, ' días (1996-2030) + fila 0; 21 pedidos sin envío apuntan a DateKey 0');

-- T7 (REQ-P07-005) Incremental tipo 1: un cambio en el origen llega a la dimensión sin duplicarla.
-- GetDatabaseRowVersion usa MIN_ACTIVE_ROWVERSION(), que no ve cambios sin confirmar: el cambio en el
-- origen se confirma y se revierte al final; lo del DW va en una transacción que se deshace.
DECLARE @antes BIGINT, @ahora BIGINT, @ciudad NVARCHAR(15);
DECLARE @rv TABLE (DBTS BIGINT);
SELECT @ciudad = City FROM [$(ORIGEN)].dbo.Customers WHERE CustomerID = N'ALFKI';
SELECT @antes = LastRowVersion FROM dbo.PackageConfig WHERE TableName = 'Customer';
UPDATE [$(ORIGEN)].dbo.Customers SET City = N'Santa Cruz' WHERE CustomerID = N'ALFKI';
BEGIN TRY
BEGIN TRANSACTION;
    INSERT @rv EXEC [$(ORIGEN)].dbo.GetDatabaseRowVersion;
    SELECT @ahora = DBTS FROM @rv;
    CREATE TABLE #c (CustomerID NCHAR(5) COLLATE DATABASE_DEFAULT, CompanyName NVARCHAR(40) COLLATE DATABASE_DEFAULT, ContactName NVARCHAR(30) COLLATE DATABASE_DEFAULT, ContactTitle NVARCHAR(30) COLLATE DATABASE_DEFAULT,
                     [Address] NVARCHAR(60) COLLATE DATABASE_DEFAULT, City NVARCHAR(15) COLLATE DATABASE_DEFAULT, Region NVARCHAR(15) COLLATE DATABASE_DEFAULT, PostalCode NVARCHAR(10) COLLATE DATABASE_DEFAULT,
                     Country NVARCHAR(15) COLLATE DATABASE_DEFAULT, Phone NVARCHAR(24) COLLATE DATABASE_DEFAULT, Fax NVARCHAR(24) COLLATE DATABASE_DEFAULT, rv BINARY(8), CustomerDesc NVARCHAR(MAX) COLLATE DATABASE_DEFAULT);
    INSERT #c EXEC [$(ORIGEN)].dbo.GetCustomerChangesByRowVersion @antes, @ahora;
    IF (SELECT COUNT(*) FROM #c) <> 1 THROW 50007, 'T7 FALLA: el rango de rowversion no devolvió solo el cliente modificado', 1;
    INSERT staging.customer (CustomerSK, CompanyName, ContactName, ContactTitle, [Address], City, Region, PostalCode, Country, Phone)
    SELECT d.CustomerSK, c.CompanyName, c.ContactName, c.ContactTitle, c.[Address], c.City, c.Region, c.PostalCode, c.Country, c.Phone
    FROM #c c JOIN dbo.DimCustomer d ON d.CustomerID = c.CustomerID;
    EXEC dbo.DW_MergeDimCustomer;
    EXEC dbo.UpdateLastPackageRowVersion 'Customer', @ahora;
    IF (SELECT City FROM dbo.DimCustomer WHERE CustomerID = N'ALFKI') <> N'Santa Cruz'
       OR (SELECT COUNT(*) FROM dbo.DimCustomer WHERE CustomerID = N'ALFKI') <> 1
       OR (SELECT LastRowVersion FROM dbo.PackageConfig WHERE TableName = 'Customer') <> @ahora
        THROW 50007, 'T7 FALLA: DW_MergeDimCustomer no aplicó el cambio tipo 1', 1;
ROLLBACK;   -- deja el DW y la PackageConfig como estaban
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK;
    UPDATE [$(ORIGEN)].dbo.Customers SET City = @ciudad WHERE CustomerID = N'ALFKI';
    THROW;
END CATCH;
UPDATE [$(ORIGEN)].dbo.Customers SET City = @ciudad WHERE CustomerID = N'ALFKI';   -- restaura el origen
PRINT 'T7 OK  cambio de ALFKI detectado por rowversion y aplicado con DW_MergeDimCustomer (revertido)';

-- T8 (REQ-P07-005) Incremental del hecho: se envía más tarde un pedido y cambia la cantidad de una línea;
-- GetOrdersChangesByRowVersion trae el pedido completo y DW_MergeFactOrders actualiza las líneas existentes.
DECLARE @envio DATETIME, @cant SMALLINT, @a8 BIGINT, @h8 BIGINT;
SELECT @envio = ShippedDate FROM [$(ORIGEN)].dbo.Orders WHERE OrderID = 10248;
SELECT @cant = Quantity FROM [$(ORIGEN)].dbo.OrderDetails WHERE OrderID = 10248 AND ProductID = 11;
SELECT @a8 = LastRowVersion FROM dbo.PackageConfig WHERE TableName = 'Orders';
UPDATE [$(ORIGEN)].dbo.Orders SET ShippedDate = '19960720' WHERE OrderID = 10248;
UPDATE [$(ORIGEN)].dbo.OrderDetails SET Quantity = @cant + 1 WHERE OrderID = 10248 AND ProductID = 11;
BEGIN TRY
BEGIN TRANSACTION;
    DELETE @rv;
    INSERT @rv EXEC [$(ORIGEN)].dbo.GetDatabaseRowVersion;
    SELECT @h8 = DBTS FROM @rv;
    CREATE TABLE #o (OrderID INT, ProductID INT, OrderDateKey INT, RequiredDateKey INT, ShippedDateKey INT,
                     CustomerID NCHAR(5) COLLATE DATABASE_DEFAULT, EmployeeID INT, ShipperID INT, Quantity SMALLINT,
                     UnitPrice MONEY, Discount DECIMAL(4, 2), FreightAllocated DECIMAL(19, 4),
                     OrderDate DATE, RequiredDate DATE, ShippedDate DATE);
    INSERT #o EXEC [$(ORIGEN)].dbo.GetOrdersChangesByRowVersion @a8, @h8;
    IF (SELECT COUNT(*) FROM #o) <> 3 OR EXISTS (SELECT 1 FROM #o WHERE OrderID <> 10248)
        THROW 50008, 'T8 FALLA: el rango de rowversion no devolvió solo las 3 líneas del pedido 10248', 1;
    INSERT staging.orders (OrderID, ProductID, OrderDateKey, RequiredDateKey, ShippedDateKey, CustomerSK, EmployeeSK, ProductSK,
                           ShipperSK, Quantity, UnitPrice, Discount, FreightAllocated, OrderDate, RequiredDate, ShippedDate)
    SELECT o.OrderID, o.ProductID, o.OrderDateKey, o.RequiredDateKey, o.ShippedDateKey,
           ISNULL(dc.CustomerSK, -1), ISNULL(de.EmployeeSK, -1), ISNULL(dp.ProductSK, -1), ISNULL(ds.ShipperSK, -1),
           o.Quantity, o.UnitPrice, o.Discount, o.FreightAllocated, o.OrderDate, o.RequiredDate, o.ShippedDate
    FROM #o o
    LEFT JOIN dbo.DimCustomer dc ON dc.CustomerID = o.CustomerID
    LEFT JOIN dbo.DimEmployee de ON de.EmployeeID = o.EmployeeID
    LEFT JOIN dbo.DimProduct  dp ON dp.ProductID  = o.ProductID
    LEFT JOIN dbo.DimShipper  ds ON ds.ShipperID  = o.ShipperID;
    EXEC dbo.DW_MergeFactOrders;
    IF (SELECT Quantity FROM dbo.FactOrders WHERE OrderID = 10248 AND ProductID = 11) <> @cant + 1
       OR EXISTS (SELECT 1 FROM dbo.FactOrders WHERE OrderID = 10248 AND (ShippedDateKey <> 19960720 OR ShippedDate <> '19960720'))
       OR (SELECT SUM(FreightAllocated) FROM dbo.FactOrders WHERE OrderID = 10248)
          <> (SELECT CONVERT(DECIMAL(19, 4), Freight) FROM [$(ORIGEN)].dbo.Orders WHERE OrderID = 10248)
       OR (SELECT NetAmount FROM dbo.FactOrders WHERE OrderID = 10248 AND ProductID = 11)
          <> (@cant + 1) * (SELECT UnitPrice FROM [$(ORIGEN)].dbo.OrderDetails WHERE OrderID = 10248 AND ProductID = 11)
       OR (SELECT COUNT(*) FROM dbo.FactOrders) <> 2155
        THROW 50008, 'T8 FALLA: DW_MergeFactOrders no aplicó los cambios del pedido', 1;
ROLLBACK;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK;
    UPDATE [$(ORIGEN)].dbo.Orders SET ShippedDate = @envio WHERE OrderID = 10248;
    UPDATE [$(ORIGEN)].dbo.OrderDetails SET Quantity = @cant WHERE OrderID = 10248 AND ProductID = 11;
    THROW;
END CATCH;
UPDATE [$(ORIGEN)].dbo.Orders SET ShippedDate = @envio WHERE OrderID = 10248;
UPDATE [$(ORIGEN)].dbo.OrderDetails SET Quantity = @cant WHERE OrderID = 10248 AND ProductID = 11;
PRINT 'T8 OK  envío y cantidad del pedido 10248 aplicados con DW_MergeFactOrders; flete del pedido sigue cuadrando (revertido)';

PRINT 'SMOKE TEST OK';
GO
