import os
from flask import Flask
import redis  # Fixed by adding redis to requirements.txt

app = Flask(__name__)

# Try to connect to Redis at import time; failures are handled gracefully
try:
    r = redis.Redis(
        host=os.environ.get('REDIS_HOST', 'localhost'),
        port=int(os.environ.get('REDIS_PORT', 6379)),
        db=0,
    )
    r.ping()
    redis_status = "Connected"
except Exception as e:
    redis_status = f"Error connecting to Redis: {e}"

@app.route('/')
def hello():
    return f"Hello, World! This app is running. Redis Status: {redis_status}\n"

if __name__ == '__main__':
    # Bug 2 fix: bind to 0.0.0.0 so reverse proxies / containers can reach it
    host = os.environ.get("FLASK_HOST", "0.0.0.0")
    port = int(os.environ.get("FLASK_PORT", 8000))
    app.run(host=host, port=port)
