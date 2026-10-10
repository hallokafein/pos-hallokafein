# syntax=docker/dockerfile:1
FROM node:24-alpine AS build
WORKDIR /workspace

COPY package.json package-lock.json ./
COPY apps/api/package.json ./apps/api/package.json
RUN npm ci --workspace @hallo-kafein/api --include-workspace-root=false

COPY apps/api ./apps/api
# Prisma's config requires DATABASE_URL at generate time; this build-only dummy is never saved in the image.
RUN DATABASE_URL="postgresql://build:build@127.0.0.1:5432/build?schema=public" \
    npm run db:generate --workspace @hallo-kafein/api \
    && npm run build --workspace @hallo-kafein/api

FROM node:24-alpine AS runtime
ENV NODE_ENV=production
ENV PORT=3000
WORKDIR /workspace

COPY package.json package-lock.json ./
COPY apps/api/package.json ./apps/api/package.json
RUN npm ci --omit=dev --workspace @hallo-kafein/api --include-workspace-root=false \
    && npm cache clean --force

COPY --from=build --chown=node:node /workspace/apps/api/dist ./apps/api/dist
COPY --from=build --chown=node:node /workspace/apps/api/prisma ./apps/api/prisma
COPY --from=build --chown=node:node /workspace/apps/api/prisma.config.ts ./apps/api/prisma.config.ts

USER node
EXPOSE 3000
HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
  CMD node -e "fetch('http://127.0.0.1:3000/api/v1/health').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))"
CMD ["node", "apps/api/dist/main.js"]
