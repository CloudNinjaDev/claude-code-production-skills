---
name: aws-infrastructure
description: AWS architecture patterns for production web applications. Covers ECS/EKS, RDS, ElastiCache, S3, CloudFront, ALB, VPC, IAM, SQS, Lambda, and well-architected best practices. Use for infrastructure design, cost optimization, and AWS service selection.
---

# AWS Infrastructure — Production Skill

## Core Architecture Pattern (3-Tier Web App)

```
Internet
    │
    ▼
CloudFront (CDN + WAF)
    │
    ▼
ALB (Application Load Balancer)
    │
    ├── ECS Fargate (API containers)
    │       │
    │       ├── ElastiCache Redis (sessions/cache)
    │       │
    │       └── RDS PostgreSQL (Multi-AZ)
    │
    └── S3 + CloudFront (Static assets / Next.js static)

VPC: Public Subnets (ALB) → Private Subnets (ECS, RDS, Redis)
```

## VPC Design

```hcl
# 3 AZ setup with public/private/database subnets
VPC CIDR: 10.0.0.0/16

Public subnets (NAT Gateways, ALB):
  10.0.1.0/24  (us-east-1a)
  10.0.2.0/24  (us-east-1b)
  10.0.3.0/24  (us-east-1c)

Private subnets (ECS, Lambda):
  10.0.11.0/24 (us-east-1a)
  10.0.12.0/24 (us-east-1b)
  10.0.13.0/24 (us-east-1c)

Database subnets (RDS, ElastiCache):
  10.0.21.0/24 (us-east-1a)
  10.0.22.0/24 (us-east-1b)
  10.0.23.0/24 (us-east-1c)
```

## ECS Fargate (Container Deployment)

```json
// Task Definition
{
  "family": "api",
  "networkMode": "awsvpc",
  "requiresCompatibilities": ["FARGATE"],
  "cpu": "512",
  "memory": "1024",
  "executionRoleArn": "arn:aws:iam::ACCOUNT:role/ecsTaskExecutionRole",
  "taskRoleArn": "arn:aws:iam::ACCOUNT:role/ecsTaskRole",
  "containerDefinitions": [
    {
      "name": "api",
      "image": "ACCOUNT.dkr.ecr.us-east-1.amazonaws.com/myapp:latest",
      "portMappings": [{"containerPort": 8080}],
      "environment": [
        {"name": "NODE_ENV", "value": "production"}
      ],
      "secrets": [
        {"name": "DATABASE_URL", "valueFrom": "arn:aws:secretsmanager:...:secret:prod/db-url"},
        {"name": "JWT_SECRET", "valueFrom": "arn:aws:secretsmanager:...:secret:prod/jwt-secret"}
      ],
      "logConfiguration": {
        "logDriver": "awslogs",
        "options": {
          "awslogs-group": "/ecs/api",
          "awslogs-region": "us-east-1",
          "awslogs-stream-prefix": "ecs"
        }
      },
      "healthCheck": {
        "command": ["CMD-SHELL", "curl -f http://localhost:8080/health || exit 1"],
        "interval": 30,
        "timeout": 5,
        "retries": 3,
        "startPeriod": 60
      }
    }
  ]
}
```

```yaml
# Service configuration with auto-scaling
Service:
  DesiredCount: 2
  DeploymentConfiguration:
    MaximumPercent: 200
    MinimumHealthyPercent: 100
  AutoScaling:
    MinCapacity: 2
    MaxCapacity: 20
    TargetTrackingScaling:
      TargetValue: 70  # CPU %
```

## RDS PostgreSQL

```
# Production configuration
Instance class:   db.t3.medium (dev) → db.r6g.xlarge (prod)
Multi-AZ:         true
Storage:          gp3, 100GB start, autoscaling to 1TB
Backup retention: 7 days
Encryption:       KMS (at rest), SSL (in transit)
Parameter group:  Custom (set shared_buffers, work_mem)
Snapshot:         Before every migration

# Enhanced monitoring
Performance Insights: enabled, 7-day retention
CloudWatch alarms:
  - CPUUtilization > 80%
  - FreeStorageSpace < 10GB
  - DatabaseConnections > 80% of max
  - ReadLatency / WriteLatency > 100ms
```

## ElastiCache Redis

```
# Configuration
Engine version:  7.x
Node type:       cache.t3.medium (dev) → cache.r6g.large (prod)
Cluster mode:    Disabled (simple) or Enabled (sharded, >6.5GB)
Replicas:        1 per shard (read scaling + failover)
Encryption:      At rest + In transit (TLS)
AUTH token:      Required

# Common use cases
Sessions:        SET session:{id} {json} EX 3600
Rate limiting:   INCR rate:{ip}:{minute} + EXPIRE
Caching:         SET cache:{key} {json} EX 300 NX
Pub/Sub:         PUBLISH channel message
Distributed lock: SET lock:{resource} {uuid} NX EX 10
```

## S3 + CloudFront

```json
// S3 Bucket Policy (CloudFront only)
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Principal": {
      "Service": "cloudfront.amazonaws.com"
    },
    "Action": "s3:GetObject",
    "Resource": "arn:aws:s3:::my-bucket/*",
    "Condition": {
      "StringEquals": {
        "AWS:SourceArn": "arn:aws:cloudfront::ACCOUNT:distribution/DISTID"
      }
    }
  }]
}
```

```yaml
CloudFront Distribution:
  Origins:
    - S3 (static assets) with OAC
    - ALB (API) with custom headers
  CacheBehaviors:
    /api/*:
      CachePolicyId: CachingDisabled
      OriginRequestPolicyId: AllViewer
    /_next/static/*:
      DefaultTTL: 31536000  # 1 year (immutable assets)
    /images/*:
      DefaultTTL: 86400     # 1 day
  ViewerProtocolPolicy: redirect-to-https
  HttpVersion: http2and3
  WAFWebACLArn: arn:aws:wafv2:...
```

## IAM Best Practices

```json
// Task Role — least privilege
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "s3:GetObject",
        "s3:PutObject",
        "s3:DeleteObject"
      ],
      "Resource": "arn:aws:s3:::my-bucket/uploads/*"
    },
    {
      "Effect": "Allow",
      "Action": [
        "secretsmanager:GetSecretValue"
      ],
      "Resource": "arn:aws:secretsmanager:us-east-1:ACCOUNT:secret:prod/*"
    },
    {
      "Effect": "Allow",
      "Action": [
        "sqs:SendMessage",
        "sqs:ReceiveMessage",
        "sqs:DeleteMessage"
      ],
      "Resource": "arn:aws:sqs:us-east-1:ACCOUNT:my-queue"
    }
  ]
}
```

## SQS for Async Processing

```python
# Producer (from API)
import boto3
sqs = boto3.client('sqs')

sqs.send_message(
    QueueUrl='https://sqs.us-east-1.amazonaws.com/ACCOUNT/emails.fifo',
    MessageBody=json.dumps({"user_id": 123, "template": "welcome"}),
    MessageGroupId="emails",          # FIFO queue grouping
    MessageDeduplicationId=str(uuid4())
)

# Consumer (worker ECS task or Lambda)
while True:
    response = sqs.receive_message(
        QueueUrl=QUEUE_URL,
        MaxNumberOfMessages=10,
        WaitTimeSeconds=20  # Long polling
    )
    for msg in response.get('Messages', []):
        process(json.loads(msg['Body']))
        sqs.delete_message(QueueUrl=QUEUE_URL, ReceiptHandle=msg['ReceiptHandle'])
```

## Lambda (Event-Driven / Serverless)

```python
# Lambda function for image processing
import boto3
from PIL import Image
import io

def handler(event, context):
    s3 = boto3.client('s3')
    
    for record in event['Records']:
        bucket = record['s3']['bucket']['name']
        key = record['s3']['object']['key']
        
        # Download, process, upload
        response = s3.get_object(Bucket=bucket, Key=key)
        img = Image.open(response['Body'])
        
        # Create thumbnail
        img.thumbnail((300, 300))
        buffer = io.BytesIO()
        img.save(buffer, format='WEBP', quality=85)
        
        thumb_key = key.replace('uploads/', 'thumbs/').rsplit('.', 1)[0] + '.webp'
        s3.put_object(Bucket=bucket, Key=thumb_key, Body=buffer.getvalue(), ContentType='image/webp')
    
    return {'statusCode': 200}
```

## Secrets Manager

```bash
# Create secret
aws secretsmanager create-secret \
  --name "prod/db-password" \
  --secret-string "mysecretpassword" \
  --kms-key-id alias/myapp

# Rotate automatically
aws secretsmanager rotate-secret \
  --secret-id "prod/db-password" \
  --rotation-lambda-arn arn:aws:lambda:...

# Read in code (use IAM role, not hardcoded credentials)
import boto3, json
client = boto3.client('secretsmanager')
secret = json.loads(client.get_secret_value(SecretId='prod/db-password')['SecretString'])
```

## CloudWatch & Alarms

```python
# Structured logging (use in app)
import json, logging

class JsonFormatter(logging.Formatter):
    def format(self, record):
        return json.dumps({
            "level": record.levelname,
            "message": record.getMessage(),
            "service": "api",
            "request_id": getattr(record, 'request_id', None),
        })

# CloudWatch Insights query
fields @timestamp, level, message, request_id
| filter level = "ERROR"
| stats count() by bin(5m)
| sort @timestamp desc
```

## CI/CD Pipeline (GitHub Actions → ECR → ECS)

```yaml
# .github/workflows/deploy.yml
name: Deploy to ECS

on:
  push:
    branches: [main]

jobs:
  deploy:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      
      - uses: aws-actions/configure-aws-credentials@v4
        with:
          role-to-assume: arn:aws:iam::ACCOUNT:role/github-actions
          aws-region: us-east-1
      
      - uses: aws-actions/amazon-ecr-login@v2
      
      - name: Build and push
        run: |
          IMAGE="$ECR_REGISTRY/$ECR_REPOSITORY:$GITHUB_SHA"
          docker build -t $IMAGE .
          docker push $IMAGE
      
      - name: Deploy to ECS
        run: |
          aws ecs update-service \
            --cluster prod \
            --service api \
            --force-new-deployment
```

## Cost Optimization

| Resource | Savings Strategy |
|---|---|
| EC2/ECS | Savings Plans (commit 1-3yr, save 40-72%) |
| RDS | Reserved Instances for production |
| S3 | Lifecycle rules: S3 → S3-IA → Glacier |
| CloudFront | Cache hit ratio > 90% |
| Lambda | Right-size memory (use Lambda Power Tuning) |
| NAT Gateway | VPC endpoints for S3/DynamoDB (free) |
| Data Transfer | CloudFront in front of everything |

## Security Baseline

```
✓ VPC with private subnets for all compute/data
✓ Security groups: deny all, allow specific ports
✓ No hardcoded credentials (use IAM roles + Secrets Manager)
✓ CloudTrail enabled in all regions
✓ Config rules enabled
✓ GuardDuty enabled
✓ WAF on CloudFront (OWASP managed rules)
✓ KMS encryption for RDS, S3, Secrets Manager
✓ SSL/TLS everywhere (ACM certificates)
✓ MFA on root and admin accounts
✓ S3 Block Public Access enabled at org level
```
