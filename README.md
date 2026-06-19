# Sistem Monitoring & Alerting untuk Deteksi Ancaman Keamanan di AWS

Infrastruktur sebagai kode (Terraform) untuk sistem monitoring keamanan dua lapis: deteksi jaringan (Suricata IDS) dan deteksi anomali akun AWS (CloudTrail + CloudWatch), dengan notifikasi otomatis (SNS) dan dashboard (Grafana).

## Arsitektur

Tiga EC2 instance terpisah berdasarkan fungsi:

| Instance | Peran | Tipe |
|---|---|---|
| `suricata-sensor-v2` | Sensor IDS (Suricata + CloudWatch Agent) | t3.small |
| `grafana-server-v2` | Dashboard visualisasi | t3.small |
| `web-target-v2` | Target simulasi serangan (nginx) | t3.micro |

Plus layanan AWS terkelola: CloudTrail, CloudWatch (Logs, Metric Filter, Alarm), SNS, Security Hub.

## Komponen Deteksi

- **9 Suricata rules**: port scan, brute force (SSH/RDP), akses port mencurigakan, DoS (ICMP/SYN flood), Telnet
- **6 CloudWatch Metric Filter**: login gagal, root usage, security group changes, IAM changes, unauthorized API calls, EC2 instance changes
- **8 CloudWatch Alarm**, termasuk alarm bertingkat (fast 5 menit / slow 1 jam) untuk login gagal guna mengantisipasi serangan low-and-slow

## Prasyarat

- AWS Academy Learner Lab (atau akun AWS dengan akses serupa)
- Terraform >= 1.5
- AWS CLI sudah terautentikasi (`aws configure` atau kredensial Academy di `~/.aws/credentials`)
- Key pair EC2 bernama `vockey` sudah ada di akun

> **Catatan AWS Academy**: lingkungan ini tidak mengizinkan pembuatan IAM Role baru. Semua resource memakai role bawaan `LabRole` dan `LabInstanceProfile`.

## Cara Pakai

1. Clone repository ini
2. Copy `terraform.tfvars.example` jadi `terraform.tfvars`, isi sesuai akun kamu (account ID, email untuk notifikasi)
3. Jalankan:
   ```bash
   terraform init
   terraform plan
   terraform apply
   ```
4. Tunggu 3-5 menit setelah apply selesai agar user-data (instalasi Suricata/Grafana/nginx) selesai berjalan
5. Cek output untuk Public IP ketiga instance:
   ```bash
   terraform output
   ```
6. Konfirmasi email subscription SNS yang dikirim ke alamat yang didaftarkan

## Verifikasi

```bash
# Cek service di instance sensor
ssh -i labsuser.pem ubuntu@<IP_SENSOR>
sudo systemctl is-active suricata amazon-cloudwatch-agent

# Cek log group sudah terbentuk
aws logs describe-log-groups --log-group-name-prefix /suricata-v2

# Cek status alarm
aws cloudwatch describe-alarms --query 'MetricAlarms[*].{Name:AlarmName,State:StateValue}' --output table
```

## Struktur Project

```
.
├── main.tf              # Provider & konfigurasi dasar
├── variables.tf         # Definisi variabel
├── outputs.tf           # Output (IP instance, ARN, dll)
├── ec2.tf               # 3 instance + security group
├── cloudtrail.tf        # Trail, S3 bucket, log group
├── cloudwatch.tf         # Metric filter & alarm
├── sns.tf               # Topic & subscription
├── security-hub.tf      # Security Hub (AWS Foundational standard)
├── docs/
│   └── architecture.md  # Diagram & penjelasan arsitektur
└── terraform.tfvars.example
```

## Pengujian Manual

Simulasi serangan untuk menguji deteksi (dari CloudShell atau mesin lain):

```bash
# Port scan & akses port mencurigakan
sudo nmap -sS -Pn <IP_TARGET_ATAU_SENSOR>
sudo nmap -sS -Pn -p 8080,3306 <IP_SENSOR>

# Trigger alarm AWS: ubah security group lewat Console, lalu cek
aws cloudwatch describe-alarms --alarm-names SecurityGroupChanges-v2
```

## Keamanan & Catatan

- Jangan commit `terraform.tfvars`, `*.tfstate`, atau file `.pem` — lihat `.gitignore`
- IP publik instance berubah setiap restart sesi AWS Academy
- Security Hub hanya mengaktifkan standar **AWS Foundational Security Best Practices** untuk menghindari biaya tambahan (GuardDuty/Inspector tidak diaktifkan)
- Suricata hanya memuat custom rules (`local.rules`), bukan rules bawaan Emerging Threats (puluhan ribu rules) — agar tetap ringan pada instance kelas kecil

## Lisensi

Proyek ini dibuat untuk keperluan tugas akademik (Cloud/Network Security, Universitas Brawijaya).
