# Deploy option1

Deploys the Argo CD projects, then all environments with one ApplicationSet, or the Applications of one environment.

**When to use:** you want to learn how to configure base applications, override Helm chart values and set schedulers.

## Inputs and prerequisites

| Variable | Description | Required |
| --- | --- | --- |
| KUBE_CONTEXT | kubectl context of the cluster with Argo CD | Yes |
| ENV | Environment number: `100` (dev), `200` (test) or `300` (prod) | Steps 5 and 6, and the rollback |

- [ ] Argo CD is installed ([install/README.md](../install/README.md))
- [ ] You run the commands from the repository root
- [ ] The Argo CD projects are deployed first (steps 1 and 2)

## Steps

1. **Preview the projects.**

   ```bash
   kubectl diff --context "${KUBE_CONTEXT:?}" -f ./option1/projects
   ```

   The diff shows the projects `proj-100`, `proj-200` and `proj-300`. Exit code 1 means differences were found, not an error.

2. **Deploy the projects.**

   ```bash
   kubectl apply --context "${KUBE_CONTEXT:?}" -f ./option1/projects
   ```

3. **Preview all environments.**

   ```bash
   kubectl diff --context "${KUBE_CONTEXT:?}" -f ./option1/applicationsets/all-proj-appset.yaml
   ```

4. **Deploy all environments with the ApplicationSet.**

   ```bash
   kubectl apply --context "${KUBE_CONTEXT:?}" -f ./option1/applicationsets/all-proj-appset.yaml
   ```

5. **Alternative to steps 3 and 4: preview the Applications of one environment.** Repeat for `100`, `200` and `300`.

   ```bash
   kubectl diff --context "${KUBE_CONTEXT:?}" -f "./option1/applications/${ENV:?}/proj-${ENV:?}-all-apps.yaml"
   ```

6. **Deploy the Applications of one environment.**

   ```bash
   kubectl apply --context "${KUBE_CONTEXT:?}" -f "./option1/applications/${ENV:?}/proj-${ENV:?}-all-apps.yaml"
   ```

## Verification

```bash
./argocd-html-report.sh --mode kubectl --namespace argocd --context "${KUBE_CONTEXT:?}"
```

- The report lists the deployed Applications.
- Every Application is `Synced` and `Healthy`.

## Rollback

```bash
kubectl delete --context "${KUBE_CONTEXT:?}" -f "./option1/applications/${ENV:?}/proj-${ENV:?}-all-apps.yaml"
kubectl delete --context "${KUBE_CONTEXT:?}" -f ./option1/applicationsets/all-proj-appset.yaml
kubectl delete --context "${KUBE_CONTEXT:?}" -f ./option1/projects
```

> [!CAUTION]
> The Applications have the `resources-finalizer.argocd.argoproj.io` finalizer. Deleting an Application also deletes the resources it deployed.
