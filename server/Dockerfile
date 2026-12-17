FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PYTHONPATH=/app \
    CHESSMIND_DB_PATH=/data/chessmind.db \
    STOCKFISH_PATH=/usr/local/bin/stockfish

ARG TARGETARCH
RUN ((apt-get -o Acquire::http::Timeout=8 -o Acquire::Retries=0 update \
      && apt-get -o Acquire::http::Timeout=8 install -y --no-install-recommends curl ca-certificates tar) \
     || (sed -i 's|deb\.debian\.org|ftp.de.debian.org|g' /etc/apt/sources.list.d/debian.sources \
         && apt-get update \
         && apt-get install -y --no-install-recommends curl ca-certificates tar)) \
    && if [ "$TARGETARCH" = "amd64" ]; then \
         curl -fsSL --http1.1 --retry 3 --retry-delay 2 -o /tmp/sf.tar.gz "https://github.com/official-stockfish/Stockfish/releases/download/sf_19/stockfish-linux-x86-64-universal.tar.gz" \
         && echo "9defc0d4e55d49c65a6d042f3e571a39fcea499ade6dbe741b53b8c65e03611f  /tmp/sf.tar.gz" | sha256sum -c - \
         && mkdir -p /tmp/sf && tar -xzf /tmp/sf.tar.gz -C /tmp/sf \
         && SF_BIN="$(find /tmp/sf -type f -name 'stockfish*' ! -name '*.tar*' | head -n 1)" \
         && mv "$SF_BIN" /usr/local/bin/stockfish \
         && chmod +x /usr/local/bin/stockfish \
         && rm -rf /tmp/sf.tar.gz /tmp/sf; \
       elif [ "$TARGETARCH" = "arm64" ]; then \
         curl -fsSL --http1.1 --retry 3 --retry-delay 2 -o /tmp/sf.tar.gz "https://github.com/official-stockfish/Stockfish/releases/download/sf_19/stockfish-linux-arm64-universal.tar.gz" \
         && echo "fe26cfd1d9db4c8af3d21e24d9ff34cacb31c1f940085a7583da11796f2bac01  /tmp/sf.tar.gz" | sha256sum -c - \
         && mkdir -p /tmp/sf && tar -xzf /tmp/sf.tar.gz -C /tmp/sf \
         && SF_BIN="$(find /tmp/sf -type f -name 'stockfish*' ! -name '*.tar*' | head -n 1)" \
         && mv "$SF_BIN" /usr/local/bin/stockfish \
         && chmod +x /usr/local/bin/stockfish \
         && rm -rf /tmp/sf.tar.gz /tmp/sf; \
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
