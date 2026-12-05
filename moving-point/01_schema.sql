-- ============================================================
-- OMT-G Spatiotemporal Extension
-- Case study: MovingPoint (Curitiba bus GPS observations)
--
-- Conceptual mapping: Bus (MovingPoint = STemporal<Point>)
-- Mapping strategy: Alternative B (object table + states table)
-- Temporal model: valid-time instants; no interpolation
--
-- Mapping rules: MR-1 through MR-5
-- Integrity constraints: IC-1 through IC-5
-- Temporal retrieval (MR-6) is demonstrated in 04_queries.sql.
-- ============================================================

-- Prerequisites: PostgreSQL with PostGIS installed.
CREATE EXTENSION IF NOT EXISTS postgis;
CREATE SCHEMA IF NOT EXISTS omtg_eval;

-- ------------------------------------------------------------
-- Algorithm: Determine the spatial representation type
-- Primitive: MovingPoint -> Point (SRID 4326)
-- MR-3: Mapping the geographic type
-- ------------------------------------------------------------

-- ------------------------------------------------------------
-- Algorithm: Create the geographic object table (T_C)
-- MR-1: Mapping the georeferenced class
-- Each bus has a persistent identity and non-temporal data.
-- ------------------------------------------------------------
CREATE TABLE omtg_eval.bus (
    id_bus INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    vehicle_code TEXT NOT NULL UNIQUE
);

-- ------------------------------------------------------------
-- Algorithm: Create the geometric states table (T_S)
-- MR-2: Mapping the spatiotemporal representation
-- MR-3: Mapping the geographic type
-- MR-4: Mapping the valid time
-- IC-1: Identity preservation -> non-null foreign key
-- IC-2: Spatial type preservation -> Point geometry, SRID 4326
-- IC-3: Valid time -> non-null timestamp for each observation
-- ------------------------------------------------------------
CREATE TABLE omtg_eval.bus_state (
    id_state BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    id_bus INTEGER NOT NULL
        REFERENCES omtg_eval.bus (id_bus),

    geometry geometry(Point, 4326) NOT NULL,
    valid_at TIMESTAMP NOT NULL,

    -- MR-5 / IC-4: Geometric integrity
    CONSTRAINT bus_state_geometry_valid
        CHECK (ST_IsValid(geometry)),

    -- MR-5 / IC-5: Temporal uniqueness
    -- A bus cannot have two states at the same valid instant.
    CONSTRAINT bus_state_unique_object_instant
        UNIQUE (id_bus, valid_at)
);

-- MR-6: Temporal recoverability is supported by the id_bus and valid_at columns and evaluated in 04_queries.sql.

-- NOTE: This script reproduces the previously evaluated ST_IsValid-based IC-4. To reject POINT EMPTY explicitly, add a NOT ST_IsEmpty(geometry) check and test it before describing that stronger constraint as evaluated.
-- This script only defines the schema. Run 02_import.sql to load the case-study data.
