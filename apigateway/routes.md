# Rutas de Amazon API Gateway

Estado real al momento de esta entrega. Solo la ruta del webhook está implementada en la infraestructura (Terraform). Las rutas protegidas con JWT están planificadas y no existen todavía en el API Gateway.

| Método | Ruta | Destino | Tipo | Autorización | Estado |
|---|---|---|---|---|---|
| POST | `/webhook/ventas` | Amazon SQS (`bodeganube-avisos-venta`) | Asíncrono | Ninguna. Validación de firma del canal externo pendiente | Implementada |
| POST | `/api/v1/auth/login` | `ms-auth` | Síncrono | Ninguna | Planificada (ms-auth ya está desplegado en la EC2; falta la ruta en el Gateway) |
| GET | `/api/v1/ordenes/{id}` | `ms-ordenes` | Síncrono | JWT (rol `COMERCIO`) | Planificada |
| GET | `/api/v1/catalogo` | `ms-inventario` | Síncrono | JWT (rol `OPERARIO`, `COMERCIO`) | Planificada |
| GET | `/api/v1/picking/ordenes` | `ms-picking-service` | Síncrono | JWT (rol `OPERARIO`) | Planificada |
| POST | `/api/v1/picking/ordenes/{ordenId}/despacho` | `ms-picking-service` | Síncrono | JWT (rol `OPERARIO`) | Planificada |

Mientras no exista el autorizador JWT, los servicios quedan accesibles directamente por sus puertos (8082 a 8084), sin validación de token.

## Orquestación asíncrona (Lambda)

1. `AWS Lambda` reserva stock en `ms-inventario` (`POST /api/v1/inventario/reservar`).
2. Si hay stock, `AWS Lambda` crea la orden en `ms-ordenes` (`POST /api/v1/ordenes`), evitando duplicados.
3. Si la orden se crea, `AWS Lambda` notifica a `ms-picking-service` (`POST /api/v1/picking/ordenes`).
4. Si no hay stock, la Lambda confirma el mensaje SQS como procesado (resultado de negocio, no reintenta).

## Cola muerta (DLQ)

Los mensajes de `bodeganube-avisos-venta` que agotan sus reintentos por un **fallo técnico** (timeout, servicio caído, etc.) se redirigen a `bodeganube-avisos-venta-dlq` para revisión manual. La falta de stock **no** genera reintentos ni usa la DLQ: es un resultado de negocio normal.
