# Build stage: Flutter SDK + build web
FROM ghcr.io/cirruslabs/flutter:3.24.3 AS builder

WORKDIR /app

# Copy pubspec files first for better layer caching
COPY NogorCar/pubspec.yaml NogorCar/pubspec.lock ./

# Get dependencies with retry logic
RUN for i in 1 2 3; do flutter pub get && break || sleep 15; done

# Copy entire project
COPY NogorCar/ ./

# Build web release
RUN flutter build web --release

# Serve stage: nginx
FROM nginx:alpine

COPY --from=builder /app/build/web /usr/share/nginx/html

# Copy nginx config for SPA routing
COPY nginx.conf /etc/nginx/conf.d/default.conf

EXPOSE 8080

CMD ["nginx", "-g", "daemon off;"]