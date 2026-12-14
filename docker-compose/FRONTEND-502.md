# Frontend 502: response headers exceed the proxy buffer

The identifying Nginx error is:

```text
upstream sent too big header while reading response header from upstream
```

When its upstream is `frontend:3000`, configure the frontend `location /`
in `proxy/default.conf.template` with:

```nginx
location / {
    proxy_buffer_size       128k;
    proxy_buffers           8 256k;
    proxy_busy_buffers_size 512k;

    proxy_pass ${FRONT_PROXY_PASS};
    # Retain the existing proxy_set_header directives here.
}
```

The development and no-services templates receive the same settings where they
proxy the frontend. The backend-only template has no active frontend route.

## Apply on an existing server

Work from the deployment's `docker-compose` directory. Back up the template before
editing it and retain the other settings in its frontend location. Template files
are bind-mounted into the official Nginx container, but a reload alone does not
render changed templates. Regenerate the configuration, validate it, then reload:

```sh
docker compose exec -T proxy /docker-entrypoint.d/20-envsubst-on-templates.sh &&
docker compose exec -T proxy nginx -t &&
docker compose exec -T proxy nginx -s reload
```

This applies the proxy configuration without restarting the backend, frontend or
database. Verify the homepage and a transaction page in a browser; a successful
curl monitor request alone is insufficient because response headers can vary
with the request. The proxy log should stop reporting oversized frontend headers.

This change does not complete the separate database background migrations.

## Validation

All 14 retained templates across the v10 deployment and v11/v12 upgrade branches
pass Nginx syntax validation. A controlled frontend response with a 12 KB header
reproduces the same Nginx error and HTTP 502 with the original location, and
returns HTTP 200 with the enlarged buffers. Validation uses the cached official
`nginx:alpine` image; no application image is built or published.

Sources: [Nginx proxy response buffers](https://nginx.org/en/docs/http/ngx_http_proxy_module.html#proxy_buffer_size)
and the [official image's template renderer](https://github.com/nginx/docker-nginx/blob/master/entrypoint/20-envsubst-on-templates.sh).
