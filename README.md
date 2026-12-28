# workerd-stack

Crossplane configuration for self-hosted Cloudflare [`workerd`](https://github.com/cloudflare/workerd) clusters on Kubernetes, with S3 bucket-backed clustering for Workers and Durable Objects.

**Without WorkerdStack:** you assemble a Deployment, HTTP and headless Services, cluster key, bucket credentials, probes, and graceful-handoff settings by hand, then keep them aligned with workerd releases.

**With WorkerdStack:** apply one XR. The stack deploys `docker.io/cloudflare/workerd` (or a custom image that extends it) so each replica is a cluster member that coordinates through a bucket you own. This is the successor to [celld-stack](https://github.com/hops-ops/celld-stack).

`psql-stack` splits platform (`PSQLStack`) from per-app serving (`PSQLCluster`) because CloudNativePG needs an operator. workerd has no operator: each XR is one cluster serving one Wrangler project, matching `CelldStack`.

## The Journey

### Stage 1: Getting Started

```yaml
apiVersion: hops.ops.com.ai/v1alpha1
kind: WorkerdStack
metadata:
  name: workerd
  namespace: default
spec:
  clusterName: my-cluster
```

This creates a namespace named after the XR (`workerd` in the example above), a placeholder Worker, and a ClusterIP Service on port 8787. Mount your project with `spec.bundle.files` or `spec.bundle.configMap`, or set `spec.image` to an image built `FROM docker.io/cloudflare/workerd` with the project copied to `/app`.

### Stage 2: S3-backed clustering

```yaml
spec:
  clusterName: production-cluster
  replicaCount: 3
  aws:
    enabled: true
    region: us-east-2
    bucketName: hops-workerd-production
```

The stack creates the bucket, an EKS Pod Identity for the workerd ServiceAccount (`s3:ListBucket`, `s3:GetObject`, `s3:PutObject`, `s3:DeleteObject`, multipart), a generated `WORKERD_CLUSTER_KEY` Secret, a headless Service for pod-to-pod cluster traffic, and a Deployment that follows Cloudflare's Kubernetes sample:

- `--experimental --cluster-addr=$(POD_IP):7000 --cluster-advertise=$(POD_IP):7000 --data-dir=/data`
- `WORKERD_CLUSTER_BUCKET=s3://…`
- readiness `GET /ready` on port 7000
- `maxSurge: 1`, `maxUnavailable: 0`, `minReadySeconds: 10`, 40s termination grace

Requires EKS with the Pod Identity agent. On kind/local, disable Pod Identity and reuse hops `local aws` credentials, or enable `spec.rustfs`.

### Stage 3: Existing bucket

```yaml
spec:
  clusterName: production-cluster
  cluster:
    bucket: s3://my-workerd-bucket/prod
    key:
      existingSecret: workerd-cluster
      generate: false
  credentials:
    existingSecret: workerd-aws
```

Create the cluster key yourself (`openssl rand -hex 32`). Anyone who can write the bucket can publish code every pod runs.

### Stage 4: Local RustFS

Create the RustFS credentials Secret in the Crossplane control plane, in the XR namespace (`default` for this example), before applying the stack:

```bash
kubectl -n default create secret generic workerd-rustfs-credentials \
  --from-literal=RUSTFS_ACCESS_KEY=rustfsadmin \
  --from-literal=RUSTFS_SECRET_KEY=rustfsadmin
```

```yaml
spec:
  clusterName: my-cluster
  rustfs:
    enabled: true
    credentialsSecretRef:
      name: workerd-rustfs-credentials
```

## Spec Reference

| Field | Type | Default | Description |
|-------|------|---------|-------------|
| `clusterName` | string | _required_ | Target cluster name; default for ProviderConfig names |
| `namespace` | string | XR name | Workload namespace |
| `replicaCount` | integer | `1` / `3` | Cluster members (`3` when a bucket is set) |
| `image` | object | `docker.io/cloudflare/workerd:1.20261223.1` | Runtime or app image |
| `bundle.files` / `bundle.configMap` | | placeholder Worker | Project mounted at `/app` |
| `cluster.bucket` | string | — | Existing `s3://`, `gs://`, or `az://` bucket |
| `cluster.key.existingSecret` | string | generated | Secret holding the cluster key |
| `aws.enabled` | boolean | `false` | Create S3 bucket and Pod Identity |
| `aws.bucketName` | string | `hops-workerd-<name>` | Bucket name |
| `aws.forceDestroy` | boolean | `false` | Delete a non-empty managed bucket with the XR |
| `rustfs.enabled` | boolean | `false` | In-cluster S3 for local/dev |
| `service.port` | integer | `8787` | HTTP Service port |
| `ingress` / `httpRoute` | object | disabled | Optional edge exposure |
| `env` | array | — | Extra container env / bindings |

## Status

| Field | Meaning |
|-------|---------|
| `ready` | Namespace, identity, bucket, Deployment, Services, and optional smoke Job are Ready |
| `service.url` | In-cluster HTTP URL (`http://<name>.<ns>.svc.cluster.local:8787`) |
| `cluster.bucket` / `cluster.keySecret` | Cluster store and key Secret |
| `bucket.name` / `bucket.id` | Observed S3 bucket when `aws.enabled` |
| `podIdentity.roleArn` | Observed Pod Identity role |
| `deployment.replicas` | Ready workerd replicas |

## Composed Resources

| Resource | Kind |
|---|---|
| `<name>-namespace`, `<name>-sa` | Namespace, ServiceAccount |
| `<name>-s3` | `s3.aws.m.upbound.io/Bucket` (when `aws.enabled`) |
| `<name>-workerd` | `aws.hops.ops.com.ai/PodIdentity` (when `aws.enabled`) |
| `<name>-cluster-key*` | Cluster key Secret / Job / ExternalSecret |
| `<name>-bundle` | Worker ConfigMap |
| `<name>-deployment` | workerd Deployment |
| `<name>-http`, `<name>-headless` | HTTP Service, headless cluster Service |
| `<name>-pdb`, `<name>-netpol` | PDB and cluster-port NetworkPolicy |
| `<name>-ingress`, `<name>-httproute` | Optional Ingress / HTTPRoute |
| `<name>-rustfs*` | Optional local RustFS |

## Migrating from CelldStack

| CelldStack | WorkerdStack |
|---|---|
| `ghcr.io/denoland/celld` Helm chart | `docker.io/cloudflare/workerd` Deployment |
| Fleet bucket `s3://…` | `WORKERD_CLUSTER_BUCKET=s3://bucket/prefix` |
| `celld deploy` of a Worker into the fleet bucket | Bake or mount the Wrangler project at `/app` (`no_bundle: true`) |
| Service port 8080 | Service port 8787 |
| `CELLD_WATCH` PVC | `--data-dir=/data` emptyDir; bucket is authoritative |
| RustFS / AWS / Azurite | RustFS / AWS (Azure/GCS via `cluster.bucket`) |

Mob Pit in `hops-ops/distributed` currently claims a `CelldStack` and `celld deploy`s the cells Worker. The next change is a WorkerdStack plus an app image (or ConfigMap) built from the cells Wrangler project, with the relay URL passed through `spec.env`.

## Development

```bash
make render
make validate
make test
make build
```

## License

Apache-2.0
