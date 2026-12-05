-- ============================================================================
-- OMT-G Spatiotemporal Extension
-- Case study: MovingPoint (Curitiba bus GPS observations)
--
-- MR-5: Preservation of integrity constraints (IC-1 through IC-5)
-- Algorithm: Validation of the constraints installed by 01_schema.sql
--
-- Based on the integrity checks performed in the original evaluation.
-- The exact historical SQL text was not retained: the DO blocks below reproduce the tested failure conditions. 
-- IC-4 was checked against imported geometries and the installed constraint; no explicit IC-4 rejection INSERT was performed for MovingPoint in the original evaluation.
--
-- Prerequisites: run 01_schema.sql and 02_import.sql beforehand.
-- The DO blocks catch EXPECTED errors.
-- ============================================================================

-- ---------------------------------------------------------------------------
-- IC-1: Identity preservation
-- MR-2 / MR-5: A state must reference an existing bus.
-- Algorithm: Foreign key bus_state.id_bus -> bus.id_bus.
-- Expected: foreign_key_violation 
-- ---------------------------------------------------------------------------
DO $$
DECLARE
    v_invalid_bus_id INTEGER;
BEGIN
    -- Select an identifier not present in the object table.
    SELECT COALESCE(MIN(id_bus), 0) - 1
      INTO v_invalid_bus_id
      FROM omtg_eval.bus;

    BEGIN
        INSERT INTO omtg_eval.bus_state (id_bus, geometry, valid_at)
        VALUES (
            v_invalid_bus_id,
            ST_SetSRID(ST_MakePoint(-49.27, -25.43), 4326),
            TIMESTAMP '2026-07-14 12:00:00'
        );
    EXCEPTION
        WHEN foreign_key_violation THEN
            RAISE NOTICE 'IC-1 verified: invalid reference rejected';
            RETURN;
    END;

    RAISE EXCEPTION 'IC-1 FAILED: a state with a nonexistent bus was accepted';
END
$$;

-- ---------------------------------------------------------------------------
-- IC-2: Spatial type preservation
-- MR-3 / MR-5: A MovingPoint state must contain geometry(Point, 4326).
-- Algorithm: Geometry typmod in the states table.
-- Expected: a LineString is rejected as incompatible with Point.
-- ---------------------------------------------------------------------------
DO $$
DECLARE
    v_bus_id INTEGER;
    v_error_message TEXT;
    v_error_code TEXT;
    v_rejected BOOLEAN := FALSE;
BEGIN
    SELECT id_bus INTO v_bus_id
    FROM omtg_eval.bus
    ORDER BY id_bus
    LIMIT 1;

    IF v_bus_id IS NULL THEN
        RAISE EXCEPTION 'IC-2 test requires a bus in omtg_eval.bus';
    END IF;

    BEGIN
        INSERT INTO omtg_eval.bus_state (id_bus, geometry, valid_at)
        VALUES (
            v_bus_id,
            ST_GeomFromText('LINESTRING(-49.27 -25.43, -49.28 -25.44)', 4326),
            TIMESTAMP '2026-07-14 12:00:00'
        );
    EXCEPTION
        WHEN OTHERS THEN
            GET STACKED DIAGNOSTICS
                v_error_code = RETURNED_SQLSTATE,
                v_error_message = MESSAGE_TEXT;
            -- Do not treat an unrelated error as proof of IC-2.
            IF v_error_message ILIKE '%geometry type%'
               AND v_error_message ILIKE '%column type%' THEN
                v_rejected := TRUE;
                RAISE NOTICE 'IC-2 verified: incompatible geometry rejected (SQLSTATE %)', v_error_code;
            ELSE
                RAISE;
            END IF;
    END;

    IF NOT v_rejected THEN
        RAISE EXCEPTION 'IC-2 FAILED: a LineString was accepted in a Point column';
    END IF;
END
$$;

-- ---------------------------------------------------------------------------
-- IC-3: Valid time
-- MR-4 / MR-5: MovingPoint uses a required valid-time instant (valid_at).
-- Algorithm: valid_at TIMESTAMP NOT NULL.
-- Expected: not_null_violation 
-- ---------------------------------------------------------------------------
DO $$
DECLARE
    v_bus_id INTEGER;
BEGIN
    SELECT id_bus INTO v_bus_id
    FROM omtg_eval.bus
    ORDER BY id_bus
    LIMIT 1;

    IF v_bus_id IS NULL THEN
        RAISE EXCEPTION 'IC-3 test requires a bus in omtg_eval.bus';
    END IF;

    BEGIN
        INSERT INTO omtg_eval.bus_state (id_bus, geometry, valid_at)
        VALUES (
            v_bus_id,
            ST_SetSRID(ST_MakePoint(-49.27, -25.43), 4326),
            NULL
        );
    EXCEPTION
        WHEN not_null_violation THEN
            RAISE NOTICE 'IC-3 verified: NULL valid-time instant rejected';
            RETURN;
    END;

    RAISE EXCEPTION 'IC-3 FAILED: a state without valid_at was accepted';
END
$$;

-- ---------------------------------------------------------------------------
-- IC-4: Geometric integrity
-- MR-3 / MR-5: Imported geometries must satisfy the installed geometry rule.
-- Algorithm: CHECK (ST_IsValid(geometry)).
--
-- The MovingPoint evaluation validated stored Point geometries
-- and confirmed the presence of the CHECK. Unlike the line/polygon cases, no rejection test is claimed here.
-- ---------------------------------------------------------------------------
SELECT
    COUNT(*) AS total_states,
    COUNT(*) FILTER (WHERE NOT ST_IsValid(geometry)) AS invalid_geometries
FROM omtg_eval.bus_state;

SELECT
    c.conname AS constraint_name,
    pg_get_constraintdef(c.oid) AS definition
FROM pg_constraint AS c
JOIN pg_class AS t ON t.oid = c.conrelid
JOIN pg_namespace AS n ON n.oid = t.relnamespace
WHERE n.nspname = 'omtg_eval'
  AND t.relname = 'bus_state'
  AND c.conname = 'bus_state_geometry_valid';


-- ---------------------------------------------------------------------------
-- IC-5: Temporal uniqueness
-- MR-4 / MR-5: At most one geometric state per bus and valid_at instant.
-- Algorithm: UNIQUE (id_bus, valid_at).
-- Expected: unique_violation 
-- ---------------------------------------------------------------------------
DO $$
DECLARE
    v_bus_id INTEGER;
    v_valid_at TIMESTAMP;
    v_geometry geometry;
BEGIN
    SELECT id_bus, valid_at, geometry
      INTO v_bus_id, v_valid_at, v_geometry
      FROM omtg_eval.bus_state
      ORDER BY id_state
      LIMIT 1;

    IF v_bus_id IS NULL THEN
        RAISE EXCEPTION 'IC-5 test requires a state in omtg_eval.bus_state';
    END IF;

    BEGIN
        INSERT INTO omtg_eval.bus_state (id_bus, geometry, valid_at)
        VALUES (v_bus_id, v_geometry, v_valid_at);
    EXCEPTION
        WHEN unique_violation THEN
            RAISE NOTICE 'IC-5 verified: duplicate rejected';
            RETURN;
    END;

    RAISE EXCEPTION 'IC-5 FAILED: duplicate bus/instant state was accepted';
END
$$;

-- Read-only IC-5 verification used in the evaluation:
-- Expected: no rows.
SELECT id_bus, valid_at, COUNT(*) AS state_count
FROM omtg_eval.bus_state
GROUP BY id_bus, valid_at
HAVING COUNT(*) > 1;
