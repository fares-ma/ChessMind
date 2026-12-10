FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PYTHONPATH=/app \
    CHESSMIND_DB_PATH=/data/chessmind.db \
    STOCKFISH_PATH=/usr/local/bin/stockfish

ARG TARGETARCH
RUN apt-get update \
    && apt-get install -y --no-install-recommends curl ca-certificates tar \
    && if [ "$TARGETARCH" = "amd64" ] && grep -q avx2 /proc/cpuinfo 2>/dev/null; then \
         curl -fsSL -o /tmp/sf.tar "https://github.com/official-stockfish/Stockfish/releases/download/sf_17/stockfish-ubuntu-x86-64-avx2.tar" \
         && tar -xf /tmp/sf.tar -C /tmp \
         && mv /tmp/stockfish/stockfish-ubuntu-x86-64-avx2 /usr/local/bin/stockfish \
         && chmod +x /usr/local/bin/stockfish \
         && rm -rf /tmp/sf.tar /tmp/stockfish; \
       else \
         apt-get install -y --no-install-recommends stockfish \
         && ln -sf /usr/games/stockfish /usr/local/bin/stockfish; \
       fi \
    && printf "uci\nquit\n" | /usr/local/bin/stockfish | grep -q "uciok" \
    && apt-get clean && rm -rf /var/lib/apt/lists/*

WORKDIR /app
COPY requirements.txt /app/requirements.txt
RUN pip install --no-cache-dir -r /app/requirements.txt \
    && useradd -u 1000 --create-home --no-log-init --shell /bin/bash appuser

COPY app /app/app
COPY release_meta.json /app/release_meta.json
RUN mkdir -p /data && chown -R appuser:appuser /app /data

USER appuser

EXPOSE 8090

CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8090", "--workers", "1", "--proxy-headers", "--forwarded-allow-ips", "127.0.0.1,172.28.0.0/24", "--ws-ping-interval", "25", "--ws-ping-timeout", "30"]
