# Base images pinned by digest: a tag moves under the same name. Renovate or
# a hand bump updates them — `podman pull` the tag, read its digest.

# Supercronic is built here: its released binaries embed the Go standard
# library of their build date, and the image scan refuses the outdated ones.
FROM docker.io/library/golang:1.27.5-alpine@sha256:8a75a689dd0c842764e6df05ff6d8a06fd2c2824f3668352f747bef28e6b39fa AS supercronic
RUN CGO_ENABLED=0 go install github.com/aptible/supercronic@v0.2.52

FROM docker.io/library/python:3.11-slim@sha256:460ebf263e489b10d56154d7e3f4380623a3dbbb28c1c71d49a0a9766864801d

# Nothing uses them, uv installs into .venv; setuptools vendors vulnerable
# copies of wheel and jaraco.context.
RUN pip uninstall -y --root-user-action=ignore setuptools wheel

RUN apt-get update && apt-get install -y --no-install-recommends \
    osm2pgsql \
    git \
    && rm -rf /var/lib/apt/lists/*

COPY --from=ghcr.io/astral-sh/uv:0.13.7@sha256:c7db1d63057f268a8b6da8af9077850a60461f98d23db23c676a82089a050c91 /uv /uvx /bin/
# Cron for containers: runs the daily refresh in the image that carries the
# pipeline, so a deployment needs no scheduler on the host.
COPY --from=supercronic /go/bin/supercronic /bin/supercronic

WORKDIR /app

# Install dependencies first (cache layer)
COPY pyproject.toml uv.lock ./
RUN uv sync --frozen --no-dev

# Copy application code
COPY osm2pgsql/ osm2pgsql/
COPY src/ src/
COPY website/ website/
COPY static/ static/
COPY migrations/ migrations/
COPY config.schema.json ./

# Catalogs are compiled here: only the .po files are tracked
RUN uv run --no-sync pybabel compile -d website/translations

ARG GIT_COMMIT
LABEL org.opencontainers.image.source=https://github.com/hagatopaxi/atp2osm \
      org.opencontainers.image.revision=${GIT_COMMIT} \
      org.opencontainers.image.licenses=GPL-3.0-only
ENV GIT_COMMIT=${GIT_COMMIT}

ARG PORT=8000
ENV PORT=${PORT}
EXPOSE ${PORT}

# 0.0.0.0 so a published port reaches it (compose). A host-network deploy
# behind a reverse proxy binds 127.0.0.1 instead (deploy/atp2osm.container):
# the proxy is then the only way in, and the X-Forwarded-* headers ProxyFix
# trusts are the proxy's.
ARG BIND_HOST=0.0.0.0
ENV BIND_HOST=${BIND_HOST}

# Not root: uid 1000, which the Quadlets map onto the deploying user.
RUN useradd --uid 1000 --create-home app && mkdir -p .cache data logs && chown -R app:app .cache data logs
USER 1000:1000

CMD ["sh", "-c", "exec uv run --no-sync gunicorn --bind \"${BIND_HOST}:${PORT}\" --workers 2 --timeout 120 src.app:app"]
