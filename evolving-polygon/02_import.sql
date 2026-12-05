-- ============================================================================
-- OMT-G Spatiotemporal Extension
-- Case study: EvolvingPolygon (historical municipal boundaries of Brazil)
--
-- Prerequisites:
--   1. Execute 01_schema.sql (destination tables must be empty).
--   2. Have the previously prepared municipal states available in
--      omtg_eval.municipality_prepared, with columns:
--      codigo, geom, begin_date, expiration_date, state_key.
--   3. The source is assumed to have already been cleaned and reconciled.
--      This script performs no data preparation or additional validation.
--
-- MR-1: Persistent municipality objects.
-- MR-2: Temporal geometry states in a separate table (Alternative B).
-- MR-3: MultiPolygon geometries (SRID 4674).
-- MR-4: Valid time as half-open intervals [valid_from, valid_to).
-- MR-5: IC-1..IC-5 enforced by constraints created in 01_schema.sql.
-- MR-6: Temporal retrieval is evaluated in 04_queries.sql.
-- ============================================================================

BEGIN;

-- ---------------------------------------------------------------------------
-- Algorithm: Populate the geographic objects (T_C).
-- MR-1: Map one persistent object to each municipal code.
-- ---------------------------------------------------------------------------
INSERT INTO omtg_eval.municipality (source_code)
SELECT DISTINCT codigo
FROM omtg_eval.municipality_prepared
ORDER BY codigo;

-- ---------------------------------------------------------------------------
-- Algorithm: Populate the geometric states (T_S).
-- MR-2: Associate each geometric state with its municipality (IC-1).
-- MR-3: Store its already-prepared MultiPolygon geometry (IC-2).
-- MR-4: Convert inclusive source years to half-open intervals (IC-3).
-- MR-5: Constraints in 01_schema.sql enforce geometric integrity and temporal uniqueness (IC-4, IC-5) during insertion.
-- Example: source years 2013-2015 -> [2013-01-01, 2016-01-01).
-- ---------------------------------------------------------------------------
INSERT INTO omtg_eval.municipality_state (
    id_municipality, geometry, valid_from, valid_to
)
SELECT
    m.id_municipality,
    p.geom,
    make_date(p.begin_date, 1, 1)::TIMESTAMP,
    make_date(p.expiration_date + 1, 1, 1)::TIMESTAMP
FROM omtg_eval.municipality_prepared AS p
JOIN omtg_eval.municipality AS m
  ON m.source_code = p.codigo
ORDER BY p.codigo, p.begin_date, p.expiration_date, p.state_key;

COMMIT;
