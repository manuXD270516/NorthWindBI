-- Dimensión producto (tipo 1). Desnormaliza Categories y Suppliers en una sola tabla (estrella, no copo de nieve).
CREATE TABLE [dbo].[DimProduct]
(
    [ProductSK]       [int] IDENTITY(1, 1) NOT NULL CONSTRAINT [PK_DimProduct] PRIMARY KEY,
    [ProductID]       [int]            NOT NULL,
    [ProductName]     [nvarchar](40)   NOT NULL,
    [CategoryName]    [nvarchar](15)   NOT NULL,
    [SupplierName]    [nvarchar](40)   NOT NULL,
    [SupplierCountry] [nvarchar](15)   NULL,
    [QuantityPerUnit] [nvarchar](20)   NULL,
    [ListPrice]       [decimal](19, 4) NULL,
    [Discontinued]    [bit]            NOT NULL,
    CONSTRAINT [UQ_DimProduct_ProductID] UNIQUE ([ProductID])
);
GO
