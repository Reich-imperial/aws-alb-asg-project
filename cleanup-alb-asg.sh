
#!/bin/bash
# ============================================================
# cleanup-alb-asg.sh — tear down all P3 resources
# Usage: bash cleanup-alb-asg.sh
# ============================================================

echo "WARNING: This will delete all P3 resources."
read -p "Are you sure? (yes/no): " confirm
if [ "$confirm" != "yes" ]; then echo "Cancelled."; exit 1; fi

VPC_ID="vpc-029c24c39a502d3c3"

# Find resources dynamically
echo "Finding resources..."

ALB_ARN=$(aws elbv2 describe-load-balancers \
  --names samson-alb \
  --query 'LoadBalancers[0].LoadBalancerArn' \
  --output text 2>/dev/null)

TG_ARN=$(aws elbv2 describe-target-groups \
  --names samson-tg \
  --query 'TargetGroups[0].TargetGroupArn' \
  --output text 2>/dev/null)

# 1. Delete ASG first
echo "Deleting Auto Scaling Group..."
aws autoscaling update-auto-scaling-group \
  --auto-scaling-group-name samson-asg \
  --min-size 0 --max-size 0 --desired-capacity 0 2>/dev/null
aws autoscaling delete-auto-scaling-group \
  --auto-scaling-group-name samson-asg \
  --force-delete 2>/dev/null
echo "  Waiting for instances to terminate..."
sleep 60

# 2. Delete Launch Template
echo "Deleting Launch Template..."
aws ec2 delete-launch-template \
  --launch-template-name samson-lt 2>/dev/null

# 3. Delete ALB listener and ALB
echo "Deleting ALB..."
LISTENER_ARN=$(aws elbv2 describe-listeners \
  --load-balancer-arn $ALB_ARN \
  --query 'Listeners[0].ListenerArn' \
  --output text 2>/dev/null)
[ -n "$LISTENER_ARN" ] && \
  aws elbv2 delete-listener --listener-arn $LISTENER_ARN 2>/dev/null
[ -n "$ALB_ARN" ] && \
  aws elbv2 delete-load-balancer --load-balancer-arn $ALB_ARN 2>/dev/null
echo "  Waiting for ALB to delete..."
sleep 30

# 4. Delete Target Group
echo "Deleting Target Group..."
[ -n "$TG_ARN" ] && \
  aws elbv2 delete-target-group --target-group-arn $TG_ARN 2>/dev/null

# 5. Delete Security Groups
echo "Deleting Security Groups..."
APP_SG=$(aws ec2 describe-security-groups \
  --filters "Name=vpc-id,Values=$VPC_ID" \
            "Name=group-name,Values=app-sg" \
  --query 'SecurityGroups[0].GroupId' --output text 2>/dev/null)
ALB_SG=$(aws ec2 describe-security-groups \
  --filters "Name=vpc-id,Values=$VPC_ID" \
            "Name=group-name,Values=alb-sg" \
  --query 'SecurityGroups[0].GroupId' --output text 2>/dev/null)
# Remove cross-reference first
[ -n "$APP_SG" ] && aws ec2 revoke-security-group-ingress \
  --group-id $APP_SG --protocol tcp --port 80 \
  --source-group $ALB_SG 2>/dev/null
[ -n "$APP_SG" ] && aws ec2 delete-security-group \
  --group-id $APP_SG 2>/dev/null
[ -n "$ALB_SG" ] && aws ec2 delete-security-group \
  --group-id $ALB_SG 2>/dev/null

echo "============================================"
echo " Cleanup complete — no ongoing charges"
echo "============================================"
echo " Note: VPC and subnets preserved for"
echo " EduStack aws-lift-shift project"
echo "============================================"
