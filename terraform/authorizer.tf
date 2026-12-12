# Rutas síncronas del API Gateway hacia los microservicios, protegidas con JWT.
# ms-auth firma con HS256, que el JWT authorizer nativo no soporta (exige RS256/JWKS).
# Por eso un Lambda authorizer valida el token consultando GET /api/v1/auth/me
# y revisa que el rol pueda usar la ruta. Ver apigateway/routes.md.

locals {
  # route_key => destino y roles permitidos (sin roles = ruta pública)
  rutas = {
    "POST /api/v1/auth/registro"                      = { url = "${var.ms_auth_url}/api/v1/auth/registro", roles = [] }
    "POST /api/v1/auth/login"                         = { url = "${var.ms_auth_url}/api/v1/auth/login", roles = [] }
    "GET /api/v1/catalogo"                            = { url = "${var.ms_inventario_url}/api/v1/catalogo", roles = ["COMERCIO", "OPERARIO"] }
    "GET /api/v1/ordenes/{id}"                        = { url = "${var.ms_ordenes_url}/api/v1/ordenes/{id}", roles = ["COMERCIO"] }
    "GET /api/v1/picking/ordenes"                     = { url = "${var.ms_picking_url}/api/v1/picking/ordenes", roles = ["OPERARIO"] }
    "POST /api/v1/picking/ordenes/{ordenId}/despacho" = { url = "${var.ms_picking_url}/api/v1/picking/ordenes/{ordenId}/despacho", roles = ["OPERARIO"] }
  }

  rutas_protegidas = { for ruta, r in local.rutas : ruta => r.roles if length(r.roles) > 0 }
}

data "archive_file" "authorizer" {
  type        = "zip"
  source_file = "${path.module}/authorizer/handler.py"
  output_path = "${path.module}/build/authorizer.zip"
}

resource "aws_lambda_function" "authorizer" {
  function_name    = "bodeganube-jwt-authorizer"
  role             = data.aws_iam_role.lab.arn
  runtime          = "python3.12"
  handler          = "handler.handler"
  filename         = data.archive_file.authorizer.output_path
  source_code_hash = data.archive_file.authorizer.output_base64sha256
  timeout          = 10

  environment {
    variables = {
      MS_AUTH_URL    = var.ms_auth_url
      ROLES_POR_RUTA = jsonencode(local.rutas_protegidas)
    }
  }
}

# Permite que el API Gateway invoque al authorizer
resource "aws_lambda_permission" "apigw_authorizer" {
  statement_id  = "AllowApiGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.authorizer.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.bodeganube.execution_arn}/authorizers/*"
}

resource "aws_apigatewayv2_authorizer" "jwt" {
  api_id                            = aws_apigatewayv2_api.bodeganube.id
  name                              = "jwt-ms-auth"
  authorizer_type                   = "REQUEST"
  authorizer_uri                    = aws_lambda_function.authorizer.invoke_arn
  authorizer_payload_format_version = "2.0"
  enable_simple_responses           = true
  identity_sources                  = ["$request.header.Authorization"]
  # Sin caché: el permiso depende de la ruta, no solo del token
  authorizer_result_ttl_in_seconds = 0
}

resource "aws_apigatewayv2_integration" "microservicios" {
  for_each = local.rutas

  api_id             = aws_apigatewayv2_api.bodeganube.id
  integration_type   = "HTTP_PROXY"
  integration_method = split(" ", each.key)[0]
  integration_uri    = each.value.url
}

resource "aws_apigatewayv2_route" "microservicios" {
  for_each = local.rutas

  api_id             = aws_apigatewayv2_api.bodeganube.id
  route_key          = each.key
  target             = "integrations/${aws_apigatewayv2_integration.microservicios[each.key].id}"
  authorization_type = length(each.value.roles) > 0 ? "CUSTOM" : "NONE"
  authorizer_id      = length(each.value.roles) > 0 ? aws_apigatewayv2_authorizer.jwt.id : null
}
