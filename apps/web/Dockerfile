# fond web: the static SvelteKit tree, served by nginx.
#
# Build context is the repo root (podman build -f apps/web/Dockerfile .).
#
# Two stages so the runtime image carries nginx and the built files only: no node,
# no pnpm store, no source. The build stamps the commit into /healthz, which is the
# check the deploy script reads before it calls a deploy good.

# Tag + digest, both stages: the tag names the release, the digest pins the bytes,
# so an upstream re-tag cannot change what this repo ships without a commit here.
FROM docker.io/library/node:24-alpine@sha256:116b800c3754b440ee0aa3ed2f20f5bf3d99a554bfd9adeea09ea8017f6e85f5 AS builder

# pnpm comes from corepack at the version the root package.json pins, so an image
# built here and an image built in CI resolve the lockfile the same way.
RUN corepack enable

WORKDIR /src

# Manifests first: a change to apps/web alone reuses this layer instead of
# reinstalling every dependency again. The workspace is apps/* only, so there is
# no packages/ tree to copy here.
COPY pnpm-workspace.yaml package.json pnpm-lock.yaml ./
COPY apps/web/package.json apps/web/

RUN pnpm install --frozen-lockfile --filter fond-web...

COPY apps/web/ ./apps/web/

RUN pnpm --filter fond-web build

# Distinct content per commit: two commits never produce the same image, so :prev
# is always a usable rollback target and /healthz names the revision that answered.
# adapter-static writes the tree to apps/web/build.
ARG GIT_REV=dev
RUN printf '{"rev":"%s","part":"web"}\n' "$GIT_REV" > apps/web/build/healthz

FROM docker.io/library/nginx:1.30.7-alpine@sha256:caf4e1e032a20f9c3c5e28fc7f25ffd768ad8677b4975c54193075997b3a97e3

# The digest pins the image bytes, not the Alpine repository. This image was
# built before the fixes for the HIGH advisories (busybox, openssl, libxml2)
# reached the 3.24 branch, so the packages are upgraded here; without it the
# trivy gate fails the image and nothing is published for the host to pull.
RUN apk upgrade --no-cache

COPY apps/web/nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=builder /src/apps/web/build/ /usr/share/nginx/html/

EXPOSE 8080
