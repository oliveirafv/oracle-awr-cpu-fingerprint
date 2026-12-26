-- =====================================================================
-- 04_host_cpu_by_window.sql
-- Step 4: rule out a busy box. Host CPU utilization, load and CPU waits per window.
-- Run    : CDB$ROOT, as SYSDBA, from this folder:  sqlplus / as sysdba @04_host_cpu_by_window.sql
-- Nature : READ ONLY in the database. Writes only its own spool log. Requires the Oracle Diagnostics Pack (DBA_HIST_*).
-- =====================================================================
@@00_params.sql
HOST mkdir -p &spool_dir
SET TERMOUT OFF
COLUMN dt_spool NEW_VALUE dt_spool NOPRINT
SELECT TO_CHAR(SYSDATE,'YYYYMMDD_HH24MISS') dt_spool FROM dual;
SET TERMOUT ON
SPOOL &spool_dir/04_host_cpu_by_window_&dt_spool..log
SET ECHO ON TIMING ON LINES 250 PAGES 5000

COL janela FOR A4
BREAK ON janela SKIP 1

-- 1) host CPU busy % and load per window/instance
WITH o AS (
  SELECT x.snap_id, x.instance_number, x.stat_name, x.value,
         x.value - LAG(x.value) OVER (PARTITION BY x.instance_number, sn.startup_time, x.stat_name ORDER BY x.snap_id) d
  FROM   dba_hist_osstat x
  JOIN   dba_hist_snapshot sn ON sn.dbid = x.dbid AND sn.snap_id = x.snap_id AND sn.instance_number = x.instance_number
  WHERE  x.dbid = (SELECT dbid FROM v$database)
  AND    x.snap_id >= &first_snap
  AND    x.stat_name IN ('BUSY_TIME','IDLE_TIME','NUM_CPUS','LOAD')
),
j AS (
  SELECT o.*, CASE WHEN snap_id BETWEEN &t1_begin AND &t1_end THEN 'T1'
                   WHEN snap_id BETWEEN &t2_begin AND &t2_end THEN 'T2'
                   WHEN snap_id >= &at_begin                 THEN 'AT' END janela
  FROM   o
)
SELECT janela, instance_number inst,
       MAX(CASE WHEN stat_name='NUM_CPUS' THEN value END) cpus,
       ROUND(100*SUM(CASE WHEN stat_name='BUSY_TIME' AND d >= 0 THEN d END)
             / NULLIF(SUM(CASE WHEN stat_name IN ('BUSY_TIME','IDLE_TIME') AND d >= 0 THEN d END),0),1) cpu_host_pct,
       ROUND(AVG(CASE WHEN stat_name='LOAD' THEN value END),1) load_medio,
       ROUND(MAX(CASE WHEN stat_name='LOAD' THEN value END),1) load_max
FROM   j WHERE janela IS NOT NULL
GROUP  BY janela, instance_number
ORDER  BY DECODE(janela,'T1',1,'T2',2,3), inst;

CLEAR BREAKS

-- 2) composition of host CPU and CPU waits (OS and Resource Manager)
WITH o AS (
  SELECT x.snap_id, x.instance_number, x.stat_name,
         x.value - LAG(x.value) OVER (PARTITION BY x.instance_number, sn.startup_time, x.stat_name ORDER BY x.snap_id) d
  FROM   dba_hist_osstat x
  JOIN   dba_hist_snapshot sn ON sn.dbid = x.dbid AND sn.snap_id = x.snap_id AND sn.instance_number = x.instance_number
  WHERE  x.dbid = (SELECT dbid FROM v$database)
  AND    x.snap_id >= &first_snap
  AND    x.stat_name IN ('BUSY_TIME','IDLE_TIME','USER_TIME','SYS_TIME','IOWAIT_TIME',
                         'OS_CPU_WAIT_TIME','RSRC_MGR_CPU_WAIT_TIME')
)
SELECT CASE WHEN snap_id BETWEEN &t1_begin AND &t1_end THEN 'T1'
            WHEN snap_id BETWEEN &t2_begin AND &t2_end THEN 'T2' ELSE 'AT' END janela,
       instance_number inst,
       ROUND(100*SUM(CASE WHEN stat_name='USER_TIME' THEN d END)
             / NULLIF(SUM(CASE WHEN stat_name='BUSY_TIME' THEN d END),0),1) pct_user_do_busy,
       ROUND(100*SUM(CASE WHEN stat_name='SYS_TIME' THEN d END)
             / NULLIF(SUM(CASE WHEN stat_name='BUSY_TIME' THEN d END),0),1) pct_sys_do_busy,
       ROUND(SUM(CASE WHEN stat_name='IOWAIT_TIME' THEN d END)/100) iowait_s,
       ROUND(SUM(CASE WHEN stat_name='OS_CPU_WAIT_TIME' THEN d END)/100) os_cpu_wait_s,
       ROUND(SUM(CASE WHEN stat_name='RSRC_MGR_CPU_WAIT_TIME' THEN d END)/100) rsrc_cpu_wait_s
FROM   o
WHERE  d >= 0
AND    (snap_id BETWEEN &t1_begin AND &t1_end OR snap_id BETWEEN &t2_begin AND &t2_end OR snap_id >= &at_begin)
GROUP  BY CASE WHEN snap_id BETWEEN &t1_begin AND &t1_end THEN 'T1'
               WHEN snap_id BETWEEN &t2_begin AND &t2_end THEN 'T2' ELSE 'AT' END, instance_number
ORDER  BY DECODE(janela,'T1',1,'T2',2,3), inst;

SPOOL OFF
SET ECHO OFF
