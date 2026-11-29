-- =====================================================================
-- 02_clean.sql
-- Builds `elections.county_results`: one row per
-- year x county x candidate x party, with the correct vote count.
--
-- The problem (see 01_explore.sql): counties report results in three
-- different ways, and the style varies by state, by year, and even by
-- county within a state:
--   * TOTAL rows      : one combined number per candidate
--   * blank-mode rows : combined numbers with the label missing
--                       (e.g. ID, NC, WI in 2024)
--   * breakdown rows  : split by voting method (ELECTION DAY, MAIL, ...)
--                       with no TOTAL (e.g. GA, AZ, NC in 2020; Salt Lake
--                       County, UT in 2020)
-- Some counties have TOTAL rows AND breakdown rows (e.g. most of Utah in
-- 2020, where the breakdown rows are empty placeholders = 0).
--
-- The rule, decided per county (so every candidate in a county is counted
-- the same way):
--   1. If the county has TOTAL rows      -> use only the TOTAL rows
--   2. Else if it has blank-mode rows    -> use only the blank rows
--   3. Else                              -> add up the breakdown rows
-- Within the chosen rows, votes are SUMMED, because a candidate label like
-- 'OTHER' can appear on more than one row.
-- =====================================================================

CREATE OR REPLACE TABLE `elections.county_results` AS

WITH labeled AS (
  -- Classify every row and fix the FIPS code (integer -> 5-char string).
  SELECT
    year,
    state,
    state_po,
    county_name,
    LPAD(CAST(county_fips AS STRING), 5, '0') AS county_fips,
    candidate,
    party,
    candidatevotes,
    totalvotes,
    CASE
      WHEN mode = 'TOTAL'               THEN 'total'
      WHEN mode = '' OR mode IS NULL    THEN 'blank'
      ELSE                                   'breakdown'
    END AS row_type
  FROM `elections.county_pres`
  -- Some "candidates" are not votes for anyone:
  --   * TOTAL VOTES CAST: Texas 2024 county summary line
  --   * UNDERVOTES: ballots that left the race blank
  --   * OVERVOTES: ballots that marked 2+ candidates (not counted)
  --   * SPOILED: damaged/invalid ballots
  -- e.g. Wyoming 2024: Teton's candidate votes exceeded its reported
  -- total by exactly undervotes + overvotes (137 + 1 = 138).
  -- Found by listing candidates with an empty party (01_explore.sql).
  WHERE candidate NOT IN ('TOTAL VOTES CAST', 'UNDERVOTES', 'OVERVOTES', 'SPOILED')
),

county_style AS (
  -- For each county and year, find out which kinds of rows it has.
  SELECT
    year, state, county_name, county_fips,
    COUNTIF(row_type = 'total') > 0 AS has_total,
    COUNTIF(row_type = 'blank') > 0 AS has_blank
  FROM labeled
  GROUP BY year, state, county_name, county_fips
),

chosen AS (
  -- Keep only the rows the rule selects for that county.
  SELECT l.*
  FROM labeled l
  JOIN county_style s
    ON  l.year = s.year
    AND l.state = s.state
    AND l.county_name = s.county_name
    AND l.county_fips IS NOT DISTINCT FROM s.county_fips   -- FIPS can be NULL
  WHERE (s.has_total                       AND l.row_type = 'total')
     OR (NOT s.has_total AND s.has_blank   AND l.row_type = 'blank')
     OR (NOT s.has_total AND NOT s.has_blank AND l.row_type = 'breakdown')
)

-- Collapse to one row per county x candidate x party.
SELECT
  year,
  state,
  state_po,
  county_name,
  county_fips,
  candidate,
  party,
  SUM(candidatevotes) AS votes,
  MAX(totalvotes)     AS county_totalvotes,   -- same value on every row of a county
  ANY_VALUE(row_type) AS source_row_type      -- which rule was applied (useful for checks)
FROM chosen
GROUP BY year, state, state_po, county_name, county_fips, candidate, party;


-- =====================================================================
-- Quick sanity checks (run after the table is built)
-- =====================================================================

-- A. Rows per year: should be far fewer than the raw table in 2020/2024,
--    and roughly similar from year to year.
SELECT year, COUNT(*) AS n_rows, COUNT(DISTINCT county_fips) AS n_counties
FROM `elections.county_results`
GROUP BY year
ORDER BY year;

-- B. Does each county's summed candidate votes match its reported total?
--    Rows returned = counties where they differ by more than 1%.
--    Group by FIPS, not just name: Virginia has independent cities that
--    share names with counties (Fairfax County vs. City of Fairfax), and
--    grouping by name alone merges them into false mismatches.
SELECT year, state, county_fips, county_name,
       SUM(votes) AS sum_votes,
       MAX(county_totalvotes) AS reported_total
FROM `elections.county_results`
GROUP BY year, state, county_fips, county_name
HAVING ABS(SUM(votes) - MAX(county_totalvotes)) > 0.01 * MAX(county_totalvotes)
ORDER BY year, state, county_name;

-- C. National totals for the two major parties, to compare against the
--    official results (2020: Biden ~81.3M, Trump ~74.2M).
SELECT year, party, SUM(votes) AS national_votes
FROM `elections.county_results`
WHERE year IN (2020, 2024) AND party IN ('DEMOCRAT', 'REPUBLICAN')
GROUP BY year, party
ORDER BY year, party;