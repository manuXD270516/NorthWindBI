-- Miembros "Desconocido" (SK = -1): el ETL los usa cuando el origen trae un cliente, empleado,
-- producto o transportista nulo o inexistente, para no perder la línea de pedido.
IF NOT EXISTS (SELECT 1 FROM [dbo].[DimCustomer] WHERE [CustomerSK] = -1)
BEGIN
    SET IDENTITY_INSERT [dbo].[DimCustomer] ON;
    INSERT [dbo].[DimCustomer] ([CustomerSK], [CustomerID], [CompanyName]) VALUES (-1, N'?', N'Desconocido');
    SET IDENTITY_INSERT [dbo].[DimCustomer] OFF;
END
GO
IF NOT EXISTS (SELECT 1 FROM [dbo].[DimEmployee] WHERE [EmployeeSK] = -1)
BEGIN
    SET IDENTITY_INSERT [dbo].[DimEmployee] ON;
    INSERT [dbo].[DimEmployee] ([EmployeeSK], [EmployeeID], [FullName], [LastName], [FirstName])
    VALUES (-1, -1, N'Desconocido', N'Desconocido', N'?');
    SET IDENTITY_INSERT [dbo].[DimEmployee] OFF;
END
GO
IF NOT EXISTS (SELECT 1 FROM [dbo].[DimProduct] WHERE [ProductSK] = -1)
BEGIN
    SET IDENTITY_INSERT [dbo].[DimProduct] ON;
    INSERT [dbo].[DimProduct] ([ProductSK], [ProductID], [ProductName], [CategoryName], [SupplierName], [Discontinued])
    VALUES (-1, -1, N'Desconocido', N'Desconocida', N'Desconocido', 0);
    SET IDENTITY_INSERT [dbo].[DimProduct] OFF;
END
GO
IF NOT EXISTS (SELECT 1 FROM [dbo].[DimShipper] WHERE [ShipperSK] = -1)
BEGIN
    SET IDENTITY_INSERT [dbo].[DimShipper] ON;
    INSERT [dbo].[DimShipper] ([ShipperSK], [ShipperID], [CompanyName]) VALUES (-1, -1, N'Desconocido');
    SET IDENTITY_INSERT [dbo].[DimShipper] OFF;
END
GO
