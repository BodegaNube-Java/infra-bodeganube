# BodegaNube: guía para levantar el proyecto completo

BodegaNube es una plataforma de gestión de pedidos para bodegas, construida con 4 microservicios Spring Boot. Cada uno vive en su propio repositorio y tiene su propia base de datos.

Esta guía explica cómo levantar **todo el ecosistema en local** desde cero: clonar los repositorios, levantar las bases de datos, arrancar los microservicios en el orden correcto y probar el flujo completo.

> Si solo necesitas un microservicio, revisa el README de ese repositorio.

## Inicio rápido: todo con Docker Compose

Con Docker Desktop abierto y los 5 repositorios clonados en la **misma carpeta** (ver [sección 3](#3-clonar-los-repositorios)):

```bash
cd infra-bodeganube
docker compose up -d --build     # construye las 4 imágenes y levanta 8 contenedores
docker compose ps                # esperar a que los 8 queden "healthy" (1-2 min)
```

| Contenedor | Rol | Puerto en tu PC |
|---|---|---|
| `ms-auth` | Autenticación | 8081 |
| `ms-ordenes` | Órdenes | 8082 |
| `ms-inventario` | Inventario | 8083 |
| `ms-picking` | Picking y despacho | 8084 |
| `auth-db`, `ordenes-db`, `inventario-db` | PostgreSQL 16 (una base por servicio) | no expuesto |
| `picking-db` | MongoDB 7 | no expuesto |

- No hace falta `.env`: el compose trae valores de desarrollo. Para cambiarlos, copiar `.env.example` a `.env`.
- Las bases de datos no publican puertos, así que no chocan con un PostgreSQL o MongoDB instalado en tu PC.
- Verificar: `curl http://localhost:8081/actuator/health` (y 8082, 8083, 8084). Luego seguir la [sección 8](#8-probar-el-flujo-completo).
- Detener: `docker compose down` (conserva datos) o `docker compose down -v` (borra datos).

Los pasos 4 a 6 de esta guía (bases y servicios por separado con `mvnw`) siguen sirviendo para desarrollar un servicio con el IDE.

---

## Índice

1. [Mapa del ecosistema](#1-mapa-del-ecosistema)
2. [Requisitos previos](#2-requisitos-previos)
3. [Clonar los repositorios](#3-clonar-los-repositorios)
4. [Configurar variables de entorno](#4-configurar-variables-de-entorno)
5. [Levantar las bases de datos](#5-levantar-las-bases-de-datos)
6. [Levantar los microservicios](#6-levantar-los-microservicios)
7. [Verificar que todo está arriba](#7-verificar-que-todo-está-arriba)
8. [Probar el flujo completo](#8-probar-el-flujo-completo)
9. [Detener el proyecto](#9-detener-el-proyecto)
10. [Problemas frecuentes](#10-problemas-frecuentes)
11. [Limitaciones conocidas](#11-limitaciones-conocidas)
12. [Arquitectura en la nube](#12-arquitectura-en-la-nube)

---

## 1. Mapa del ecosistema

| Microservicio | Repositorio | Puerto app | Base de datos | Puerto BD | Contenedor BD |
|---|---|---|---|---|---|
| Autenticación | [`ms-auth`](https://github.com/BodegaNube-Java/ms-auth) | **8081** | PostgreSQL `auth_db` | **5434** | `auth-db` |
| Órdenes | [`ms-ordenes`](https://github.com/BodegaNube-Java/ms-ordenes) | **8082** | PostgreSQL `ordenes_db` | **5432** | `bodeganube-postgres` |
| Inventario | [`ms-inventario`](https://github.com/BodegaNube-Java/ms-inventario) | **8083** | PostgreSQL `inventario_db` | **5435** | `inventario-db` |
| Picking y despacho | [`ms-picking-service`](https://github.com/BodegaNube-Java/ms-picking-service) | **8084** | MongoDB | **27017** | `picking-db` |

Todas las APIs usan el prefijo de versión `/api/v1`, por ejemplo `/api/v1/inventario/reservar`.

Comunicación entre servicios en local:

```
ms-ordenes ──POST /api/v1/inventario/reservar──► ms-inventario
```

En la nube, la orquestación completa (reservar stock, crear orden y notificar a picking) la hace la Lambda. Ver la [sección 12](#12-arquitectura-en-la-nube).

Todos los servicios usan **Java 21**, **Spring Boot 4.1.1** y **Maven** (con el wrapper `mvnw` incluido).

---

## 2. Requisitos previos

| Herramienta | Versión | Para qué | Cómo comprobarla |
|---|---|---|---|
| Git | cualquiera reciente | Clonar los repositorios | `git --version` |
| JDK | **21** | Compilar y ejecutar los servicios | `java -version` |
| Docker Desktop | con Docker Compose v2 | Levantar las bases de datos | `docker compose version` |
| Postman o curl | — | Probar los endpoints | `curl --version` |

- No necesitas instalar Maven: cada repositorio trae `mvnw` (Linux/macOS/Git Bash) y `mvnw.cmd` (Windows).
- Docker Desktop debe estar **abierto** antes de seguir.
- Los puertos **8081–8084**, **5432**, **5434**, **5435** y **27017** deben estar libres. Si tienes un PostgreSQL instalado localmente usando el 5432, deténlo primero.

---

## 3. Clonar los repositorios

Clona todos los repositorios dentro de una misma carpeta:

```bash
mkdir bodeganube && cd bodeganube

git clone https://github.com/BodegaNube-Java/ms-auth.git
git clone https://github.com/BodegaNube-Java/ms-ordenes.git
git clone https://github.com/BodegaNube-Java/ms-inventario.git
git clone https://github.com/BodegaNube-Java/ms-picking-service.git
git clone https://github.com/BodegaNube-Java/infra-bodeganube.git
git clone https://github.com/BodegaNube-Java/docs.git
```

Estructura resultante:

```
bodeganube/
├── ms-auth/
├── ms-ordenes/
├── ms-inventario/
├── ms-picking-service/
├── infra-bodeganube/
└── docs/
```

---

## 4. Configurar variables de entorno

Los archivos `docker-compose.yml` de cada microservicio leen las credenciales de PostgreSQL desde un archivo `.env` ubicado en la raíz del repositorio. **Ese archivo no se sube a Git**: cada integrante lo crea en su máquina.

### 4.1 Crear los `.env`

Crea un archivo `.env` en **ms-auth**, **ms-inventario** y **ms-ordenes** con este contenido:

```env
DB_USER=postgres
DB_PASSWORD=tu_password
```

En **ms-auth** agrega además la clave para firmar los JWT (mínimo 32 caracteres):

```env
JWT_SECRET=una_clave_larga_de_al_menos_32_caracteres
```

### 4.2 Pasar las mismas credenciales a las aplicaciones

Spring Boot **no lee el archivo `.env`**: solo lo usa Docker Compose. Las aplicaciones toman `DB_USER`, `DB_PASSWORD` y `JWT_SECRET` desde las variables de entorno de la terminal y, si no existen, usan un valor por defecto definido en `application.properties`.

Por eso, **la contraseña del `.env` y la que recibe la aplicación deben ser la misma**. Tienes dos opciones:

- **Opción A (recomendada):** usa en el `.env` los mismos valores por defecto que trae `application.properties` (pídelos al equipo). Así no tienes que exportar nada.
- **Opción B:** exporta las variables en cada terminal antes de arrancar el servicio (paso 6).

```bash
# Git Bash / Linux / macOS
export DB_USER=postgres
export DB_PASSWORD=tu_password
```

```powershell
# PowerShell
$env:DB_USER = "postgres"
$env:DB_PASSWORD = "tu_password"
```

> **Importante:** si cambias la contraseña en el `.env` después de haber levantado la BD por primera vez, PostgreSQL seguirá usando la anterior, porque se guarda en el volumen. Ver [Problemas frecuentes](#10-problemas-frecuentes).

---

## 5. Levantar las bases de datos

Cada microservicio levanta su propia base de datos en un contenedor separado.

### 5.1 PostgreSQL de ms-auth (puerto 5434)

```bash
cd ms-auth
docker compose up -d
cd ..
```

### 5.2 PostgreSQL de ms-inventario (puerto 5435)

```bash
cd ms-inventario
docker compose up -d
cd ..
```

### 5.3 PostgreSQL de ms-ordenes (puerto 5432)

```bash
cd ms-ordenes
docker compose up -d
cd ..
```

Al arrancar, ms-ordenes aplica sus migraciones con Flyway (`src/main/resources/db/migration`) y crea las tablas en `ordenes_db`.

### 5.4 MongoDB de ms-picking-service (puerto 27017)

ms-picking-service no trae `docker-compose.yml`, así que su BD se levanta con un solo comando:

```bash
docker run -d --name picking-db -p 27017:27017 -v picking-mongodata:/data/db mongo:7
```

### 5.5 Comprobar

```bash
docker ps
```

Deberías ver 4 contenedores en estado `Up`: `auth-db`, `inventario-db`, `bodeganube-postgres` y `picking-db`. Los de PostgreSQL deben aparecer como `(healthy)` a los pocos segundos.

---

## 6. Levantar los microservicios

Abre **una terminal por microservicio** y respeta este orden. ms-ordenes depende de ms-inventario, por eso inventario va antes.

| Orden | Servicio | Por qué en este orden |
|---|---|---|
| 1 | ms-auth | Independiente |
| 2 | ms-inventario | ms-ordenes lo llama para reservar stock |
| 3 | ms-ordenes | Necesita que ms-inventario esté arriba |
| 4 | ms-picking-service | Independiente |

Si elegiste la **opción B** del paso 4.2, exporta `DB_USER` y `DB_PASSWORD` (y `JWT_SECRET` en ms-auth) en cada terminal antes de arrancar.

### Terminal 1: ms-auth

```bash
cd ms-auth
./mvnw spring-boot:run          # Windows: .\mvnw.cmd spring-boot:run
```

### Terminal 2: ms-inventario

```bash
cd ms-inventario
./mvnw spring-boot:run          # Windows: .\mvnw.cmd spring-boot:run
```

### Terminal 3: ms-ordenes

```bash
cd ms-ordenes
./mvnw spring-boot:run          # Windows: .\mvnw.cmd spring-boot:run
```

### Terminal 4: ms-picking-service

Este servicio **necesita** la variable `MONGODB_URI`:

```bash
# Git Bash / Linux / macOS
cd ms-picking-service
export MONGODB_URI=mongodb://localhost:27017/picking_db
./mvnw spring-boot:run
```

```powershell
# PowerShell
cd ms-picking-service
$env:MONGODB_URI = "mongodb://localhost:27017/picking_db"
.\mvnw.cmd spring-boot:run
```

Cada servicio está listo cuando la consola muestra `Started ...Application in X seconds`. La primera ejecución tarda más porque Maven descarga las dependencias.

### Alternativa: ejecutar el `.jar`

```bash
./mvnw clean package -DskipTests
java -jar target/<artifactId>-1.0.0.jar
```

Por ejemplo: `target/ms-auth-1.0.0.jar`. Se usa `-DskipTests` porque el test `contextLoads` necesita la base de datos levantada.

---

## 7. Verificar que todo está arriba

```bash
curl http://localhost:8081/actuator/health   # ms-auth
curl http://localhost:8082/actuator/health   # ms-ordenes
curl http://localhost:8083/actuator/health   # ms-inventario
curl http://localhost:8084/actuator/health   # ms-picking-service
```

Cada uno debe responder `{"status":"UP"}`.

> En **PowerShell** usa `curl.exe` en lugar de `curl`, porque `curl` es un alias de `Invoke-WebRequest`. Para los pasos con JSON del punto 8 es más cómodo usar **Git Bash** o **Postman**.

---

## 8. Probar el flujo completo

Este recorrido usa los 4 servicios en el orden de un pedido real. Guarda los valores que se indican (`TOKEN`, `PRODUCTO_ID`, `ORDEN_ID`, `COMERCIO_ID`), porque los pasos siguientes los usan.

### 8.1 Registrar un usuario (ms-auth)

```bash
curl -X POST http://localhost:8081/api/v1/auth/registro \
  -H "Content-Type: application/json" \
  -d '{"email":"comercio@bodeganube.cl","password":"Password123"}'
```

Respuesta `201` con el `id`, el rol `COMERCIO` y el `comercioId`. **Guarda el `comercioId`.**

### 8.2 Iniciar sesión (ms-auth)

```bash
curl -X POST http://localhost:8081/api/v1/auth/login \
  -H "Content-Type: application/json" \
  -d '{"email":"comercio@bodeganube.cl","password":"Password123"}'
```

Respuesta `200` con el `token`. **Guárdalo como `TOKEN`.**

```bash
curl http://localhost:8081/api/v1/auth/me -H "Authorization: Bearer TOKEN"
```

### 8.3 Crear un producto con stock (ms-inventario)

```bash
curl -X POST http://localhost:8083/api/v1/catalogo/productos \
  -H "Content-Type: application/json" \
  -d '{"sku":"SKU-001","nombre":"Polera negra M","descripcion":"Algodón","precio":9990,"cantidadInicial":10}'
```

Respuesta `201` con el `id` del producto. **Guárdalo como `PRODUCTO_ID`.**

```bash
curl http://localhost:8083/api/v1/catalogo            # lista productos activos
```

### 8.4 Crear una orden (ms-ordenes → ms-inventario)

```bash
curl -X POST http://localhost:8082/api/v1/ordenes \
  -H "Content-Type: application/json" \
  -d '{"codigoPedido":"PED-1001","comercioId":"COMERCIO_ID","items":[{"productoId":"PRODUCTO_ID","cantidad":2}]}'
```

ms-ordenes guarda la orden y llama a `POST /api/v1/inventario/reservar`:
- **Con stock:** responde `201` y la orden queda en `LISTA_PARA_PICKING`.
- **Sin stock:** responde `201` y la orden queda en `PENDIENTE_STOCK`.

**Guarda el `id` de la orden como `ORDEN_ID`.**

Comprueba que el stock quedó reservado (`cantidadDisponible` 8 y `cantidadReservada` 2):

```bash
curl http://localhost:8083/api/v1/inventario/PRODUCTO_ID
```

### 8.5 Registrar la orden en picking (ms-picking-service)

En local, ms-ordenes **no avisa** a picking, así que este paso se hace a mano. (En la nube lo hace la Lambda; ver sección 12.)

```bash
curl -X POST http://localhost:8084/api/v1/picking/ordenes \
  -H "Content-Type: application/json" \
  -d '{"ordenId":"ORDEN_ID","comercioId":"COMERCIO_ID"}'

curl http://localhost:8084/api/v1/picking/ordenes     # la orden aparece como DISPONIBLE
```

### 8.6 Despachar y descontar stock

```bash
# Registra el despacho y genera el número de seguimiento (BN-XXXXXXXX)
curl -X POST http://localhost:8084/api/v1/picking/ordenes/ORDEN_ID/despacho

# Confirma el descuento definitivo del stock reservado
curl -X PATCH http://localhost:8083/api/v1/inventario/PRODUCTO_ID/descuento \
  -H "Content-Type: application/json" \
  -d '{"ordenId":"ORDEN_ID"}'
```

### 8.7 Otros endpoints útiles

| Servicio | Método y ruta | Uso |
|---|---|---|
| ms-inventario | `PUT /api/v1/catalogo/productos/{id}` | Actualizar nombre, descripción y precio |
| ms-inventario | `DELETE /api/v1/catalogo/productos/{id}` | Desactivar un producto (borrado lógico) |
| ms-inventario | `DELETE /api/v1/inventario/reservas/{ordenId}` | Liberar el stock reservado de una orden |

---

## 9. Detener el proyecto

1. Detén cada microservicio con `Ctrl + C` en su terminal.
2. Detén las bases de datos:

```bash
cd ms-auth && docker compose down && cd ..
cd ms-inventario && docker compose down && cd ..
cd ms-ordenes && docker compose down && cd ..
docker stop picking-db
```

Para **borrar también los datos**, usa `docker compose down -v` y `docker rm -v picking-db && docker volume rm picking-mongodata`.

Para volver a levantar MongoDB más tarde, usa `docker start picking-db`.

---

## 10. Problemas frecuentes

| Síntoma | Causa probable | Solución |
|---|---|---|
| `password authentication failed for user "postgres"` | La contraseña del `.env` no coincide con la que usa la aplicación, o el volumen se creó con otra contraseña | Revisa el paso 4.2. Si cambiaste la contraseña, recrea la BD con `docker compose down -v` y `docker compose up -d` |
| `Connection refused` al puerto 5432, 5434 o 5435 | La BD no está levantada o sigue iniciando | `docker ps` y espera a que aparezca `(healthy)` |
| `port is already allocated` al levantar una BD | Otro contenedor o un PostgreSQL local ocupa ese puerto | `docker ps` para ver quién lo usa y deténlo. Si un PostgreSQL instalado en Windows ocupa el 5432, detén su servicio |
| `Port 808X was already in use` | Ese microservicio ya está corriendo en otra terminal | Ciérralo o mata el proceso que usa el puerto |
| ms-ordenes responde un error de comunicación con inventario | ms-inventario no está arriba, o el `productoId` no existe o no es un UUID | Levanta ms-inventario primero y usa un `PRODUCTO_ID` real |
| `Schema validation: missing table [...]` al arrancar ms-ordenes | Flyway no aplicó las migraciones, normalmente porque falta la dependencia `spring-boot-flyway` en el `pom.xml` | Revisa que el `pom.xml` incluya `flyway-core`, `flyway-database-postgresql` y `spring-boot-flyway` |
| ms-picking-service no conecta a MongoDB | Falta `MONGODB_URI` o el contenedor `picking-db` está detenido | Exporta la variable (paso 6) y ejecuta `docker start picking-db` |
| Los datos de picking no aparecen en `picking_db` | Spring Boot 4 puede ignorar la propiedad antigua `spring.data.mongodb.uri` y conectarse a la base por defecto `test` | Revisa la base `test` en MongoDB. Si es el caso, ms-picking debe usar `spring.mongodb.uri` |
| `mvnw: Permission denied` (Linux/macOS) | El archivo no tiene permiso de ejecución | `chmod +x mvnw` |
| `release version 21 not supported` | Maven está usando un JDK distinto de 21 | Configura `JAVA_HOME` con el JDK 21 |

---

## 11. Limitaciones conocidas

Estado actual del código; conviene tenerlo presente durante la demo:

- **En local, ms-ordenes no notifica a ms-picking-service.** Las órdenes con stock deben registrarse en picking a mano (paso 8.5). En la nube, esa notificación la hace la Lambda.
- **Solo ms-auth tiene Spring Security.** Los demás servicios no validan el JWT; en el diseño, esa validación la hará el API Gateway.
- **`compose.yml` es solo para uso local.** Levanta los 4 servicios con sus bases (ver "Inicio rápido"). En la nube se usa el `docker-stack.yml` de cada microservicio en Docker Swarm.

---

## 12. Arquitectura en la nube

> **Estado:** desplegada en AWS. Con Terraform (carpeta [`terraform/`](./terraform)): la cola de avisos y su DLQ, la Lambda con su trigger SQS, el API Gateway del webhook y las rutas síncronas protegidas con JWT (Lambda authorizer). Con los pipelines de cada repo: los 4 microservicios en Docker Swarm sobre 2 EC2 (manager + worker). Pendiente: VPC dedicada, RDS, la validación de firma del canal externo y el mapeo SKU→UUID.

![Arquitectura de BodegaNube](./diagrama/BodegaNube_Arquitectura.png)

Fuente editable del diagrama: [`diagrama/BodegaNube_Arquitectura.drawio`](./diagrama/BodegaNube_Arquitectura.drawio) (draw.io).

```
Canal externo (webhook) ──► API Gateway (POST /webhook/ventas) ──► Amazon SQS ──► AWS Lambda
                                                                        │
                                                                        ├─ 1. reserva stock ──► ms-inventario   POST /api/v1/inventario/reservar
                                                                        │      (409 sin stock → confirma mensaje, no reintenta)
                                                                        ├─ 2. crea orden ──► ms-ordenes   POST /api/v1/ordenes
                                                                        │      (409 ya existe → confirma, no duplica)
                                                                        │      (error técnico → compensa con DELETE /api/v1/inventario/reservas/{ordenId})
                                                                        ├─ 3. notifica picking ──► ms-picking   POST /api/v1/picking/ordenes
                                                                        │      (409 ya existe → confirma, no duplica)
                                                                        │
                                                                        ▼ (solo fallos técnicos, tras 3 reintentos)
                                                                       DLQ

Comercio / Operario ──► API Gateway ──► Lambda authorizer (valida el JWT con ms-auth y el rol por ruta) ──► ms-auth / ms-ordenes / ms-inventario / ms-picking-service
```

- **API Gateway (webhook):** HTTP API con la ruta `POST /webhook/ventas`, integrada directamente con SQS. Sin JWT: la validación de firma del canal externo está pendiente.
- **API Gateway (rutas síncronas):** proxy HTTP hacia los microservicios, protegido por un Lambda authorizer que valida el token con `GET /api/v1/auth/me` y el rol permitido por ruta. Detalle en [`apigateway/routes.md`](./apigateway/routes.md).
- **Amazon SQS:**
  - `bodeganube-avisos-venta` recibe los avisos de venta del webhook. Visibilidad de 180 s (6 veces el timeout de la Lambda) y `maxReceiveCount` de 3.
  - `bodeganube-avisos-venta-dlq` recibe solo los mensajes que agotaron sus reintentos por un fallo técnico. La falta de stock es un resultado de negocio y no usa la DLQ.
- **AWS Lambda:** [`lambda-bodeganube-webhook`](https://github.com/BodegaNube-Java/lambda-bodeganube-webhook) orquesta la reserva de stock, la creación de la orden y la notificación a picking. Usa `ReportBatchItemFailures`, así que solo reintenta los mensajes con fallo técnico. Sus URLs de servicios vienen de `terraform/terraform.tfvars`.

### Terraform

| Archivo | Contenido |
|---|---|
| `versions.tf` | Provider de AWS (`~> 5.0`) y región `us-east-1` |
| `variables.tf` | Variables: rol de Academy, ruta del JAR, URLs de inventario, órdenes y picking, timeouts y reintentos |
| `messaging.tf` | Colas SQS y DLQ con su `redrive_policy` |
| `lambda.tf` | Lambda `java21` y trigger SQS |
| `api.tf` | API Gateway HTTP, integración SQS y ruta `POST /webhook/ventas` |
| `authorizer.tf` | Lambda authorizer (Python) y rutas `/api/v1/...` hacia los microservicios con su rol permitido |
| `outputs.tf` | URLs de las colas, nombre de la Lambda y URL del webhook |

**Uso:**

```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars   # completa las URLs
terraform init
terraform plan
terraform apply
```

Requiere credenciales de AWS Academy configuradas y el JAR de la Lambda generado con `mvn clean package` en `lambda-bodeganube-webhook/target/`. El archivo `terraform.tfstate` queda local y no se versiona, porque puede contener datos sensibles. El siguiente paso es moverlo a un backend remoto en S3.

### Documentación relacionada

- Diagrama de arquitectura actualizado: [`diagrama/BodegaNube_Arquitectura.png`](./diagrama/BodegaNube_Arquitectura.png) (fuente draw.io en la misma carpeta)
- Diagramas anteriores (PlantUML): [`docs/diagrama`](https://github.com/BodegaNube-Java/docs/tree/main/diagrama)
- README y `openapi.yaml` de cada microservicio, en sus repositorios.

## 13. Infraestructura como código en CI/CD

El workflow [`.github/workflows/terraform.yml`](./.github/workflows/terraform.yml) valida y aplica la infraestructura:

- **En cada PR y push que toque `terraform/`:** `terraform fmt -check`, `terraform validate` y `terraform plan`. El plan se guarda como artefacto.
- **En push a `main`:** `terraform apply` en el entorno `production`, después del plan.

El plan y el apply necesitan el JAR de la Lambda, así que el workflow clona `lambda-bodeganube-webhook` y lo compila con Maven antes de correr Terraform.

### Preparación única

1. **Bucket de estado.** Crear un bucket S3 en `us-east-1` (por ejemplo `bodeganube-tfstate-<cuenta>`), con versionado activado. Ese bucket guarda el estado remoto.

2. **Migrar el estado local.** Si ya desplegaste desde tu computador, el estado está en `terraform/terraform.tfstate`. Para moverlo al bucket:

   ```bash
   cd terraform
   terraform init -migrate-state \
     -backend-config="bucket=<nombre-del-bucket>" \
     -backend-config="key=bodeganube/terraform.tfstate" \
     -backend-config="region=us-east-1"
   ```

   Después de esto, el estado local ya no se debe usar.

3. **Secrets del repositorio** (Settings → Secrets and variables → Actions):

   | Secret | Contenido |
   |---|---|
   | `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN` | Credenciales del Learner Lab. El `AWS_SESSION_TOKEN` cambia en cada sesión, así que hay que actualizarlo. |
   | `TF_STATE_BUCKET` | Nombre del bucket del paso 1. |
   | `MS_INVENTARIO_URL`, `MS_ORDENES_URL`, `MS_PICKING_URL` | URLs de los microservicios, con el mismo formato de `terraform.tfvars.example`. |
   | `LAMBDA_REPO_TOKEN` | Opcional. PAT de solo lectura, solo si el repo de la Lambda es privado. |

4. **Entorno `production`** (Settings → Environments). Se puede agregar revisión manual antes del apply.

### Prueba end-to-end

`scripts/e2e.sh` recorre el flujo completo: webhook, orden en `ms-ordenes`, notificación a picking, deduplicación al reenviar el mismo aviso y DLQ vacía.

```bash
WEBHOOK_URL=$(terraform output -raw webhook_ventas_url) \
MS_ORDENES_URL=http://<host>:8082 \
MS_PICKING_URL=http://<host>:8084 \
PRODUCTO_ID=<uuid-de-un-producto-con-stock> \
../scripts/e2e.sh
```

### Brechas declaradas

- **Autorización del API Gateway (IE12).** La ruta `POST /webhook/ventas` no valida firma del canal externo ni JWT. Las rutas protegidas de `apigateway/routes.md` están planificadas y no existen en Terraform.
- **Servicios expuestos.** Los puertos 8081 a 8084 quedan accesibles directamente en la EC2 (puertos publicados por los stacks de Swarm), sin autenticación.
- **Lambda fuera de VPC.** Se ejecuta con acceso público a los servicios de la EC2.
