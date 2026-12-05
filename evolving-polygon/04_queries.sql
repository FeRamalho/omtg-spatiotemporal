-- ============================================================================
-- OMT-G Spatiotemporal Extension
-- Case study: EvolvingPolygon (historical Brazilian municipal boundaries)
--
-- Queries corresponding to the previously evaluated EvolvingPolygon case.
-- Prerequisites: execute 01_schema.sql and 02_import.sql.
-- Municipality: Xique-Xique, source_code = 2933604.
-- Source geometries: MultiPolygon, EPSG:4674 (SIRGAS 2000).
-- Time model: valid time, half-open intervals [valid_from, valid_to).
--
-- MR-6: Preservation of temporal recoverability
-- GR-3: Representation and retrieval of spatial evolution
-- GR-4: Temporal retrieval (instant and interval)
-- GR-5: Spatial operations on temporal geometric states
-- GR-6: Spatiotemporal operations and predicates
-- GR-7: Temporal ordering
-- ============================================================================

-- ---------------------------------------------------------------------------
-- Query 1: Retrieve the municipality's boundary state valid at one instant.
-- MR-6 / GR-4: Point-in-time retrieval using a half-open validity interval.
-- GR-5: Inspect polygon components and calculate area in km^2.
--
-- Municipality: Xique-Xique (2933604).
-- Requested instant: 1991-07-01.
-- Expected: one state, valid from 1991, with 2 polygonal components and an area of approximately 5,967.61 km^2.
-- ---------------------------------------------------------------------------
SELECT
    m.source_code,
    s.valid_from,
    s.valid_to,
    ST_NumGeometries(s.geometry) AS polygon_components,
    ROUND((ST_Area(s.geometry::geography) / 1000000)::numeric, 2)
        AS area_km2
FROM omtg_eval.municipality AS m
JOIN omtg_eval.municipality_state AS s
  ON s.id_municipality = m.id_municipality
WHERE m.source_code = 2933604
  AND tsrange(s.valid_from, s.valid_to, '[)')
      @> TIMESTAMP '1991-07-01'
ORDER BY s.valid_from;

-- ---------------------------------------------------------------------------
-- Query 2: Retrieve states overlapping a selected historical interval.
-- MR-6 / GR-4: Interval-based temporal retrieval.
-- GR-5: Calculate the area of each stored boundary geometry.
-- GR-7: Return states ordered by their validity start.
--
-- Requested interval: [1991-01-01, 2016-01-01).
-- Expected: 4 states beginning in 1991, 2000, 2010 and 2013,
-- with respective areas of approximately 5,967.61, 5,669.33,
-- 5,502.33 and 5,200.81 km^2.
-- ---------------------------------------------------------------------------
SELECT
    m.source_code,
    s.valid_from,
    s.valid_to,
    ROUND((ST_Area(s.geometry::geography) / 1000000)::numeric, 2)
        AS area_km2
FROM omtg_eval.municipality AS m
JOIN omtg_eval.municipality_state AS s
  ON s.id_municipality = m.id_municipality
WHERE m.source_code = 2933604
  AND tsrange(s.valid_from, s.valid_to, '[)')
      && tsrange(
          TIMESTAMP '1991-01-01',
          TIMESTAMP '2016-01-01',
          '[)'
      )
ORDER BY s.valid_from;

-- ---------------------------------------------------------------------------
-- Query 3: Compare successive recorded municipal boundary geometries.
-- MR-6 / GR-3: Retrieve successive geometric states of one municipality.
-- GR-5: Compare geometries with ST_Equals and calculate their areas.
-- GR-7: Use LAG ordered by valid_from to identify consecutive states.
--
-- This is the query used for the article's reported comparison result.
-- Expected: 3 geometrically different consecutive state pairs:
--   1991 -> 2000: 5,967.61 -> 5,669.33 km^2
--   2000 -> 2010: 5,669.33 -> 5,502.33 km^2
--   2010 -> 2013: 5,502.33 -> 5,200.81 km^2
-- ---------------------------------------------------------------------------
WITH historical_states AS (
    SELECT
        m.source_code,
        s.valid_from,
        s.geometry,
        LAG(s.valid_from) OVER (
            PARTITION BY m.id_municipality
            ORDER BY s.valid_from
        ) AS previous_date,
        LAG(s.geometry) OVER (
            PARTITION BY m.id_municipality
            ORDER BY s.valid_from
        ) AS previous_geometry
    FROM omtg_eval.municipality AS m
    JOIN omtg_eval.municipality_state AS s
      ON m.id_municipality = s.id_municipality
    WHERE m.source_code = 2933604
      AND s.valid_from < TIMESTAMP '2016-01-01'
      AND s.valid_to > TIMESTAMP '1991-01-01'
)
SELECT
    source_code,
    previous_date,
    valid_from,
    ROUND(
        (ST_Area(previous_geometry::geography) / 1000000)::numeric, 2
    ) AS previous_area_km2,
    ROUND(
        (ST_Area(geometry::geography) / 1000000)::numeric, 2
    ) AS current_area_km2
FROM historical_states
WHERE previous_geometry IS NOT NULL
  AND NOT ST_Equals(previous_geometry, geometry)
ORDER BY valid_from;

-- ---------------------------------------------------------------------------
-- Query 4: Combine a temporal restriction with a spatial comparison against
-- the municipality boundary valid in 1991.
-- MR-6 / GR-4: Retrieve historical states overlapping the requested period.
-- GR-5: Apply ST_Intersects and ST_Intersection to polygonal states.
-- GR-6: Combine spatial and temporal conditions in the same query.
-- GR-7: Return states chronologically.
--
-- Spatial reference: geometry valid at 1991-07-01 for Xique-Xique.
-- Requested interval: [1991-01-01, 2016-01-01).
-- Expected: 4 intersecting states, with intersection areas of approximately 5,967.61, 5,647.80, 5,454.88 and 5,143.46 km^2.
-- The last value corresponds to the state beginning in 2013 and valid through the inclusive source year 2015.
-- ---------------------------------------------------------------------------
WITH reference_geometry AS (
    SELECT s.geometry
    FROM omtg_eval.municipality AS m
    JOIN omtg_eval.municipality_state AS s
      ON s.id_municipality = m.id_municipality
    WHERE m.source_code = 2933604
      AND tsrange(s.valid_from, s.valid_to, '[)')
          @> TIMESTAMP '1991-07-01'
)
SELECT
    m.source_code,
    s.valid_from,
    s.valid_to,
    ROUND(
        (ST_Area(ST_Intersection(s.geometry, r.geometry)::geography)
         / 1000000)::numeric,
        2
    ) AS intersection_area_km2
FROM omtg_eval.municipality AS m
JOIN omtg_eval.municipality_state AS s
  ON s.id_municipality = m.id_municipality
CROSS JOIN reference_geometry AS r
WHERE m.source_code = 2933604
  AND tsrange(s.valid_from, s.valid_to, '[)')
      && tsrange(
          TIMESTAMP '1991-01-01',
          TIMESTAMP '2016-01-01',
          '[)'
      )
  AND ST_Intersects(s.geometry, r.geometry)
ORDER BY s.valid_from;

