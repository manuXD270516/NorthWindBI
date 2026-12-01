-- Clientes modificados que ya existen en DimCustomer (el ETL resuelve el CustomerSK).
CREATE TABLE [staging].[customer]
(
    [CustomerSK]   [int]          NOT NULL,
    [CompanyName]  [nvarchar](40) NOT NULL,
    [ContactName]  [nvarchar](30) NULL,
    [ContactTitle] [nvarchar](30) NULL,
    [Address]      [nvarchar](60) NULL,
    [City]         [nvarchar](15) NULL,
    [Region]       [nvarchar](15) NULL,
    [PostalCode]   [nvarchar](10) NULL,
    [Country]      [nvarchar](15) NULL,
    [Phone]        [nvarchar](24) NULL
);
GO
