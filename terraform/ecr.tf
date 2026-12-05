locals {
  services = ["ui", "catalog", "cart", "orders", "checkout"]
}

resource "aws_ecr_repository" "retail" {
  for_each     = toset(local.services)
  name         = "retail-${each.key}"
  force_delete = true

  image_scanning_configuration {
    scan_on_push = true
  }

  tags = {
    Project = "shopops"
  }
}
