# Build stage: Flutter SDK + build web
# Use latest stable Flutter (includes Dart 3.16+, satisfies >=3.10.3 <4.0.0)
FROM ghcr.io/cirruslabs/flutter:latest AS builder

WORKDIR /app

# Install curl for health checks and retry logic
RUN apt-get update && apt-get install -y --no-install-recommends curl ca-certificates && rm -rf /var/lib/apt/lists/*

# Copy pubspec files first for better caching
COPY NogorCar/pubspec.yaml NogorCar/pubspec.lock ./

# Get dependencies using lockfile without verbose output
RUN for i in 1 2 3; do flutter pub get --enforce-lockfile --suppress-analytics && break || sleep 15; done

# Copy entire project
COPY NogorCar/ ./

# Build web release
RUN flutter build web --release --no-wasm-dry-run

# Serve stage: nginx
FROM nginx:alpine

# Copy built web assets
COPY --from=builder /app/build/web /usr/share/nginx/html

# Copy nginx config template for SPA routing with dynamic $PORT
ENV PORT=8080
COPY nginx.conf /etc/nginx/templates/default.conf.template

EXPOSE 8080

CMD ["nginx", "-g", "daemon off;"]