TF_DIR := terraform/envs/dev
ANSIBLE_DIR := ansible
export KUBECONFIG := $(CURDIR)/kubeconfig

.PHONY: help infra cluster up argocd-password argocd-ui grafana-ui destroy lint test

help:            ## Show targets
	@grep -E '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | awk -F':.*?## ' '{printf "  %-18s %s\n", $$1, $$2}'

infra:           ## Terraform: VPC, SGs, EC2 nodes, render Ansible inventory
	cd $(TF_DIR) && terraform init && terraform apply

cluster:         ## Ansible: harden Linux, install kubeadm cluster, bootstrap Argo CD
	cd $(ANSIBLE_DIR) && ansible-galaxy collection install -r requirements.yml && \
	  ansible-playbook playbooks/site.yml

up: infra cluster ## Everything, end to end

argocd-password: ## Print the initial Argo CD admin password
	@kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo

argocd-ui:       ## Port-forward Argo CD to https://localhost:8080
	kubectl -n argocd port-forward svc/argocd-server 8080:443

grafana-ui:      ## Port-forward Grafana to http://localhost:3000
	kubectl -n monitoring port-forward svc/kube-prometheus-stack-grafana 3000:80

destroy:         ## Tear everything down (stop paying for EC2)
	cd $(TF_DIR) && terraform destroy

lint:            ## Run the same checks as CI
	terraform fmt -check -recursive terraform
	cd $(ANSIBLE_DIR) && ansible-lint playbooks/
	helm lint helm/demo-app

test:            ## Run app unit tests
	cd app && pip install -q -r requirements-dev.txt && pytest -q src
