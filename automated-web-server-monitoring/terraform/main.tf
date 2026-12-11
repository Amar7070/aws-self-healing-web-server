data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }

  filter {
    name   = "root-device-type"
    values = ["ebs"]
  }
}

# SSH Key Pair generation for secure automated deployment
resource "tls_private_key" "deployer" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

resource "aws_key_pair" "deployer" {
  key_name   = var.key_pair_name
  public_key = tls_private_key.deployer.public_key_openssh
}

resource "local_sensitive_file" "private_key" {
  content         = tls_private_key.deployer.private_key_pem
  filename        = "${path.module}/../id_rsa"
  file_permission = "0600"
}

# Security Group for Managed Web Server:
# - HTTP (80) open for public website access
# - SSH (22) restricted to allowed_ssh_cidr
# - NRPE (5666) restricted to control_node_cidr (never 0.0.0.0/0)
resource "aws_security_group" "web" {
  name        = "devops-web-server-sg"
  description = "Security group for DevOps Managed Web Server (HTTP, restricted SSH & NRPE)"

  ingress {
    description = "SSH administrative access"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.allowed_ssh_cidr]
  }

  ingress {
    description = "HTTP traffic for static website and dashboard"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "NRPE monitoring from Control/Monitoring Server only"
    from_port   = 5666
    to_port     = 5666
    protocol    = "tcp"
    cidr_blocks = [var.control_node_cidr]
  }

  egress {
    description = "Allow all outbound traffic"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name        = "devops-web-server-sg"
    Environment = var.environment
  }
}

moved {
  from = aws_instance.web
  to   = aws_instance.web[0]
}

resource "aws_instance" "web" {
  count = var.web_server_count

  ami                         = data.aws_ami.ubuntu.id
  instance_type               = var.instance_type
  key_name                    = aws_key_pair.deployer.key_name
  vpc_security_group_ids      = [aws_security_group.web.id]
  associate_public_ip_address = true

  root_block_device {
    volume_size           = 20
    volume_type           = "gp3"
    delete_on_termination = true
  }

  tags = {
    Name        = count.index == 0 ? var.instance_name : "${var.instance_name}-${count.index + 1}"
    Environment = var.environment
    Role        = "managed-web-server"
  }
}

# Automatically generate the Ansible inventory with Control/Monitoring node + Managed Web Server
resource "local_file" "ansible_inventory" {
  content         = <<-EOT
    [monitoring]
    control-node ansible_connection=local

    [webservers]
    %{for index, server in aws_instance.web~}
    ${index == 0 ? "target-node" : "target-node-${index + 1}"} ansible_host=${server.public_ip} ansible_private_ip=${server.private_ip} ansible_user=ubuntu ansible_ssh_private_key_file=../id_rsa
    %{endfor~}
  EOT
  filename        = "${path.module}/../ansible/inventory.ini"
  file_permission = "0644"
}
