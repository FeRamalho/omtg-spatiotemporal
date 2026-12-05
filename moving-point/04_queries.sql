-- ============================================================================
-- OMT-G Spatiotemporal Extension
-- Case study: MovingPoint (Curitiba bus GPS observations)
--
-- Evaluated SQL queries for the MovingPoint case study.
-- Prerequisites: execute 01_schema.sql and 02_import.sql.
-- Dataset: Curitiba bus observations recorded on July 14, 2026.
-- Vehicle used in the evaluation: BB309.
--
-- MR-6: Preservation of temporal recoverability
-- GR-4: Temporal retrieval
-- GR-5: Spatial operations on temporal states
-- GR-6: Spatiotemporal operations and predicates
-- GR-7: Temporal ordering
--
-- Valid-time semantics: discrete recorded instants (valid_at).
-- No continuous trajectories or interpolation between observations.
-- ============================================================================

-- ---------------------------------------------------------------------------
-- Query 1: Retrieve recorded positions in a given time interval.
-- MR-6 / GR-4: Retrieve temporal states for an object.
-- GR-7: Return states in chronological order.
--
-- Time interval: [2026-07-14 09:35:00, 2026-07-14 09:40:00)
-- Expected result on the evaluated dataset: 19 rows.
-- ---------------------------------------------------------------------------
SELECT
    b.vehicle_code,
    s.valid_at,
    ST_AsText(s.geometry) AS position
FROM omtg_eval.bus AS b
JOIN omtg_eval.bus_state AS s
    ON b.id_bus = s.id_bus
WHERE b.vehicle_code = 'BB309'
  AND s.valid_at >= TIMESTAMP '2026-07-14 09:35:00'
  AND s.valid_at <  TIMESTAMP '2026-07-14 09:40:00'
ORDER BY s.valid_at;

-- ---------------------------------------------------------------------------
-- Query 2: Retrieve recorded positions subject to temporal and spatial filters.
-- MR-6 / GR-4: Temporal retrieval of known states.
-- GR-5: Apply the spatial predicate ST_Intersects to recorded Point states.
-- GR-6: Combine temporal and spatial conditions.
-- GR-7: Return the matching states in chronological order.
--
-- Time interval: [2026-07-14 09:35:00, 2026-07-14 09:40:00)
-- Spatial envelope: lon [-49.250, -49.244], lat [-25.402, -25.398]
-- Spatial reference system: EPSG:4326.
-- Expected result on the evaluated dataset: 9 rows.
-- ---------------------------------------------------------------------------
SELECT
    b.vehicle_code,
    s.valid_at,
    ST_AsText(s.geometry) AS position
FROM omtg_eval.bus AS b
JOIN omtg_eval.bus_state AS s
    ON b.id_bus = s.id_bus
WHERE b.vehicle_code = 'BB309'
  AND s.valid_at >= TIMESTAMP '2026-07-14 09:35:00'
  AND s.valid_at <  TIMESTAMP '2026-07-14 09:40:00'
  AND ST_Intersects(
      s.geometry,
      ST_MakeEnvelope(-49.250, -25.402, -49.244, -25.398, 4326)
  )
ORDER BY s.valid_at;

