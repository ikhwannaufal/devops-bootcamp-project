data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }
}

locals {
  ssm_policy = {
    AmazonSSMManagedInstanceCore = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
  }
}

# Web server: public subnet, Elastic IP, can PULL from ECR
module "web_server" {
  source  = "terraform-aws-modules/ec2-instance/aws"
  version = "~> 6.0"

  name                   = "devops-web-server"
  ami                    = data.aws_ami.ubuntu.id
  ignore_ami_changes     = true
  instance_type          = "t3.micro"
  subnet_id              = module.vpc.public_subnets[0]
  private_ip             = "10.0.0.5"
  create_security_group  = false
  vpc_security_group_ids = [module.public_sg.id]
  key_name               = "ikhwannaufal-key"

  create_eip = true
  eip_tags   = { Name = "devops-web-eip" }

  create_iam_instance_profile = true
  iam_role_name               = "devops-web-server-role"
  iam_role_use_name_prefix    = false
  iam_role_policies = merge(local.ssm_policy, {
    ECRReadOnly = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly"
  })
}

# Permission slip: may read THREE secrets, the Ansible SSH key, the Grafana admin password and the tunnel token
resource "aws_iam_policy" "read_ansible_key" {
  name = "devops-read-ansible-key"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = "ssm:GetParameter"
      Resource = [
        "arn:aws:ssm:ap-southeast-1:*:parameter/devops-final-project/ansible-private-key",
        "arn:aws:ssm:ap-southeast-1:*:parameter/devops-final-project/grafana-admin-password",
        "arn:aws:ssm:ap-southeast-1:*:parameter/devops-final-project/tunnel-token",
      ]
    }]
  })
}

# Ansible controller: private subnet, can BUILD and PUSH to ECR
module "ansible_controller" {
  source  = "terraform-aws-modules/ec2-instance/aws"
  version = "~> 6.0"

  name                   = "devops-ansible-controller"
  ami                    = data.aws_ami.ubuntu.id
  ignore_ami_changes     = true
  instance_type          = "t3.small"
  subnet_id              = module.vpc.private_subnets[0]
  private_ip             = "10.0.0.135"
  create_security_group  = false
  vpc_security_group_ids = [module.private_sg.id]

  create_iam_instance_profile = true
  iam_role_name               = "devops-ansible-controller-role"
  iam_role_use_name_prefix    = false
  iam_role_policies = merge(local.ssm_policy, {
    ECRPowerUser   = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryPowerUser"
    ReadAnsibleKey = aws_iam_policy.read_ansible_key.arn
  })
  user_data                   = templatefile("userdata-controller.sh", {})
  user_data_replace_on_change = true
}

# Monitoring server: private subnet, SSM only
module "monitoring_server" {
  source  = "terraform-aws-modules/ec2-instance/aws"
  version = "~> 6.0"

  name                   = "devops-monitoring-server"
  ami                    = data.aws_ami.ubuntu.id
  ignore_ami_changes     = true
  instance_type          = "t3.small"
  subnet_id              = module.vpc.private_subnets[0]
  private_ip             = "10.0.0.136"
  create_security_group  = false
  vpc_security_group_ids = [module.private_sg.id]
  key_name               = "ikhwannaufal-key"

  create_iam_instance_profile = true
  iam_role_name               = "devops-monitoring-server-role"
  iam_role_use_name_prefix    = false
  iam_role_policies           = local.ssm_policy
}
