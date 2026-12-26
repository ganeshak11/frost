#!/usr/bin/env bash
# inside the sandbox: install Frost's widgets as they are in /nest/frost now and start Plasma again
bash /nest/frost/widgets/install-widgets.sh >/dev/null || exit 1
kquitapp6 plasmashell >/dev/null 2>&1; for i in $(seq 40); do pgrep -x plasmashell >/dev/null || break; sleep .1; done; pkill -x plasmashell; pkill -f frost/bin/frostd
export FROST_SYS=/nest/sys QML_IMPORT_PATH=$HOME/.local/share/frost/qml
(LD_PRELOAD=/nest/rfkill.so setsid plasmashell --no-respawn > /nest/log/shell.log 2>&1 &); for i in $(seq 60); do qdbus6 org.kde.plasmashell /PlasmaShell >/dev/null 2>&1 && break; sleep .25; done
sleep "${1:-7}"
grep -aE "org.frost|frost/bus|TypeError|ReferenceError|SyntaxError|Binding loop|Unable to assign|Dynamic Island" /nest/log/shell.log | grep -v KPackageStr | sed 's#file:///home/[^/]*/.local/share/plasma/plasmoids/##' | sort | uniq -c | sort -rn | cut -c1-260 | head -25
