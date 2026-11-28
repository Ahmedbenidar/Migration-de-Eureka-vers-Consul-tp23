# Arrete les trois microservices et le processus Consul demarre par ce depot.
$ErrorActionPreference = 'Continue'

Write-Host 'Arret des microservices (ports 8081, 8082, 8888)...'
foreach ($port in 8081, 8082, 8888) {
    $conn = Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue
    foreach ($c in $conn) {
        $proc = Get-Process -Id $c.OwningProcess -ErrorAction SilentlyContinue
        if ($proc -and $proc.ProcessName -eq 'java') {
            Stop-Process -Id $proc.Id -Force
            Write-Host "  port $port -> java PID $($proc.Id) arrete"
        }
    }
}

Write-Host 'Arret de Consul...'
$consulProc = Get-Process consul -ErrorAction SilentlyContinue
foreach ($p in $consulProc) {
    Stop-Process -Id $p.Id -Force
    Write-Host "  consul PID $($p.Id) arrete"
}

Start-Sleep -Seconds 3
Write-Host ''
Write-Host 'Verification des ports :'
foreach ($port in 8500, 8081, 8082, 8888) {
    $busy = Test-NetConnection 127.0.0.1 -Port $port -InformationLevel Quiet -WarningAction SilentlyContinue
    Write-Host ("  {0} : {1}" -f $port, $(if ($busy) { 'ENCORE OCCUPE' } else { 'libre' }))
}
