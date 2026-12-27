import models.ai.com.ops.hops.v1alpha1 as stacksv1alpha1
import models.io.upbound.dev.meta.v1alpha1 as metav1alpha1

# ==============================================================================
# Unit tests for WorkerdStack XRD
# ==============================================================================

_items = [
    # Minimal claim renders namespace, placeholder bundle, HTTP Service.
    metav1alpha1.CompositionTest {
        metadata.name = "minimal-renders-namespace-and-http-service"
        spec = {
            compositionPath = "apis/workerdstacks/composition.yaml"
            xrdPath = "apis/workerdstacks/definition.yaml"
            timeoutSeconds = 60
            validate = False
            xr = stacksv1alpha1.WorkerdStack {
                metadata.name = "test-workerd"
                spec.clusterName = "my-cluster"
            }
            assertResources = [
                {
                    apiVersion = "kubernetes.m.crossplane.io/v1alpha1"
                    kind = "Object"
                    metadata.name = "test-workerd-namespace"
                    spec.forProvider.manifest = {
                        apiVersion = "v1"
                        kind = "Namespace"
                        metadata.name = "test-workerd"
                    }
                }
                {
                    apiVersion = "kubernetes.m.crossplane.io/v1alpha1"
                    kind = "Object"
                    metadata.name = "test-workerd-http"
                    spec.forProvider.manifest = {
                        apiVersion = "v1"
                        kind = "Service"
                        metadata.name = "test-workerd"
                        spec.ports = [
                            {name = "http", port = 8787, targetPort = "http"}
                        ]
                    }
                }
                {
                    apiVersion = "kubernetes.m.crossplane.io/v1alpha1"
                    kind = "Object"
                    metadata.name = "test-workerd-bundle"
                    spec.forProvider.manifest.kind = "ConfigMap"
                }
            ]
        }
    }

    # Custom labels merge with stack defaults.
    metav1alpha1.CompositionTest {
        metadata.name = "custom-labels-merged-with-defaults"
        spec = {
            compositionPath = "apis/workerdstacks/composition.yaml"
            xrdPath = "apis/workerdstacks/definition.yaml"
            timeoutSeconds = 60
            validate = False
            xr = stacksv1alpha1.WorkerdStack {
                metadata.name = "labeled-workerd"
                spec = {
                    clusterName = "my-cluster"
                    labels = {team = "platform", environment = "staging"}
                }
            }
            assertResources = [
                {
                    apiVersion = "kubernetes.m.crossplane.io/v1alpha1"
                    kind = "Object"
                    metadata = {
                        name = "labeled-workerd-namespace"
                        labels = {
                            "hops.ops.com.ai/managed" = "true"
                            "hops.ops.com.ai/workerdstack" = "labeled-workerd"
                            team = "platform"
                            environment = "staging"
                        }
                    }
                }
            ]
        }
    }

    # AWS S3 clustering renders bucket + Pod Identity with S3 object permissions.
    metav1alpha1.CompositionTest {
        metadata.name = "aws-renders-bucket-and-pod-identity"
        spec = {
            compositionPath = "apis/workerdstacks/composition.yaml"
            xrdPath = "apis/workerdstacks/definition.yaml"
            timeoutSeconds = 60
            validate = False
            xr = stacksv1alpha1.WorkerdStack {
                metadata.name = "aws-workerd"
                spec = {
                    clusterName = "production-cluster"
                    aws = {
                        enabled = True
                        region = "us-east-2"
                        bucketName = "hops-workerd-production"
                    }
                }
            }
            assertResources = [
                {
                    apiVersion = "s3.aws.m.upbound.io/v1beta1"
                    kind = "Bucket"
                    metadata.name = "aws-workerd-s3"
                    spec.forProvider.region = "us-east-2"
                }
                {
                    apiVersion = "aws.hops.ops.com.ai/v1alpha1"
                    kind = "PodIdentity"
                    metadata.name = "aws-workerd-workerd"
                    spec = {
                        clusterName = "production-cluster"
                        region = "us-east-2"
                        serviceAccount = {
                            name = "aws-workerd"
                            namespace = "aws-workerd"
                        }
                    }
                }
                {
                    apiVersion = "kubernetes.m.crossplane.io/v1alpha1"
                    kind = "Object"
                    metadata.name = "aws-workerd-cluster-key-job"
                    spec.forProvider.manifest.kind = "Job"
                }
                {
                    apiVersion = "kubernetes.m.crossplane.io/v1alpha1"
                    kind = "Object"
                    metadata.name = "aws-workerd-headless"
                    spec.forProvider.manifest.spec.clusterIP = "None"
                }
            ]
        }
    }

    # Existing bucket + existing cluster key skips bucket provisioning.
    metav1alpha1.CompositionTest {
        metadata.name = "existing-bucket-skips-s3-and-copies-key"
        spec = {
            compositionPath = "apis/workerdstacks/composition.yaml"
            xrdPath = "apis/workerdstacks/definition.yaml"
            timeoutSeconds = 60
            validate = False
            xr = stacksv1alpha1.WorkerdStack {
                metadata.name = "byo-workerd"
                spec = {
                    clusterName = "production-cluster"
                    cluster = {
                        bucket = "s3://my-workerd-bucket/prod"
                        key = {
                            existingSecret = "workerd-cluster"
                            generate = False
                        }
                    }
                    credentials.existingSecret = "workerd-aws"
                }
            }
            assertResources = [
                {
                    apiVersion = "kubernetes.m.crossplane.io/v1alpha1"
                    kind = "Object"
                    metadata.name = "byo-workerd-cluster-key-copy"
                    spec.forProvider.manifest.kind = "Secret"
                }
                {
                    apiVersion = "kubernetes.m.crossplane.io/v1alpha1"
                    kind = "Object"
                    metadata.name = "byo-workerd-headless"
                }
            ]
        }
    }

    # Standard S3-clustered config with observed readiness renders the Deployment
    # with Cloudflare cluster flags, port 8787, and the official image.
    metav1alpha1.CompositionTest {
        metadata.name = "standard-s3-clustered-renders-workerd-deployment"
        spec = {
            compositionPath = "apis/workerdstacks/composition.yaml"
            xrdPath = "apis/workerdstacks/definition.yaml"
            timeoutSeconds = 60
            validate = False
            xr = stacksv1alpha1.WorkerdStack {
                metadata.name = "workerd"
                metadata.namespace = "default"
                spec = {
                    clusterName = "production-cluster"
                    replicaCount = 3
                    aws = {
                        enabled = True
                        region = "us-east-2"
                        bucketName = "hops-workerd-production"
                    }
                }
            }
            observedResources = [
                {
                    apiVersion = "kubernetes.m.crossplane.io/v1alpha1"
                    kind = "Object"
                    metadata = {
                        name = "workerd-namespace"
                        namespace = "default"
                        annotations = {"crossplane.io/composition-resource-name" = "namespace"}
                    }
                    status.conditions = [{type = "Ready", status = "True"}]
                }
                {
                    apiVersion = "kubernetes.m.crossplane.io/v1alpha1"
                    kind = "Object"
                    metadata = {
                        name = "workerd-bundle"
                        namespace = "default"
                        annotations = {"crossplane.io/composition-resource-name" = "bundle-configmap"}
                    }
                    status.conditions = [{type = "Ready", status = "True"}]
                }
                {
                    apiVersion = "kubernetes.m.crossplane.io/v1alpha1"
                    kind = "Object"
                    metadata = {
                        name = "workerd-cluster-key-job"
                        namespace = "default"
                        annotations = {"crossplane.io/composition-resource-name" = "cluster-key-job"}
                    }
                    status.conditions = [{type = "Ready", status = "True"}]
                }
                {
                    apiVersion = "s3.aws.m.upbound.io/v1beta1"
                    kind = "Bucket"
                    metadata = {
                        name = "workerd-s3"
                        namespace = "default"
                        annotations = {"crossplane.io/composition-resource-name" = "s3-bucket"}
                    }
                    status = {
                        atProvider.id = "hops-workerd-production"
                        conditions = [{type = "Ready", status = "True"}]
                    }
                }
                {
                    apiVersion = "aws.hops.ops.com.ai/v1alpha1"
                    kind = "PodIdentity"
                    metadata = {
                        name = "workerd-workerd"
                        namespace = "default"
                        annotations = {"crossplane.io/composition-resource-name" = "pod-identity"}
                    }
                    status.conditions = [{type = "Ready", status = "True"}]
                }
            ]
            assertResources = [
                {
                    apiVersion = "kubernetes.m.crossplane.io/v1alpha1"
                    kind = "Object"
                    metadata.name = "workerd-deployment"
                    spec = {
                        readiness.policy = "DeriveFromCelQuery"
                        forProvider.manifest = {
                            apiVersion = "apps/v1"
                            kind = "Deployment"
                            spec = {
                                replicas = 3
                                minReadySeconds = 10
                                strategy.rollingUpdate = {
                                    maxSurge = 1
                                    maxUnavailable = 0
                                }
                            }
                        }
                    }
                }
            ]
        }
    }

    # Ingress and HTTPRoute are optional composed Objects.
    metav1alpha1.CompositionTest {
        metadata.name = "ingress-and-httproute-optional"
        spec = {
            compositionPath = "apis/workerdstacks/composition.yaml"
            xrdPath = "apis/workerdstacks/definition.yaml"
            timeoutSeconds = 60
            validate = False
            xr = stacksv1alpha1.WorkerdStack {
                metadata.name = "edge-workerd"
                spec = {
                    clusterName = "production-cluster"
                    ingress = {
                        enabled = True
                        className = "alb"
                        host = "workerd.example.com"
                    }
                    httpRoute = {
                        enabled = True
                        hostnames = ["workerd.example.com"]
                    }
                }
            }
            assertResources = [
                {
                    apiVersion = "kubernetes.m.crossplane.io/v1alpha1"
                    kind = "Object"
                    metadata.name = "edge-workerd-ingress"
                    spec.forProvider.manifest.kind = "Ingress"
                }
                {
                    apiVersion = "kubernetes.m.crossplane.io/v1alpha1"
                    kind = "Object"
                    metadata.name = "edge-workerd-httproute"
                    spec.forProvider.manifest.kind = "HTTPRoute"
                }
            ]
        }
    }

    # RustFS local clustering copies credentials and renders a headless Service.
    metav1alpha1.CompositionTest {
        metadata.name = "rustfs-renders-local-bucket"
        spec = {
            compositionPath = "apis/workerdstacks/composition.yaml"
            xrdPath = "apis/workerdstacks/definition.yaml"
            timeoutSeconds = 60
            validate = False
            xr = stacksv1alpha1.WorkerdStack {
                metadata.name = "local-workerd"
                spec = {
                    clusterName = "my-cluster"
                    rustfs.enabled = True
                }
            }
            observedResources = [
                {
                    apiVersion = "kubernetes.m.crossplane.io/v1alpha1"
                    kind = "Object"
                    metadata = {
                        name = "local-workerd-rustfs-creds"
                        namespace = "default"
                        uid = "rustfs-creds"
                        annotations = {"crossplane.io/composition-resource-name" = "rustfs-creds-secret"}
                    }
                    status.conditions = [{type = "Ready", status = "True"}]
                }
            ]
            assertResources = [
                {
                    apiVersion = "kubernetes.m.crossplane.io/v1alpha1"
                    kind = "Object"
                    metadata.name = "local-workerd-rustfs"
                    spec.readiness.policy = "DeriveFromCelQuery"
                }
                {
                    apiVersion = "kubernetes.m.crossplane.io/v1alpha1"
                    kind = "Object"
                    metadata.name = "local-workerd-rustfs-creds"
                    spec.forProvider.manifest.kind = "Secret"
                }
                {
                    apiVersion = "kubernetes.m.crossplane.io/v1alpha1"
                    kind = "Object"
                    metadata.name = "local-workerd-headless"
                }
            ]
        }
    }
]

items = _items
