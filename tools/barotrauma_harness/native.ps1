param(
    [Parameter(Mandatory=$true)][ValidateSet('Prepare','Build','Start','Inspect','Kill')][string]$Action,
    [Parameter(Mandatory=$true)][string]$Runtime,
    [string]$GameRoot
)
$ErrorActionPreference='Stop'
$meta=Get-Content -LiteralPath (Join-Path $Runtime 'instance.json') -Raw|ConvertFrom-Json
$runtimeFull=[IO.Path]::GetFullPath($Runtime).TrimEnd('\')
$expected=[IO.Path]::GetFullPath((Join-Path $meta.profile.game ('Temp/barotrauma-harness/'+$meta.id))).TrimEnd('\')
if($runtimeFull -ne $expected -or $meta.schema -ne 1){throw 'Некорректный маркер runtime.'}
function Assert-NoReparse([string]$Path){
    $current=[IO.Path]::GetFullPath($Path)
    while($current){
        if(Test-Path -LiteralPath $current){if((Get-Item -LiteralPath $current -Force).Attributes -band [IO.FileAttributes]::ReparsePoint){throw "Junction/symlink запрещён: $current"}}
        $current=[IO.Path]::GetDirectoryName($current)
    }
}
foreach($relative in 'instance.json','process.json','Profile','Data','Tools/BarotraumaHarnessHook.dll','Tools/BarotraumaHarnessHook.dll.tmp','Ipc','isolation.json','stdout.log','stderr.log','Barotrauma.dll','DedicatedServer.dll'){
    Assert-NoReparse (Join-Path $runtimeFull $relative)
}
if($GameRoot -and [IO.Path]::GetFullPath($GameRoot) -ne [IO.Path]::GetFullPath($meta.profile.game)){throw 'Игра не совпадает с маркером.'}
$GameRoot=$meta.profile.game
$exeName=if($meta.profile.kind -eq 'server'){'DedicatedServer.exe'}else{'Barotrauma.exe'}

function Get-OwnedProcess([switch]$Strict) {
    $recordPath=Join-Path $Runtime 'process.json'
    if(!(Test-Path -LiteralPath $recordPath)){return $null}
    $record=Get-Content -LiteralPath $recordPath -Raw|ConvertFrom-Json
    if(!$record.pid -or !$record.started -or !$record.executable){throw 'Повреждена запись процесса.'}
    $owned=Get-Process -Id $record.pid -ErrorAction SilentlyContinue
    if(!$owned){return $null}
    $actualStarted=$owned.StartTime.ToUniversalTime().ToString('O')
    # PowerShell 7.5+ может разобрать ISO-строку JSON как DateTime.
    $recordStarted=if($record.started -is [DateTime]){$record.started.ToUniversalTime().ToString('O')}else{[string]$record.started}
    $expectedExe=Join-Path $runtimeFull $exeName
    if($owned.Path -ne $expectedExe -or $actualStarted -ne $recordStarted -or $record.executable -ne $expectedExe){
        if($Strict){throw 'PID принадлежит другому процессу; действие отменено.'}
        return $null
    }
    return $owned
}

switch($Action){
    'Inspect' {
        $owned=Get-OwnedProcess
        if($owned){[ordered]@{pid=$owned.Id;started=$owned.StartTime.ToUniversalTime().ToString('O');executable=$owned.Path;memoryMB=[math]::Round($owned.WorkingSet64/1MB)}|ConvertTo-Json -Compress}else{'null'}
    }
    'Kill' {
        $owned=Get-OwnedProcess -Strict
        if($owned){$owned.Kill();$owned.WaitForExit(15000)|Out-Null}
        '{"stopped":true}'
    }
    'Prepare' {
        Add-Type -Path (Join-Path $GameRoot 'Mono.Cecil.dll')
        $resolver=[Mono.Cecil.DefaultAssemblyResolver]::new()
        $resolver.AddSearchDirectory($GameRoot)
        $reader=[Mono.Cecil.ReaderParameters]::new();$reader.AssemblyResolver=$resolver
        $evidence=[Collections.Generic.List[object]]::new()
        foreach($name in 'Barotrauma.dll','DedicatedServer.dll'){
            $source=Join-Path $GameRoot $name
            $target=Join-Path $Runtime $name
            if(!(Test-Path -LiteralPath $source)){if($name -eq 'DedicatedServer.dll' -and $meta.profile.kind -ne 'server'){continue};throw "Нет $name"}
            $before=(Get-FileHash -LiteralPath $source).Hash
            if((Get-FileHash -LiteralPath $target).Hash -ne $before){throw 'Перед патчем копия должна совпадать с оригиналом.'}
            $assembly=[Mono.Cecil.AssemblyDefinition]::ReadAssembly($target,$reader)
            try {
                $type=$assembly.MainModule.Types|Where-Object FullName -eq 'Barotrauma.SaveUtil'
                $ctor=$type.Methods|Where-Object Name -eq '.cctor'
                $calls=@($ctor.Body.Instructions|Where-Object {$_.OpCode.Code -eq 'Call' -and $_.Operand.FullName -eq 'System.String System.Environment::GetFolderPath(System.Environment/SpecialFolder)'})
                if(!$type.IsBeforeFieldInit -or $calls.Count -ne 1 -or $calls[0].Previous.OpCode.Code -ne 'Ldc_I4_S' -or $calls[0].Previous.Operand -ne 28){throw "Изменился контракт SaveUtil в $name; патч отменён."}
                $calls[0].Previous.OpCode=[Mono.Cecil.Cil.OpCodes]::Ldstr
                $calls[0].Previous.Operand=Join-Path $Runtime 'Profile'
                $calls[0].OpCode=[Mono.Cecil.Cil.OpCodes]::Nop;$calls[0].Operand=$null
                $assembly.Write($target+'.patched')
            }finally{$assembly.Dispose()}
            [IO.File]::Move($target+'.patched',$target,$true)
            if((Get-FileHash -LiteralPath $source).Hash -ne $before){throw 'Изменилась оригинальная сборка.'}
            $evidence.Add(@{name=$name;original=$before;patched=(Get-FileHash -LiteralPath $target).Hash})
        }
        @{profile=(Join-Path $Runtime 'Profile');assemblies=@($evidence.ToArray())}|ConvertTo-Json -Depth 4|Set-Content -LiteralPath (Join-Path $Runtime 'isolation.json') -Encoding utf8
        '{"patched":true}'
    }
    'Build' {
        Add-Type -Path (Join-Path $GameRoot 'Microsoft.CodeAnalysis.dll')
        Add-Type -Path (Join-Path $GameRoot 'Microsoft.CodeAnalysis.CSharp.dll')
        Add-Type -Path (Join-Path $GameRoot 'Basic.Reference.Assemblies.Net80.dll')
        $trees=[Collections.Generic.List[Microsoft.CodeAnalysis.SyntaxTree]]::new()
        $symbol=if($meta.profile.kind -eq 'client'){'CLIENT'}else{'SERVER'}
        $parseOptions=[Microsoft.CodeAnalysis.CSharp.CSharpParseOptions]::Default.WithPreprocessorSymbols([string[]]@($symbol))
        $trees.Add([Microsoft.CodeAnalysis.CSharp.CSharpSyntaxTree]::ParseText([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'CSharp/StartupHook.cs')),$parseOptions))
        $refs=[Collections.Generic.List[Microsoft.CodeAnalysis.MetadataReference]]::new()
        foreach($reference in [Basic.Reference.Assemblies.Net80+References]::All){$refs.Add($reference)}
        $libraries=@('0Harmony.dll')
        if($meta.profile.kind -eq 'client'){$libraries+=@('MonoGame.Framework.Windows.NetStandard.dll','XNATypes.dll')}
        foreach($name in $libraries){$refs.Add([Microsoft.CodeAnalysis.MetadataReference]::CreateFromFile((Join-Path $GameRoot $name)))}
        $options=[Microsoft.CodeAnalysis.CSharp.CSharpCompilationOptions]::new([Microsoft.CodeAnalysis.OutputKind]::DynamicallyLinkedLibrary)
        $compilation=[Microsoft.CodeAnalysis.CSharp.CSharpCompilation]::Create('BarotraumaHarnessHook',$trees.ToArray(),$refs.ToArray(),$options)
        $output=Join-Path $Runtime 'Tools/BarotraumaHarnessHook.dll'
        $stream=[IO.File]::Create($output+'.tmp')
        try{$result=$compilation.Emit($stream,$null,$null,$null,$null,$null,[Threading.CancellationToken]::None)}finally{$stream.Dispose()}
        if(!$result.Success){throw (($result.Diagnostics|Where-Object Severity -eq Error|ForEach-Object {$_.ToString()}) -join "`n")}
        [IO.File]::Move($output+'.tmp',$output,$true)
        '{"built":true}'
    }
    'Start' {
        if(Get-OwnedProcess){throw 'Процесс уже работает.'}
        # Только окружение этого короткоживущего помощника и его дочернего процесса.
        $env:DOTNET_STARTUP_HOOKS=Join-Path $Runtime 'Tools/BarotraumaHarnessHook.dll'
        $env:DOTNET_TieredCompilation='0'
        $env:SteamAppId='602960'
        $startOptions=@{FilePath=(Join-Path $runtimeFull $exeName);WorkingDirectory=$runtimeFull;WindowStyle='Hidden';PassThru=$true;
            RedirectStandardOutput=(Join-Path $Runtime 'stdout.log');RedirectStandardError=(Join-Path $Runtime 'stderr.log')}
        if($meta.profile.kind -eq 'server'){$startOptions.ArgumentList=@('-simpleio')}
        $owned=Start-Process @startOptions
        $record=@{pid=$owned.Id;started=$owned.StartTime.ToUniversalTime().ToString('O');executable=$startOptions.FilePath}
        $record|ConvertTo-Json|Set-Content -LiteralPath (Join-Path $Runtime 'process.json') -Encoding utf8
        $record|ConvertTo-Json -Compress
    }
}
