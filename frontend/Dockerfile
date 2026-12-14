FROM node:22-alpine AS build
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci
COPY index.html vite.config.js ./
COPY src ./src
RUN npm run build

FROM alpine:3.24
RUN apk upgrade --no-cache \
    && apk add --no-cache nginx gettext-envsubst
COPY --from=build /app/dist /usr/share/nginx/html
COPY nginx.conf /etc/nginx/cloudpulse.conf.template
ENV API_UPSTREAM=api:8000
USER nginx
EXPOSE 8080
CMD ["sh", "-ec", "envsubst '${API_UPSTREAM}' < /etc/nginx/cloudpulse.conf.template > /tmp/nginx.conf && exec nginx -c /tmp/nginx.conf -g 'daemon off;'"]
