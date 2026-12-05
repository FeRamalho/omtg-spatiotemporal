-- ============================================================================
-- OMT-G Spatiotemporal Extension
-- Case study: EvolvingPolygon (historical Brazilian municipal boundaries)
--
-- MR-5: Preservation of integrity constraints IC-1 through IC-5.
-- Algorithm: Verify the constraints implemented in 01_schema.sql.
--
-- These tests reproduce the *types of invalid insertion* evaluated in the original EvolvingPolygon case study
--
-- Prerequisites: run 01_schema.sql and 02_import.sql first.
-- Required: omtg_eval.municipality and omtg_eval.municipality_state populated.
-- ============================================================================

-- ---------------------------------------------------------------------------
-- IC-1: Identity preservation
-- MR-2 / MR-5: Every state must refer to an existing municipality.
-- Mechanism: NOT NULL foreign key municipality_state.id_municipality.
-- Test: state referring to a municipality identifier that does not exist.
-- Expected: foreign_key_violation
-- ---------------------------------------------------------------------------
DO $$
DECLARE
    v_missing_id INTEGER;
    v_constraint_name TEXT;
BEGIN
    SELECT COALESCE(MIN(id_municipality), 0) - 1
      INTO v_missing_id
      FROM omtg_eval.municipality;

    BEGIN
        INSERT INTO omtg_eval.municipality_state (
            id_municipality, geometry, valid_from, valid_to
        ) VALUES (
            v_missing_id,
            ST_GeomFromText(
                'MULTIPOLYGON(((-42 -13,-41 -13,-41 -12,-42 -12,-42 -13)))',
                4674
            ),
            TIMESTAMP '1800-01-01',
            TIMESTAMP '1801-01-01'
        );
    EXCEPTION
        WHEN foreign_key_violation THEN
            GET STACKED DIAGNOSTICS v_constraint_name = CONSTRAINT_NAME;
            RAISE NOTICE 'IC-1 verified: missing municipality rejected (constraint: %)',
                v_constraint_name;
            RETURN;
    END;

    RAISE EXCEPTION 'IC-1 FAILED: state with nonexistent municipality was accepted';
END
$$;

-- ---------------------------------------------------------------------------
-- IC-2: Spatial type preservation
-- MR-3 / MR-5: EvolvingPolygon states use geometry(MultiPolygon, 4674).
-- Mechanism: PostGIS geometry-column type modifier.
-- Test: Point instead of MultiPolygon.
-- Expected: geometry-type incompatibility error 
-- ---------------------------------------------------------------------------
DO $$
DECLARE
    v_municipality_id INTEGER;
    v_message TEXT;
    v_sqlstate TEXT;
    v_rejected BOOLEAN := FALSE;
BEGIN
    SELECT id_municipality INTO v_municipality_id
    FROM omtg_eval.municipality
    ORDER BY id_municipality
    LIMIT 1;

    IF v_municipality_id IS NULL THEN
        RAISE EXCEPTION 'IC-2 requires at least one municipality';
    END IF;

    BEGIN
        INSERT INTO omtg_eval.municipality_state (
            id_municipality, geometry, valid_from, valid_to
        ) VALUES (
            v_municipality_id,
            ST_GeomFromText('POINT(-41 -12)', 4674),
            TIMESTAMP '1800-01-01',
            TIMESTAMP '1801-01-01'
        );
    EXCEPTION
        WHEN OTHERS THEN
            GET STACKED DIAGNOSTICS
                v_message = MESSAGE_TEXT,
                v_sqlstate = RETURNED_SQLSTATE;

            -- Do not count an unrelated database error as success.
            IF v_message ILIKE '%geometry type%'
               AND v_message ILIKE '%column type%' THEN
                v_rejected := TRUE;
                RAISE NOTICE
                    'IC-2 verified: Point rejected by MultiPolygon column (SQLSTATE %)',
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
-- MR-4 / MR-5: Each state requires a well-formed validity interval.
-- Mechanism: NOT NULL timestamps and CHECK (valid_from < valid_to).
-- Test: inverted interval with an ending instant before its beginning.
-- Expected: check_violation
-- ---------------------------------------------------------------------------
DO $$
DECLARE
    v_municipality_id INTEGER;
    v_constraint_name TEXT;
BEGIN
    SELECT id_municipality INTO v_municipality_id
    FROM omtg_eval.municipality
    ORDER BY id_municipality
    LIMIT 1;

    IF v_municipality_id IS NULL THEN
        RAISE EXCEPTION 'IC-3 requires at least one municipality';
    END IF;

    BEGIN
        INSERT INTO omtg_eval.municipality_state (
            id_municipality, geometry, valid_from, valid_to
        ) VALUES (
            v_municipality_id,
            ST_GeomFromText(
                'MULTIPOLYGON(((-42 -13,-41 -13,-41 -12,-42 -12,-42 -13)))',
                4674
            ),
            TIMESTAMP '1901-01-01',
            TIMESTAMP '1900-01-01'
        );
    EXCEPTION
        WHEN check_violation THEN
            GET STACKED DIAGNOSTICS v_constraint_name = CONSTRAINT_NAME;
            RAISE NOTICE 'IC-3 verified: inverted interval rejected (constraint: %)',
                v_constraint_name;
            RETURN;
    END;

    RAISE EXCEPTION 'IC-3 FAILED: inverted validity interval was accepted';
END
$$;

-- ---------------------------------------------------------------------------
-- IC-4: Geometric integrity
-- MR-3 / MR-5: Polygonal states must be valid, nonempty and have area > 0.
-- Mechanism: CHECK (ST_IsValid AND NOT ST_IsEmpty AND ST_Area > 0).
-- Test: a self-intersecting MultiPolygon (bow-tie ring), reproducing the invalid-ring condition evaluated in the historical municipality data.
-- Expected: check_violation 
-- ---------------------------------------------------------------------------
DO $$
DECLARE
    v_municipality_id INTEGER;
    v_invalid_geom geometry;
    v_constraint_name TEXT;
BEGIN
    SELECT id_municipality INTO v_municipality_id
    FROM omtg_eval.municipality
    ORDER BY id_municipality
    LIMIT 1;

    IF v_municipality_id IS NULL THEN
        RAISE EXCEPTION 'IC-4 requires at least one municipality';
    END IF;

    v_invalid_geom := ST_GeomFromText(
        'MULTIPOLYGON(((-42 -13,-40 -11,-42 -11,-40 -13,-42 -13)))',
        4674
    );

    IF ST_IsValid(v_invalid_geom) THEN
        RAISE EXCEPTION 'IC-4 test fixture is unexpectedly valid';
    END IF;

    BEGIN
        INSERT INTO omtg_eval.municipality_state (
            id_municipality, geometry, valid_from, valid_to
        ) VALUES (
            v_municipality_id,
            v_invalid_geom,
            TIMESTAMP '1800-01-01',
            TIMESTAMP '1801-01-01'
        );
    EXCEPTION
        WHEN check_violation THEN
            GET STACKED DIAGNOSTICS v_constraint_name = CONSTRAINT_NAME;
            RAISE NOTICE 'IC-4 verified: self-intersecting MultiPolygon rejected (constraint: %)',
                v_constraint_name;
            RETURN;
    END;

    RAISE EXCEPTION 'IC-4 FAILED: invalid MultiPolygon was accepted';
END
$$;

-- ---------------------------------------------------------------------------
-- IC-5: Temporal uniqueness
-- MR-4 / MR-5: Two states of one municipality cannot overlap in valid time.
-- Mechanism: GiST EXCLUDE on municipality id + tsrange overlap.
-- Test: repeat an existing object's valid interval.
-- Expected: exclusion_violation 
-- ---------------------------------------------------------------------------
DO $$
DECLARE
    v_municipality_id INTEGER;
    v_geometry geometry;
    v_valid_from TIMESTAMP;
    v_valid_to TIMESTAMP;
    v_constraint_name TEXT;
BEGIN
    SELECT id_municipality, geometry, valid_from, valid_to
      INTO v_municipality_id, v_geometry, v_valid_from, v_valid_to
      FROM omtg_eval.municipality_state
      ORDER BY id_state
      LIMIT 1;

    IF v_municipality_id IS NULL THEN
        RAISE EXCEPTION 'IC-5 requires at least one row in municipality_state';
    END IF;

    BEGIN
        INSERT INTO omtg_eval.municipality_state (
            id_municipality, geometry, valid_from, valid_to
        ) VALUES (
            v_municipality_id, v_geometry, v_valid_from, v_valid_to
        );
    EXCEPTION
        WHEN exclusion_violation THEN
            GET STACKED DIAGNOSTICS v_constraint_name = CONSTRAINT_NAME;
            RAISE NOTICE 'IC-5 verified: overlapping interval rejected (constraint: %)',
                v_constraint_name;
            RETURN;
    END;

    RAISE EXCEPTION 'IC-5 FAILED: overlapping temporal state was accepted';
END
$$;

-- ---------------------------------------------------------------------------
-- Read-only validation of the loaded historical states.
-- This repeats the dataset-level geometric and temporal consistency checks.
-- Expected for the evaluated cleaned dataset: all three error counts = 0.
-- ---------------------------------------------------------------------------
SELECT
    COUNT(*) AS total_states,
    COUNT(*) FILTER (
        WHERE valid_from >= valid_to
    ) AS invalid_intervals,
    COUNT(*) FILTER (
        WHERE NOT ST_IsValid(geometry) OR ST_IsEmpty(geometry)
    ) AS invalid_or_empty_geometries,
    COUNT(*) FILTER (
        WHERE ST_Area(geometry) <= 0
    ) AS zero_area_geometries
FROM omtg_eval.municipality_state;

-- MR-6 (temporal recoverability) is evaluated in 04_queries.sql.
-- ============================================================================
