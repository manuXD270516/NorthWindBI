-- Hecho de ventas. Grano: una fila por línea de pedido (OrderID, ProductID).
-- Los importes se calculan en columnas persistidas para que todas las cargas usen la misma fórmula.
CREATE TABLE [dbo].[FactOrders]
(
    [OrderID]          [int]            NOT NULL,
    [ProductID]        [int]            NOT NULL,
    [OrderDateKey]     [int]            NOT NULL,
    [RequiredDateKey]  [int]            NOT NULL,
    [ShippedDateKey]   [int]            NOT NULL,
    [CustomerSK]       [int]            NOT NULL,
    [EmployeeSK]       [int]            NOT NULL,
    [ProductSK]        [int]            NOT NULL,
    [ShipperSK]        [int]            NOT NULL,
    [Quantity]         [int]            NOT NULL,
    [UnitPrice]        [decimal](19, 4) NOT NULL,
    [Discount]         [decimal](4, 2)  NOT NULL,
    [FreightAllocated] [decimal](19, 4) NOT NULL,
    [OrderDate]        [date]           NULL,
    [RequiredDate]     [date]           NULL,
    [ShippedDate]      [date]           NULL,
    [GrossAmount]      AS (CONVERT([decimal](19, 4), [Quantity] * [UnitPrice])) PERSISTED,
    [DiscountAmount]   AS (CONVERT([decimal](19, 4), [Quantity] * [UnitPrice] * [Discount])) PERSISTED,
    [NetAmount]        AS (CONVERT([decimal](19, 4), [Quantity] * [UnitPrice] * (1 - [Discount]))) PERSISTED,
    CONSTRAINT [PK_FactOrders] PRIMARY KEY CLUSTERED ([OrderID], [ProductID]),
    CONSTRAINT [FK_FactOrders_DimDate_OrderDate]    FOREIGN KEY ([OrderDateKey])    REFERENCES [dbo].[DimDate] ([DateKey]),
    CONSTRAINT [FK_FactOrders_DimDate_RequiredDate] FOREIGN KEY ([RequiredDateKey]) REFERENCES [dbo].[DimDate] ([DateKey]),
    CONSTRAINT [FK_FactOrders_DimDate_ShippedDate]  FOREIGN KEY ([ShippedDateKey])  REFERENCES [dbo].[DimDate] ([DateKey]),
    CONSTRAINT [FK_FactOrders_DimCustomer] FOREIGN KEY ([CustomerSK]) REFERENCES [dbo].[DimCustomer] ([CustomerSK]),
    CONSTRAINT [FK_FactOrders_DimEmployee] FOREIGN KEY ([EmployeeSK]) REFERENCES [dbo].[DimEmployee] ([EmployeeSK]),
    CONSTRAINT [FK_FactOrders_DimProduct]  FOREIGN KEY ([ProductSK])  REFERENCES [dbo].[DimProduct] ([ProductSK]),
    CONSTRAINT [FK_FactOrders_DimShipper]  FOREIGN KEY ([ShipperSK])  REFERENCES [dbo].[DimShipper] ([ShipperSK]),
    CONSTRAINT [CK_FactOrders_Quantity] CHECK ([Quantity] > 0),
    CONSTRAINT [CK_FactOrders_Discount] CHECK ([Discount] >= 0 AND [Discount] <= 1)
);
GO

CREATE NONCLUSTERED INDEX [IX_FactOrders_OrderDateKey] ON [dbo].[FactOrders] ([OrderDateKey]);
GO
CREATE NONCLUSTERED INDEX [IX_FactOrders_CustomerSK] ON [dbo].[FactOrders] ([CustomerSK]);
GO
CREATE NONCLUSTERED INDEX [IX_FactOrders_EmployeeSK] ON [dbo].[FactOrders] ([EmployeeSK]);
GO
CREATE NONCLUSTERED INDEX [IX_FactOrders_ProductSK] ON [dbo].[FactOrders] ([ProductSK]);
GO
CREATE NONCLUSTERED INDEX [IX_FactOrders_ShipperSK] ON [dbo].[FactOrders] ([ShipperSK]);
GO
