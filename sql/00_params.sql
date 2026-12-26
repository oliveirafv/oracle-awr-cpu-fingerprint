-- =====================================================================
-- 00_params.sql
-- Parameters shared by every script in this folder. Edit them once for
-- your case. The defaults are the values of the case described in the
-- blog post, so the scripts reproduce its outputs as they are.
-- Windows:
--   T1, T2 : rehearsal windows (AWR snap_id ranges)
--   AT     : the real run (open-ended, from at_begin)
-- =====================================================================
DEFINE first_snap   = 3640
DEFINE t1_begin     = 3651
DEFINE t1_end       = 3695
DEFINE t2_begin     = 3814
DEFINE t2_end       = 3848
DEFINE at_begin     = 3901
DEFINE change_snap  = 3890
DEFINE con_dbids    = "2445485699, 1571656359"
DEFINE pdb_name     = "PDBTGT"
DEFINE load_users   = "LOAD_%"
DEFINE inst         = 1
DEFINE label_before = "ANTES (6334)"
DEFINE label_after  = "DEPOIS (5218)"
DEFINE pkg_mark_v2  = "PKG_MIG_LOAD_V2"
DEFINE pkg_mark_v3  = "PKG_MIG_LOAD_V3"
DEFINE spool_dir    = "./logs"
SET VERIFY OFF
