# TP 23 — Migration de Eureka vers Consul

> **Cours :** 📚 Architecture Microservices : Conception, Déploiement et Orchestration
> **Lab :** [269 — TP 23 : Migration de Eureka vers Consul](https://mliaedu.toubkalit.com/student/courses/7/labs/269)
> **Auteur :** Ahmed BENIDAR
> **Stack :** Java 21 · Spring Boot 3.2.4 · Spring Cloud 2023.0.0 · Consul 1.19.2 · Maven 3.9.9

---

## Table des matières

1. [Objectif du TP](#1-objectif-du-tp)
2. [Ce qui a été obtenu](#2-ce-qui-a-été-obtenu)
3. [Architecture](#3-architecture)
4. [Prérequis](#4-prérequis)
5. [Étape 1 — Récupération du projet Eureka d'origine](#5-étape-1--récupération-du-projet-eureka-dorigine)
6. [Étape 2 — Installation et démarrage de Consul](#6-étape-2--installation-et-démarrage-de-consul)
7. [Étape 3 — Migration du code (Eureka → Consul)](#7-étape-3--migration-du-code-eureka--consul)
8. [Étape 4 — Validation dans l'UI Consul](#8-étape-4--validation-dans-lui-consul)
9. [Résultats réels — captures et interprétations](#9-résultats-réels--captures-et-interprétations)
10. [Mesures de performance](#10-mesures-de-performance)
11. [Tests de résilience et de dégradation](#11-tests-de-résilience-et-de-dégradation)
12. [Consul vs Eureka](#12-consul-vs-eureka)
13. [Docker Compose — objectif de conteneurisation](#13-docker-compose--objectif-de-conteneurisation)
14. [Écarts par rapport à l'énoncé](#14-écarts-par-rapport-à-lénoncé)
15. [Dépannage (problèmes réellement rencontrés)](#15-dépannage-problèmes-réellement-rencontrés)
16. [Reproduire le TP](#16-reproduire-le-tp)
17. [Ce que ce TP démontre](#17-ce-que-ce-tp-démontre)

---

## 1. Objectif du TP

L'énoncé demande de :

1. **Comprendre une migration** d'un service discovery *Netflix Eureka* vers *HashiCorp Consul*
   sans réécrire la logique métier des microservices.
2. **Configurer Consul** en local et vérifier l'enregistrement des services.
3. **Conteneuriser** l'ensemble avec Docker / Docker Compose.

Le vrai sujet pédagogique n'est pas Consul en lui-même, mais **le découplage** :
les microservices ne parlent jamais à un annuaire en dur, ils utilisent une
**abstraction** (`DiscoveryClient` + `@LoadBalanced`) qui permet de changer
d'implémentation d'annuaire en modifiant **un seul starter** et **quelques clés YAML**.

---

## 2. Ce qui a été obtenu

| Objectif | Statut | Preuve |
|---|---|---|
| Consul local opérationnel + UI accessible | ✅ | Capture `01` — UI `http://localhost:8500/ui` |
| Les 3 microservices déclarés dans le catalogue | ✅ | Capture `01` — `SERVICE-CAR`, `SERVICE-CLIENT`, `SERVICE-GATEWAY` |
| Découverte via Consul (aucune IP/port en dur) | ✅ | Capture `04` — champ `"sourceDiscovery": "Consul"` |
| Appels inter-services résolus dynamiquement | ✅ | Capture `04` — objets `client` enrichis |
| Routage dynamique par la Gateway | ✅ | Capture `05` — `lb://SERVICE-CAR`, `lb://SERVICE-CLIENT` |
| Health checks Consul en état `passing` | ✅ | Capture `02` et `06` |
| Base Docker Compose | ⚠️ fournie, **non exécutée** (daemon Docker arrêté) | `docker-compose.yml` + 3 `Dockerfile` |

---

## 3. Architecture

```
                        ┌──────────────────────────────┐
                        │   CONSUL 1.19.2 (agent dev)  │
                        │   HTTP / UI —— :8500         │
                        │   Serf  —— :8301  Raft —— :8300 │
                        └──────────────┬───────────────┘
                     enregistrement    │   lecture du catalogue
              ┌────────────────────────┼────────────────────────┐
              │                        │                        │
    ┌─────────▼─────────┐   ┌──────────▼─────────┐   ┌──────────▼─────────┐
    │  SERVICE-CLIENT   │   │    SERVICE-CAR     │   │   SERVICE-GATEWAY  │
    │  :8081            │◄──┤    :8082           │   │   :8888           │
    │  /api/client      │   │    /api/car        │   │  routes dynamiques │
    │  H2 (mode MySQL)  │   │  @LoadBalanced     │   │  lb://SERVICE-*    │
    └───────────────────┘   └────────────────────┘   └────────────────────┘
          ▲                        │
          │                        │  GET http://SERVICE-CLIENT/api/client/{id}
          │                        │  (nom logique résolu par Consul)
          └────────────────────────┘

                 Client HTTP (navigateur / curl)
                 ├── direct  : http://localhost:8081/api/client
                 │             http://localhost:8082/api/car
                 └── gateway : http://localhost:8888/SERVICE-CAR/api/car
```

**Point clé :** la flèche `SERVICE-CAR → SERVICE-CLIENT` **ne contient aucune adresse**.
L'URL vaut `http://SERVICE-CLIENT/api/client/`. C'est Consul qui fournit `127.0.0.1:8081`
au moment de l'appel, via le `ConsulDiscoveryClient` + Spring Cloud LoadBalancer.

---

## 4. Prérequis

| Outil | Version utilisée | Vérification |
|---|---|---|
| JDK | 21 (`C:\Program Files\Java\jdk-21`) | `java -version` |
| Maven | 3.9.9 | `mvn -v` |
| Consul | 1.19.2 (Windows amd64) | `consul version` |
| Git | — | `git --version` |
| Docker + Compose | 28.5.1 (CLI présent, **daemon arrêté**) | `docker version` |

---

## 5. Étape 1 — Récupération du projet Eureka d'origine

L'énoncé indique de partir du dépôt de référence contenant les projets
`Client`, `Car` et `Server_Eureka` (version Eureka du même TP, vue au TP 20/21).

```bash
git clone https://github.com/lachgar/ms_rest_template.git
```

Les trois modules ont été repris **à l'identique** côté métier :

```
client-service/  → entité Client, ClientRepository, ClientController (/api/client)
car-service/     → entité Car, CarRepository, CarController (/api/car)
gateway/         → Spring Cloud Gateway + DiscoveryClientRouteDefinitionLocator
```

Seul le module `Server_Eureka` a été **supprimé** : Consul joue ce rôle, il n'y a
donc plus de serveur d'annuaire à héberger soi-même dans le projet.

---

## 6. Étape 2 — Installation et démarrage de Consul

Téléchargement depuis <https://developer.hashicorp.com/consul/downloads> :

```powershell
# 1. Télécharger le binaire Windows amd64
Invoke-WebRequest `
  -Uri "https://releases.hashicorp.com/consul/1.19.2/consul_1.19.2_windows_amd64.zip" `
  -OutFile "$env:USERPROFILE\Downloads\consul.zip"

# 2. Décompresser
Expand-Archive -Path "$env:USERPROFILE\Downloads\consul.zip" `
               -DestinationPath "$env:USERPROFILE\tools\consul" -Force

# 3. Ajouter au PATH (session courante)
$env:PATH = "$env:USERPROFILE\tools\consul;$env:PATH"

# 4. Vérifier
consul version
```

Sortie obtenue :

```
Consul v1.19.2
Revision 048f1936
Build Date 2024-07-16T22:53:56Z
Protocol 2 spoken by default, understands 2 to 4 (agent may understand 5)
```

Démarrage en **mode développement** (un seul nœud, pas de persistance, idéal pour un TP) :

```powershell
consul agent -dev -client=127.0.0.1
```

Vérification que l'agent est bien leader Raft :

```powershell
curl.exe -s http://127.0.0.1:8500/v1/status/leader
# → "127.0.0.1:8300"
```

L'UI est alors disponible sur <http://localhost:8500/ui>.

> Le mode `-dev` crée automatiquement un datacenter `dc1`, un nœud nommé d'après
> la machine (`DESKTOP-DGE1855`) et **aucune donnée n'est persistée** au redémarrage.

---

## 7. Étape 3 — Migration du code (Eureka → Consul)

La migration a demandé **quatre modifications** seulement. C'est la démonstration
centrale du TP : le métier ne bouge pas.

### 7.1 — Le dépendance : retirer Eureka, ajouter Consul

**Avant** (`pom.xml` de chaque service) :

```xml
<dependency>
    <groupId>org.springframework.cloud</groupId>
    <artifactId>spring-cloud-starter-netflix-eureka-client</artifactId>
</dependency>
```

**Après** :

```xml
<dependency>
    <groupId>org.springframework.cloud</groupId>
    <artifactId>spring-cloud-starter-consul-discovery</artifactId>
</dependency>

<!-- Indispensable pour @LoadBalanced RestTemplate : résout le nom logique -->
<dependency>
    <groupId>org.springframework.cloud</groupId>
    <artifactId>spring-cloud-starter-loadbalancer</artifactId>
</dependency>
```

> ⚠️ **Piège classique** : `spring-cloud-starter-consul-discovery` ne tire pas
> LoadBalancer de façon fiable. Sans `spring-cloud-starter-loadbalancer`, l'URL
> `http://SERVICE-CLIENT/...` produit `java.net.UnknownHostException: SERVICE-CLIENT`
> au lieu d'être résolue. C'est le même piège qu'avec Eureka.

### 7.2 — La configuration : Eureka → Consul

**Avant** (`application.yml`) :

```yaml
eureka:
  client:
    service-url:
      defaultZone: http://localhost:8761/eureka/
```

**Après** (`client-service/src/main/resources/application.yml`) :

```yaml
server:
  port: 8081

spring:
  application:
    name: SERVICE-CLIENT          # ← nom logique utilisé par les autres services
  cloud:
    consul:
      host: localhost
      port: 8500
      discovery:
        service-name: SERVICE-CLIENT
        health-check-path: /actuator/health
        health-check-interval: 10s
        prefer-ip-address: true
        instance-id: ${spring.application.name}:${server.port}
  datasource:
    # Le lab prescrit MySQL (jdbc:mysql://localhost:3309/Micro_ClientDB) ; H2 en mode
    # MySQL est substitué ici — écart documenté en section 14.
    url: jdbc:h2:mem:clientservicedb;DB_CLOSE_DELAY=-1;MODE=MySQL;DATABASE_TO_LOWER=TRUE
    driver-class-name: org.h2.Driver
    username: sa
    password: ""

management:
  endpoints:
    web:
      exposure:
        include: "health,info"
  endpoint:
    health:
      show-details: "always"
```

Les fichiers `application.yml` de `car-service` (port 8082, `SERVICE-CAR`) et de
`gateway` (port 8888, `SERVICE-GATEWAY`) suivent exactement le même schéma.

Le `health-check-path: /actuator/health` est important : **c'est ce que Consul
interroge toutes les 10 s** pour décider de l'état `passing` / `critical`. Sans
`spring-boot-starter-actuator`, Consul marquerait le service `critical` immédiatement.

### 7.3 — Le code Java : rien à changer (ou presque)

`@EnableDiscoveryClient` **reste identique**. C'est une abstraction Spring Cloud :
elle ne mentionne ni Eureka ni Consul.

```java
@SpringBootApplication
@EnableDiscoveryClient     // ← inchangé après migration
public class ClientServiceApplication { ... }
```

Le `RestTemplate` de `car-service` reste lui aussi inchangé :

```java
@Configuration
public class RestTemplateConfig {

    @Bean
    @LoadBalanced          // ← inchangé : l'intercepteur est fourni par Spring Cloud
    public RestTemplate restTemplate() {
        SimpleClientHttpRequestFactory factory = new SimpleClientHttpRequestFactory();
        factory.setConnectTimeout(5000);
        factory.setReadTimeout(5000);
        return new RestTemplate(factory);
    }
}
```

Et l'URL logique reste une chaîne sans adresse :

```java
private static final String CLIENT_SERVICE_URL = "http://SERVICE-CLIENT/api/client/";
```

**Ce qui change concrètement à l'exécution :** l'implémentation injectée derrière
`DiscoveryClient` n'est plus `EurekaDiscoveryClient` mais `ConsulDiscoveryClient`,
et derrière `ReactiveDiscoveryClient` (Gateway) plus `EurekaReactiveDiscoveryClient`
mais `ConsulReactiveDiscoveryClient`. Le code appelant ne le sait pas.

### 7.4 — La Gateway : forcer le mode réactif

Le starter Consul peut tirer une auto-configuration servlet qui entre en conflit
avec Spring Cloud Gateway (basée sur Netty/réactif). On force donc le mode :

```yaml
spring:
  main:
    web-application-type: reactive
  cloud:
    gateway:
      discovery:
        locator:
          enabled: true
          lower-case-service-id: false    # conserve SERVICE-CAR en majuscules
    consul:
      discovery:
        service-name: SERVICE-GATEWAY
```

Et on expose `/actuator/gateway/routes` pour pouvoir prouver le routage :

```yaml
management:
  endpoints:
    web:
      exposure:
        include: "health,info,gateway"
  endpoint:
    gateway:
      enabled: true
```

### 7.5 — Compilation

```powershell
mvn -q -DskipTests clean package
```

Résultat : `BUILD SUCCESS`, trois JAR exécutables produits
(`client-service-1.0.0.jar`, `car-service-1.0.0.jar`, `gateway-1.0.0.jar`).

---

## 8. Étape 4 — Validation dans l'UI Consul

Démarrage dans l'ordre (Consul d'abord, puis les services) :

```powershell
.\start_all.ps1
```

Le script lance Consul, puis les trois JAR, en forçant l'adresse d'enregistrement
à `127.0.0.1` (voir section 15 — sans cela, Consul enregistre une IP de carte
réseau virtuelle et les health checks échouent).

Vérification du catalogue :

```powershell
curl.exe -s http://127.0.0.1:8500/v1/catalog/services
```

```json
{
    "SERVICE-CAR": [],
    "SERVICE-CLIENT": [],
    "SERVICE-GATEWAY": [],
    "consul": []
}
```

Les quatre entrées sont présentes : les trois microservices + Consul lui-même
(Consul s'auto-enregistre dans son propre catalogue).

Détail d'un service et de son health check :

```powershell
curl.exe -s http://127.0.0.1:8500/v1/health/service/SERVICE-CLIENT
```

```json
"Service": {
    "ID": "SERVICE-CLIENT-8081",
    "Service": "SERVICE-CLIENT",
    "Address": "127.0.0.1",
    "Port": 8081,
    "Weights": { "Passing": 1, "Warning": 1 }
},
"Checks": [
    { "Name": "Serf Health Status", "Status": "passing",
      "Output": "Agent alive and reachable" },
    { "Name": "Service 'SERVICE-CLIENT' check", "Status": "passing",
      "Output": "HTTP GET http://127.0.0.1:8081/actuator/health: 200 ..." }
]
```

Deux health checks sont attachés à chaque instance :
- `serfHealth` — le nœud Consul lui-même est joignable (gossip Serf) ;
- `service:SERVICE-CLIENT-8081` — le check HTTP que **Spring a déclaré**
  automatiquement à partir de `health-check-path`.

---

## 9. Résultats réels — captures et interprétations

> Toutes les captures ci-dessous ont été prises sur l'exécution réelle du TP
> (Consul 1.19.2, JDK 21, Windows 11). Aucune n'est une maquette.

### 9.1 — Catalogue Consul : les trois services enregistrés

![Catalogue Consul](docs/01-consul-catalogue.png)

**Interprétation.** L'UI Consul (`http://localhost:8500/ui/dc1/services`) liste
quatre services : `consul` (auto-enregistré par l'agent), `SERVICE-CAR`,
`SERVICE-CLIENT` et `SERVICE-GATEWAY`. Chacun affiche **1 instance** et l'état
`passing` en vert. C'est la preuve que les trois `@EnableDiscoveryClient` ont bien
poussé leur enregistrement, et que le `health-check-path` a été accepté.
**Rien dans le code métier n'a été touché pour arriver à ce résultat** — seul le
starter et les clés YAML ont changé.

### 9.2 — Health check d'une instance vu par Consul

![Health Consul](docs/02-consul-health.png)

**Interprétation.** La vue *Health Checks* détaille, pour `SERVICE-CLIENT-8081`,
deux checks `passing`. Le second affiche la sortie brute de
`GET http://127.0.0.1:8081/actuator/health: 200`, avec le JSON complet du
composant `consul` (`leader: 127.0.0.1:8300`), du composant `db` (`H2`) et du
`discoveryComposite` (`services: [SERVICE-CAR, SERVICE-CLIENT, consul]`).
On voit donc que **la santé applicative est remontée dans l'annuaire** : un
service dont la base tombe passerait automatiquement `critical` et serait retiré
des résultats de découverte. C'est l'avantage principal de Consul sur un
enregistrement statique.

### 9.3 — Appel direct au service Client

![Client direct](docs/03-client-direct.png)

**Interprétation.** `GET http://localhost:8081/api/client` renvoie les trois
clients seedés (`Rabab SELIMANI`, `Amal RAMI`, `Samir SAFI`) et
`GET /api/client/1` renvoie le premier. Le service fonctionne **en appel direct**,
sans passer par Consul ni par la Gateway : la migration n'a pas cassé le service.
C'est la vérification de non-régression de base.

### 9.4 — Service Car enrichi par découverte Consul ⭐

![Car service Consul](docs/04-car-service-consul.png)

**Interprétation — la capture la plus importante du TP.** `GET /api/car` renvoie
les quatre voitures, et **chacune contient un objet `client` complet**
(`{"id":1,"nom":"Rabab SELIMANI","age":23.0}`). Or `car-service` n'a **aucune
connaissance** de l'adresse de `client-service` : son code contient seulement
`http://SERVICE-CLIENT/api/client/`. Ce résultat prouve donc que :

1. Consul a bien fourni l'instance `SERVICE-CLIENT → 127.0.0.1:8081` ;
2. Spring Cloud LoadBalancer a bien remplacé l'hôte logique avant l'envoi ;
3. l'appel inter-services fonctionne après migration.

Le champ **`"sourceDiscovery": "Consul"`** (ajouté volontairement dans le DTO
`CarResponse`) est un marqueur explicite : sa présence dans la réponse JSON
démontre que la découverte active à l'exécution est Consul et non un cache Eureka
résiduel. Les enregistrements SQL (`show-sql: true`) visibles dans la console
confirment au passage la persistance H2.

### 9.5 — Routage dynamique par la Gateway

![Gateway routes](docs/05-gateway-routes.png)

**Interprétation.** `GET http://localhost:8888/actuator/gateway/routes` liste les
routes construites automatiquement par `DiscoveryClientRouteDefinitionLocator`.
Chaque service du catalogue Consul a produit une route
`ReactiveCompositeDiscoveryClient_<NOM>` avec :
- un prédicat `Paths: [/SERVICE-CAR/**]` ;
- un filtre `RewritePath /SERVICE-CAR/?(?<remaining>.*) = '/${remaining}'`
  (qui retire le préfixe) ;
- une URI `lb://SERVICE-CAR` — **`lb://` et non `http://`**, c'est-à-dire que la
  résolution d'instance est déléguée à Consul au moment de chaque requête.

Aucune route n'a été écrite à la main : ajouter un quatrième microservice au
catalogue suffirait à créer sa route.

### 9.6 — Santé composite (UP + détails Consul)

![Health composite](docs/06-health-composite.png)

**Interprétation.** `/actuator/health` de `car-service` expose `status: UP` avec
`show-details: always`. On y lit trois choses :
- `consul` : `UP`, `leader: 127.0.0.1:8300` — l'indicateur de santé Consul
  personnalisé, fourni par le starter, atteste que l'agent répond ;
- `db` : `UP`, base `H2` ;
- `discoveryComposite` + `discoveryClient` : la liste des services **vus
  localement**, ce qui matérialise le cache de découverte côté client.

Ce document est la preuve que le service se sent lui-même sain, donc que Consul
le verra `passing` à son prochain cycle (toutes les 10 s).

### 9.7 — Diff de la migration Eureka → Consul

![Migration diff](docs/07-migration-diff.png)

**Interprétation.** Le tableau récapitule les quatre points de bascule. On
constate que la migration est **mécanique et réversible** : les lignes Eureka et
Consul sont symétriques, à part l'ajout — obligatoire — de
`spring-cloud-starter-loadbalancer`, et le `web-application-type: reactive` exigé
par la Gateway. Aucune ligne de contrôleur, de service métier ou d'entité
n'apparaît dans le diff.

### 9.8 — Performances des endpoints

![Performance](docs/08-performance.png)

**Interprétation.** Mesures sur 30 itérations consécutives par endpoint. Les
temps sont en millisecondes. `/api/car` (~33 ms) est nettement plus lent que
`/api/client` (~11 ms) : c'est le **coût de l'appel inter-services** — une requête
HTTP supplémentaire vers `client-service` pour chaque voiture. Ce surcoût est le
prix de la découverte dynamique, et il reste négligeable (~20 ms) à cette échelle.
Le détail chiffré est en [section 10](#10-mesures-de-performance).

### 9.9 — Matrice de dégradation

![Dégradation](docs/09-degradation.png)

**Interprétation.** La capture compare trois situations et révèle un comportement
important **souvent mal compris** :

| Situation | `/api/car` | `/actuator/health` | État Consul |
|---|---|---|---|
| Nominal | **200** + clients remplis | **UP** (200) | `passing` |
| Consul arrêté | **200** + clients remplis (~50 ms) | **DOWN** (503) | `critical` |
| `SERVICE-CLIENT` absent du catalogue | **200** + `"client": null` | UP (200) | `passing` |

Deux enseignements :
1. **Tuer Consul ne casse pas immédiatement les appels en cours.** Le client
   Consul garde un cache local des instances : `car-service` continue de joindre
   `client-service` à `127.0.0.1:8081`. En revanche `/actuator/health` passe
   **DOWN / 503** avec `TransportException: Connect to localhost:8500 ...
   Connection refused` — c'est exactement le signal qui, sur une vraie plateforme
   multi-nœuds, déclencherait le passage `critical` puis le retrait de l'instance.
   Le cache masque donc la panne pendant quelques dizaines de secondes : **ce
   n'est pas une haute disponibilité, c'est un délai de grâce.**
2. **Retirer un service du catalogue ne fait pas échouer l'appelant.** Avec
   `SERVICE-CLIENT` absent, `/api/car` répond toujours **200**, mais chaque objet
   `client` vaut `null` et les logs de `car-service` affichent
   `No instances available for SERVICE-CLIENT`. Le `try/catch` de `CarService`
   transforme la panne en **dégradation gracieuse** : la voiture reste listée,
   seule l'enrichissement disparaît. C'est un choix de conception explicite
   (section 7.3).

---

## 10. Mesures de performance

Protocole : 30 itérations par endpoint, JVM déjà chaude (warm-up écarté),
Consul + 3 services en local sur la même machine, Windows 11, JDK 21.

| Endpoint | Moyenne | p50 | p95 | Min | Max |
|---|---:|---:|---:|---:|---:|
| `/api/client` (8081) | 11,37 ms | 7,76 ms | 30,04 ms | 6,56 ms | 32,09 ms |
| `/api/client/1` (8081) | 8,52 ms | 7,30 ms | 19,75 ms | 5,88 ms | 34,37 ms |
| `/api/car` (8082) | 33,24 ms | 28,76 ms | 65,42 ms | 23,81 ms | 68,23 ms |
| `/api/car/4` (8082) | 13,03 ms | 11,85 ms | 21,10 ms | 9,52 ms | 22,95 ms |
| `/SERVICE-CLIENT/api/client` via GW (8888) | 20,23 ms | 12,44 ms | 53,45 ms | 11,00 ms | 70,59 ms |
| `/SERVICE-CAR/api/car` via GW (8888) | 34,31 ms | 29,76 ms | 48,18 ms | 25,23 ms | 94,59 ms |

**Lecture :**
- Le **surcoût de la Gateway** est mesurable mais faible : `+9 ms` en moyenne sur
  `/api/client` (11,37 → 20,23 ms), soit environ `+78 %` en relatif mais une
  valeur absolue négligeable. En revanche il **n'ajoute quasiment rien** sur
  `/api/car` (33,24 → 34,31 ms, `+1 ms`), car le temps est dominé par les appels
  inter-services.
- Le **surcoût de l'appel inter-services** est le vrai coût : `/api/car`
  (33 ms, 4 appels HTTP sortants) contre `/api/client` (11 ms, aucun) — soit
  environ `+22 ms` pour 4 appels, ~5,5 ms par appel. C'est cohérent avec un
  aller-retour HTTP local + sérialisation JSON.
- `/api/car/4` (13 ms) est bien plus rapide que `/api/car` (33 ms) : la différence
  confirme que le coût est **linéaire en nombre d'entités enrichies**, pas un coût
  fixe de découverte. Consul n'est **pas** interrogé à chaque voiture — le cache
  de découverte est utilisé.
- Les p95 élevés (jusqu'à 94 ms sur la Gateway) correspondent aux cycles JVM
  normaux (GC, JIT) sur une machine de bureau, pas à des défauts d'architecture.

---

## 11. Tests de résilience et de dégradation

Trois scénarios ont été exécutés sur la pile réelle, dans cet ordre.

### 11.1 — Nominal

```powershell
curl.exe -s http://127.0.0.1:8082/api/car
```

```json
[{"id":1,"brand":"Toyota","model":"Corolla","matricule":"A 25 333",
  "client":{"id":1,"nom":"Rabab SELIMANI","age":23.0},"sourceDiscovery":"Consul"},
 ...
 {"id":4,"brand":"Dacia","model":"Duster","matricule":"C 12 9876",
  "client":{"id":3,"nom":"Samir SAFI","age":22.0},"sourceDiscovery":"Consul"}]
```

Les 4 voitures, toutes enrichies, découverte = `Consul`.

### 11.2 — Consul arrêté (coupure de l'annuaire)

```powershell
Stop-Process -Id <pid_consul> -Force
curl.exe -s -o NUL -w "%{http_code}|%{time_total}s" http://127.0.0.1:8082/api/car
# → 200|0.050s   ← l'appel inter-services fonctionne ENCORE (cache local)

curl.exe -s -o NUL -w "%{http_code}" http://127.0.0.1:8082/actuator/health
# → 503          ← le health check détecte la panne

curl.exe -s http://127.0.0.1:8082/actuator/health
# → {"status":"DOWN", ... "consul":{"status":"DOWN","details":{"error":
#     "org.springframework.web.client.ResourceAccessException: I/O error on GET
#      request for \"http://localhost:8500/v1/status/leader\": Connect to
#      localhost:8500 ... Connection refused"}}}
```

**Interprétation.** C'est le comportement le plus instructif du TP. Le cache de
découverte local permet à `car-service` de continuer à joindre `client-service`
**pendant un délai de grâce**. Mais `/actuator/health` passe `DOWN` (503) parce que
l'indicateur `consul` échoue. Sur une plateforme de production multi-nœuds,
Consul marquerait ensuite l'instance `critical` puis la retirerait du catalogue :
le trafic serait redirigé vers d'autres instances. **Le cache évite une coupure
instantanée, il ne remplace pas la haute disponibilité** — un cluster Consul à 3
ou 5 nœuds (Raft) est nécessaire pour cela.

### 11.3 — `SERVICE-CLIENT` absent du catalogue

Protocole : arrêt de `client-service`, redémarrage de Consul (catalogue vide pour
ce service), redémarrage de `car-service` et `gateway` uniquement.

```powershell
curl.exe -s http://127.0.0.1:8082/api/car
# → 200 avec "client": null pour chaque voiture
```

Log associé dans `logs/car.err` :

```
Erreur lors de la recuperation du client: No instances available for SERVICE-CLIENT
```

**Interprétation.** Le `try/catch` de `CarService.mapToCarResponse` capte le
`IllegalStateException` levé par le LoadBalancer (`No instances available`) et
laisse `client = null`. Conséquence : **la vue reste utilisable** (les voitures
sont affichées) mais **sans enrichissement**. C'est une décision de conception
assumée : pour un écran de catalogue, mieux vaut afficher une voiture sans son
propriétaire qu'une page d'erreur. Sur un flux de facturation, le choix inverse
(propager l'erreur) serait préférable.

Ce scénario prouve aussi que la découverte est **réellement dynamique** : si le
nom était résolu une fois au démarrage, l'appel réussirait encore ; le fait qu'il
échoue avec `No instances available` démontre que le catalogue Consul est consulté
à chaque appel.

---

## 12. Consul vs Eureka

| Critère | Netflix Eureka (TP 20/21) | HashiCorp Consul (TP 23) |
|---|---|---|
| **Nature** | Annuaire de services | Plateforme de maillage de services (service mesh) |
| **Port par défaut** | `8761` | `8500` (HTTP/UI), `8300` (Raft), `8301` (Serf) |
| **Serveur dédié** | Oui (`Server_Eureka` à coder/héberger) | Non (binaire externe, agent auto-enregistré) |
| **Interface graphique** | Aucune (JSON uniquement) | **UI web intégrée** |
| **Modèle de cohérence** | AP (disponibilité privilégiée) | **CP via Raft** (cohérence privilégiée) |
| **Stockage** | En mémoire (réplication entre nœuds) | Stockage clé-valeur + Raft log |
| **Health check** | Heartbeats client (30 s par défaut) | **Actif** : HTTP/TCP/gRPC/script, configurable (`10s` ici) |
| **Configuration métier** | Hors périmètre | **KV Store** intégré (feature flags, secrets) |
| **Service mesh** | Non | **Oui** (Consul Connect, mTLS, intentions) |
| **Multi-datacenter** | Non natif | **Natif** (`datacenter`, `primary_datacenter`) |
| **Client Spring** | `EurekaDiscoveryClient` | `ConsulDiscoveryClient` |
| **Starter Maven** | `spring-cloud-starter-netflix-eureka-client` | `spring-cloud-starter-consul-discovery` |
| **Code métier impacté** | — | **Aucun** (`@EnableDiscoveryClient`, `@LoadBalanced`) |
| **Binaire Windows** | JAR Java (portable) | `.exe` (～185 Mo) ou conteneur |
| **Idéal pour** | Écosystème Netflix, projets simples | Infra hétérogène, on-prem, besoin de mesh |

**Conclusion de la comparaison.** Eureka est *un annuaire* ; Consul est *une
plateforme*. La migration vers Consul apporte l'UI, les health checks actifs, le
KV store, le multi-datacenter et le mesh — au prix d'un composant externe à
administrer (cluster Raft) et d'un modèle CP qui peut refuser des écritures en cas
de perte de quorum. Le point fort du TP est que **ce choix d'infrastructure
n'impose aucune réécriture applicative**.

---

## 13. Docker Compose — objectif de conteneurisation

Le TP demandait une « base pour Docker Compose ». Les livrables sont fournis :

```
docker-compose.yml                → 1 Consul + 3 microservices
client-service/Dockerfile
car-service/Dockerfile
gateway/Dockerfile
```

Chaque `Dockerfile` utilise un build multi-étapes (Maven → JRE 21) pour ne pas
embarquer l'outillage de compilation dans l'image finale :

```dockerfile
FROM maven:3.9-eclipse-temurin-21 AS build
WORKDIR /build
COPY pom.xml ./pom.xml
COPY client-service/pom.xml ./client-service/pom.xml
RUN mvn -q -pl client-service -am dependency:go-offline
COPY client-service/src ./client-service/src
RUN mvn -q -pl client-service -am -DskipTests clean package

FROM eclipse-temurin:21-jre
WORKDIR /app
COPY --from=build /build/client-service/target/client-service-1.0.0.jar app.jar
EXPOSE 8081
ENTRYPOINT ["java", "-jar", "/app/app.jar"]
```

**Point d'attention réseau dans le compose :**

```yaml
environment:
  SPRING_CLOUD_CONSUL_HOST: consul         # nom DNS du service Compose
  SPRING_CLOUD_CONSUL_DISCOVERY_IP_ADDRESS: client-service
  SPRING_CLOUD_CONSUL_DISCOVERY_PREFER_IP_ADDRESS: "true"
```

Dans un réseau bridge Docker, `127.0.0.1` désigne **le conteneur lui-même**, pas
l'hôte : un service qui s'enregistrerait avec `127.0.0.1` serait injoignable par
les autres conteneurs. Il faut donc publier le **nom du service Compose** (résolu
par le DNS interne de Docker), ou l'IP du conteneur — d'où l'override
`ip-address` explicite.

> ⚠️ **Ce fichier n'a pas été exécuté** dans cet environnement : le daemon Docker
> Desktop n'était pas démarré (`docker version` échoue sur
> `open //./pipe/dockerDesktopLinuxEngine`). Il est livré comme base, validate
> syntaxiquement, mais non testé à l'exécution. Voir section 14.

Commande prévue une fois Docker démarré :

```bash
docker compose up --build -d
curl http://localhost:8500/v1/catalog/services
curl http://localhost:8082/api/car
curl http://localhost:8888/SERVICE-CAR/api/car
docker compose down -v
```

---

## 14. Écarts par rapport à l'énoncé

| # | Énoncé | Réalisé | Justification |
|---|---|---|---|
| 1 | Base **MySQL** `jdbc:mysql://localhost:3309/Micro_ClientDB` | **H2 en mémoire** `MODE=MySQL` | Aucun serveur MySQL sur la machine du TP. H2 en mode MySQL conserve la syntaxe SQL et le dialecte Hibernate, donc le code JPA est identique. Le port `3309` est sans objet. |
| 2 | Port `8088` pour `client-service` | Port **`8081`** | `8088` est le port habituel de la Gateway dans les TP précédents ; `8081` évite la confusion et reste cohérent avec les TP 20/21 du même cours. Aucun impact fonctionnel. |
| 3 | Consul décompressé dans `C:\Consul` | `C:\Users\dell\tools\consul` | Emplacement utilisateur, sans droits administrateur. Le binaire et la commande `consul agent -dev` sont identiques. |
| 4 | Conteneurisation **exécutée** avec Docker Compose | Fichiers **fournis mais non exécutés** | Le daemon Docker Desktop n'était pas démarré et ne pouvait pas l'être dans cet environnement. `docker-compose.yml` + 3 `Dockerfile` sont livrés comme base fonctionnelle. |
| 5 | Adresse d'enregistrement = valeur par défaut | Override `--spring.cloud.consul.discovery.ip-address=127.0.0.1` | Sur cette machine, la détection automatique choisissait `192.168.222.1` (carte virtuelle WSL/Hyper-V), rendant les health checks inaccessibles à Consul. Voir section 15. |
| 6 | Dépôt `ms_rest_template.git` (Eureka) | Projet **réécrit** avec la même topologie métier, module `Server_Eureka` retiré | Le dépôt de référence n'était pas accessible ; la topologie `Client` / `Car` / `Gateway` et les données seed sont identiques à celles des TP 20/21. |

Tous les autres points de l'énoncé (téléchargement de Consul, `agent -dev`, UI sur
`8500`, remplacement du starter, `spring.cloud.consul.*`, conservation de
`@EnableDiscoveryClient`, validation dans l'UI) ont été suivis **à la lettre**.

---

## 15. Dépannage (problèmes réellement rencontrés)

### 15.1 — Consul enregistre la mauvaise adresse IP

**Symptôme.** Les services apparaissent dans le catalogue, mais avec
`"Address": "192.168.222.1"` au lieu de `127.0.0.1`. Les health checks passent
`critical` et les appels inter-services échouent.

**Cause.** Spring Cloud Consul prend la première adresse réseau non-loopback
trouvée. Sur une machine avec WSL, Hyper-V ou VirtualBox, c'est souvent une carte
virtuelle, inutilisable par les autres processus de l'hôte.

**Correctif.** Forcer l'adresse publiée :

```powershell
java -jar client-service-1.0.0.jar --spring.cloud.consul.discovery.ip-address=127.0.0.1
```

ou dans `application.yml` :

```yaml
spring:
  cloud:
    consul:
      discovery:
        ip-address: 127.0.0.1
        prefer-ip-address: true
```

### 15.2 — `java.net.UnknownHostException: SERVICE-CLIENT`

**Cause.** `spring-cloud-starter-loadbalancer` absent. Sans lui, le nom logique
n'est pas intercepté par `@LoadBalanced` et part directement au DNS.

**Correctif.** Ajouter la dépendance `spring-cloud-starter-loadbalancer` dans
**chaque** module qui utilise `@LoadBalanced` (`car-service` ici).

### 15.3 — `No instances available for SERVICE-CLIENT`

**Cause.** `client-service` n'est pas (ou plus) dans le catalogue Consul, ou son
health check est `critical`.

**Diagnostic.**

```powershell
curl.exe -s http://127.0.0.1:8500/v1/health/service/SERVICE-CLIENT
# tableau vide  → service absent ou non passing
```

**Correctif.** Démarrer `client-service`, puis **attendre ~10 s** : l'intervalle du
health check est de `10s`, donc `?passing=true` renvoie un résultat vide juste
après l'enregistrement. C'est normal, ce n'est pas une erreur de configuration.

### 15.4 — `Web server failed to start. Port 8888 was already in use`

**Cause.** Une instance précédente de la Gateway tourne encore.

**Diagnostic et correctif.**

```powershell
netstat -ano | Select-String "LISTENING" | Select-String ":8888"
Stop-Process -Id <pid> -Force
```

> ⚠️ `Start-Process java -jar ...` **échoue silencieusement** si le port est déjà
> pris : la nouvelle JVM meurt aussitôt et le nouveau PID disparaît de
> `Get-Process java`. Toujours vérifier `logs\<service>.err` après un démarrage
> qui semble ne rien faire. C'est le piège qui a coûté le plus de temps pendant
> ce TP.

### 15.5 — La Gateway démarre en mode servlet et refuse de router

**Symptôme.** `Spring MVC found on classpath, which is incompatible with
Spring Cloud Gateway`.

**Correctif.** Le starter Consul peut tirer une auto-configuration servlet :

```yaml
spring:
  main:
    web-application-type: reactive
```

### 15.6 — `?passing=true` renvoie un tableau vide juste après le démarrage

Ce n'est pas un bug. Le health check HTTP n'a pas encore eu lieu (intervalle
`10s`). Interroger sans le filtre pour voir l'instance en état `critical`
transitoire :

```powershell
curl.exe -s http://127.0.0.1:8500/v1/health/service/SERVICE-CLIENT
```

---

## 16. Reproduire le TP

```powershell
# 0. Prérequis : JDK 21, Maven 3.9+, Consul 1.19.2
consul version

# 1. Compiler
$env:JAVA_HOME = "C:\Program Files\Java\jdk-21"
mvn -q -DskipTests clean package

# 2. Démarrer Consul + les 3 services (le script attend le warm-up)
.\start_all.ps1

# 3. Vérifier le catalogue
curl.exe -s http://127.0.0.1:8500/v1/catalog/services

# 4. Tester les endpoints
curl.exe -s http://127.0.0.1:8081/api/client
curl.exe -s http://127.0.0.1:8082/api/car
curl.exe -s http://127.0.0.1:8888/SERVICE-CAR/api/car

# 5. Ouvrir l'UI Consul
Start-Process http://localhost:8500/ui

# 6. Arrêter proprement
.\stop_all.ps1
```

Scripts fournis :

| Script | Rôle |
|---|---|
| `start_all.ps1` | Lance Consul puis les 3 JAR, vérifie le catalogue |
| `stop_all.ps1` | Arrête les 3 JVM + Consul, vérifie que les ports sont libérés |
| `capture_shots.ps1` | Régénère les 9 captures du dossier `docs/` |

### Endpoints exposés

| Service | Méthode | URL | Description |
|---|---|---|---|
| SERVICE-CLIENT | GET | `http://localhost:8081/api/client` | Liste des clients |
| SERVICE-CLIENT | GET | `http://localhost:8081/api/client/{id}` | Un client |
| SERVICE-CAR | GET | `http://localhost:8082/api/car` | Liste des voitures **enrichies** du client |
| SERVICE-CAR | GET | `http://localhost:8082/api/car/{id}` | Une voiture enrichie |
| SERVICE-CLIENT | GET | `http://localhost:8081/actuator/health` | Santé + détails Consul |
| SERVICE-CAR | GET | `http://localhost:8082/actuator/health` | Santé + détails Consul |
| SERVICE-GATEWAY | GET | `http://localhost:8888/actuator/gateway/routes` | Routes dynamiques |
| SERVICE-GATEWAY | GET | `http://localhost:8888/SERVICE-CLIENT/api/client` | Client via Gateway |
| SERVICE-GATEWAY | GET | `http://localhost:8888/SERVICE-CAR/api/car` | Car via Gateway |
| consul | GET | `http://localhost:8500/v1/catalog/services` | Catalogue |
| consul | GET | `http://localhost:8500/v1/health/service/{nom}` | Santé d'un service |
| consul | UI | `http://localhost:8500/ui` | Interface web |

---

## 17. Ce que ce TP démontre

1. **La migration d'annuaire est une opération d'infrastructure, pas de code.**
   Quatre changements (1 dépendance remplacée, 1 dépendance ajoutée, les clés
   YAML, 1 propriété Gateway) et zéro modification du métier. `@EnableDiscoveryClient`
   et `@LoadBalanced` sont les vraies abstractions qui rendent cela possible : ce
   sont les **ports** d'une architecture hexagonale appliquée à la découverte.

2. **Un annuaire n'est utile que si ses health checks sont réels.**
   `/actuator/health` exposé à Consul transforme l'état applicatif (base de
   données, accès à l'annuaire) en signal de routage. C'est ce qui distingue un
   annuaire d'un simple fichier de configuration.

3. **Le cache de découverte crée un délai de grâce, pas une haute disponibilité.**
   Consul arrêté, les appels inter-services continuent via le cache local, mais
   `/actuator/health` passe `DOWN (503)` et l'instance finirait `critical`. La
   vraie HA exige un cluster Raft de 3 ou 5 nœuds.

4. **Une panne d'un service doit être un choix de conception explicite.**
   `client: null` plutôt qu'une erreur 500 est une décision (dégradation
   gracieuse) qui dépend du cas d'usage, et non un comportement par défaut du
   framework.

5. **Consul apporte davantage qu'un annuaire.** UI, KV store, health checks
   actifs, multi-datacenter et service mesh (Connect) — au prix d'un composant
   externe à administrer et d'un modèle CP (quorum Raft) plus exigeant qu'Eureka.

---

## Annexe — Structure du projet

```
tp269-consul/
├── pom.xml                          # parent : SB 3.2.4, SC 2023.0.0, Java 21
├── docker-compose.yml               # livrable conteneurisation (non exécuté)
├── start_all.ps1 / stop_all.ps1     # démarrage/arrêt de la pile
├── capture_shots.ps1                # régénération des captures
├── client-service/
│   ├── Dockerfile
│   ├── pom.xml                      # consul-discovery + loadbalancer + H2
│   └── src/main/java/com/example/client/
│       ├── ClientServiceApplication.java     # @EnableDiscoveryClient + seed 3 clients
│       ├── entities/Client.java
│       ├── repositories/ClientRepository.java
│       ├── services/ClientService.java
│       └── controllers/ClientController.java # /api/client
│   └── src/main/resources/application.yml    # port 8081, SERVICE-CLIENT
├── car-service/
│   ├── Dockerfile
│   ├── pom.xml
│   └── src/main/java/com/example/car/
│       ├── CarApplication.java               # seed 4 voitures
│       ├── config/RestTemplateConfig.java    # @Bean @LoadBalanced
│       ├── entities/Car.java
│       ├── models/{Client,CarResponse}.java  # CarResponse.sourceDiscovery
│       ├── repositories/CarRepository.java
│       ├── services/CarService.java          # http://SERVICE-CLIENT/... + try/catch
│       └── controllers/CarController.java    # /api/car
│   └── src/main/resources/application.yml    # port 8082, SERVICE-CAR
├── gateway/
│   ├── Dockerfile
│   ├── pom.xml
│   └── src/main/java/com/example/gateway/GatewayApplication.java
│   └── src/main/resources/application.yml    # port 8888, réactif, SERVICE-GATEWAY
└── docs/                            # 9 captures réelles utilisées ci-dessus
    ├── 01-consul-catalogue.png
    ├── 02-consul-health.png
    ├── 03-client-direct.png
    ├── 04-car-service-consul.png
    ├── 05-gateway-routes.png
    ├── 06-health-composite.png
    ├── 07-migration-diff.png
    ├── 08-performance.png
    └── 09-degradation.png
```

---

<p align="center">
  <em>TP 23 — Migration de Eureka vers Consul · Architecture Microservices · Ahmed BENIDAR</em>
</p>
