# Subscriber Manager — OpenShift 4.22 Deployment

Dedicated OpenShift Container Platform (OCP 4.22) repository for deploying the Subscriber Manager Flask/Gunicorn app and MariaDB 10.11 under the default `restricted-v2` Security Context Constraint (SCC).

## Syncing Updates from the Podman Repo
Whenever you update `app.py`, `xui_client.py`, or `templates/` in `../subscriber-manager`, run:

    ./sync-from-podman.sh ../subscriber-manager

This copies the latest application files and ensures the unauthenticated `/healthz` probe route is present.

## Deploying to OpenShift 4.22

1. Create the namespace, ImageStream, BuildConfig, MariaDB, and App manifests:

       oc apply -k manifests/

2. Create your Secret from your local `.env` (overriding `DB_HOST=mariadb` for cluster DNS):

       oc create secret generic subscriber-manager-secrets \
         --namespace=subscriber-manager \
         --from-env-file=../subscriber-manager/.env \
         --dry-run=client -o yaml | oc apply -f -
       oc patch secret subscriber-manager-secrets -n subscriber-manager \
         -p '{"stringData":{"DB_HOST":"mariadb"}}'

3. Build the container image on-cluster using Binary Build:

       oc start-build subscriber-manager --from-dir=. --follow -n subscriber-manager

4. Verify pods and get your HTTPS Route URL:

       oc get pods,pvc,route -n subscriber-manager
