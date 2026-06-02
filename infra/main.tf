
# ─────────────────────────────────────────────────────────────────────────────
# Remote backend — state stored in S3, locking via DynamoDB
# (Provisioned by the bootstrap/ folder)
# ─────────────────────────────────────────────────────────────────────────────
terraform {
  backend "s3" {
    bucket         = "tfstate-etl-pipeline-r9hntky4"
    key            = "infra/terraform.tfstate"
    region         = "us-east-1"
    dynamodb_table = "tflock-etl-pipeline-r9hntky4"
    encrypt        = true
  }
}

terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
    local = {
      source  = "hashicorp/local"
      version = "~> 2.5"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.4"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

data "aws_region" "current" {}
data "aws_caller_identity" "current" {}
data "aws_availability_zones" "available" {
  state = "available"
}

resource "random_string" "suffix" {
  length  = 18
  upper   = false
  special = false
}

locals {
  random_suffix = random_string.suffix.result

  vpc_cidr = "10.20.0.0/16"

  public_subnet_cidrs = [
    "10.20.1.0/24",
    "10.20.2.0/24"
  ]

  private_subnet_cidrs = [
    "10.20.11.0/24",
    "10.20.12.0/24"
  ]

  glue_test_script_key  = "scripts/glue_test_script.py"
  glue_test_script_body = <<-EOF
print("Hello from TEST script")
EOF
  lambda_test_zip_path  = "${path.module}/lambda_test_artifact.zip"
}

resource "aws_vpc" "main" {
  cidr_block           = local.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = {
    Name = "etl-vpc-${local.random_suffix}"
  }
}

resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "etl-igw-${local.random_suffix}"
  }
}

resource "aws_subnet" "public_a" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = local.public_subnet_cidrs[0]
  availability_zone       = data.aws_availability_zones.available.names[0]
  map_public_ip_on_launch = true

  tags = {
    Name = "etl-public-a-${local.random_suffix}"
  }
}

resource "aws_subnet" "public_b" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = local.public_subnet_cidrs[1]
  availability_zone       = data.aws_availability_zones.available.names[1]
  map_public_ip_on_launch = true

  tags = {
    Name = "etl-public-b-${local.random_suffix}"
  }
}

resource "aws_subnet" "private_a" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = local.private_subnet_cidrs[0]
  availability_zone = data.aws_availability_zones.available.names[0]

  tags = {
    Name = "etl-private-a-${local.random_suffix}"
  }
}

resource "aws_subnet" "private_b" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = local.private_subnet_cidrs[1]
  availability_zone = data.aws_availability_zones.available.names[1]

  tags = {
    Name = "etl-private-b-${local.random_suffix}"
  }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }

  tags = {
    Name = "etl-public-rt-${local.random_suffix}"
  }
}

resource "aws_route_table_association" "public_a" {
  subnet_id      = aws_subnet.public_a.id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table_association" "public_b" {
  subnet_id      = aws_subnet.public_b.id
  route_table_id = aws_route_table.public.id
}

resource "aws_security_group" "rds" {
  name        = "etl-rds-sg-${local.random_suffix}"
  description = "RDS access for Glue"
  vpc_id      = aws_vpc.main.id

  ingress {
    description     = "MySQL from Glue"
    from_port       = 3306
    to_port         = 3306
    protocol        = "tcp"
    security_groups = [aws_security_group.glue.id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_security_group" "glue" {
  name        = "etl-glue-sg-${local.random_suffix}"
  description = "Glue job network access"
  vpc_id      = aws_vpc.main.id

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_db_subnet_group" "main" {
  name       = "etl-db-subnet-group-${local.random_suffix}"
  subnet_ids = [aws_subnet.private_a.id, aws_subnet.private_b.id]

  tags = {
    Name = "etl-db-subnet-group-${local.random_suffix}"
  }
}

resource "aws_db_instance" "source" {
  identifier                          = "etl-source-db-${local.random_suffix}"
  allocated_storage                   = 20
  engine                              = "mysql"
  engine_version                      = "8.0"
  instance_class                      = var.rds_instance_class
  db_name                             = var.rds_db_name
  username                            = var.rds_master_username
  password                            = var.rds_master_password
  parameter_group_name                = "default.mysql8.0"
  db_subnet_group_name                = aws_db_subnet_group.main.name
  vpc_security_group_ids              = [aws_security_group.rds.id]
  publicly_accessible                 = false
  multi_az                            = false
  skip_final_snapshot                 = true
  apply_immediately                   = true
  backup_retention_period             = 0
  auto_minor_version_upgrade          = true
  storage_encrypted                   = true
  deletion_protection                 = false
  iam_database_authentication_enabled = false

  tags = {
    Name = "etl-source-db-${local.random_suffix}"
  }
}

resource "aws_s3_bucket" "scripts" {
  bucket        = "etl-scripts-${local.random_suffix}"
  force_destroy = true

  tags = {
    Name = "etl-scripts-${local.random_suffix}"
  }
}

resource "aws_s3_bucket" "storage" {
  bucket        = "etl-storage-${local.random_suffix}"
  force_destroy = true

  tags = {
    Name = "etl-storage-${local.random_suffix}"
  }
}

resource "aws_s3_bucket_versioning" "scripts" {
  bucket = aws_s3_bucket.scripts.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_versioning" "storage" {
  bucket = aws_s3_bucket.storage.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "scripts" {
  bucket = aws_s3_bucket.scripts.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "storage" {
  bucket = aws_s3_bucket.storage.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "scripts" {
  bucket                  = aws_s3_bucket.scripts.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_public_access_block" "storage" {
  bucket                  = aws_s3_bucket.storage.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_object" "glue_test_script" {
  bucket  = aws_s3_bucket.scripts.id
  key     = local.glue_test_script_key
  content = local.glue_test_script_body
  etag    = md5(local.glue_test_script_body)
}

resource "local_file" "lambda_code" {
  filename = "${path.module}/lambda_function.py"
  content  = <<EOF
def lambda_handler(event, context):
    return {
        "statusCode": 200,
        "body": "Hello World"
    }
EOF
}

data "archive_file" "lambda_zip" {
  type        = "zip"
  source_file = local_file.lambda_code.filename
  output_path = local.lambda_test_zip_path
}

resource "aws_s3_object" "lambda_test_zip" {
  bucket = aws_s3_bucket.scripts.id
  key    = "artifacts/lambda_test_artifact.zip"
  source = data.archive_file.lambda_zip.output_path
}

resource "aws_iam_role" "glue" {
  name = "etl-glue-role-${local.random_suffix}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "glue.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "glue_service" {
  role       = aws_iam_role.glue.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSGlueServiceRole"
}

resource "aws_iam_role_policy_attachment" "glue_admin" {
  role       = aws_iam_role.glue.name
  policy_arn = "arn:aws:iam::aws:policy/AdministratorAccess"
}

resource "aws_iam_role_policy" "glue_s3_rds" {
  name = "etl-glue-inline-${local.random_suffix}"
  role = aws_iam_role.glue.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "s3:*",
          "rds:*",
          "ec2:*",
          "logs:*",
          "cloudwatch:*",
          "glue:*"
        ]
        Resource = "*"
      }
    ]
  })
}

resource "aws_glue_connection" "rds_vpc" {
  name            = "etl-glue-connection-${local.random_suffix}"
  connection_type = "JDBC"

  connection_properties = {
    JDBC_CONNECTION_URL = "jdbc:mysql://${aws_db_instance.source.address}:${aws_db_instance.source.port}/${var.rds_db_name}"
    USERNAME            = var.rds_master_username
    PASSWORD            = var.rds_master_password
  }

  physical_connection_requirements {
    availability_zone      = aws_subnet.private_a.availability_zone
    security_group_id_list = [aws_security_group.glue.id, aws_security_group.rds.id]
    subnet_id              = aws_subnet.private_a.id
  }
}

resource "aws_glue_job" "etl" {
  name              = "etl-job-${local.random_suffix}"
  role_arn          = aws_iam_role.glue.arn
  glue_version      = "5.0"
  number_of_workers = 2
  worker_type       = "G.1X"
  timeout           = 60
  max_retries       = 0
  connections       = [aws_glue_connection.rds_vpc.name]

  command {
    name            = "glueetl"
    python_version  = "3"
    script_location = "s3://${aws_s3_bucket.scripts.bucket}/${aws_s3_object.glue_test_script.key}"
  }

  default_arguments = {
    "--job-language"                     = "python"
    "--enable-continuous-cloudwatch-log" = "true"
    "--enable-continuous-log-filter"     = "true"
    "--enable-metrics"                   = ""
    "--TempDir"                          = "s3://${aws_s3_bucket.storage.bucket}/temp/"
    "--SOURCE_S3_BUCKET"                 = aws_s3_bucket.storage.bucket
    "--TARGET_S3_BUCKET"                 = aws_s3_bucket.storage.bucket
    "--RDS_ENDPOINT"                     = aws_db_instance.source.address
    "--RDS_PORT"                         = tostring(aws_db_instance.source.port)
    "--RDS_DATABASE"                     = var.rds_db_name
    "--RDS_USERNAME"                     = var.rds_master_username
    "--RDS_PASSWORD"                     = var.rds_master_password
  }

  execution_property {
    max_concurrent_runs = 1
  }

  depends_on = [
    aws_s3_object.glue_test_script,
    aws_iam_role_policy_attachment.glue_service,
    aws_iam_role_policy_attachment.glue_admin,
    aws_iam_role_policy.glue_s3_rds
  ]
}
