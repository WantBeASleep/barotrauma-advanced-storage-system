<#
.SYNOPSIS
Проверяет примеры на workshop DLL без запуска игры и изменения модов.
.DESCRIPTION
Требуется PowerShell 7.6 (Roslyn Add-Type). Каждый запуск — новый процесс pwsh.
Используется настоящий LuaUserDataService; поиск сборок заменён TypeLookupProxy.
Загрузчик пакетов, GUI, сеть и жизненный цикл игры здесь не запускаются.
.PARAMETER BinaryRoot
Каталог Binary выпуска, в котором Barotrauma.dll включает LuaCs.
.PARAMETER WorkshopRoot
Корень Workshop-пакета с Windows/Client.
.PARAMETER GameRoot
Каталог установленной Barotrauma той же версии, что и Workshop-пакет.
.EXAMPLE
pwsh -NoProfile -File ./run.ps1 -WorkshopRoot '<каталог LuaCs>' -GameRoot '<корень игры>'
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory, ParameterSetName = 'Bundled')][string]$BinaryRoot,
    [Parameter(Mandatory, ParameterSetName = 'Workshop')][string]$WorkshopRoot,
    [Parameter(Mandatory, ParameterSetName = 'Workshop')][string]$GameRoot
)
$ErrorActionPreference = 'Stop'
$demoRoot = Join-Path $PSScriptRoot '../bridge-demo'
if ($PSCmdlet.ParameterSetName -eq 'Workshop') {
    $platformRoot = (Resolve-Path -LiteralPath $WorkshopRoot).Path
    $runtimeDirectory = Join-Path $platformRoot 'Windows/Client'
    $gameAssemblies = (Resolve-Path -LiteralPath $GameRoot).Path
    $pluginAssembly = Join-Path $runtimeDirectory 'LuaCsForBarotraumaPluginClient.dll'
} else {
    $runtimeDirectory = (Resolve-Path -LiteralPath $BinaryRoot).Path
    $gameAssemblies = $runtimeDirectory
}

$references = @(
    (Join-Path $runtimeDirectory 'MoonSharp.Interpreter.dll'),
    (Join-Path $gameAssemblies 'BarotraumaCore.dll'),
    (Join-Path $gameAssemblies 'Barotrauma.dll'),
    (Join-Path $runtimeDirectory 'FluentResults.dll')
)
if ($pluginAssembly) {
    $references += (Join-Path $gameAssemblies 'XNATypes.dll'), $pluginAssembly
}
foreach ($reference in $references) {
    if (-not (Test-Path -LiteralPath $reference -PathType Leaf)) {
        throw "Отсутствует обязательная сборка: $reference"
    }
}
foreach ($reference in $references) { Add-Type -Path $reference }
$frameworkReferences = @(Get-ChildItem (Join-Path $PSHOME 'ref') -Filter '*.dll' | Select-Object -ExpandProperty FullName)
$sources = @(
    (Join-Path $demoRoot 'CSharp/Contracts.cs'),
    (Join-Path $demoRoot 'CSharp/Plugin.cs'),
    (Join-Path $PSScriptRoot 'ProbeTypes.cs'),
    (Join-Path $PSScriptRoot 'Host.cs')
)
# The isolated host uses .NET 10; the game assemblies target .NET 8.
Add-Type -Path $sources -ReferencedAssemblies ($references + $frameworkReferences) -CompilerOptions '/nowarn:1701'
[BridgeProbes.Host]::Run((Join-Path $demoRoot 'Lua/Autorun/main.lua'), (Join-Path $PSScriptRoot 'probes.lua'))
