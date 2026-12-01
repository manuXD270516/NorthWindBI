-- Dimensión empleado (tipo 1). Desnormaliza el jefe (ReportsTo) y la región de ventas
-- (EmployeeTerritories -> Territories -> Region; cada empleado atiende una sola región).
CREATE TABLE [dbo].[DimEmployee]
(
    [EmployeeSK]      [int] IDENTITY(1, 1) NOT NULL CONSTRAINT [PK_DimEmployee] PRIMARY KEY,
    [EmployeeID]      [int]          NOT NULL,
    [FullName]        [nvarchar](31) NOT NULL,
    [LastName]        [nvarchar](20) NOT NULL,
    [FirstName]       [nvarchar](10) NOT NULL,
    [Title]           [nvarchar](30) NULL,
    [TitleOfCourtesy] [nvarchar](25) NULL,
    [BirthDate]       [date]         NULL,
    [HireDate]        [date]         NULL,
    [City]            [nvarchar](15) NULL,
    [Country]         [nvarchar](15) NULL,
    [ReportsToID]     [int]          NULL,
    [ReportsToName]   [nvarchar](31) NULL,
    [SalesRegion]     [nvarchar](50) NULL,
    CONSTRAINT [UQ_DimEmployee_EmployeeID] UNIQUE ([EmployeeID])
);
GO
