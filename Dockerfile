# Build stage: Flutter SDK + build web
# Flutter 3.32.x includes Dart 3.10.x (compatible with >=3.10.3 <4.0.0)
FROM ghcr.io/cirruslabs/flutter:3.32.0 AS builder

WORKDIR /app

# Copy pubspec files first for better caching
COPY NogorCar/pubspec.yaml NogorCar/pubspec.lock ./

# Get dependencies with verbose output for debugging
RUN flutter pub get --verbose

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