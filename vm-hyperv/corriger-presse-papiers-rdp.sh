#!/bin/bash
# Corrige le copier-coller de TEXTE de Windows vers la VM par le Bureau à distance de GNOME.
#
# Symptôme : « mise à jour \ test » collé dans la VM devient « mise \u00e0 jour \u005c test ».
# Cause    : la bibliothèque WinPR de FreeRDP 3 considère que le format « text/plain » est, hors
#            Windows, de l'ASCII où tout caractère non ASCII et la barre oblique inverse sont écrits
#            « \uXXXX ». gnome-remote-desktop demande justement « text/plain » à WinPR pour convertir
#            le texte du presse-papiers (src/grd-clipboard-rdp.c).
# Correctif : une petite bibliothèque, préchargée dans le démon gnome-remote-desktop (LD_PRELOAD),
#            remplace la demande « text/plain » par « text/plain;charset=utf-8 », le format UTF-8 de
#            WinPR. Aucun paquet n'est modifié ; les mises à jour restent possibles.
#
# Usage (sur la VM, utilisateur formation) :
#   vm-hyperv/corriger-presse-papiers-rdp.sh             installe le correctif
#   vm-hyperv/corriger-presse-papiers-rdp.sh --verifier  vérifie qu'il est chargé (après redémarrage)
#   vm-hyperv/corriger-presse-papiers-rdp.sh --annuler   retire le correctif
# Après l'installation : redémarrer la VM, puis rouvrir le Bureau à distance.
set -euo pipefail

SO=/usr/local/lib64/libgrd-presse-papiers-utf8.so
DROPIN=formation-presse-papiers-utf8.conf

# Services qui lancent gnome-remote-desktop-daemon : système (connexion à distance),
# utilisateur (partage d'écran, reprise de session après connexion, session sans écran)
unites() {
    rpm -ql gnome-remote-desktop \
      | grep -E '/systemd/(system|user)/gnome-remote-desktop(-handover|-headless)?\.service$' || true
}

dossier_dropin() {   # dossier_dropin <chemin de l'unité>
    local u=$1 nom
    nom=$(basename "$u")
    case $u in
        */systemd/system/*) echo "/etc/systemd/system/${nom}.d" ;;
        */systemd/user/*)   echo "/etc/systemd/user/${nom}.d" ;;
    esac
}

verifier() {
    local pids n=0 p
    pids=$(pgrep -f gnome-remote-desktop-daemon || true)
    if [ -z "$pids" ]; then echo "Aucun démon gnome-remote-desktop en cours."; return 1; fi
    for p in $pids; do
        if sudo grep -q libgrd-presse-papiers-utf8 "/proc/$p/maps" 2>/dev/null; then
            echo "  [ OK ] $(ps -o user=,args= -p "$p")"; n=$((n + 1))
        else
            echo "  [ -- ] $(ps -o user=,args= -p "$p")  (correctif non chargé)"
        fi
    done
    [ "$n" -gt 0 ]
}

case "${1:-}" in
    --verifier)
        verifier && echo "Correctif chargé. Test : copier « mise à jour \\ test » sous Windows et le coller dans la VM."
        exit $? ;;
    --annuler)
        for u in $(unites); do
            d=$(dossier_dropin "$u")
            sudo rm -f -- "${d:?}/${DROPIN}"
            sudo rmdir --ignore-fail-on-non-empty -- "$d" 2>/dev/null || true
        done
        sudo rm -f -- "${SO:?}"
        sudo systemctl daemon-reload
        echo "Correctif retiré. Redémarrer la VM pour revenir au comportement d'origine."
        exit 0 ;;
    "") ;;
    *) sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac

# 0. Vérifications : paquet présent, WinPR qui connaît le format UTF-8
rpm -q gnome-remote-desktop >/dev/null || { echo "gnome-remote-desktop n'est pas installé." >&2; exit 1; }
LIBWINPR=$(ls /usr/lib64/libwinpr3.so.? 2>/dev/null | head -1 || true)
if [ -z "$LIBWINPR" ] || ! grep -aq 'text/plain;charset=utf-8' "$LIBWINPR"; then
    echo "WinPR (${LIBWINPR:-absente}) ne connaît pas le format text/plain;charset=utf-8 : correctif non applicable." >&2
    exit 1
fi
LISTE=$(unites)
[ -n "$LISTE" ] || { echo "Aucun service gnome-remote-desktop trouvé dans le paquet." >&2; exit 1; }
echo "Versions : $(rpm -q gnome-remote-desktop) ; $(rpm -qf "$LIBWINPR")"

# 1. Compiler la bibliothèque de correction
sudo dnf -y install gcc
TMP=$(mktemp -d)
trap 'rm -rf -- "${TMP:?}"' EXIT
cat > "$TMP/correctif.c" <<'EOF'
/* Préchargée dans gnome-remote-desktop-daemon (LD_PRELOAD) par vm-hyperv/corriger-presse-papiers-rdp.sh.
 * WinPR (FreeRDP 3) traite « text/plain » hors Windows comme de l'ASCII avec séquences \uXXXX ;
 * on répond à la place avec l'identifiant du format UTF-8 « text/plain;charset=utf-8 ». */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdint.h>
#include <string.h>

typedef struct s_wClipboard wClipboard;
typedef uint32_t (*get_format_id_fn) (wClipboard *, const char *);

uint32_t ClipboardGetFormatId (wClipboard *clipboard, const char *name)
{
  static get_format_id_fn reel = NULL;

  if (!reel)
    reel = (get_format_id_fn) dlsym (RTLD_NEXT, "ClipboardGetFormatId");
  if (!reel)
    return 0;
  if (name && strcmp (name, "text/plain") == 0)
    {
      uint32_t id = reel (clipboard, "text/plain;charset=utf-8");
      if (id)
        return id;
    }
  return reel (clipboard, name);
}
EOF
gcc -shared -fPIC -O2 -Wall -o "$TMP/libgrd-presse-papiers-utf8.so" "$TMP/correctif.c"
sudo install -D -m 0755 "$TMP/libgrd-presse-papiers-utf8.so" "$SO"
sudo restorecon -v "$SO" >/dev/null 2>&1 || true
echo "Bibliothèque installée : $SO"

# 2. Précharger la bibliothèque dans chaque service du démon (surcharges systemd)
for u in $LISTE; do
    d=$(dossier_dropin "$u")
    sudo mkdir -p "$d"
    printf '[Service]\nEnvironment=LD_PRELOAD=%s\n' "$SO" | sudo tee "$d/$DROPIN" >/dev/null
    echo "Surcharge : $d/$DROPIN"
done
sudo systemctl daemon-reload

# 3. Nettoyer une éventuelle tentative précédente de reconstruction du paquet
rm -rf -- "${HOME:?}/rpmbuild-grd"

echo
echo "Correctif installé. Redémarrer la VM : sudo systemctl reboot"
echo "Puis rouvrir le Bureau à distance et vérifier : vm-hyperv/corriger-presse-papiers-rdp.sh --verifier"
