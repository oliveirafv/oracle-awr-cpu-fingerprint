#!/bin/bash
# =====================================================================
# cpu_diag.sh
# CPU, NUMA, frequency, virtualization and memory picture of a database
# node: what a DBA needs to compare two hosts, or one host before and
# after a change. Run it on the node under suspicion AND on an untouched
# node of the same estate, then compare.
# Run    : as root:  bash cpu_diag.sh
#          optional: CHANGE_FROM="2026-10-09 13:30" CHANGE_TO="2026-10-09 15:30" bash cpu_diag.sh
# Output : stdout and ${OUT_DIR:-./logs}/cpu_diag_<host>_<timestamp>.log
# Time   : about 2 minutes (vmstat/mpstat samples)
# Nature : READ ONLY. Writes only its own log under OUT_DIR.
# =====================================================================
DIR=${OUT_DIR:-./logs}
DT=$(date +%Y%m%d_%H%M%S)
HOST=$(hostname -s)
LOG=${DIR}/cpu_diag_${HOST}_${DT}.log
mkdir -p "${DIR}"
exec > >(tee -a "${LOG}") 2>&1

sec() { echo; echo "=================================================================="; echo "== $*"; echo "=================================================================="; }
run() { echo; echo "\$ $*"; if command -v "$1" >/dev/null 2>&1; then timeout 180 "$@"; else echo "(command $1 not available)"; fi; }

sec "00 IDENTIFICATION"
date; hostname; uptime
run uname -a
grep -E '^(NAME|VERSION)=' /etc/os-release 2>/dev/null
run systemd-detect-virt
run dmidecode -t system

sec "01 CPU TOPOLOGY (threads per core, sockets, NUMA, MHz)"
run lscpu
run lscpu -e=CPU,CORE,SOCKET,NODE,ONLINE,MAXMHZ,MINMHZ

sec "02 CPU MODEL, FLAGS AND CURRENT FREQUENCY"
grep -m1 'model name' /proc/cpuinfo
grep -m1 -o -w 'hypervisor' /proc/cpuinfo && echo "(running under a hypervisor)"
echo "-- MHz per CPU (now):"; grep 'cpu MHz' /proc/cpuinfo | awk '{print $4}' | sort -n | uniq -c
run vmware-toolbox-cmd stat speed
run dmidecode -t processor

sec "03 GOVERNOR / CPUFREQ / C-STATES"
if [ -d /sys/devices/system/cpu/cpu0/cpufreq ]; then
  for f in scaling_governor scaling_driver scaling_cur_freq scaling_max_freq cpuinfo_max_freq; do
    echo "$f: $(cat /sys/devices/system/cpu/cpu0/cpufreq/$f 2>/dev/null)"
  done
else
  echo "(cpufreq not exposed to this VM)"
fi
run cpupower frequency-info
cat /sys/module/intel_idle/parameters/max_cstate 2>/dev/null && echo "(intel_idle max_cstate)"

sec "04 NUMA"
run numactl --hardware
run numastat
ls -d /sys/devices/system/node/node* 2>/dev/null

sec "05 CPU MITIGATIONS AND KERNEL CMDLINE"
cat /proc/cmdline
grep -H . /sys/devices/system/cpu/vulnerabilities/* 2>/dev/null

sec "06 TUNED / IRQBALANCE"
run tuned-adm active
systemctl is-active irqbalance 2>/dev/null

sec "07 MEMORY, HUGEPAGES AND THP"
run free -mt
grep -E 'MemTotal|MemFree|MemAvailable|HugePages_|Hugepagesize|AnonHugePages|PageTables|Shmem:' /proc/meminfo
echo "-- THP enabled: $(cat /sys/kernel/mm/transparent_hugepage/enabled 2>/dev/null)"
echo "-- THP defrag : $(cat /sys/kernel/mm/transparent_hugepage/defrag 2>/dev/null)"
sysctl vm.nr_hugepages vm.swappiness kernel.numa_balancing 2>/dev/null

sec "08 ORACLE PROCESSES AND SGA ON HUGEPAGES"
ps -eo user,pid,psr,pcpu,etime,cmd | grep -E 'ora_pmon|ora_lgwr|ora_dbw|asm_pmon' | grep -v grep
for p in $(pgrep -f ora_pmon_); do
  echo "-- smaps HugePages (pmon $p):"
  grep -E 'AnonHugePages|ShmemPmdMapped|Shared_Hugetlb|Private_Hugetlb' /proc/$p/smaps_rollup 2>/dev/null
done

sec "09 SAMPLE NOW: steal (st), run queue (r), user/sys"
run vmstat -t 5 12
run mpstat -P ALL 5 3

sec "10 SAR HISTORY: daily CPU and run queue averages (all files kept)"
for f in $(ls -1tr /var/log/sa/sa[0-9][0-9] 2>/dev/null); do
  echo; echo "-- $f"
  sar -u -f "$f" 2>/dev/null | tail -1
  sar -q -f "$f" 2>/dev/null | tail -1
done

sec "11 KERNEL EVENTS: CPU / NUMA / MEMORY"
dmesg -T 2>/dev/null | grep -i -E 'smpboot|cpu.*(online|hotplug|topology)|numa|hugepage|mce|throttl' | tail -60
if [ -n "${CHANGE_FROM}" ] && [ -n "${CHANGE_TO}" ]; then
  journalctl -k --since "${CHANGE_FROM}" --until "${CHANGE_TO}" 2>/dev/null | grep -i -E 'cpu|numa|memory|hotplug' | tail -60
fi

sec "END"
echo "Log: ${LOG}"
