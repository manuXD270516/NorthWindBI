# NorthWindBI — Almacén de datos de NorthWind

Data Management and Business Intelligence (MIAV1E704), UAGRM School of Engineering.

- **Tarea 1.2 (modelo entidad-relación):** proyecto `NorthWindOLTP`.
- **Tarea 2.2 (diseño e implementación del almacén de datos):** proyecto `NorthWindDW`.
- **Tarea 3.2 (paquete ETL):** proyecto SSIS `NorthWindETL` (ver [Paquete ETL con SSIS](#paquete-etl-con-ssis-tarea-32)).
- **Tarea 4.2 (cubo OLAP):** proyecto de Analysis Services tabular `NorthWindOLAP` (ver [Modelo tabular de Analysis Services](#modelo-tabular-de-analysis-services-tarea-42)).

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
NorthWindETL/             Proyecto SSIS: DimCustomer, DimEmployee, DimProduct, DimShipper, FactOrders y Master (.dtsx)
  generador/                generador de los paquetes con la API de SSIS
NorthWindOLAP/            Proyecto de Analysis Services tabular: NorthWindOLAP.smproj y NorthWind.bim
  generador/                generador del modelo (generar_bim.py)
deploy/                   despliegue con sqlcmd (sin Visual Studio), ejecución del ETL (ejecutar_etl.ps1) y despliegue del modelo tabular (desplegar_olap.ps1)
tests/                    copia de datos, carga de prueba en T-SQL, prueba de humo, prueba incremental del ETL y prueba del modelo tabular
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

> `tests/02_carga_inicial_dw.sql` es una carga de **prueba** en T-SQL que reproduce los pasos del ETL: el rango de *rowversion*, la búsqueda de claves sustitutas y la inserción. El paquete ETL con SSIS de la Tarea 3.2 está en `NorthWindETL/` y su prueba en la sección siguiente.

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

## Paquete ETL con SSIS (Tarea 3.2)

`NorthWindETL/` es un proyecto de SQL Server Integration Services (modelo de implementación de proyecto, destino SQL Server 2025) con el mismo patrón que `BikeStoresETL` de la clase: un paquete por dimensión, uno para el hecho y un `Master` que los ejecuta en orden (`DimCustomer`, `DimEmployee`, `DimProduct`, `DimShipper` y por último `FactOrders`).

### Flujo de cada paquete

```
Get Database Last Change      EXEC GetDatabaseRowVersion (OLTP)                  -> User::DBTSValue
Get Last <Tabla> Change       EXEC GetLastPackageRowVersion '<Tabla>' (DW)       -> User::LastRowValue
Initialize staging table      TRUNCATE TABLE staging.<tabla>
Sync <Tabla> Data             Data Flow (abajo)
Merge changes                 EXEC DW_Merge<Dim|Fact>
Update LastRowVersion         EXEC UpdateLastPackageRowVersion '<Tabla>', User::DBTSValue
```

Data Flow de una dimensión:

```
OLE DB Source: EXEC Get<Tabla>ChangesByRowVersion ?, ?   (LastRowValue, DBTSValue)
  -> Lookup Dim<Tabla> por clave de negocio (caché completa)
       sin coincidencia -> OLE DB Destination dbo.Dim<Tabla>      (altas)
       con coincidencia -> OLE DB Destination staging.<tabla>     (cambios; los aplica DW_Merge*, tipo 1)
```

Particularidades:
- **DimEmployee.** El procedimiento devuelve una fila por territorio. Un *Sort* elimina duplicados por `EmployeeID`, un *Lookup* al OLTP trae el nombre del jefe y una *Derived Column* arma `FullName` y `SalesRegion`.
- **DimProduct.** El procedimiento devuelve el proveedor como `CompanyName`, que se mapea a `SupplierName`, y `UnitPrice` a `ListPrice`.
- **FactOrders.** Cuatro *Lookup* resuelven las claves sustitutas. Si falta alguna, una *Derived Column* asigna -1 (miembro "Desconocido"), así no se pierde la línea. Después, un *Lookup* a `FactOrders` por (`OrderID`, `ProductID`) separa las líneas nuevas, que van a `FactOrders`, de las modificadas, que van a `staging.orders` y se aplican con `DW_MergeFactOrders`.

Conexiones: `Source.NorthWindOLTP` y `Destination.NorthWindDW` (OLE DB, `MSOLEDBSQL19`, `localhost`, seguridad integrada), definidas en cada paquete como en el ejemplo de clase. Si la instancia tiene otro nombre, se cambian en cada paquete o se regeneran los paquetes con `generar.ps1 -Servidor <instancia>`.

`Master.dtsx` se agregó para correr todo en orden: BikeStoresETL no lo tiene. Usa *Execute Package* con referencia al proyecto, así que solo se ejecuta dentro del proyecto (en Visual Studio o con `dtexec /Project`). Por eso, en la salida del generador, que valida cada paquete por separado, figura con "validación Failure" ("There is no project to reference").

### Cómo se generaron los paquetes

Los `.dtsx` se generaron con la API de SSIS (`NorthWindETL/generador/GenerarPaquetes.cs`), que lee las columnas de las bases y valida cada paquete antes de guardarlo. Son paquetes SSIS comunes: se abren y se editan en Visual Studio. Por la generación automática, la ubicación de las cajas puede verse amontonada; se acomodan con *Format > Auto Layout > Diagram*. Para regenerarlos:

```powershell
powershell.exe -ExecutionPolicy Bypass -File NorthWindETL\generador\generar.ps1 -Servidor localhost
```

### Cómo ejecutarlo

Requisitos:
- SQL Server 2025 (Developer o Standard) con Integration Services, en la instancia por defecto (`localhost`). SSIS no está disponible en LocalDB ni en Express. Los scripts usan las rutas de la versión 170 (`DTExec.exe`, `SQLCMD.EXE`).
- Para abrir y editar el proyecto: Visual Studio con la extensión *SQL Server Integration Services Projects*.
- `NorthWind.bak` de la Tarea 1.2 copiado en `C:\Users\Public\NorthWindBI\NorthWind.bak` (o una base NorthWind en LocalDB, de la que el script toma un respaldo).

Los comandos se corren desde la carpeta `NorthWindBI`.

```powershell
# 1. Bases: NorthWind restaurada, NorthWindOLTP con datos y NorthWindDW vacío (lo carga el ETL).
#    Restaura NorthWind desde C:\Users\Public\NorthWindBI\NorthWind.bak (si no está, lo respalda desde LocalDB).
.\deploy\preparar_para_etl.ps1 -Servidor localhost
# 2. Proyecto compilado: NorthWindETL\bin\Development\NorthWindETL.ispac (viene en el repo; Build en Visual Studio o el generador lo actualizan).
# 3. Carga completa con dtexec:
.\deploy\ejecutar_etl.ps1 -Servidor localhost
# 4. Prueba de la carga incremental (aplica cambios de prueba en NorthWindOLTP):
.\tests\04_prueba_incremental.ps1 -Servidor localhost
```

Desde Visual Studio: abrir `NorthWindBI.sln`, clic derecho en `Master.dtsx` y *Execute Package*.

### Verificación del ETL

Carga inicial con `dtexec` sobre el DW vacío (SQL Server 2025 Developer, 2026-12-08), seguida de la prueba de humo (`tests/03_smoke_test.sql`) sobre lo que cargó SSIS:

```
DTExec: The package execution returned DTSER_SUCCESS (0).
DimCustomer 91 | DimEmployee 9 | DimProduct 77 | DimShipper 3 | FactOrders 2155
T2 OK  FactOrders = 2155 líneas = OrderDetails
T3 OK  ventas netas = 1265793.0395 (vista Order Subtotals de NorthWind: 1265793.0600)
T3 OK  flete repartido = 64942.6900 (origen 64942.6900)
T4 OK  0 filas huérfanas; 7 FK confiables
T5 OK  77 productos con categoría, proveedor y país; 9 empleados con región y jefe (salvo el director); miembros -1 presentes
SMOKE TEST OK
```

Carga incremental (`tests/04_prueba_incremental.ps1`). La prueba deja los cambios de prueba en las bases; para volver al estado original, se corren de nuevo `deploy\preparar_para_etl.ps1` y `deploy\ejecutar_etl.ps1`:

```
OK  sin cambios: 91 clientes, 2155 líneas, neto 1265793.0395 (igual que antes)
OK  staging vacío: no hubo filas modificadas
OK  cliente nuevo ZPRUE agregado una sola vez a DimCustomer aunque el origen lo devuelve 2 veces (92)
OK  ALFKI actualizado por staging.customer + DW_MergeDimCustomer (tipo 1)
OK  pedido 11078: 2 líneas nuevas en FactOrders (2157)
OK  las líneas nuevas apuntan al cliente nuevo (el paquete de la dimensión corre antes que el del hecho)
OK  línea 10248/11 actualizada por staging.orders + DW_MergeFactOrders (cantidad 13, envío 1996-07-17)
OK  ventas netas del DW = OLTP después de los cambios (1266072.5395)
OK  flete del pedido nuevo repartido entre sus líneas: 30.0000
PRUEBA INCREMENTAL OK
```

Limitaciones (como en el patrón de clase, salvo donde se indica):
- Las bajas en el origen no se propagan, y las dimensiones son de tipo 1, sin historia.
- Cada paquete toma su propio corte de *rowversion*. Si mientras corre el ETL se crean un cliente y su pedido después de que terminó `DimCustomer`, la línea entra con `CustomerSK = -1` y no se corrige hasta que el pedido vuelva a cambiar. Para evitarlo, `Master` debería tomar un único corte y pasarlo a los paquetes hijos.
- El Lookup de SSIS distingue mayúsculas y minúsculas, aunque la intercalación de SQL Server no lo hace. Una clave escrita distinto en el pedido y en la dimensión cae en el miembro -1.
- `GetProductChangesByRowVersion` usa `INNER JOIN` con categorías y proveedores, así que un producto sin alguno de los dos no llega a la dimensión. `DimDate` cubre de 1996 a 2030.
- `DimCustomer` deja una fila por cliente con un *Sort*, porque el procedimiento puede repetirlo si tiene varios perfiles demográficos. Hoy `CustomerCustomerDemo` está vacía.

## Modelo tabular de Analysis Services (Tarea 4.2)

Proyecto `NorthWindOLAP` (`NorthWindOLAP.smproj` + `NorthWind.bim`) sobre el almacén `NorthWindDW`, con el patrón de `BikeStoresOLAP` de la clase: nivel de compatibilidad 1600 (SQL Server 2022 y posteriores), origen estructurado con Power Query (`SQL/localhost;NorthWindDW`), una partición por tabla y modo en memoria (VertiPaq).

### Modelo

```
                    Cliente (92)        Empleado (10)
                         \                 /
   Transportista (4) -- Ventas (2155) -- Producto (78)
                           |  OrderDateKey (activa)
                           |  RequiredDateKey, ShippedDateKey (inactivas)
                        Fecha (12785, tabla de fechas)
```

| Tabla | Origen | Contenido |
|---|---|---|
| `Ventas` | `FactOrders` | Una fila por pedido y producto; importes y fechas de pedido, requerida y envío |
| `Cliente` | `DimCustomer` | Clientes con geografía; `CustomerSK = -1` es el miembro desconocido, con país y región en NULL (hoy ninguna línea de venta lo usa) |
| `Empleado` | `DimEmployee` | Vendedores con jefe y región de ventas |
| `Producto` | `DimProduct` | Productos con categoría y proveedor |
| `Transportista` | `DimShipper` | Empresas de envío |
| `Fecha` | `DimDate` | Calendario 1996–2030 marcado como tabla de fechas; `DateKey = 0` es "Sin fecha" (pedidos sin enviar) |

Las relaciones son de muchos a uno desde `Ventas` por clave sustituta. `Fecha` se relaciona tres veces con `Ventas`: por fecha de pedido (activa) y por fechas requerida y de envío (inactivas, que se usan con `USERELATIONSHIP`). En `Ventas` están ocultas las claves sustitutas, las claves y columnas de fecha (las fechas se filtran desde `Fecha`) y las columnas numéricas, que se analizan con las medidas. `OrderID` queda visible para bajar al detalle de un pedido. Los miembros -1 de las dimensiones tienen los atributos geográficos y la región en NULL, así que en un corte por país o región aparecerían como "(en blanco)"; con la carga actual ninguna línea apunta a ellos.

Jerarquías:
- `Fecha` › Calendario: Año › Semestre › Trimestre › Mes › Fecha (el mes se ordena por número).
- `Producto` › Categoría - Producto.
- `Cliente` › Geografía: País › Ciudad › Cliente.
- `Empleado` › Región - Empleado.

Medidas (tabla `Ventas`):

| Medida | DAX |
|---|---|
| Ventas Brutas, Descuento, Ventas Netas, Flete, Cantidad | `SUM` de `GrossAmount`, `DiscountAmount`, `NetAmount`, `FreightAllocated`, `Quantity` |
| Órdenes / Líneas | `DISTINCTCOUNT ( Ventas[OrderID] )` / `COUNTROWS ( Ventas )` |
| Ticket Promedio, % Descuento | `DIVIDE ( [Ventas Netas], [Órdenes] )`, `DIVIDE ( [Descuento], [Ventas Brutas] )` |
| Ventas Netas YTD | `TOTALYTD ( [Ventas Netas], Fecha[FullDate] )` |
| Ventas Netas Año Anterior, Crecimiento Interanual % | `SAMEPERIODLASTYEAR` sobre el período completo |
| Ventas Netas Año Anterior Comparable, Crecimiento Comparable % | Año anterior cortado en la última fecha con ventas del período |
| Ventas Netas por Fecha de Envío | `USERELATIONSHIP ( Ventas[ShippedDateKey], Fecha[DateKey] )` |
| Órdenes Enviadas Tarde, Órdenes Sin Enviar | Pedidos con envío posterior a la fecha requerida / con `ShippedDateKey = 0` |

La comparación "comparable" existe porque 1998 solo tiene pedidos hasta el 6 de mayo: contra todo 1997, el crecimiento de 1998 da −28,6 %; contra el 1/1 al 6/5 de 1997 da +119,4 %. La fecha de corte es la última venta de todo el modelo (`REMOVEFILTERS`), no la del filtro actual, así que el comparable de un producto o un mes no depende de cuándo se vendió ese producto. Las medidas comparables solo devuelven valor con un único año en contexto; en el total general de varios años quedan en blanco.

YTD y Año Anterior quedan en blanco en las fechas posteriores a la última venta (para que el YTD no se repita hasta fin de año) y en la fila "Sin fecha" (año 0).

### Cómo se generó el modelo

`NorthWind.bim` lo escribe `NorthWindOLAP/generador/generar_bim.py` (solo biblioteca estándar de Python; la salida es determinista). El script define tablas, columnas, relaciones, jerarquías y medidas, así que un cambio en el modelo se hace ahí y se vuelve a generar. El `.smproj` es el del patrón de clase y abre el modelo en Visual Studio con la extensión *Microsoft Analysis Services Projects 2022+* 4.0.0. Las notas de esa versión en el Visual Studio Marketplace declaran soporte para Visual Studio 2026, y el manifiesto del `.vsix` admite las versiones 17.0 a 18.x de Visual Studio.

### Cómo desplegarlo

Requiere la instancia tabular de Analysis Services (`MSSQLServerOLAPService`) y NorthWindDW cargado por el ETL. Desde la carpeta `NorthWindBI`:

```powershell
# 1. (opcional) Regenerar el modelo
python NorthWindOLAP\generador\generar_bim.py
# 2. Dar lectura en NorthWindDW a la cuenta de servicio de SSAS, desplegar el .bim con TOM (TMSL createOrReplace) y procesarlo
.\deploy\desplegar_olap.ps1
# 3. Conciliar el modelo con el almacén (consultas DAX por el proveedor MSOLAP contra SQL)
.\tests\05_prueba_olap.ps1
```

`desplegar_olap.ps1` usa `Microsoft.AnalysisServices.Tabular.dll`, que instala SQL Server con Integration Services, y no guarda credenciales: el procesamiento corre con la cuenta de servicio de SSAS (`NT Service\MSSQLServerOLAPService`), que recibe `db_datareader` en NorthWindDW. Ese paso crea el login y el usuario si no existen, así que quien corre el script necesita permisos para administrar logins en SQL Server (por ejemplo `sysadmin`) y ser administrador de Analysis Services. Desde Visual Studio: abrir `NorthWindBI.sln`, clic derecho en `NorthWindOLAP` y *Deploy* (con SQL Server 2025 *Standard Developer* no funciona: ver Limitaciones). El modelo se consulta desde Excel (Datos › Obtener datos › Desde Analysis Services, servidor `localhost`, base `NorthWindOLAP`), Power BI o SSMS.

### Verificación del modelo

Despliegue y procesamiento en SQL Server 2025 Developer (Analysis Services 17.0, modo tabular), 2026-12-08:

```
Base NorthWindOLAP, compatibilidad 1600
   Cliente        partición Ready  medidas= 0 jerarquías=1
   ...
   Ventas         partición Ready  medidas=17 jerarquías=0
```

`tests/05_prueba_olap.ps1` (consultas DAX contra SQL sobre NorthWindDW):

```
OK    Cliente: 92 filas (DW: 92)  ... Ventas: 2155 filas (DW: 2155)
OK    Órdenes = 830 | Ventas Brutas = 1,354,458.5900 | Descuento = 88,665.5505
OK    Ventas Netas = 1,265,793.0395 | Flete = 64,942.6900 | Cantidad = 51,317
OK    Ventas netas por año de pedido, por categoría, por país, por región de ventas; órdenes por transportista
OK    Ventas Netas YTD al 30/06/1997 = 281,465.9700 (SQL: 281,465.9700)
OK    Ventas Netas Año Anterior para 1998 = 617,085.2035 (ventas 1997)
OK    Año Anterior Comparable para 1998 = 200,823.8375 (SQL 01/01/1997 a 06/05/1997: 200,823.8375)
OK    Crecimiento Comparable 1998 = 119.41%
OK    Año Anterior Comparable de enero de 1998 = 61,258.0700 (todo enero de 1997: 61,258.0700)
OK    Comparable aditivo: suma por producto 200,823.8375 = total 200,823.8375
OK    Comparable en blanco en el total general (varios años)
OK    YTD 440,623.8660 al 06/05/1998 (última venta), en blanco al 31/12/1998 y año 0 en blanco
OK    Ventas netas por año de envío (relación inactiva); Órdenes Sin Enviar = 21; Órdenes Enviadas Tarde = 37
PRUEBA OLAP OK: 31 comprobaciones
```

Ejemplo de análisis por año:

| Año | Órdenes | Ventas netas | Ticket promedio | Crecimiento interanual | Crecimiento comparable |
|---|---:|---:|---:|---:|---:|
| 1996 (jul–dic) | 152 | 208.083,97 | 1.368,97 | — | — |
| 1997 | 408 | 617.085,20 | 1.512,46 | +196,6 % | +196,6 % |
| 1998 (ene–may) | 270 | 440.623,87 | 1.631,94 | −28,6 % | +119,4 % |

Limitaciones:
- El modelo se procesa completo; no hay particiones incrementales. Con este volumen tarda segundos.
- Las dimensiones son de tipo 1, como el almacén, así que los cortes usan los atributos actuales.
- La extensión *Analysis Services Projects 2022+* 4.0.0 no se conecta a la instancia de SQL Server 2025 Developer cuando se instala con la edición *Standard Developer*. Su cliente (AMO 17.0.39) responde "The current edition 'StandardDeveloper64' of the target SQL Server Analysis Services instance is not supported by the client". Por eso, al abrir el modelo en Visual Studio hay que elegir **Integrated workspace**, que usa el motor propio de la extensión, y desplegar con `deploy\desplegar_olap.ps1`, que usa el cliente de SQL Server 2025. Con la edición *Enterprise Developer* este problema no debería aparecer, pero no se probó.
- El modelo no tiene roles: solo los administradores del servidor de Analysis Services pueden consultarlo. Para que otros usuarios lo abran desde Excel o Power BI habría que agregar un rol de lectura.
- Las etiquetas de semestre y trimestre son las de `DimDate` (números), sin el año delante; en la jerarquía se leen bien porque cuelgan del año.
- El crecimiento de 1997 se calcula contra 1996, que solo tiene datos desde julio.

## Uso de IA

El diseño, los scripts, el generador de los paquetes SSIS y el generador del modelo tabular se prepararon con la asistencia de Claude (Anthropic). El estudiante los revisó y aprobó.
