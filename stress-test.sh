
#!/bin/bash
# ============================================================
# stress-test.sh — trigger Auto Scaling two ways:
# Method 1: SSH into instances and run 'stress' directly on CPU
# Method 2: Parallel HTTP load via ab
# Usage: bash stress-test.sh <alb-dns> <instance1-ip> <instance2-ip>
# ============================================================

ALB_DNS=$1
INSTANCE1=$2
INSTANCE2=$3

if [ -z "$ALB_DNS" ]; then
  echo "Usage: bash stress-test.sh <alb-dns> [instance1-ip] [instance2-ip]"
  echo ""
  echo "Get instance IPs with:"
  echo "  aws ec2 describe-instances \\"
  echo "    --filters 'Name=tag:Name,Values=samson-asg-instance' \\"
  echo "              'Name=instance-state-name,Values=running' \\"
  echo "    --query 'Reservations[*].Instances[*].PublicIpAddress' \\"
  echo "    --output table"
  exit 1
fi

echo "============================================"
echo " EduStack Auto Scaling Stress Test"
echo "============================================"

# ── Method 1: Direct CPU stress on instances (most reliable) ──
if [ -n "$INSTANCE1" ] && [ -n "$INSTANCE2" ]; then
  echo "[Method 1] SSH stress test on instances..."
  echo "  Stressing $INSTANCE1 for 5 minutes..."
  ssh -i ~/.ssh/samson-key.pem -o StrictHostKeyChecking=no \
    ec2-user@$INSTANCE1 \
    "stress --cpu 1 --timeout 300" &

  echo "  Stressing $INSTANCE2 for 5 minutes..."
  ssh -i ~/.ssh/samson-key.pem -o StrictHostKeyChecking=no \
    ec2-user@$INSTANCE2 \
    "stress --cpu 1 --timeout 300" &

  echo "  CPU stress running on both instances for 5 minutes"
  echo "  Watch ASG Activity tab in AWS console NOW"
  echo "  New instances should appear within 2-3 minutes"
fi

# ── Method 2: Parallel HTTP load ──────────────────────────────
echo ""
echo "[Method 2] Parallel HTTP load test..."
echo "  Sending 5 parallel ab processes to http://$ALB_DNS"

sudo apt install -y apache2-utils 2>/dev/null || \
  sudo yum install -y httpd-tools 2>/dev/null

for i in {1..5}; do
  ab -n 20000 -c 50 http://$ALB_DNS/ > /tmp/ab-$i.log 2>&1 &
  echo "  ab process $i started (PID $!)"
done

echo ""
echo "============================================"
echo " Both stress methods running simultaneously"
echo "============================================"
echo " Open AWS Console and watch:"
echo " EC2 → Auto Scaling Groups → samson-asg"
echo "   → Activity tab: see scale-out events"
echo "   → Instance Management: see new instances"
echo " CloudWatch → EC2 → CPUUtilization"
echo "   → see CPU spike above 40%"
echo "============================================"
echo " Waiting for load tests to complete..."
wait
echo " All done. Check how many instances scaled out."
echo ""
echo " Check current instance count:"
aws autoscaling describe-auto-scaling-groups \
  --auto-scaling-group-names samson-asg \
  --query 'AutoScalingGroups[0].[MinSize,MaxSize,DesiredCapacity]' \
  --output table
