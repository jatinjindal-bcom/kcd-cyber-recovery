#!/bin/bash
set -e

CLUSTER_NAME="kcd-cyber-recovery"

echo "================================================="
echo "Setting up kind cluster: $CLUSTER_NAME"
echo "================================================="

# Check if cluster already exists
if kind get clusters | grep -q "^${CLUSTER_NAME}$"; then
  echo "Cluster '$CLUSTER_NAME' already exists. Deleting it..."
  kind delete cluster --name "$CLUSTER_NAME"
fi

echo "Creating kind configuration file..."
cat <<EOF > kind-config.yaml
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
nodes:
- role: control-plane
  image: kindest/node:v1.30.0
- role: worker
  image: kindest/node:v1.30.0
# Disable the default CNI so we can install Antrea
networking:
  disableDefaultCNI: true
EOF

echo "Creating cluster..."
kind create cluster --name "$CLUSTER_NAME" --config kind-config.yaml

echo "Waiting for nodes to be ready (without CNI, they will stay NotReady, but API server will be up)..."
sleep 5

echo "Installing Antrea CNI..."
kubectl apply -f https://github.com/antrea-io/antrea/releases/download/v1.15.0/antrea.yml

echo "Waiting for Antrea pods to be running..."
kubectl wait --for=condition=ready pod -l app=antrea -n kube-system --timeout=120s || true

echo "Installing Snapshot Controller (required for CSI snapshots)..."
kubectl apply -f https://raw.githubusercontent.com/kubernetes-csi/external-snapshotter/master/client/config/crd/snapshot.storage.k8s.io_volumesnapshotclasses.yaml
kubectl apply -f https://raw.githubusercontent.com/kubernetes-csi/external-snapshotter/master/client/config/crd/snapshot.storage.k8s.io_volumesnapshotcontents.yaml
kubectl apply -f https://raw.githubusercontent.com/kubernetes-csi/external-snapshotter/master/client/config/crd/snapshot.storage.k8s.io_volumesnapshots.yaml
kubectl apply -f https://raw.githubusercontent.com/kubernetes-csi/external-snapshotter/master/deploy/kubernetes/snapshot-controller/rbac-snapshot-controller.yaml
kubectl apply -f https://raw.githubusercontent.com/kubernetes-csi/external-snapshotter/master/deploy/kubernetes/snapshot-controller/setup-snapshot-controller.yaml

echo "Waiting for nodes to become Ready..."
kubectl wait --for=condition=ready node --all --timeout=120s

echo "================================================="
echo "Cluster '$CLUSTER_NAME' is ready!"
echo "================================================="
rm kind-config.yaml
