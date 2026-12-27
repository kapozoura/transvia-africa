#!/bin/bash
# Rejoue la migration puis les tests sur un Postgres 16 local jetable.
# Usage : sudo -u postgres ./run_tests.sh   (ou en root : le script bascule sur l'utilisateur postgres)
set -eo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"
DB=transvia_test
PSQL="psql -v ON_ERROR_STOP=1 -q -X"
su postgres -c "psql -q -X -c 'drop database if exists $DB' -c 'create database $DB'"
for f in "$DIR/00_supabase_stub.sql" "$DIR/00b_roles_stub.sql" "$DIR"/../migrations/0001_compte_unique.sql "$DIR/01_compte_unique_test.sql" "$DIR"/../migrations/0002_covoiturage.sql "$DIR/02_covoiturage_test.sql" "$DIR"/../migrations/0003_autocar.sql "$DIR/03_autocar_test.sql" "$DIR"/../migrations/0004_vtc.sql "$DIR/04_vtc_test.sql" "$DIR"/../migrations/0005_colis.sql "$DIR/05_colis_test.sql" "$DIR"/../migrations/0006_fret.sql "$DIR/06_fret_test.sql" "$DIR"/../migrations/0007_location.sql "$DIR/07_location_test.sql" "$DIR"/../migrations/0008_transports_publics.sql "$DIR/08_transports_test.sql" "$DIR/00c_storage_stub.sql" "$DIR"/../migrations/0009_documents.sql "$DIR/09_documents_test.sql" "$DIR"/../migrations/0010_expirations.sql "$DIR/10_expirations_test.sql" "$DIR"/../migrations/0011_aide.sql "$DIR/11_aide_test.sql" "$DIR"/../migrations/0012_notifications.sql "$DIR/12_notifications_test.sql" "$DIR"/../migrations/0013_securite.sql "$DIR/13_securite_test.sql" "$DIR"/../migrations/0014_billets.sql "$DIR/14_billets_test.sql" "$DIR"/../migrations/0015_vtc_flotte.sql "$DIR/15_vtc_flotte_test.sql" "$DIR"/../migrations/0016_colis_roles.sql "$DIR"/../migrations/0017_colis_domicile.sql "$DIR/16_colis_domicile_test.sql" "$DIR"/../migrations/0018_covoiturage_complet.sql "$DIR/17_covoiturage_complet_test.sql" "$DIR"/../migrations/0019_fret_roles.sql "$DIR"/../migrations/0020_fret_complet.sql "$DIR/18_fret_complet_test.sql" "$DIR"/../migrations/0021_pilotage.sql "$DIR/19_pilotage_test.sql" "$DIR"/../migrations/0022_entreprise_type.sql "$DIR"/../migrations/0023_entreprise_croissance.sql "$DIR/20_entreprise_croissance_test.sql"; do
  su postgres -c "$PSQL -d $DB -f '$f'" 2>&1 | sed "/^$/d"
done
