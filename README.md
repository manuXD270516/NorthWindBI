# NorthWindBI — Almacén de datos de NorthWind

Data Management and Business Intelligence (MIAV1E704), UAGRM School of Engineering.

- **Tarea 1.2 (modelo entidad-relación):** proyecto `NorthWindOLTP`.
- **Tarea 2.2 (diseño e implementación del almacén de datos):** proyecto `NorthWindDW`.

La solución sigue la estructura del proyecto de clase `BikeStoresBI` (`mclaure/Data-Management-BI`):

- un proyecto SQL Server para la base transaccional y otro para el almacén;
- esquema `staging`;
- dimensiones con clave sustituta y `DimDate` con clave `yyyymmdd`;
- `PackageConfig` para la carga incremental por *rowversion*;
- procedimientos `DW_Merge*`.

La base de origen es `NorthWind.bak`, adjunta a la Tarea 1.2.

## Estructura

```
NorthWindBI.sln
NorthWindOLTP/            Proyecto SQL Server: esquema de NorthWind (sin datos)
  Schema/Tables/            13 tablas con PK, FK, CHECK, DEFAULT e índices
  Schema/Views/             16 vistas clásicas de NorthWind
  Schema/Programmability/   procedimientos, incluidos Get*ChangesByRowVersion para el ETL
NorthWindDW/              Proyecto SQL Server: almacén de datos (modelo estrella)
  Schema/Security/          esquema staging
  Schema/Tables/dbo/        DimDate, DimCustomer, DimEmployee, DimProduct, DimShipper, FactOrders, PackageConfig
  Schema/Tables/staging/    tablas de paso para las actualizaciones
  Schema/Programmability/   DW_Merge*, GetLastPackageRowVersion, UpdateLastPackageRowVersion
  Scripts/                  post-deploy: PackageConfig, calendario y fila "sin fecha"
deploy/                   despliegue con sqlcmd (sin Visual Studio) y script de prueba completo
tests/                    copia de datos, carga inicial de prueba y prueba de humo
```

## Modelo del almacén

Grano del hecho: **una fila por línea de pedido** (`OrderID`, `ProductID`), con 2.155 filas.

```mermaid
erDiagram
    FactOrders }o--|| DimCustomer : CustomerSK
    FactOrders }o--|| DimEmployee : EmployeeSK
    FactOrders }o--|| DimProduct  : ProductSK
    FactOrders }o--|| DimShipper  : ShipperSK
    FactOrders }o--|| DimDate     : "OrderDateKey / RequiredDateKey / ShippedDateKey"
    FactOrders {
        int OrderID PK
        int ProductID PK
        int Quantity
        decimal UnitPrice
        decimal Discount
        decimal GrossAmount "calculada"
        decimal DiscountAmount "calculada"
        decimal NetAmount "calculada"
        decimal FreightAllocated
    }
    DimCustomer { int CustomerSK PK
                  nchar CustomerID "clave de negocio"
                  nvarchar CompanyName
                  nvarchar City
                  nvarchar Country }
    DimEmployee { int EmployeeSK PK
                  int EmployeeID
                  nvarchar FullName
                  nvarchar Title
                  nvarchar ReportsToName
                  nvarchar SalesRegion }
    DimProduct  { int ProductSK PK
                  int ProductID
                  nvarchar ProductName
                  nvarchar CategoryName
                  nvarchar SupplierName
                  nvarchar SupplierCountry }
    DimShipper  { int ShipperSK PK
                  int ShipperID
                  nvarchar CompanyName }
    DimDate     { int DateKey PK "yyyymmdd; 0 = sin fecha"
                  date FullDate
                  nvarchar DayNameOfWeek
                  nvarchar MonthName
                  tinyint CalendarQuarter
                  smallint CalendarYear }
```

### Del modelo entidad-relación al modelo estrella

| Origen (OLTP, normalizado) | Destino (DW, desnormalizado) |
|---|---|
| `Orders` + `OrderDetails` | `FactOrders`: una fila por línea, con las medidas y las tres fechas del pedido |
| `Customers` | `DimCustomer` |
| `Employees` (+ jefe por `ReportsTo`) + `EmployeeTerritories` → `Territories` → `Region` | `DimEmployee` con `ReportsToName` y `SalesRegion`. Cada empleado atiende una sola región. |
| `Products` + `Categories` + `Suppliers` | `DimProduct` con `CategoryName`, `SupplierName` y `SupplierCountry` (estrella, no copo de nieve) |
| `Shippers` (`Orders.ShipVia`) | `DimShipper` |
| Fechas de `Orders` | `DimDate`, del 1996-01-01 al 2030-12-31 para cubrir también pedidos nuevos, más la fila `0` para los 21 pedidos no enviados |

### Decisiones

- **Claves sustitutas** `IDENTITY` (`*SK`) en todas las dimensiones. La clave de negocio queda como `UNIQUE`, para que el ETL la pueda buscar.
- **Dimensiones tipo 1:** el procedimiento `DW_Merge*` sobrescribe con lo que llega a `staging`, como en el demo de clase. No se guarda historia.
- **Medidas** en columnas calculadas persistidas: `GrossAmount = Quantity × UnitPrice`, `DiscountAmount` y `NetAmount`. Así todas las cargas usan la misma fórmula.
- **Flete:** `Orders.Freight` es un dato del pedido y no de la línea. Se reparte entre las líneas según su importe bruto, y la última línea absorbe el redondeo, de modo que la suma por pedido es exactamente el flete original.
- **Carga incremental:** `PackageConfig` guarda la última *rowversion* leída de cada tabla de origen. Los procedimientos `Get*ChangesByRowVersion` del OLTP devuelven lo que cambió entre dos versiones. Si cambia una línea, el procedimiento de pedidos devuelve el pedido completo, así el reparto del flete se recalcula entero. `GetDatabaseRowVersion` usa `MIN_ACTIVE_ROWVERSION()`, que no lee cambios sin confirmar.
- **Miembros "Desconocido" (SK = −1)** en cada dimensión. Si el origen trae un cliente, empleado, producto o transportista nulo o inexistente, la línea se carga con −1 en lugar de perderse. Las fechas nulas van a `DateKey = 0`.

### Limitaciones conocidas

- `UnitPrice` y `Discount` **no son aditivos**: hay que promediarlos o ponderarlos, nunca sumarlos. Las medidas aditivas son `Quantity`, `GrossAmount`, `DiscountAmount`, `NetAmount` y `FreightAllocated`.
- `OrderDate`, `RequiredDate` y `ShippedDate` repiten en el hecho la fecha de sus claves, como en el demo de clase, para consultar sin unir con `DimDate`.
- `WeekNumberOfYear` es la semana ISO y no tiene columna de año ISO. En los bordes del año, por ejemplo el 1 de enero, puede ser la semana 52 o 53 del año anterior.
- Las bajas en el origen, como una línea de pedido eliminada, no se propagan: *rowversion* solo detecta altas y modificaciones.
- Las dimensiones son tipo 1, sin historia.

## Cambios respecto del `.bak` del docente

El esquema de `NorthWindOLTP` se generó desde el catálogo de la base restaurada (`NorthWind.bak`), con tres cambios:

1. **Nombre de la tabla de detalle.** La base renombró `Order Details` a `OrderDetails`, pero 3 procedimientos y 4 vistas heredados seguían usando el nombre viejo y fallaban (`Invalid object name 'Order Details'`). Se actualizaron las referencias.
2. **Join de clientes.** `GetCustomerChangesByRowVersion` unía `CustomerDemographics` consigo misma (`g.CustomerTypeID = g.CustomerTypeID`). Se corrigió a `d.CustomerTypeID`.
3. **Procedimientos nuevos y ajustados.**
   - Se agregaron `GetOrdersChangesByRowVersion` y `GetShipperChangesByRowVersion`.
   - `GetProductChangesByRowVersion` devuelve además el país del proveedor.
   - `GetEmployeeChangesByRowVersion` usa `LEFT JOIN` con territorios, para no perder empleados sin territorio.
   - Las columnas `rowversion` quedan `NOT NULL`, como en BikeStores.

## Cómo compilar y desplegar

Requisitos:
- SQL Server 2019 o posterior (sirven LocalDB o Express);
- `sqlcmd`;
- para compilar los `.dacpac`, el SDK de .NET 8 o posterior.

```powershell
# Compilar los proyectos (genera bin/Debug/*.dacpac)
dotnet build NorthWindBI.sln

# Restaurar NorthWind.bak como base "NorthWind". El .bak lo entrega el docente como adjunto de la Tarea 1.2
# y no se incluye aquí; su SHA-256 es dd517483d993a963760c9e7f5c05279495f0447ac42b90723582071a3d505cb3.
# Luego:
.\deploy\desplegar_y_probar.ps1 -Servidor "(localdb)\MSSQLLocalDB" -Origen NorthWind
```

El script hace todo el recorrido:
1. crea `NorthWindOLTP` y `NorthWindDW` con la intercalación `Modern_Spanish_CI_AS`, la misma de NorthWind;
2. despliega los dos esquemas con `deploy/deploy_oltp.sql` y `deploy/deploy_dw.sql`, que incluyen con `:r` los mismos archivos del proyecto;
3. copia los datos de NorthWind;
4. carga el DW;
5. corre la prueba de humo.

Los proyectos son de estilo SDK (`Microsoft.Build.Sql` 2.4.0) y compilan con `dotnet build`. No usan el formato SSDT clásico del demo. Se abren en VS Code con la extensión *SQL Database Projects* y en las versiones de Visual Studio que soportan proyectos SQL de estilo SDK. No se probó en Visual Studio con SSDT clásico. Se publican desde esas herramientas, con `SqlPackage /Action:Publish` o con los scripts de `deploy/`. Si se ejecutan a mano con `sqlcmd`, hay que pasar `-f 65001` porque los archivos están en UTF-8.

La prueba T7 confirma un cambio en `Customers` y lo revierte; la T8 hace lo mismo en `Orders` y `OrderDetails`. Las dos suben la *rowversion* de esas filas, así que la próxima carga incremental las vuelve a leer y aplica los mismos valores, lo cual es inofensivo.

> `tests/02_carga_inicial_dw.sql` es una carga de **prueba** en T-SQL que reproduce los pasos del ETL: el rango de *rowversion*, la búsqueda de claves sustitutas y la inserción. El paquete ETL con SSIS corresponde a la Tarea 3.2.

## Verificación

Resultado de `deploy/desplegar_y_probar.ps1` (SQL Server 2025 LocalDB):

```
T1 OK  esquema OLTP = .bak (13 tablas; tipos, largos, nulabilidad e intercalación iguales; rowversion NOT NULL)
T2 OK  FactOrders = 2155 líneas = OrderDetails
T3 OK  ventas netas = 1265793.0395 (vista Order Subtotals de NorthWind: 1265793.0600)
T3 OK  flete repartido = 64942.6900 (origen 64942.6900)
T4 OK  0 filas huérfanas; 7 FK confiables
T5 OK  77 productos con categoría, proveedor y país; 9 empleados con región y jefe (salvo el director); miembros -1 presentes
T6 OK  12784 días (1996-2030) + fila 0; 21 pedidos sin envío apuntan a DateKey 0
T7 OK  cambio de ALFKI detectado por rowversion y aplicado con DW_MergeDimCustomer (revertido)
T8 OK  envío y cantidad del pedido 10248 aplicados con DW_MergeFactOrders; flete del pedido sigue cuadrando (revertido)
SMOKE TEST OK
```

La diferencia de 0,02 con la vista `Order Subtotals` se explica porque esa vista redondea cada línea a centavos.

Las dimensiones cargadas tienen:

```
DimCustomer 91 + 1 desconocido
DimEmployee 9 + 1
DimProduct  77 + 1
DimShipper  3 + 1
DimDate     12.784 días + fila 0
FactOrders  2.155 líneas
```

## Uso de IA

El diseño y los scripts se prepararon con la asistencia de Claude (Anthropic). El estudiante los revisó y aprobó.
