#!/usr/bin/env bash
# kids-control — deploy to the child's computer, then start the remote manager here.
#
# Usage: ./deploy.sh <user@child-pc> [--port 8800] [--no-manager] [--dry-run]
#
#   1. Checks that ssh reaches the child's computer (key-based, no password).
#   2. Pushes install.sh and uninstall.sh to /opt/kids-control, and the config files
#      the child's computer does not have yet. Lists already there are kept: they are
#      edited from the manager.
#   3. Runs the installer there (sudo). The first deployment asks for the sudo password
#      of <user> in this terminal; later ones do not, once the sudoers line of the README
#      is in place.
#   4. Starts the manager on THIS computer: http://127.0.0.1:<port> (Ctrl+C stops it).
#
# --no-manager : stop after step 3.   --dry-run : print the commands, change nothing.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REMOTE="" PORT=8800 MANAGER=1 DRY=0
REMOTE_DIR=/opt/kids-control

while [ $# -gt 0 ]; do
  case "$1" in
    --port) PORT="${2:?--port needs a value}"; shift 2 ;;
    --no-manager) MANAGER=0; shift ;;
    --dry-run) DRY=1; shift ;;
    -h|--help) sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) echo "Unknown option: $1" >&2; exit 2 ;;
    *) [ -z "$REMOTE" ] || { echo "Only one target: got '$REMOTE' and '$1'." >&2; exit 2; }; REMOTE="$1"; shift ;;
  esac
done
[ -n "$REMOTE" ] || { echo "Usage: $0 <user@child-pc> [--port 8800] [--no-manager] [--dry-run]" >&2; exit 2; }
case "$REMOTE" in *@*) ;; *) echo "Target must be user@host, got '$REMOTE'." >&2; exit 2 ;; esac
case "$PORT" in ''|*[!0-9]*) echo "--port must be a number." >&2; exit 2 ;; esac

info(){ printf '\033[1;34m[kids-control]\033[0m %s\n' "$*"; }
run(){ if [ "$DRY" -eq 1 ]; then printf '  would run: %s\n' "$*"; else "$@"; fi; }
SSH=(ssh -o ConnectTimeout=8)

info "1. Reaching $REMOTE"
if [ "$DRY" -eq 0 ]; then
  "${SSH[@]}" -o BatchMode=yes "$REMOTE" true \
    || { echo "ssh cannot reach $REMOTE with a key (check: ssh $REMOTE)." >&2; exit 1; }
fi

info "2. Pushing the program to $REMOTE:$REMOTE_DIR"
STAGE="/tmp/kids-control-deploy.$$"
if [ "$DRY" -eq 1 ]; then
  echo "  would run: tar install.sh uninstall.sh config | ssh $REMOTE (staging in $STAGE)"
else
  tar -C "$HERE" -cz install.sh uninstall.sh config \
    | "${SSH[@]}" "$REMOTE" "rm -rf '$STAGE' && mkdir -p '$STAGE' && tar -xz -C '$STAGE'"
fi

info "3. Installing on $REMOTE (sudo)"
# One sudo session: program files replaced, missing config files added, installer run.
REMOTE_SCRIPT="set -e
sudo mkdir -p $REMOTE_DIR/config
sudo install -m 0755 $STAGE/install.sh $STAGE/uninstall.sh $REMOTE_DIR/
for f in $STAGE/config/*; do
  [ -e \"$REMOTE_DIR/config/\$(basename \"\$f\")\" ] || sudo install -m 0644 \"\$f\" $REMOTE_DIR/config/
done
sudo $REMOTE_DIR/install.sh
rm -rf $STAGE"
if [ "$DRY" -eq 1 ]; then
  echo "  would run on $REMOTE:"; printf '%s\n' "$REMOTE_SCRIPT" | sed 's/^/    /'
else
  "${SSH[@]}" -t "$REMOTE" "$REMOTE_SCRIPT"
fi

if [ "$MANAGER" -eq 0 ]; then info "Deployed. Manager not started (--no-manager)."; exit 0; fi
info "4. Manager on this computer: http://127.0.0.1:$PORT"
run exec python3 "$HERE/manager.py" "$REMOTE" --port "$PORT" --no-browser
