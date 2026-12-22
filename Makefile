TF = terraform -chdir=terraform
.PHONY: init plan apply dr-up dr-down fmt validate tag-audit rightsizing
init:      ; $(TF) init -backend-config=backend.hcl
fmt:       ; $(TF) fmt -recursive
validate:  ; $(TF) validate
plan:      ; $(TF) plan -out=tfplan
apply:     ; $(TF) apply tfplan
dr-up:     ; scripts/dr-up.sh                          # espelho em 1 comando
dr-down:   ; $(TF) apply -var enable_dr=false          # desliga o standby (economia)
tag-audit: ; scripts/finops-tag-audit.sh
rightsizing: ; scripts/rightsizing.py --prometheus-url $(or $(PROM_URL),http://127.0.0.1:9090)   # só relatório; --write altera values.yaml
