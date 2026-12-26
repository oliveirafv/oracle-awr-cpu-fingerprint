-- =====================================================================
-- 03_io_latency_by_window.sql
-- Step 3: rule out storage. Average latency per I/O event, per window and instance.
-- Run    : CDB$ROOT, as SYSDBA, from this folder:  sqlplus / as sysdba @03_io_latency_by_window.sql
-- Nature : READ ONLY in the database. Writes only its own spool log. Requires the Oracle Diagnostics Pack (DBA_HIST_*).
-- =====================================================================
@@00_params.sql
HOST mkdir -p &spool_dir
SET TERMOUT OFF
COLUMN dt_spool NEW_VALUE dt_spool NOPRINT
SELECT TO_CHAR(SYSDATE,'YYYYMMDD_HH24MISS') dt_spool FROM dual;
SET TERMOUT ON
SPOOL &spool_dir/03_io_latency_by_window_&dt_spool..log
SET ECHO ON TIMING ON LINES 250 PAGES 5000

COL janela     FOR A4
COL event_name FOR A35
BREAK ON janela SKIP 1

WITH e AS (
  SELECT s.snap_id, s.instance_number, s.event_name,
         s.total_waits - LAG(s.total_waits) OVER (PARTITION BY s.instance_number, sn.startup_time, s.event_name ORDER BY s.snap_id) dw,
         s.time_waited_micro - LAG(s.time_waited_micro) OVER (PARTITION BY s.instance_number, sn.startup_time, s.event_name ORDER BY s.snap_id) dt
  FROM   dba_hist_system_event s
  JOIN   dba_hist_snapshot sn ON sn.dbid = s.dbid AND sn.snap_id = s.snap_id AND sn.instance_number = s.instance_number
  WHERE  s.dbid = (SELECT dbid FROM v$database)
  AND    s.con_id IN (0,1)
  AND    s.snap_id >= &first_snap
  AND    s.event_name IN ('db file sequential read','db file scattered read','db file parallel read',
                          'direct path read','direct path write','direct path read temp','direct path write temp',
                          'log file parallel write','log file sync','db file parallel write',
                          'control file parallel write','control file sequential read')
),
j AS (
  SELECT e.*, CASE WHEN snap_id BETWEEN &t1_begin AND &t1_end THEN 'T1'
                   WHEN snap_id BETWEEN &t2_begin AND &t2_end THEN 'T2'
                   WHEN snap_id >= &at_begin                 THEN 'AT' END janela
  FROM   e WHERE dw >= 0
)
SELECT janela, instance_number inst, event_name,
       SUM(dw) esperas,
       ROUND(SUM(dt)/1e6) tempo_s,
       ROUND(SUM(dt)/NULLIF(SUM(dw),0)/1000,2) media_ms
FROM   j WHERE janela IS NOT NULL
GROUP  BY janela, instance_number, event_name
ORDER  BY DECODE(janela,'T1',1,'T2',2,3), inst, event_name;

CLEAR BREAKS

SPOOL OFF
SET ECHO OFF
