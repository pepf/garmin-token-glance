FROM node:22-slim AS build
WORKDIR /app
COPY package.json package-lock.json ./
# npm also installs the musl build of Claude Code; this image is glibc.
RUN npm ci && rm -rf node_modules/@anthropic-ai/claude-agent-sdk-*-musl
COPY . .
RUN npm run build

# .output is self-contained, including the Claude Code binary for this platform.
FROM node:22-slim
WORKDIR /app
ENV NODE_ENV=production PORT=8080
COPY --from=build /app/.output ./.output
RUN mkdir /data
VOLUME /data
EXPOSE 8080
CMD ["node", ".output/server/index.mjs"]
