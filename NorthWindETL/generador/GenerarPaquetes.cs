// Genera los paquetes SSIS de NorthWindETL con la API administrada de SSIS (SQL Server 2025, ensamblados 17.0).
// Mismo patrón que BikeStoresETL del docente: por paquete,
//   GetDatabaseRowVersion -> GetLastPackageRowVersion -> TRUNCATE staging -> Data Flow -> DW_Merge* -> UpdateLastPackageRowVersion
// y en el Data Flow: OLE DB Source (Get*ChangesByRowVersion ?, ?) -> Lookup por clave de negocio contra la dimensión:
//   sin coincidencia -> dimensión (altas); con coincidencia -> staging (cambios que aplica DW_Merge*).
// Los metadatos de columnas se leen de las bases (ReinitializeMetaData), así que necesita NorthWindOLTP y NorthWindDW desplegadas.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using Microsoft.SqlServer.Dts.Runtime;
using Microsoft.SqlServer.Dts.Pipeline.Wrapper;
using Microsoft.SqlServer.Dts.Tasks.ExecuteSQLTask;
using RuntimeWrapper = Microsoft.SqlServer.Dts.Runtime.Wrapper;

public static class GenerarPaquetes
{
    static Application app = new Application();
    static Dictionary<string, string> clases;
    static string servidor;

    // Columna del destino -> columna del flujo, cuando los nombres difieren.
    class Mapa : Dictionary<string, string> { }

    public static void Ejecutar(string carpeta, string srv)
    {
        servidor = srv;
        clases = new Dictionary<string, string>();
        foreach (PipelineComponentInfo i in app.PipelineComponentInfos) clases[i.Name] = i.CreationName;

        var proyecto = Project.CreateProject(Path.Combine(carpeta, "bin", "Development", "NorthWindETL.ispac"));
        proyecto.Name = "NorthWindETL";
        proyecto.ProtectionLevel = DTSProtectionLevel.DontSaveSensitive;

        var paquetes = new List<Package>
        {
            Dimension("DimCustomer", "Customer", "GetCustomerChangesByRowVersion", "customer", "DW_MergeDimCustomer",
                      "CustomerID", "CustomerSK", null,
                      // el LEFT JOIN con CustomerCustomerDemo devuelve una fila por perfil demográfico
                      new[] { "CompanyName", "ContactName", "ContactTitle", "Address", "City", "Region", "PostalCode", "Country", "Phone" }),
            Empleado(),
            Dimension("DimProduct", "Product", "GetProductChangesByRowVersion", "product", "DW_MergeDimProduct",
                      "ProductID", "ProductSK", new Mapa { { "ListPrice", "UnitPrice" }, { "SupplierName", "CompanyName" } }),
            Dimension("DimShipper", "Shipper", "GetShipperChangesByRowVersion", "shipper", "DW_MergeDimShipper",
                      "ShipperID", "ShipperSK", null),
            Hecho(),
        };
        paquetes.Add(Maestro(paquetes.Select(p => p.Name).ToList()));

        foreach (var p in paquetes)
        {
            Validar(p);
            app.SaveToXml(Path.Combine(carpeta, p.Name + ".dtsx"), p, null);
            proyecto.PackageItems.Add(p, p.Name + ".dtsx");
            proyecto.PackageItems[p.Name + ".dtsx"].EntryPoint = true;
        }
        proyecto.Save();
        proyecto.Dispose();
        Console.WriteLine("Proyecto guardado: " + Path.Combine(carpeta, "bin", "Development", "NorthWindETL.ispac"));
    }

    // Manifiesto del proyecto que la API escribió en el .ispac (se reutiliza en el .dtproj de Visual Studio).
    public static string LeerManifiesto(string ispac)
    {
        using (var z = System.IO.Compression.ZipFile.OpenRead(ispac))
        using (var r = new StreamReader(z.GetEntry("@Project.manifest").Open()))
            return r.ReadToEnd();
    }

    // ---------------------------------------------------------------- paquetes

    static Package Dimension(string nombre, string tabla, string proc, string staging, string merge,
                             string claveNegocio, string claveSustituta, Mapa mapa, string[] unaFilaPorClave = null)
    {
        Package p; ConnectionManager oltp, dw; TaskHost df;
        Esqueleto(nombre, tabla, staging, merge, out p, out oltp, out dw, out df);
        var mp = (MainPipe)df.InnerObject;

        IDTSOutput100 salida = Origen(mp, p, oltp, "Get Row Changes", proc).OutputCollection[0];
        // Si el procedimiento puede repetir la clave de negocio (joins 1:N), Sort deja una fila por clave.
        if (unaFilaPorClave != null)
            salida = SinDuplicados(mp, salida, "One row per " + tabla.ToLower(), claveNegocio, unaFilaPorClave).OutputCollection[0];
        var lk = Lookup(mp, dw, "Lookup " + nombre, salida,
                        "SELECT " + claveSustituta + ", " + claveNegocio + " FROM dbo." + nombre,
                        new[] { claveNegocio }, new[] { claveNegocio }, new[] { claveSustituta }, new[] { claveSustituta }, true);
        Destino(mp, dw, "Add New " + tabla, "[dbo].[" + nombre + "]", Salida(lk, "Lookup No Match Output"), mapa);
        Destino(mp, dw, "Changed " + tabla + " to staging", "[staging].[" + staging + "]", Salida(lk, "Lookup Match Output"), mapa);
        return p;
    }

    // El procedimiento devuelve una fila por territorio: Sort elimina duplicados por empleado, un Lookup al OLTP
    // trae el nombre del jefe y una Derived Column arma FullName y SalesRegion.
    static Package Empleado()
    {
        Package p; ConnectionManager oltp, dw; TaskHost df;
        Esqueleto("DimEmployee", "Employee", "employee", "DW_MergeDimEmployee", out p, out oltp, out dw, out df);
        var mp = (MainPipe)df.InnerObject;

        var origen = Origen(mp, p, oltp, "Get Row Changes", "GetEmployeeChangesByRowVersion");

        var sort = SinDuplicados(mp, origen.OutputCollection[0], "One row per employee", "EmployeeID",
                                 new[] { "LastName", "FirstName", "Title", "TitleOfCourtesy", "BirthDate", "HireDate",
                                         "City", "Country", "ReportsTo", "RegionDescription" });

        var jefe = Lookup(mp, oltp, "Lookup manager name", sort.OutputCollection[0],
                          "SELECT EmployeeID AS ManagerID, CAST(FirstName + N' ' + LastName AS nvarchar(31)) AS ManagerName FROM dbo.Employees",
                          new[] { "ReportsTo" }, new[] { "ManagerID" }, new[] { "ManagerName" }, new[] { "ReportsToName" }, false);

        var der = Derivada(mp, "Build FullName and SalesRegion", Salida(jefe, "Lookup Match Output"), new[]
        {
            new Expr("FullName", "(DT_WSTR,31)(FirstName + \" \" + LastName)", RuntimeWrapper.DataType.DT_WSTR, 31),
            new Expr("SalesRegion", "(DT_WSTR,50)TRIM(RegionDescription)", RuntimeWrapper.DataType.DT_WSTR, 50),
        });

        var lk = Lookup(mp, dw, "Lookup DimEmployee", der.OutputCollection[0],
                        "SELECT EmployeeSK, EmployeeID FROM dbo.DimEmployee",
                        new[] { "EmployeeID" }, new[] { "EmployeeID" }, new[] { "EmployeeSK" }, new[] { "EmployeeSK" }, true);
        var mapa = new Mapa { { "ReportsToID", "ReportsTo" } };
        Destino(mp, dw, "Add New Employee", "[dbo].[DimEmployee]", Salida(lk, "Lookup No Match Output"), mapa);
        Destino(mp, dw, "Changed Employee to staging", "[staging].[employee]", Salida(lk, "Lookup Match Output"), mapa);
        return p;
    }

    // Hecho: Lookups de clave sustituta (sin coincidencia -> -1, miembro "Desconocido") y Lookup a FactOrders por
    // (OrderID, ProductID) para separar altas de cambios.
    static Package Hecho()
    {
        Package p; ConnectionManager oltp, dw; TaskHost df;
        Esqueleto("FactOrders", "Orders", "orders", "DW_MergeFactOrders", out p, out oltp, out dw, out df);
        var mp = (MainPipe)df.InnerObject;

        IDTSOutput100 salida = Origen(mp, p, oltp, "Get Row Changes", "GetOrdersChangesByRowVersion").OutputCollection[0];
        var dims = new[] { new[] { "Customer", "CustomerID" }, new[] { "Employee", "EmployeeID" },
                           new[] { "Product", "ProductID" }, new[] { "Shipper", "ShipperID" } };
        foreach (var d in dims)
        {
            var lk = Lookup(mp, dw, "Lookup " + d[0] + "SK", salida,
                            "SELECT " + d[0] + "SK, " + d[1] + " FROM dbo.Dim" + d[0],
                            new[] { d[1] }, new[] { d[1] }, new[] { d[0] + "SK" }, new[] { d[0] + "SKLookup" }, false);
            salida = Salida(lk, "Lookup Match Output");
        }
        var der = Derivada(mp, "Unknown member for missing keys", salida,
                           dims.Select(d => new Expr(d[0] + "SKFinal", "ISNULL(" + d[0] + "SKLookup) ? -1 : " + d[0] + "SKLookup",
                                                     RuntimeWrapper.DataType.DT_I4, 0)).ToArray());

        var existe = Lookup(mp, dw, "Lookup FactOrders", der.OutputCollection[0],
                            "SELECT OrderID, ProductID FROM dbo.FactOrders",
                            new[] { "OrderID", "ProductID" }, new[] { "OrderID", "ProductID" }, new string[0], new string[0], true);
        var mapa = new Mapa();
        foreach (var d in dims) mapa[d[0] + "SK"] = d[0] + "SKFinal";
        Destino(mp, dw, "Add New Orders", "[dbo].[FactOrders]", Salida(existe, "Lookup No Match Output"), mapa);
        Destino(mp, dw, "Changed Orders to staging", "[staging].[orders]", Salida(existe, "Lookup Match Output"), mapa);
        return p;
    }

    // Ejecuta las dimensiones y después el hecho (Execute Package con referencia al proyecto).
    static Package Maestro(List<string> nombres)
    {
        var p = new Package { Name = "Master", ProtectionLevel = DTSProtectionLevel.DontSaveSensitive };
        p.Description = "Carga completa: dimensiones y luego FactOrders";
        Executable anterior = null;
        foreach (var n in nombres)
        {
            var t = (TaskHost)p.Executables.Add("STOCK:ExecutePackageTask");
            t.Name = "Run " + n;
            t.Properties["UseProjectReference"].SetValue(t, true);
            t.Properties["PackageName"].SetValue(t, n + ".dtsx");
            if (anterior != null) p.PrecedenceConstraints.Add(anterior, t);
            anterior = t;
        }
        return p;
    }

    // ---------------------------------------------------------------- piezas comunes

    static void Esqueleto(string nombre, string tabla, string staging, string merge,
                          out Package p, out ConnectionManager oltp, out ConnectionManager dw, out TaskHost df)
    {
        p = new Package { Name = nombre, ProtectionLevel = DTSProtectionLevel.DontSaveSensitive };
        p.Description = "Carga incremental de " + nombre + " por rowversion (patrón BikeStoresETL)";
        oltp = Conexion(p, "Source.NorthWindOLTP", "NorthWindOLTP");
        dw = Conexion(p, "Destination.NorthWindDW", "NorthWindDW");
        p.Variables.Add("DBTSValue", false, "User", (long)0);
        p.Variables.Add("LastRowValue", false, "User", (long)0);

        var t1 = Sql(p, "Get Database Last Change", oltp, "EXECUTE [dbo].[GetDatabaseRowVersion]", "DBTS", "User::DBTSValue", null);
        var t2 = Sql(p, "Get Last " + tabla + " Change", dw,
                     "EXECUTE [dbo].[GetLastPackageRowVersion] @tableName = '" + tabla + "'", "LastRowVersion", "User::LastRowValue", null);
        var t3 = Sql(p, "Initialize staging table", dw, "TRUNCATE TABLE [staging].[" + staging + "];", null, null, null);
        df = (TaskHost)p.Executables.Add("STOCK:PipelineTask");
        df.Name = "Sync " + tabla + " Data";
        var t5 = Sql(p, "Merge changes", dw, "EXECUTE [dbo].[" + merge + "];", null, null, null);
        var t6 = Sql(p, "Update LastRowVersion", dw,
                     "EXECUTE [dbo].[UpdateLastPackageRowVersion] @tableName = '" + tabla + "', @lastRowVersion = ?", null, null, "User::DBTSValue");
        p.PrecedenceConstraints.Add(t1, t2);
        p.PrecedenceConstraints.Add(t2, t3);
        p.PrecedenceConstraints.Add(t3, df);
        p.PrecedenceConstraints.Add(df, t5);
        p.PrecedenceConstraints.Add(t5, t6);
    }

    static ConnectionManager Conexion(Package p, string nombre, string bd)
    {
        var cm = p.Connections.Add("OLEDB");
        cm.Name = nombre;
        cm.ConnectionString = "Data Source=" + servidor + ";Initial Catalog=" + bd + ";Provider=MSOLEDBSQL19.1;Integrated Security=SSPI;" +
                              "Use Encryption for Data=Optional;Auto Translate=False;Application Name=NorthWindETL;";
        return cm;
    }

    static TaskHost Sql(Package p, string nombre, ConnectionManager cm, string sql, string resultado, string variable, string parametro)
    {
        var th = (TaskHost)p.Executables.Add("STOCK:SQLTask");
        th.Name = nombre;
        var t = (ExecuteSQLTask)th.InnerObject;
        t.Connection = cm.Name;
        t.SqlStatementSource = sql;
        if (resultado != null)
        {
            t.ResultSetType = ResultSetType.ResultSetType_SingleRow;
            var rb = (IDTSResultBinding)t.ResultSetBindings.Add();
            rb.ResultName = resultado;
            rb.DtsVariableName = variable;
        }
        if (parametro != null)
        {
            var pb = (IDTSParameterBinding)t.ParameterBindings.Add();
            pb.ParameterName = "0";
            pb.DtsVariableName = parametro;
            pb.ParameterDirection = ParameterDirections.Input;
            pb.DataType = 20;   // DBTYPE_I8 (bigint)
            pb.ParameterSize = -1;
        }
        return th;
    }

    static IDTSComponentMetaData100 Componente(MainPipe mp, string tipo, string nombre, ConnectionManager cm)
    {
        var c = mp.ComponentMetaDataCollection.New();
        c.ComponentClassID = clases[tipo];
        var inst = c.Instantiate();
        inst.ProvideComponentProperties();
        c.Name = nombre;
        if (cm != null)
        {
            c.RuntimeConnectionCollection[0].ConnectionManager = DtsConvert.GetExtendedInterface(cm);
            c.RuntimeConnectionCollection[0].ConnectionManagerID = cm.ID;
        }
        return c;
    }

    static void Unir(MainPipe mp, IDTSOutput100 de, IDTSInput100 a)
    {
        mp.PathCollection.New().AttachPathAndPropagateNotifications(de, a);
    }

    // Sort con "Remove rows with duplicate sort values": ordena por la clave y conserva una fila por clave
    // con las columnas indicadas (las demás no siguen en el flujo).
    static IDTSComponentMetaData100 SinDuplicados(MainPipe mp, IDTSOutput100 entrada, string nombre, string clave, string[] conservar)
    {
        var sort = Componente(mp, "Sort", nombre, null);
        Unir(mp, entrada, sort.InputCollection[0]);
        var inst = sort.Instantiate();
        inst.SetComponentProperty("EliminateDuplicates", true);
        var vi = sort.InputCollection[0].GetVirtualInput();
        foreach (IDTSVirtualInputColumn100 vc in vi.VirtualInputColumnCollection)
        {
            if (vc.Name != clave && !conservar.Contains(vc.Name)) continue;
            var col = inst.SetUsageType(sort.InputCollection[0].ID, vi, vc.LineageID, DTSUsageType.UT_READONLY);
            inst.SetInputColumnProperty(sort.InputCollection[0].ID, col.ID, "NewSortKeyPosition", vc.Name == clave ? 1 : 0);
        }
        return sort;
    }

    static IDTSComponentMetaData100 Origen(MainPipe mp, Package p, ConnectionManager cm, string nombre, string proc)
    {
        var c = Componente(mp, "OLE DB Source", nombre, cm);
        var inst = c.Instantiate();
        inst.SetComponentProperty("AccessMode", 2);
        inst.SetComponentProperty("SqlCommand", "EXECUTE [dbo].[" + proc + "] ?, ?");
        inst.SetComponentProperty("ParameterMapping",
            "\"@startRow:Input\"," + p.Variables["User::LastRowValue"].ID + ";\"@endRow:Input\"," + p.Variables["User::DBTSValue"].ID + ";");
        Metadatos(inst);
        return c;
    }

    static IDTSComponentMetaData100 Lookup(MainPipe mp, ConnectionManager cm, string nombre, IDTSOutput100 entrada, string consulta,
                                           string[] claves, string[] clavesReferencia, string[] copiar, string[] comoColumna,
                                           bool redirigirSinCoincidencia)
    {
        var c = Componente(mp, "Lookup", nombre, cm);
        var inst = c.Instantiate();
        inst.SetComponentProperty("SqlCommand", consulta);
        inst.SetComponentProperty("CacheType", 0);   // caché completa
        inst.SetComponentProperty("NoMatchBehavior", redirigirSinCoincidencia ? 1 : 0);
        Unir(mp, entrada, c.InputCollection[0]);
        Metadatos(inst);

        var input = c.InputCollection[0];
        var vi = input.GetVirtualInput();
        for (int i = 0; i < claves.Length; i++)
        {
            var vc = vi.VirtualInputColumnCollection.Cast<IDTSVirtualInputColumn100>().First(x => x.Name == claves[i]);
            var col = inst.SetUsageType(input.ID, vi, vc.LineageID, DTSUsageType.UT_READONLY);
            inst.SetInputColumnProperty(input.ID, col.ID, "JoinToReferenceColumn", clavesReferencia[i]);
        }
        var match = Salida(c, "Lookup Match Output");
        for (int i = 0; i < copiar.Length; i++)
        {
            var oc = inst.InsertOutputColumnAt(match.ID, 0, comoColumna[i], "");
            inst.SetOutputColumnProperty(match.ID, oc.ID, "CopyFromReferenceColumn", copiar[i]);
        }
        // Sin coincidencia y sin redirigir: la fila sigue con NULL en las columnas copiadas (se resuelve después).
        if (!redirigirSinCoincidencia) match.ErrorRowDisposition = DTSRowDisposition.RD_IgnoreFailure;
        return c;
    }

    class Expr
    {
        public string Nombre, Expresion; public RuntimeWrapper.DataType Tipo; public int Largo;
        public Expr(string n, string e, RuntimeWrapper.DataType t, int l) { Nombre = n; Expresion = e; Tipo = t; Largo = l; }
    }

    static IDTSComponentMetaData100 Derivada(MainPipe mp, string nombre, IDTSOutput100 entrada, Expr[] columnas)
    {
        var c = Componente(mp, "Derived Column", nombre, null);
        var inst = c.Instantiate();
        Unir(mp, entrada, c.InputCollection[0]);
        var input = c.InputCollection[0];
        var vi = input.GetVirtualInput();
        var vcols = vi.VirtualInputColumnCollection.Cast<IDTSVirtualInputColumn100>().ToList();
        var salida = c.OutputCollection[0];
        foreach (var e in columnas)
        {
            // La expresión interna referencia columnas por linaje (#id); FriendlyExpression es la que se ve en el diseñador.
            string interna = e.Expresion;
            foreach (var vc in vcols.OrderByDescending(v => v.Name.Length))
            {
                if (!System.Text.RegularExpressions.Regex.IsMatch(e.Expresion, @"\b" + vc.Name + @"\b")) continue;
                if (!input.InputColumnCollection.Cast<IDTSInputColumn100>().Any(ic => ic.LineageID == vc.LineageID))
                    inst.SetUsageType(input.ID, vi, vc.LineageID, DTSUsageType.UT_READONLY);
                interna = System.Text.RegularExpressions.Regex.Replace(interna, @"\b" + vc.Name + @"\b", "#" + vc.LineageID);
            }
            var oc = salida.OutputColumnCollection.New();
            oc.Name = e.Nombre;
            oc.SetDataTypeProperties(e.Tipo, e.Largo, 0, 0, 0);
            oc.ExternalMetadataColumnID = 0;
            oc.ErrorRowDisposition = DTSRowDisposition.RD_FailComponent;
            oc.TruncationRowDisposition = DTSRowDisposition.RD_FailComponent;
            var pe = oc.CustomPropertyCollection.New(); pe.Name = "Expression"; pe.Value = interna; pe.ContainsID = true;
            var pf = oc.CustomPropertyCollection.New(); pf.Name = "FriendlyExpression"; pf.Value = e.Expresion;
        }
        return c;
    }

    static void Destino(MainPipe mp, ConnectionManager cm, string nombre, string tabla, IDTSOutput100 entrada, Mapa mapa)
    {
        var c = Componente(mp, "OLE DB Destination", nombre, cm);
        var inst = c.Instantiate();
        inst.SetComponentProperty("AccessMode", 3);   // OpenRowset Using FastLoad
        inst.SetComponentProperty("OpenRowset", tabla);
        inst.SetComponentProperty("FastLoadOptions", "TABLOCK,CHECK_CONSTRAINTS");
        Metadatos(inst);
        Unir(mp, entrada, c.InputCollection[0]);

        var input = c.InputCollection[0];
        var vi = input.GetVirtualInput();
        var vcols = vi.VirtualInputColumnCollection.Cast<IDTSVirtualInputColumn100>().ToList();
        foreach (IDTSExternalMetadataColumn100 ext in input.ExternalMetadataColumnCollection)
        {
            string fuente = (mapa != null && mapa.ContainsKey(ext.Name)) ? mapa[ext.Name] : ext.Name;
            var vc = vcols.FirstOrDefault(v => v.Name == fuente);
            if (vc == null) continue;   // identidad, columnas calculadas o sin origen
            var col = inst.SetUsageType(input.ID, vi, vc.LineageID, DTSUsageType.UT_READONLY);
            inst.MapInputColumn(input.ID, col.ID, ext.ID);
        }
    }

    static IDTSOutput100 Salida(IDTSComponentMetaData100 c, string nombre)
    {
        return c.OutputCollection.Cast<IDTSOutput100>().First(o => o.Name == nombre);
    }

    static void Metadatos(CManagedComponentWrapper inst)
    {
        inst.AcquireConnections(null);
        inst.ReinitializeMetaData();
        inst.ReleaseConnections();
    }

    static void Validar(Package p)
    {
        var r = p.Validate(null, null, null, null);
        foreach (DtsError e in p.Errors) Console.WriteLine("  ERROR " + p.Name + ": " + e.Description);
        Console.WriteLine(p.Name + ": validación " + r);
        if (r != DTSExecResult.Success && p.Name != "Master") throw new Exception("El paquete " + p.Name + " no valida");
    }
}
