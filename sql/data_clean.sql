-- 02_clean.sql
-- Builds elections.county_results: one row per year, county, candidate
-- and party, with the right vote count.
--
-- Why this is needed (details in 01_explore.sql):
-- Counties report votes in one of three ways, and it changes by state,
-- by year, and even by county:
--   - TOTAL rows: one number per candidate
--   - blank-mode rows: same thing, but the label is missing
--   - breakdown rows: votes split by method (election day, mail, etc)
-- Some counties have TOTAL rows and breakdown rows at the same time.
--
-- The rule, decided once per county so every candidate in the county is
-- counted the same way:
--   1. If the county has TOTAL rows, use only those.
--   2. If not, but it has blank rows, use only those.
--   3. If neither, add up the breakdown rows.
-- Votes are added up within the chosen rows, because one candidate label
-- (like OTHER) can be on more than one row.

CREATE OR REPLACE TABLE `elections.county_results` AS

WITH labeled AS (
  -- Put each row into one of three types, and fix the FIPS code
  -- (number back to 5-character text, so 1001 becomes 01001).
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
      WHEN mode = 'TOTAL' THEN 'total'
      WHEN mode = '' OR mode IS NULL THEN 'blank'
      ELSE 'breakdown'
    END AS row_type
  FROM `elections.county_pres`
  -- These are stored as candidates but aren't votes for anyone:
  -- TOTAL VOTES CAST is a county summary line, UNDERVOTES skipped the
  -- race, OVERVOTES picked more than one candidate, SPOILED were invalid.
  WHERE candidate NOT IN ('TOTAL VOTES CAST', 'UNDERVOTES', 'OVERVOTES', 'SPOILED')
),

county_style AS (
  -- One row per county per year: does it have TOTAL rows? blank rows?
  SELECT
    year, state, county_name, county_fips,
    COUNTIF(row_type = 'total') > 0 AS has_total,
    COUNTIF(row_type = 'blank') > 0 AS has_blank
  FROM labeled
  GROUP BY year, state, county_name, county_fips
),

chosen AS (
  -- Keep only the rows the rule picks for each county.
  SELECT l.*
  FROM labeled l
  JOIN county_style s
    ON l.year = s.year
    AND l.state = s.state
    AND l.county_name = s.county_name
    -- some FIPS codes are NULL, and NULL = NULL isn't true in SQL,
    -- so a plain = would drop those rows
    AND l.county_fips IS NOT DISTINCT FROM s.county_fips
  WHERE (s.has_total AND l.row_type = 'total')
     OR (NOT s.has_total AND s.has_blank AND l.row_type = 'blank')
     OR (NOT s.has_total AND NOT s.has_blank AND l.row_type = 'breakdown')
)

-- Add up to one row per county, candidate and party.
SELECT
  year,
  state,
  state_po,
  county_name,
  county_fips,
  candidate,
  party,
  SUM(candidatevotes) AS votes,
  MAX(totalvotes) AS county_totalvotes,  -- same on every row of a county
  ANY_VALUE(row_type) AS source_row_type -- which part of the rule was used
FROM chosen
GROUP BY year, state, state_po, county_name, county_fips, candidate, party;