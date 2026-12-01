-- Actualiza las líneas de pedido que cambiaron en el origen (fechas de envío, cantidades, precios).
CREATE PROCEDURE [dbo].[DW_MergeFactOrders]
AS
BEGIN
    SET NOCOUNT ON;

    UPDATE fo
    SET [OrderDateKey]     = so.[OrderDateKey]
       ,[RequiredDateKey]  = so.[RequiredDateKey]
       ,[ShippedDateKey]   = so.[ShippedDateKey]
       ,[CustomerSK]       = so.[CustomerSK]
       ,[EmployeeSK]       = so.[EmployeeSK]
       ,[ProductSK]        = so.[ProductSK]
       ,[ShipperSK]        = so.[ShipperSK]
       ,[Quantity]         = so.[Quantity]
       ,[UnitPrice]        = so.[UnitPrice]
       ,[Discount]         = so.[Discount]
       ,[FreightAllocated] = so.[FreightAllocated]
       ,[OrderDate]        = so.[OrderDate]
       ,[RequiredDate]     = so.[RequiredDate]
       ,[ShippedDate]      = so.[ShippedDate]
    FROM [dbo].[FactOrders]       fo
    INNER JOIN [staging].[orders] so ON (fo.[OrderID] = so.[OrderID] AND fo.[ProductID] = so.[ProductID]);
END
GO
