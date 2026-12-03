#!/bin/bash
# The controller runs this ONCE, as root, the first time it boots.

# 1. Install the tools
# Keep trying until it works: on a fresh apply the NAT gateway may not be ready yet
until apt-get update && apt-get install -y git ansible; do
  sleep 10
done
snap install aws-cli --classic

# 2. Take the SSH key out of the safe box (SSM Parameter Store)
mkdir -p /home/ubuntu/.ssh
until /snap/bin/aws ssm get-parameter --region ap-southeast-1 \
  --name /devops-final-project/ansible-private-key \
  --with-decryption --query Parameter.Value --output text \
  > /home/ubuntu/.ssh/id_ed25519; do
  sleep 10
done
chmod 600 /home/ubuntu/.ssh/id_ed25519
chown -R ubuntu:ubuntu /home/ubuntu/.ssh

# 3. Download the project repo
sudo -u ubuntu git clone https://github.com/ikhwannaufal/devops-bootcamp-project.git /home/ubuntu/devops-bootcamp-project
