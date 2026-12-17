# ECS Fargate cluster, task definitions, and services

variable "environment" {
  type        = string
  description = "Environment name (dev, prod)"
}

variable "project" {
  type        = string
  default     = "palateful"
  description = "Project name"
}

variable "aws_region" {
  type        = string
  default     = "us-east-1"
  description = "AWS region"
}

variable "subnet_ids" {
  type        = list(string)
  description = "Subnet IDs for ECS tasks"
}

variable "security_group_ids" {
  type        = list(string)
  description = "Security group IDs for ECS tasks"
}

variable "execution_role_arn" {
  type        = string
  description = "ECS task execution role ARN"
}

variable "api_task_role_arn" {
  type        = string
  description = "IAM role ARN for API task"
}

variable "worker_task_role_arn" {
  type        = string
  description = "IAM role ARN for Worker task"
}

variable "migrator_task_role_arn" {
  type        = string
  description = "IAM role ARN for Migrator task"
}

variable "api_image" {
  type        = string
  description = "Full ECR image URI for API (with tag)"
}

variable "worker_image" {
  type        = string
  description = "Full ECR image URI for Worker (with tag)"
}

variable "migrator_image" {
  type        = string
  description = "Full ECR image URI for Migrator (with tag)"
}

variable "api_target_group_arn" {
  type        = string
  description = "ALB target group ARN for API"
}

variable "db_master_secret_arn" {
  type        = string
  description = "ARN of the RDS-managed Secrets Manager secret containing username/password JSON. DB_PASSWORD is pulled from the 'password' JSON key at task start, which eliminates drift between RDS and a separately-maintained DATABASE_URL secret."
}

variable "db_host" {
  type        = string
  description = "RDS hostname (no port)"
}

variable "db_port" {
  type        = number
  default     = 5432
  description = "RDS port"
}

variable "db_name" {
  type        = string
  description = "PostgreSQL database name"
}

variable "db_username" {
  type        = string
  description = "PostgreSQL username"
}

variable "db_sslmode" {
  type        = string
  default     = "require"
  description = "libpq sslmode. RDS prod parameter group sets rds.force_ssl=1, so this must be 'require' or stronger for the connection to succeed."
}

variable "auth0_secret_arn" {
  type        = string
  description = "Secrets Manager ARN for Auth0 config"
}

variable "openai_secret_arn" {
  type        = string
  description = "Secrets Manager ARN for OpenAI config"
}

variable "celery_queue_prefix" {
  type        = string
  description = "SQS queue name prefix for Celery"
}

variable "parser_inputs_bucket" {
  type        = string
  description = "S3 bucket name for parser inputs"
}

variable "parser_outputs_bucket" {
  type        = string
  description = "S3 bucket name for parser outputs"
}

variable "s3_imports_bucket" {
  type        = string
  default     = ""
  description = "S3 bucket name for user imports (presigned uploads). Empty lets services fall back to the `palateful-imports-{env}` default in config.py."
}

variable "batch_job_queue" {
  type        = string
  description = "Batch job queue name"
}

variable "batch_job_definition" {
  type        = string
  description = "Batch job definition name"
}

variable "api_base_url" {
  type        = string
  default     = ""
  description = "Public base URL of the API, used by the parser Batch container to POST completion callbacks. Empty disables the callback path and relies on polling only."
}

variable "cors_origins" {
  type        = string
  default     = "[\"http://localhost:3000\",\"http://localhost:8080\",\"https://palateful.app\",\"https://www.palateful.app\"]"
  description = "CORS origins JSON array"
}

variable "firebase_secret_arn" {
  type        = string
  default     = ""
  description = "Secrets Manager ARN for Firebase credentials JSON"
}

variable "redis_url_ssm_parameter_arn" {
  type        = string
  default     = ""
  description = <<-EOT
    SSM parameter ARN holding the REDIS_URL SecureString (pim-5). Wired
    into API + worker task secrets as REDIS_URL. Empty disables the
    Redis JWKS cache — Auth0Verifier falls back to in-memory only,
    which is the pre-pim-5 behavior.
  EOT
}

# ─── pim-4a (2026-04-21) — API task sizing ───

variable "api_task_cpu" {
  type        = number
  default     = 512
  description = <<-EOT
    API task CPU units. pim-4a bumped 256 → 512. Fargate valid pairs:
    256/512, 512/1024, 1024/2048, 2048/4096. Rollback for a regression
    is `terraform apply` with this set to 256 (and memory=512).
  EOT
}

variable "api_task_memory" {
  type        = number
  default     = 1024
  description = <<-EOT
    API task memory in MB. Must be a valid Fargate pair with the CPU
    value. 512 MB at cpu=256 was starving JWT verify + concurrent
    queries; 1024 gives headroom.
  EOT
}

# ─── shk101 (2026-11-25) — shake-to-report rollout ring ───

variable "shake_report_ring" {
  type        = string
  default     = "admins"
  description = <<-EOT
    Who the app's shake-to-report admits: "off" (no one), "admins" (only
    admins) or "everyone". Served to clients on GET /v1/flags/perf as
    `shake_report`; clients pick up a change within 5 minutes of the
    deploy that carries it. Set it HERE: terraform owns the API task
    definition's environment, so a value set by a console-made revision
    is replaced by the next deploy. The API also refuses to start on a
    value outside the three (services/api/src/config.py), so this
    validation exists to fail the plan before a bad value can register a
    revision whose tasks would never become healthy.
  EOT

  validation {
    condition     = contains(["off", "admins", "everyone"], var.shake_report_ring)
    error_message = "shake_report_ring must be exactly one of \"off\", \"admins\", \"everyone\" (lower-case)."
  }
}

# ─── Cluster ───

resource "aws_ecs_cluster" "main" {
  name = "${var.project}-${var.environment}"

  setting {
    name  = "containerInsights"
    value = "enabled"
  }

  tags = {
    Name        = "${var.project}-${var.environment}"
    Environment = var.environment
    Project     = var.project
  }
}

# ─── Log Groups ───

resource "aws_cloudwatch_log_group" "api" {
  name              = "/ecs/${var.project}-api-${var.environment}"
  retention_in_days = 30

  tags = {
    Environment = var.environment
    Project     = var.project
  }
}

resource "aws_cloudwatch_log_group" "worker" {
  name              = "/ecs/${var.project}-worker-${var.environment}"
  retention_in_days = 30

  tags = {
    Environment = var.environment
    Project     = var.project
  }
}

resource "aws_cloudwatch_log_group" "migrator" {
  name              = "/ecs/${var.project}-migrator-${var.environment}"
  retention_in_days = 7

  tags = {
    Environment = var.environment
    Project     = var.project
  }
}

# ─── API Task Definition ───

resource "aws_ecs_task_definition" "api" {
  family                   = "${var.project}-api-${var.environment}"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  # pim-4a (2026-04-21): 256/512 → 512/1024. Removes CPU starvation
  # during Auth0 JWT verify + concurrent DB queries; cuts GC pauses
  # on task startup. Rolling deploy; no task churn beyond a normal
  # service update. +~$5/mo (within NFR29's $50 cap). Rollback: revert
  # cpu/memory to 256/512 and one terraform apply.
  cpu                = var.api_task_cpu
  memory             = var.api_task_memory
  execution_role_arn = var.execution_role_arn
  task_role_arn      = var.api_task_role_arn

  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = "ARM64"
  }

  container_definitions = jsonencode([
    {
      name      = "api"
      image     = var.api_image
      essential = true

      portMappings = [
        {
          containerPort = 8000
          protocol      = "tcp"
        }
      ]

      environment = [
        { name = "ENVIRONMENT", value = var.environment },
        { name = "AWS_REGION", value = var.aws_region },
        { name = "LOGGING_LEVEL", value = "INFO" },
        { name = "CORS_ORIGINS", value = var.cors_origins },
        { name = "API_BASE_URL", value = var.api_base_url },
        { name = "PARSER_INPUTS_BUCKET", value = var.parser_inputs_bucket },
        { name = "PARSER_OUTPUTS_BUCKET", value = var.parser_outputs_bucket },
        { name = "S3_IMPORTS_BUCKET", value = var.s3_imports_bucket },
        { name = "BATCH_JOB_QUEUE", value = var.batch_job_queue },
        { name = "BATCH_JOB_DEFINITION", value = var.batch_job_definition },
        { name = "CELERY_BROKER_URL", value = "sqs://" },
        { name = "CELERY_QUEUE_PREFIX", value = var.celery_queue_prefix },
        { name = "OPENAI_MODEL", value = "gpt-4o-mini" },
        { name = "DB_HOST", value = var.db_host },
        { name = "DB_PORT", value = tostring(var.db_port) },
        { name = "DB_NAME", value = var.db_name },
        { name = "DB_USERNAME", value = var.db_username },
        { name = "DB_SSLMODE", value = var.db_sslmode },
        # aam-1 (2026-04-23): pin async pool budget explicitly so rollback
        # is deterministic. During the migration we run sync+async in
        # parallel — both at 20/40 — against max_connections=100. Post
        # aam-24 cutover, sync drops to 5/10 in a separate PR.
        { name = "DB_ASYNC_POOL_SIZE", value = "20" },
        { name = "DB_ASYNC_MAX_OVERFLOW", value = "40" },
        # shk101: the shake-to-report ring, served on /v1/flags/perf.
        { name = "SHAKE_REPORT_RING", value = var.shake_report_ring },
      ]

      secrets = concat(
        [
          { name = "DB_PASSWORD", valueFrom = "${var.db_master_secret_arn}:password::" },
          { name = "AUTH0_DOMAIN", valueFrom = "${var.auth0_secret_arn}:domain::" },
          { name = "AUTH0_CLIENT_ID", valueFrom = "${var.auth0_secret_arn}:client_id::" },
          { name = "AUTH0_AUDIENCE", valueFrom = "${var.auth0_secret_arn}:audience::" },
          # account-deletion (78df0d): the M2M app's credentials, scope
          # delete:users only. Without them DELETE /v1/users/me answers 503.
          # A key missing from the secret stops the task from starting, so
          # these lines followed the keys (MANUAL.md § Account deletion).
          # mgmt_domain is the tenant domain, not the custom AUTH0_DOMAIN.
          { name = "AUTH0_MGMT_CLIENT_ID", valueFrom = "${var.auth0_secret_arn}:mgmt_client_id::" },
          { name = "AUTH0_MGMT_CLIENT_SECRET", valueFrom = "${var.auth0_secret_arn}:mgmt_client_secret::" },
          { name = "AUTH0_MGMT_DOMAIN", valueFrom = "${var.auth0_secret_arn}:mgmt_domain::" },
          { name = "OPENAI_API_KEY", valueFrom = var.openai_secret_arn },
          { name = "FIREBASE_CREDENTIALS_JSON", valueFrom = var.firebase_secret_arn },
        ],
        var.redis_url_ssm_parameter_arn != "" ? [
          { name = "REDIS_URL", valueFrom = var.redis_url_ssm_parameter_arn },
        ] : []
      )

      healthCheck = {
        command     = ["CMD-SHELL", "python -c \"import urllib.request; urllib.request.urlopen('http://localhost:8000/v1/health')\""]
        interval    = 30
        timeout     = 5
        retries     = 3
        startPeriod = 60
      }

      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.api.name
          "awslogs-region"        = var.aws_region
          "awslogs-stream-prefix" = "api"
        }
      }
    }
  ])

  tags = {
    Environment = var.environment
    Project     = var.project
  }
}

# ─── API Service ───

resource "aws_ecs_service" "api" {
  name                   = "${var.project}-api-${var.environment}"
  cluster                = aws_ecs_cluster.main.id
  task_definition        = aws_ecs_task_definition.api.arn
  desired_count          = 1
  launch_type            = "FARGATE"
  platform_version       = "LATEST"
  enable_execute_command = true

  network_configuration {
    subnets          = var.subnet_ids
    security_groups  = var.security_group_ids
    assign_public_ip = true
  }

  load_balancer {
    target_group_arn = var.api_target_group_arn
    container_name   = "api"
    container_port   = 8000
  }

  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }

  deployment_minimum_healthy_percent = 0
  deployment_maximum_percent         = 200

  # deployord1: Terraform registers the task definition; it never deploys
  # it. Without this, `terraform apply` points the service at the new
  # revision and ECS starts rolling at once, before run-migrator (#152:
  # the new task took traffic at 20:15:55Z, the migration finished by
  # 20:16:26Z). deploy-services rolls the service after run-migrator,
  # onto the exact revision terraform-prod registered. That job MUST pass
  # `--task-definition`: `update-service --force-new-deployment` alone
  # redeploys the revision the service already runs, so with this line
  # and no `--task-definition` new code would never ship.
  # tools/ecs-rollout-order-check.py fails on either half missing.
  lifecycle {
    ignore_changes = [task_definition]
  }

  tags = {
    Environment = var.environment
    Project     = var.project
  }
}

# ─── Worker Task Definition ───

resource "aws_ecs_task_definition" "worker" {
  family                   = "${var.project}-worker-${var.environment}"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = 512
  memory                   = 1024
  execution_role_arn       = var.execution_role_arn
  task_role_arn            = var.worker_task_role_arn

  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = "ARM64"
  }

  container_definitions = jsonencode([
    {
      name      = "worker"
      image     = var.worker_image
      essential = true

      command = ["celery", "-A", "main:app", "worker", "--beat", "--concurrency=1", "--loglevel=info"]

      environment = [
        { name = "ENVIRONMENT", value = var.environment },
        { name = "AWS_REGION", value = var.aws_region },
        { name = "LOGGING_LEVEL", value = "INFO" },
        { name = "CELERY_BROKER_URL", value = "sqs://" },
        { name = "CELERY_QUEUE_PREFIX", value = var.celery_queue_prefix },
        { name = "CELERY_POLLING_INTERVAL", value = "10" },
        { name = "PARSER_INPUTS_BUCKET", value = var.parser_inputs_bucket },
        { name = "PARSER_OUTPUTS_BUCKET", value = var.parser_outputs_bucket },
        { name = "S3_IMPORTS_BUCKET", value = var.s3_imports_bucket },
        { name = "BATCH_JOB_QUEUE", value = var.batch_job_queue },
        { name = "BATCH_JOB_DEFINITION", value = var.batch_job_definition },
        { name = "OPENAI_MODEL", value = "gpt-4o-mini" },
        { name = "DB_HOST", value = var.db_host },
        { name = "DB_PORT", value = tostring(var.db_port) },
        { name = "DB_NAME", value = var.db_name },
        { name = "DB_USERNAME", value = var.db_username },
        { name = "DB_SSLMODE", value = var.db_sslmode },
      ]

      secrets = concat(
        [
          { name = "DB_PASSWORD", valueFrom = "${var.db_master_secret_arn}:password::" },
          { name = "OPENAI_API_KEY", valueFrom = var.openai_secret_arn },
          { name = "FIREBASE_CREDENTIALS_JSON", valueFrom = var.firebase_secret_arn },
        ],
        var.redis_url_ssm_parameter_arn != "" ? [
          { name = "REDIS_URL", valueFrom = var.redis_url_ssm_parameter_arn },
        ] : []
      )

      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.worker.name
          "awslogs-region"        = var.aws_region
          "awslogs-stream-prefix" = "worker"
        }
      }
    }
  ])

  tags = {
    Environment = var.environment
    Project     = var.project
  }
}

# ─── Worker Service ───

resource "aws_ecs_service" "worker" {
  name             = "${var.project}-worker-${var.environment}"
  cluster          = aws_ecs_cluster.main.id
  task_definition  = aws_ecs_task_definition.worker.arn
  desired_count    = 1
  launch_type      = "FARGATE"
  platform_version = "LATEST"

  network_configuration {
    subnets          = var.subnet_ids
    security_groups  = var.security_group_ids
    assign_public_ip = true
  }

  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }

  deployment_minimum_healthy_percent = 0
  deployment_maximum_percent         = 200

  # deployord1: same as the API service above. The worker runs the same
  # models against the same database, so it waits for run-migrator too.
  lifecycle {
    ignore_changes = [task_definition]
  }

  tags = {
    Environment = var.environment
    Project     = var.project
  }
}

# ─── Migrator Task Definition (no service — run as one-off task) ───

resource "aws_ecs_task_definition" "migrator" {
  family                   = "${var.project}-migrator-${var.environment}"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = 256
  memory                   = 512
  execution_role_arn       = var.execution_role_arn
  task_role_arn            = var.migrator_task_role_arn

  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = "ARM64"
  }

  container_definitions = jsonencode([
    {
      name      = "migrator"
      image     = var.migrator_image
      essential = true

      environment = [
        { name = "ENVIRONMENT", value = var.environment },
        { name = "DB_HOST", value = var.db_host },
        { name = "DB_PORT", value = tostring(var.db_port) },
        { name = "DB_NAME", value = var.db_name },
        { name = "DB_USERNAME", value = var.db_username },
        { name = "DB_SSLMODE", value = var.db_sslmode },
      ]

      secrets = [
        { name = "DB_PASSWORD", valueFrom = "${var.db_master_secret_arn}:password::" },
      ]

      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.migrator.name
          "awslogs-region"        = var.aws_region
          "awslogs-stream-prefix" = "migrator"
        }
      }
    }
  ])

  tags = {
    Environment = var.environment
    Project     = var.project
  }
}

# ─── Outputs ───

output "cluster_id" {
  value = aws_ecs_cluster.main.id
}

output "cluster_name" {
  value = aws_ecs_cluster.main.name
}

output "api_service_name" {
  value = aws_ecs_service.api.name
}

output "worker_service_name" {
  value = aws_ecs_service.worker.name
}

output "migrator_task_definition_arn" {
  value = aws_ecs_task_definition.migrator.arn
}

output "api_task_definition_arn" {
  value = aws_ecs_task_definition.api.arn
}

output "worker_task_definition_arn" {
  value = aws_ecs_task_definition.worker.arn
}

# Consumed by the fail-open alarm's metric filter (dfrcp1). Exported rather
# than spelled out at the call site so the filter cannot end up pointed at a
# log group name that no longer exists, and so Terraform orders the group
# before the filter that reads it.
output "api_log_group_name" {
  value = aws_cloudwatch_log_group.api.name
}
