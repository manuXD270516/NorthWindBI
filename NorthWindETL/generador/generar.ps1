<#
Regenera los paquetes .dtsx, bin\Development\NorthWindETL.ispac (la misma ruta en la que compila Visual Studio),
NorthWindETL.dtproj, NorthWindETL.database y Project.params con la API de SSIS.
Requisitos: SQL Server 2025 con Integration Services (ensamblados 17.0) y las bases NorthWindOLTP y NorthWindDW desplegadas.
Se ejecuta con Windows PowerShell 5.1 (la API de SSIS es .NET Framework):
  powershell.exe -ExecutionPolicy Bypass -File NorthWindETL\generador\generar.ps1 [-Servidor localhost]
#>
param([string]$Servidor = "localhost")
$ErrorActionPreference = "Stop"
if ($PSVersionTable.PSEdition -ne "Desktop") { throw "Usá powershell.exe (Windows PowerShell 5.1), no pwsh." }

$gac = "C:\Windows\Microsoft.NET\assembly\GAC_MSIL"
$refs = @(
    "$gac\Microsoft.SqlServer.ManagedDTS\v4.0_17.0.0.0__89845dcd8080cc91\Microsoft.SqlServer.ManagedDTS.dll",
    "$gac\Microsoft.SqlServer.DTSPipelineWrap\v4.0_17.0.0.0__89845dcd8080cc91\Microsoft.SqlServer.DTSPipelineWrap.dll",
    "C:\Program Files\Microsoft SQL Server\170\DTS\Tasks\Microsoft.SqlServer.SQLTask.dll",
    "System.Core",
    "System.IO.Compression",
    "System.IO.Compression.FileSystem"
)
$runtimeWrap = Get-ChildItem "C:\Windows\Microsoft.NET\assembly\GAC_32\Microsoft.SqlServer.DTSRuntimeWrap", "C:\Windows\Microsoft.NET\assembly\GAC_64\Microsoft.SqlServer.DTSRuntimeWrap" -Recurse -Filter *.dll -ErrorAction SilentlyContinue |
    Where-Object { $_.FullName -match "17\.0\.0\.0" } | Select-Object -First 1
if ($runtimeWrap) { $refs += $runtimeWrap.FullName }

Add-Type -Path (Join-Path $PSScriptRoot "GenerarPaquetes.cs") -ReferencedAssemblies $refs
$carpeta = Split-Path $PSScriptRoot -Parent
New-Item -ItemType Directory -Force (Join-Path $carpeta "bin\Development") | Out-Null
[GenerarPaquetes]::Ejecutar($carpeta, $Servidor)

# Proyecto de Visual Studio (.dtproj): el manifiesto es el mismo que la API escribió en el .ispac.
$manifiesto = [GenerarPaquetes]::LeerManifiesto((Join-Path $carpeta "bin\Development\NorthWindETL.ispac"))
$manifiesto = ($manifiesto.Trim() -split "`r?`n" | ForEach-Object { "      $_" }) -join "`r`n"
$dtproj = @"
<?xml version="1.0" encoding="utf-8"?>
<Project xmlns:xsd="http://www.w3.org/2001/XMLSchema" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
  <DeploymentModel>Project</DeploymentModel>
  <ProductVersion>17.0.1000.7</ProductVersion>
  <SchemaVersion>9.0.1.0</SchemaVersion>
  <Database>
    <Name>NorthWindETL.database</Name>
    <FullPath>NorthWindETL.database</FullPath>
  </Database>
  <DataSources />
  <DataSourceViews />
  <DeploymentModelSpecificContent>
    <Manifest>
$manifiesto
    </Manifest>
  </DeploymentModelSpecificContent>
  <ControlFlowParts />
  <Miscellaneous />
  <Configurations>
    <Configuration>
      <Name>Development</Name>
      <Options>
        <OutputPath>bin</OutputPath>
        <ConnectionMappings />
        <ConnectionProviderMappings />
        <ConnectionSecurityMappings />
        <DatabaseStorageLocations />
        <TargetServerVersion>SQLServer2025</TargetServerVersion>
        <ParameterConfigurationValues />
      </Options>
    </Configuration>
  </Configurations>
</Project>
"@
$utf8 = New-Object System.Text.UTF8Encoding($true)
[System.IO.File]::WriteAllText((Join-Path $carpeta "NorthWindETL.dtproj"), $dtproj, $utf8)
[System.IO.File]::WriteAllText((Join-Path $carpeta "Project.params"),
    "<?xml version=`"1.0`"?>`r`n<SSIS:Parameters xmlns:SSIS=`"www.microsoft.com/SqlServer/SSIS`" />", $utf8)
[System.IO.File]::WriteAllText((Join-Path $carpeta "NorthWindETL.database"), @"
<Database xmlns:xsd="http://www.w3.org/2001/XMLSchema" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns="http://schemas.microsoft.com/analysisservices/2003/engine">
  <ID>NorthWindETL</ID>
  <Name>NorthWindETL</Name>
  <CreatedTimestamp>0001-01-01T00:00:00Z</CreatedTimestamp>
  <LastSchemaUpdate>0001-01-01T00:00:00Z</LastSchemaUpdate>
  <LastProcessed>0001-01-01T00:00:00Z</LastProcessed>
  <State>Unprocessed</State>
  <LastUpdate>0001-01-01T00:00:00Z</LastUpdate>
  <DataSourceImpersonationInfo>
    <ImpersonationMode>Default</ImpersonationMode>
    <ImpersonationInfoSecurity>Unchanged</ImpersonationInfoSecurity>
  </DataSourceImpersonationInfo>
</Database>
"@, $utf8)
Write-Host "Proyecto de Visual Studio: $(Join-Path $carpeta 'NorthWindETL.dtproj')"
