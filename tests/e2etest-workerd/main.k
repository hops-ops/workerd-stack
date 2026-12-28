# e2etest-workerd - WorkerdStack E2E on a real EKS cluster with S3.
#
# 1. AutoEKSCluster on the persistent hops-test network
# 2. WorkerdStack with aws.enabled, a Durable Object counter bundle, and the
#    e2etest label so the composition runs an in-cluster smoke Job that
#    curls the Worker and the counter.
import base64
import file
import datetime
import math
import models.io.upbound.dev.meta.v1alpha1 as metav1alpha1

_creds = file.read("secrets/aws-creds")
_base64_creds = base64.encode(_creds)
_now = str(int(math.floor(datetime.ticks())))
_test_name = "e2e-workerd-" + _now
_namespace = "default"
_region = file.read("env/AWS_REGION").strip()
_account_id = file.read("env/AWS_ACCOUNT_ID").strip()
_admin_role_arn = file.read("env/ADMIN_ROLE_ARN").strip()
_private_subnet_ids = [
    file.read("env/PRIVATE_SUBNET_ID_A").strip()
    file.read("env/PRIVATE_SUBNET_ID_B").strip()
]
assert _admin_role_arn != "", "ADMIN_ROLE_ARN env file is empty"
assert _private_subnet_ids[0] != "" and _private_subnet_ids[1] != "", "PRIVATE_SUBNET_ID_A/B env files are empty"
assert _private_subnet_ids[0] != _private_subnet_ids[1], "PRIVATE_SUBNET_ID_A and PRIVATE_SUBNET_ID_B must be distinct"
_bucket = "hops-workerd-e2e-" + _now

_wrangler = """{
  "name": "counter",
  "main": "src/index.js",
  "compatibility_date": "2026-01-01",
  "no_bundle": true,
  "durable_objects": {
    "bindings": [{ "name": "COUNTER", "class_name": "Counter" }]
  },
  "migrations": [{ "tag": "v1", "new_sqlite_classes": ["Counter"] }]
}
"""

_index = """import { DurableObject } from "cloudflare:workers";

export class Counter extends DurableObject {
  async fetch() {
    const count = ((await this.ctx.storage.get("count")) ?? 0) + 1;
    await this.ctx.storage.put("count", count);
    return Response.json({ count });
  }
}

export default {
  async fetch(request, env) {
    const { pathname } = new URL(request.url);
    if (pathname === "/") {
      return new Response("hello world\\n");
    }
    const name = pathname.match(/^\\/counter\\/([^/]+)$/)?.[1];
    if (name === undefined) {
      return new Response("not found\\n", { status: 404 });
    }
    const stub = env.COUNTER.get(env.COUNTER.idFromName(name));
    return stub.fetch(request);
  },
};
"""

_items = [
    metav1alpha1.E2ETest {
        metadata.name = "workerd-e2e"
        spec = {
            crossplane = {
                autoUpgrade.channel = "Rapid"
            }
            defaultConditions = ["Ready"]
            timeoutSeconds = 5400
            cleanupTimeoutSeconds = 1800
            skipDelete = False
            initResources = [
                {
                    apiVersion = "pkg.crossplane.io/v1"
                    kind = "Configuration"
                    metadata.name = "aws-auto-eks-cluster"
                    spec.package = "ghcr.io/hops-ops/aws-auto-eks-cluster:v2.2.2"
                }
            ]
            extraResources = [
                {
                    apiVersion = "v1"
                    kind = "Secret"
                    metadata = {
                        name = "aws-creds"
                        namespace = _namespace
                    }
                    data = {
                        creds = _base64_creds
                    }
                }
                {
                    apiVersion = "aws.m.upbound.io/v1beta1"
                    kind = "ProviderConfig"
                    metadata = {
                        name = "default"
                        namespace = _namespace
                    }
                    spec = {
                        credentials = {
                            source = "Secret"
                            secretRef = {
                                namespace = _namespace
                                name = "aws-creds"
                                key = "creds"
                            }
                        }
                    }
                }
                {
                    apiVersion: "kubernetes.m.crossplane.io/v1alpha1"
                    kind: "ProviderConfig"
                    metadata: {
                        name: "default"
                        namespace: "default"
                    }
                    spec: {
                        credentials: {
                            source: "InjectedIdentity"
                        }
                    }
                }
                {
                    apiVersion: "pkg.crossplane.io/v1beta1"
                    kind: "DeploymentRuntimeConfig"
                    metadata: {
                        name: "crossplane-contrib-provider-kubernetes"
                    }
                    spec: {
                        serviceAccountTemplate: {
                            metadata: {
                                name: "crossplane-contrib-provider-kubernetes"
                            }
                        }
                    }
                }
                {
                    apiVersion: "v1"
                    kind: "ServiceAccount"
                    metadata: {
                        name: "crossplane-contrib-provider-kubernetes"
                        namespace: "crossplane-system"
                    }
                }
                {
                    apiVersion: "rbac.authorization.k8s.io/v1"
                    kind: "ClusterRoleBinding"
                    metadata: {
                        name: "crossplane-contrib-provider-kubernetes-admin"
                    }
                    roleRef: {
                        apiGroup: "rbac.authorization.k8s.io"
                        kind: "ClusterRole"
                        name: "cluster-admin"
                    }
                    subjects: [
                        {
                            kind: "ServiceAccount"
                            name: "crossplane-contrib-provider-kubernetes"
                            namespace: "crossplane-system"
                        }
                    ]
                }
                {
                    apiVersion: "pkg.crossplane.io/v1"
                    kind: "Provider"
                    metadata: {
                        name: "crossplane-contrib-provider-kubernetes"
                    }
                    spec: {
                        package: "xpkg.crossplane.io/crossplane-contrib/provider-kubernetes:v1.2.0"
                        runtimeConfigRef: {
                            name: "crossplane-contrib-provider-kubernetes"
                        }
                    }
                }
                {
                    apiVersion = "aws.hops.ops.com.ai/v1alpha1"
                    kind = "AutoEKSCluster"
                    metadata = {
                        name = _test_name
                        namespace = _namespace
                    }
                    spec = {
                        adminRoleArn = _admin_role_arn
                        clusterName = _test_name
                        region = _region
                        accountId = _account_id
                        version = "1.35"
                        subnetIds = _private_subnet_ids
                        providerConfigRef = {
                            name = "default"
                            kind = "ProviderConfig"
                        }
                        kubernetesProviderConfigRef = {
                            name = "default"
                            kind = "ProviderConfig"
                        }
                        tags = {
                            "e2etest" = "true"
                            "test-run" = _now
                            "repo": "https://github.com/hops-ops/workerd-stack"
                        }
                        publicAccess = True
                        nodeConfig = {
                            enabled = True
                        }
                        oidc = {
                            enabled = False
                        }
                    }
                }
            ]
            manifests = [
                {
                    apiVersion = "hops.ops.com.ai/v1alpha1"
                    kind = "WorkerdStack"
                    metadata = {
                        name = _test_name
                        namespace = _namespace
                        labels = {
                            "hops.ops.com.ai/e2etest" = "true"
                            "hops.ops.com.ai/test-run" = _now
                        }
                    }
                    spec = {
                        clusterName = _test_name
                        replicaCount = 3
                        labels = {
                            "hops.ops.com.ai/e2etest" = "true"
                            "hops.ops.com.ai/test-run" = _now
                        }
                        aws = {
                            enabled = True
                            region = _region
                            bucketName = _bucket
                            forceDestroy = True
                        }
                        bundle = {
                            files = [
                                {path = "wrangler.json", content = _wrangler}
                                {path = "src/index.js", content = _index}
                            ]
                        }
                    }
                }
            ]
        }
    }
]

items = _items
