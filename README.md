# ArgoCD

Examples of Argo CD Applications, ApplicationSets and projects (option1 to option6), two Helm charts, and a script that builds an HTML status report.

## Structure

| Path | Purpose |
| --- | --- |
| [install/](install/README.md) | Runbook: install Argo CD, log in, register a cluster |
| [option1/](option1/README.md) | Base Applications, per-environment Applications, ApplicationSet and projects (100, 200, 300) |
| [option2/](option2/README.md) | ApplicationSet with Helm values kept in a separate repository |
| [option3/](option3/README.md) | Product-style layout with environments, products and infrastructure (draft) |
| option4/ | ApplicationSets for all, infrastructure and common infrastructure apps, with per-environment values |
| option5/ | Full-cluster ApplicationSet, per-environment Applications, and an `argocd-cm` patch for ordered deploys |
| option6/ | Demo cluster: common infrastructure (Vault, kube-prometheus-stack) and per-environment apps |
| helm/app/ | Generic application chart (Deployment, Service, Ingress, HPA, ServiceAccount) |
| helm/etcd/ | etcd chart (StatefulSet, snapshot and defrag CronJobs, NetworkPolicy, PDB) |
| argocd-html-report.sh | Read-only HTML status report of Argo CD Applications |

## Requirements

- [kubectl](https://kubernetes.io/docs/tasks/tools/install-kubectl/) and a [kubeconfig](https://kubernetes.io/docs/tasks/access-application-cluster/configure-access-multiple-clusters/) file (default `~/.kube/config`)
- Argo CD CLI (`argocd`)
- `bash` and `jq` for the report script
- Access to a cluster with Argo CD, or a new cluster (see the install runbook)

## Quick start

1. Set the target context and install Argo CD with [install/README.md](install/README.md).

   ```bash
   export KUBE_CONTEXT=docker-desktop
   ```

2. Preview the first option, then deploy it with [option1/README.md](option1/README.md).

   ```bash
   kubectl diff --context "${KUBE_CONTEXT:?}" -f ./option1/projects
   ```

3. Build the status report.

   ```bash
   ./argocd-html-report.sh --mode kubectl --namespace argocd --context "${KUBE_CONTEXT:?}" --open
   ```

## Rules

- Project name equals environment name: `100` is dev, `200` is test, `300` is prod.
- Preview with `kubectl diff` before every `kubectl apply`, and pass `--context` on every command.
- Do not commit reports or secrets; `.gitignore` covers `argocd-report-*.html`, `.env`, `*.pem` and `*.key`.

> [!NOTE]
> Deploy the Argo CD project before the Applications that use it.

- Applications with the `resources-finalizer.argocd.argoproj.io` finalizer (for example in option1) delete their resources when removed.

> [!CAUTION]
> Check the Application list before `kubectl delete -f`, because a delete removes the deployed workloads too.
