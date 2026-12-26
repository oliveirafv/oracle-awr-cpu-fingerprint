#!/bin/bash
# =====================================================================
# cpu_boot_history.sh
# Which physical CPU did this VM boot on, now and at every previous boot?
# Reads the kernel boot lines (smpboot) from the persistent journal and
# from rotated /var/log/messages files, plain or gzipped.
# Run    : as root, on each node:  bash cpu_boot_history.sh
# Output : stdout and ${OUT_DIR:-./logs}/cpu_boot_history_<host>_<timestamp>.log
# Nature : READ ONLY. Writes only its own log under OUT_DIR.
# =====================================================================
DIR=${OUT_DIR:-./logs}
DT=$(date +%Y%m%d_%H%M%S)
HOST=$(hostname -s)
LOG=${DIR}/cpu_boot_history_${HOST}_${DT}.log
mkdir -p "${DIR}"
exec > >(tee -a "${LOG}") 2>&1

sec() { echo; echo "=================================================================="; echo "== $*"; echo "=================================================================="; }
PAT='smpboot: CPU0:|smpboot: Total of|smpboot: Allowing|Max logical packages|Memory: .*K/.*K available|DMI: VMware'

sec "00 CURRENT CPU"
date; hostname
grep -m1 'model name' /proc/cpuinfo
echo "CPUs: $(nproc)   MHz: $(grep -m1 'cpu MHz' /proc/cpuinfo | awk '{print $4}')"
grep MemTotal /proc/meminfo

sec "01 BOOTS IN THE JOURNAL"
journalctl --list-boots --no-pager 2>/dev/null || echo "(no boot history in the journal)"

sec "02 CPU/MEMORY AT EACH JOURNAL BOOT"
for b in $(journalctl --list-boots --no-pager 2>/dev/null | awk '{print $1}'); do
  echo; echo "-- boot $b"
  journalctl -k -b "$b" --no-pager 2>/dev/null | grep -E "$PAT" | head -10
done

sec "03 CPU/MEMORY IN /var/log/messages (current and rotated)"
for f in $(ls -1tr /var/log/messages* 2>/dev/null); do
  echo; echo "-- $f"
  case "$f" in
    *.gz) zgrep -E "$PAT" "$f" 2>/dev/null | head -20 ;;
    *)    grep  -E "$PAT" "$f" 2>/dev/null | head -20 ;;
  esac
done

sec "04 CPU HOT ADD (on VMware it disables vNUMA)"
dmesg 2>/dev/null | grep -E 'smpboot: Allowing' | tail -1

sec "END"
echo "Log: ${LOG}"
