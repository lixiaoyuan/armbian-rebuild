FROM debian:trixie-slim
COPY dependencies.txt /tmp/weston-deps
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends $(cat /tmp/weston-deps) && rm -rf /var/lib/apt/lists/*
WORKDIR /packages
