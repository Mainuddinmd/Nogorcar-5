# Build stage: Flutter SDK + build web
FROM ghcr.io/cirruslabs/flutter:stable AS builder

WORKDIR /app

# Copy pubspec first for better caching
COPY NogorCar/pubspec.yaml NogorCar/pubspec.lock ./

# Get dependencies
RUN flutter pub get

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