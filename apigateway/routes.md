# Rutas de Amazon API Gateway

Todas las rutas están implementadas en Terraform (`terraform/api.tf` y `terraform/authorizer.tf`).

| Método | Ruta | Destino | Tipo | Autorización | Estado |
|---|---|---|---|---|---|
| POST | `/webhook/ventas` | Amazon SQS (`bodeganube-avisos-venta`) | Asíncrono | Ninguna. Validación de firma del canal externo pendiente | Implementada |
| POST | `/api/v1/auth/registro` | `ms-auth` | Síncrono | Ninguna | Implementada |
| POST | `/api/v1/auth/login` | `ms-auth` | Síncrono | Ninguna | Implementada |
| GET | `/api/v1/ordenes/{id}` | `ms-ordenes` | Síncrono | JWT (rol `COMERCIO`) | Implementada |
| GET | `/api/v1/catalogo` | `ms-inventario` | Síncrono | JWT (rol `OPERARIO`, `COMERCIO`) | Implementada |
| GET | `/api/v1/picking/ordenes` | `ms-picking-service` | Síncrono | JWT (rol `OPERARIO`) | Implementada |
| POST | `/api/v1/picking/ordenes/{ordenId}/despacho` | `ms-picking-service` | Síncrono | JWT (rol `OPERARIO`) | Implementada |

## Validación del JWT (Lambda authorizer)

`ms-auth` firma los tokens con HS256. El JWT authorizer nativo de API Gateway solo acepta RS256 con un endpoint JWKS, así que se usa un **Lambda authorizer** (`bodeganube-jwt-authorizer`, código en `terraform/authorizer/handler.py`):

1. El cliente llama a una ruta protegida con `Authorization: Bearer <token>`.
2. El authorizer reenvía el token a `ms-auth` (`GET /api/v1/auth/me`). Si `ms-auth` lo rechaza, se deniega.
3. Si el token es válido, compara el `rol` del usuario con los roles permitidos para esa ruta.

Respuestas: sin header `Authorization` → `401`; token inválido o rol no permitido → `403`. El authorizer no usa caché, porque el permiso depende de la ruta. La clave del JWT vive solo en `ms-auth`.

**Limitación conocida:** los puertos 8081 a 8084 de la EC2 siguen publicados, por lo que el gateway se puede saltar llamando directo a los servicios. Cerrarlos requiere un VPC Link con NLB.

## Orquestación asíncrona (Lambda)

1. `AWS Lambda` reserva stock en `ms-inventario` (`POST /api/v1/inventario/reservar`).
2. Si hay stock, `AWS Lambda` crea la orden en `ms-ordenes` (`POST /api/v1/ordenes`), evitando duplicados.
3. Si la orden se crea, `AWS Lambda` notifica a `ms-picking-service` (`POST /api/v1/picking/ordenes`).
4. Si no hay stock, la Lambda confirma el mensaje SQS como procesado (resultado de negocio, no reintenta).

## Cola muerta (DLQ)

Los mensajes de `bodeganube-avisos-venta` que agotan sus reintentos por un **fallo técnico** (timeout, servicio caído, etc.) se redirigen a `bodeganube-avisos-venta-dlq` para revisión manual. La falta de stock **no** genera reintentos ni usa la DLQ: es un resultado de negocio normal.
