# CloudPulse en local

## Flujo y límites

```text
Navegador :8080 → Nginx / React → FastAPI :8000 → PostgreSQL :5432
                                               ↑
                       Render /health ← worker ┘
```

Compose publica únicamente el frontend y lo vincula a la interfaz local. La red `data` es interna y contiene a PostgreSQL, la API y el worker durante su ejecución. La red `edge` conecta el frontend con la API. El worker usa `egress` para consultar HTTPS y termina después de guardar el resultado. La URL está fijada en el código y el worker mantiene la verificación TLS y desactiva las redirecciones.

Los Dockerfiles de Python y React usan varias etapas. La API y el worker ejecutan con UID 10001. El frontend hereda el usuario de la imagen Nginx no privilegiada. Los datos se guardan en `pgdata` con Compose y en `.local/postgres` con el arranque directo en Windows.

## Verificaciones

- `GET /api/health` verifica el proceso de la API. `GET /api/ready` verifica el acceso a la base y la tabla.
- `GET /api/summary` devuelve la última muestra, las 30 más recientes y la disponibilidad por muestras de 24 horas.
- Las pruebas del worker simulan respuestas HTTP, lentitud, timeout y error de conexión. Las pruebas de la API cubren salud, solo lectura, indisponibilidad de PostgreSQL y ausencia de datos.
- Para comprobar persistencia con Compose, ejecuta el worker, consulta el historial, ejecuta `docker compose down` y levanta `db`, `api` y `frontend` otra vez. Los identificadores previos deben seguir en `/api/summary`.
- Para inspeccionar el UID con Docker usa `docker compose exec api id`, `docker compose exec frontend id` y `docker compose run --rm --no-deps --entrypoint id worker`.

## Resultado en Windows

- El 7 de diciembre de 2026 el worker guardó una medición real de Render con estado `UP`, código HTTP 200 y latencia de 272 ms.
- PostgreSQL conservó la medición después de detener e iniciar el entorno local completo.
- Pasaron siete pruebas automatizadas. Vite compiló la versión de producción. En Edge se comprobó el historial, la actualización manual y el diseño móvil.
- Esta primera validación usó el arranque directo de Windows y su almacén local independiente.

[Captura del dashboard con la medición real](../screenshots/02-local-dashboard.png).

## Resultado con Docker Compose

Validación local del 7 de diciembre de 2026 con Docker Engine 29.10.1 en Linux y Compose 5.8.1.

| Imagen | UID del proceso | Tamaño mostrado por Docker |
| --- | ---: | ---: |
| `cloudpulse-api:local` | 10001 | 237 MB |
| `cloudpulse-web:local` | 101 | 90,5 MB |
| `cloudpulse-worker:local` | 10001 | 218 MB |

- El worker se ejecutó y terminó tras guardar una muestra real con HTTP 200 y 287 ms de latencia. [Consulta a Render](../screenshots/01-render-health.png) · [Dashboard en Docker](../screenshots/02-local-dashboard-docker.png)
- Docker Compose levantó PostgreSQL, FastAPI y Nginx. El dashboard solo publica el puerto 8080 en loopback. La API respondió `ready` y devolvió HTTP 405 al intentar escribir en `/api/summary`. [Servicios y salida del worker](../screenshots/03-compose-health.png)
- La muestra conservó su ID, fecha y contenido al recrear los contenedores con `docker compose down` y `docker compose up -d --wait db api frontend`. La prueba conservó el volumen `cloudpulse_pgdata`. [Prueba de persistencia](../screenshots/04-persistence.png)
- Se inspeccionaron los miembros de `edge`, `data` y `egress` con un contenedor temporal del worker. El frontend solo pertenecía a `edge` y no pudo resolver `db`. [Aislamiento de redes](../screenshots/05-network-isolation.png)
- Se comprobó el UID efectivo de las tres imágenes de la aplicación. [UID y tamaños de imagen](../screenshots/06-nonroot-images.png)
- En contenedores desechables basados en las imágenes de la API y el worker pasaron 4 y 3 pruebas, respectivamente. [Salida de las pruebas](../screenshots/07-unit-tests.png)

La captura del dashboard muestra la aplicación servida por Nginx. Las demás evidencias de Docker muestran la salida de los comandos ejecutados durante la verificación.
