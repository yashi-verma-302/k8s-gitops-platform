terraform {
  backend "s3" {
    bucket         = "CHANGE-ME-tfstate-k8s-gitops" # from terraform/bootstrap output
    key            = "envs/dev/terraform.tfstate"
    region         = "ap-south-1"
    dynamodb_table = "terraform-locks"
    encrypt        = true
  }
}
