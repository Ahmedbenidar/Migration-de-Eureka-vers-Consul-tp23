# Demarre Consul en mode dev puis les trois microservices.
# Usage : .\start_all.ps1 [chemin\consul.exe]
param(
    [string]$ConsulExe = "C:\Users\dell\tools\consul\consul.exe"
)

$ErrorActionPreference = 'Stop'
$base = $PSScriptRoot
$logs = Join-Path $base 'logs'
New-Item -ItemType Directory -Force -Path $logs | Out-Null

if (-not (Test-Path $ConsulExe)) {
    throw "consul.exe introuvable : $ConsulExe (telecharge-le sur https://developer.hashicorp.com/consul/downloads)"
}

$already = Test-NetConnection 127.0.0.1 -Port 8500 -InformationLevel Quiet -WarningAction SilentlyContinue
if ($already) {
    Write-Host 'Consul deja en ecoute sur 8500 - reutilisation.'
} else {
    $consul = Start-Process -FilePath $ConsulExe -ArgumentList @('agent', '-dev', '-client=127.0.0.1') `
        -RedirectStandardOutput (Join-Path $logs 'consul.out') `
        -RedirectStandardError  (Join-Path $logs 'consul.err') `
        -WindowStyle Hidden -PassThru
    Write-Host "Consul demarre (PID $($consul.Id)) - UI : http://localhost:8500/ui"
    Start-Sleep -Seconds 8
}

$java = Join-Path $env:JAVA_HOME 'bin\java.exe'
if (-not (Test-Path $java)) { $java = 'java' }

$modules = @(
    @{ name = 'client-service'; port = 8081 },
    @{ name = 'car-service';    port = 8082 },
    @{ name = 'gateway';        port = 8888 }
)

foreach ($m in $modules) {
    $jar = Join-Path $base "$($m.name)\target\$($m.name)-1.0.0.jar"
    if (-not (Test-Path $jar)) {
        throw "JAR manquant : $jar - lance d'abord 'mvn -DskipTests clean package'"
    }
    $p = Start-Process -FilePath $java `
        -ArgumentList @('-jar', $jar, '--spring.cloud.consul.discovery.ip-address=127.0.0.1') `
        -RedirectStandardOutput (Join-Path $logs "$($m.name).out") `
        -RedirectStandardError  (Join-Path $logs "$($m.name).err") `
        -WindowStyle Hidden -PassThru
    Write-Host "$($m.name) demarre (PID $($p.Id)) sur le port $($m.port)"
    Start-Sleep -Seconds 3
}

Write-Host ''
Write-Host 'Attente du demarrage complet (~50 s)...'
Start-Sleep -Seconds 50

Write-Host ''
Write-Host '=== Catalogue Consul ==='
curl.exe -s http://127.0.0.1:8500/v1/catalog/services
Write-Host ''
Write-Host '=== Endpoints ==='
Write-Host '  SERVICE-CLIENT : http://localhost:8081/api/client'
Write-Host '  SERVICE-CAR    : http://localhost:8082/api/car'
Write-Host '  GATEWAY        : http://localhost:8888/SERVICE-CAR/api/car'
Write-Host '  Consul UI      : http://localhost:8500/ui'
