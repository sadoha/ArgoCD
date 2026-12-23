# Deploy option3

Deploys the environments 100 and 200 in one of three variants: full environment, applications only, or infrastructure only.

**When to use:** you want an example of a directory layout for products and environments (a draft that needs tuning), or you test and learn with different environment setups.

## Inputs and prerequisites

| Variable | Description | Required |
| --- | --- | --- |
| KUBE_CONTEXT | kubectl context of the cluster with Argo CD | Yes |
| KIND | `list-apps` for applications only, or `list-infra-apps` for infrastructure only | Steps 3 and 4, and the rollback |

- [ ] Argo CD is installed ([install/README.md](../install/README.md))
- [ ] You run the commands from the repository root

## Steps

1. **Preview the full environment (databases and applications).**

   ```bash
   kubectl diff --context "${KUBE_CONTEXT:?}" -f ./option3/argocd/applicationsets/appset-generator-git-all-environments.yaml
   ```

   Exit code 1 means differences were found, not an error.

2. **Deploy the full environment.**

   ```bash
   kubectl apply --context "${KUBE_CONTEXT:?}" -f ./option3/argocd/applicationsets/appset-generator-git-all-environments.yaml
   ```

3. **Alternative to steps 1 and 2: preview the project and the ApplicationSets of one kind.**

   ```bash
   kubectl diff --context "${KUBE_CONTEXT:?}" -f ./option3/argocd/projects/project.yaml
   for ENV in 100 200; do
     kubectl diff --context "${KUBE_CONTEXT:?}" -f "./option3/argocd/environments/${ENV}/applicationsets/appset-generator-git-${KIND:?}.yaml"
   done
   ```

4. **Deploy the project and the ApplicationSets of that kind.**

   ```bash
   kubectl apply --context "${KUBE_CONTEXT:?}" -f ./option3/argocd/projects/project.yaml
   for ENV in 100 200; do
     kubectl apply --context "${KUBE_CONTEXT:?}" -f "./option3/argocd/environments/${ENV}/applicationsets/appset-generator-git-${KIND:?}.yaml"
   done
   ```

## Verification

```bash
./argocd-html-report.sh --mode kubectl --namespace argocd --context "${KUBE_CONTEXT:?}"
```

- The report lists the Applications of the deployed variant.
- Every Application is `Synced` and `Healthy`.

## Rollback

Full environment (steps 1 and 2):

```bash
kubectl delete --context "${KUBE_CONTEXT:?}" -f ./option3/argocd/applicationsets/appset-generator-git-all-environments.yaml
```

One kind (steps 3 and 4):

```bash
for ENV in 100 200; do
  kubectl delete --context "${KUBE_CONTEXT:?}" -f "./option3/argocd/environments/${ENV}/applicationsets/appset-generator-git-${KIND:?}.yaml"
done
kubectl delete --context "${KUBE_CONTEXT:?}" -f ./option3/argocd/projects/project.yaml
```
