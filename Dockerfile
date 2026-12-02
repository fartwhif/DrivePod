# Stage 1: Build Angular frontend
# Angular 22's cli/build declare engines node ^22.22.3 || ^24.15.0 || >=26, so this
# stage cannot stay on 20; the runtime stage below is unaffected (backend needs 20+).
FROM node:22-bookworm-slim AS frontend-builder
WORKDIR /app/frontend
COPY frontend/package*.json ./
RUN npm ci
COPY frontend/ .
RUN npm run build --configuration=production

# Stage 2: Runtime image
FROM node:20-bookworm-slim AS runtime

# Install system dependencies
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates \
    python3 \
    python3-pip \
    python3-venv \
    ffmpeg \
    vbrfix \
    curl \
    nginx \
    wireguard \
    iproute2 \
    procps \
    iptables \
    unzip \
    && rm -rf /var/lib/apt/lists/*

# Install latest yt-dlp + bgutil PO Token provider + Deno (for JS challenge solving)
RUN curl -L https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp -o /usr/local/bin/yt-dlp \
    && chmod a+rx /usr/local/bin/yt-dlp \
    && pip3 install --break-system-packages bgutil-ytdlp-pot-provider 2>/dev/null || pip3 install bgutil-ytdlp-pot-provider \
    && curl -fsSL https://deno.land/install.sh | sh \
    && mv /root/.deno/bin/deno /usr/local/bin/deno \
    && chmod +x /usr/local/bin/deno \
    && rm -rf /root/.deno

WORKDIR /app

# Backend - copy package files first (better caching)
COPY backend/package*.json ./backend/
RUN cd backend && npm ci

# Copy full backend source (including tsconfig, src, prisma, etc.)
COPY backend/ ./backend/

# Generate fresh Prisma client BEFORE building TypeScript
RUN cd backend && npx prisma generate

# Build TypeScript → JavaScript
RUN cd backend && npm run build

# Copy built Angular app (correct path for recent Angular versions)
COPY --from=frontend-builder /app/frontend/dist/frontend/browser /var/www/drivepod

# Copy nginx config
COPY drivepod-ngnix /etc/nginx/sites-available/drivepod

# Create required directories and set permissions
RUN mkdir -p /app/data /var/www/cache \
    && chown -R www-data:www-data /var/www/drivepod /var/www/cache /app/data

# Enable nginx site
RUN ln -s /etc/nginx/sites-available/drivepod /etc/nginx/sites-enabled/ \
    && rm -f /etc/nginx/sites-enabled/default

# Copy .env file
COPY .env /app/.env

# Copy WireGuard config template
COPY wireguard/wg0.conf.template /etc/wireguard/wg0.conf.template

# Copy entrypoint script
COPY entrypoint.sh /app/entrypoint.sh
RUN chmod +x /app/entrypoint.sh

EXPOSE 80

# Start with our custom entrypoint
ENTRYPOINT ["/app/entrypoint.sh"]