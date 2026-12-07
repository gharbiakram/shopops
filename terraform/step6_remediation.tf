data "aws_caller_identity" "current" {}

data "archive_file" "remediation_zip" {
  type        = "zip"
  source_file = "${path.module}/../lambda_remediation/handler.py"
  output_path = "${path.module}/remediation_lambda.zip"
}

data "aws_s3_bucket" "incident_reports" {
  bucket = "shopops-incident-reports-${data.aws_caller_identity.current.account_id}"
}

resource "aws_sns_topic" "cpu_alerts" {
  name = "shopops-node-cpu-alerts"

  tags = {
    Project = "shopops"
  }
}

resource "aws_lambda_function" "remediation" {
  function_name    = "shopops-cpu-incident-logger"
  role             = data.aws_iam_role.lab_role.arn
  handler          = "handler.lambda_handler"
  runtime          = "python3.12"
  filename         = data.archive_file.remediation_zip.output_path
  source_code_hash = data.archive_file.remediation_zip.output_base64sha256
  timeout          = 15

  environment {
    variables = {
      INCIDENTS_TABLE = aws_dynamodb_table.incidents.name
      REPORTS_BUCKET  = data.aws_s3_bucket.incident_reports.bucket
    }
  }

  tags = {
    Project = "shopops"
  }
}

resource "aws_lambda_permission" "allow_sns" {
  statement_id  = "AllowExecutionFromSNS"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.remediation.function_name
  principal     = "sns.amazonaws.com"
  source_arn    = aws_sns_topic.cpu_alerts.arn
}

resource "aws_sns_topic_subscription" "lambda_sub" {
  topic_arn = aws_sns_topic.cpu_alerts.arn
  protocol  = "lambda"
  endpoint  = aws_lambda_function.remediation.arn

  depends_on = [aws_lambda_permission.allow_sns]
}

resource "aws_cloudwatch_metric_alarm" "eks_node_cpu_high" {
  alarm_name          = "shopops-eks-node-cpu-gt-75"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  metric_name         = "node_cpu_utilization"
  namespace           = "ContainerInsights"
  period              = 60
  statistic           = "Average"
  threshold           = 75
  alarm_description   = "EKS node CPU utilization exceeded 75% for ShopOps"
  alarm_actions       = [aws_sns_topic.cpu_alerts.arn]
  treat_missing_data  = "notBreaching"

  dimensions = {
    ClusterName = aws_eks_cluster.shopops.name
  }

  tags = {
    Project = "shopops"
  }
}
