# Debian slim, because every package ships glibc wheels, so there's no compiling and no musl edge cases. Alpine would save some megabytes, but it carries more risk for little gain."
FROM ghcr.io/astral-sh/uv:python3.14-trixie-slim

# Set up a non-root user
RUN groupadd --system --gid 999 nonroot \
 && useradd --system --gid 999 --uid 999 --create-home nonroot

# create app dir and make it the working directory
WORKDIR /app

# Avoid buffering of stdout logs, send as they are created. in case of crash, logs are sent
ENV PYTHONUNBUFFERED=1

# Enable compiling of all python code at build time, rather than runtime to speed up cold starts
ENV UV_COMPILE_BYTECODE=1

# The cache mount is a separate filesystem, so hard links would fail (cache fs and container fs)
ENV UV_LINK_MODE=copy

# Leave out uv dev dependency group
ENV UV_NO_DEV=1

# Dependencies only. Only uv.lock and pyproject.toml are mounted, so this layer is reused until dependencies change.
RUN --mount=type=cache,target=/root/.cache/uv \
    --mount=type=bind,source=uv.lock,target=uv.lock \
    --mount=type=bind,source=pyproject.toml,target=pyproject.toml \
    uv sync --locked --no-install-project

# Source code last: a code change only rebuilds from here down.
# .dockerignore is an allowlist, so only the app's files are copied.
COPY . /app
RUN --mount=type=cache,target=/root/.cache/uv \
    uv sync --locked

# Equivalent to activating the venv, so CMD finds `fastapi`
ENV PATH="/app/.venv/bin:$PATH"

ARG image_sha
ENV IMAGE_SHA=${image_sha}

# Clear any entrypoint inherited from the base image; the container runs CMD only
ENTRYPOINT []

# Everything above is owned by root, so the app can read its code but not change it
USER nonroot

# Documentation only: Container Apps ingress (target_port) publishes the port
EXPOSE 8000

# Exec (JSON) form makes fastapi PID 1, so it receives SIGTERM and shuts down cleanly.
# `run` not `dev` (no auto-reload); 0.0.0.0 so ingress can reach it from outside the container.
CMD ["fastapi", "run", "--host", "0.0.0.0", "--port", "8000", "src/next_departures_api/main.py"]