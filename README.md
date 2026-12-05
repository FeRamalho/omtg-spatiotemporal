# OMT-G Spatiotemporal Extension

SQL schemas, integrity-constraint tests, and temporal/spatiotemporal queries supporting the case studies of an extension to the **OMT-G conceptual data model** for the temporal evolution of geographic geometries.

The extension introduces the generic **`STemporal<T>`** constructor and three derived primitives:

| Primitive | Case study | Stored geometry | Valid-time representation |
| --- | --- | --- | --- |
| `MovingPoint` | Bus positions in Curitiba, Brazil | `Point` (EPSG:4326) | Recorded instants (`valid_at`) |
| `EvolvingLine` | Paved road segments in Belo Horizonte, Brazil | `LineString` (EPSG:31983) | Half-open intervals (`valid_from`, `valid_to`) |
| `EvolvingPolygon` | Historical municipal boundaries in Brazil | `MultiPolygon` (EPSG:4674) | Half-open intervals (`valid_from`, `valid_to`) |

**Scope:** valid time and discrete recorded geometric states. The scripts do not interpolate geometries between observations, infer the exact dates of real-world changes, or implement an automatic conceptual-model-to-SQL generator.

## Repository structure

```text
omtg-spatiotemporal/
├── README.md
├── moving-point/
│   ├── 01_schema.sql
│   ├── 02_import.sql
│   ├── 03_constraints_tests.sql
│   └── 04_queries.sql
├── evolving-line/
│   ├── 01_schema.sql
│   ├── 02_import.sql
│   ├── 03_constraints_tests.sql
│   └── 04_queries.sql
└── evolving-polygon/
    ├── 01_schema.sql
    ├── 02_import.sql
    ├── 03_constraints_tests.sql
    └── 04_queries.sql
```

Each case study applies **Alternative B** of the mapping strategy: a table for persistent geographic objects (`T_C`) and a separate table for their temporal geometric states (`T_S`).

| File | Purpose |
| --- | --- |
| `01_schema.sql` | Define the two tables, their spatial/temporal columns, and integrity constraints |
| `02_import.sql` | Load the case-study objects and states from **previously staged** source data |
| `03_constraints_tests.sql` | Exercise the IC-1–IC-5 integrity checks, including expected insertion failures |
| `04_queries.sql` | Retrieve and compare recorded states through temporal and spatial SQL queries |

## Requirements

- PostgreSQL with the **PostGIS** extension installed.
- The PostgreSQL **`btree_gist`** extension for the interval-exclusion constraints used by `EvolvingLine` and `EvolvingPolygon`.
- The corresponding source/staging tables already loaded, as described below.

The scripts use the shared `omtg_eval` schema and are intended for execution against **new, empty destination tables**. They do not drop existing tables. Run each `01_schema.sql` only once in a given database.

## Data sources and staging prerequisites

The repository does **not** redistribute the original datasets, and the SQL files do **not** perform the initial ingestion of the source files into PostgreSQL. These upstream tables must exist before running `02_import.sql`.

### MovingPoint — Curitiba buses

- **Official source:** [URBS — Transporte Coletivo de Curitiba](https://dadosabertos.curitiba.pr.gov.br/conjuntodado/detalhe?chave=CA40F13B-EF61-472B-810F-DD705F85FD2E).
- **Historical archive:** [C3SL/UFPR — Curitiba URBS](https://dadosabertos.c3sl.ufpr.br/curitibaurbs/).
- **Evaluated observations:** July 14, 2026.
- **Required staging table:** `public.observation`, containing at least `id`, `vehicle_id`, `instant`, and `geom` (PostGIS `Point`, EPSG:4326).

`02_import.sql` groups observations by vehicle and instant, excludes combinations with conflicting geometries, selects one observation per consistent combination, and inserts the objects into `omtg_eval.bus` and their geometric states into `omtg_eval.bus_state`.

The evaluated dataset yielded **846 bus objects** and **2,365,066 states** after the preparation described in the script. These counts depend on using the same staged input.

### EvolvingLine — Belo Horizonte paved road segments

- **Official source:** [Prefeitura de Belo Horizonte / PRODABEL — Trecho com Pavimentação](https://dados.pbh.gov.br/dataset/trecho-com-pavimentacao-3).
- **Required staging tables:** `public.pav2206`, `public.pav2207`, and `public.pav2308`, each containing at least `"ID_PAV"` and `"GEOMETRIA"`.
- **Source geometry:** `LineString` coordinates in EPSG:31983 (the original staged geometries used in the experiment had SRID 0).

`02_import.sql` combines the three cartographic versions and assigns their validity intervals:

| Source | `valid_from` | `valid_to` |
| --- | --- | --- |
| `pav2206` | `2022-06-01` | `2022-07-01` |
| `pav2207` | `2022-07-01` | `2023-08-01` |
| `pav2308` | `2023-08-01` | `NULL` (open-ended) |

The import deduplicates **object identifiers**, not the temporal state records. The evaluated input yielded **56,049 road-segment objects** and **166,896 states**.


### EvolvingPolygon — historical Brazilian municipalities

- **Original geographic-data producer:** [IBGE — Evolução da Divisão Territorial do Brasil](https://www.ibge.gov.br/geociencias/organizacao-do-territorio/estrutura-territorial/15771-evolucao-da-divisao-territorial-do-brasil.html).
- **Related historical-data modeling work:** [Ramalho and Davis, *Modeling the Spatiotemporal Evolution of Brazil* (2024)](https://doi.org/10.5753/jidm.2024.3327).
- **Required prepared source:** `omtg_eval.municipality_prepared`, with columns `codigo`, `geom`, `begin_date`, `expiration_date`, and `state_key`.
- **Source geometry:** already prepared `MultiPolygon` geometries in EPSG:4674.

**Important:** Following the scope chosen for the repository, `02_import.sql` assumes that `municipality_prepared` already contains cleaned, reconciled states. **The preprocessing procedure that creates this view is not included.**

The script creates one persistent object per municipal code and converts **inclusive source years** into **half-open timestamp intervals**. For example, 2013–2015 is stored as `[2013-01-01, 2016-01-01)`. The previously evaluated prepared dataset contained **5,883 municipality objects** and **20,092 states**.


### Mapping rules and SQL correspondence

| Rule | Description | Where to find it |
| --- | --- | --- |
| **MR-1** | Map the georeferenced object and its persistent identity | `01_schema.sql` (object table); `02_import.sql` (object rows) |
| **MR-2** | Map temporal geometric states associated with the object | `01_schema.sql` (states table and FK); `02_import.sql` (state rows) |
| **MR-3** | Preserve the spatial representation type | `01_schema.sql` (PostGIS geometry type/SRID); `02_import.sql` |
| **MR-4** | Represent valid time | `01_schema.sql` (timestamp columns); `02_import.sql` (instant/interval values) |
| **MR-5** | Preserve integrity constraints | `01_schema.sql` (IC-1–IC-5); `03_constraints_tests.sql` |
| **MR-6** | Preserve temporal recoverability | `04_queries.sql` (instant/interval retrieval and other queries) |

### Integrity constraints and SQL correspondence

| Constraint | Meaning | Implementation / check |
| --- | --- | --- |
| **IC-1** | Identity preservation | Non-null foreign key from each state to its object; rejection test in `03_constraints_tests.sql` |
| **IC-2** | Spatial type preservation | Typed PostGIS geometry column and SRID; incompatible-geometry test |
| **IC-3** | Well-defined valid time | Required instant or well-formed interval; missing/inverted-time test |
| **IC-4** | Geometric integrity | Geometry checks and validation of imported states; invalid-geometry insertion tests for line/polygon |
| **IC-5** | At most one geometric state valid per object at any instant | `UNIQUE (id_bus, valid_at)` for points; `EXCLUDE USING gist` on object and overlapping intervals for lines/polygons |


### Queries and general requirements

The `04_queries.sql` files demonstrate temporal recovery (**MR-6 / GR-4**), chronological ordering (**GR-7**), spatial operations on recorded states (**GR-5**), and combined temporal/spatial predicates (**GR-6**). The line and polygon cases also retrieve and compare different recorded geometric states (**GR-3**).

The examples include the following previously observed results:

| Case | Evaluated query | Expected result with the original prepared data |
| --- | --- | --- |
| MovingPoint | Bus `BB309`, 2026-07-14 09:35–09:40 | 19 positions; 9 satisfy the geographic filter |
| EvolvingLine | Segment `101322` across three published versions | 3 states, lengths 261.87 m, 90.58 m, and 86.78 m |
| EvolvingPolygon | Municipality `2933604` (Xique-Xique), historical-state comparison | 4 states; 3 differences between successive recorded boundary geometries |

## Reproducibility and limitations

- The SQL files document **reconstructed procedures and checks** from the reported evaluation.
- Source-file-to-staging-table ingestion is outside the included SQL. In particular, the municipal preprocessing that produces `omtg_eval.municipality_prepared` is not supplied.
- The repository evaluates **valid time only**, not transaction time or the evolution of object identity/network topology. Differences between recorded geometries do not, by themselves, establish the precise dates or causes of real-world changes.

