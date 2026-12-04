#!/usr/bin/env bash
# Installe et lance demarche.numerique.gouv.fr avec la démarche « Intégration EAE ».
# À exécuter dans Ubuntu 24.04 (WSL sous Windows), pas dans PowerShell :
#   bash installer-demarche-eae.sh
# Le script peut être relancé : les étapes déjà faites sont sautées, et une
# étape interrompue est reprise. Sans réseau, il relance ce qui est installé.
set -euo pipefail

# les messages accentués du script ont besoin d'un terminal en UTF-8
[ "$(locale charmap 2>/dev/null)" = UTF-8 ] || export LC_ALL=C.UTF-8
# pas d'avertissement Skylight à chaque commande bin/rails
export SKYLIGHT_DISABLE_DEV_WARNING=true

DEPOT="https://github.com/wakadu13/demarche.numerique.gouv.fr.git"
BRANCHE="main"
DOSSIER="$HOME/demarche.numerique.gouv.fr"
PDF="$HOME/.serveur-pdf-demarche"

# libvips 8.13 et PostgreSQL 15 au moins sont nécessaires : Ubuntu 22.04 ne les fournit pas.
[ -r /etc/os-release ] && . /etc/os-release
if [ "${ID:-}" != ubuntu ] || dpkg --compare-versions "${VERSION_ID:-0}" lt 24.04; then
  echo "Ce script demande Ubuntu 24.04 ou plus récent ; ici : ${PRETTY_NAME:-système inconnu}." >&2
  echo "L'application a besoin de libvips 8.13 et de PostgreSQL 15 au moins, qu'Ubuntu 22.04 ne fournit pas." >&2
  echo "Dans PowerShell : wsl --install -d Ubuntu-24.04 , puis relancer ce script dans cette distribution." >&2
  exit 1
fi

occupe() { (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null; }
if occupe 3000; then
  echo "L'application tourne déjà : http://localhost:3000/commencer/integration-eae" >&2
  echo "Pour la relancer, arrêtez-la d'abord : Ctrl+C dans sa fenêtre ou, dans PowerShell, wsl --shutdown." >&2
  exit 1
fi
if occupe 5000; then
  echo "Le port 5000, celui du serveur PDF local, est déjà pris (lancement précédent mal arrêté ?)." >&2
  echo "Dans PowerShell : wsl --shutdown , puis relancer ce script." >&2
  exit 1
fi

echo "== 1/9 Paquets système (mot de passe Ubuntu demandé) =="
paquets=(git curl zip unzip build-essential pkg-config
  libssl-dev libyaml-dev zlib1g-dev libffi-dev libreadline-dev libgmp-dev
  libicu-dev libpq-dev libvips-dev
  python3-venv libpango-1.0-0 libpangoft2-1.0-0
  postgresql postgresql-contrib postgresql-postgis redis-server)
# apt n'est lancé que s'il manque un paquet : sans réseau, il arrêterait le
# script pour la simple mise à jour d'un paquet déjà installé
installes=$(dpkg-query -W -f '${db:Status-Abbrev}\n' "${paquets[@]}" 2>/dev/null | grep -c '^ii' || true)
if [ "$installes" -ne "${#paquets[@]}" ]; then
  sudo apt-get update
  sudo apt-get install -y "${paquets[@]}"
fi

echo "== 2/9 PostgreSQL et Redis =="
sudo service postgresql start
sudo service redis-server start
for compte in tps_development tps_test; do
  sudo -u postgres psql -tAc "SELECT 1 FROM pg_roles WHERE rolname='$compte'" | grep -q 1 ||
    sudo -u postgres psql -c "CREATE ROLE $compte LOGIN SUPERUSER PASSWORD '$compte'"
done
# Lue ici, tant que sudo se souvient du mot de passe (il l'oublie au bout de
# 15 minutes, moins que la compilation de Ruby). Si elle échoue, le script
# s'arrête au lieu de recréer une base qui existe.
bases=$(sudo -u postgres psql -lqt | cut -d '|' -f 1)

echo "== 3/9 Code source =="
if [ ! -d "$DOSSIER/.git" ]; then
  git clone --branch "$BRANCHE" "$DEPOT" "$DOSSIER"
fi
cd "$DOSSIER"
# suit la branche du dépôt même si son historique a été réécrit ; sans
# réseau, on continue avec le code déjà téléchargé
if ! git fetch origin "$BRANCHE"; then
  echo "Mise à jour du code impossible (pas de réseau ?) : on continue avec la version déjà téléchargée." >&2
elif ! git checkout -B "$BRANCHE" FETCH_HEAD; then
  echo "Des fichiers de $DOSSIER ont été modifiés sur ce poste : la mise à jour les écraserait, elle est abandonnée." >&2
  echo "Pour abandonner ces modifications : git -C \"$DOSSIER\" checkout -f -B \"$BRANCHE\" FETCH_HEAD , puis relancer ce script." >&2
  exit 1
fi

echo "== 4/9 Ruby $(cat .ruby-version) (compilation : 10 à 20 minutes la première fois) =="
export PATH="$HOME/.rbenv/bin:$PATH"
if ! command -v rbenv >/dev/null; then
  if [ -n "$(ls -A "$HOME/.rbenv" 2>/dev/null)" ]; then
    echo "Le dossier $HOME/.rbenv existe mais rbenv n'y est pas (téléchargement interrompu ?)." >&2
    echo "Renommez-le (mv ~/.rbenv ~/.rbenv.ancien) puis relancez ce script." >&2
    exit 1
  fi
  git clone https://github.com/rbenv/rbenv.git "$HOME/.rbenv"
fi
[ -d "$HOME/.rbenv/plugins/ruby-build/.git" ] ||
  git clone https://github.com/rbenv/ruby-build.git "$HOME/.rbenv/plugins/ruby-build"
grep -qs 'rbenv init' "$HOME/.bashrc" ||
  echo 'export PATH="$HOME/.rbenv/bin:$PATH"; eval "$(rbenv init - bash)"' >> "$HOME/.bashrc"
eval "$(rbenv init - bash)"
# la recette de cette version de Ruby n'est téléchargée que si elle manque
[ -f "$HOME/.rbenv/plugins/ruby-build/share/ruby-build/$(cat .ruby-version)" ] ||
  git -C "$HOME/.rbenv/plugins/ruby-build" pull --quiet
rbenv install --skip-existing "$(cat .ruby-version)"
ruby -v

echo "== 5/9 Bun =="
if [ ! -x "$HOME/.bun/bin/bun" ]; then
  curl -fsSL https://bun.sh/install | bash
fi
export PATH="$HOME/.bun/bin:$PATH"

echo "== 6/9 Configuration et dépendances de l'application =="
if [ ! -f .env ]; then
  cp config/env.example .env
  sed -i "s/^AR_ENCRYPTION_PRIMARY_KEY=.*/AR_ENCRYPTION_PRIMARY_KEY=\"$(openssl rand -hex 16)\"/" .env
  sed -i "s/^AR_ENCRYPTION_KEY_DERIVATION_SALT=.*/AR_ENCRYPTION_KEY_DERIVATION_SALT=\"$(openssl rand -hex 16)\"/" .env
fi
bundle install
# Le DSFR, système de design de l'État, ne s'installe qu'une fois ses conditions
# d'utilisation acceptées. La réponse est gardée dans .env, propre à ce poste.
if [ ! -f .dsfr.yml ] && ! grep -qsE '^[[:space:]]*DSFR_ACCEPT_LICENSE[[:space:]]*=[[:space:]]*"?1"?[[:space:]]*$' .env; then
  echo
  echo "Le DSFR (système de design de l'État) ne s'installe que si vous acceptez ses conditions d'utilisation :"
  echo "  https://github.com/GouvernementFR/dsfr/blob/main/doc/legal/cgu.md"
  echo "Elles le réservent aux services de l'État sur un domaine .gouv.fr ; les opérateurs de l'État"
  echo "passent par une procédure d'approbation, et les tiers l'utilisent sous leur responsabilité."
  reponse=""
  read -r -p "Si vous les avez lues et que votre service est fondé à utiliser le DSFR, tapez oui : " reponse || true
  if [ "$reponse" != oui ]; then
    echo "Installation arrêtée : sans le DSFR, l'application ne peut pas s'afficher." >&2
    exit 1
  fi
  if grep -qE '^#[[:space:]]*DSFR_ACCEPT_LICENSE=' .env; then
    sed -i 's/^#[[:space:]]*DSFR_ACCEPT_LICENSE=.*/DSFR_ACCEPT_LICENSE="1"/' .env
  else
    echo 'DSFR_ACCEPT_LICENSE="1"' >> .env
  fi
fi
# un .dsfr.yml est le moyen du DSFR lui-même : son contrôle signale une
# nouvelle version des conditions au lieu d'être court-circuité
if [ -f .dsfr.yml ]; then
  bun install
else
  DSFR_ACCEPT_LICENSE=1 bun install
fi

echo "== 7/9 Serveur PDF local (attestation de dépôt) =="
# L'application fait fabriquer ses PDF par un serveur à part. Sans lui,
# l'accusé de dépôt ne part pas et l'attestation ne se télécharge pas.
mkdir -p "$PDF"
# pip arrive en dernier dans un environnement Python : sans lui, sa création
# a été interrompue et elle est reprise
[ -x "$PDF/venv/bin/pip" ] || python3 -m venv --clear "$PDF/venv"
"$PDF/venv/bin/python" -c "import weasyprint" 2>/dev/null ||
  "$PDF/venv/bin/python" -m pip install --quiet "weasyprint>=62"
# s'arrête ici, avec le message de WeasyPrint, s'il lui manque une bibliothèque
"$PDF/venv/bin/python" -c "import weasyprint"
cat > "$PDF/serveur-pdf-local.py" <<'PYTHON'
"""Serveur PDF minimal pour une installation de test.

Rend en PDF, avec WeasyPrint, le HTML que l'application lui envoie
(attestation de dépôt, attestations de décision). Il écoute sur
127.0.0.1:5000/pdf, l'adresse WEASYPRINT_URL de config/env.example.
En production, utiliser le serveur officiel indiqué dans ce fichier.
"""

import json
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from weasyprint import HTML


class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        if self.path != "/pdf":
            self.send_error(404)
            return

        payload = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        variant = payload.get("upstream_context", {}).get("pdf_variant")
        pdf = HTML(string=payload["html"]).write_pdf(pdf_variant=variant)

        self.send_response(200)
        self.send_header("Content-Type", "application/pdf")
        self.send_header("Content-Length", str(len(pdf)))
        self.end_headers()
        self.wfile.write(pdf)

    def log_message(self, *_):
        pass


if __name__ == "__main__":
    ThreadingHTTPServer(("127.0.0.1", 5000), Handler).serve_forever()
PYTHON

echo "== 8/9 Base de données =="
mkdir -p tmp
# Le témoin fait reprendre depuis le début une préparation interrompue.
if [ -f tmp/base-en-preparation ] || ! grep -qw tps_development <<<"$bases"; then
  touch tmp/base-en-preparation
  # une base neuve : le témoin de la démarche publiée dans l'ancienne ne vaut plus
  rm -f tmp/modele-eae-publie.txt
  bin/rails db:create db:schema:load
  bin/rails db:seed
  rm tmp/base-en-preparation
fi

bin/rails runner '
# une mise à jour du code peut apporter des migrations : sans elles, toutes les pages sont en erreur
ActiveRecord::Tasks::DatabaseTasks.migrate
adresse = "integration-eae"
modele = ProcedureTemplates::EaeIntegration
actuelle = Procedure.find_with_path(adresse).first
# à jour si la démarche publiée a été construite avec cette version du modèle
sources = Dir["app/lib/procedure_templates/eae_integration{.rb,/**/*.rb}"].sort
empreinte = Digest::SHA256.hexdigest(sources.map { File.read(it) }.join)
temoin = "tmp/modele-eae-publie.txt"
# date limite dépassée : la démarche est reconstruite ; date limite retirée par un administrateur : elle est gardée
echue = actuelle&.auto_archive_on && !actuelle.auto_archive_on.future?
a_jour = actuelle&.publiee? && !echue && File.exist?(temoin) && File.read(temoin) == "#{actuelle.id} #{empreinte}"
if a_jour
  procedure = actuelle
  puts "Démarche EAE déjà présente et à jour."
else
  admin = Administrateur.joins(:user).find_by!(users: { email: "admin@exemple.fr" })
  date_limite = Date.current.next_occurring(:wednesday) + 8.weeks
  procedure = modele.create!(administrateur: admin, lien_dpo: "dpd@exemple.fr", deadline: date_limite)
  procedure.update!(service: Service.first, zones: [Zone.first], lien_site_web: "https://www.exemple.fr")
  procedure.publish_or_reopen!(admin, adresse)
  instructeurs = Instructeur.joins(:user).where(users: { email: ["admin@exemple.fr", "instructeur@exemple.fr"] })
  procedure.groupe_instructeurs.each { |equipe| instructeurs.each { equipe.add(it) } }
  File.write(temoin, "#{procedure.id} #{empreinte}")
  puts "Démarche EAE #{actuelle ? "mise à jour (la version précédente et ses dossiers de test restent consultables par les instructeurs)" : "créée"} et publiée."
  puts "Date limite de dépôt : #{I18n.l(date_limite)}."
end
lien = modele::PrefillLink.url(procedure, recruitment: "Externe", entrance_exam: "Concours sur titres – master", corps: "Base (BASE)")
File.write("tmp/lien-prerempli-eae.txt", lien)
'

echo "== 9/9 Lancement =="
"$PDF/venv/bin/python" "$PDF/serveur-pdf-local.py" &
serveur_pdf=$!
trap 'kill "$serveur_pdf" 2>/dev/null || true' EXIT
until occupe 5000; do
  if ! kill -0 "$serveur_pdf" 2>/dev/null; then
    echo "Le serveur PDF local n'a pas démarré (message ci-dessus) : sans lui, l'accusé de dépôt ne part pas." >&2
    exit 1
  fi
  sleep 1
done
# le port répond, mais est-ce bien ce serveur ? Si un autre programme l'a pris
# entre-temps, le nôtre s'arrête dans la seconde
sleep 1
if ! kill -0 "$serveur_pdf" 2>/dev/null; then
  echo "Le port 5000 est pris par un autre programme : le serveur PDF local n'a pas pu démarrer." >&2
  exit 1
fi
echo
echo "  Formulaire : http://localhost:3000/commencer/integration-eae"
echo "  Lien prérempli (exemple) : $(cat tmp/lien-prerempli-eae.txt)"
echo "  Comptes    : usager@exemple.fr / instructeur@exemple.fr / admin@exemple.fr"
echo "  Mot de passe : this is a very complicated password !"
echo "  Courriels  : http://localhost:3000/letter_opener (boîte locale, rien n'est réellement envoyé)"
echo "  Journal    : $DOSSIER/log/development.log (rien ne défile dans cette fenêtre)"
echo "  Le premier affichage prend une à deux minutes. Ctrl+C pour arrêter."
echo
# rien n'écoute sur le port 3000 (vérifié en tête) : un tmp/pids/server.pid laissé par un arrêt brutal est périmé
rm -f tmp/pids/server.pid
# le journal des requêtes va dans log/development.log, pas dans cette fenêtre
bin/rails server -p 3000 -b 0.0.0.0 --no-log-to-stdout
