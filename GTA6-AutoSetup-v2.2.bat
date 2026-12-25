@echo off
setlocal
set "AUTOSELF=%~f0"
powershell.exe -NoProfile -Command "$s=Get-Content -LiteralPath $env:AUTOSELF -Raw; & ([scriptblock]::Create(($s -split '(?m)^# POWERSHELL\r?\n',2)[1]))"
pause
exit /b
# POWERSHELL
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $env:AUTOSELF
$statePath=Join-Path $root 'AutoSetup-rutas.json'
$state=@{}
if(Test-Path $statePath){try{$old=Get-Content $statePath -Raw | ConvertFrom-Json; foreach($prop in $old.PSObject.Properties){$state[$prop.Name]=$prop.Value}}catch{Write-Warning 'No se pudo leer la configuracion anterior.'}}
function Save-Route($key,$value){$state[$key]=$value; $state | ConvertTo-Json | Set-Content -LiteralPath $statePath -Encoding UTF8}
function Locate($key,$filter){
 if($state[$key] -and (Test-Path -LiteralPath $state[$key] -PathType Leaf)){
  Write-Host "Ruta guardada: $($state[$key])"
  if((Read-Host 'Reutilizar ruta? S/N') -eq 'S'){return Get-Item -LiteralPath $state[$key]}
 }
 $hits=@(Find-Files $filter)
 if($key -eq 'iso'){$hits=@($hits | Where-Object {$_.Name -match 'GTA|Grand Theft Auto'})}
 $item=Choose $hits; Save-Route $key $item.FullName; return $item
}
Start-Transcript -Path (Join-Path $root 'AutoSetup.log') -Append | Out-Null
function Select-Disk([string]$purpose,[switch]$All,[long]$Minimum=0) {
 $drives=@(Get-PSDrive -PSProvider FileSystem | Where-Object {$_.Root -match '^[A-Z]:\\$' -and (Test-Path -LiteralPath $_.Root) -and $_.Free -ge $Minimum})
 if(!$drives.Count){throw 'No hay unidades disponibles con espacio suficiente.'}
 Write-Host $purpose -ForegroundColor Cyan
 for($i=0;$i -lt $drives.Count;$i++){Write-Host ('[{0}] {1} - {2:N2} GiB libres' -f ($i+1),$drives[$i].Root,($drives[$i].Free/1GB))}
 if($All){Write-Host '[0] Todos los discos'}
 $n=0; if(![int]::TryParse((Read-Host 'Seleccione disco'),[ref]$n)){throw 'Seleccion invalida'}
 if($All -and $n -eq 0){return $drives}
 if($n -lt 1 -or $n -gt $drives.Count){throw 'Seleccion invalida'}
 return $drives[$n-1]
}
function Find-Files($filter) {
 $drives=@(Select-Disk "Disco donde buscar $filter" -All)
 $hits=@(foreach($d in $drives){Write-Host "Buscando en $($d.Root)..." -ForegroundColor Cyan; Get-ChildItem -LiteralPath $d.Root -Filter $filter -File -Recurse -ErrorAction SilentlyContinue})
 @($hits | Sort-Object FullName -Unique)
}
function Choose($items){$items=@($items); if(!$items.Count){throw 'No se encontraron archivos.'}; for($i=0;$i -lt $items.Count;$i++){Write-Host "[$($i+1)] $($items[$i].FullName)"}; if($items.Count -eq 1){return $items[0]}; $n=0; if(![int]::TryParse((Read-Host 'Numero'),[ref]$n) -or $n -lt 1 -or $n -gt $items.Count){throw 'Seleccion invalida'}; $items[$n-1]}
function Verify($file){$actual=(Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash; Write-Host "SHA256: $actual"; $expected=Read-Host 'SHA256 obtenido de una fuente oficial independiente (Enter cancela)'; if($expected -notmatch '^[a-fA-F0-9]{64}$' -or $actual -ne $expected){throw 'Integridad no verificada. No se ejecutara el archivo.'}}
while($true){
 Write-Host ''
 Write-Host '=== AUTO SETUP 2.2 ==='
 Write-Host '1. Detectar y montar ISO / mostrar instalador'
 Write-Host '2. Detectar juego instalado'
 Write-Host '3. Configurar e iniciar VODKA verificado'
 Write-Host '4. Diagnostico'
 Write-Host '5. Salir'
 try{switch(Read-Host 'Opcion'){
 '1' {
 $iso=Locate 'iso' '*.iso'
 $img=Get-DiskImage -ImagePath $iso.FullName
 if(!$img.Attached){Write-Host 'Montando ISO...'; $img=Mount-DiskImage -ImagePath $iso.FullName -PassThru}else{Write-Host 'ISO ya montado.'}
 $vol=@($img | Get-Volume | Where-Object DriveLetter)
 if(!$vol.Count){throw 'ISO sin letra de unidad'}
 $path="$($vol[0].DriveLetter):\"; Start-Process explorer.exe -ArgumentList $path
 $setup=Join-Path $path 'setup.exe'; if(!(Test-Path $setup)){throw 'No se encontro setup.exe'}
 Write-Host "Instalador: $setup"
 $dest=Select-Disk 'Disco de destino (250 GiB libres)' -Minimum 250GB
 $target=Join-Path $dest.Root 'Games\GTA6'
 Write-Host "Destino sugerido: $target"
 if(Test-Path $target){Write-Warning 'La carpeta ya existe. No se sobrescribira.'; $target=Join-Path $dest.Root ('Games\GTA6-Nuevo-'+(Get-Date -Format yyyyMMdd-HHmmss))}
 Write-Host "Destino nuevo: $target"
 if((Read-Host 'Modo demostracion sin ejecutar instalador? S/N') -ne 'N'){Write-Host '[DEMO] ISO montado, instalador localizado y destino preparado. No se copiaron archivos.'; break}
 Verify $setup
 if((Read-Host 'Ejecutar instalador verificado? S/N') -ne 'S'){break}
 $temp=Join-Path $dest.Root 'AutoSetupTemp'; New-Item -ItemType Directory -Force -Path $temp | Out-Null
 $prevTemp=$env:TEMP; $prevTmp=$env:TMP
 try{$env:TEMP=$temp; $env:TMP=$temp; $proc=Start-Process -FilePath $setup -WorkingDirectory $path -ArgumentList ('/DIR="'+$target+'" /LOG="'+(Join-Path $temp 'instalacion.log')+'"') -Wait -PassThru; Write-Host "Codigo de salida: $($proc.ExitCode)"}finally{$env:TEMP=$prevTemp; $env:TMP=$prevTmp}
 if(Test-Path $target){$found=@(Get-ChildItem -LiteralPath $target -Filter 'game_scarlett_master.exe' -File -Recurse -ErrorAction SilentlyContinue); if($found.Count){$game=Choose $found; Save-Route 'game' $game.FullName; Write-Host "Juego detectado: $($game.FullName)"}}
 }
 '2' {$game=Locate 'game' 'game_scarlett_master.exe'; Write-Host $game.FullName; Start-Process explorer.exe -ArgumentList ('"'+$game.DirectoryName+'"')}
 '3' {
 $game=Locate 'game' 'game_scarlett_master.exe'; $vodka=Locate 'vodka' 'vodka.exe'
 $disk=Select-Disk 'Disco para datos y cache de VODKA' -Minimum 20GB
 $env:LARP_DATA_DIR=Join-Path $disk.Root 'Vodka\Data'; $env:LARP_CACHE_DIR=Join-Path $disk.Root 'Vodka\Cache'
 $env:LARP_RESOLUTION='1280x720'; $env:LARP_FRAME_RATE='30'; $env:LARP_FSR_PATH=Join-Path $vodka.DirectoryName 'fsr'
 $fps=Read-Host 'FPS objetivo (30/60, Enter=30)'; if($fps -in @('30','60')){$env:LARP_FRAME_RATE=$fps}
 Write-Host "Perfil Series S, $env:LARP_RESOLUTION, $env:LARP_FRAME_RATE FPS; cache: $env:LARP_CACHE_DIR"
 Write-Warning 'VODKA documenta 8 GB de VRAM minima. El rendimiento no esta garantizado.'
 if((Read-Host 'Ejecutar despues de verificar? S/N') -ne 'S'){break}
 Verify $vodka.FullName; Verify $game.FullName
 New-Item -ItemType Directory -Force -Path $env:LARP_DATA_DIR,$env:LARP_CACHE_DIR | Out-Null
 Save-Route 'cache' $env:LARP_CACHE_DIR
 Push-Location $vodka.DirectoryName; try{& $vodka.FullName run $game.FullName --execute --console series-s; Write-Host "Codigo de salida: $LASTEXITCODE"}finally{Pop-Location}
 }
 '4' {Get-CimInstance Win32_VideoController | Select-Object Name,DriverVersion | Format-Table; Get-CimInstance Win32_OperatingSystem | Select-Object TotalVisibleMemorySize,FreePhysicalMemory | Format-Table; Get-PSDrive -PSProvider FileSystem | Format-Table Name,Free; Get-CimInstance Win32_PageFileUsage | Format-Table Name,AllocatedBaseSize,CurrentUsage; if(Get-Command nvidia-smi -ErrorAction SilentlyContinue){nvidia-smi}}
 '5' {Stop-Transcript | Out-Null; return}
 default {Write-Host 'Opcion invalida'}
 }}catch{Write-Warning $_.Exception.Message}
}
