/*
Despliega el almacén NorthWindDW con sqlcmd, sin Visual Studio, desde los archivos del proyecto.
Ejecutar desde la carpeta NorthWindBI:
  sqlcmd -S "(localdb)\MSSQLLocalDB" -E -C -b -f 65001 -d NorthWindDW -i deploy\deploy_dw.sql
*/
:on error exit
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;  -- sqlcmd lo deja en OFF; lo exigen los nombres entre comillas y las columnas persistidas
SET ANSI_NULLS ON;
GO
:r ".\NorthWindDW\Schema\Security\staging.sql"
-- Dimensiones antes que el hecho
:r ".\NorthWindDW\Schema\Tables\dbo\DimDate.sql"
:r ".\NorthWindDW\Schema\Tables\dbo\DimCustomer.sql"
:r ".\NorthWindDW\Schema\Tables\dbo\DimEmployee.sql"
:r ".\NorthWindDW\Schema\Tables\dbo\DimProduct.sql"
:r ".\NorthWindDW\Schema\Tables\dbo\DimShipper.sql"
:r ".\NorthWindDW\Schema\Tables\dbo\FactOrders.sql"
:r ".\NorthWindDW\Schema\Tables\dbo\PackageConfig.sql"
-- Staging
:r ".\NorthWindDW\Schema\Tables\staging\staging.customer.sql"
:r ".\NorthWindDW\Schema\Tables\staging\staging.employee.sql"
:r ".\NorthWindDW\Schema\Tables\staging\staging.product.sql"
:r ".\NorthWindDW\Schema\Tables\staging\staging.shipper.sql"
:r ".\NorthWindDW\Schema\Tables\staging\staging.orders.sql"
-- Procedimientos
:r ".\NorthWindDW\Schema\Programmability\Stored Procedures\GetLastPackageRowVersion.sql"
:r ".\NorthWindDW\Schema\Programmability\Stored Procedures\UpdateLastPackageRowVersion.sql"
:r ".\NorthWindDW\Schema\Programmability\Stored Procedures\DW_MergeDimCustomer.sql"
:r ".\NorthWindDW\Schema\Programmability\Stored Procedures\DW_MergeDimEmployee.sql"
:r ".\NorthWindDW\Schema\Programmability\Stored Procedures\DW_MergeDimProduct.sql"
:r ".\NorthWindDW\Schema\Programmability\Stored Procedures\DW_MergeDimShipper.sql"
:r ".\NorthWindDW\Schema\Programmability\Stored Procedures\DW_MergeFactOrders.sql"
-- Datos de referencia (mismo post-deploy que publica el proyecto)
:r ".\NorthWindDW\Scripts\PackageConfig.data.sql"
:r ".\NorthWindDW\Scripts\DimDate.data.sql"
:r ".\NorthWindDW\Scripts\UnknownDate.data.sql"
:r ".\NorthWindDW\Scripts\UnknownMembers.data.sql"
PRINT 'NorthWindDW desplegada.';
GO
