# API Gateway (HTTP API) que recibe el webhook del canal externo y lo deposita en SQS.
# Ruta: POST /webhook/ventas (ver apigateway/routes.md).
# Sin autorización JWT: la validación de firma del canal externo queda pendiente.

resource "aws_apigatewayv2_api" "bodeganube" {
  name          = "bodeganube-api"
  protocol_type = "HTTP"
}

resource "aws_apigatewayv2_integration" "webhook_ventas" {
  api_id                 = aws_apigatewayv2_api.bodeganube.id
  integration_type       = "AWS_PROXY"
  integration_subtype    = "SQS-SendMessage"
  credentials_arn        = data.aws_iam_role.lab.arn
  payload_format_version = "1.0"

  request_parameters = {
    "QueueUrl"    = aws_sqs_queue.avisos_venta.url
    "MessageBody" = "$request.body"
  }
}

resource "aws_apigatewayv2_route" "webhook_ventas" {
  api_id    = aws_apigatewayv2_api.bodeganube.id
  route_key = "POST /webhook/ventas"
  target    = "integrations/${aws_apigatewayv2_integration.webhook_ventas.id}"
}

resource "aws_apigatewayv2_stage" "default" {
  api_id      = aws_apigatewayv2_api.bodeganube.id
  name        = "$default"
  auto_deploy = true
}

output "webhook_ventas_url" {
  description = "URL pública para el canal externo: POST {url}/webhook/ventas"
  value       = aws_apigatewayv2_stage.default.invoke_url
}
