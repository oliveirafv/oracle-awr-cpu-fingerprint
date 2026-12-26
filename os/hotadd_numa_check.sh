#!/bin/bash
# =====================================================================
# hotadd_numa_check.sh
# One line per node: is CPU Hot Add on (smpboot "Allowing N CPUs, M hotplug
# CPUs" with M > 0) and how many NUMA nodes the guest sees. On VMware, CPU
# Hot Add disables vNUMA for the VM.
# Run    : bash hotadd_numa_check.sh dbnode1 dbnode2 ...
# Needs  : key-based ssh; dmesg readable by the remote user (usually root)
# Nature : READ ONLY
# =====================================================================
[ $# -eq 0 ] && { echo "usage: $0 host1 [host2 ...]"; exit 1; }
for h in "$@"; do
  echo "$h | $(ssh -n -o BatchMode=yes -o ConnectTimeout=5 "$h" "dmesg | grep -m1 'smpboot: Allowing'; lscpu | grep '^NUMA node.s.'" 2>/dev/null | paste -sd' ')"
done
