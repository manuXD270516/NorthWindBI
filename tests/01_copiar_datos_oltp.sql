/*
Prueba: copia los datos de NorthWind restaurada desde el .bak del docente a NorthWindOLTP
(desplegada desde el proyecto). Así la base de origen del DW tiene los procedimientos del proyecto.
  sqlcmd -S "(localdb)\MSSQLLocalDB" -E -C -b -f 65001 -d NorthWindOLTP -v ORIGEN=NorthWind -i tests\01_copiar_datos_oltp.sql
*/
:on error exit
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;  -- sqlcmd lo deja en OFF; lo exigen los nombres entre comillas y las columnas persistidas
SET ANSI_NULLS ON;

DECLARE @sql NVARCHAR(MAX) = N'';

-- Desactiva las FK mientras copia y las vuelve a validar al final (WITH CHECK).
SELECT @sql += N'ALTER TABLE ' + QUOTENAME(s.name) + N'.' + QUOTENAME(t.name) + N' NOCHECK CONSTRAINT ALL;' + CHAR(10)
FROM sys.tables t JOIN sys.schemas s ON s.schema_id = t.schema_id;

SELECT @sql += CASE WHEN OBJECTPROPERTY(t.object_id, 'TableHasIdentity') = 1
                    THEN N'SET IDENTITY_INSERT ' + QUOTENAME(s.name) + N'.' + QUOTENAME(t.name) + N' ON;' + CHAR(10) ELSE N'' END
             + N'INSERT ' + QUOTENAME(s.name) + N'.' + QUOTENAME(t.name) + N' (' + c.cols + N') SELECT ' + c.cols
             + N' FROM [$(ORIGEN)].' + QUOTENAME(s.name) + N'.' + QUOTENAME(t.name) + N';' + CHAR(10)
             + CASE WHEN OBJECTPROPERTY(t.object_id, 'TableHasIdentity') = 1
                    THEN N'SET IDENTITY_INSERT ' + QUOTENAME(s.name) + N'.' + QUOTENAME(t.name) + N' OFF;' + CHAR(10) ELSE N'' END
FROM sys.tables t
JOIN sys.schemas s ON s.schema_id = t.schema_id
CROSS APPLY (SELECT STRING_AGG(CONVERT(NVARCHAR(MAX), QUOTENAME(col.name)), N', ') WITHIN GROUP (ORDER BY col.column_id)
             FROM sys.columns col JOIN sys.types ty ON ty.user_type_id = col.user_type_id
             WHERE col.object_id = t.object_id AND ty.name <> 'timestamp' AND col.is_computed = 0) AS c(cols);

SELECT @sql += N'ALTER TABLE ' + QUOTENAME(s.name) + N'.' + QUOTENAME(t.name) + N' WITH CHECK CHECK CONSTRAINT ALL;' + CHAR(10)
FROM sys.tables t JOIN sys.schemas s ON s.schema_id = t.schema_id;

EXEC sys.sp_executesql @sql;
PRINT 'Datos copiados a NorthWindOLTP.';
GO
