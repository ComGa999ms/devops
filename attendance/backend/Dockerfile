# syntax=docker/dockerfile:1.7

ARG NODE_IMAGE=node:22-alpine

FROM ${NODE_IMAGE} AS deps
WORKDIR /app

RUN apk add --no-cache openssl

COPY package.json package-lock.json ./
COPY backend/package.json backend/package.json

RUN npm ci --workspace backend --include-workspace-root

COPY backend/prisma backend/prisma
RUN npm run prisma:generate --workspace backend

FROM deps AS build
COPY backend/tsconfig.json backend/tsconfig.json
COPY backend/src backend/src

RUN npm run build --workspace backend
RUN npm prune --omit=dev

FROM ${NODE_IMAGE} AS runtime
ENV NODE_ENV=production
ENV PORT=5000

RUN apk add --no-cache dumb-init openssl

WORKDIR /app
COPY package.json package-lock.json ./
COPY backend/package.json backend/package.json
COPY --from=build /app/node_modules ./node_modules
COPY --from=build /app/backend/dist ./backend/dist
COPY --from=build /app/backend/prisma ./backend/prisma

WORKDIR /app/backend
EXPOSE 5000

HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
  CMD wget -qO- http://127.0.0.1:5000/api/health || exit 1

USER node
CMD ["dumb-init", "node", "dist/index.js"]
