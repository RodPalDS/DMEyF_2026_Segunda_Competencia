#!/bin/bash
# alistar_vm.sh -- deja una VM lista y protegida para correr BF_NUEVO. Se corre como root, una vez por VM:
#   sudo -u ds cat /home/ds/buckets/b1/alistar_vm.sh | sudo bash
# 1) Apaga las actualizaciones automaticas de Ubuntu: el 23/11 reiniciaron servicios y mataron la sesion de tmux con R adentro.
# 2) Apaga el escritorio remoto (puerto 3389 abierto a internet): queda girando en falso, usa CPU y traba a LightGBM.
# 3) Corre preparar_vm.sh como ds (dataset, carpetas, archivos del bucket y paquetes de R).
set -uo pipefail

echo "== 1) Actualizaciones automaticas: las apago"
systemctl stop apt-daily.timer apt-daily-upgrade.timer apt-daily.service apt-daily-upgrade.service unattended-upgrades.service 2>/dev/null
systemctl disable apt-daily.timer apt-daily-upgrade.timer unattended-upgrades.service 2>/dev/null
systemctl mask apt-daily.service apt-daily-upgrade.service 2>/dev/null

echo "== 2) Escritorio remoto: lo apago"
systemctl stop gnome-remote-desktop.service 2>/dev/null
systemctl disable gnome-remote-desktop.service 2>/dev/null
systemctl mask gnome-remote-desktop.service 2>/dev/null
pkill -f gnome-remote-desktop-daemon 2>/dev/null
sleep 3

echo "== 3) Verificacion"
for u in apt-daily.timer apt-daily-upgrade.timer unattended-upgrades.service gnome-remote-desktop.service; do
  printf "   %-32s %s\n" "$u" "$(systemctl is-active "$u" 2>/dev/null)"
done
if pgrep -f gnome-remote-desktop-daemon >/dev/null; then echo "   ATENCION: el escritorio remoto sigue corriendo"; else echo "   escritorio remoto: apagado"; fi
if ss -tln | grep -q ':3389 '; then echo "   ATENCION: el puerto 3389 sigue abierto"; else echo "   puerto 3389: cerrado"; fi

echo "== 4) Preparacion (como ds)"
sudo -u ds -H bash -c 'cp ~/buckets/b1/preparar_vm.sh ~ && bash ~/preparar_vm.sh'
