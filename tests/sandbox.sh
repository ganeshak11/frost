#!/usr/bin/env bash
# A sealed desktop to press Frost's buttons in. It is Ivory's sandbox (the ivory folder next
# to this one: tests/sandbox.sh says what is in it) with Frost set up instead:
#
#   tests/sandbox.sh start | x 'command' | stop | clean        lives in $FROST_NEST, or /tmp/frost-nest
#   tests/sandbox.sh start && tests/sandbox.sh x 'python3 /nest/frost/tests/press_frost.py [names...]'
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd); IVORY=$HERE/../../ivory/tests
[ -x "$IVORY/sandbox.sh" ] || { echo "needs the ivory repo next to frost" >&2; exit 1; }
export IVORY_NEST=${FROST_NEST:-/tmp/frost-nest}
if [ "${1:-}" = start ]; then
  mkdir -p "$IVORY_NEST"; chmod 700 "$IVORY_NEST"
  rsync -a --delete --exclude .git --exclude .claude --exclude __pycache__ --exclude .build "$HERE/../" "$IVORY_NEST/frost/"
  cp "$HERE/first.sh" "$IVORY_NEST/before.sh"
fi
exec "$IVORY/sandbox.sh" "$@"
