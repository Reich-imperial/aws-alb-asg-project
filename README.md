# AWS ALB + Auto Scaling Group — Stress Test

A production-grade Auto Scaling setup built entirely from the AWS CLI.
Demonstrates high availability, automatic scaling, and self-healing infrastructure.

## Architecture

```
Internet
    ↓ HTTP :80
Application Load Balancer (public subnets — 2 AZs)
    ↓ distributes traffic to healthy instances
Target Group (health check: GET / every 30s)
    ↓
Auto Scaling Group
├── app-instance-1 (us-east-1a) — Nginx
├── app-instance-2 (us-east-1b) — Nginx
├── app-instance-3 (us-east-1a) ← launched when CPU > 70%
└── app-instance-N ...           ← scales up to max=6
```

## What this project demonstrates

- Application Load Balancer distributing traffic across multiple EC2 instances
- Auto Scaling Group with min=2, max=6, desired=2
- Target Tracking scaling policy — maintains CPU at 70%
- Self-healing — failed instances automatically replaced
- Security group chaining — app servers only accept traffic from ALB SG
- Apache Bench stress testing to trigger real scaling events

## How to run

```bash
# 1. Build the infrastructure
bash build-alb-asg.sh

# 2. Stress test — watch instances scale in AWS console
bash stress-test.sh <your-alb-dns-name>

# 3. Clean up when done
bash cleanup-alb-asg.sh
```

## What to watch during the stress test

1. Open AWS Console → EC2 → Auto Scaling Groups → samson-asg → Activity
2. Open CloudWatch → Metrics → EC2 → CPU Utilization
3. Watch new instances appear as CPU rises above 70%
4. Watch instances disappear after 5 minutes of low CPU (scale in cooldown)

## Skills demonstrated

AWS CLI · ALB · Auto Scaling · Launch Templates · Target Groups ·
CloudWatch · Security Groups · VPC · EC2 · Bash scripting

## Author

Samson Olanipekun | [github.com/Reich-imperial](https://github.com/Reich-imperial) | Lagos, Nigeria
