CREATE PROCEDURE [dbo].[DW_MergeDimProduct]
AS
BEGIN
    SET NOCOUNT ON;

    UPDATE dp
    SET [ProductName]     = sp.[ProductName]
       ,[CategoryName]    = sp.[CategoryName]
       ,[SupplierName]    = sp.[SupplierName]
       ,[SupplierCountry] = sp.[SupplierCountry]
       ,[QuantityPerUnit] = sp.[QuantityPerUnit]
       ,[ListPrice]       = sp.[ListPrice]
       ,[Discontinued]    = sp.[Discontinued]
    FROM [dbo].[DimProduct]        dp
    INNER JOIN [staging].[product] sp ON (dp.[ProductSK] = sp.[ProductSK]);
END
GO
