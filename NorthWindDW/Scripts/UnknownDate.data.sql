-- Miembro "sin fecha" (DateKey 0) para pedidos todavía no enviados; cumple el papel del PatchDimDate del demo.
IF NOT EXISTS (SELECT 1 FROM [dbo].[DimDate] WHERE [DateKey] = 0)
    INSERT [dbo].[DimDate] ([DateKey], [FullDate], [DayNumberOfWeek], [DayNameOfWeek], [DayNumberOfMonth],
                            [DayNumberOfYear], [WeekNumberOfYear], [MonthName], [MonthNumberOfYear],
                            [CalendarQuarter], [CalendarYear], [CalendarSemester])
    VALUES (0, '19000101', 0, N'Sin fecha', 0, 0, 0, N'Sin fecha', 0, 0, 0, 0);
GO
