import urllib.request
import json

try:
    req = urllib.request.Request("http://127.0.0.1:8000/health")
    with urllib.request.urlopen(req, timeout=5) as response:
        data = response.read().decode()
        print(f"Health endpoint: {response.status}")
        print(f"Response: {data}")
except Exception as e:
    print(f"Health check failed: {e}")

try:
    req = urllib.request.Request("http://127.0.0.1:8000/health/ready")
    with urllib.request.urlopen(req, timeout=5) as response:
        data = response.read().decode()
        print(f"Ready endpoint: {response.status}")
        print(f"Response: {data}")
except Exception as e:
    print(f"Ready check failed: {e}")
