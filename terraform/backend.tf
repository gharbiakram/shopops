terraform {
  backend "s3" {
    bucket         = "shopops-tfstate-820866649583-1796300144"
    key            = "shopops/terraform.tfstate"
    region         = "us-east-1"
    dynamodb_table = "shopops-tf-locks"
    encrypt        = true
  }
}
