#!/bin/bash
# Corrige le copier-coller de TEXTE de Windows vers la VM par le Bureau à distance de GNOME.
#
# Symptôme : « mise à jour \ test » collé dans la VM devient « mise \u00e0 jour \u005c test ».
# Cause    : la bibliothèque WinPR de FreeRDP 3 considère que le format « text/plain » est, hors
#            Windows, de l'ASCII où tout caractère non ASCII et la barre oblique inverse sont écrits
#            « \uXXXX » (winpr_utf8ToUtfEscapedString). gnome-remote-desktop lui demande justement
#            « text/plain » pour convertir le texte reçu de Windows (grd-clipboard-rdp.c).
# Correctif : reconstruire gnome-remote-desktop en demandant « text/plain;charset=utf-8 »
#            (le format UTF-8 de WinPR), dans les deux sens du presse-papiers.
#
# Usage (sur la VM, utilisateur formation) :
#   vm-hyperv/corriger-presse-papiers-rdp.sh                  reconstruit le paquet et l'installe
#   vm-hyperv/corriger-presse-papiers-rdp.sh <paquet.rpm>     installe un paquet déjà reconstruit
#                                                              (autres VM de même version)
# Puis redémarrer la VM et rouvrir le Bureau à distance.
set -euo pipefail

SUFFIXE=formation1
TRAVAIL="$HOME/rpmbuild-grd"
CORRECTIF=grd-presse-papiers-utf8.patch

installer() {   # installer <paquet.rpm>
    sudo dnf -y install "$1"
    sudo dnf -y install python3-dnf-plugin-versionlock >/dev/null
    # Empêcher une mise à jour de remplacer le paquet corrigé (à refaire après chaque mise à jour)
    sudo dnf versionlock delete gnome-remote-desktop >/dev/null 2>&1 || true
    sudo dnf versionlock add gnome-remote-desktop
    echo
    rpm -q gnome-remote-desktop
    echo "Paquet corrigé installé. Redémarrer la VM (sudo systemctl reboot), puis rouvrir le Bureau à distance."
    echo "Test : copier « mise à jour \\ test » sous Windows et le coller dans le terminal de la VM."
}

if [ $# -ge 1 ]; then
    [ -f "$1" ] || { echo "Paquet introuvable : $1" >&2; exit 1; }
    installer "$1"
    exit 0
fi

# 0. La bibliothèque WinPR installée doit connaître le format UTF-8 (sinon le correctif casserait tout)
LIBWINPR=$(ls /usr/lib64/libwinpr3.so.? 2>/dev/null | head -1 || true)
if [ -z "$LIBWINPR" ] || ! grep -aq 'text/plain;charset=utf-8' "$LIBWINPR"; then
    echo "WinPR (${LIBWINPR:-absente}) ne connaît pas le format text/plain;charset=utf-8 : correctif non applicable." >&2
    exit 1
fi
echo "Versions installées : $(rpm -q gnome-remote-desktop) ; $(rpm -qf "$LIBWINPR")"

# 1. Outils de construction et paquet source de la version installée
sudo dnf -y install rpm-build dnf-plugins-core
rm -rf -- "${TRAVAIL:?}"
mkdir -p "$TRAVAIL" && cd "$TRAVAIL"
VR=$(rpm -q --qf '%{VERSION}-%{RELEASE}' gnome-remote-desktop)
# Dépôts sources de Rocky uniquement : les dépôts tiers (Docker, VS Code) n'ont pas de sources pour RHEL 10
SOURCES_ROCKY=(--disablerepo='*' --enablerepo=baseos --enablerepo=appstream --enablerepo=crb
               --setopt='*.skip_if_unavailable=1')
dnf download --source "${SOURCES_ROCKY[@]}" "gnome-remote-desktop-$VR" \
  || dnf download --source "${SOURCES_ROCKY[@]}" gnome-remote-desktop
SRPM=$(ls gnome-remote-desktop-*.src.rpm | head -1)
echo "Paquet source : $SRPM"
sudo dnf -y builddep --enablerepo=crb --setopt='*.skip_if_unavailable=1' "./$SRPM"
rpm -i --define "_topdir $TRAVAIL" "./$SRPM" 2>/dev/null

# 2. Correctif : « text/plain » -> « text/plain;charset=utf-8 » dans les conversions WinPR
mkdir -p "$TRAVAIL/tmp" && tar -xf "$TRAVAIL"/SOURCES/gnome-remote-desktop-*.tar.* -C "$TRAVAIL/tmp"
SRC=$(ls -d "$TRAVAIL"/tmp/gnome-remote-desktop-*/ | head -1)
mkdir -p "$TRAVAIL/a/src" "$TRAVAIL/b/src"
cp "$SRC/src/grd-clipboard-rdp.c" "$TRAVAIL/a/src/"
sed 's|"text/plain");|"text/plain;charset=utf-8");|' "$TRAVAIL/a/src/grd-clipboard-rdp.c" > "$TRAVAIL/b/src/grd-clipboard-rdp.c"
N=$(grep -c '"text/plain;charset=utf-8");' "$TRAVAIL/b/src/grd-clipboard-rdp.c" || true)
if [ "${N:-0}" -lt 1 ]; then
    echo "Aucune conversion « text/plain » trouvée dans grd-clipboard-rdp.c : version non prévue." >&2
    exit 1
fi
(cd "$TRAVAIL" && diff -u a/src/grd-clipboard-rdp.c b/src/grd-clipboard-rdp.c > "SOURCES/$CORRECTIF") || true
echo "Correctif : $N conversion(s) modifiée(s)"

# 3. Déclarer le correctif dans le spec et marquer la version
SPEC="$TRAVAIL/SPECS/gnome-remote-desktop.spec"
cp "$SPEC" "$SPEC.origine"
if grep -qE '^Patch[0-9]*:' "$SPEC"; then
    DERNIER=$(grep -nE '^Patch[0-9]*:' "$SPEC" | tail -1 | cut -d: -f1)
else
    DERNIER=$(grep -nE '^Source0?:' "$SPEC" | tail -1 | cut -d: -f1)
fi
sed -i "${DERNIER}a Patch9001: $CORRECTIF" "$SPEC"
if ! grep -q '^%autosetup' "$SPEC"; then
    SETUP=$(grep -n '^%setup' "$SPEC" | head -1 | cut -d: -f1)
    sed -i "${SETUP}a %patch -P 9001 -p1" "$SPEC"
fi
sed -i -E "s/^(Release:[[:space:]]*.+)$/\1.${SUFFIXE}/" "$SPEC"
diff -u "$SPEC.origine" "$SPEC" || true

# 4. Construction (sans les tests, qui demandent une session graphique)
rpmbuild --define "_topdir $TRAVAIL" -bb --nocheck "$SPEC"
RPM=$(ls "$TRAVAIL"/RPMS/x86_64/gnome-remote-desktop-[0-9]*."${SUFFIXE}"*.rpm | head -1)
cp "$RPM" "$HOME/"
echo "Paquet construit : $HOME/$(basename "$RPM") (à copier sur les autres VM)"

# 5. Installation
installer "$RPM"
