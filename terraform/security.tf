# Web server: public subnet
module "public_sg" {
  source  = "terraform-aws-modules/security-group/aws"
  version = "~> 6.0"

  name            = "devops-public-sg"
  description     = "Web server: HTTP from internet, node_exporter from monitoring, SSH from VPC"
  use_name_prefix = false
  vpc_id          = module.vpc.vpc_id

  ingress_rules = {
    http = {
      description = "HTTP from anywhere"
      cidr_ipv4   = "0.0.0.0/0"
      ip_protocol = "tcp"
      from_port   = 80
      to_port     = 80
    }
    node_exporter = {
      description = "node_exporter, monitoring server only"
      cidr_ipv4   = "10.0.0.136/32"
      ip_protocol = "tcp"
      from_port   = 9100
      to_port     = 9100
    }
    ssh = {
      description = "SSH from inside the VPC (Ansible controller)"
      cidr_ipv4   = "10.0.0.0/24"
      ip_protocol = "tcp"
      from_port   = 22
      to_port     = 22
    }
  }

  egress_rules = {
    all = { cidr_ipv4 = "0.0.0.0/0", ip_protocol = "-1" }
  }

  tags = { Name = "devops-public-sg" }
}

# Controller + monitoring: private subnet
module "private_sg" {
  source  = "terraform-aws-modules/security-group/aws"
  version = "~> 6.0"

  name            = "devops-private-sg"
  description     = "Private servers: SSH from inside the VPC only"
  use_name_prefix = false
  vpc_id          = module.vpc.vpc_id

  ingress_rules = {
    ssh = {
      description = "SSH from inside the VPC (Ansible controller)"
      cidr_ipv4   = "10.0.0.0/24"
      ip_protocol = "tcp"
      from_port   = 22
      to_port     = 22
    }
  }

  egress_rules = {
    all = { cidr_ipv4 = "0.0.0.0/0", ip_protocol = "-1" }
  }

  tags = { Name = "devops-private-sg" }
}
