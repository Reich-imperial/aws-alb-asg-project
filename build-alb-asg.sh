#!/bin/bash
# ============================================================
# P3 — ALB + Auto Scaling Group Stress Test
# Author: Samson Olanipekun (github.com/Reich-imperial)
# Usage: bash build-alb-asg.sh
# ============================================================

set -e

# ── Your VPC resources (already created) ──────────────────
VPC_ID="vpc-029c24c39a502d3c3"
PUBLIC_SUBNET_1A="subnet-01201d82bafedc6c0"
PUBLIC_SUBNET_1B="subnet-0952a0713ab2753a5"
PRIVATE_SUBNET="subnet-01795487153e2a03d"

echo "============================================"
echo " Building ALB + Auto Scaling Group"
echo "============================================"

# ── 1. Security Groups ────────────────────────────────────
echo "[1/6] Creating security groups..."

# ALB security group — allow HTTP from internet
ALB_SG=$(aws ec2 create-security-group \
  --group-name alb-sg \
  --description "ALB security group" \
  --vpc-id $VPC_ID \
  --query 'GroupId' --output text)
aws ec2 authorize-security-group-ingress \
  --group-id $ALB_SG --protocol tcp --port 80 --cidr 0.0.0.0/0
aws ec2 create-tags --resources $ALB_SG \
  --tags Key=Name,Value=alb-sg
echo "  ALB SG: $ALB_SG"

# App server security group — only allow traffic FROM ALB SG
APP_SG=$(aws ec2 create-security-group \
  --group-name app-sg \
  --description "App server security group" \
  --vpc-id $VPC_ID \
  --query 'GroupId' --output text)
aws ec2 authorize-security-group-ingress \
  --group-id $APP_SG --protocol tcp --port 80 \
  --source-group $ALB_SG
MY_IP=$(curl -s ifconfig.me)
aws ec2 authorize-security-group-ingress \
  --group-id $APP_SG --protocol tcp --port 22 \
  --cidr ${MY_IP}/32
aws ec2 create-tags --resources $APP_SG \
  --tags Key=Name,Value=app-sg
echo "  App SG: $APP_SG (only ALB can connect on port 80)"

# ── 2. Target Group ───────────────────────────────────────
echo "[2/6] Creating Target Group..."
TG_ARN=$(aws elbv2 create-target-group \
  --name samson-tg \
  --protocol HTTP \
  --port 80 \
  --vpc-id $VPC_ID \
  --health-check-protocol HTTP \
  --health-check-path / \
  --health-check-interval-seconds 30 \
  --healthy-threshold-count 2 \
  --unhealthy-threshold-count 3 \
  --query 'TargetGroups[0].TargetGroupArn' \
  --output text)
echo "  Target Group: $TG_ARN"

# ── 3. Application Load Balancer ──────────────────────────
echo "[3/6] Creating Application Load Balancer..."
ALB_ARN=$(aws elbv2 create-load-balancer \
  --name samson-alb \
  --subnets $PUBLIC_SUBNET_1A $PUBLIC_SUBNET_1B \
  --security-groups $ALB_SG \
  --scheme internet-facing \
  --type application \
  --query 'LoadBalancers[0].LoadBalancerArn' \
  --output text)

ALB_DNS=$(aws elbv2 describe-load-balancers \
  --load-balancer-arns $ALB_ARN \
  --query 'LoadBalancers[0].DNSName' \
  --output text)
echo "  ALB DNS: $ALB_DNS"

# Create listener — forward all HTTP to Target Group
LISTENER_ARN=$(aws elbv2 create-listener \
  --load-balancer-arn $ALB_ARN \
  --protocol HTTP --port 80 \
  --default-actions Type=forward,TargetGroupArn=$TG_ARN \
  --query 'Listeners[0].ListenerArn' --output text)
echo "  Listener created"

# ── 4. Launch Template ────────────────────────────────────
echo "[4/6] Creating Launch Template..."
AMI_ID=$(aws ec2 describe-images \
  --owners amazon \
  --filters "Name=name,Values=amzn2-ami-hvm-*-x86_64-gp2" \
            "Name=state,Values=available" \
  --query 'sort_by(Images,&CreationDate)[-1].ImageId' \
  --output text)

USER_DATA=$(cat << 'USERDATA' | base64 -w 0
#!/bin/bash
amazon-linux-extras install nginx1 -y
systemctl start nginx
systemctl enable nginx
# Show which instance and AZ is serving the request
TOKEN=$(curl -s -X PUT -H "X-aws-ec2-metadata-token-ttl-seconds: 21600" http://169.254.169.254/latest/api/token)
INSTANCE_ID=$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" http://169.254.169.254/latest/meta-data/instance-id)
AZ=$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" http://169.254.169.254/latest/meta-data/placement/availability-zone)
cat > /usr/share/nginx/html/index.html << EOF
<html>
<body style="font-family:Arial;text-align:center;padding:60px;background:#0d1117;color:#22c55e">
<h1>EduStack — Auto Scaling Demo</h1>
<h2>Instance: $INSTANCE_ID</h2>
<h2>AZ: $AZ</h2>
<p>Built by Samson Olanipekun | Lagos, Nigeria</p>
</body>
</html>
EOF
USERDATA
)

aws ec2 create-launch-template \
  --launch-template-name samson-lt \
  --launch-template-data "{
    \"ImageId\": \"$AMI_ID\",
    \"InstanceType\": \"t2.micro\",
    \"KeyName\": \"samson-key\",
    \"SecurityGroupIds\": [\"$APP_SG\"],
    \"UserData\": \"$USER_DATA\"
  }"
echo "  Launch Template: samson-lt"

# ── 5. Auto Scaling Group ─────────────────────────────────
echo "[5/6] Creating Auto Scaling Group..."
aws autoscaling create-auto-scaling-group \
  --auto-scaling-group-name samson-asg \
  --launch-template LaunchTemplateName=samson-lt,Version='$Latest' \
  --min-size 2 \
  --max-size 6 \
  --desired-capacity 2 \
  --target-group-arns $TG_ARN \
  --vpc-zone-identifier "$PUBLIC_SUBNET_1A,$PUBLIC_SUBNET_1B" \
  --health-check-type ELB \
  --health-check-grace-period 120 \
  --default-cooldown 300 \
  --tags Key=Name,Value=samson-asg-instance,PropagateAtLaunch=true

# Target Tracking scaling policy — keep CPU at 70%
aws autoscaling put-scaling-policy \
  --auto-scaling-group-name samson-asg \
  --policy-name cpu-target-70 \
  --policy-type TargetTrackingScaling \
  --target-tracking-configuration '{
    "PredefinedMetricSpecification": {
      "PredefinedMetricType": "ASGAverageCPUUtilization"
    },
    "TargetValue": 70.0,
    "DisableScaleIn": false
  }'
echo "  ASG created: min=2, max=6, CPU target=70%"

# ── 6. Wait and verify ────────────────────────────────────
echo "[6/6] Waiting for instances to become healthy..."
echo "  This takes 2-3 minutes..."
sleep 120

aws elbv2 describe-target-health \
  --target-group-arn $TG_ARN \
  --query 'TargetHealthDescriptions[*].[Target.Id,TargetHealth.State]' \
  --output table

echo "============================================"
echo " ALB + ASG is LIVE"
echo "============================================"
echo " ALB URL:  http://$ALB_DNS"
echo " ASG:      min=2 max=6 desired=2"
echo " Policy:   CPU Target Tracking at 70%"
echo " Reload the URL several times — you will"
echo " see different instance IDs responding"
echo "============================================"
echo ""
echo " SAVE THESE FOR CLEANUP:"
echo " ALB_ARN=$ALB_ARN"
echo " TG_ARN=$TG_ARN"
echo " LISTENER_ARN=$LISTENER_ARN"
echo " ALB_SG=$ALB_SG"
echo " APP_SG=$APP_SG"
