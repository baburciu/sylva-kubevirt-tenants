# kubevirt-tenants

Prepares a KubeVirt (hosting workload) cluster for the CAPK workload clusters it runs. Deployed by the
`kubevirt-tenants` unit of sylva-units, from `kubevirt_tenants`.

Each tenant, that is each CAPK cluster hosted here, gets a namespace holding its VMs, with:

| Resource | Purpose |
|---|---|
| Namespace (privileged) | holds the tenant VMs (virt-launcher pods) |
| ServiceAccount `capk-tenant` + token Secret, Role, PV reader ClusterRoleBinding | the credentials of the tenant cluster: for CAPK, its KubeVirt CCM and CSI driver, and the tenant owner (`virtctl ssh`) |
| Secret `capk-tenant-api` | the API server URL of this cluster, which a kubeconfig needs besides the token Secret |
| ResourceQuota (optional) | caps the tenant resources |
| NetworkPolicies | isolate the tenant VMs from the hosting cluster and the other tenants |
| MetalLB IPAddressPool + L2Advertisement (MetalLB only) | serve the tenant `addresses`, for the tenant namespace only |
| admission policies `kubevirt-tenant-<tenant>-services` and `-no-node-ports` (mutating, Kubernetes 1.36 or later) | confine the tenant Services to the tenant `addresses`, without NodePorts |
| admission policy `kubevirt-tenant-<tenant>-vms` | no tolerations on the tenant VMs, and migrations that only name their VMI |
| admission policy `kubevirt-tenant-<tenant>-pods` | no priority above 0 for the pods of the tenant namespace, which could preempt hosting workloads |

The tenant credentials are copied into the tenant cluster, where any of its administrators can use them directly: the NetworkPolicies and admission policies bound what they allow, whatever sylva-capi-cluster exposes.

## How the kubeconfig of a tenant cluster is built

Three clusters are involved:

- the **management cluster**, where CAPK and External Secrets (ESO) run, and the sylva-units of the two others, each
  in the namespace of its cluster;
- the **hosting workload cluster**, which runs KubeVirt and the VMs;
- the **tenant cluster**, the CAPK workload cluster whose nodes are these VMs.

The tenant cluster needs a kubeconfig of the hosting workload cluster with the `capk-tenant` credentials: CAPK uses it to create the VMs, the KubeVirt CCM and CSI driver to create Services and disks. ESO builds it in the management cluster: none is made or copied by hand, and none can be given.

A tenant has two namespaces:

- `namespace` (default: the tenant name), in the **hosting workload cluster**, holds the VMs. The owner of the hosting
  workload cluster chooses it, and it never changes: a namespace cannot be renamed, and deleting it deletes the VMs;
- `management_namespace` (default: `namespace`), in the **management cluster**, is where the sylva-units of the tenant
  cluster runs (see [Tenant clusters declared with a SylvaWorkloadCluster](#tenant-clusters-declared-with-a-sylvaworkloadcluster)),
  and the only namespace that can use the tenant credentials.

A management cluster namespace holds a single workload cluster, so a tenant serves exactly **one** CAPK cluster.
Several clusters, for example the dev and prod clusters of a team, are several tenants, each with its own credentials, quota and NetworkPolicies: as the tenant kubeconfig is copied into the tenant cluster, it must not reach the VMs of another one.

In this example, the hosting workload cluster is `wkld-cluster-hosting-kubevirt` and its tenant `tenant-a`, for the CAPK cluster `cluster-a` of the SylvaWorkloadCluster `cluster-a` of the workload team `team-a`, whose sylva-units runs in the management cluster namespace `swct-team-a--cluster-a`. Colors show who creates each object:

```mermaid
flowchart LR
  subgraph mgmt["Management cluster"]
    direction TB
    subgraph mhns["namespace wkld-cluster-hosting-kubevirt"]
      direction TB
      su1["sylva-units of the hosting workload cluster<br/><code>kubevirt_tenants:#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;</code><br/><code>#nbsp;#nbsp;tenant-a:#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;</code><br/><code>#nbsp;#nbsp;#nbsp;#nbsp;management_namespace:#nbsp;swct-team-a--cluster-a</code><br/><code>#nbsp;#nbsp;#nbsp;#nbsp;addresses:#nbsp;[...]#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;</code>"]
      rel1["① HelmRelease <b>kubevirt-tenants</b><br/>values: <code>tenants</code><br/>kubeConfig: the hosting workload cluster"]
      rel2["② HelmRelease <b>kubevirt-tenants-credentials</b><br/>values: <code>credentials_stores</code><br/>no kubeConfig: this cluster"]
    end
    store["ClusterSecretStore<br/><b>capk.wkld-cluster-hosting-kubevirt.swct-team-a--cluster-a</b><br/>connects with Secret wkld-cluster-hosting-kubevirt-kubeconfig<br/>reads only namespace tenant-a of wkld-cluster-hosting-kubevirt<br/>usable only from namespace swct-team-a--cluster-a"]
    subgraph mtns["namespace swct-team-a--cluster-a"]
      direction TB
      su2["sylva-units of the tenant cluster<br/><code>cluster:#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;</code><br/><code>#nbsp;#nbsp;name:#nbsp;cluster-a#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;</code><br/><code>#nbsp;#nbsp;capk:#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;</code><br/><code>#nbsp;#nbsp;#nbsp;#nbsp;hosting_cluster:#nbsp;wkld-cluster-hosting-kubevirt</code>"]
      es["③ ExternalSecret<br/>cluster-a-capk-infra"]
      infra["Secret <b>cluster-a-capk-infra</b><br/>the tenant kubeconfig"]
    end
  end

  subgraph hosting["Hosting workload cluster"]
    subgraph hns["namespace tenant-a"]
      direction TB
      rbac["ServiceAccount capk-tenant + Role<br/>NetworkPolicies, quota, admission policies"]
      secrets["Secrets capk-tenant-token (filled by Kubernetes)<br/>and capk-tenant-api (API server URL)"]
      vms["VMs, disks, Services<br/>of the tenant cluster"]
    end
  end

  subgraph tenant["Tenant cluster"]
    ccm["kubevirt-ccm<br/>kubevirt-csi-driver"]
  end

  su1 == "① kubevirt-tenants unit" ==> rel1
  su1 == "② kubevirt-tenants-credentials unit" ==> rel2
  rel1 == "creates" ==> rbac
  rel1 == "creates" ==> secrets
  rel2 == "creates" ==> store
  su2 == "③ capk-hosting-credentials unit" ==> es
  es -- "refers to" --> store
  store -. "External Secrets reads" .-> secrets
  es -- "External Secrets writes" --> infra
  infra -- "CAPK creates" --> vms
  infra -- "copied by the tenant units" --> ccm
  ccm -- "create Services and disks" --> vms

  classDef rel1 fill:#d1fae5,stroke:#059669,stroke-width:2px,color:#064e3b
  classDef rel2 fill:#dbeafe,stroke:#2563eb,stroke-width:2px,color:#1e3a8a
  classDef tenantUnit fill:#ffedd5,stroke:#ea580c,stroke-width:2px,color:#7c2d12
  classDef eso fill:#ede9fe,stroke:#7c3aed,stroke-width:2px,color:#3b0764
  classDef other fill:#f3f4f6,stroke:#6b7280,stroke-dasharray:4 3,color:#111827
  class rel1,rbac,secrets rel1
  class rel2,store rel2
  class es tenantUnit
  class infra eso
  class su1,su2,vms,ccm other
```

| Color | Created by |
|---|---|
| 🟩 green | release ① of this chart (`kubevirt-tenants` unit), in the hosting workload cluster |
| 🟦 blue | release ② of this chart (`kubevirt-tenants-credentials` unit), in the management cluster |
| 🟧 orange | the `capk-hosting-credentials` unit of the tenant cluster |
| 🟪 purple | External Secrets, from the ExternalSecret ③ and the ClusterSecretStore ② |
| ⬜ grey, dashed | other components (sylva-units, CAPK, the tenant cluster units) |

Thick arrows are made by Helm or sylva-units and thin ones at run time by External Secrets, CAPK and the tenant
cluster units.

**① `kubevirt-tenants` unit: the credentials, in the hosting workload cluster.** A kubeconfig needs an API server
URL, a CA, a token and a namespace. The chart creates `capk-tenant-token` empty, of type
`kubernetes.io/service-account-token` and annotated with the `capk-tenant` ServiceAccount: the Kubernetes control
plane fills it with a token of that ServiceAccount, the cluster CA and the namespace (see [Notes](#notes)).
`capk-tenant-api` adds the URL, from `api_server_address` (the VIP of the hosting workload cluster).

**② `kubevirt-tenants-credentials` unit: the offer, in the management cluster.** The same chart, released with
`credentials_stores` only, creates one ClusterSecretStore per tenant, `capk.<hosting workload cluster>.<management_namespace>`.
It tells ESO how to reach the hosting workload cluster (with its CAPI Secret `<hosting workload cluster>-kubeconfig`), what it may read there (the Secrets of the tenant namespace only, no more than `capk-tenant` can read itself) and who may ask (the `management_namespace` only). It reads nothing by itself. It is named after the namespace allowed to use it, so that the tenant cluster finds it knowing only its own namespace and `cluster.capk.hosting_cluster`.

**③ `capk-hosting-credentials` unit of the tenant cluster: the kubeconfig, in the management cluster.** It creates an ExternalSecret referring to the store `capk.<cluster.capk.hosting_cluster>.<its own namespace>`. ESO checks that the store accepts this namespace, reads the two Secrets of ① and writes a kubeconfig in the Secret
`<tenant cluster>-capk-infra`, again every hour, so that it follows a new token. A cluster declared in another
namespace finds no store, or is refused by it. Two tenants of a hosting workload cluster cannot have the same
`management_namespace` (sylva-units fails), and two hosting workload clusters cannot have the same name.

### Who uses the `<cluster>-capk-infra` Secret

The Secret (keys `kubeconfig` and `INFRA_CLUSTER_NAMESPACE`) stays in the management cluster. Its five consumers use
it to reach the tenant namespace of the hosting workload cluster:

| Consumer | Runs in | Reads the Secret through | Uses the hosting cluster for |
|---|---|---|---|
| CAPK controller | management cluster | `infraClusterSecretRef` of the KubevirtCluster and KubevirtMachineTemplate (sylva-capi-cluster) | the VirtualMachines, their DataVolumes and the control plane Service of the cluster |
| Flux, for the `capk-cluster-vip` unit | management cluster | `kubeConfig.secretRef` of the unit Kustomization | applying the `<cluster>-vip` LoadBalancer Service |
| pre-delete hook of sylva-capi-cluster | management cluster | the Secret mounted in the hook Job | deleting the Services and DataVolumes left by `kubevirt-ccm` and the CSI driver |
| `kubevirt-ccm` | tenant cluster | Secret `infra-cluster-credentials` of the `kubevirt-ccm` namespace, rendered by Flux (`postBuild.substituteFrom`) | a LoadBalancer Service for each LoadBalancer Service of the tenant cluster |
| KubeVirt CSI driver (controller) | tenant cluster | Secret `infra-cluster-credentials` of the `kubevirt-csi-driver` namespace, rendered the same way | DataVolumes for the PersistentVolumeClaims of the tenant cluster, hotplugged into its VMs |

CAPK and the hook take the namespace from the kubeconfig context, the `capk-cluster-vip`, `kubevirt-ccm` and CSI
driver units substitute `INFRA_CLUSTER_NAMESPACE` (the `metadata.namespace` of the VIP Service, the `namespace` of the `kubevirt-ccm` cloud-config, the `infraClusterNamespace` of the CSI driver `driver-config`). The kubeconfig is a single line of JSON, as a substituted variable cannot hold several lines.

CAPK and the KubeVirt CSI driver call the hosting workload cluster the *infra cluster*, hence `infraClusterSecretRef`,
`infra-cluster-credentials`, `--infra-cluster-kubeconfig` and the `INFRA_CLUSTER_*` variables of the units.

### Tenant clusters declared with a SylvaWorkloadCluster

The `management_namespace` of a tenant is the namespace where the sylva-units of its CAPK cluster runs, which
depends on how that cluster is deployed:

| Deployment of the tenant cluster | Its management cluster namespace |
|---|---|
| `apply-workload-cluster.sh environment-values/<dir>` | `<dir>`, the name of the environment values directory |
| SylvaWorkloadCluster `<name>` of the workload team `<team>` | `swct-<team>--<name>`: workload-team-defs creates the team namespace `swct-<team>`, which holds the SylvaWorkloadCluster, and the workload-cluster-operator creates `<team namespace>--<SylvaWorkloadCluster name>` for its sylva-units |

`<team>` is the team name of workload-team-defs (the key of its `teams`, with a workload teams repository, the name of the team ConfigMap). The operator uses an existing namespace instead when one is labelled for that
SylvaWorkloadCluster (adoption of an existing cluster): set `management_namespace` to that one.

Both names are known when the cluster is planned, and the tenant is declared on the hosting workload cluster first, as an OpenStack project is created before the clusters deployed in it: its namespace, quota and `addresses` (on CAPO, changing them rolls the hosting nodes) are decided by the owner of the hosting workload cluster. For example:

```yaml
# values of the hosting workload cluster
kubevirt_tenants:
  team-a-cluster-a:                                  # also its namespace in this cluster
    management_namespace: swct-team-a--cluster-a     # SylvaWorkloadCluster cluster-a of the team team-a
    addresses: [192.0.2.16/29]
```

A cluster moved to another management cluster namespace (for example from `apply-workload-cluster.sh` to a
SylvaWorkloadCluster) only needs a new `management_namespace`: the tenant namespace, and so the VMs, stay.

### Notes

A Secret of type `kubernetes.io/service-account-token` is the Kubernetes way to get a token that does not expire
for a ServiceAccount: see [ServiceAccount token Secrets](https://kubernetes.io/docs/concepts/configuration/secret/#serviceaccount-token-secrets),
[Manual Secret management for ServiceAccounts](https://kubernetes.io/docs/reference/access-authn-authz/service-accounts-admin/#manual-secret-management-for-serviceaccounts)
and the [token controller](https://kubernetes.io/docs/reference/access-authn-authz/service-accounts-admin/#token-controller)
that fills it.

On OpenStack, the tenant `addresses` are not reserved by Sylva: reserve them in Neutron beforehand (for example with unattached ports), so that OpenStack does not give them to other VMs.

## Removing a tenant

Delete the tenant cluster first: CAPK and its pre-delete hook need the tenant credentials to delete the VMs, disks and Services.

Removing a tenant from `tenants`, or uninstalling the release, then removes what grants access, and keeps
(`helm.sh/resource-policy: keep`) what holds data or confines the namespace:

| Resource | On removal | Why |
|---|---|---|
| the tenant namespace | kept | deleting it deletes the VMs and disks: a wrong edit of `tenants` or an uninstall must not destroy a running cluster |
| NetworkPolicy `capk-tenant-isolation`, admission policies `kubevirt-tenant-<tenant>-*` and their bindings | kept | VMs left in the namespace stay confined as long as it exists |
| ServiceAccount, token Secret, Role, RoleBinding, PV reader ClusterRoleBinding | removed | the tenant loses its access to the hosting cluster at once |
| the rule NetworkPolicies `capk-tenant-<egress\|ingress>-<rule>` | removed | they only open traffic: without them the namespace is more isolated |
| IPAddressPool, L2Advertisement, ResourceQuota | removed | the tenant addresses are freed, nothing can be created without the credentials |

Helm never deletes the kept resources. Once the tenant is gone for good, delete them by hand:

```shell
kubectl delete namespace <namespace>
kubectl delete -l sylva.org/kubevirt-tenant=<tenant> \
  validatingadmissionpolicies,validatingadmissionpolicybindings,mutatingadmissionpolicies,mutatingadmissionpolicybindings
```

The same goes for a kept resource renamed by a chart upgrade: the old one stays until deleted by hand.

## Values

The chart is released twice, with two disjoint sets of values (setting both fails) and sylva-units builds both from `kubevirt_tenants` and other values of the hosting workload cluster.

### Release on the hosting workload cluster (`kubevirt-tenants` unit)

| Key | Purpose | Set by sylva-units from |
|---|---|---|
| `tenants.<tenant>` | one tenant, that is one CAPK cluster hosted here, with the name (40 chars at most) is the default of `namespace` | `kubevirt_tenants` |
| `tenants.<tenant>.namespace` | namespace of the tenant VMs in this cluster (default: the tenant name) | |
| `tenants.<tenant>.management_namespace` | management cluster namespace of the tenant cluster (default: `namespace`); unused by this release, accepted so that the same `kubevirt_tenants` feeds both releases | |
| `tenants.<tenant>.addresses` | required: the IPs the Services of the tenant may use, the cluster VIP and its LoadBalancer IPs (IPv4 addresses or CIDRs of /28 at most), served by MetalLB or kube-vip of hosting cluster | |
| `tenants.<tenant>.resource_quota` | `spec.hard` of a ResourceQuota of the tenant namespace (none when empty) | |
| `tenants.<tenant>.network_policy` | merged over `network_policy` for this tenant: it can add or disable denied CIDR sets and rules by name, or disable all NetworkPolicies (`enabled: false`) | |
| `api_server_address` | IPv4 address (the VIP) of the API server of this cluster, in the Secret `capk-tenant-api` (`https://<address>:6443`): it must be reachable from the management cluster and from the tenant VMs | `cluster_virtual_ip`, or on CAPO the VIP allocated in the Heat stack (`capo-cluster-resources`) |
| `network_policy` | the NetworkPolicies of the tenant namespaces, see below | `egress_denied_cidrs.hosting_pods.cidrs`, `egress_denied_cidrs.metadata_service.enabled` (OpenStack only), `egress_rules.os_images` |
| `metallb.enabled`, `metallb.namespace`, `metallb.node_selectors` | per-tenant MetalLB IPAddressPool and L2Advertisement for the tenant `addresses`, advertised from the selected nodes, disabled when kube-vip serves them | enabled when MetalLB is the load balancer serving the cluster, advertised from the control plane nodes |

#### NetworkPolicies

The NetworkPolicy `capk-tenant-isolation` lets the pods of each tenant namespace (VMs, CDI importers) receive traffic from that namespace only, and send traffic to that namespace and anywhere outside the sets of `egress_denied_cidrs`:

- `hosting_pods`, set by sylva-units: the pod network of the hosting workload cluster (other tenants, hosting workloads);
- `metadata_service`, `169.254.169.254/32` by default, which sylva-units disables but on OpenStack: it would expose the hosting node identity;
- `hosting_nodes`, empty by default: set it to the node network of the hosting workload cluster, or the tenant VMs reach its nodes on any port, and anything else on that network.

A set has `cidrs`, the same field as a rule has, and `enabled` (`true` by default).

Each rule of `egress_rules` and `ingress_rules` then allows more, as a NetworkPolicy `capk-tenant-<egress|ingress>-<rule>`. NetworkPolicies add up, so a rule can re-allow a port of a denied CIDR, as `hosting_api` does:

| Rule | Allows |
|---|---|
| `egress_rules.dns` | DNS to the CoreDNS of the hosting cluster (`kube-system`) |
| `egress_rules.hosting_api` | TCP 6443 to the API VIP of the hosting cluster (`api_server_address`, the server of the tenant kubeconfigs), for the kubevirt-ccm and CSI driver of the tenant clusters |
| `egress_rules.os_images` | the CDI importer pods to the os-image-server of the management cluster |
| `ingress_rules.cluster_vip` | TCP 6443 and 9345 from anywhere: the cluster VIP (API, RKE2 supervisor) |
| `ingress_rules.ingress` | TCP 80 and 443 from anywhere: the ingress of the tenant cluster |
| `ingress_rules.nodeports` | the NodePort range (TCP and UDP) from anywhere, targeted by the kubevirt-ccm LoadBalancer Services |
| `ingress_rules.virtctl_ssh` | SSH from virt-api only (`virtctl ssh`) |

The ingress rules have no `from`: traffic through the tenant LoadBalancer Services reaches the VMs SNATed to a hosting node IP, so its clients cannot be told apart here.

A rule takes the fields of a NetworkPolicy rule, plus `cidrs` and `enabled`:

| Field | Meaning |
|---|---|
| `enabled` | every rule has it, `true` by default: `false` removes the NetworkPolicy of the rule |
| `podSelector` | LabelSelector of the pods of the tenant namespace the rule applies to (default: all) |
| `to` (egress) / `from` (ingress) | NetworkPolicyPeer list of the remote side |
| `cidrs` | IPv4 CIDRs of the remote side, added to `to`/`from` as `ipBlock` peers, each entry can be a template (such as `'{{ .Values.api_server_address }}'`) and a single IP is a `/32` |
| `ports` | NetworkPolicyPort list, protocol TCP by default. None means all ports |

Without `to`/`from` nor `cidrs`, a rule allows anywhere and a rule given them, all empty, is not rendered, so a `cidrs` left unset never opens to anywhere.

Rules and CIDR sets are dicts, so an override adds one by its name, or disables one with `enabled: false`:

```yaml
units:
  kubevirt-tenants:
    helmrelease_spec:
      values:
        network_policy:
          ingress_rules:
            nodeports:
              enabled: false  # no LoadBalancer Services in the tenant clusters
            node_logs:
              ports:
                - port: 25888  # the CI log server of the nodes
```

### Release on the management cluster (`kubevirt-tenants-credentials` unit)

| Key | Purpose | Set by sylva-units to |
|---|---|---|
| `credentials_stores.<store>` | one ClusterSecretStore, named after the key | `capk.<hosting workload cluster>.<management_namespace>`, one per tenant |
| `credentials_stores.<store>.kubeconfig_secret` | `name`, `namespace` and `key` of the Secret holding the kubeconfig of the hosting workload cluster | its CAPI Secret `<cluster>-kubeconfig`, key `value` |
| `credentials_stores.<store>.remote_namespace` | the only namespace of the hosting workload cluster the store reads | the tenant `namespace` |
| `credentials_stores.<store>.namespaces` | the management cluster namespaces allowed to use the store (ESO `conditions`) | `[<management_namespace>]` |

## Possible move to the workload cluster operator

Today the owner of the hosting workload cluster declares each tenant in its `kubevirt_tenants`, including the
`management_namespace` of the future CAPK cluster, before that cluster can be deployed. For clusters declared with a SylvaWorkloadCluster, the workload-cluster-operator (on the management cluster) could do it instead, when a
SylvaWorkloadCluster names its hosting workload cluster. It already reconciles every SylvaWorkloadCluster and
creates its namespace `swct-<team>--<cluster>`, and the management cluster already holds an admin kubeconfig of every workload cluster (the CAPI `<cluster>-kubeconfig` Secret).

**What would move to the operator:**

- release ① for that tenant: the tenant namespace, ServiceAccount, Role, token, quota, NetworkPolicies and admission policies, for example as a HelmRelease of this chart with a remote `kubeConfig`;
- release ② for that tenant: its ClusterSecretStore, on the management cluster where the operator runs;
- the deletion of both, once the CAPK cluster and its VMs are gone.

**What it would gain:**

- no `management_namespace` to anticipate: the operator creates that namespace, so it knows it;
- one tenant per SylvaWorkloadCluster by construction, and no change to the hosting workload cluster values for each new tenant (except for its `addresses` on CAPO).
