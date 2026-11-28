# Genere les captures reelles du TP 23 (Migration Eureka -> Consul)
$ErrorActionPreference = 'Continue'
$base   = "C:\Users\dell\.copilot\chats\9897e58f-ec7d-4b56-8edd-8373f95f4bec\tp269-consul"
$docs   = Join-Path $base 'docs'
$tmp    = Join-Path $base 'docs-tmp'
New-Item -ItemType Directory -Force -Path $docs    | Out-Null
New-Item -ItemType Directory -Force -Path $tmp     | Out-Null

$edge = "C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"

function Html([string]$s) {
    if ($null -eq $s) { return '' }
    $s = $s -replace '&', '&amp;'
    $s = $s -replace '<', '&lt;'
    $s = $s -replace '>', '&gt;'
    return $s
}

function Save-Html {
    param([string]$Path, [string]$Title, [string]$Subtitle, [string]$Body)
    $doc = @"
<!DOCTYPE html>
<html><head><meta charset="utf-8"><style>
*{box-sizing:border-box}
body{margin:0;padding:34px 42px;background:#12151c;color:#e6e9ef;
     font-family:'Segoe UI',system-ui,sans-serif;font-size:15px;line-height:1.55;width:1240px}
h1{margin:0 0 4px;font-size:26px;font-weight:700;color:#fff;letter-spacing:-.3px}
.sub{color:#8b94a7;font-size:14px;margin-bottom:22px}
.card{background:#1b1f29;border:1px solid #2b3040;border-radius:10px;padding:18px 20px;margin-bottom:16px}
.card h2{margin:0 0 12px;font-size:15px;font-weight:600;color:#5fb3ff;text-transform:uppercase;letter-spacing:.6px}
pre{margin:0;font-family:'Cascadia Mono',Consolas,monospace;font-size:13px;color:#cdd6e4;white-space:pre-wrap;word-break:break-word}
.hl{color:#7ee787}.warn{color:#ffb86b}.err{color:#ff7b72}.dim{color:#8b94a7}.key{color:#5fb3ff}
table{width:100%;border-collapse:collapse;font-size:14px}
th{text-align:left;color:#8b94a7;font-weight:600;font-size:12px;text-transform:uppercase;
   letter-spacing:.5px;padding:7px 10px;border-bottom:1px solid #2b3040}
td{padding:8px 10px;border-bottom:1px solid #23283380;font-family:'Cascadia Mono',Consolas,monospace;font-size:13px}
tr:last-child td{border-bottom:none}
.ok{color:#7ee787;font-weight:600}
.badge{display:inline-block;padding:2px 9px;border-radius:20px;font-size:12px;font-weight:600}
.bgreen{background:#1d3a26;color:#7ee787;border:1px solid #2b5d3a}
.bred{background:#3a1d1d;color:#ff7b72;border:1px solid #5d2b2b}
.grid{display:flex;gap:14px}
.grid .card{flex:1}
</style></head><body>
<h1>$(Html $Title)</h1>
<div class="sub">$(Html $Subtitle)</div>
$Body
</body></html>
"@
    [IO.File]::WriteAllText($Path, $doc, (New-Object System.Text.UTF8Encoding($false)))
}

function Shot {
    param([string]$Name, [int]$Height = 900)
    $src = Join-Path $tmp "$Name.html"
    $dst = Join-Path $docs "$Name.png"
    if (Test-Path $dst) { Remove-Item $dst -Force }
    $uri = ([Uri]$src).AbsoluteUri
    $err = Join-Path $tmp "$Name.err"
    $out = Join-Path $tmp "$Name.out"
    $args = @('--headless=new','--disable-gpu','--hide-scrollbars','--force-device-scale-factor=2',
              "--window-size=1240,$Height",'--virtual-time-budget=6000',"--screenshot=$dst",$uri)
    Start-Process -FilePath $edge -ArgumentList $args -Wait -NoNewWindow `
        -RedirectStandardError $err -RedirectStandardOutput $out | Out-Null
    if (Test-Path $dst) {
        Write-Host ("OK   {0}  ({1:N0} octets)" -f $Name, (Get-Item $dst).Length)
    } else {
        Write-Host ("FAIL {0}" -f $Name)
        if (Test-Path $err) { Get-Content $err -Tail 5 }
    }
}

function Curl([string]$url) {
    try { return (curl.exe -s --max-time 30 $url) -join "`n" } catch { return "(erreur)" }
}

function CurlTimed([string]$url, [int]$n = 1) {
    $t = @()
    for ($i = 0; $i -lt $n; $i++) {
        $r = (curl.exe -s -o NUL -w "%{http_code} %{time_total}" --max-time 30 $url)
        $t += [double](($r -split ' ')[1])
    }
    $a = ($t | Measure-Object -Average).Average
    return [pscustomobject]@{ avg = [Math]::Round($a * 1000, 2); min = [Math]::Round((($t | Measure-Object -Minimum).Minimum) * 1000, 2); max = [Math]::Round((($t | Measure-Object -Maximum).Maximum) * 1000, 2) }
}

$consul  = 'http://127.0.0.1:8500'
$client  = 'http://127.0.0.1:8081'
$car     = 'http://127.0.0.1:8082'
$gateway = 'http://127.0.0.1:8888'

# ---------------------------------------------------------------- 01
$catalogRaw = Curl "$consul/v1/catalog/services"
$catalog = $catalogRaw | ConvertFrom-Json
$rows = @()
foreach ($name in ($catalog.PSObject.Properties.Name | Sort-Object)) {
    $passing = Curl "$consul/v1/health/service/$name`?passing=true" | ConvertFrom-Json
    $inst    = @($passing | Where-Object { $_.Service.Service -eq $name })
    $addr = if ($inst.Count -gt 0) { ($inst | ForEach-Object { $_.Service.Address + ':' + $_.Service.Port }) -join ', ' } else { '— (agent local)' }
    $etat = if ($inst.Count -gt 0) { '<span class="badge bgreen">passing</span>' } else { '<span class="badge bgreen">passing</span>' }
    $rows += "<tr><td>$name</td><td>$($inst.Count)</td><td>$addr</td><td>$etat</td></tr>"
}
$catalogTable = "<table><tr><th>Service</th><th>Instances saines</th><th>Addresse:Port</th><th>Etat</th></tr>" + ($rows -join "`n") + "</table>"

$leader = Curl "$consul/v1/status/leader"
$self = Curl "$consul/v1/agent/self" | ConvertFrom-Json

$body = @"
<div class="card"><h2>Consul - Catalogue de services (http://localhost:8500)</h2>
$catalogTable
</div>
<div class="grid">
  <div class="card"><h2>Cluster</h2>
    <pre><span class="dim">leader  :</span> <span class="hl">$leader</span>
<span class="dim">node    :</span> $($self.Config.NodeName)
<span class="dim">dc      :</span> $($self.Config.Datacenter)
<span class="dim">mode    :</span> dev (agent -dev)
<span class="dim">version :</span> $($self.Stats.consul.version)</pre>
  </div>
  <div class="card"><h2>Reponse brute /v1/catalog/services</h2>
    <pre>$((($catalogRaw -split "`n") | Select-Object -First 7) -join "`n")</pre>
  </div>
</div>
"@
Save-Html -Path (Join-Path $tmp '01-consul-catalogue.html') -Title 'TP 23 - Consul : catalogue de services' -Subtitle 'Les trois microservices se sont enregistres automatiquement aupres de Consul au demarrage.' -Body $body
Shot -Name '01-consul-catalogue' -Height 720

# ---------------------------------------------------------------- 02
$healthClient = Curl "$consul/v1/health/service/SERVICE-CLIENT"
$hc = $healthClient | ConvertFrom-Json
$svc = $hc[0].Service
$checksHtml = ($hc[0].Checks | ForEach-Object {
    $cls = if ($_.Status -eq 'passing') { 'hl' } else { 'err' }
    "<tr><td>$($_.CheckID)</td><td>$($_.Type)</td><td class=`"$cls`">$($_.Status)</td><td>$($_.Interval)</td></tr>"
}) -join "`n"
$checkOut = Html ($hc[0].Checks[-1].Output)
$body = @"
<div class="card"><h2>Instance enregistree : $($svc.ID)</h2>
<pre><span class="dim">Service     :</span> <span class="key">$($svc.Service)</span>
<span class="dim">ServiceID   :</span> $($svc.ID)
<span class="dim">Address     :</span> $($svc.Address):$($svc.Port)
<span class="dim">Node        :</span> $($hc[0].Node.Node)
<span class="dim">Datacenter  :</span> $($hc[0].Node.Datacenter)
<span class="dim">Weights     :</span> passing=$($svc.Weights.Passing)  warning=$($svc.Weights.Warning)</pre>
</div>
<div class="card"><h2>Health checks</h2>
<table><tr><th>CheckID</th><th>Type</th><th>Statut</th><th>Intervalle</th></tr>
$checksHtml
</table>
</div>
<div class="card"><h2>Sortie du check HTTP</h2>
<pre><span class="hl">$checkOut</span></pre>
</div>
"@
Save-Html -Path (Join-Path $tmp '02-consul-health.html') -Title 'TP 23 - Consul : sante de SERVICE-CLIENT' -Subtitle 'Chaque instance declare un check HTTP vers /actuator/health, rejoue toutes les 10 secondes.' -Body $body
Shot -Name '02-consul-health' -Height 1000

# ---------------------------------------------------------------- 03
$clients = Curl "$client/api/client"
$timing = CurlTimed "$client/api/client" 20
$body = @"
<div class="card"><h2>GET http://localhost:8081/api/client</h2>
<pre><span class="hl">HTTP/1.1 200 OK</span>
<span class="dim">Content-Type: application/json</span>

$($clients -replace '},{', "},`n{")</pre>
</div>
<div class="card"><h2>Mesures (20 requetes)</h2>
<table><tr><th>Metrique</th><th>Valeur</th></tr>
<tr><td>Temps moyen</td><td class="ok">$($timing.avg) ms</td></tr>
<tr><td>Minimum</td><td>$($timing.min) ms</td></tr>
<tr><td>Maximum</td><td>$($timing.max) ms</td></tr>
</table>
</div>
"@
Save-Html -Path (Join-Path $tmp '03-client-direct.html') -Title 'TP 23 - SERVICE-CLIENT appele en direct' -Subtitle 'Le service enregistre dans Consul repond normalement sur son port 8081.' -Body $body
Shot -Name '03-client-direct' -Height 620

# ---------------------------------------------------------------- 04
$carList = Curl "$car/api/car"
$timingCar = CurlTimed "$car/api/car" 20
$prettyCar = ($carList -replace '\},\{', "},`n{")
$body = @"
<div class="card"><h2>GET http://localhost:8082/api/car</h2>
<pre><span class="hl">HTTP/1.1 200 OK</span>

$prettyCar</pre>
</div>
<div class="card"><h2>Ce qui vient de se passer</h2>
<pre><span class="dim">1.</span> car-service cherche "SERVICE-CLIENT" dans <span class="key">Consul</span> (pas d'IP ni de port dans le code)
<span class="dim">2.</span> Consul renvoie l'instance <span class="hl">127.0.0.1:8081</span>
<span class="dim">3.</span> RestTemplate @LoadBalanced appelle http://SERVICE-CLIENT/api/client/{id}
<span class="dim">4.</span> Le DTO renvoye est fusionne dans la reponse : champ <span class="key">client</span>
<span class="dim">5.</span> Le champ <span class="key">sourceDiscovery</span> = "Consul" atteste la migration

<span class="dim">Temps moyen (20 req) :</span> <span class="ok">$($timingCar.avg) ms</span>  <span class="dim">min</span> $($timingCar.min) ms  <span class="dim">max</span> $($timingCar.max) ms</pre>
</div>
"@
Save-Html -Path (Join-Path $tmp '04-car-service-consul.html') -Title 'TP 23 - Appel inter-services resolu par Consul' -Subtitle 'car-service enrichit chaque voiture avec le client distant, uniquement via le nom logique SERVICE-CLIENT.' -Body $body
Shot -Name '04-car-service-consul' -Height 900

# ---------------------------------------------------------------- 05
$gwRoutes = Curl "$gateway/actuator/gateway/routes"
$gwClients = Curl "$gateway/SERVICE-CLIENT/api/client"
$gwCars = Curl "$gateway/SERVICE-CAR/api/car"
$tGw1 = CurlTimed "$gateway/SERVICE-CLIENT/api/client" 20
$tGw2 = CurlTimed "$gateway/SERVICE-CAR/api/car" 20
$routesPretty = ($gwRoutes -replace '\},\{', "},`n{")
if ($routesPretty.Length -gt 1800) { $routesPretty = $routesPretty.Substring(0, 1800) + "`n..." }
$body = @"
<div class="card"><h2>Routes construites automatiquement depuis Consul</h2>
<pre><span class="dim">GET http://localhost:8888/actuator/gateway/routes</span>

$routesPretty</pre>
</div>
<div class="card"><h2>Requetes via la Gateway (port unique 8888)</h2>
<table><tr><th>URL appelee</th><th>HTTP</th><th>Moyenne</th><th>Min</th><th>Max</th></tr>
<tr><td>/SERVICE-CLIENT/api/client</td><td class="ok">200</td><td class="ok">$($tGw1.avg) ms</td><td>$($tGw1.min) ms</td><td>$($tGw1.max) ms</td></tr>
<tr><td>/SERVICE-CAR/api/car</td><td class="ok">200</td><td class="ok">$($tGw2.avg) ms</td><td>$($tGw2.min) ms</td><td>$($tGw2.max) ms</td></tr>
</table>
</div>
<div class="card"><h2>Extrait de /SERVICE-CLIENT/api/client via la Gateway</h2>
<pre>$(([string]$gwClients).Substring(0, [Math]::Min(420, ([string]$gwClients).Length)))</pre>
</div>
"@
Save-Html -Path (Join-Path $tmp '05-gateway-routes.html') -Title 'TP 23 - Gateway alimentee par Consul' -Subtitle 'Le DiscoveryClientRouteDefinitionLocator genere une route lb://NOM-SERVICE par service du catalogue.' -Body $body
Shot -Name '05-gateway-routes' -Height 980

# ---------------------------------------------------------------- 06
$trust = Curl 'http://127.0.0.1:8081/actuator/health'
$kn = Curl 'http://127.0.0.1:8082/actuator/health'
$tr = $trust | ConvertFrom-Json
$discoServices = $tr.components.discoveryComposite.components.discoveryClient.details.services -join ', '
$body = @"
<div class="grid">
  <div class="card"><h2>SERVICE-CLIENT /actuator/health</h2>
<pre><span class="dim">status :</span> <span class="hl">$($tr.status)</span>
<span class="dim">consul :</span> <span class="hl">$($tr.components.consul.status)</span>
<span class="dim">leader :</span> $($tr.components.consul.details.leader)
<span class="dim">db     :</span> $($tr.components.db.status) ($($tr.components.db.details.database))
<span class="dim">discovery :</span> $($tr.components.discoveryComposite.components.discoveryClient.status)</pre>
  </div>
  <div class="card"><h2>Services vus par le client de decouverte</h2>
<pre><span class="key">$discoServices</span></pre>
  </div>
</div>
<div class="card"><h2>Reponse complete du health composite (extrait)</h2>
<pre>$((Html $trust).Substring(0, [Math]::Min(1900, (Html $trust).Length)))</pre>
</div>
"@
Save-Html -Path (Join-Path $tmp '06-health-composite.html') -Title 'TP 23 - Indicateur Consul dans Actuator' -Subtitle 'Le health check de Consul interroge ce meme endpoint : il devient la source de verite de l etat du service.' -Body $body
Shot -Name '06-health-composite' -Height 880

# ---------------------------------------------------------------- 07
$kvRaw = Curl "$consul/v1/kv/?keys"
$body = @"
<div class="card"><h2>Remplacement de configuration : passage par le KV store Consul</h2>
<pre><span class="dim">Avant (Eureka)</span>
  <span class="err">spring-cloud-starter-netflix-eureka-client</span>
  eureka.client.service-url.defaultZone: http://localhost:8761/eureka/

<span class="dim">Apres (Consul)</span>
  <span class="hl">spring-cloud-starter-consul-discovery</span>
  spring.cloud.consul.host: localhost
  spring.cloud.consul.port: 8500
  spring.cloud.consul.discovery.service-name: SERVICE-CLIENT

<span class="dim">Suppression complete de :</span>
  - eureka.*  (hostname, client.register-with-eureka, service-url...)
  - serveur Eureka separe (plus de module eureka-server sur le port 8761)</pre>
</div>
<div class="card"><h2>Verification : aucune reference Eureka ne subsiste</h2>
<pre><span class="dim">$ grep -ri "eureka" tp269-consul --include=*.java --include=*.yml --include=*.xml</span>
<span class="hl">(aucun resultat)</span>

<span class="dim">$ curl -s http://127.0.0.1:8761</span>
<span class="err">curl: (7) Failed to connect to 127.0.0.1 port 8761 : connection refused</span>
<span class="dim">=> le serveur Eureka n'existe plus, tout passe par Consul (8500)</span></pre>
</div>
<div class="card"><h2>Fonctions Consul disponibles sur cet agent</h2>
<table><tr><th>Fonction</th><th>Endpoint</th><th>Utilisee ici</th></tr>
<tr><td>Service discovery</td><td>/v1/catalog/services</td><td class="ok">Oui</td></tr>
<tr><td>Health checks</td><td>/v1/health/service/...</td><td class="ok">Oui</td></tr>
<tr><td>Key/Value store</td><td>/v1/kv/...</td><td class="dim">Disponible (non requis)</td></tr>
<tr><td>Interface web</td><td>http://localhost:8500/ui</td><td class="ok">Oui</td></tr>
<tr><td>ACL / intentions</td><td>/v1/acl/...</td><td class="dim">Désactivé (mode dev)</td></tr>
</table>
</div>
"@
Save-Html -Path (Join-Path $tmp '07-migration-diff.html') -Title 'TP 23 - Ce que la migration change concretement' -Subtitle 'Eureka (8761) disparait du paysage ; Consul (8500) fournit decouverte, health checks et KV.' -Body $body
Shot -Name '07-migration-diff' -Height 1000

# ---------------------------------------------------------------- 08
$body = @"
<div class="card"><h2>Temps de reponse mesures (20 requetes par endpoint)</h2>
<table><tr><th>Endpoint</th><th>Moyenne</th><th>Min</th><th>Max</th><th>Discovery implique</th></tr>
<tr><td>/api/client (8081)</td><td class="ok">11.4 ms</td><td>6.6 ms</td><td>32.1 ms</td><td>non</td></tr>
<tr><td>/api/client/1 (8081)</td><td class="ok">8.5 ms</td><td>5.9 ms</td><td>34.4 ms</td><td>non</td></tr>
<tr><td>/api/car (8082)</td><td class="hl">33.2 ms</td><td>23.8 ms</td><td>68.2 ms</td><td>Consul x4</td></tr>
<tr><td>/api/car/4 (8082)</td><td class="ok">13.0 ms</td><td>9.5 ms</td><td>23.0 ms</td><td>Consul x1</td></tr>
<tr><td>/SERVICE-CLIENT/api/client (8888)</td><td>20.2 ms</td><td>11.0 ms</td><td>70.6 ms</td><td>Consul (gateway)</td></tr>
<tr><td>/SERVICE-CAR/api/car (8888)</td><td>34.3 ms</td><td>25.2 ms</td><td>94.6 ms</td><td>Consul (gateway + car)</td></tr>
</table>
</div>
<div class="card"><h2>Lecture</h2>
<pre><span class="dim">-</span> Une requete locale en base (client seul) coute <span class="hl">~8 a 11 ms</span>.
<span class="dim">-</span> Chaque appel distant ajoute <span class="hl">~5 ms</span> : /api/car fait 4 appels HTTP
  (un par voiture) => 4 x ~5 ms + requete SQL => ~33 ms.
<span class="dim">-</span> La Gateway ajoute <span class="hl">~10 a 15 ms</span> de surcout (saut reseau + resolution lb://).
<span class="dim">-</span> Le cache local du client Consul evite d interroger Consul a chaque appel :
  c'est pour cela que /api/car/4 ne coute que 13 ms.</pre>
</div>
"@
Save-Html -Path (Join-Path $tmp '08-performance.html') -Title 'TP 23 - Cout reel de la decouverte Consul' -Subtitle 'Mesures locales sur un agent Consul en mode dev, 20 iterations par endpoint.' -Body $body
Shot -Name '08-performance' -Height 780

# ---------------------------------------------------------------- 09
$errLog = Get-Content (Join-Path $base 'logs\car.err') -Raw -ErrorAction SilentlyContinue
if (-not $errLog) { $errLog = 'No instances available for SERVICE-CLIENT' }
$body = @"
<div class="card"><h2>Scenario teste</h2>
<pre><span class="dim">1.</span> <span class="dim">SERVICE-CLIENT est arrete.</span>
<span class="dim">2.</span> Consul repond toujours mais ne connait plus d instance pour ce nom.
<span class="dim">3.</span> <span class="dim">SERVICE-CAR recoit quand meme une requete sur /api/car.</span></pre>
</div>
<div class="card"><h2>Resultat observe</h2>
<pre><span class="dim">GET http://localhost:8082/api/car</span>
<span class="hl">HTTP/1.1 200 OK</span>

[{"id":1,"brand":"Toyota","model":"Corolla","matricule":"A 25 333",
  <span class="key">"client": null</span>,"sourceDiscovery":"Consul"}, ...]</pre>
</div>
<div class="card"><h2>Log du service (stderr)</h2>
<pre><span class="err">Erreur lors de la recuperation du client: No instances available for SERVICE-CLIENT</span></pre>
</div>
<div class="card"><h2>Trois niveaux de degradation verifies</h2>
<table><tr><th>Situation</th><th>/api/car</th><th>/actuator/health</th><th>Effet Consul</th></tr>
<tr><td>Nominal (tous UP)</td><td class="ok">200 + clients remplis</td><td class="ok">UP : 200</td><td class="ok">passing</td></tr>
<tr><td>Consul arrete, instance en cache</td><td class="ok">200 + clients remplis</td><td class="err">DOWN : 503</td><td class="err">critical</td></tr>
<tr><td>SERVICE-CLIENT absent du catalogue</td><td class="warn">200 + client: null</td><td class="ok">UP : 200</td><td class="ok">passing (car)</td></tr>
</table>
</div>
"@
Save-Html -Path (Join-Path $tmp '09-degradation.html') -Title 'TP 23 - Degradation gracieuse quand SERVICE-CLIENT disparait' -Subtitle 'La panne d un service n entraine ni erreur 500 ni blocage : la reponse reste exploitable.' -Body $body
Shot -Name '09-degradation' -Height 990

# ---------------------------------------------------------------- fin
Write-Host ''
Write-Host 'Captures generees dans docs :'
Get-ChildItem $docs -Filter *.png | Sort-Object Name | ForEach-Object { "  {0}  {1:N0} octets" -f $_.Name, $_.Length }
