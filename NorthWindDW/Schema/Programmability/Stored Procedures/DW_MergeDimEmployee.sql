CREATE PROCEDURE [dbo].[DW_MergeDimEmployee]
AS
BEGIN
    SET NOCOUNT ON;

    UPDATE de
    SET [FullName]        = se.[FullName]
       ,[LastName]        = se.[LastName]
       ,[FirstName]       = se.[FirstName]
       ,[Title]           = se.[Title]
       ,[TitleOfCourtesy] = se.[TitleOfCourtesy]
       ,[BirthDate]       = se.[BirthDate]
       ,[HireDate]        = se.[HireDate]
       ,[City]            = se.[City]
       ,[Country]         = se.[Country]
       ,[ReportsToID]     = se.[ReportsToID]
       ,[ReportsToName]   = se.[ReportsToName]
       ,[SalesRegion]     = se.[SalesRegion]
    FROM [dbo].[DimEmployee]        de
    INNER JOIN [staging].[employee] se ON (de.[EmployeeSK] = se.[EmployeeSK]);
END
GO
