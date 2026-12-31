# Build the application and its native gems against Debian 12's glibc.
FROM debian:12-slim
RUN apt-get update -qq && apt-get install -y --no-install-recommends \
    build-essential ca-certificates curl pkg-config tar gzip xz-utils patch \
    && rm -rf /var/lib/apt/lists/*
