variable "aws_region" {
  type        = string
  description = "Target AWS region for infrastructure deployment"
  default     = "ap-southeast-2"

  validation {
    condition     = can(regex("^[a-z]{2}-[a-z]+-[0-9]+$", var.aws_region))
    error_message = "aws_region must be a valid AWS region identifier (e.g., ap-southeast-2)."
  }
}

variable "instance_type" {
  type        = string
  description = "EC2 instance size (free tier eligible)"
  default     = "t3.micro"

  validation {
    condition     = contains(["t2.micro", "t3.micro", "t3.small"], var.instance_type)
    error_message = "instance_type must be one of t2.micro, t3.micro, or t3.small to stay within academic budget."
  }
}

variable "instance_name" {
  type        = string
  description = "Name tag for the EC2 target instance"
  default     = "devops-web-server"
}

variable "environment" {
  type        = string
  description = "Deployment environment label"
  default     = "academic-demo"
}

variable "allowed_ssh_cidr" {
  type        = string
  description = "CIDR block allowed to SSH into the managed server (restrict to Control Node IP/32 or your IP/32)"
  default     = "0.0.0.0/0"

  validation {
    condition     = can(cidrhost(var.allowed_ssh_cidr, 0))
    error_message = "allowed_ssh_cidr must be a valid IPv4 CIDR block (e.g., 203.0.113.10/32)."
  }
}

variable "control_node_cidr" {
  type        = string
  description = "CIDR block of the Control/Monitoring Server allowed to connect to NRPE (port 5666)"
  default     = "10.0.0.0/8"

  validation {
    condition     = can(cidrhost(var.control_node_cidr, 0))
    error_message = "control_node_cidr must be a valid IPv4 CIDR block (e.g., 172.31.10.5/32)."
  }
}

variable "key_pair_name" {
  type        = string
  description = "Name of the AWS Key Pair to create"
  default     = "devops-web-server-key"
}

variable "web_server_count" {
  type        = number
  description = "Number of managed web servers"
  default     = 1

  validation {
    condition     = var.web_server_count >= 1 && floor(var.web_server_count) == var.web_server_count
    error_message = "web_server_count must be a positive whole number."
  }
}
