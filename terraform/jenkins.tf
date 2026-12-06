variable "my_ip" {
  description = "Public IP allowed to reach Jenkins (without /32)"
  type        = string
  default     = "105.110.83.163"
}

data "aws_ami" "al2023" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023*-x86_64"]
  }
}

resource "aws_security_group" "jenkins" {
  name        = "shopops-jenkins-sg"
  description = "Jenkins UI reachable from my IP only"
  vpc_id      = aws_vpc.main.id

  ingress {
    description = "Jenkins UI"
    from_port   = 8080
    to_port     = 8080
    protocol    = "tcp"
    cidr_blocks = ["${var.my_ip}/32"]
  }

  ingress {
    description = "GitHub webhooks"
    from_port   = 8080
    to_port     = 8080
    protocol    = "tcp"
    cidr_blocks = var.github_hook_cidrs
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "shopops-jenkins-sg" }
}

resource "aws_instance" "jenkins" {
  ami                         = data.aws_ami.al2023.id
  instance_type               = "t3.small"
  subnet_id                   = aws_subnet.public[0].id
  vpc_security_group_ids      = [aws_security_group.jenkins.id]
  iam_instance_profile        = "LabInstanceProfile"
  associate_public_ip_address = true
  user_data_replace_on_change = true

  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  root_block_device {
    volume_size = 20
    volume_type = "gp3"
  }

  user_data = replace(<<-EOT
    #!/bin/bash
    set -x
    exec > /var/log/user-data.log 2>&1

    # keep /tmp on disk (tmpfs is under 1 GB and makes Jenkins take its node offline)
    systemctl mask tmp.mount
    umount /tmp || true
    chmod 1777 /tmp

    # swap file (t3.small has only 2 GB RAM)
    dd if=/dev/zero of=/swapfile bs=1M count=2048
    chmod 600 /swapfile
    mkswap /swapfile
    swapon /swapfile

    # Docker, Git, Java
    dnf install -y docker git fontconfig java-21-amazon-corretto
    systemctl enable --now docker

    # kubectl
    KVER=$(curl -sL https://dl.k8s.io/release/stable.txt)
    curl -sLo /usr/local/bin/kubectl https://dl.k8s.io/release/$KVER/bin/linux/amd64/kubectl
    chmod +x /usr/local/bin/kubectl

    # Trivy
    cat > /etc/yum.repos.d/trivy.repo <<'REPO'
    [trivy]
    name=Trivy repository
    baseurl=https://aquasecurity.github.io/trivy-repo/rpm/releases/$basearch/
    gpgcheck=0
    enabled=1
    REPO
    dnf install -y trivy

    # Jenkins
    curl -sLo /etc/yum.repos.d/jenkins.repo https://pkg.jenkins.io/redhat-stable/jenkins.repo
    rpm --import https://pkg.jenkins.io/redhat-stable/jenkins.io-2023.key
    dnf install -y jenkins
    usermod -aG docker jenkins
    systemctl enable --now jenkins
  EOT
  , "\r", "")

  tags = { Name = "shopops-jenkins" }

  lifecycle {
    ignore_changes = [user_data]
  }
}

output "jenkins_url" {
  value = "http://${aws_instance.jenkins.public_ip}:8080"
}


variable "github_hook_cidrs" {
  description = "GitHub webhook source ranges (from api.github.com/meta, hooks, IPv4 only)"
  type        = list(string)
  default     = ["9.234.106.48/28", "9.234.98.160/28", "9.234.98.176/28", "192.30.252.0/22", "185.199.108.0/22", "140.82.112.0/20", "143.55.64.0/20"]
}

