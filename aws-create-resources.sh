#!/bin/bash -l

export AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-eu-central-1}"

# Check if SSH public key exists and is readable
if [[ ! -f ~/.ssh/id_rsa.pub ]]; then
  echo "ERROR: SSH public key file ~/.ssh/id_rsa.pub does not exist"
  echo "Please generate an SSH key pair first using: ssh-keygen -t rsa -b 4096"
  exit 1
fi

if [[ ! -r ~/.ssh/id_rsa.pub ]]; then
  echo "ERROR: SSH public key file ~/.ssh/id_rsa.pub is not readable"
  echo "Please check file permissions: chmod 644 ~/.ssh/id_rsa.pub"
  exit 1
fi

echo "Creating Security Group"
GROUP_ID=$(aws ec2 create-security-group --group-name wireguard --description "Wireguard" | jq -r '.GroupId')
aws ec2 authorize-security-group-ingress --group-id $GROUP_ID --ip-permissions IpProtocol=tcp,FromPort=22,ToPort=22,IpRanges='[{CidrIp=0.0.0.0/0,Description="SSH port 22 IPv4"}]'
aws ec2 authorize-security-group-ingress --group-id $GROUP_ID --ip-permissions IpProtocol=tcp,FromPort=22,ToPort=22,Ipv6Ranges='[{CidrIpv6=::/0,Description="SSH port 22 IPv6"}]'
aws ec2 authorize-security-group-ingress --group-id $GROUP_ID --ip-permissions IpProtocol=tcp,FromPort=443,ToPort=443,IpRanges='[{CidrIp=0.0.0.0/0,Description="SSH port 443"}]'
aws ec2 authorize-security-group-ingress --group-id $GROUP_ID --ip-permissions IpProtocol=tcp,FromPort=443,ToPort=443,Ipv6Ranges='[{CidrIpv6=::/0,Description="SSH port 443 IPv6"}]'
aws ec2 authorize-security-group-ingress --group-id $GROUP_ID --ip-permissions IpProtocol=udp,FromPort=443,ToPort=443,IpRanges='[{CidrIp=0.0.0.0/0,Description="Wireguard IPv4"}]'
aws ec2 authorize-security-group-ingress --group-id $GROUP_ID --ip-permissions IpProtocol=udp,FromPort=443,ToPort=443,Ipv6Ranges='[{CidrIpv6=::/0,Description="Wireguard IPv6"}]'
aws ec2 authorize-security-group-ingress --group-id $GROUP_ID --ip-permissions IpProtocol=udp,FromPort=60000,ToPort=61000,IpRanges='[{CidrIp=0.0.0.0/0,Description="mosh IPv4"}]'
aws ec2 authorize-security-group-ingress --group-id $GROUP_ID --ip-permissions IpProtocol=udp,FromPort=60000,ToPort=61000,Ipv6Ranges='[{CidrIpv6=::/0,Description="mosh IPv6"}]'
aws ec2 authorize-security-group-ingress --group-id $GROUP_ID --ip-permissions IpProtocol=icmp,FromPort=8,ToPort=-1,IpRanges='[{CidrIp=0.0.0.0/0,Description="ICMP ping"}]'

echo "Importing ssh public key"
KEY_NAME=$(aws ec2 import-key-pair --key-name "Wireguard" --public-key-material fileb://<(cat ~/.ssh/id_rsa.pub) | jq -r '.KeyName')

echo "Starting instance"

AMI_ID=$(aws ssm get-parameter --name /aws/service/ami-amazon-linux-latest/al2023-ami-kernel-6.1-arm64 --query 'Parameter.Value' --output text)

INSTANCE_ID=$(aws ec2 run-instances \
  --image-id "$AMI_ID" \
  --instance-type t4g.micro \
  --key-name "$KEY_NAME" \
  --security-group-ids "$GROUP_ID" \
  --block-device-mappings '[{"DeviceName":"/dev/sda1","Ebs":{"Encrypted":true,"VolumeSize":20}}]' \
  --tag-specifications 'ResourceType=instance,Tags=[{Key="Name",Value="wireguard"}]' \
  --instance-initiated-shutdown-behavior stop \
  --credit-specification CpuCredits=standard |
  jq -r '.Instances[0].InstanceId')

echo "Instance ID in $AWS_DEFAULT_REGION is $INSTANCE_ID"

echo "Looking for unassociated Elastic IP"
read -r ALLOC_ID PUBLIC_IP < <(aws ec2 describe-addresses \
  --filters Name=domain,Values=vpc \
  --query "Addresses[?AssociationId==null].[AllocationId,PublicIp]" \
  --output text | head -n1)

if [[ -z "$ALLOC_ID" ]]; then
  echo "No free Elastic IP found; allocating a new one"
  ALLOC_ID=$(aws ec2 allocate-address --domain vpc --query 'AllocationId' --output text)
  PUBLIC_IP=$(aws ec2 describe-addresses --allocation-ids "$ALLOC_ID" --query 'Addresses[0].PublicIp' --output text)
fi

echo "Waiting for instance to be running..."
aws ec2 wait instance-running --instance-ids "$INSTANCE_ID"

echo "Associating Elastic IP $PUBLIC_IP ($ALLOC_ID) to $INSTANCE_ID"
aws ec2 associate-address --instance-id "$INSTANCE_ID" --allocation-id "$ALLOC_ID" >/dev/null
echo "Done. Public IP: $PUBLIC_IP"
