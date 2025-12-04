# ============================
#  Stage 1: Build / Dependencies
# ============================
FROM python:3.11-slim AS builder

# Ensure Python output is unbuffered
ENV PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1

WORKDIR /app

# System deps needed to compile any binary wheels (if required)
RUN apt-get update && \
    apt-get install -y --no-install-recommends build-essential && \
    rm -rf /var/lib/apt/lists/*

# Copy only requirements first to leverage Docker layer cache
COPY requirements.txt .

# Create virtualenv and install dependencies into it
RUN python -m venv /opt/venv && \
    /opt/venv/bin/pip install --upgrade pip && \
    /opt/venv/bin/pip install -r requirements.txt


# ============================
#  Stage 2: Runtime Image
# ============================
FROM python:3.11-slim

ENV PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    # Use virtualenv from builder
    VIRTUAL_ENV=/opt/venv \
    PATH="/opt/venv/bin:$PATH" \
    # Default Flask/Gunicorn settings
    FLASK_ENV=production \
    FLASK_HOST=0.0.0.0 \
    FLASK_PORT=8000

# Create non-root user
RUN useradd --create-home --shell /sbin/nologin appuser

WORKDIR /app

# Copy virtualenv from builder stage
COPY --from=builder /opt/venv /opt/venv

# Copy application source
COPY . /app

# Ensure proper ownership
RUN chown -R appuser:appuser /app

USER appuser

# Expose the application port
EXPOSE 8000

# Optional healthcheck hitting the root endpoint
HEALTHCHECK --interval=30s --timeout=5s --retries=3 CMD \
  python -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/')" || exit 1

# Use Gunicorn as the production WSGI server
# "app:app" assumes your Flask instance is named "app" in app.py
CMD ["gunicorn", "--workers", "3", "--bind", "0.0.0.0:8000", "app:app"]