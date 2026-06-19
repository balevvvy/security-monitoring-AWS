output "sensor_public_ip" {
  value       = aws_instance.sensor.public_ip
  description = "Public IP of Suricata Sensor V2"
}

output "grafana_public_ip" {
  value       = aws_instance.grafana.public_ip
  description = "Public IP of Grafana Server V2"
}

output "target_public_ip" {
  value       = aws_instance.target.public_ip
  description = "Public IP of Web Target V2"
}
