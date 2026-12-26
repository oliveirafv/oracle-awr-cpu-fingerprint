#!/bin/bash
# =====================================================================
# cpu_check_nodes.sh
# One line per node: CPU brand string, vCPU shape (sockets x cores) and
# current clock, over ssh. Quick way to spot which nodes of an estate
# booted on which hardware.
# Run    : bash cpu_check_nodes.sh dbnode1 dbnode2 ...
#          or:  bash cpu_check_nodes.sh $(cat nodes.txt)
# Needs  : key-based ssh to each node (BatchMode, no password prompt)
# Nature : READ ONLY (runs lscpu remotely; formats locally)
# Note   : lscpu shows the CPU the VM saw at its last power-on. After a
#          vMotion it can be stale until the next power off / power on.
# =====================================================================
[ $# -eq 0 ] && { echo "usage: $0 host1 [host2 ...]"; exit 1; }
for h in "$@"; do
  ssh -n -o BatchMode=yes -o ConnectTimeout=5 "$h" lscpu 2>/dev/null \
  | awk -F: -v h="$h" '/^Model name/{m=$2} /^CPU\(s\)/{c=$2} /^Socket/{s=$2} /^Core\(s\) per/{k=$2} /^CPU MHz/{z=$2}
      END{gsub(/^ +/,"",m); if(m=="") printf "%-36s | NO SSH ACCESS\n",h;
          else printf "%-36s | %s | %d vCPU (%d x %d) | %d MHz\n",h,m,c,s,k,z}'
done
