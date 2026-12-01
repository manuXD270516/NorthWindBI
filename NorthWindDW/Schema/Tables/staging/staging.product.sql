CREATE TABLE [staging].[product]
(
    [ProductSK]       [int]            NOT NULL,
    [ProductName]     [nvarchar](40)   NOT NULL,
    [CategoryName]    [nvarchar](15)   NOT NULL,
    [SupplierName]    [nvarchar](40)   NOT NULL,
    [SupplierCountry] [nvarchar](15)   NULL,
    [QuantityPerUnit] [nvarchar](20)   NULL,
    [ListPrice]       [decimal](19, 4) NULL,
    [Discontinued]    [bit]            NOT NULL
);
GO
