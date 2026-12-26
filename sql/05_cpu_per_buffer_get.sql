-- =====================================================================
-- 05_cpu_per_buffer_get.sql
-- Step 5: CPU microseconds per buffer get, same SQL_ID and same plan, T2 vs AT.
-- Run    : CDB$ROOT, as SYSDBA, from this folder:  sqlplus / as sysdba @05_cpu_per_buffer_get.sql
-- Nature : READ ONLY in the database. Writes only its own spool log. Requires the Oracle Diagnostics Pack (DBA_HIST_*).
-- =====================================================================
@@00_params.sql
HOST mkdir -p &spool_dir
SET TERMOUT OFF
COLUMN dt_spool NEW_VALUE dt_spool NOPRINT
SELECT TO_CHAR(SYSDATE,'YYYYMMDD_HH24MISS') dt_spool FROM dual;
SET TERMOUT ON
SPOOL &spool_dir/05_cpu_per_buffer_get_&dt_spool..log
SET ECHO ON TIMING ON LINES 250 PAGES 5000

COL sql_text FOR A45

-- The core of the method: the same SQL_ID and PLAN_HASH_VALUE in two windows.
-- GETS_LINHA (gets per row) is the guard: if it changed, it is not the same work.
WITH h AS (
  SELECT sql_id, plan_hash_value,
         CASE WHEN snap_id BETWEEN &t2_begin AND &t2_end THEN 'T2' ELSE 'AT' END janela,
         SUM(cpu_time_delta) cpu, SUM(buffer_gets_delta) gets,
         SUM(executions_delta) execs, SUM(rows_processed_delta) linhas
  FROM   dba_hist_sqlstat
  WHERE  con_dbid IN (&con_dbids)
  AND    (snap_id BETWEEN &t2_begin AND &t2_end OR snap_id >= &at_begin)
  AND    parsing_schema_name LIKE '&load_users'
  GROUP  BY sql_id, plan_hash_value,
            CASE WHEN snap_id BETWEEN &t2_begin AND &t2_end THEN 'T2' ELSE 'AT' END
)
SELECT t2.sql_id, t2.plan_hash_value phv,
       ROUND(t2.cpu/1e6) cpu_t2_s, ROUND(at.cpu/1e6) cpu_at_s,
       ROUND(t2.cpu/NULLIF(t2.gets,0),2) us_cpu_get_t2,
       ROUND(at.cpu/NULLIF(at.gets,0),2) us_cpu_get_at,
       ROUND(100*(at.cpu/NULLIF(at.gets,0))/NULLIF(t2.cpu/NULLIF(t2.gets,0),0)) pct_at_x_t2,
       ROUND(t2.gets/NULLIF(t2.linhas,0),1) gets_linha_t2,
       ROUND(at.gets/NULLIF(at.linhas,0),1) gets_linha_at,
       (SELECT DBMS_LOB.SUBSTR(t.sql_text, 45, 1) FROM dba_hist_sqltext t
        WHERE t.sql_id = t2.sql_id AND ROWNUM = 1) sql_text
FROM   h t2
JOIN   h at ON at.sql_id = t2.sql_id AND at.plan_hash_value = t2.plan_hash_value AND at.janela = 'AT'
WHERE  t2.janela = 'T2'
AND    t2.cpu > 300e6 AND at.cpu > 300e6
AND    t2.gets > 0 AND at.gets > 0
ORDER  BY t2.cpu + at.cpu DESC
FETCH FIRST 30 ROWS ONLY;

SPOOL OFF
SET ECHO OFF
