resource "aws_elasticache_subnet_group" "redis" {
  name       = var.name
  subnet_ids = module.vpc.database_subnets
}

resource "aws_elasticache_replication_group" "redis" {
  replication_group_id = var.name
  description          = "Job queue for ${var.name}"

  engine         = "redis"
  engine_version = "7.1"
  node_type      = var.redis_node_type
  port           = 6379

  num_cache_clusters         = 2
  automatic_failover_enabled = true
  multi_az_enabled           = true

  subnet_group_name  = aws_elasticache_subnet_group.redis.name
  security_group_ids = [aws_security_group.data.id]

  at_rest_encryption_enabled = true
  transit_encryption_enabled = var.redis_transit_encryption

  # Queue durability: the worker's jobs must survive a failover.
  snapshot_retention_limit = 1
  parameter_group_name     = aws_elasticache_parameter_group.queue.name
}

# noeviction: a full Redis rejects writes instead of silently dropping queued jobs.
resource "aws_elasticache_parameter_group" "queue" {
  name   = "${var.name}-queue"
  family = "redis7"

  parameter {
    name  = "maxmemory-policy"
    value = "noeviction"
  }
}
