-- ============================================================================
-- OMT-G Spatiotemporal Extension
-- Case study: EvolvingLine (Belo Horizonte paved road segments)
--
-- Purpose: populate the Alternative B tables created by 01_schema.sql using the three cartographic snapshots evaluated in the paper.
--
-- Prerequisites:
--   1. Run evolving-line/01_schema.sql on a clean PostgreSQL/PostGIS schema.
--   2. Load the original snapshots into the following source tables:
--        public.pav2206 (June 2022)
--        public.pav2207 (July 2022)
--        public.pav2308 (August 2023)
--      Required source columns: "ID_PAV", "GEOMETRIA".
--      "ID_PAV" identifies the road segment across snapshots;
--      "GEOMETRIA" is a PostGIS LineString (source SRID = 0).
--   3. Execute this script ONCE against the empty destination tables.
--
-- The source tables must already exist. 
--
-- Mapping rules:
--   MR-1: persistent road-segment objects
--   MR-2: separate geometric-state table
--   MR-3: EvolvingLine -> LineString, SRID 31983
--   MR-4: half-open valid-time intervals
--   MR-5: integrity constraints enforced by the destination schema
--   MR-6: demonstrated by temporal queries in 04_queries.sql
--
-- NOTE: This reconstructs the previously evaluated import procedure from its recorded source tables, identifiers, intervals and transformation.
-- ============================================================================

BEGIN;

-- --------------------------------------------------------------------------
-- Stage the three snapshots in one temporary relation (UNION ALL).
-- Temporal intervals are [valid_from, valid_to), with no interpolation.
-- The latest published version remains valid until an unknown end (NULL).
--
-- MR-3: retain the source LineString (SRID assigned during insertion).
-- MR-4: associate each snapshot with its valid-time interval.
-- Expected source rows: 55,518 + 55,525 + 55,853 = 166,896.
-- --------------------------------------------------------------------------
CREATE TEMP TABLE source_states ON COMMIT DROP AS
SELECT
    "ID_PAV"::TEXT AS source_id,
    "GEOMETRIA" AS geom,
    TIMESTAMP '2022-06-01' AS valid_from,
    TIMESTAMP '2022-07-01' AS valid_to,
    'pav2206'::TEXT AS snapshot
FROM public.pav2206

UNION ALL

SELECT
    "ID_PAV"::TEXT AS source_id,
    "GEOMETRIA" AS geom,
    TIMESTAMP '2022-07-01' AS valid_from,
    TIMESTAMP '2023-08-01' AS valid_to,
    'pav2207'::TEXT AS snapshot
FROM public.pav2207

UNION ALL

SELECT
    "ID_PAV"::TEXT AS source_id,
    "GEOMETRIA" AS geom,
    TIMESTAMP '2023-08-01' AS valid_from,
    NULL::TIMESTAMP AS valid_to,
    'pav2308'::TEXT AS snapshot
FROM public.pav2308;

-- Optional inspection of the input counts. No rows are filtered here.
SELECT snapshot, COUNT(*) AS source_rows
FROM source_states
GROUP BY snapshot
ORDER BY snapshot;

-- --------------------------------------------------------------------------
-- Algorithm: map the geographic object class (T_C).
-- MR-1: preserve persistent identity using source ID_PAV.
-- Only the identifiers are deduplicated: one object row per ID_PAV.
-- Expected distinct objects in this dataset: 56,049.
-- --------------------------------------------------------------------------
INSERT INTO omtg_eval.road_segment (source_pav_id)
SELECT DISTINCT source_id
FROM source_states
ORDER BY source_id;

-- --------------------------------------------------------------------------
-- Algorithm: map the states (T_S).
-- MR-2: each source record becomes a temporal state of its road segment.
-- MR-3 / IC-2: use a LineString with SRID 31983.
-- MR-4 / IC-3: store its half-open validity interval.
-- MR-5 / IC-1: connect each state to the persistent object via its FK.
-- MR-5 / IC-4: geometric integrity is checked by 01_schema.sql.
-- MR-5 / IC-5: overlapping intervals are rejected by the GiST constraint.
--
-- Source geometries had SRID 0 but coordinates were already in EPSG:31983.
-- ST_SetSRID assigns the SRID; it does NOT transform coordinates.
-- No deduplication or dropping of source geometric states occurs here.
-- --------------------------------------------------------------------------
INSERT INTO omtg_eval.road_state (
    id_segment,
    geometry,
    valid_from,
    valid_to
)
SELECT
    r.id_segment,
    ST_SetSRID(s.geom, 31983),
    s.valid_from,
    s.valid_to
FROM source_states AS s
JOIN omtg_eval.road_segment AS r
    ON r.source_pav_id = s.source_id
ORDER BY r.id_segment, s.valid_from;

-- --------------------------------------------------------------------------
-- Inspect the final import. Values obtained in the original evaluation:
--   source_records:        166,896
--   persistent_segments:    56,049
--   stored_states:         166,896
--   open_ended_states:      55,853
-- --------------------------------------------------------------------------
SELECT
    (SELECT COUNT(*) FROM source_states) AS source_records,
    (SELECT COUNT(*) FROM omtg_eval.road_segment) AS persistent_segments,
    (SELECT COUNT(*) FROM omtg_eval.road_state) AS stored_states,
    (SELECT COUNT(*) FROM omtg_eval.road_state
     WHERE valid_to IS NULL) AS open_ended_states;

COMMIT;
