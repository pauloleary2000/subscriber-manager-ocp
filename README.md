# Subscriber Manager — OpenShift Deployment

OpenShift / CRC deployment companion for the Podman source of truth in
`../subscriber-manager`. Runs the Flask/Gunicorn app plus MariaDB 10.11 under the
default `restricted-v2` SCC.

## Sync from Podman

After changing app code in `../subscriber-manager`:

```bash
./sync-from-podman.sh ../subscriber-manager
```

This copies:

- `app.py`, `xui_client.py`, `requirements.txt`, `init.sql`, `templates/`

And ensures:

- Unauthenticated `GET /healthz` exists and bypasses the login gate (probes)
- `manifests/mariadb.yaml` ConfigMap `init.sql` matches the synced bootstrap schema

Commit the synced files in **this** repo before building/rolling out.

## Manifests

| File | Purpose |
|---|---|
| `namespace.yaml` | `subscriber-manager` project |
| `buildconfig.yaml` | ImageStream + Binary BuildConfig (**full OCP only**) |
| `mariadb.yaml` | MariaDB 10.11 Deployment, Service, PVC, init ConfigMap |
| `app.yaml` | App Deployment (`/healthz` probes), Service, Route (edge TLS + HTTP redirect), tg_session PVC |
| `secret.example.yaml` | Example Secret keys (copy → `secret.yaml`, gitignored) |
| `kustomization.yaml` | `oc apply -k manifests/` bundle |

## Secrets

Create from the Podman `.env`, forcing in-cluster DB DNS:

```bash
oc create secret generic subscriber-manager-secrets \
  --namespace=subscriber-manager \
  --from-env-file=../subscriber-manager/.env \
  --dry-run=client -o yaml | oc apply -f -
oc patch secret subscriber-manager-secrets -n subscriber-manager \
  -p '{"stringData":{"DB_HOST":"mariadb"}}'
```

Important keys for a useful UI (same meanings as the Podman README):

- `ADMIN_*` / `STAFF_*` — login
- `XUI_URL`, `XUI_MEMBER_ID`, optional `XUI_USERNAME` / `XUI_PASSWORD`
- `WEBPLAYER_URL`, `TEST_SERVICE_*`
- `TELEGRAM_ENABLED` — default `false`; set `true` only if you want the Telegram drawer
- `MYSQL_*` — MariaDB bootstrap (must match `DB_USER` / `DB_PASSWORD` / `DB_NAME`)

Fresh MariaDB only creates empty tables from `init.sql`. Restore subscribers with
**System → Restore DB** (use the **https://** Route URL) or `oc exec` + `mysql < dump.sql`.
XUI Sync also needs a session: Sign in via the UI, or import `app_settings` rows
(`xui_phpsessid`, `xui_enabled`, …) from another environment.

## Deploy on full OpenShift (BuildConfig available)

1. Apply manifests:

   ```bash
   oc apply -k manifests/
   ```

2. Create/patch the Secret (see above).

3. Binary build from this directory:

   ```bash
   oc start-build subscriber-manager --from-dir=. --follow -n subscriber-manager
   ```

4. Verify:

   ```bash
   oc get pods,pvc,route -n subscriber-manager
   ```

The app image reference in `app.yaml` defaults to the internal registry
ImageStream tag produced by the BuildConfig.

## Deploy on CRC MicroShift

CRC with `preset: microshift` does **not** provide BuildConfig / ImageStream /
internal registry APIs. Use a local image load instead.

1. Sync + build with the OCP Dockerfile:

   ```bash
   ./sync-from-podman.sh ../subscriber-manager
   podman build -t localhost/subscriber-manager-ocp:latest .
   ```

2. Load the image into the CRC VM (shared with CRI-O):

   ```bash
   podman save -o /tmp/subscriber-manager-ocp.tar localhost/subscriber-manager-ocp:latest
   scp -i ~/.crc/machines/crc/id_ed25519 -P 2222 \
     /tmp/subscriber-manager-ocp.tar core@127.0.0.1:/tmp/
   ssh -i ~/.crc/machines/crc/id_ed25519 -p 2222 core@127.0.0.1 \
     'sudo podman load -i /tmp/subscriber-manager-ocp.tar && rm -f /tmp/subscriber-manager-ocp.tar'
   ```

3. Apply manifests **without** `buildconfig.yaml`:

   ```bash
   oc apply -f manifests/namespace.yaml
   oc apply -f manifests/mariadb.yaml
   # Patch app image to the loaded local tag + Never pull, then apply:
   #   image: localhost/subscriber-manager-ocp:latest
   #   imagePullPolicy: Never
   oc apply -f manifests/app.yaml   # after patching image fields as above
   ```

4. Create/patch the Secret (same as full OCP).

5. Roll out after later image loads:

   ```bash
   oc rollout restart deployment/subscriber-manager -n subscriber-manager
   oc rollout status deployment/subscriber-manager -n subscriber-manager
   ```

6. Open the Route (MicroShift commonly uses `*.apps.127.0.0.1.nip.io`):

   ```bash
   oc get route -n subscriber-manager
   ```

Example: `https://subscriber-manager.apps.127.0.0.1.nip.io`

### Restore DB on a TLS Route

The Route uses edge TLS with `insecureEdgeTerminationPolicy: Redirect`. An
`http://` form POST is redirected to `https://` and browsers often replay that as
**GET**, which used to yield **405 Method Not Allowed**. The UI now restores via
`fetch()` POST; still prefer the **https://** URL. A bare GET `/restore-db`
redirects back to the dashboard with a warning instead of 405.

## Health probes

Deployment probes hit `GET /healthz` (no auth). Response:

```json
{"status": "ok", "db": "up"}
```

or `503` when the database is unreachable.

## Layout

```
Dockerfile              # python:3.11-slim + gunicorn, arbitrary-UID friendly
app.py                  # Synced from Podman (+ /healthz)
xui_client.py
templates/
init.sql                # Synced bootstrap schema
requirements.txt
sync-from-podman.sh
manifests/
README.md
```
