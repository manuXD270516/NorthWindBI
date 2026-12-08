"""Genera NorthWind.bim, el modelo tabular de Analysis Services sobre NorthWindDW.

Sigue el patrón de BikeStoresOLAP (compatibilidad 1600, origen estructurado con
Power Query, una partición por tabla) y agrega jerarquías, inteligencia de tiempo
y columnas técnicas ocultas. Solo usa la biblioteca estándar.

Uso (desde la carpeta NorthWindOLAP):
    python generador/generar_bim.py
"""
from __future__ import annotations

import json
import sys
import uuid
from pathlib import Path

ORIGEN = "SQL/localhost;NorthWindDW"
NS = uuid.UUID("5f0c6c2e-2b1e-4d4f-9a52-7c1d3e8b9a10")  # GUID estables entre ejecuciones

# Tipos de SQL Server -> tipos del modelo tabular
TIPOS = {"int": "int64", "smallint": "int64", "tinyint": "int64", "nvarchar": "string",
         "nchar": "string", "date": "dateTime", "decimal": "decimal", "bit": "boolean"}

# tabla del modelo -> (tabla del DW, [(columna, tipo SQL, oculta)])
TABLAS = {
    "Cliente": ("DimCustomer", [
        ("CustomerSK", "int", True), ("CustomerID", "nchar", False), ("CompanyName", "nvarchar", False),
        ("ContactName", "nvarchar", False), ("ContactTitle", "nvarchar", False), ("Address", "nvarchar", False),
        ("City", "nvarchar", False), ("Region", "nvarchar", False), ("PostalCode", "nvarchar", False),
        ("Country", "nvarchar", False), ("Phone", "nvarchar", False)]),
    "Empleado": ("DimEmployee", [
        ("EmployeeSK", "int", True), ("EmployeeID", "int", False), ("FullName", "nvarchar", False),
        ("LastName", "nvarchar", False), ("FirstName", "nvarchar", False), ("Title", "nvarchar", False),
        ("TitleOfCourtesy", "nvarchar", False), ("BirthDate", "date", False), ("HireDate", "date", False),
        ("City", "nvarchar", False), ("Country", "nvarchar", False), ("ReportsToID", "int", True),
        ("ReportsToName", "nvarchar", False), ("SalesRegion", "nvarchar", False)]),
    "Producto": ("DimProduct", [
        ("ProductSK", "int", True), ("ProductID", "int", False), ("ProductName", "nvarchar", False),
        ("CategoryName", "nvarchar", False), ("SupplierName", "nvarchar", False),
        ("SupplierCountry", "nvarchar", False), ("QuantityPerUnit", "nvarchar", False),
        ("ListPrice", "decimal", False), ("Discontinued", "bit", False)]),
    "Transportista": ("DimShipper", [
        ("ShipperSK", "int", True), ("ShipperID", "int", False), ("CompanyName", "nvarchar", False),
        ("Phone", "nvarchar", False)]),
    "Fecha": ("DimDate", [
        ("DateKey", "int", True), ("FullDate", "date", False), ("DayNumberOfWeek", "tinyint", True),
        ("DayNameOfWeek", "nvarchar", False), ("DayNumberOfMonth", "tinyint", False),
        ("DayNumberOfYear", "smallint", False), ("WeekNumberOfYear", "tinyint", False),
        ("MonthName", "nvarchar", False), ("MonthNumberOfYear", "tinyint", False),
        ("CalendarQuarter", "tinyint", False), ("CalendarYear", "smallint", False),
        ("CalendarSemester", "tinyint", False)]),
    "Ventas": ("FactOrders", [
        ("OrderID", "int", False), ("ProductID", "int", True), ("OrderDateKey", "int", True),
        ("RequiredDateKey", "int", True), ("ShippedDateKey", "int", True), ("CustomerSK", "int", True),
        ("EmployeeSK", "int", True), ("ProductSK", "int", True), ("ShipperSK", "int", True),
        ("Quantity", "int", True), ("UnitPrice", "decimal", True), ("Discount", "decimal", True),
        ("FreightAllocated", "decimal", True), ("OrderDate", "date", True), ("RequiredDate", "date", True),
        ("ShippedDate", "date", True), ("GrossAmount", "decimal", True), ("DiscountAmount", "decimal", True),
        ("NetAmount", "decimal", True)]),
}

DESCRIPCIONES = {
    "Cliente": "Clientes (DimCustomer). CustomerSK = -1 es el miembro desconocido (sin país ni ciudad).",
    "Empleado": "Empleados vendedores (DimEmployee) con su jefe y región de ventas.",
    "Producto": "Productos (DimProduct) con categoría y proveedor.",
    "Transportista": "Empresas de envío (DimShipper).",
    "Fecha": "Calendario (DimDate). DateKey = 0 es 'Sin fecha' (pedidos no enviados).",
    "Ventas": "Líneas de pedido (FactOrders): un registro por pedido y producto.",
}

MONEDA = "\\$#,0.00;(\\$#,0.00);\\$#,0.00"
ENTERO = "#,0"
PORCENTAJE = "0.00 %;-0.00 %;0.00 %"

# Las medidas de tiempo quedan en blanco en fechas posteriores a la última venta (DimDate llega a 2030)
# y en la fila "Sin fecha" (año 0), para que no repitan el acumulado en meses sin datos.
HAY_VENTAS = ("IF ( MIN ( Fecha[FullDate] ) <= CALCULATE ( MAX ( Ventas[OrderDate] ), REMOVEFILTERS () ) "
              "&& MAX ( Fecha[CalendarYear] ) > 0, ")

MEDIDAS = [
    ("Ventas Brutas", "SUM ( Ventas[GrossAmount] )", MONEDA, "Precio unitario por cantidad, antes del descuento."),
    ("Descuento", "SUM ( Ventas[DiscountAmount] )", MONEDA, "Importe descontado."),
    ("Ventas Netas", "SUM ( Ventas[NetAmount] )", MONEDA, "Ventas brutas menos descuento."),
    ("Flete", "SUM ( Ventas[FreightAllocated] )", MONEDA, "Flete del pedido prorrateado por línea."),
    ("Cantidad", "SUM ( Ventas[Quantity] )", ENTERO, "Unidades vendidas."),
    ("Órdenes", "DISTINCTCOUNT ( Ventas[OrderID] )", ENTERO, "Pedidos distintos."),
    ("Líneas", "COUNTROWS ( Ventas )", ENTERO, "Líneas de pedido."),
    ("Ticket Promedio", "DIVIDE ( [Ventas Netas], [Órdenes] )", MONEDA, "Ventas netas por pedido."),
    ("% Descuento", "DIVIDE ( [Descuento], [Ventas Brutas] )", PORCENTAJE, "Descuento sobre ventas brutas."),
    ("Ventas Netas YTD", HAY_VENTAS + "TOTALYTD ( [Ventas Netas], Fecha[FullDate] ) )", MONEDA,
     "Acumulado del año calendario hasta la fecha del contexto (en blanco después de la última venta)."),
    ("Ventas Netas Año Anterior",
     HAY_VENTAS + "CALCULATE ( [Ventas Netas], SAMEPERIODLASTYEAR ( Fecha[FullDate] ) ) )", MONEDA,
     "Ventas netas del mismo período del año anterior (en blanco después de la última venta)."),
    ("Crecimiento Interanual %",
     "DIVIDE ( [Ventas Netas] - [Ventas Netas Año Anterior], [Ventas Netas Año Anterior] )", PORCENTAJE,
     "Variación de ventas netas respecto del mismo período del año anterior."),
    ("Ventas Netas Año Anterior Comparable",
     "VAR UltimaVenta = CALCULATE ( MAX ( Ventas[OrderDate] ), REMOVEFILTERS () )\n"
     "RETURN\n"
     "    IF (\n"
     "        HASONEVALUE ( Fecha[CalendarYear] ),\n"
     "        CALCULATE (\n"
     "            [Ventas Netas],\n"
     "            SAMEPERIODLASTYEAR ( FILTER ( VALUES ( Fecha[FullDate] ), Fecha[FullDate] <= UltimaVenta ) )\n"
     "        )\n"
     "    )", MONEDA,
     "Año anterior cortado en la última venta registrada en el modelo, para comparar años incompletos "
     "(1998 tiene pedidos hasta el 6 de mayo). Se calcula dentro de un año; en el total general queda en blanco."),
    ("Crecimiento Comparable %",
     "IF (\n"
     "    HASONEVALUE ( Fecha[CalendarYear] ),\n"
     "    DIVIDE ( [Ventas Netas] - [Ventas Netas Año Anterior Comparable], [Ventas Netas Año Anterior Comparable] )\n"
     ")",
     PORCENTAJE, "Crecimiento contra el mismo tramo de fechas del año anterior (en blanco en el total general)."),
    ("Ventas Netas por Fecha de Envío",
     "CALCULATE ( [Ventas Netas], USERELATIONSHIP ( Ventas[ShippedDateKey], Fecha[DateKey] ) )", MONEDA,
     "Ventas netas asignadas a la fecha de envío (relación inactiva)."),
    ("Órdenes Enviadas Tarde",
     "CALCULATE (\n"
     "    [Órdenes],\n"
     "    KEEPFILTERS (\n"
     "        FILTER (\n"
     "            ALL ( Ventas[ShippedDateKey], Ventas[ShippedDate], Ventas[RequiredDate] ),\n"
     "            Ventas[ShippedDateKey] <> 0 && Ventas[ShippedDate] > Ventas[RequiredDate]\n"
     "        )\n"
     "    )\n"
     ")",
     ENTERO, "Pedidos enviados después de la fecha requerida."),
    ("Órdenes Sin Enviar", "CALCULATE ( [Órdenes], Ventas[ShippedDateKey] = 0 )", ENTERO,
     "Pedidos sin fecha de envío."),
]

JERARQUIAS = {
    "Fecha": [("Calendario", ["CalendarYear", "CalendarSemester", "CalendarQuarter", "MonthName", "FullDate"])],
    "Producto": [("Categoría - Producto", ["CategoryName", "ProductName"])],
    "Cliente": [("Geografía", ["Country", "City", "CompanyName"])],
    "Empleado": [("Región - Empleado", ["SalesRegion", "FullName"])],
}

ORDENAR_POR = {("Fecha", "MonthName"): "MonthNumberOfYear", ("Fecha", "DayNameOfWeek"): "DayNumberOfWeek"}

RELACIONES = [  # (columna de Ventas, tabla, columna, activa)
    ("CustomerSK", "Cliente", "CustomerSK", True),
    ("EmployeeSK", "Empleado", "EmployeeSK", True),
    ("ProductSK", "Producto", "ProductSK", True),
    ("ShipperSK", "Transportista", "ShipperSK", True),
    ("OrderDateKey", "Fecha", "DateKey", True),
    ("RequiredDateKey", "Fecha", "DateKey", False),
    ("ShippedDateKey", "Fecha", "DateKey", False),
]


def guid(*partes: str) -> str:
    return str(uuid.uuid5(NS, "/".join(partes)))


def tabla(nombre: str) -> dict:
    origen, columnas = TABLAS[nombre]
    cols = []
    for col, tipo_sql, oculta in columnas:
        c = {"name": col, "dataType": TIPOS[tipo_sql], "sourceColumn": col}
        if oculta:
            c["isHidden"] = True
        fijado = tipo_sql in ("int", "smallint", "tinyint") and not oculta
        if fijado:
            c["summarizeBy"] = "none"
        if tipo_sql == "date":
            c["formatString"] = "dd/mm/yyyy"
        if (nombre, col) in ORDENAR_POR:
            c["sortByColumn"] = ORDENAR_POR[(nombre, col)]
        if nombre == "Fecha" and col == "FullDate":
            c["isKey"] = True
        c["annotations"] = [{"name": "SummarizationSetBy", "value": "User" if fijado else "Automatic"}]
        cols.append(c)
    t = {
        "name": nombre,
        "description": DESCRIPCIONES[nombre],
        "columns": cols,
        "partitions": [{
            "name": f"Partition_{origen}",
            "dataView": "full",
            "source": {"type": "m", "expression": [
                "let",
                f"    Source = #\"{ORIGEN}\",",
                f"    dbo_{origen} = Source{{[Schema=\"dbo\",Item=\"{origen}\"]}}[Data]",
                "in",
                f"    dbo_{origen}",
            ]},
        }],
    }
    if nombre == "Fecha":
        t["dataCategory"] = "Time"
    if nombre == "Ventas":
        t["measures"] = [{"name": n, "expression": e, "formatString": f, "description": d}
                         for n, e, f, d in MEDIDAS]
    if nombre in JERARQUIAS:
        t["hierarchies"] = [{"name": h, "levels": [{"name": c, "ordinal": i, "column": c}
                                                   for i, c in enumerate(niveles)]}
                            for h, niveles in JERARQUIAS[nombre]]
    t["annotations"] = [{"name": "_TM_ExtProp_DbTableName", "value": origen},
                        {"name": "_TM_ExtProp_DbSchemaName", "value": "dbo"}]
    return t


def modelo() -> dict:
    return {
        "name": "SemanticModel",
        "id": "SemanticModel",
        "compatibilityLevel": 1600,
        "model": {
            "culture": "es-ES",
            "dataSources": [{
                "type": "structured",
                "name": ORIGEN,
                "connectionDetails": {"protocol": "tds",
                                      "address": {"server": "localhost", "database": "NorthWindDW"},
                                      "authentication": None, "query": None},
                "credential": {"AuthenticationKind": "ServiceAccount", "kind": "SQL",
                               "path": "localhost;NorthWindDW", "EncryptConnection": False},
            }],
            "tables": [tabla(n) for n in ("Cliente", "Empleado", "Producto", "Transportista", "Fecha", "Ventas")],
            "relationships": [{"name": guid("rel", c), "fromTable": "Ventas", "fromColumn": c,
                               "toTable": t, "toColumn": tc, **({} if activa else {"isActive": False})}
                              for c, t, tc, activa in RELACIONES],
            "annotations": [{"name": "ClientCompatibilityLevel", "value": "700"}],
        },
    }


def main() -> None:
    destino = Path(__file__).resolve().parent.parent / "NorthWind.bim"
    texto = json.dumps(modelo(), ensure_ascii=False, indent=2) + "\n"
    destino.write_text(texto, encoding="utf-8")
    m = modelo()["model"]
    sys.stdout.reconfigure(encoding="utf-8")
    print(f"{destino.name}: {len(m['tables'])} tablas, {len(MEDIDAS)} medidas, "
          f"{sum(len(v) for v in JERARQUIAS.values())} jerarquías, {len(m['relationships'])} relaciones")


if __name__ == "__main__":
    main()
