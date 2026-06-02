output "random_suffix" {
  value = local.random_suffix
}

output "aws_region" {
  value = data.aws_region.current.name
}

output "scripts_bucket_name" {
  value = aws_s3_bucket.scripts.bucket
}

output "scripts_bucket_arn" {
  value = aws_s3_bucket.scripts.arn
}

output "storage_bucket_name" {
  value = aws_s3_bucket.storage.bucket
}

output "storage_bucket_arn" {
  value = aws_s3_bucket.storage.arn
}

output "glue_test_script_s3_uri" {
  value = "s3://${aws_s3_bucket.scripts.bucket}/${aws_s3_object.glue_test_script.key}"
}

output "lambda_test_zip_s3_uri" {
  value = "s3://${aws_s3_bucket.scripts.bucket}/${aws_s3_object.lambda_test_zip.key}"
}

output "rds_endpoint" {
  value = aws_db_instance.source.endpoint
}

output "rds_address" {
  value = aws_db_instance.source.address
}

output "rds_port" {
  value = aws_db_instance.source.port
}

output "rds_arn" {
  value = aws_db_instance.source.arn
}

output "rds_id" {
  value = aws_db_instance.source.id
}

output "glue_connection_name" {
  value = aws_glue_connection.rds_vpc.name
}

output "glue_connection_arn" {
  value = aws_glue_connection.rds_vpc.arn
}

output "glue_job_name" {
  value = aws_glue_job.etl.name
}

output "glue_job_arn" {
  value = aws_glue_job.etl.arn
}

output "glue_role_arn" {
  value = aws_iam_role.glue.arn
}

output "vpc_id" {
  value = aws_vpc.main.id
}

output "private_subnet_ids" {
  value = [aws_subnet.private_a.id, aws_subnet.private_b.id]
}

output "public_subnet_ids" {
  value = [aws_subnet.public_a.id, aws_subnet.public_b.id]
}

output "glue_security_group_id" {
  value = aws_security_group.glue.id
}

output "rds_security_group_id" {
  value = aws_security_group.rds.id
}
