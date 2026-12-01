-- Actualización tipo 1: sobrescribe los atributos de los clientes que llegaron a staging.
CREATE PROCEDURE [dbo].[DW_MergeDimCustomer]
AS
BEGIN
    SET NOCOUNT ON;

    UPDATE dc
    SET [CompanyName]  = sc.[CompanyName]
       ,[ContactName]  = sc.[ContactName]
       ,[ContactTitle] = sc.[ContactTitle]
       ,[Address]      = sc.[Address]
       ,[City]         = sc.[City]
       ,[Region]       = sc.[Region]
       ,[PostalCode]   = sc.[PostalCode]
       ,[Country]      = sc.[Country]
       ,[Phone]        = sc.[Phone]
    FROM [dbo].[DimCustomer]        dc
    INNER JOIN [staging].[customer] sc ON (dc.[CustomerSK] = sc.[CustomerSK]);
END
GO
