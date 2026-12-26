-- =====================================================================
-- 06_hardware_change_in_awr.sql
-- Step 6: what the database recorded about its own hardware (CPUs, sockets, memory, CPU_COUNT).
-- Run    : CDB$ROOT, as SYSDBA, from this folder:  sqlplus / as sysdba @06_hardware_change_in_awr.sql
-- Nature : READ ONLY in the database. Writes only its own spool log. Requires the Oracle Diagnostics Pack (DBA_HIST_*).
-- =====================================================================
@@00_params.sql
HOST mkdir -p &spool_dir
SET TERMOUT OFF
COLUMN dt_spool NEW_VALUE dt_spool NOPRINT
SELECT TO_CHAR(SYSDATE,'YYYYMMDD_HH24MISS') dt_spool FROM dual;
SET TERMOUT ON
SPOOL &spool_dir/06_hardware_change_in_awr_&dt_spool..log
SET ECHO ON TIMING ON LINES 250 PAGES 5000

COL stat_name      FOR A24
COL valor          FOR 999999999999999
COL primeiro       FOR A14
COL ultimo         FOR A14
COL quando         FOR A20
COL parameter_name FOR A30
COL value          FOR A30
BREAK ON parameter_name SKIP 1

-- 1) CPUs, cores, sockets and memory per period, as seen by AWR
SELECT x.stat_name, x.instance_number inst, x.value valor,
       TO_CHAR(MIN(sn.begin_interval_time),'DD/MM HH24:MI') primeiro,
       TO_CHAR(MAX(sn.end_interval_time),'DD/MM HH24:MI')   ultimo
FROM   dba_hist_osstat x
JOIN   dba_hist_snapshot sn ON sn.dbid = x.dbid AND sn.snap_id = x.snap_id AND sn.instance_number = x.instance_number
WHERE  x.dbid = (SELECT dbid FROM v$database)
AND    x.stat_name IN ('NUM_CPUS','NUM_CPU_CORES','NUM_CPU_SOCKETS','PHYSICAL_MEMORY_BYTES')
GROUP  BY x.stat_name, x.instance_number, x.value
ORDER  BY x.stat_name, inst, MIN(x.snap_id);

-- 2) CPU count history kept by the database itself (cluster-wide sum)
SELECT TO_CHAR(timestamp,'DD/MM/YYYY HH24:MI') quando, cpu_count, cpu_core_count, cpu_socket_count
FROM   dba_cpu_usage_statistics
WHERE  dbid = (SELECT dbid FROM v$database)
ORDER  BY timestamp;

-- 3) parameters that changed since first_snap (CPU_COUNT and everything derived from it)
SELECT p.parameter_name, p.instance_number inst, p.value,
       TO_CHAR(MIN(sn.begin_interval_time),'DD/MM HH24:MI') primeiro,
       TO_CHAR(MAX(sn.end_interval_time),'DD/MM HH24:MI')   ultimo
FROM   dba_hist_parameter p
JOIN   dba_hist_snapshot sn ON sn.dbid = p.dbid AND sn.snap_id = p.snap_id AND sn.instance_number = p.instance_number
WHERE  p.dbid = (SELECT dbid FROM v$database)
AND    p.snap_id >= &first_snap
AND    p.con_id IN (0,1)
AND    (p.parameter_name, p.instance_number) IN (
         SELECT parameter_name, instance_number FROM dba_hist_parameter
         WHERE  dbid = (SELECT dbid FROM v$database) AND snap_id >= &first_snap AND con_id IN (0,1)
         GROUP  BY parameter_name, instance_number
         HAVING COUNT(DISTINCT NVL(value,'#')) > 1)
GROUP  BY p.parameter_name, p.instance_number, p.value
ORDER  BY p.parameter_name, inst, MIN(p.snap_id);

CLEAR BREAKS

SPOOL OFF
SET ECHO OFF
