-- ============================================================================
-- OMT-G Spatiotemporal Extension
-- Case study: EvolvingPolygon (historical Brazilian municipal boundaries)
--
-- Conceptual mapping: Municipality (EvolvingPolygon = STemporal<Polygon>)
-- Mapping strategy: Alternative B (object table + states table)
-- Temporal model: valid time, half-open intervals [valid_from, valid_to)
-- Physical geometry: MultiPolygon, EPSG:4674 (SIRGAS 2000)
--
-- Mapping rules: MR-1 through MR-5
-- Integrity constraints: IC-1 through IC-5
-- Temporal recoverability (MR-6) is tested in 04_queries.sql.
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS postgis;
CREATE EXTENSION IF NOT EXISTS btree_gist;
CREATE SCHEMA IF NOT EXISTS omtg_eval;

-- ---------------------------------------------------------------------------
-- Algorithm: Determine geometry type from the conceptual primitive
-- MR-3: EvolvingPolygon -> a compatible polygonal physical type.
-- ---------------------------------------------------------------------------

-- ---------------------------------------------------------------------------
-- Algorithm: Create the geographic object table (T_C)
-- MR-1: Mapping the georeferenced class
-- source_code: identifier of the municipality in the historical dataset.
-- ---------------------------------------------------------------------------
CREATE TABLE omtg_eval.municipality (
    id_municipality INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    source_code BIGINT NOT NULL UNIQUE
);

-- ---------------------------------------------------------------------------
-- Algorithm: Create the temporal geometric states table (T_S)
-- MR-2: Map temporal states to a separate table with an object reference.
-- MR-3: Preserve the polygonal spatial type and source SRID.
-- MR-4: Represent validity using half-open [start, end) intervals.
-- MR-5: Implement the integrity constraints IC-1 through IC-5.
-- ---------------------------------------------------------------------------
CREATE TABLE omtg_eval.municipality_state (
    id_state BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    -- IC-1: Identity preservation
    -- A temporal state must belong to an existing municipality.
    id_municipality INTEGER NOT NULL
        REFERENCES omtg_eval.municipality (id_municipality),

    -- IC-2: Spatial type preservation
    -- The conceptual EvolvingPolygon is implemented as MultiPolygon here.
    geometry geometry(MultiPolygon, 4674) NOT NULL,

    -- IC-3: Valid-time consistency
    -- Both bounds are known in this case study. The original inclusive final year must be converted to an exclusive bound on import.
    valid_from TIMESTAMP NOT NULL,
    valid_to TIMESTAMP NOT NULL,
    CONSTRAINT municipality_state_valid_interval
        CHECK (valid_from < valid_to),

    -- IC-4: Geometric integrity
    -- No invalid, empty, or zero-area polygonal state is accepted.
    -- ST_Area > 0 verifies nonzero area
    CONSTRAINT municipality_state_valid_geometry
        CHECK (
            ST_IsValid(geometry)
            AND NOT ST_IsEmpty(geometry)
            AND ST_Area(geometry) > 0
        ),

    -- IC-5: Temporal uniqueness
    -- Two states of the same municipality must not overlap in valid time.
    -- Half-open intervals allow adjacent successive states.
    CONSTRAINT municipality_state_no_overlap
        EXCLUDE USING gist (
            id_municipality WITH =,
            tsrange(valid_from, valid_to, '[)') WITH &&
        )
);

-- ---------------------------------------------------------------------------
-- MR-6: Temporal recoverability
-- The id_municipality + valid_from/valid_to structure supports retrieving the state valid at a given instant or states overlapping a period.
-- See evolving-polygon/04_queries.sql for evaluated SQL queries.
-- ============================================================================
