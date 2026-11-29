#!/usr/bin/env bash
# Prueba de extremo a extremo de BodegaNube:
#   webhook (API Gateway) -> SQS -> Lambda -> stock (ms-inventario) -> orden (ms-ordenes) -> picking (ms-picking-service)
#
# Uso:
#   WEBHOOK_URL=https://<api>.execute-api.us-east-1.amazonaws.com \
#   MS_ORDENES_URL=http://<host>:8082 \
#   MS_PICKING_URL=http://<host>:8084 \
#   PRODUCTO_ID=<uuid-de-un-producto-con-stock> \
#   [DLQ_URL=https://sqs.us-east-1.amazonaws.com/<cuenta>/bodeganube-avisos-venta-dlq] \
#   ./scripts/e2e.sh
#
# Requiere: curl, jq. Si se entrega DLQ_URL, también aws CLI con credenciales.
# Sale con código distinto de 0 si alguna comprobación falla.

set -euo pipefail

: "${WEBHOOK_URL:?Falta WEBHOOK_URL}"
: "${MS_ORDENES_URL:?Falta MS_ORDENES_URL}"
: "${MS_PICKING_URL:?Falta MS_PICKING_URL}"
: "${PRODUCTO_ID:?Falta PRODUCTO_ID (UUID de un producto con stock)}"

CODIGO="${CODIGO:-PED-E2E-$(date +%s)}"
COMERCIO="${COMERCIO:-COM-E2E}"
TIMEOUT="${TIMEOUT:-90}"

ok()   { echo "[OK]   $*"; }
fail() { echo "[FALLA] $*" >&2; exit 1; }
paso() { echo; echo "== $*"; }

for dep in curl jq; do
  command -v "$dep" >/dev/null || fail "falta la herramienta '$dep'"
done

aviso() {
  jq -n --arg c "$CODIGO" --arg m "$COMERCIO" --arg p "$PRODUCTO_ID" \
    '{codigoPedido:$c, comercioId:$m, items:[{productoId:$p, cantidad:1}]}'
}

esperar() {
  # esperar <descripcion> <comando...>: reintenta cada 3 s hasta TIMEOUT
  local desc="$1"; shift
  local t=0
  until "$@"; do
    t=$((t + 3))
    [ "$t" -ge "$TIMEOUT" ] && fail "tiempo agotado esperando: $desc"
    sleep 3
  done
  ok "$desc"
}

orden_lista() {
  curl -fsS "$MS_ORDENES_URL/api/v1/ordenes" \
    | jq -e --arg c "$CODIGO" 'any(.[]; .codigoPedido == $c and .estado == "LISTA_PARA_PICKING")' >/dev/null
}

ORDEN_ID=""
obtener_orden_id() {
  ORDEN_ID=$(curl -fsS "$MS_ORDENES_URL/api/v1/ordenes" \
    | jq -r --arg c "$CODIGO" '.[] | select(.codigoPedido == $c) | .id' | head -n1)
  [ -n "$ORDEN_ID" ] && [ "$ORDEN_ID" != "null" ]
}

en_picking() {
  curl -fsS "$MS_PICKING_URL/api/v1/picking/ordenes" | grep -q "$ORDEN_ID"
}

paso "1. Enviar aviso al webhook ($CODIGO)"
status=$(curl -s -o /dev/null -w '%{http_code}' -X POST "$WEBHOOK_URL/webhook/ventas" \
  -H "Content-Type: application/json" -d "$(aviso)")
[ "$status" = "200" ] && ok "webhook respondió 200" || fail "webhook respondió $status"

paso "2. Esperar la orden en ms-ordenes"
esperar "orden $CODIGO en LISTA_PARA_PICKING" orden_lista
obtener_orden_id && ok "ordenId = $ORDEN_ID" || fail "no se pudo leer el id de la orden"

paso "3. Esperar la notificación en ms-picking"
esperar "orden $ORDEN_ID disponible en picking" en_picking

paso "4. Verificar deduplicación (segundo envío del mismo aviso)"
curl -s -o /dev/null -X POST "$WEBHOOK_URL/webhook/ventas" -H "Content-Type: application/json" -d "$(aviso)"
sleep 10
n=$(curl -fsS "$MS_ORDENES_URL/api/v1/ordenes" | jq --arg c "$CODIGO" '[.[] | select(.codigoPedido == $c)] | length')
[ "$n" = "1" ] && ok "sólo existe una orden para $CODIGO" || fail "hay $n órdenes para $CODIGO"

if [ -n "${DLQ_URL:-}" ]; then
  paso "5. DLQ sin mensajes"
  command -v aws >/dev/null || fail "se pidió DLQ_URL pero falta aws CLI"
  n=$(aws sqs get-queue-attributes --queue-url "$DLQ_URL" \
        --attribute-names ApproximateNumberOfMessages \
        --query 'Attributes.ApproximateNumberOfMessages' --output text)
  [ "$n" = "0" ] && ok "DLQ vacía" || fail "la DLQ tiene $n mensajes"
fi

echo
echo "Flujo completo OK para $CODIGO (ordenId=$ORDEN_ID)."
echo "Stock: revisar a mano GET ${MS_INVENTARIO_URL:-<ms-inventario>}/api/v1/inventario/$PRODUCTO_ID si necesitas el valor."
