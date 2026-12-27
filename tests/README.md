# Tests

## Unit Tests (test-render)

Validates composition logic without deploying resources.

```bash
make render
make test
```

## E2E Tests (e2etest-workerd)

Full integration test that deploys real AWS infrastructure:

1. Creates AutoEKSCluster using persistent hops-test network subnets
2. Deploys WorkerdStack with an S3 bucket, Pod Identity, and a Durable Object counter
3. The composition smoke Job curls the Worker and `/counter/e2e`

### Prerequisites

1. Create `tests/e2etest-workerd/secrets/aws-creds` with AWS credentials
2. Ensure the persistent hops-test network exists (from aws-network e2e test)

```bash
make e2e
```
