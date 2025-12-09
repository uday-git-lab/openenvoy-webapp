#!/usr/bin/env bash
set -euo pipefail

APP_NAME="legacy-flask-app"
APP_USER="flaskapp"
APP_DIR="/opt/${APP_NAME}"
PYTHON_BIN="python3.8"
VENV_DIR="${APP_DIR}/venv"
SYSTEMD_SERVICE="/etc/systemd/system/${APP_NAME}.service"
NGINX_CONF="/etc/nginx/conf.d/${APP_NAME}.conf"

echo "=== [${APP_NAME}] Starting setup ==="

if [ "$(id -u)" -ne 0 ]; then
  echo "This script must be run as root." >&2
  exit 1
fi

# --- Ensure we are on Amazon Linux 2 ---
if [ -f /etc/os-release ]; then
  . /etc/os-release
else
  echo "/etc/os-release not found. Cannot detect OS." >&2
  exit 1
fi

if [[ "${ID:-}" = "amzn" && "${VERSION_ID:-}" = "2" ]]; then
  OS_FAMILY="al2"
else
  echo "Unsupported or unknown OS. This script is intended for Amazon Linux 2 only." >&2
  echo "Detected: ${PRETTY_NAME:-unknown}" >&2
  exit 1
fi

echo "=== Detected OS: ${OS_FAMILY} (${PRETTY_NAME:-}) ==="

# --- Install system dependencies on Amazon Linux 2 ---
echo "=== Updating system packages (yum) ==="
yum update -y

echo "=== Installing Python 3.8 via amazon-linux-extras ==="
if command -v amazon-linux-extras >/dev/null 2>&1; then
  amazon-linux-extras install -y python3.8
else
  echo "amazon-linux-extras not found. Cannot install Python 3.8." >&2
  exit 1
fi

echo "=== Installing system dependencies (NGINX, build tools, etc.) ==="
yum install -y \
    gcc \
    git \
    nginx

echo "=== Installing Redis on Amazon Linux 2 ==="
if command -v amazon-linux-extras >/dev/null 2>&1; then
  # redis6 is available via extras on AL2
  amazon-linux-extras install -y redis6 || yum install -y redis
else
  echo "amazon-linux-extras not found, attempting to install Redis via yum..."
  yum install -y redis
fi

systemctl enable redis
systemctl start redis

echo "=== Creating application user and directories ==="
if ! id "${APP_USER}" &>/dev/null; then
  useradd --system --shell /sbin/nologin --home-dir "${APP_DIR}" "${APP_USER}"
fi

mkdir -p "${APP_DIR}"
chown -R "${APP_USER}:${APP_USER}" "${APP_DIR}"

echo "=== Copying application code to ${APP_DIR} ==="
# Run setup.sh from repo root containing app.py, requirements.txt, etc.
rsync -av --exclude='.git' --exclude='venv' ./ "${APP_DIR}/"
chown -R "${APP_USER}:${APP_USER}" "${APP_DIR}"

echo "=== Creating Python 3.8 virtual environment and installing dependencies ==="
if [ ! -d "${VENV_DIR}" ]; then
  ${PYTHON_BIN} -m venv "${VENV_DIR}"
fi

# Activate venv and install requirements
source "${VENV_DIR}/bin/activate"
pip install --upgrade pip
pip install -r "${APP_DIR}/requirements.txt"
deactivate

echo "=== Creating systemd service for Gunicorn ==="

cat > "${SYSTEMD_SERVICE}" <<EOF
[Unit]
Description=Gunicorn service for ${APP_NAME}
After=network.target

[Service]
User=${APP_USER}
Group=${APP_USER}
WorkingDirectory=${APP_DIR}
Environment="FLASK_APP=app.py"
Environment="FLASK_ENV=production"
Environment="FLASK_HOST=0.0.0.0"
Environment="FLASK_PORT=8000"
# Environment="REDIS_HOST=localhost"  # Uncomment/configure as needed

ExecStart=${VENV_DIR}/bin/gunicorn --workers 3 --bind 127.0.0.1:8000 app:app

Restart=always
RestartSec=5
TimeoutStopSec=30

[Install]
WantedBy=multi-user.target
EOF

echo "=== Reloading systemd and enabling service ==="
systemctl daemon-reload
systemctl enable "${APP_NAME}.service"
systemctl restart "${APP_NAME}.service"

echo "=== Configuring NGINX reverse proxy on port 80 ==="

# Remove default config if present

sudo amazon-linux-extras install nginx1

if [ -f /etc/nginx/conf.d/default.conf ]; then
  rm -f /etc/nginx/conf.d/default.conf
fi

cat > "${NGINX_CONF}" <<EOF
server {
    listen 80;
    server_name _;

    access_log  /var/log/nginx/${APP_NAME}_access.log;
    error_log   /var/log/nginx/${APP_NAME}_error.log;

    location / {
        proxy_pass         http://127.0.0.1:8000;
        proxy_set_header   Host              \$host;
        proxy_set_header   X-Real-IP         \$remote_addr;
        proxy_set_header   X-Forwarded-For   \$proxy_add_x_forwarded_for;
        proxy_set_header   X-Forwarded-Proto \$scheme;
    }
}
EOF

echo "=== Testing NGINX config and restarting NGINX ==="
nginx -t
systemctl enable nginx
systemctl restart nginx

echo "=== Setup complete! ==="
echo "App should now be reachable on http://<EC2_PUBLIC_IP>/"
