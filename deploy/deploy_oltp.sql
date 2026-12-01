/*
Despliega el esquema de NorthWindOLTP con sqlcmd, sin Visual Studio.
Usa los mismos archivos del proyecto, en orden de dependencias. Ejecutar desde la carpeta NorthWindBI:
  sqlcmd -S "(localdb)\MSSQLLocalDB" -E -C -b -f 65001 -d NorthWindOLTP -i deploy\deploy_oltp.sql
*/
:on error exit
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;  -- sqlcmd lo deja en OFF; lo exigen los nombres entre comillas y las columnas persistidas
SET ANSI_NULLS ON;
GO
-- Tablas (padres antes que hijas)
:r ".\NorthWindOLTP\Schema\Tables\Categories.sql"
:r ".\NorthWindOLTP\Schema\Tables\CustomerDemographics.sql"
:r ".\NorthWindOLTP\Schema\Tables\Customers.sql"
:r ".\NorthWindOLTP\Schema\Tables\CustomerCustomerDemo.sql"
:r ".\NorthWindOLTP\Schema\Tables\Employees.sql"
:r ".\NorthWindOLTP\Schema\Tables\Region.sql"
:r ".\NorthWindOLTP\Schema\Tables\Territories.sql"
:r ".\NorthWindOLTP\Schema\Tables\EmployeeTerritories.sql"
:r ".\NorthWindOLTP\Schema\Tables\Shippers.sql"
:r ".\NorthWindOLTP\Schema\Tables\Suppliers.sql"
:r ".\NorthWindOLTP\Schema\Tables\Products.sql"
:r ".\NorthWindOLTP\Schema\Tables\Orders.sql"
:r ".\NorthWindOLTP\Schema\Tables\OrderDetails.sql"
-- Vistas (las que usan otras vistas, al final)
:r ".\NorthWindOLTP\Schema\Views\Order Details Extended.sql"
:r ".\NorthWindOLTP\Schema\Views\Order Subtotals.sql"
:r ".\NorthWindOLTP\Schema\Views\Product Sales for 1997.sql"
:r ".\NorthWindOLTP\Schema\Views\Alphabetical list of products.sql"
:r ".\NorthWindOLTP\Schema\Views\Category Sales for 1997.sql"
:r ".\NorthWindOLTP\Schema\Views\Current Product List.sql"
:r ".\NorthWindOLTP\Schema\Views\Customer and Suppliers by City.sql"
:r ".\NorthWindOLTP\Schema\Views\Invoices.sql"
:r ".\NorthWindOLTP\Schema\Views\Orders Qry.sql"
:r ".\NorthWindOLTP\Schema\Views\Products Above Average Price.sql"
:r ".\NorthWindOLTP\Schema\Views\Products by Category.sql"
:r ".\NorthWindOLTP\Schema\Views\Quarterly Orders.sql"
:r ".\NorthWindOLTP\Schema\Views\Sales Totals by Amount.sql"
:r ".\NorthWindOLTP\Schema\Views\Sales by Category.sql"
:r ".\NorthWindOLTP\Schema\Views\Summary of Sales by Quarter.sql"
:r ".\NorthWindOLTP\Schema\Views\Summary of Sales by Year.sql"
-- Procedimientos
:r ".\NorthWindOLTP\Schema\Programmability\Stored Procedures\CustOrderHist.sql"
:r ".\NorthWindOLTP\Schema\Programmability\Stored Procedures\CustOrdersDetail.sql"
:r ".\NorthWindOLTP\Schema\Programmability\Stored Procedures\CustOrdersOrders.sql"
:r ".\NorthWindOLTP\Schema\Programmability\Stored Procedures\Employee Sales by Country.sql"
:r ".\NorthWindOLTP\Schema\Programmability\Stored Procedures\Sales by Year.sql"
:r ".\NorthWindOLTP\Schema\Programmability\Stored Procedures\SalesByCategory.sql"
:r ".\NorthWindOLTP\Schema\Programmability\Stored Procedures\Ten Most Expensive Products.sql"
:r ".\NorthWindOLTP\Schema\Programmability\Stored Procedures\GetDatabaseRowVersion.sql"
:r ".\NorthWindOLTP\Schema\Programmability\Stored Procedures\GetCustomerChangesByRowVersion.sql"
:r ".\NorthWindOLTP\Schema\Programmability\Stored Procedures\GetEmployeeChangesByRowVersion.sql"
:r ".\NorthWindOLTP\Schema\Programmability\Stored Procedures\GetProductChangesByRowVersion.sql"
:r ".\NorthWindOLTP\Schema\Programmability\Stored Procedures\GetShipperChangesByRowVersion.sql"
:r ".\NorthWindOLTP\Schema\Programmability\Stored Procedures\GetOrdersChangesByRowVersion.sql"
PRINT 'NorthWindOLTP desplegada.';
GO
