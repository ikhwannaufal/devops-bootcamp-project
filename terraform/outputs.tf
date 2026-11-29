output "web_public_ip" {
  description = "Elastic IP of the web server (point web.infratify.com here)"
  value       = module.web_server.public_ip
}

output "instance_ids" {
  description = "For: aws ssm start-session --target <id>"
  value = {
    web        = module.web_server.id
    controller = module.ansible_controller.id
    monitoring = module.monitoring_server.id
  }
}
