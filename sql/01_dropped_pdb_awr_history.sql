-- =====================================================================
-- 01_dropped_pdb_awr_history.sql
-- Step 1: find the AWR history of a PDB that was dropped and recreated.
-- Run    : CDB$ROOT, as SYSDBA, from this folder:  sqlplus / as sysdba @01_dropped_pdb_awr_history.sql
-- Nature : READ ONLY in the database. Writes only its own spool log. Requires the Oracle Diagnostics Pack (DBA_HIST_*).
-- =====================================================================
@@00_params.sql
HOST mkdir -p &spool_dir
SET TERMOUT OFF
COLUMN dt_spool NEW_VALUE dt_spool NOPRINT
SELECT TO_CHAR(SYSDATE,'YYYYMMDD_HH24MISS') dt_spool FROM dual;
SET TERMOUT ON
SPOOL &spool_dir/01_dropped_pdb_awr_history_&dt_spool..log
SET ECHO ON TIMING ON LINES 250 PAGES 5000

COL pdb_name FOR A20
COL cloned_from_pdb_name FOR A20
COL quando   FOR A17
COL fonte    FOR A10
COL inicio   FOR A14
COL fim      FOR A14

-- 1) life cycle of the PDB: each CLONE/DROP gets its own PDB_DBID (= CON_DBID in AWR)
SELECT pdb_name, pdb_dbid, operation, TO_CHAR(op_timestamp,'DD/MM/YYYY HH24:MI') quando, cloned_from_pdb_name
FROM   cdb_pdb_history
WHERE  pdb_name = '&pdb_name' OR con_id = (SELECT con_id FROM v$containers WHERE name = '&pdb_name')
ORDER  BY op_timestamp;

-- 2) what AWR still holds per CON_DBID (no join to current containers on purpose:
--    a dropped PDB no longer maps to a CON_ID, and a CON_ID filter hides its rows)
SELECT 'ASH' fonte, h.con_dbid,
       TO_CHAR(MIN(h.sample_time),'DD/MM HH24:MI') inicio,
       TO_CHAR(MAX(h.sample_time),'DD/MM HH24:MI') fim,
       COUNT(*) linhas
FROM   dba_hist_active_sess_history h
WHERE  h.snap_id BETWEEN &first_snap AND 99999
GROUP  BY h.con_dbid
UNION ALL
SELECT 'SQLSTAT', st.con_dbid,
       TO_CHAR(MIN(sn.begin_interval_time),'DD/MM HH24:MI'),
       TO_CHAR(MAX(sn.end_interval_time),'DD/MM HH24:MI'),
       COUNT(*)
FROM   dba_hist_sqlstat st
JOIN   dba_hist_snapshot sn ON sn.dbid = st.dbid AND sn.snap_id = st.snap_id
                           AND sn.instance_number = st.instance_number
WHERE  st.snap_id BETWEEN &first_snap AND 99999
GROUP  BY st.con_dbid
ORDER  BY 1, 2;

SPOOL OFF
SET ECHO OFF
