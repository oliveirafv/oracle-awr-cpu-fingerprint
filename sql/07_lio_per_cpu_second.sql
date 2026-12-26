-- =====================================================================
-- 07_lio_per_cpu_second.sql
-- Step 6 (cont.): logical reads per CPU second, hour by hour and before/after change_snap.
-- Run    : CDB$ROOT, as SYSDBA, from this folder:  sqlplus / as sysdba @07_lio_per_cpu_second.sql
-- Nature : READ ONLY in the database. Writes only its own spool log. Requires the Oracle Diagnostics Pack (DBA_HIST_*).
-- =====================================================================
@@00_params.sql
HOST mkdir -p &spool_dir
SET TERMOUT OFF
COLUMN dt_spool NEW_VALUE dt_spool NOPRINT
SELECT TO_CHAR(SYSDATE,'YYYYMMDD_HH24MISS') dt_spool FROM dual;
SET TERMOUT ON
SPOOL &spool_dir/07_lio_per_cpu_second_&dt_spool..log
SET ECHO ON TIMING ON LINES 250 PAGES 5000

COL hora    FOR A11
COL periodo FOR A16

-- Mileage: how many logical reads one second of CPU buys (statistic
-- "CPU used by this session", in centiseconds, not the DB CPU time model).
-- Its inverse is CPU per logical read. Only hours with > 600 s of CPU.
-- 1) hour by hour
WITH s AS (
  SELECT st.snap_id, st.instance_number, st.stat_name, sn.begin_interval_time bt,
         st.value - LAG(st.value) OVER (PARTITION BY st.instance_number, sn.startup_time, st.stat_name ORDER BY st.snap_id) d
  FROM   dba_hist_sysstat st
  JOIN   dba_hist_snapshot sn ON sn.dbid = st.dbid AND sn.snap_id = st.snap_id AND sn.instance_number = st.instance_number
  WHERE  st.dbid = (SELECT dbid FROM v$database)
  AND    st.con_id IN (0,1)
  AND    st.instance_number = &inst
  AND    st.snap_id >= &first_snap
  AND    st.stat_name IN ('session logical reads','CPU used by this session')
)
SELECT snap_id, TO_CHAR(bt,'DD/MM HH24') hora,
       ROUND(SUM(CASE WHEN stat_name='CPU used by this session' THEN d END)/100) cpu_s,
       ROUND(SUM(CASE WHEN stat_name='session logical reads' THEN d END)
             / NULLIF(SUM(CASE WHEN stat_name='CPU used by this session' THEN d END)/100,0)) lio_por_cpu_s,
       CASE WHEN snap_id < &change_snap THEN '&label_before' ELSE '&label_after' END periodo
FROM   s
WHERE  d >= 0
GROUP  BY snap_id, bt
HAVING SUM(CASE WHEN stat_name='CPU used by this session' THEN d END)/100 > 600
ORDER  BY snap_id;

-- 2) before x after
WITH s AS (
  SELECT st.snap_id, st.stat_name,
         st.value - LAG(st.value) OVER (PARTITION BY st.instance_number, sn.startup_time, st.stat_name ORDER BY st.snap_id) d
  FROM   dba_hist_sysstat st
  JOIN   dba_hist_snapshot sn ON sn.dbid = st.dbid AND sn.snap_id = st.snap_id AND sn.instance_number = st.instance_number
  WHERE  st.dbid = (SELECT dbid FROM v$database)
  AND    st.con_id IN (0,1)
  AND    st.instance_number = &inst
  AND    st.snap_id >= &first_snap
  AND    st.stat_name IN ('session logical reads','CPU used by this session')
),
h AS (
  SELECT snap_id,
         SUM(CASE WHEN stat_name='CPU used by this session' THEN d END)/100 cpu_s,
         SUM(CASE WHEN stat_name='session logical reads' THEN d END)   lio
  FROM   s WHERE d >= 0
  GROUP  BY snap_id
  HAVING SUM(CASE WHEN stat_name='CPU used by this session' THEN d END)/100 > 600
)
SELECT CASE WHEN snap_id < &change_snap THEN '&label_before' ELSE '&label_after' END periodo,
       COUNT(*) horas_com_carga,
       ROUND(SUM(cpu_s)) cpu_s,
       ROUND(SUM(lio)/SUM(cpu_s)) lio_por_cpu_s
FROM   h
GROUP  BY CASE WHEN snap_id < &change_snap THEN '&label_before' ELSE '&label_after' END
ORDER  BY 1;

SPOOL OFF
SET ECHO OFF
