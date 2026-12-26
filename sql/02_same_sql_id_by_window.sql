-- =====================================================================
-- 02_same_sql_id_by_window.sql
-- Step 2: is it the same code? INSERTs per target table, load user and window, by SQL_ID.
-- Run    : CDB$ROOT, as SYSDBA, from this folder:  sqlplus / as sysdba @02_same_sql_id_by_window.sql
-- Nature : READ ONLY in the database. Writes only its own spool log. Requires the Oracle Diagnostics Pack (DBA_HIST_*).
-- =====================================================================
@@00_params.sql
HOST mkdir -p &spool_dir
SET TERMOUT OFF
COLUMN dt_spool NEW_VALUE dt_spool NOPRINT
SELECT TO_CHAR(SYSDATE,'YYYYMMDD_HH24MISS') dt_spool FROM dual;
SET TERMOUT ON
SPOOL &spool_dir/02_same_sql_id_by_window_&dt_spool..log
SET ECHO ON TIMING ON LINES 250 PAGES 5000

COL tabela    FOR A40
COL schema    FOR A18
COL janela    FOR A4
COL pkg       FOR A3
COL situacao  FOR A22
BREAK ON tabela SKIP 1

-- MESMO TEXTO = same SQL_ID in more than one window; LPS = rows per second.
-- The PKG column flags which version of a loader package the INSERT calls
-- (pkg_mark_v2 / pkg_mark_v3 in 00_params.sql); adapt or ignore it.
WITH st AS (
  SELECT sql_id, con_dbid,
         CASE WHEN snap_id BETWEEN &t1_begin AND &t1_end THEN 'T1'
              WHEN snap_id BETWEEN &t2_begin AND &t2_end THEN 'T2'
              WHEN snap_id >= &at_begin                 THEN 'AT' END janela,
         parsing_schema_name schema,
         rows_processed_delta linhas, elapsed_time_delta ela, executions_delta execs
  FROM   dba_hist_sqlstat
  WHERE  con_dbid IN (&con_dbids)
  AND    (snap_id BETWEEN &t1_begin AND &t1_end OR snap_id BETWEEN &t2_begin AND &t2_end OR snap_id >= &at_begin)
  AND    parsing_schema_name LIKE '&load_users'
),
tx AS (
  -- One row per SQL_ID. DBA_HIST_SQLTEXT keeps one row per CON_DBID, so a
  -- statement that ran in the old and in the new PDB has two rows there.
  -- The first version joined on SQL_ID without this GROUP BY and doubled
  -- EXECS, LINHAS and ELA_S for those statements (LPS was not affected).
  SELECT sql_id,
         MAX(UPPER(REGEXP_SUBSTR(DBMS_LOB.SUBSTR(sql_text, 400, 1),
               'INTO\s+([A-Za-z0-9_$#."]+)', 1, 1, 'i', 1))) tabela,
         MAX(CASE WHEN DBMS_LOB.INSTR(UPPER(sql_text), '&pkg_mark_v3') > 0 THEN 'V3'
                  WHEN DBMS_LOB.INSTR(UPPER(sql_text), '&pkg_mark_v2') > 0 THEN 'V2'
                  ELSE '-' END) pkg
  FROM   dba_hist_sqltext
  WHERE  UPPER(DBMS_LOB.SUBSTR(sql_text, 40, 1)) LIKE '%INSERT%'
  AND    con_dbid IN (&con_dbids)
  GROUP  BY sql_id
),
a AS (
  SELECT tx.tabela, st.schema, st.janela, st.sql_id, MAX(tx.pkg) pkg,
         SUM(st.execs) execs, SUM(st.linhas) linhas,
         ROUND(SUM(st.ela)/1e6) ela_s
  FROM   st JOIN tx ON tx.sql_id = st.sql_id
  WHERE  tx.tabela IS NOT NULL
  GROUP  BY tx.tabela, st.schema, st.janela, st.sql_id
),
cmp AS (
  SELECT a.*,
         COUNT(DISTINCT janela) OVER (PARTITION BY sql_id)                 jan_do_sqlid,
         COUNT(DISTINCT sql_id) OVER (PARTITION BY tabela, schema)         sqlids_tabela,
         SUM(ela_s)             OVER (PARTITION BY tabela)                 ela_tabela
  FROM   a
)
SELECT tabela, schema, janela, sql_id, pkg, execs, linhas, ela_s,
       ROUND(linhas/NULLIF(ela_s,0)) lps,
       CASE WHEN jan_do_sqlid > 1   THEN 'MESMO TEXTO'
            WHEN sqlids_tabela > 1 THEN 'TEXTO DIFERENTE'
            ELSE 'SO NESTA JANELA' END situacao
FROM   cmp
WHERE  ela_tabela > 300
ORDER  BY ela_tabela DESC, tabela, schema, DECODE(janela,'T1',1,'T2',2,3), sql_id;

CLEAR BREAKS

SPOOL OFF
SET ECHO OFF
