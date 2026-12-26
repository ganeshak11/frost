# (inside the sandbox) Frost instead of Ivory: installed as a person would, the first time; later only the widgets
export FROST_SYS=/nest/sys
F=/nest/frost
sh_up() { qdbus6 org.kde.plasmashell /PlasmaShell >/dev/null 2>&1; }
start_plasma() { (QML_IMPORT_PATH=$HOME/.local/share/frost/qml LD_PRELOAD=/nest/rfkill.so setsid plasmashell --no-respawn > /nest/log/shell.log 2>&1 &); for i in $(seq 60); do sh_up && break; sleep .5; done; }
if [ -f ~/.frost-ready ]; then bash $F/widgets/install-widgets.sh
else
  start_plasma; sleep 2
  bash $F/install.sh
  bash $F/widgets/install-widgets.sh
  start_plasma; sleep 3
  sed 's/sleep 12$/sleep 5/' $F/desktop.sh > $F/desktop-quick.sh; bash $F/desktop-quick.sh && touch ~/.frost-ready
fi
kbuildsycoca6 >/dev/null 2>&1
start_plasma; sleep 6
exit 0
