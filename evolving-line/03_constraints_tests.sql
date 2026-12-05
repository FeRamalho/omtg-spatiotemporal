-- ============================================================================
-- OMT-G Spatiotemporal Extension
-- Case study: EvolvingLine (Belo Horizonte paved road segments)
--
-- MR-5: Preservation of the integrity constraints (IC-1 through IC-5)
-- Algorithm: Validate the constraints defined in 01_schema.sql.
--
-- These tests reconstruct the rejection conditions evaluated in the EvolvingLine case study.
--
-- Prerequisites: run 01_schema.sql and 02_import.sql beforehand.
-- ============================================================================

-- ---------------------------------------------------------------------------
-- IC-1: Identity preservation
-- MR-2 / MR-5: Each road_state must reference an existing road_segment.
-- Mechanism: NOT NULL foreign key road_state.id_segment -> road_segment.
-- Test: insert a state referencing an absent segment identifier.
-- Expected: foreign_key_violation 
-- ---------------------------------------------------------------------------
DO $$
DECLARE
    v_missing_segment_id INTEGER;
BEGIN
    SELECT COALESCE(MIN(id_segment), 0) - 1
      INTO v_missing_segment_id
      FROM omtg_eval.road_segment;

    BEGIN
        INSERT INTO omtg_eval.road_state (
            id_segment, geometry, valid_from, valid_to
        )
        VALUES (
            v_missing_segment_id,
            ST_GeomFromText(
                'LINESTRING(606480 7795495,606500 7795520)', 31983
            ),
            TIMESTAMP '1900-01-01',
            TIMESTAMP '1901-01-01'
        );
    EXCEPTION
        WHEN foreign_key_violation THEN
            RAISE NOTICE 'IC-1 verified: nonexistent road segment rejected';
            RETURN;
    END;

    RAISE EXCEPTION 'IC-1 FAILED: state referencing an absent segment was accepted';
END
$$;

-- ---------------------------------------------------------------------------
-- IC-2: Spatial type preservation
-- MR-3 / MR-5: EvolvingLine states must use geometry(LineString, 31983).
-- Mechanism: spatial column typmod.
-- Test: insert a Point geometry into the LineString column.
-- Expected: incompatible geometry type is rejected.
-- ---------------------------------------------------------------------------
DO $$
DECLARE
    v_segment_id INTEGER;
    v_error_text TEXT;
    v_sqlstate TEXT;
    v_rejected BOOLEAN := FALSE;
BEGIN
    SELECT id_segment INTO v_segment_id
    FROM omtg_eval.road_segment
    ORDER BY id_segment
    LIMIT 1;

    IF v_segment_id IS NULL THEN
        RAISE EXCEPTION 'IC-2 requires at least one road_segment';
    END IF;

    BEGIN
        INSERT INTO omtg_eval.road_state (
            id_segment, geometry, valid_from, valid_to
        )
        VALUES (
            v_segment_id,
            ST_GeomFromText('POINT(606480 7795495)', 31983),
            TIMESTAMP '1900-01-01',
            TIMESTAMP '1901-01-01'
        );
    EXCEPTION
        WHEN OTHERS THEN
            GET STACKED DIAGNOSTICS
                v_sqlstate = RETURNED_SQLSTATE,
                v_error_text = MESSAGE_TEXT;

            -- An unrelated error does not count as validation of IC-2.
            IF v_error_text ILIKE '%geometry type%'
               AND v_error_text ILIKE '%column type%' THEN
                v_rejected := TRUE;
                RAISE NOTICE
                    'IC-2 verified: Point rejected by LineString column (SQLSTATE %)',
                    v_sqlstate;
            ELSE
                RAISE;
            END IF;
    END;

    IF NOT v_rejected THEN
        RAISE EXCEPTION 'IC-2 FAILED: Point geometry was accepted';
    END IF;
END
$$;

-- ---------------------------------------------------------------------------
-- IC-3: Valid-time consistency
-- MR-4 / MR-5: Interval validity requires valid_from < valid_to
-- when an ending timestamp is specified.
-- Mechanism: CHECK constraint road_state_valid_interval.
-- Test: insert an inverted interval (end before start).
-- Expected: check_violation 
-- ---------------------------------------------------------------------------
DO $$
DECLARE
    v_segment_id INTEGER;
    v_constraint_name TEXT;
BEGIN
    SELECT id_segment INTO v_segment_id
    FROM omtg_eval.road_segment
    ORDER BY id_segment
    LIMIT 1;

    IF v_segment_id IS NULL THEN
        RAISE EXCEPTION 'IC-3 requires at least one road_segment';
    END IF;

    BEGIN
        INSERT INTO omtg_eval.road_state (
            id_segment, geometry, valid_from, valid_to
        )
        VALUES (
            v_segment_id,
            ST_GeomFromText(
                'LINESTRING(606480 7795495,606500 7795520)', 31983
            ),
            TIMESTAMP '1901-01-01',
            TIMESTAMP '1900-01-01'
        );
    EXCEPTION
        WHEN check_violation THEN
            GET STACKED DIAGNOSTICS
                v_constraint_name = CONSTRAINT_NAME;
            IF v_constraint_name = 'road_state_valid_interval' THEN
                RAISE NOTICE 'IC-3 verified: inverted validity interval rejected';
                RETURN;
            END IF;
            RAISE;
    END;

    RAISE EXCEPTION 'IC-3 FAILED: inverted validity interval was accepted';
END
$$;

-- ---------------------------------------------------------------------------
-- IC-4: Geometric integrity
-- MR-3 / MR-5: A temporal linear state must be valid, nonempty, and have a strictly positive length.
-- Mechanism: CHECK constraint road_state_valid_geometry.
-- Test: insert a zero-length LineString (repeated coincident points).
-- Expected: check_violation
-- ---------------------------------------------------------------------------
DO $$
DECLARE
    v_segment_id INTEGER;
    v_constraint_name TEXT;
BEGIN
    SELECT id_segment INTO v_segment_id
    FROM omtg_eval.road_segment
    ORDER BY id_segment
    LIMIT 1;

    IF v_segment_id IS NULL THEN
        RAISE EXCEPTION 'IC-4 requires at least one road_segment';
    END IF;

    BEGIN
        INSERT INTO omtg_eval.road_state (
            id_segment, geometry, valid_from, valid_to
        )
        VALUES (
            v_segment_id,
            ST_GeomFromText(
                'LINESTRING(606480 7795495,606480 7795495)', 31983
            ),
            TIMESTAMP '1900-01-01',
            TIMESTAMP '1901-01-01'
        );
    EXCEPTION
        WHEN check_violation THEN
            GET STACKED DIAGNOSTICS
                v_constraint_name = CONSTRAINT_NAME;
            IF v_constraint_name = 'road_state_valid_geometry' THEN
                RAISE NOTICE 'IC-4 verified: zero-length LineString rejected';
                RETURN;
            END IF;
            RAISE;
    END;

    RAISE EXCEPTION 'IC-4 FAILED: zero-length LineString was accepted';
END
$$;

-- ---------------------------------------------------------------------------
-- IC-5: Temporal uniqueness
-- MR-4 / MR-5: Two states of the same segment cannot overlap in valid time; consecutive half-open intervals are permitted.
-- Mechanism: GiST exclusion constraint road_state_no_time_overlap.
-- Test: insert a duplicate of an existing segment/validity interval.
-- Expected: exclusion_violation
-- ---------------------------------------------------------------------------
DO $$
DECLARE
    v_segment_id INTEGER;
    v_geometry geometry;
    v_valid_from TIMESTAMP;
    v_valid_to TIMESTAMP;
    v_constraint_name TEXT;
BEGIN
    SELECT id_segment, geometry, valid_from, valid_to
      INTO v_segment_id, v_geometry, v_valid_from, v_valid_to
      FROM omtg_eval.road_state
      ORDER BY id_state
      LIMIT 1;

    IF v_segment_id IS NULL THEN
        RAISE EXCEPTION 'IC-5 requires at least one row in road_state';
    END IF;

    BEGIN
        INSERT INTO omtg_eval.road_state (
            id_segment, geometry, valid_from, valid_to
        )
        VALUES (
            v_segment_id, v_geometry, v_valid_from, v_valid_to
        );
    EXCEPTION
        WHEN exclusion_violation THEN
            GET STACKED DIAGNOSTICS
                v_constraint_name = CONSTRAINT_NAME;
            IF v_constraint_name = 'road_state_no_time_overlap' THEN
                RAISE NOTICE 'IC-5 verified: overlapping interval rejected';
                RETURN;
            END IF;
            RAISE;
    END;

    RAISE EXCEPTION 'IC-5 FAILED: overlapping state was accepted';
END
$$;

-- ---------------------------------------------------------------------------
-- Read-only verification of imported linear states (IC-3 and IC-4).
-- Expected on the evaluated dataset: 0 invalid intervals, 0 invalid or empty geometries, and 0 lines of zero length.
-- ---------------------------------------------------------------------------
SELECT
    COUNT(*) AS total_states,
    COUNT(*) FILTER (
        WHERE valid_to IS NOT NULL AND valid_from >= valid_to
    ) AS invalid_intervals,
    COUNT(*) FILTER (
        WHERE NOT ST_IsValid(geometry) OR ST_IsEmpty(geometry)
    ) AS invalid_or_empty_geometries,
    COUNT(*) FILTER (
        WHERE ST_Length(geometry) <= 0
    ) AS zero_length_lines
FROM omtg_eval.road_state;

