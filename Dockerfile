# Two images from one file:
#   docker build --target web .   Nginx with the compiled frontend
#   docker build --target api .   FastAPI (default)

FROM node:22-alpine AS frontend
WORKDIR /src
COPY frontend/package*.json ./
RUN npm ci --no-audit --no-fund
COPY frontend/ .
RUN npm run build

FROM nginx:1.29-alpine AS web
ENV API_HOST=app
COPY nginx/default.conf.template /etc/nginx/templates/
COPY --from=frontend /src/dist /usr/share/nginx/html
EXPOSE 8080

FROM python:3.12-slim AS api
WORKDIR /app
COPY backend/requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY backend/app ./app
RUN useradd --system --uid 10001 workshop && mkdir -p /data/uploads && chown -R workshop:workshop /data
USER workshop
EXPOSE 8000
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
