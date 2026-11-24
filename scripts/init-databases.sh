#!/usr/bin/env bash
# Cria ngo_db (a donation_db já é criada pelo Terraform) e aplica os init.sql dos serviços.
# Roda DENTRO do cluster (o RDS é privado) com um pod efêmero de postgres:16.
# Uso: scripts/init-databases.sh [primary|dr]   (kubectl já apontando para o cluster)
set -euo pipefail

TARGET="${1:-primary}"
TF_DIR="$(cd "$(dirname "$0")/../terraform" && pwd)"
SECRET_ARN="$(terraform -chdir="$TF_DIR" output -json data | jq -r .rds_secret_arn)"
REGION="$(terraform -chdir="$TF_DIR" output -json "$([ "$TARGET" = dr ] && echo dr || echo primary)" | jq -r .region)"
SECRET="$(aws secretsmanager get-secret-value --region "$REGION" --secret-id "$SECRET_ARN" --query SecretString --output text)"
HOST="$(jq -r .host <<<"$SECRET")"; USER="$(jq -r .username <<<"$SECRET")"; PASS="$(jq -r .password <<<"$SECRET")"

read -r -d '' SQL <<'SQL' || true
SELECT 'CREATE DATABASE ngo_db' WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname='ngo_db')\gexec
\c ngo_db
CREATE TABLE IF NOT EXISTS ngos (
  id SERIAL PRIMARY KEY, name VARCHAR(150) NOT NULL, email VARCHAR(100) UNIQUE NOT NULL,
  cause VARCHAR(100) NOT NULL, city VARCHAR(100) NOT NULL,
  created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP);
INSERT INTO ngos (name,email,cause,city) VALUES
 ('Anjos de Patas','contato@anjosdepatas.org','Proteção Animal','Osasco'),
 ('Educa Mais','info@educamais.org','Educação','São Paulo') ON CONFLICT (email) DO NOTHING;
\c donation_db
CREATE TABLE IF NOT EXISTS donations (
  id SERIAL PRIMARY KEY, ngo_id INT NOT NULL, amount NUMERIC(10,2) NOT NULL,
  donor_name VARCHAR(100) NOT NULL, status VARCHAR(20) NOT NULL,
  created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP);
SQL

kubectl run db-init --rm -i --restart=Never --image=postgres:16-alpine \
  --env="PGPASSWORD=$PASS" --env="PGSSLMODE=require" -- \
  psql -h "$HOST" -U "$USER" -d donation_db -v ON_ERROR_STOP=1 <<<"$SQL"
