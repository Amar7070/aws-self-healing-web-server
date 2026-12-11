output "instance_id" {
  description = "EC2 managed web server instance ID"
  value       = aws_instance.web[0].id
}

output "public_ip" {
  description = "Public IPv4 address of the managed web server"
  value       = aws_instance.web[0].public_ip
}

output "private_ip" {
  description = "Private IPv4 address of the managed web server"
  value       = aws_instance.web[0].private_ip
}

output "public_dns" {
  description = "Public DNS hostname of the managed web server"
  value       = aws_instance.web[0].public_dns
}

output "website_url" {
  description = "URL to access the live website and monitoring dashboard"
  value       = "http://${aws_instance.web[0].public_ip}/"
}

output "nrpe_endpoint" {
  description = "NRPE agent endpoint on the managed web server"
  value       = "${aws_instance.web[0].public_ip}:5666"
}

output "ssh_command" {
  description = "Command to SSH into the managed web server from Control Node"
  value       = "ssh -i id_rsa ubuntu@${aws_instance.web[0].public_ip}"
}

output "web_servers" {
  description = "All managed web servers in inventory order"
  value = [for server in aws_instance.web : {
    instance_id = server.id
    public_ip   = server.public_ip
    private_ip  = server.private_ip
  }]
}
