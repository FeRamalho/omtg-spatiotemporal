-- ============================================================================
-- OMT-G Spatiotemporal Extension
-- Case study: EvolvingLine (Belo Horizonte paved road segments)
--
-- Evaluation queries corresponding to the previously tested EvolvingLine case.
-- Prerequisites: execute 01_schema.sql and 02_import.sql.
-- Road segment: source ID_PAV = 101322 (source ID_BASE_TRECHO = 61745).
-- Source snapshots: June 2022, July 2022, August 2023.
--
-- MR-6: Preservation of temporal recoverability
-- GR-3: Representation and retrieval of spatial evolution
-- GR-4: Temporal retrieval (instant and interval)
-- GR-5: Spatial operations on temporal geometric states
-- GR-6: Spatiotemporal operations and predicates
-- GR-7: Temporal ordering
--
-- Time model: valid-time, half-open intervals [valid_from, valid_to).
-- NULL valid_to denotes an open-ended interval.
-- ============================================================================

-- ---------------------------------------------------------------------------
-- Query 1: Inspect the historical geometric states of one road segment.
-- MR-6 / GR-3: Retrieve its recorded evolution.
-- GR-5: Apply ST_NPoints and ST_Length to each temporal geometry.
-- GR-7: Order the states by their validity start.
--
-- Expected result: three states, with respectively:
--   valid_from       vertices   length_m
--   2022-06-01        15        261.87
--   2022-07-01         4         90.58
--   2023-08-01         4         86.78
-- ---------------------------------------------------------------------------
SELECT
    r.source_pav_id,
    s.valid_from,
    s.valid_to,
    ST_NPoints(s.geometry) AS vertices,
    ROUND(ST_Length(s.geometry)::numeric, 2) AS length_m
FROM omtg_eval.road_segment AS r
JOIN omtg_eval.road_state AS s
    ON r.id_segment = s.id_segment
WHERE r.source_pav_id = '101322'
ORDER BY s.valid_from;

-- ---------------------------------------------------------------------------
-- Query 2: Retrieve the geometry valid at a specified instant.
-- MR-6 / GR-4: Point-in-time retrieval of a recorded state.
-- GR-5: Inspect its geometric properties.
--
-- Instant: 2022-06-15 (within [2022-06-01, 2022-07-01)).
-- Expected result: one state (15 vertices; length 261.87 m).
-- ---------------------------------------------------------------------------
SELECT
    r.source_pav_id,
    s.valid_from,
    s.valid_to,
    ST_NPoints(s.geometry) AS vertices,
    ROUND(ST_Length(s.geometry)::numeric, 2) AS length_m,
    ST_AsText(s.geometry) AS geometry
FROM omtg_eval.road_segment AS r
JOIN omtg_eval.road_state AS s
    ON r.id_segment = s.id_segment
WHERE r.source_pav_id = '101322'
  AND tsrange(s.valid_from, s.valid_to, '[)')
      @> TIMESTAMP '2022-06-15'
ORDER BY s.valid_from;

-- ---------------------------------------------------------------------------
-- Query 3: Retrieve all states overlapping a requested time interval.
-- MR-6 / GR-4: Interval-based temporal retrieval.
-- GR-7: Return overlapping states in chronological order.
--
-- Requested interval: [2022-06-15, 2023-09-01).
-- Expected result: all three recorded states.
-- ---------------------------------------------------------------------------
SELECT
    r.source_pav_id,
    s.valid_from,
    s.valid_to,
    ST_NPoints(s.geometry) AS vertices,
    ROUND(ST_Length(s.geometry)::numeric, 2) AS length_m
FROM omtg_eval.road_segment AS r
JOIN omtg_eval.road_state AS s
    ON r.id_segment = s.id_segment
WHERE r.source_pav_id = '101322'
  AND tsrange(s.valid_from, s.valid_to, '[)')
      && tsrange(
          TIMESTAMP '2022-06-15',
          TIMESTAMP '2023-09-01',
          '[)'
      )
ORDER BY s.valid_from;

-- ---------------------------------------------------------------------------
-- Query 4: Combine validity overlap with a spatial intersection predicate.
-- MR-6 / GR-4: Restrict states to the requested temporal interval.
-- GR-5: Apply ST_Intersects to the recorded LineString geometries.
-- GR-6: Combine temporal and spatial predicates.
-- GR-7: Return matching states in chronological order.
--
-- Spatial rectangle used in the original evaluation:
--   xmin=606480, ymin=7795495, xmax=606550, ymax=7795600
--   SRID=31983.
-- Requested interval: [2022-06-15, 2023-09-01).
-- Expected result: all three states of segment 101322.
-- ---------------------------------------------------------------------------
SELECT
    r.source_pav_id,
    s.valid_from,
    s.valid_to,
    ST_NPoints(s.geometry) AS vertices,
    ROUND(ST_Length(s.geometry)::numeric, 2) AS length_m
FROM omtg_eval.road_segment AS r
JOIN omtg_eval.road_state AS s
    ON r.id_segment = s.id_segment
WHERE r.source_pav_id = '101322'
  AND tsrange(s.valid_from, s.valid_to, '[)')
      && tsrange(
          TIMESTAMP '2022-06-15',
          TIMESTAMP '2023-09-01',
          '[)'
      )
  AND ST_Intersects(
      s.geometry,
      ST_MakeEnvelope(606480, 7795495, 606550, 7795600, 31983)
  )
ORDER BY s.valid_from;

