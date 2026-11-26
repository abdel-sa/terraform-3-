# aws-plugin, übersetzt meinen code in anfragen an aws
terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

# region us-east-1, zugangsdaten holt sich terraform aus ~/.aws/credentials
provider "aws" {
  region = "us-east-1"
}

# sucht das neueste ubuntu 22.04 image, owner ist canonical
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"]

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*"]
  }
}

# mein eigenes netzwerk, 10.0.0.0/16 ist der ip-bereich darin
resource "aws_vpc" "main" {
  cidr_block = "10.0.0.0/16"

  tags = {
    Name = "ws2-vpc"
  }
}

# internet gateway, die verbindung der vpc nach draußen
resource "aws_internet_gateway" "gw" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "ws2-igw"
  }
}

# alles, was nicht im eigenen netz bleibt, geht über das gateway raus
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.gw.id
  }

  tags = {
    Name = "ws2-rt"
  }
}

# teilnetz der vpc, in dem der server liegt
resource "aws_subnet" "public" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.0.1.0/24"
  availability_zone = "us-east-1a"

  tags = {
    Name = "ws2-subnet"
  }
}

# verknüpft subnet und route table, sonst wird die route nicht genutzt
resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}

# firewall für den webserver
resource "aws_security_group" "web" {
  name        = "ws2-web-sg"
  description = "http eingehend, ausgehend alles erlaubt"
  vpc_id      = aws_vpc.main.id

  # eingehend nur http (port 80)
  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # ausgehend alles, damit apache installiert werden kann
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# virtuelle netzwerkkarte mit fester privater ip und der firewall
resource "aws_network_interface" "web" {
  subnet_id       = aws_subnet.public.id
  private_ips     = ["10.0.1.10"]
  security_groups = [aws_security_group.web.id]

  tags = {
    Name = "ws2-eni"
  }
}

# feste öffentliche ip, hängt an der netzwerkkarte
resource "aws_eip" "web" {
  domain                    = "vpc"
  network_interface         = aws_network_interface.web.id
  associate_with_private_ip = "10.0.1.10"

  # instanz muss zuerst laufen, sonst gibt aws einen fehler
  depends_on = [aws_internet_gateway.gw, aws_instance.web]
}

# der server (ec2, t2.micro, ubuntu)
resource "aws_instance" "web" {
  ami           = data.aws_ami.ubuntu.id
  instance_type = "t2.micro"

  # nutzt die netzwerkkarte von oben
  network_interface {
    network_interface_id = aws_network_interface.web.id
    device_index         = 0
  }

  # läuft beim ersten start: apache installieren, starten, hello-world-seite
  user_data = <<-EOF
    #!/bin/bash
    sudo apt-get update
    sudo apt-get install -y apache2
    sudo systemctl start apache2
    sudo systemctl enable apache2
    echo "<h1>Hello World</h1>" | sudo tee /var/www/html/index.html
  EOF

  tags = {
    Name = "ws2-webserver"
  }
}

# gibt die öffentliche ip aus, zum testen im browser
output "public_ip" {
  value = aws_eip.web.public_ip
}
