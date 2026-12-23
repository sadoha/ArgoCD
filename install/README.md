# Install Argo CD

Installs Argo CD into the `argocd` namespace, logs in with the CLI, and optionally registers an external cluster.

**When to use:** the cluster has no Argo CD yet and you want to run the option1 to option6 examples.

## Inputs and prerequisites

| Variable | Description | Required |
| --- | --- | --- |
| KUBE_CONTEXT | kubectl context of the target cluster, for example `docker-desktop` | Yes |
| ARGOCD_VERSION | Argo CD release tag of the install manifest, the same version as the CLI | Yes |
| ARGOCD_SERVER | API server address for login, for example `127.0.0.1:8080` | Yes |
| CLUSTER_CONTEXT | kubectl context of an external cluster to register (step 11) | No |

- [ ] kubectl and a kubeconfig file (default `~/.kube/config`)
- [ ] Homebrew, or a manual download of the Argo CD CLI (step 4)

## Steps

1. **Create the namespace.**

   ```bash
   kubectl create namespace argocd --context "${KUBE_CONTEXT:?}"
   ```

   Argo CD services and Application resources live in this namespace.

2. **Preview the install.**

   ```bash
   kubectl diff --context "${KUBE_CONTEXT:?}" --namespace argocd -f "https://raw.githubusercontent.com/argoproj/argo-cd/${ARGOCD_VERSION:?}/manifests/install.yaml"
   ```

   The diff lists the new resources. Exit code 1 means differences were found, not an error.

3. **Install Argo CD.**

   ```bash
   kubectl apply --context "${KUBE_CONTEXT:?}" --namespace argocd -f "https://raw.githubusercontent.com/argoproj/argo-cd/${ARGOCD_VERSION:?}/manifests/install.yaml"
   ```

   The manifest has `ClusterRoleBinding` resources that reference the `argocd` namespace. For another namespace, change the namespace reference first.

4. **Install the Argo CD CLI.** Download it from the [releases page](https://github.com/argoproj/argo-cd/releases/latest), or on macOS, Linux and WSL use Homebrew.

   ```bash
   brew install argocd
   ```

5. **Open access to the API server with port forwarding.** The API server has no external IP by default.

   ```bash
   kubectl port-forward svc/argocd-server --context "${KUBE_CONTEXT:?}" --namespace argocd 8080:443
   ```

   The API server is at `https://localhost:8080`. The command keeps running, so use another terminal for the next steps.

6. **Alternative to step 5: expose the API server with a load balancer.**

   ```bash
   kubectl patch svc argocd-server --context "${KUBE_CONTEXT:?}" --namespace argocd -p '{"spec": {"type": "LoadBalancer"}}'
   ```

7. **Read the initial password of the `admin` account.**

   ```bash
   argocd admin initial-password -n argocd
   ```

   The password is generated and stored in clear text in the `password` field of the `argocd-initial-admin-secret` secret.

8. **Log in with the CLI.** Use the user `admin` and the password from step 7.

   ```bash
   argocd login "${ARGOCD_SERVER:?}"
   ```

9. **Change the password.**

   ```bash
   argocd account update-password
   ```

10. **Delete the initial admin secret.**

    ```bash
    kubectl delete secret argocd-initial-admin-secret --context "${KUBE_CONTEXT:?}" --namespace argocd
    ```

    The secret only stores the first password. Argo CD creates it again if a new admin password must be generated.

11. **Register an external cluster (optional).** Skip it when you deploy to the cluster that runs Argo CD; use `https://kubernetes.default.svc` as the destination server.

    ```bash
    kubectl config get-contexts -o name
    argocd cluster add "${CLUSTER_CONTEXT:?}"
    ```

    You can limit `argocd-manager-role` to `create`, `update`, `patch` and `delete` on chosen namespaces, groups and kinds. Cluster-wide `get`, `list` and `watch` are still required.

> [!WARNING]
> Step 11 creates the `argocd-manager` ServiceAccount in `kube-system` and binds it to an admin-level ClusterRole. Argo CD uses its token for deploy and monitoring.

## Verification

```bash
kubectl get pods --context "${KUBE_CONTEXT:?}" --namespace argocd
argocd app list
```

- All Argo CD pods are `Running` and ready.
- `argocd app list` returns without a login error.

## Rollback

```bash
kubectl delete --context "${KUBE_CONTEXT:?}" --namespace argocd -f "https://raw.githubusercontent.com/argoproj/argo-cd/${ARGOCD_VERSION:?}/manifests/install.yaml"
kubectl delete namespace argocd --context "${KUBE_CONTEXT:?}"
```

> [!CAUTION]
> This removes Argo CD and all its Application resources. Remove the deployed Applications first, with the rollback of the option you used.
