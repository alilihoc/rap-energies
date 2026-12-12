#!/usr/bin/env bash
# Publie le site sur l'hébergement Hostinger « Unlimited » (compte u853507957, depuis le déménagement du 6 décembre
# 2026). Il n'y a plus d'accès SSH : les fichiers partent par l'adresse d'envoi de l'outil Hostinger (protocole TUS),
# un par un, et seuls ceux qui ont changé depuis la dernière mise en ligne sont envoyés. Rien n'est effacé sur le
# serveur, le reste du site n'est pas touché.
#   bash outils/deployer.sh <domaine> [template-1] [--oui] [--tout] [--a-blanc] [--sous-dossier design2]
#     ex. bash outils/deployer.sh rap-energies.fr --oui          → https://rap-energies.fr/
# --oui     : ne pose pas de question.
# --tout    : envoie tous les fichiers, même inchangés (premier envoi, ou doute sur l'état du serveur).
# --a-blanc : construit et liste ce qui serait envoyé, sans rien envoyer (ne demande pas les accès).
# Accès : trois variables, données par l'opération hosting_files_generate-upload-url de l'outil Hostinger (utilisateur
# u853507957, domaine du site) ; elles valent quelques heures et ne s'écrivent dans aucun fichier du dépôt :
#   HOSTINGER_ENVOI_URL   (champ url, se termine par /public_html)
#   HOSTINGER_ENVOI_CLE   (champ auth_key)
#   HOSTINGER_ENVOI_CLE2  (champ rest_auth_key)
# Les empreintes des fichiers en ligne sont tenues dans outils/en-ligne/<domaine>[-<sous-dossier>].sha1 (suivi par
# git) : c'est ce fichier qui dit ce qui a changé. Il n'est réécrit qu'après un envoi complet et réussi.
# Limites : un fichier retiré du site n'est pas supprimé du serveur (le script le signale, à supprimer dans hPanel) ;
# le serveur ne garde plus de sauvegarde avant envoi (l'état précédent est dans git).
set -euo pipefail
DOMAINE="${1:?domaine manquant, ex. rap-energies.fr}"
shift
TEMPLATE="template-1"; OUI=""; SOUS=""; TOUT=""; BLANC=""
while [ $# -gt 0 ]; do
  case "$1" in
    template-[0-9]) TEMPLATE="$1";;
    --oui) OUI="--oui";;
    --tout) TOUT="--tout";;
    --a-blanc) BLANC="--a-blanc";;
    --sous-dossier) SOUS="${2:?nom du sous-dossier manquant}"; shift;;
    *) echo "option inconnue : $1"; exit 1;;
  esac
  shift
done
[ -f "src/$TEMPLATE/page.mjs" ] || { echo "template inconnu ou archivé : $TEMPLATE"; exit 1; }
if [ -n "$SOUS" ] && ! [[ "$SOUS" =~ ^[a-z0-9-]+$ ]]; then echo "sous-dossier invalide : $SOUS (lettres minuscules, chiffres, tirets)"; exit 1; fi

ICI="$(cd "$(dirname "$0")/.." && pwd)"
ETIQUETTE="$DOMAINE${SOUS:+-$SOUS}"
SRC="$ICI/dist/$TEMPLATE"
URL="https://$DOMAINE/${SOUS:+$SOUS/}"
ETAT="$ICI/outils/en-ligne/$ETIQUETTE.sha1"
NOUVEL_ETAT="$(mktemp)"; A_ENVOYER="$(mktemp)"
trap 'rm -f "$NOUVEL_ETAT" "$A_ENVOYER"' EXIT

echo "0/3 construction production ($TEMPLATE pour $URL)"
(cd "$ICI" && node outils/images.mjs >/dev/null && node outils/build.mjs --prod --domaine "$DOMAINE" ${SOUS:+--chemin "$SOUS"} "$TEMPLATE")
[ -f "$SRC/index.html" ] && [ -f "$SRC/.htaccess" ] && [ -f "$SRC/envoyer.php" ] && [ -f "$SRC/merci.html" ] && [ -d "$SRC/images" ] || { echo "dist/$TEMPLATE incomplet"; exit 1; }
if grep -q "À CONFIRMER\|À COMPLÉTER\|À VÉRIFIER" "$SRC/index.html" "$SRC/mentions-legales.html" "$SRC/confidentialite.html"; then
  echo "ATTENTION : des crochets [À CONFIRMER] / [À COMPLÉTER] sont encore visibles dans les pages."
fi
if [ -f "$SRC/config.php" ]; then
  echo "ATTENTION : config.php est présent, les demandes du formulaire iront à l'adresse d'essai, pas au client."
fi

echo "1/3 comparaison avec la dernière mise en ligne"
(cd "$SRC" && find . -type f | sed 's|^\./||' | LC_ALL=C sort | while IFS= read -r f; do printf '%s  %s\n' "$(sha1sum < "$f" | cut -d' ' -f1)" "$f"; done) > "$NOUVEL_ETAT"
if [ -n "$TOUT" ] || [ ! -f "$ETAT" ]; then
  [ -f "$ETAT" ] || echo "pas d'état connu pour $ETIQUETTE : tous les fichiers sont envoyés"
  cut -c43- "$NOUVEL_ETAT" > "$A_ENVOYER"
else
  # Lignes absentes de l'ancien état : fichiers nouveaux ou modifiés.
  grep -v -x -F -f "$ETAT" "$NOUVEL_ETAT" | cut -c43- > "$A_ENVOYER" || true
  cut -c43- "$ETAT" | grep -v -x -F -f <(cut -c43- "$NOUVEL_ETAT") | sed 's|^|ATTENTION, encore sur le serveur mais plus dans le site (à supprimer dans hPanel) : |' || true
fi
# Les pages partent en dernier : elles ne doivent pas désigner un fichier qui n'est pas encore arrivé.
{ grep -v '\.html$' "$A_ENVOYER" || true; grep '\.html$' "$A_ENVOYER" || true; } > "$A_ENVOYER.ordre" && mv "$A_ENVOYER.ordre" "$A_ENVOYER"
N="$(grep -c . "$A_ENVOYER" || true)"
if [ "$N" = "0" ]; then echo "rien à envoyer : le site en ligne est à jour"; exit 0; fi
echo "$N fichier(s) à envoyer :"; sed 's|^|  |' "$A_ENVOYER"
if [ -n "$BLANC" ]; then echo "essai à blanc : rien n'est envoyé"; exit 0; fi

: "${HOSTINGER_ENVOI_URL:?HOSTINGER_ENVOI_URL manquante, voir le haut de ce script}"
: "${HOSTINGER_ENVOI_CLE:?HOSTINGER_ENVOI_CLE manquante (champ auth_key)}"
: "${HOSTINGER_ENVOI_CLE2:?HOSTINGER_ENVOI_CLE2 manquante (champ rest_auth_key)}"
case "$HOSTINGER_ENVOI_URL" in */public_html) ;; *) echo "HOSTINGER_ENVOI_URL doit se terminer par /public_html"; exit 1;; esac
if [ "$OUI" != "--oui" ]; then echo "Publier ces $N fichier(s) sur $URL ? [o/N]"; read -r rep; [ "$rep" = "o" ] || exit 1; fi

echo "2/3 envoi"
BASE="$HOSTINGER_ENVOI_URL${SOUS:+/$SOUS}"
ENTETES=(-H "X-Auth: $HOSTINGER_ENVOI_CLE" -H "X-Auth-Rest: $HOSTINGER_ENVOI_CLE2" -H "Tus-Resumable: 1.0.0")
while IFS= read -r f; do
  taille="$(wc -c < "$SRC/$f" | tr -d ' ')"
  code="$(curl -sS -o /dev/null -w '%{http_code}' -X POST "$BASE/$f?override=true" "${ENTETES[@]}" -H "Upload-Length: $taille" -H "Upload-Offset: 0")"
  [ "$code" = "201" ] || { echo "échec à l'ouverture de $f (réponse $code) : envoi arrêté, état non enregistré"; exit 1; }
  if [ "$taille" != "0" ]; then
    recu="$(curl -sS -D - -o /dev/null -X PATCH "$BASE/$f?override=true" "${ENTETES[@]}" -H "Content-Type: application/offset+octet-stream" -H "Upload-Offset: 0" --data-binary "@$SRC/$f" | tr -d '\r' | awk 'tolower($1)=="upload-offset:"{print $2}')"
    [ "$recu" = "$taille" ] || { echo "échec à l'envoi de $f ($recu octets reçus sur $taille) : envoi arrêté, état non enregistré"; exit 1; }
  fi
  echo "  $f ($taille octets)"
done < "$A_ENVOYER"
mkdir -p "$(dirname "$ETAT")"
cp "$NOUVEL_ETAT" "$ETAT"
echo "état enregistré dans outils/en-ligne/$ETIQUETTE.sha1 (à commiter)"

echo "3/3 contrôles"
PAGES=("$URL" "${URL}mentions-legales.html" "${URL}confidentialite.html" "${URL}merci.html" "${URL}nimporte-quoi")
[ -z "$SOUS" ] && PAGES+=("${URL}sitemap.xml" "${URL}robots.txt")
for u in "${PAGES[@]}"; do
  printf '%s → %s\n' "$u" "$(curl -s -o /dev/null -w '%{http_code}' "$u")"
done
echo "Attendu : 200 partout, 404 pour nimporte-quoi."
echo "Puis : essai du formulaire depuis le site, console du navigateur sans erreur, lien tel: sur mobile (voir MISE-EN-LIGNE.md)."
