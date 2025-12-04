
---

# **1. Bugs Found and How They Were Fixed**

The original application contained two primary bugs that prevented correct execution or external access.

---

## **Bug 1 — Missing Python dependency (`redis`)**

### **Issue**

The application imports and uses the `redis` Python client:

```python
import redis
```

But the package was **not listed** in `requirements.txt`.
This caused:

```
ModuleNotFoundError: No module named 'redis'
```

### **Fix**

`redis` was added to `requirements.txt`:

```txt
flask==2.3.3
gunicorn==20.1.0
redis==5.0.1
```

This ensures all required dependencies are installed before starting the app.

---

## **Bug 2 — App bound only to localhost (`127.0.0.1`)**

### **Issue**

The app originally used:

```python
app.run(host='127.0.0.1', port=8000)
```

This means:

* Only local connections were allowed
* NGINX or any reverse proxy could not reach the application
* The app was inaccessible externally through EC2 public IP

### **Fix**

The host binding was changed:

```python
app.run(host='0.0.0.0', port=8000)
```

or environment-configurable equivalent.

This allows NGINX, Docker containers, and external clients to reach the service.

---

## **Optional Fix — Safe Redis connection handling**

The app tries to connect to Redis at import time:

```python
r = redis.Redis(...)
r.ping()
```

Redis may not be running.
However, the app already handled this gracefully by storing the exception string.

No code change was required—this behavior is preserved intentionally.

---

# **2. Reverse Proxy Choice: NGINX**

I selected **NGINX** as the reverse proxy for the following reasons:

---

## ✔ **Industry Standard for Python (Flask/Gunicorn)**

Most production Flask deployments use:

```
Client → NGINX → Gunicorn → Flask
```

NGINX excels at handling HTTP traffic efficiently.

---

## ✔ **Handles performance-critical tasks**

NGINX provides:

* Connection management
* Keep-alive
* TLS termination
* Request buffering
* Static content serving
* Graceful reloads
* Access/error logging

Gunicorn is not optimized for these tasks.

---

## ✔ **Protects the Python/Gunicorn service**

NGINX shields Gunicorn from:

* Slow HTTP clients
* Large requests
* HTTP pipelining
* Malformed traffic

This improves uptime and reduces resource consumption.

---

## ✔ **Lightweight & reliable**

NGINX uses an event-driven architecture and minimal memory, ideal for EC2 micro instances.

---

## ✔ **Easily available on Amazon Linux 2 & 2023**

Installed via:

* AL2: `amazon-linux-extras install nginx1 -y`
* AL2023: `dnf install nginx -y`

---

## Why not HAProxy or Apache?

| Option      | Reason Not Chosen                                                             |
| ----------- | ----------------------------------------------------------------------------- |
| **HAProxy** | Great for load balancing but not ideal for static files or simple Python apps |
| **Apache**  | Heavier, more memory usage, overkill for a lightweight Flask API              |

NGINX offers the best performance, simplicity, and ecosystem support.

---

# **3. Advantages of Running This App in Docker vs systemd**

This section is highly important for DevOps interviews.
Docker provides strong benefits over native EC2 + systemd deployments.

---

# **A. Security Advantages**

### **1. Process Isolation**

Docker isolates the app’s:

* Filesystem
* Networking
* Users
* Processes

Systemd apps run directly on the host → higher blast radius.

---

### **2. Smaller Attack Surface**

The Docker image includes:

* Minimal base OS
* Only required Python libs
* No compilers, package managers, or extra tools

A systemd deployment exposes the entire EC2 OS.

---

### **3. Immutable, reproducible environment**

The Docker image is:

* Versioned
* Immutable
* Reproducible across environments

Systemd deployments drift over time.

---

### **4. Optional read-only filesystem**

Containers can run with:

```bash
--read-only
```

Impossible (or extremely difficult) with systemd deployments.

---

# **B. Resource & Performance Advantages**

### **1. Memory/CPU isolation**

Docker enforces cgroup limits:

```bash
docker run -m 256m --cpus=0.5
```

Native Gunicorn can accidentally consume all system memory.

---

### **2. Fully deterministic dependency management**

Container has fixed:

* Python version
* System libraries
* Pinned Python packages

Systemd deployments depend on host-level Python, prone to mismatches.

---

### **3. Easy rollbacks & updates**

Deployment becomes:

```bash
docker pull <tag>
docker run <tag>
```

Rolling back is a single command.
Systemd deployments require code re-copy + pip reinstall.

---

# **C. Portability Advantages**

### **1. Runs anywhere**

Same image runs on:

* EC2
* ECS
* EKS
* Docker Desktop
* Any cloud provider
* CI/CD runners

Systemd apps run *only* on that OS + that EC2 instance.

---

### **2. Eliminates configuration drift**

All environments use the same container image.

Systemd deployments constantly drift due to:

* OS updates
* Package changes
* Python updates

---

### **3. Faster onboarding**

Developers run:

```bash
docker run myapp
```

No need to install:

* Python
* Pip
* Virtualenv
* Build tools
* System libs

---

# **D. Operational Advantages**

### **1. Built-in health checks**

```dockerfile
HEALTHCHECK CMD curl -f http://localhost:8000/ || exit 1
```

Systemd requires separate bash scripts + timers.

---

### **2. Easy scaling**

Scale to 5 instances:

```bash
docker-compose up --scale app=5
```

Systemd = 1 instance per server.

---

### **3. Standardized logging**

Container logs automatically integrate with:

* CloudWatch Logs
* ELK / OpenSearch
* Loki
* Datadog

Systemd logs stay inside the machine unless exported manually.

---

# **Summary Table**

| Category        | Docker                     | systemd on EC2         |
| --------------- | -------------------------- | ---------------------- |
| Security        | Strong container isolation | Full host exposure     |
| Dependencies    | Fully pinned inside image  | Depends on host Python |
| Resource Limits | CPU/memory cgroups         | No isolation           |
| Scalability     | Infinite (ECS/EKS)         | Limited to 1 host      |
| Rollbacks       | One command                | Manual                 |
| Portability     | Runs anywhere              | Host-specific          |
| Config Drift    | None                       | High                   |

---

# **4. How to Deploy**

Here is a **short, clean section** you can paste directly into your README.md under **Usage / Running on EC2**.

---

## **Running on Amazon Linux (using setup.sh)**

1. Launch an **Amazon Linux 2** or **Amazon Linux 2023** EC2 instance
2. SSH into the server:

```bash
ssh -i <your-key.pem> ec2-user@<EC2_PUBLIC_IP>
```

3. Clone your repository:

```bash
git clone <YOUR_REPO_URL>
cd <REPO_NAME>
```

4. Make the setup script executable:

```bash
chmod +x setup.sh
```

5. Run the setup script as root:

```bash
sudo ./setup.sh
```

6. Access the application:

```
http://<EC2_PUBLIC_IP>/
```

The script will automatically install:

* Python
* Virtualenv
* NGINX
* Redis
* Gunicorn
* systemd service (`legacy-flask-app.service`)

Your Flask app will run behind NGINX on port **80**.

---

## **Running with Docker Compose**

Build and start all services (Flask + Redis):

```bash
docker compose up --build
```

Run in background:

```bash
docker compose up -d --build
```

Stop everything:

```bash
docker compose down
```

App URL:

```
http://localhost:8000/
```

