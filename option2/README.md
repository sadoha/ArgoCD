# Deploy option2

Deploys one ApplicationSet that reads application values from a separate repository.

**When to use:** a development team owns the application version and Helm values in the code repository, and the Argo CD configuration lives in another repository.

## Inputs and prerequisites

| Variable | Description | Required |
| --- | --- | --- |
| KUBE_CONTEXT | kubectl context of the cluster with Argo CD | Yes |
| option2/applications/values | Values per application (`app1`, `app2`) and environment (`100`, `200`, `300`); can live in the application code repository | Yes |
| option2/applicationsets/proj-appset.yaml | The ApplicationSet; keep it in the Argo CD configuration repository | Yes |

- [ ] Argo CD is installed ([install/README.md](../install/README.md))
- [ ] You run the commands from the repository root

## Steps

1. **Preview the environment.**

   ```bash
   kubectl diff --context "${KUBE_CONTEXT:?}" -f ./option2/applicationsets/proj-appset.yaml
   ```

   Exit code 1 means differences were found, not an error.

2. **Deploy the environment.**

   ```bash
   kubectl apply --context "${KUBE_CONTEXT:?}" -f ./option2/applicationsets/proj-appset.yaml
   ```

## Verification

```bash
./argocd-html-report.sh --mode kubectl --namespace argocd --context "${KUBE_CONTEXT:?}"
```

- The report lists the Applications that the ApplicationSet generated.
- Every Application is `Synced` and `Healthy`.

## Rollback

```bash
kubectl delete --context "${KUBE_CONTEXT:?}" -f ./option2/applicationsets/proj-appset.yaml
```
