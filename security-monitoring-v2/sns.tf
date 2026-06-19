resource "aws_sns_topic" "security_alerts" {
  name = "security-alerts-v2"
}

resource "aws_sns_topic_subscription" "email_sub" {
  topic_arn = aws_sns_topic.security_alerts.arn
  protocol  = "email"
  endpoint  = var.sns_email
}
