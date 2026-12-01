-- Una fila por tabla de origen; 0 = nunca se cargó (la primera ejecución trae todo).
MERGE [dbo].[PackageConfig] AS t
USING (VALUES ('Customer'), ('Employee'), ('Product'), ('Shipper'), ('Orders')) AS s ([TableName])
    ON t.[TableName] = s.[TableName]
WHEN NOT MATCHED THEN
    INSERT ([TableName], [LastRowVersion]) VALUES (s.[TableName], 0);
GO
