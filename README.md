# Subscriber Manager — OpenShift GitOps Deployment

OpenShift companion for the Podman source of truth in `../subscriber-manager`.
Runs the Flask/Gunicorn app plus MariaDB 10.11 under the default `restricted-v2`
SCC, managed by **OpenShift GitOps (Argo CD)** with an in-cluster **Git-source
BuildConfig**.

## Day-to-day flow

1. Change app code in `../subscriber-manager`.
2. Sync into this repo:

   ```bash
   ./sync-from-podman.sh ../subscriber-manager
   ```

3. Commit and push to `main` on GitHub.
4. BuildConfig builds from git → ImageStream `subscriber-manager:latest`.
5. Deployment rolls via the ImageStream trigger; Argo keeps cluster YAML = git.

## Sync from Podman

```bash
./sync-from-podman.sh ../subscriber-manager
```

Copies `app.py`, `xui_client.py`, `requirements.txt`, `init.sql`, `templates/`,
ensures `/healthz` for probes, and refreshes the MariaDB init ConfigMap in
`manifests/mariadb.yaml`.

## Layout

| Path | Purpose |
|---|---|
| `gitops/application.yaml` | Argo CD Application (bootstrap once; ignores ImageStream digest drift) |
| `manifests/` | Namespace, Argo RBAC, BuildConfig/ImageStream, MariaDB, app Deployment/Service/Route |
| `manifests/argocd-rbac.yaml` | RoleBinding for OpenShift GitOps application-controller |
| `manifests/secret.example.yaml` | Example Secret keys (real secret is **not** in git) |
| `Dockerfile` | python:3.11-slim + gunicorn, arbitrary-UID friendly |
| `sync-from-podman.sh` | Copy app code from the Podman repo |

## Cluster bootstrap (sno-lab-1 / full OCP)

Prereqs:
- OpenShift GitOps installed
- Default StorageClass (e.g. `lvms-vg1`)
- **Internal image registry Managed** (required for Git BuildConfig → ImageStream). On SNO with LVMS (RWO only):

  ```bash
  oc patch configs.imageregistry.operator.openshift.io/cluster --type=merge -p '{
    "spec": {
      "managementState": "Managed",
      "replicas": 1,
      "rolloutStrategy": "Recreate",
      "storage": { "pvc": { "claim": "image-registry-storage" } }
    }
  }'
  # Create an RWO claim if the operator requested RWX (LVMS cannot satisfy RWX):
  oc apply -f - <<'EOF'
  apiVersion: v1
  kind: PersistentVolumeClaim
  metadata:
    name: image-registry-storage
    namespace: openshift-image-registry
  spec:
    accessModes: ["ReadWriteOnce"]
    resources: { requests: { storage: 100Gi } }
    storageClassName: lvms-vg1
  EOF
  ```

1. **Webhook secret** (for GitHub BuildConfig trigger):

   ```bash
   oc create namespace subscriber-manager --dry-run=client -o yaml | oc apply -f -
   oc create secret generic subscriber-manager-github-webhook \
     -n subscriber-manager \
     --from-literal=WebHookSecretKey="$(openssl rand -hex 20)" \
     --dry-run=client -o yaml | oc apply -f -
   ```

2. **App secrets** from the Podman `.env` (force in-cluster DB host):

   ```bash
   oc create secret generic subscriber-manager-secrets \
     --namespace=subscriber-manager \
     --from-env-file=../subscriber-manager/.env \
     --dry-run=client -o yaml | oc apply -f -
   oc patch secret subscriber-manager-secrets -n subscriber-manager \
     -p '{"stringData":{"DB_HOST":"mariadb"}}'
   ```

3. **Argo RBAC** (needed once before the first successful sync; also kept in
   `manifests/argocd-rbac.yaml` for GitOps):

   ```bash
   oc adm policy add-role-to-user admin \
     system:serviceaccount:openshift-gitops:openshift-gitops-argocd-application-controller \
     -n subscriber-manager
   ```

4. **Argo Application** (once):

   ```bash
   oc apply -f gitops/application.yaml
   ```

   Watch sync: Argo UI Route `openshift-gitops-server-openshift-gitops.apps.<cluster>`,
   or `oc get application subscriber-manager -n openshift-gitops`.

5. **First image build** (ConfigChange may already have started one):

   ```bash
   oc start-build subscriber-manager -n subscriber-manager --follow
   ```

6. **GitHub webhook** (optional, for push-triggered builds):

   ```bash
   oc describe bc/subscriber-manager -n subscriber-manager
   # Copy the GitHub webhook URL + use WebHookSecretKey from the secret above
   ```

7. Verify:

   ```bash
   oc get pods,pvc,route -n subscriber-manager
   oc get application subscriber-manager -n openshift-gitops   # Synced / Healthy
   ```

   Route host follows the OpenShift default pattern
   `subscriber-manager-subscriber-manager.apps.<cluster-apps-domain>`
   (namespace + name). Example on sno-lab-1:

   `https://subscriber-manager-subscriber-manager.apps.sno-lab-1.olearys.local`

### DNS / hosts

Point clients at the SNO node IP for API + apps (dnsmasq wildcard is best):

```conf
address=/api.sno-lab-1.olearys.local/192.168.1.185
address=/api-int.sno-lab-1.olearys.local/192.168.1.185
address=/.apps.sno-lab-1.olearys.local/192.168.1.185
```

`/etc/hosts` has no wildcards — list each hostname (console, oauth, gitops,
subscriber-manager Route, …) if you are not using the `.117` dnsmasq server.

### After first deploy

Fresh MariaDB only creates empty tables from `init.sql`. Restore via
**System → Restore DB** on the **https://** Route (prefer https; if Submit sends
you to login, sign in again and retry), or `oc exec` + `mysql`.
Sign in to XUI Sync once (or import `app_settings`).

### Important Secret keys

- `ADMIN_*` / `STAFF_*` — login
- `XUI_URL`, `XUI_MEMBER_ID`, optional `XUI_USERNAME` / `XUI_PASSWORD`
- `WEBPLAYER_URL`, `TEST_SERVICE_*`
- `TELEGRAM_ENABLED` — default `false`
- `MYSQL_*` — must match `DB_USER` / `DB_PASSWORD` / `DB_NAME`

## First deploy on sno-lab-1 — what failed, what fixed it

The initial GitOps apply did **not** come up cleanly. This is the path from that
failure to a working app (OCP **4.21**, LVMS `lvms-vg1`, OpenShift GitOps 1.23).

| Step | Symptom | Cause | Fix |
|---|---|---|---|
| 1 | Argo Application stuck **OutOfSync** / Progressing; only ConfigMaps/PVCs appeared | `openshift-gitops-argocd-application-controller` lacked create on Deployments, Services, Routes, BuildConfigs, ImageStreams | Grant admin in the app namespace (`oc adm policy add-role-to-user admin system:serviceaccount:openshift-gitops:openshift-gitops-argocd-application-controller -n subscriber-manager`). Kept in `manifests/argocd-rbac.yaml`. Terminate the stuck sync and re-sync after the RoleBinding exists. |
| 2 | Build `InvalidOutputReference`: *“integrated container image registry is not configured”* | Image Registry operator `managementState: Removed` (common on SNO installs) | Set registry to **Managed** with PVC storage. |
| 3 | Registry pods Pending; PVC provision failed `unsupported access mode: MULTI_NODE_MULTI_WRITER` | Operator defaulted to RWX; **LVMS only offers RWO** | `replicas: 1`, `rolloutStrategy: Recreate`, and an explicit **RWO** PVC `image-registry-storage` (100Gi on `lvms-vg1`). Delete the failed RWX claim first if needed. |
| 4 | App Deployment **ImagePullBackOff** until the first successful build | No `:latest` image in the ImageStream yet | After registry is Available, `oc start-build subscriber-manager -n subscriber-manager --follow` (or wait for ConfigChange/webhook). ImageStream trigger rolls the Deployment. |
| 5 | Argo stayed **OutOfSync** after a healthy roll | OpenShift ImageStream trigger rewrites the Deployment container image to a digest | `ignoreDifferences` on Deployment image (+ annotations) in `gitops/application.yaml`, with `RespectIgnoreDifferences=true`. |
| 6 | Browser could not open the Route from the Mac | Apps DNS not resolving locally | dnsmasq `address=/.apps.…/` on `.117`, or `/etc/hosts` entries for each hostname (hosts files have no wildcards). |
| 7 | (Prereq, done before app sync) PVCs would hang without a default SC | No default StorageClass initially | Annotate `lvms-vg1` as default; app PVCs omit `storageClassName`. |

Also required (and now in bootstrap docs): app Secret from Podman `.env` with
`DB_HOST=mariadb`, plus `subscriber-manager-github-webhook` for the GitHub
BuildConfig trigger.

**Working end state:** Application `Synced` / `Healthy`; MariaDB + web pods
Running; `GET /healthz` → `{"status":"ok","db":"up"}`; login on the https Route;
Restore DB / XUI Sync as follow-ups on an empty MariaDB.

## Health probes

- `GET /livez` (no auth) → `{"status":"ok"}` — **liveness** (no DB)
- `GET /healthz` (no auth) → `{"status":"ok","db":"up"}` or `503` — **readiness**

Gunicorn runs **1 worker / 8 threads**. `SECRET_KEY` must be set in the app Secret
(sessions break across workers if the key is random per process). The Route sets
`haproxy.router.openshift.io/timeout: 120s`. PVCs are annotated
`Prune=false,Delete=false` so Argo cannot wipe data on Application delete.

## CRC MicroShift

MicroShift does not provide BuildConfig / ImageStream. Use a local image load and
apply manifests without `buildconfig.yaml` (see git history or prior docs if needed).
