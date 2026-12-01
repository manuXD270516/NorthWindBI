/*
Prueba: carga inicial del DW desde NorthWindOLTP con los procedimientos Get*ChangesByRowVersion y
la PackageConfig, para comprobar que el modelo funciona. NO reemplaza el paquete ETL de SSIS (Tarea 3.2):
reproduce en T-SQL los mismos pasos (rango de rowversion, búsqueda de claves sustitutas, inserción).
  sqlcmd -S "(localdb)\MSSQLLocalDB" -E -C -b -f 65001 -d NorthWindDW -v ORIGEN=NorthWindOLTP -i tests\02_carga_inicial_dw.sql
*/
:on error exit
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;  -- sqlcmd lo deja en OFF; lo exigen los nombres entre comillas y las columnas persistidas
SET ANSI_NULLS ON;
SET XACT_ABORT ON;

DECLARE @fin BIGINT, @ini BIGINT;
DECLARE @rv TABLE (DBTS BIGINT);
INSERT @rv EXEC [$(ORIGEN)].[dbo].[GetDatabaseRowVersion];
SELECT @fin = DBTS FROM @rv;

BEGIN TRANSACTION;

-- Clientes -----------------------------------------------------------------------------------
SELECT @ini = LastRowVersion FROM dbo.PackageConfig WHERE TableName = 'Customer';
CREATE TABLE #c (CustomerID NCHAR(5) COLLATE DATABASE_DEFAULT, CompanyName NVARCHAR(40) COLLATE DATABASE_DEFAULT, ContactName NVARCHAR(30) COLLATE DATABASE_DEFAULT, ContactTitle NVARCHAR(30) COLLATE DATABASE_DEFAULT,
                 [Address] NVARCHAR(60) COLLATE DATABASE_DEFAULT, City NVARCHAR(15) COLLATE DATABASE_DEFAULT, Region NVARCHAR(15) COLLATE DATABASE_DEFAULT, PostalCode NVARCHAR(10) COLLATE DATABASE_DEFAULT,
                 Country NVARCHAR(15) COLLATE DATABASE_DEFAULT, Phone NVARCHAR(24) COLLATE DATABASE_DEFAULT, Fax NVARCHAR(24) COLLATE DATABASE_DEFAULT, rv BINARY(8), CustomerDesc NVARCHAR(MAX) COLLATE DATABASE_DEFAULT);
INSERT #c EXEC [$(ORIGEN)].[dbo].[GetCustomerChangesByRowVersion] @ini, @fin;
INSERT dbo.DimCustomer (CustomerID, CompanyName, ContactName, ContactTitle, [Address], City, Region, PostalCode, Country, Phone)
SELECT DISTINCT c.CustomerID, c.CompanyName, c.ContactName, c.ContactTitle, c.[Address], c.City, c.Region, c.PostalCode, c.Country, c.Phone
FROM #c c WHERE NOT EXISTS (SELECT 1 FROM dbo.DimCustomer d WHERE d.CustomerID = c.CustomerID);
EXEC dbo.UpdateLastPackageRowVersion 'Customer', @fin;

-- Empleados (el procedimiento devuelve una fila por territorio: se toma una por empleado) -------
SELECT @ini = LastRowVersion FROM dbo.PackageConfig WHERE TableName = 'Employee';
CREATE TABLE #e (EmployeeID INT, LastName NVARCHAR(20) COLLATE DATABASE_DEFAULT, FirstName NVARCHAR(10) COLLATE DATABASE_DEFAULT, Title NVARCHAR(30) COLLATE DATABASE_DEFAULT, TitleOfCourtesy NVARCHAR(25) COLLATE DATABASE_DEFAULT,
                 BirthDate DATETIME, HireDate DATETIME, [Address] NVARCHAR(60) COLLATE DATABASE_DEFAULT, City NVARCHAR(15) COLLATE DATABASE_DEFAULT, Region NVARCHAR(15) COLLATE DATABASE_DEFAULT,
                 PostalCode NVARCHAR(10) COLLATE DATABASE_DEFAULT, Country NVARCHAR(15) COLLATE DATABASE_DEFAULT, HomePhone NVARCHAR(24) COLLATE DATABASE_DEFAULT, Extension NVARCHAR(4) COLLATE DATABASE_DEFAULT, Photo VARBINARY(MAX),
                 Notes NVARCHAR(MAX) COLLATE DATABASE_DEFAULT, ReportsTo INT, PhotoPath NVARCHAR(255) COLLATE DATABASE_DEFAULT, TerritoryDescription NCHAR(50) COLLATE DATABASE_DEFAULT, RegionDescription NCHAR(50) COLLATE DATABASE_DEFAULT);
INSERT #e EXEC [$(ORIGEN)].[dbo].[GetEmployeeChangesByRowVersion] @ini, @fin;
INSERT dbo.DimEmployee (EmployeeID, FullName, LastName, FirstName, Title, TitleOfCourtesy, BirthDate, HireDate, City, Country,
                        ReportsToID, ReportsToName, SalesRegion)
SELECT e.EmployeeID, e.FirstName + N' ' + e.LastName, e.LastName, e.FirstName, e.Title, e.TitleOfCourtesy,
       CONVERT(DATE, e.BirthDate), CONVERT(DATE, e.HireDate), e.City, e.Country,
       e.ReportsTo, j.FirstName + N' ' + j.LastName, RTRIM(MAX(e.RegionDescription))
FROM #e e
LEFT JOIN [$(ORIGEN)].dbo.Employees j ON j.EmployeeID = e.ReportsTo
WHERE NOT EXISTS (SELECT 1 FROM dbo.DimEmployee d WHERE d.EmployeeID = e.EmployeeID)
GROUP BY e.EmployeeID, e.LastName, e.FirstName, e.Title, e.TitleOfCourtesy, e.BirthDate, e.HireDate, e.City, e.Country,
         e.ReportsTo, j.FirstName, j.LastName;
EXEC dbo.UpdateLastPackageRowVersion 'Employee', @fin;

-- Productos (ya trae categoría y proveedor desnormalizados) -------------------------------------
SELECT @ini = LastRowVersion FROM dbo.PackageConfig WHERE TableName = 'Product';
CREATE TABLE #p (ProductID INT, ProductName NVARCHAR(40) COLLATE DATABASE_DEFAULT, SupplierName NVARCHAR(40) COLLATE DATABASE_DEFAULT, CategoryName NVARCHAR(15) COLLATE DATABASE_DEFAULT,
                 SupplierCountry NVARCHAR(15) COLLATE DATABASE_DEFAULT, QuantityPerUnit NVARCHAR(20) COLLATE DATABASE_DEFAULT, UnitPrice MONEY, UnitsInStock SMALLINT, UnitsOnOrder SMALLINT,
                 ReorderLevel SMALLINT, Discontinued BIT);
INSERT #p EXEC [$(ORIGEN)].[dbo].[GetProductChangesByRowVersion] @ini, @fin;
INSERT dbo.DimProduct (ProductID, ProductName, CategoryName, SupplierName, SupplierCountry, QuantityPerUnit, ListPrice, Discontinued)
SELECT p.ProductID, p.ProductName, p.CategoryName, p.SupplierName, p.SupplierCountry, p.QuantityPerUnit, p.UnitPrice, p.Discontinued
FROM #p p
WHERE NOT EXISTS (SELECT 1 FROM dbo.DimProduct d WHERE d.ProductID = p.ProductID);
EXEC dbo.UpdateLastPackageRowVersion 'Product', @fin;

-- Transportistas --------------------------------------------------------------------------------
SELECT @ini = LastRowVersion FROM dbo.PackageConfig WHERE TableName = 'Shipper';
CREATE TABLE #s (ShipperID INT, CompanyName NVARCHAR(40) COLLATE DATABASE_DEFAULT, Phone NVARCHAR(24) COLLATE DATABASE_DEFAULT);
INSERT #s EXEC [$(ORIGEN)].[dbo].[GetShipperChangesByRowVersion] @ini, @fin;
INSERT dbo.DimShipper (ShipperID, CompanyName, Phone)
SELECT s.ShipperID, s.CompanyName, s.Phone FROM #s s
WHERE NOT EXISTS (SELECT 1 FROM dbo.DimShipper d WHERE d.ShipperID = s.ShipperID);
EXEC dbo.UpdateLastPackageRowVersion 'Shipper', @fin;

-- Hecho: busca las claves sustitutas como lo haría un Lookup de SSIS -----------------------------
SELECT @ini = LastRowVersion FROM dbo.PackageConfig WHERE TableName = 'Orders';
CREATE TABLE #o (OrderID INT, ProductID INT, OrderDateKey INT, RequiredDateKey INT, ShippedDateKey INT, CustomerID NCHAR(5) COLLATE DATABASE_DEFAULT,
                 EmployeeID INT, ShipperID INT, Quantity SMALLINT, UnitPrice MONEY, Discount DECIMAL(4, 2),
                 FreightAllocated DECIMAL(19, 4), OrderDate DATE, RequiredDate DATE, ShippedDate DATE);
INSERT #o EXEC [$(ORIGEN)].[dbo].[GetOrdersChangesByRowVersion] @ini, @fin;
INSERT dbo.FactOrders (OrderID, ProductID, OrderDateKey, RequiredDateKey, ShippedDateKey, CustomerSK, EmployeeSK, ProductSK, ShipperSK,
                       Quantity, UnitPrice, Discount, FreightAllocated, OrderDate, RequiredDate, ShippedDate)
SELECT o.OrderID, o.ProductID, o.OrderDateKey, o.RequiredDateKey, o.ShippedDateKey,
       -- Sin coincidencia (dato nulo o inexistente en el origen) => miembro "Desconocido" (-1): no se pierde la línea.
       ISNULL(dc.CustomerSK, -1), ISNULL(de.EmployeeSK, -1), ISNULL(dp.ProductSK, -1), ISNULL(ds.ShipperSK, -1),
       o.Quantity, o.UnitPrice, o.Discount, ISNULL(o.FreightAllocated, 0), o.OrderDate, o.RequiredDate, o.ShippedDate
FROM #o o
LEFT JOIN dbo.DimCustomer dc ON dc.CustomerID = o.CustomerID
LEFT JOIN dbo.DimEmployee de ON de.EmployeeID = o.EmployeeID
LEFT JOIN dbo.DimProduct  dp ON dp.ProductID  = o.ProductID
LEFT JOIN dbo.DimShipper  ds ON ds.ShipperID  = o.ShipperID
WHERE NOT EXISTS (SELECT 1 FROM dbo.FactOrders f WHERE f.OrderID = o.OrderID AND f.ProductID = o.ProductID);
EXEC dbo.UpdateLastPackageRowVersion 'Orders', @fin;

COMMIT;

SELECT 'DimCustomer' AS tabla, COUNT(*) AS filas FROM dbo.DimCustomer
UNION ALL SELECT 'DimEmployee', COUNT(*) FROM dbo.DimEmployee
UNION ALL SELECT 'DimProduct',  COUNT(*) FROM dbo.DimProduct
UNION ALL SELECT 'DimShipper',  COUNT(*) FROM dbo.DimShipper
UNION ALL SELECT 'DimDate',     COUNT(*) FROM dbo.DimDate
UNION ALL SELECT 'FactOrders',  COUNT(*) FROM dbo.FactOrders;
GO
