#!/usr/bin/env bash
set -euo pipefail

SRC_DIR="${1:-../subscriber-manager}"

if [ ! -f "$SRC_DIR/app.py" ]; then
  echo "ERROR: Cannot find $SRC_DIR/app.py"
  exit 1
fi

cp "$SRC_DIR/app.py" ./app.py
cp "$SRC_DIR/xui_client.py" ./xui_client.py
cp "$SRC_DIR/requirements.txt" ./requirements.txt
cp "$SRC_DIR/init.sql" ./init.sql
rm -rf ./templates
cp -R "$SRC_DIR/templates" ./templates

python3 - << 'INNER'
from pathlib import Path

with open("app.py", "r") as f:
    code = f.read()

if '"/healthz"' not in code:
    anchor = 'if __name__ == "__main__":'
    assert anchor in code, "Could not locate __main__ block in app.py"
    healthz_route = '''@app.route("/healthz", methods=["GET"])
def healthz():
    conn = None
    try:
        conn = get_db_connection()
        cur = conn.cursor()
        cur.execute("SELECT 1")
        cur.fetchone()
        cur.close()
        return jsonify({"status": "ok", "db": "up"}), 200
    except Exception as e:
        return jsonify({"status": "degraded", "db": "down", "error": str(e)}), 503
    finally:
        if conn:
            conn.close()


'''
    code = code.replace(anchor, healthz_route + anchor, 1)
    print("Injected /healthz probe endpoint into synced app.py")
else:
    print("/healthz already present in app.py")

old = 'if request.endpoint in ("login", "static"):'
new = 'if request.endpoint in ("login", "static", "healthz", "livez"):'
if old in code:
    code = code.replace(old, new, 1)
    print("Exempted healthz/livez from require_login")
elif '"livez"' in code.split("def require_login", 1)[-1].split("def ", 1)[0]:
    print("healthz/livez already exempt in require_login")
elif '"healthz"' in code.split("def require_login", 1)[-1].split("def ", 1)[0]:
    code = code.replace(
        'if request.endpoint in ("login", "static", "healthz"):',
        'if request.endpoint in ("login", "static", "healthz", "livez"):',
        1,
    )
    print("Exempted livez from require_login")
else:
    raise SystemExit("Could not patch require_login for healthz/livez exemption")

with open("app.py", "w") as f:
    f.write(code)

init = Path("init.sql").read_text().rstrip() + "\n"
indented = "".join("    " + (line if line.strip() else "") + "\n" for line in init.splitlines())
path = Path("manifests/mariadb.yaml")
text = path.read_text()
start = text.index("  init.sql: |\n")
end = text.index("---\n", start)
path.write_text(text[:start] + "  init.sql: |\n" + indented + text[end:])
print("Updated manifests/mariadb.yaml ConfigMap from init.sql")
INNER

echo "Synced application files from $SRC_DIR successfully."
