# workshop 3: zwei webserver hinter einem load balancer
# baut auf workshop 2 auf (eigene vpc), läuft über github actions

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  # state liegt nicht lokal, sondern in einem s3-bucket.
  # bucket-name und key kommen im workflow über -backend-config dazu,
  # damit apply- und destroy-workflow denselben state sehen
  backend "s3" {}
}

# region us-east-1, zugangsdaten kommen aus den github secrets (umgebungsvariablen)
provider "aws" {
  region = "us-east-1"
}

# wie viele webserver erstellt werden
variable "instance_count" {
  description = "anzahl der ec2 instanzen hinter dem load balancer"
  type        = number
  default     = 2
}

# neuestes ubuntu 22.04 image von canonical
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"]

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*"]
  }
}

# eigenes netzwerk wie in workshop 2
resource "aws_vpc" "main" {
  cidr_block = "10.0.0.0/16"

  tags = {
    Name = "ws3-vpc"
  }
}

# verbindung der vpc ins internet
resource "aws_internet_gateway" "gw" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "ws3-igw"
  }
}

# alles außerhalb der vpc geht über das gateway raus
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.gw.id
  }

  tags = {
    Name = "ws3-rt"
  }
}

# zwei subnets in zwei verschiedenen availability zones.
# der application load balancer verlangt mindestens zwei zonen,
# deshalb reicht das eine subnet aus workshop 2 nicht mehr
resource "aws_subnet" "public" {
  count                   = 2
  vpc_id                  = aws_vpc.main.id
  cidr_block              = "10.0.${count.index + 1}.0/24"          # 10.0.1.0/24 und 10.0.2.0/24
  availability_zone       = ["us-east-1a", "us-east-1b"][count.index]
  map_public_ip_on_launch = true # instanzen bekommen eine öffentliche ip, damit sie apache herunterladen können

  tags = {
    Name = "ws3-subnet-${count.index + 1}"
  }
}

# beide subnets mit der route table verbinden
resource "aws_route_table_association" "public" {
  count          = 2
  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

# firewall für den load balancer: http von überall rein, alles raus
resource "aws_security_group" "lb" {
  name        = "ws3-lb-sg"
  description = "http von ueberall zum load balancer"
  vpc_id      = aws_vpc.main.id

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# firewall für die webserver: http nur vom load balancer,
# direkt aus dem internet kommt man nicht auf die server
resource "aws_security_group" "web" {
  name        = "ws3-web-sg"
  description = "http nur vom load balancer"
  vpc_id      = aws_vpc.main.id

  ingress {
    from_port       = 80
    to_port         = 80
    protocol        = "tcp"
    security_groups = [aws_security_group.lb.id]
  }

  # ausgehend alles, damit apache installiert werden kann
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# die webserver. mit count entstehen mehrere gleiche instanzen,
# sie werden abwechselnd auf die beiden subnets verteilt
resource "aws_instance" "web" {
  count                  = var.instance_count
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = "t2.micro"
  subnet_id              = aws_subnet.public[count.index % 2].id
  vpc_security_group_ids = [aws_security_group.web.id]

  # apache installieren; die startseite zeigt die nummer des servers,
  # so sieht man im browser, dass der load balancer verteilt
  user_data = <<-EOF
    #!/bin/bash
    sudo apt-get update
    sudo apt-get install -y apache2
    sudo systemctl start apache2
    sudo systemctl enable apache2
    echo "<h1>Hello World von Server ${count.index + 1}</h1>" | sudo tee /var/www/html/index.html
  EOF

  tags = {
    Name = "ws3-webserver-${count.index + 1}"
  }
}

# der application load balancer, öffentlich erreichbar, liegt in beiden subnets
resource "aws_lb" "web" {
  name               = "ws3-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.lb.id]
  subnets            = aws_subnet.public[*].id
}

# target group: die gruppe der server, an die der load balancer weiterleitet.
# der health check prüft "/" und schickt nur an gesunde server
resource "aws_lb_target_group" "web" {
  name     = "ws3-tg"
  port     = 80
  protocol = "HTTP"
  vpc_id   = aws_vpc.main.id

  health_check {
    path    = "/"
    matcher = "200"
  }
}

# jede instanz in die target group eintragen
resource "aws_lb_target_group_attachment" "web" {
  count            = var.instance_count
  target_group_arn = aws_lb_target_group.web.arn
  target_id        = aws_instance.web[count.index].id
  port             = 80
}

# listener: nimmt anfragen auf port 80 an und gibt sie an die target group weiter
resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.web.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.web.arn
  }
}

# dns-adresse des load balancers, die im browser aufgerufen wird
output "lb_dns_name" {
  value = aws_lb.web.dns_name
}
