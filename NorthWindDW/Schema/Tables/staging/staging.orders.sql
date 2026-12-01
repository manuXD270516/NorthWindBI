-- Líneas de pedido modificadas que ya existen en FactOrders, con las claves sustitutas resueltas.
CREATE TABLE [staging].[orders]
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
    [ShippedDate]      [date]           NULL
);
GO
