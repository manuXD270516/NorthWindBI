-- Líneas de pedido nuevas o modificadas entre dos rowversion (origen del hecho FactOrders).
-- Agregado para el DW, con el mismo patrón que GetOrdersChangesByRowVersion del demo BikeStores.
-- Devuelve todas las líneas de cada pedido tocado, para que el reparto del flete se recalcule completo.
CREATE PROCEDURE [dbo].[GetOrdersChangesByRowVersion]
(
    @startRow BIGINT
   ,@endRow   BIGINT
)
AS
BEGIN
    SET NOCOUNT ON;

    WITH lineas AS (
        SELECT o.[OrderID]
              ,od.[ProductID]
              ,o.[OrderDate], o.[RequiredDate], o.[ShippedDate]
              ,o.[CustomerID], o.[EmployeeID], o.[ShipVia]
              ,od.[Quantity], od.[UnitPrice], od.[Discount]
              ,ISNULL(o.[Freight], 0) AS [Freight]
              -- Flete repartido según el peso de la línea en el importe bruto del pedido (redondeado a 4 decimales).
              ,Parte = CONVERT(DECIMAL(19, 4), ISNULL(o.[Freight], 0) * od.[UnitPrice] * od.[Quantity]
                       / NULLIF(SUM(od.[UnitPrice] * od.[Quantity]) OVER (PARTITION BY o.[OrderID]), 0))
              ,Ultima = ROW_NUMBER() OVER (PARTITION BY o.[OrderID] ORDER BY od.[ProductID] DESC)
        FROM [dbo].[Orders]             o
        INNER JOIN [dbo].[OrderDetails] od ON (o.[OrderID] = od.[OrderID])
        WHERE o.[OrderID] IN (
            SELECT x.[OrderID] FROM [dbo].[Orders] x
            WHERE x.[rowversion] > CONVERT(ROWVERSION, @startRow) AND x.[rowversion] <= CONVERT(ROWVERSION, @endRow)
            UNION
            SELECT y.[OrderID] FROM [dbo].[OrderDetails] y
            WHERE y.[rowversion] > CONVERT(ROWVERSION, @startRow) AND y.[rowversion] <= CONVERT(ROWVERSION, @endRow))
    )
    SELECT l.[OrderID]
          ,l.[ProductID]
          ,OrderDateKey    = ISNULL(CONVERT(INT, CONVERT(CHAR(8), l.[OrderDate], 112)), 0)
          ,RequiredDateKey = ISNULL(CONVERT(INT, CONVERT(CHAR(8), l.[RequiredDate], 112)), 0)
          ,ShippedDateKey  = ISNULL(CONVERT(INT, CONVERT(CHAR(8), l.[ShippedDate], 112)), 0)
          ,l.[CustomerID]
          ,l.[EmployeeID]
          ,l.[ShipVia] AS [ShipperID]
          ,l.[Quantity]
          ,l.[UnitPrice]
          ,CONVERT(DECIMAL(4, 2), l.[Discount]) AS [Discount]
          -- La última línea absorbe el redondeo: la suma por pedido es exactamente Orders.Freight.
          ,FreightAllocated = CASE WHEN l.[Ultima] = 1
                                   THEN CONVERT(DECIMAL(19, 4), l.[Freight]) - (SUM(ISNULL(l.[Parte], 0)) OVER (PARTITION BY l.[OrderID]) - ISNULL(l.[Parte], 0))
                                   ELSE ISNULL(l.[Parte], 0) END
          ,CONVERT(DATE, l.[OrderDate])    AS [OrderDate]
          ,CONVERT(DATE, l.[RequiredDate]) AS [RequiredDate]
          ,CONVERT(DATE, l.[ShippedDate])  AS [ShippedDate]
    FROM lineas l;
END
GO
