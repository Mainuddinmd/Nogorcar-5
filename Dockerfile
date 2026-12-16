# Build stage: Flutter SDK + build web
# Flutter 3.24.3 is a well-tested LTS-compatible version with Dart 3.5.x (satisfies >=3.10.3 <4.0.0)
FROM ghcr.io/cirruslabs/flutter:3.24.3 AS builder

WORKDIR /app

# Install curl for health checks and retry logic
RUN apt-get update && apt-get install -y --no-install-recommends curl ca-certificates && rm -rf /var/lib/apt/lists/*

# Copy pubspec files first for better caching
COPY NogorCar/pubspec.yaml NogorCar/pubspec.lock ./

# Get dependencies with retry logic for network resilience
RUN for i in 1 2 3; do flutter pub get --verbose && break || sleep 15; done

# Copy entire project
COPY NogorCar/ ./

# Build web release
RUN flutter build web --release

# Serve stage: nginx
FROM nginx:alpine

# Copy built web assets
COPY --from=builder /app/build/web /usr/share/nginx/html

# Copy nginx config for SPA routing
COPY nginx.conf /etc/nginx/conf.d/default.conf

EXPOSE 8080

CMD ["nginx", "-g", "daemon off;"]