-- Calendario 1996-01-01 a 2030-12-31: cubre la historia de NorthWind (1996-1998) y pedidos futuros.
-- Nombres en español sin depender de SET LANGUAGE; semana ISO; lunes = 1.
DECLARE @inicio DATE = '19960101', @fin DATE = '20301231';  -- margen para pedidos nuevos del OLTP

WITH n AS (
    SELECT TOP (DATEDIFF(DAY, @inicio, @fin) + 1)
           ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) - 1 AS i
    FROM sys.all_objects a CROSS JOIN sys.all_objects b
), d AS (
    SELECT DATEADD(DAY, CONVERT(INT, i), @inicio) AS f FROM n
)
INSERT [dbo].[DimDate] ([DateKey], [FullDate], [DayNumberOfWeek], [DayNameOfWeek], [DayNumberOfMonth],
                        [DayNumberOfYear], [WeekNumberOfYear], [MonthName], [MonthNumberOfYear],
                        [CalendarQuarter], [CalendarYear], [CalendarSemester])
SELECT CONVERT(INT, CONVERT(CHAR(8), d.f, 112))
      ,d.f
      ,x.dsem
      ,CHOOSE(x.dsem, N'Lunes', N'Martes', N'Miércoles', N'Jueves', N'Viernes', N'Sábado', N'Domingo')
      ,DAY(d.f)
      ,DATEPART(DAYOFYEAR, d.f)
      ,DATEPART(ISO_WEEK, d.f)
      ,CHOOSE(MONTH(d.f), N'Enero', N'Febrero', N'Marzo', N'Abril', N'Mayo', N'Junio', N'Julio',
              N'Agosto', N'Septiembre', N'Octubre', N'Noviembre', N'Diciembre')
      ,MONTH(d.f)
      ,DATEPART(QUARTER, d.f)
      ,YEAR(d.f)
      ,CASE WHEN MONTH(d.f) <= 6 THEN 1 ELSE 2 END
FROM d
CROSS APPLY (SELECT (DATEDIFF(DAY, '19000101', d.f) % 7) + 1 AS dsem) AS x   -- el 1900-01-01 fue lunes
WHERE NOT EXISTS (SELECT 1 FROM [dbo].[DimDate] dd WHERE dd.[DateKey] = CONVERT(INT, CONVERT(CHAR(8), d.f, 112)));
GO
