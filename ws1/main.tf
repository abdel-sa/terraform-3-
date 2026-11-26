# aws provider: übersetzt den code in aufrufe der aws api
terraform { # einstellungen für terraform selbst, nicht für aws
  required_providers {
    aws = {
      source  = "hashicorp/aws" # aws plugin
      version = "~> 5.0"
    }
  }
}

provider "aws" { #konfiguriert das aws plugin
  region = "us-east-1" # 
}

# bestehende default vpc auslesen, es wird keine neue erstellt
data "aws_vpc" "default" { 
  default = true
}

# aktuelles ubuntu 22.04 image von canonical ermitteln
# die ami id unterscheidet sich je region, daher keine feste id
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # canonical; dadurch keine fremden, unvertrauenswürdige images

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*"]
  }
}

# security group: firewall für den webserver
resource "aws_security_group" "web" { # resource = erstell
  name        = "web-sg"
  description = "http eingehend, ausgehend alles erlaubt"
  vpc_id      = data.aws_vpc.default.id # sg wird im default vpc von aws angelegt

  # eingehender verkehr: tcp port 80 (http) für alle, damit die seite aufrufbar ist
  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"] # alle ipv4 adressen
  }

  # ausgehender verkehr: alles erlaubt, nötig für den download von apache
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1" # -1 = alle protokolle
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# ec2 instanz (virtuelle maschine)
resource "aws_instance" "web" {
  ami                         = data.aws_ami.ubuntu.id      # ubuntu image von oben
  instance_type               = "t2.micro"                  # kleinste instanzgröße
  vpc_security_group_ids      = [aws_security_group.web.id] # firewall zuweisen
  associate_public_ip_address = true                        # öffentliche ip für zugriff von außen

  # startskript, läuft einmalig beim ersten boot:
  # apache installieren, starten, autostart aktivieren, startseite anlegen
  user_data = <<-EOF
    #!/bin/bash
    sudo apt-get update
    sudo apt-get install -y apache2
    sudo systemctl start apache2
    sudo systemctl enable apache2
    echo "<h1>Hello World</h1>" | sudo tee /var/www/html/index.html
  EOF

  # name zur identifikation in der aws konsole
  tags = {
    Name = "terraform-webserver"
  }
}

# öffentliche dns adresse ausgeben, zum testen der erreichbarkeit im browser
output "public_dns" {
  value = aws_instance.web.public_dns
}
