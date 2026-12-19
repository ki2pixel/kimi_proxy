#!/bin/bash
# Démarrage du proxy et des serveurs MCP HTTP pour le service systemd utilisateur.
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VENV_DIR="$PROJECT_DIR/venv"

cd "$PROJECT_DIR"

# Chargement robuste du fichier .env (sans xargs).
if [ -f ".env" ]; then
    while IFS='=' read -r key value || [ -n "$key" ]; do
        key="${key#"${key%%[![:space:]]*}"}"
        key="${key%"${key##*[![:space:]]}"}"
        [[ -z "$key" || "$key" =~ ^# ]] && continue

        key="${key#export }"
        key="${key#"${key%%[![:space:]]*}"}"
        [[ "$key" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || continue

        value="${value%$'\r'}"
        value="${value#"${value%%[![:space:]]*}"}"
        value="${value%"${value##*[![:space:]]}"}"
        value="${value#\"}"; value="${value%\"}"
        value="${value#\'}"; value="${value%\'}"

        export "$key=$value"
    done < .env
fi

check_venv_python_version() {
    if [ ! -x "$VENV_DIR/bin/python" ]; then
        echo "❌ Exécutable Python introuvable dans $VENV_DIR/bin/python" >&2
        echo "   Reconstruisez le venv : /usr/bin/python3.12 -m venv \"$VENV_DIR\"" >&2
        exit 1
    fi

    local cfg="$VENV_DIR/pyvenv.cfg"
    local expected_mm=""
    if [ -f "$cfg" ]; then
        local raw_ver
        raw_ver="$(grep -E '^(version|version_info)[[:space:]]*=' "$cfg" | head -n 1 | cut -d'=' -f2- || true)"
        raw_ver="${raw_ver#"${raw_ver%%[![:space:]]*}"}"
        if [[ "$raw_ver" =~ ^([0-9]+\.[0-9]+) ]]; then
            expected_mm="${BASH_REMATCH[1]}"
        fi
    fi

    local actual_mm
    actual_mm="$("$VENV_DIR/bin/python" -c 'import sys; print(f"{sys.version_info[0]}.{sys.version_info[1]}")' 2>/dev/null || true)"
    if [ -n "$expected_mm" ] && [ "$actual_mm" != "$expected_mm" ]; then
        echo "❌ Incohérence Python dans $VENV_DIR : pyvenv.cfg attend Python $expected_mm mais $VENV_DIR/bin/python exécute Python ${actual_mm:-inconnu}." >&2
        echo "   Cause fréquente : mise à niveau système de /usr/bin/python3." >&2
        echo "   Reconstruisez le venv : /usr/bin/python3.12 -m venv \"$VENV_DIR\"" >&2
        exit 1
    fi
}

if [ -d "$VENV_DIR" ]; then
    check_venv_python_version
    # shellcheck disable=SC1091
    source "$VENV_DIR/bin/activate"
fi

export PYTHONPATH="$PROJECT_DIR/src:${PYTHONPATH:-}"

# Démarre les serveurs MCP HTTP si nécessaire. Le script est idempotent.
if [ -x "$PROJECT_DIR/scripts/start-mcp-servers.sh" ]; then
    "$PROJECT_DIR/scripts/start-mcp-servers.sh" start \
        || echo "⚠️ Démarrage partiel des serveurs MCP" >&2
fi

# Le processus principal reste au premier plan pour systemd (Type=simple).
exec python -m kimi_proxy \
    --host "${KIMI_HOST:-127.0.0.1}" \
    --port "${KIMI_PORT:-8000}"
