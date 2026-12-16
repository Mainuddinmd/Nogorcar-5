# Build stage: Flutter SDK + build web
# Use latest stable Flutter (includes Dart 3.12+, satisfies >=3.12.0 <4.0.0)
FROM ghcr.io/cirruslabs/flutter:latest AS builder

WORKDIR /app

# Install curl and add swap for Render's 512MB memory limit
RUN apt-get update && apt-get install -y --no-install-recommends curl ca-certificates && rm -rf /var/lib/apt/lists/* \
    && dd if=/dev/zero of=/swapfile bs=1M count=1024 \
    && mkswap /swapfile && swapon /swapfile

# Copy pubspec files first for better caching
COPY NogorCar/pubspec.yaml NogorCar/pubspec.lock ./

# Get dependencies with retry logic (no --enforce-lockfile to allow resolution)
RUN for i in 1 2 3; do flutter pub get --suppress-analytics && break || sleep 15; done

# Copy entire project
COPY NogorCar/ ./

# Build web release
RUN flutter build web --release

# Serve stage: nginx
FROM nginx:alpine

# Copy nginx config for SPA routing
ENV PORT=8080
COPY nginx.conf /etc/nginx/conf.d/default.conf

EXPOSE 8080

CMD ["nginx", "-g", "daemon off;"]
