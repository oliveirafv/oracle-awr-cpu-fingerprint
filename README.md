# oracle-awr-cpu-fingerprint

SQL and shell scripts behind the Oracle4us post
**"Same SQL, Same Plan, Half the Speed: Catching a Silent VMware Host Change from AWR on Oracle 19c RAC"**.

A PDB consolidation ran slower than its two rehearsals, with the same code and
the same plans. These scripts are the path I followed to prove the database was
innocent and that the VM had moved, during a resize, to an ESXi host with a
slower CPU: same `SQL_ID`, same `PLAN_HASH_VALUE`, same gets per row, and 60%
to 80% more CPU per buffer get, about 1.9x across the whole instance.

The idea fits in one line: **CPU microseconds per buffer get, per `SQL_ID` and
plan, is a hardware fingerprint you can read from AWR.** Capture it in a
rehearsal, compare it on the real run.

## What is here

| Step in the post | Script | What it answers |
|---|---|---|
| 1 | `sql/01_dropped_pdb_awr_history.sql` | The PDB was dropped and recreated: does AWR still hold its history? (by `CON_DBID`) |
| 2 | `sql/02_same_sql_id_by_window.sql` | Is it the same code? INSERTs per target table, load user and window, by `SQL_ID` |
| 3 | `sql/03_io_latency_by_window.sql` | Is it storage? Average latency per I/O event and window |
| 4 | `sql/04_host_cpu_by_window.sql` | Is the box busy? Host CPU, load, OS and Resource Manager CPU waits |
| 5 | `sql/05_cpu_per_buffer_get.sql` | **The method:** CPU per buffer get, same `SQL_ID` and plan, two windows |
| 6 | `sql/06_hardware_change_in_awr.sql` | What the database recorded: CPUs, sockets, memory, `CPU_COUNT` and derived parameters |
| 6 | `sql/07_lio_per_cpu_second.sql` | Logical reads per CPU second, hourly and before/after the change |
| 7 | `os/cpu_boot_history.sh` | Which CPU the VM booted on, now and at previous boots (kernel `smpboot` lines) |
| 7 | `os/cpu_diag.sh` | CPU, NUMA, frequency, steal, HugePages: run on the suspect node and on an untouched one |
| VMware | `os/cpu_check_nodes.sh` | One line per node: CPU brand, vCPU shape, clock |
| VMware | `os/hotadd_numa_check.sh` | One line per node: CPU Hot Add on? NUMA nodes seen by the guest |

Everything is **read only** in the database and on the OS: SELECTs against the
dictionary and AWR, and OS commands that only read. Nothing creates, alters or
drops anything in the database. The only files the scripts write are their own
logs: the SQL scripts create `spool_dir` if it does not exist and spool each run
to a new timestamped file there; `cpu_boot_history.sh` and `cpu_diag.sh` write
to `${OUT_DIR:-./logs}`. Review those logs before sharing them: they carry host
names, kernel parameters and process names.

## Licensing

The SQL scripts read `DBA_HIST_*` views and ASH, which are part of the
**Oracle Diagnostics Pack** (an Enterprise Edition option). If your database
is not licensed for it, do not run them. `DBA_CPU_USAGE_STATISTICS`,
`CDB_PDB_HISTORY` and `DBA_HIST_SNAPSHOT` are not part of the pack.

## How to run

Edit `sql/00_params.sql` once. The defaults are the values from the post, so
you can read them next to the outputs published there:

| Parameter | Meaning |
|---|---|
| `t1_begin`, `t1_end`, `t2_begin`, `t2_end` | AWR `snap_id` ranges of the windows you trust (rehearsals, a good day) |
| `at_begin` | first `snap_id` of the window under suspicion (open-ended) |
| `change_snap` | first `snap_id` after the suspected change |
| `first_snap` | where the scans start |
| `con_dbids` | `CON_DBID`s to read, old and new if the PDB was recreated |
| `pdb_name`, `load_users` | the PDB and the parsing schema pattern of the workload |
| `inst` | instance for the hourly mileage in script 07 |
| `label_before`, `label_after` | labels for the two periods in script 07 |
| `pkg_mark_v2`, `pkg_mark_v3` | text that marks the version of the loader package in script 02 (adapt or ignore) |
| `spool_dir` | where the logs go; each run spools to a new timestamped file |

Then, from the `sql` folder, connected to `CDB$ROOT` as SYSDBA:

```
cd sql
sqlplus / as sysdba @05_cpu_per_buffer_get.sql
```

The OS scripts run as root on each node, or from a jump host with key-based ssh
to the nodes. From the root of the repository:

```
bash os/cpu_boot_history.sh
bash os/cpu_diag.sh
bash os/cpu_check_nodes.sh dbnode1 dbnode2
bash os/hotadd_numa_check.sh dbnode1 dbnode2
```

`OUT_DIR` changes where `cpu_boot_history.sh` and `cpu_diag.sh` write their log.
`cpu_diag.sh` also accepts `CHANGE_FROM` and `CHANGE_TO` (for example
`CHANGE_FROM="2026-10-09 13:30" CHANGE_TO="2026-10-09 15:30"`) to look at the
journal around the time of the suspected change.

## Reading the outputs

Column aliases are in Portuguese, the way I write my diagnostic scripts, and
the outputs in the post show them that way:

| Alias | Meaning |
|---|---|
| `janela` | window (T1, T2, AT) |
| `linhas` | rows |
| `ela_s`, `tempo_s` | elapsed seconds / time waited in seconds |
| `lps` | rows per second |
| `esperas`, `media_ms` | waits / average wait in ms |
| `gets_linha` | buffer gets per row (the guard: if it changed, it is not the same work) |
| `us_cpu_get_t2`, `us_cpu_get_at` | CPU microseconds per buffer get in each window |
| `pct_at_x_t2` | AT as a percentage of T2 |
| `lio_por_cpu_s` | logical reads per CPU second |
| `primeiro`, `ultimo`, `quando`, `hora` | first, last, when, hour |
| `MESMO TEXTO` / `TEXTO DIFERENTE` | same text (same `SQL_ID`) / different text |

Two things the post explains in detail and worth keeping in mind here:

- Whole-instance ratios (script 07) swing with the workload mix of each hour.
  The per-statement comparison of script 05, same `SQL_ID` and same plan, is
  the fair one. PL/SQL calls (`PHV` 0) and statements whose gets per row moved
  between the windows are not clean comparisons; look at the others first.
- `lscpu` shows the CPU the VM saw at its last power-on. After a vMotion it can
  be stale until a power off / power on on the destination host. On clusters
  with EVC, the `Model:` line is not proof either. The brand string and the
  cache sizes are better tells, but they also come from the last power-on;
  `vmware-toolbox-cmd stat speed` shows the clock the hypervisor reports now.

## Changes

- 26 Dec 2026: script 02 reads one text per `SQL_ID`. The first version joined
  `DBA_HIST_SQLTEXT` on `SQL_ID` alone and, for statements that ran in both the
  old and the new PDB, doubled `EXECS`, `LINHAS` and `ELA_S`. `LPS` was not
  affected. The output published in the post comes from the first version.

## Tested on

Oracle Database 19c, two-node RAC, multitenant, on VMware, Oracle Linux 8 (UEK).

## Author

Fábio Oliveira, Oracle ACE Associate. Blog: [oracle4us.wordpress.com](https://oracle4us.wordpress.com).
