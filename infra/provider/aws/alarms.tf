variable "alarm_emails" {
  type        = list(string)
  default     = []
  description = "Addresses subscribed to the alarm topic; each must confirm the subscription email."
}

# Postgres max_connections scales with instance memory; set to about 80% of it.
variable "db_connections_alarm_threshold" {
  type    = number
  default = 700
}

resource "aws_sns_topic" "alarms" {
  name = "${var.name}-alarms"
}

resource "aws_sns_topic_subscription" "email" {
  for_each = toset(var.alarm_emails)

  topic_arn = aws_sns_topic.alarms.arn
  protocol  = "email"
  endpoint  = each.value
}

locals {
  rds_alarms = {
    cpu = {
      metric    = "CPUUtilization", stat = "Average", operator = "GreaterThanThreshold"
      threshold = 80, description = "RDS CPU above 80%"
    }
    free-storage = {
      metric    = "FreeStorageSpace", stat = "Minimum", operator = "LessThanThreshold"
      threshold = 10 * 1024 * 1024 * 1024, description = "RDS free storage below 10 GiB"
    }
    connections = {
      metric    = "DatabaseConnections", stat = "Maximum", operator = "GreaterThanThreshold"
      threshold = var.db_connections_alarm_threshold, description = "RDS connections near max_connections"
    }
    freeable-memory = {
      metric    = "FreeableMemory", stat = "Minimum", operator = "LessThanThreshold"
      threshold = 512 * 1024 * 1024, description = "RDS freeable memory below 512 MiB"
    }
  }

  redis_nodes = [for i in range(2) : format("%s-%03d", var.name, i + 1)]

  redis_metrics = {
    engine-cpu = {
      metric    = "EngineCPUUtilization", stat = "Average", operator = "GreaterThanThreshold"
      threshold = 80, description = "Redis engine CPU above 80%"
    }
    # Queue data must not be evicted or rejected, so memory headroom matters.
    memory = {
      metric    = "DatabaseMemoryUsagePercentage", stat = "Maximum", operator = "GreaterThanThreshold"
      threshold = 80, description = "Redis memory above 80%"
    }
    evictions = {
      metric    = "Evictions", stat = "Sum", operator = "GreaterThanThreshold"
      threshold = 0, description = "Redis is evicting keys"
    }
  }

  redis_alarms = {
    for pair in setproduct(local.redis_nodes, keys(local.redis_metrics)) :
    "${pair[0]}-${pair[1]}" => merge(local.redis_metrics[pair[1]], { node = pair[0] })
  }
}

resource "aws_cloudwatch_metric_alarm" "rds" {
  for_each = local.rds_alarms

  alarm_name          = "${var.name}-rds-${each.key}"
  alarm_description   = each.value.description
  namespace           = "AWS/RDS"
  metric_name         = each.value.metric
  statistic           = each.value.stat
  comparison_operator = each.value.operator
  threshold           = each.value.threshold
  period              = 300
  evaluation_periods  = 3
  treat_missing_data  = "notBreaching"

  dimensions = {
    DBInstanceIdentifier = aws_db_instance.postgres.identifier
  }

  alarm_actions = [aws_sns_topic.alarms.arn]
  ok_actions    = [aws_sns_topic.alarms.arn]
}

resource "aws_cloudwatch_metric_alarm" "redis" {
  for_each = local.redis_alarms

  alarm_name          = "${var.name}-redis-${each.key}"
  alarm_description   = each.value.description
  namespace           = "AWS/ElastiCache"
  metric_name         = each.value.metric
  statistic           = each.value.stat
  comparison_operator = each.value.operator
  threshold           = each.value.threshold
  period              = 300
  evaluation_periods  = 3
  treat_missing_data  = "notBreaching"

  dimensions = {
    CacheClusterId = each.value.node
  }

  alarm_actions = [aws_sns_topic.alarms.arn]
  ok_actions    = [aws_sns_topic.alarms.arn]

  depends_on = [aws_elasticache_replication_group.redis]
}

output "alarm_topic_arn" {
  value = aws_sns_topic.alarms.arn
}
