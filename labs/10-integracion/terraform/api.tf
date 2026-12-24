# --- HTTP API ---
# API Gateway checks the caller's AWS signature before our code runs: an unsigned request never reaches Lambda.

resource "aws_apigatewayv2_api" "ingest" {
  name          = "${var.name}-ingest"
  protocol_type = "HTTP"
}

resource "aws_apigatewayv2_integration" "entry" {
  api_id                 = aws_apigatewayv2_api.ingest.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.entry.invoke_arn
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "alerts" {
  api_id             = aws_apigatewayv2_api.ingest.id
  route_key          = "POST /integrations/alerts"
  authorization_type = "AWS_IAM"
  target             = "integrations/${aws_apigatewayv2_integration.entry.id}"
}

resource "aws_apigatewayv2_stage" "default" {
  api_id      = aws_apigatewayv2_api.ingest.id
  name        = "$default"
  auto_deploy = true

  # A misbehaving sender is slowed down here, before it costs us Lambda runs.
  default_route_settings {
    throttling_rate_limit  = 5
    throttling_burst_limit = 10
  }
}

resource "aws_lambda_permission" "api" {
  statement_id  = "AllowApiGateway"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.entry.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.ingest.execution_arn}/*/POST/integrations/alerts"
}

# --- The external system's identity ---
# A role that can do one thing: call this route. The monitoring system assumes it and gets temporary credentials.

resource "aws_iam_role" "client" {
  name = "${var.name}-ingest-client"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root" }
    }]
  })
}

resource "aws_iam_role_policy" "client" {
  name = "send-alerts"
  role = aws_iam_role.client.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "execute-api:Invoke"
      Resource = "${aws_apigatewayv2_api.ingest.execution_arn}/*/POST/integrations/alerts"
    }]
  })
}
