#!/usr/bin/env bash
set -euo pipefail

TARGET_USER="${SUDO_USER:-$(id -un)}"
TARGET_FILE="/etc/sudoers.d/lidkeep"
TMP_FILE="/tmp/lidkeep_sudoers.$$"

cleanup() {
    rm -f "$TMP_FILE"
}
trap cleanup EXIT

cat > "$TMP_FILE" <<EOF
${TARGET_USER} ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1
EOF

echo "==> Validating sudoers syntax with visudo..."
/usr/sbin/visudo -cf "$TMP_FILE"

echo "==> Installing whitelist rule to ${TARGET_FILE}..."
if [[ "$(id -u)" -eq 0 ]]; then
    /usr/bin/install -m 0440 -o root -g wheel "$TMP_FILE" "$TARGET_FILE"
else
    sudo /usr/bin/install -m 0440 -o root -g wheel "$TMP_FILE" "$TARGET_FILE"
fi

echo "==> Installed successfully:"
/bin/ls -la "$TARGET_FILE"
echo "    Allowed passwordless commands for ${TARGET_USER}:"
echo "      - /usr/bin/pmset -a disablesleep 0"
echo "      - /usr/bin/pmset -a disablesleep 1"
