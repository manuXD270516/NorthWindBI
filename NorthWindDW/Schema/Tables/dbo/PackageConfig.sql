-- Última rowversion procesada por tabla de origen (carga incremental del ETL).
CREATE TABLE [dbo].[PackageConfig]
(
    [PackageID]      [int] IDENTITY(1, 1) NOT NULL CONSTRAINT [PK_PackageConfig] PRIMARY KEY,
    [TableName]      [varchar](50) NOT NULL CONSTRAINT [UQ_PackageConfig_TableName] UNIQUE,
    [LastRowVersion] [bigint]      NULL
);
GO
