FROM node:26.13.1-alpine3.24@sha256:6bd9ab43c0ec0190ca7b2d193906cb8b7edf6e7f4afa43ddeccd6452710bffb5 AS build
WORKDIR /src
RUN npm install -g pnpm@12.23.0 --no-audit --no-fund
COPY . .
# Keep the development tree in memory and reuse the package store between builds.
RUN --mount=type=tmpfs,target=/work \
    --mount=type=cache,target=/pnpm-store \
    cp -a /src/. /work/ && cd /work && \
    pnpm install --store-dir=/pnpm-store --frozen-lockfile --trust-lockfile --prod=false --ignore-scripts && \
    pnpm build && pnpm typecheck && pnpm prune --prod --ignore-scripts --store-dir=/pnpm-store && \
    mkdir /out && cp -a build node_modules package.json /out/ && touch /out/.env

FROM node:26.13.1-alpine3.24@sha256:6bd9ab43c0ec0190ca7b2d193906cb8b7edf6e7f4afa43ddeccd6452710bffb5
WORKDIR /app
ENV NODE_ENV=production PORT=3000
RUN addgroup -g 1001 edin && adduser -u 1001 -G edin -D -H edin
COPY --from=build --chown=1001:1001 /out/ /app/
USER 1001:1001
EXPOSE 3000
CMD ["node", "./build/server/index.js"]
