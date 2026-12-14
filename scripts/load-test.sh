#!/usr/bin/env bash
# Generate CPU load to watch the HPA scale out:  kubectl -n inventory-dev get hpa -w
set -euo pipefail
kubectl -n inventory-dev run load --rm -it --restart=Never --image=busybox:1.37 -- \
  /bin/sh -c 'while true; do wget -q -O- http://inventory-api/api/items >/dev/null; done'
