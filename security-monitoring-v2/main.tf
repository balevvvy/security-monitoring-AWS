terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

# Fetch the latest Ubuntu 24.04 LTS AMI
data "aws_ami" "ubuntu_24_04" {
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
}

# Use the existing LabRole provided by AWS Academy
data "aws_iam_role" "lab_role" {
  name = "LabRole"
}

# Use the existing LabInstanceProfile provided by AWS Academy
data "aws_iam_instance_profile" "lab_instance_profile" {
  name = "LabInstanceProfile"
}
