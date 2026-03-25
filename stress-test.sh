#!/bin/bash
# ============================================================
# stress-test.sh — hammer the ALB to trigger Auto Scaling
# Install apache bench first: sudo apt install apache2-utils -y
# Usage: bash stress-test.sh <alb-dns-name>
# ============================================================

ALB_DNS=$1

if [ -z "$ALB_DNS" ]; then
  echo "Usage: bash stress-test.sh <alb-dns-name>"
  echo "Example: bash stress-test.sh samson-alb-123.us-east-1.elb.amazonaws.com"
  exit 1
fi

echo "Installing Apache Bench..."
sudo apt install apache2-utils -y 2>/dev/null || \
  sudo yum install httpd-tools -y 2>/dev/null

echo "============================================"
echo " Stress Testing ALB"
echo " Target: http://$ALB_DNS"
echo " Sending 50,000 requests, 100 concurrent"
echo " Watch AWS console — new instances will"
echo " appear as CPU rises above 70%"
echo "============================================"

# Run stress test — 50,000 requests, 100 concurrent connections
ab -n 50000 -c 100 http://$ALB_DNS/

echo ""
echo "Stress test complete."
echo "Check AWS console → EC2 → Auto Scaling Groups"
echo "→ samson-asg → Activity to see scaling events"
