resource "aws_instance" "sensor" {
  ami           = data.aws_ami.ubuntu_24_04.id
  instance_type = "t3.small"
  key_name      = "vockey"

  vpc_security_group_ids = [aws_security_group.sensor_sg.id]
  iam_instance_profile   = data.aws_iam_instance_profile.lab_instance_profile.name

  user_data = <<-EOF
    #!/bin/bash
    set -e

    # Add swap space (1.5GB)
    fallocate -l 1.5G /swapfile
    chmod 600 /swapfile
    mkswap /swapfile
    swapon /swapfile
    echo '/swapfile none swap sw 0 0' >> /etc/fstab

    # Install Suricata
    apt-get update
    apt-get install -y software-properties-common
    add-apt-repository -y ppa:oisf/suricata-stable
    apt-get update
    apt-get install -y suricata jq

    # Create local.rules with 9 custom rules
    # NOTE: heredoc starts at column 0 (not indented) so rule lines have
    # no leading whitespace; Suricata's rule parser can reject indented rules.
mkdir -p /etc/suricata/rules
cat << 'RULES' > /etc/suricata/rules/local.rules
alert tcp any any -> $HOME_NET any (msg:"Port Scan Detected"; flags:S; threshold: type both, track by_src, count 20, seconds 60; sid:1000001; rev:1;)
alert tcp any any -> $HOME_NET any (msg:"Nmap NULL Scan Detected"; flags:0; sid:1000002; rev:1;)
alert tcp any any -> $HOME_NET 22 (msg:"SSH Brute Force Attempt"; flow:to_server; threshold: type both, track by_src, count 5, seconds 60; sid:1000003; rev:1;)
alert tcp any any -> $HOME_NET 3389 (msg:"RDP Brute Force Attempt"; flow:to_server; threshold: type both, track by_src, count 5, seconds 60; sid:1000004; rev:1;)
alert tcp any any -> $HOME_NET 8080 (msg:"Suspicious Admin Port Access"; sid:1000005; rev:1;)
alert tcp any any -> $HOME_NET 3306 (msg:"Suspicious Database Port Access"; sid:1000006; rev:1;)
alert icmp any any -> $HOME_NET any (msg:"ICMP Flood Detected"; threshold: type both, track by_dst, count 50, seconds 10; sid:1000007; rev:1;)
alert tcp any any -> $HOME_NET any (msg:"SYN Flood Detected"; flags:S; threshold: type both, track by_dst, count 100, seconds 10; sid:1000008; rev:1;)
alert tcp any any -> $HOME_NET 23 (msg:"Telnet Access Attempt"; flow:to_server; sid:1000009; rev:1;)
RULES

    # CRITICAL: Suricata 8.x on this image reads rules from
    # /var/lib/suricata/rules/, NOT /etc/suricata/rules/. Mirror the file
    # there so "rule-files: - local.rules" actually resolves.
    mkdir -p /var/lib/suricata/rules
    cp /etc/suricata/rules/local.rules /var/lib/suricata/rules/local.rules
    chown suricata:suricata /var/lib/suricata/rules/local.rules || true

    # Edit suricata.yaml to only use local.rules
    sed -i '/rule-files:/,/^[^ ]/ s/^[ -]*suricata\.rules/# - suricata.rules/' /etc/suricata/suricata.yaml
    sed -i 's/rule-files:/rule-files:\n  - local.rules/' /etc/suricata/suricata.yaml

    # Restart and enable Suricata
    systemctl restart suricata
    systemctl enable suricata

    # Verify rules actually loaded (fails loudly in cloud-init log if not)
    sleep 5
    if grep -q "rules_loaded\":0" /var/log/suricata/eve.json 2>/dev/null; then
      echo "WARNING: Suricata loaded 0 rules - check /var/log/suricata/suricata.log"
    fi

    # Install CloudWatch Agent
    wget https://s3.amazonaws.com/amazoncloudwatch-agent/ubuntu/amd64/latest/amazon-cloudwatch-agent.deb
    dpkg -i -E ./amazon-cloudwatch-agent.deb

    # Configure CloudWatch Agent for Suricata logs
    cat << 'CWCONFIG' > /opt/aws/amazon-cloudwatch-agent/bin/config.json
    {
      "agent": {
        "run_as_user": "root"
      },
      "logs": {
        "logs_collected": {
          "files": {
            "collect_list": [
              {
                "file_path": "/var/log/suricata/fast.log",
                "log_group_name": "/suricata-v2/alerts",
                "log_stream_name": "{instance_id}",
                "retention_in_days": -1
              },
              {
                "file_path": "/var/log/suricata/eve.json",
                "log_group_name": "/suricata-v2/events",
                "log_stream_name": "{instance_id}",
                "retention_in_days": -1
              }
            ]
          }
        }
      }
    }
    CWCONFIG

    # Start CloudWatch Agent
    /opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl -a fetch-config -m ec2 -c file:/opt/aws/amazon-cloudwatch-agent/bin/config.json -s
  EOF

  tags = {
    Name = "suricata-sensor-v2"
  }
}

resource "aws_instance" "grafana" {
  ami           = data.aws_ami.ubuntu_24_04.id
  instance_type = "t3.small"
  key_name      = "vockey"

  vpc_security_group_ids = [aws_security_group.grafana_sg.id]
  iam_instance_profile   = data.aws_iam_instance_profile.lab_instance_profile.name

  user_data = <<-EOF
    #!/bin/bash
    set -e

    # Install dependencies
    apt-get update
    apt-get install -y apt-transport-https software-properties-common wget nginx

    # Add Grafana GPG key
    mkdir -p /etc/apt/keyrings/
    wget -q -O - https://apt.grafana.com/gpg.key | gpg --dearmor | sudo tee /etc/apt/keyrings/grafana.gpg > /dev/null

    # Add Grafana repository
    echo "deb [signed-by=/etc/apt/keyrings/grafana.gpg] https://apt.grafana.com stable main" | sudo tee -a /etc/apt/sources.list.d/grafana.list

    # Install Grafana
    apt-get update
    apt-get install -y grafana

    # Enable and start Grafana
    systemctl enable grafana-server
    systemctl start grafana-server

    # Configure Nginx as Reverse Proxy for Grafana
    cat << 'NGINX' > /etc/nginx/sites-available/default
    server {
        listen 80;
        server_name _;

        location / {
            proxy_pass http://localhost:3000;
            proxy_set_header Host $http_host;
            proxy_set_header X-Real-IP $remote_addr;
            proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
            proxy_set_header X-Forwarded-Proto $scheme;
            
            # Matikan buffering untuk mencegah timeout pada file JS besar
            proxy_buffering off;
            proxy_read_timeout 300;
        }
    }
    NGINX

    # Restart Nginx to apply changes
    systemctl restart nginx
  EOF

  tags = {
    Name = "grafana-server-v2"
  }
}

resource "aws_instance" "target" {
  ami           = data.aws_ami.ubuntu_24_04.id
  instance_type = "t3.micro"
  key_name      = "vockey"

  vpc_security_group_ids = [aws_security_group.target_sg.id]
  # No instance profile required per spec, but good practice

  user_data = <<-EOF
    #!/bin/bash
    set -e

    apt-get update
    apt-get install -y nginx
    systemctl enable nginx
    systemctl start nginx
  EOF

  tags = {
    Name = "web-target-v2"
  }
}
