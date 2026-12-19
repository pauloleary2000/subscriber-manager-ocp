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

## Health probes

`GET /healthz` (no auth) → `{"status":"ok","db":"up"}` or `503` if DB is down.

## CRC MicroShift

MicroShift does not provide BuildConfig / ImageStream. Use a local image load and
apply manifests without `buildconfig.yaml` (see git history or prior docs if needed).
