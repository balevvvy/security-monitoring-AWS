import urllib.request
import urllib.error
import json
import base64
import os
import sys

GRAFANA_URL = os.environ.get("GRAFANA_URL", "http://localhost:3000")
USERNAME = os.environ.get("GRAFANA_USER", "admin")
PASSWORD = os.environ.get("GRAFANA_PASSWORD")

if not PASSWORD:
    print("ERROR: set GRAFANA_PASSWORD environment variable before running this script.")
    print("Example: GRAFANA_URL=http://<ip> GRAFANA_PASSWORD=*** python3 setup_grafana.py")
    sys.exit(1)

def request(endpoint, method, payload=None):
    url = f"{GRAFANA_URL}{endpoint}"
    headers = {
        "Content-Type": "application/json",
        "Accept": "application/json"
    }
    # Basic Auth
    auth_str = f"{USERNAME}:{PASSWORD}"
    b64_auth = base64.b64encode(auth_str.encode()).decode()
    headers["Authorization"] = f"Basic {b64_auth}"
    
    data = None
    if payload:
        data = json.dumps(payload).encode('utf-8')
        
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req) as response:
            res_body = response.read().decode('utf-8')
            return json.loads(res_body) if res_body else {}
    except urllib.error.HTTPError as e:
        error_body = e.read().decode('utf-8')
        print(f"HTTP Error {e.code}: {error_body}")
        raise e

def create_datasource():
    print("Creating CloudWatch Data Source...")
    payload = {
        "name": "CloudWatch",
        "type": "cloudwatch",
        "access": "proxy",
        "isDefault": True,
        "jsonData": {
            "authType": "default",
            "defaultRegion": "us-east-1"
        }
    }
    
    # Check if exists
    try:
        ds_list = request("/api/datasources", "GET")
        for ds in ds_list:
            if ds["name"] == "CloudWatch":
                print(f"Data source already exists with UID: {ds['uid']}")
                return ds["uid"]
    except Exception as e:
        pass

    res = request("/api/datasources", "POST", payload)
    uid = res.get("datasource", {}).get("uid")
    if not uid:
        # Fallback if response structure varies slightly
        uid = res.get("uid")
    print(f"Data Source created with UID: {uid}")
    return uid

def create_dashboard(cw_uid):
    print("Creating Dashboard...")
    
    datasource_ref = {"type": "cloudwatch", "uid": cw_uid}
    
    panels = [
        {
            "id": 1,
            "type": "logs",
            "title": "Semua Log Aktivitas",
            "gridPos": {"h": 8, "w": 12, "x": 0, "y": 0},
            "datasource": datasource_ref,
            "targets": [
                {
                    "queryMode": "Logs",
                    "expression": "fields @timestamp, @message | sort @timestamp desc | limit 100",
                    "logGroupNames": ["/suricata-v2/events"],
                    "region": "default",
                    "id": ""
                }
            ]
        },
        {
            "id": 2,
            "type": "logs",
            "title": "Insiden Terdeteksi (Alert)",
            "gridPos": {"h": 8, "w": 12, "x": 12, "y": 0},
            "datasource": datasource_ref,
            "targets": [
                {
                    "queryMode": "Logs",
                    "expression": "fields @timestamp, @message | sort @timestamp desc | limit 50",
                    "logGroupNames": ["/suricata-v2/alerts"],
                    "region": "default",
                    "id": ""
                }
            ]
        },
        {
            "id": 3,
            "type": "stat",
            "title": "Total Serangan Terdeteksi",
            "gridPos": {"h": 8, "w": 12, "x": 0, "y": 8},
            "datasource": datasource_ref,
            "targets": [
                {
                    "queryMode": "Logs",
                    "expression": "fields @timestamp | stats count() as TotalAlerts",
                    "logGroupNames": ["/suricata-v2/alerts"],
                    "region": "default",
                    "id": ""
                }
            ],
            "options": {
                "reduceOptions": {
                    "values": False,
                    "calcs": ["lastNotNull"],
                    "fields": ""
                }
            }
        },
        {
            "id": 4,
            "type": "barchart",
            "title": "Jenis Serangan",
            "gridPos": {"h": 8, "w": 12, "x": 12, "y": 8},
            "datasource": datasource_ref,
            "targets": [
                {
                    "queryMode": "Logs",
                    "expression": "fields @message | parse @message \"*msg:\\\"*\\\"*\" as a,b,c | stats count() by b",
                    "logGroupNames": ["/suricata-v2/alerts"],
                    "region": "default",
                    "id": ""
                }
            ]
        }
    ]
    
    dashboard = {
        "title": "Security Monitoring v2 - Semua Log vs Insiden",
        "panels": panels,
        "schemaVersion": 38,
        "version": 1
    }
    
    payload = {
        "dashboard": dashboard,
        "overwrite": True
    }
    
    res = request("/api/dashboards/db", "POST", payload)
    print(f"Dashboard created successfully! URL: {GRAFANA_URL}{res.get('url')}")

if __name__ == "__main__":
    try:
        cw_uid = create_datasource()
        create_dashboard(cw_uid)
    except Exception as e:
        print(f"Execution failed: {e}")
