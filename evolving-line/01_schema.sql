-- ============================================================
-- OMT-G Spatiotemporal Extension
-- Case study: EvolvingLine (Belo Horizonte paved road segments)
--
-- Conceptual mapping: RoadSegment (EvolvingLine = STemporal<Line>)
-- Mapping strategy: Alternative B (object table + states table)
-- Temporal model: valid-time, half-open intervals [from, to)
--                 NULL valid_to means an open-ended interval.
--
-- Mapping rules: MR-1 through MR-5
-- Integrity constraints: IC-1 through IC-5
-- Temporal retrieval (MR-6) is evaluated in 04_queries.sql.
--
-- ============================================================

CREATE EXTENSION IF NOT EXISTS postgis;
CREATE EXTENSION IF NOT EXISTS btree_gist;
CREATE SCHEMA IF NOT EXISTS omtg_eval;

-- ------------------------------------------------------------
-- Algorithm: Determine geometry type from the primitive
-- MR-3: EvolvingLine -> LineString, SRID 31983
-- ------------------------------------------------------------

-- ------------------------------------------------------------
-- Algorithm: Create the geographic object table (T_C)
-- MR-1: Mapping the georeferenced class
-- Each road segment has a persistent identity, independently of the number of geometric states recorded for it.
-- source_pav_id identifies the segment in the source data.
-- ------------------------------------------------------------
CREATE TABLE omtg_eval.road_segment (
    id_segment INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    source_pav_id TEXT NOT NULL UNIQUE
);

-- ------------------------------------------------------------
-- Algorithm: Create the temporal geometric states table (T_S)
-- MR-2: Separate states table associated with the object
-- MR-3: Geometry typed as LineString with SRID 31983
-- MR-4: Valid-time interval [valid_from, valid_to)
-- MR-5: Preserve integrity constraints IC-1 through IC-5
-- ------------------------------------------------------------
CREATE TABLE omtg_eval.road_state (
    id_state BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    -- IC-1: Identity preservation
    id_segment INTEGER NOT NULL
        REFERENCES omtg_eval.road_segment (id_segment),

    -- IC-2: Spatial type preservation
    geometry geometry(LineString, 31983) NOT NULL,

    -- IC-3: Well-defined validity intervals
    -- Open-ended states use valid_to = NULL.
    valid_from TIMESTAMP NOT NULL,
    valid_to TIMESTAMP,
    CONSTRAINT road_state_valid_interval
        CHECK (valid_to IS NULL OR valid_from < valid_to),

    -- IC-4: Geometric integrity
    -- A state must contain a nonempty, valid line of positive length.
    CONSTRAINT road_state_valid_geometry
        CHECK (
            ST_IsValid(geometry)
            AND NOT ST_IsEmpty(geometry)
            AND ST_Length(geometry) > 0
        ),

    -- IC-5: Temporal uniqueness
    -- No two states of the same segment can be valid simultaneously. Adjacent [start, end) intervals are allowed.
    -- A NULL valid_to is treated as an unbounded upper limit.
    CONSTRAINT road_state_no_time_overlap
        EXCLUDE USING gist (
            id_segment WITH =,
            tsrange(valid_from, valid_to, '[)') WITH &&
        )
);

-- ------------------------------------------------------------
-- MR-6: The id_segment, valid_from and valid_to attributes support retrieval of the state valid at an instant and retrieval of states overlapping a requested interval.
-- These queries are shown in 04_queries.sql.
-- ============================================================
