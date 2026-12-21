-- 02_clean.sql
-- Builds elections.county_results: one row per year, county, candidate
-- and party, with the right number of votes.
--
-- Rule (from 01_explore.sql), decided per county:
--   use TOTAL rows if the county has any,
--   otherwise use blank-mode rows,
--   otherwise add up the breakdown rows.
-- goal: turns the messy raw table into a clean one where each candidate has exactly one row per county per year, with the correct vote count
CREATE OR REPLACE TABLE `elections.county_results` AS

WITH labeled AS (
  SELECT
    year, state, state_po, county_name, candidate, party, candidatevotes,
    -- county_fips loaded as a number, which drops the leading zero
    -- (01001 became 1001). Turn it back into 5-character text.
    LPAD(CAST(county_fips AS STRING), 5, '0') AS county_fips,
    CASE
      WHEN mode = 'TOTAL' THEN 'total'
      WHEN mode = '' OR mode IS NULL THEN 'blank'
      ELSE 'breakdown'
    END AS row_type
  FROM `elections.county_pres`
  -- not votes for anyone (see 01_explore.sql, query 5)
  WHERE candidate NOT IN ('TOTAL VOTES CAST', 'UNDERVOTES', 'OVERVOTES', 'SPOILED')
),

flagged AS (
  -- Does this row's county have any TOTAL rows? Any blank rows?
  -- The window function checks the whole county but keeps every row.
  SELECT *,
    COUNTIF(row_type = 'total') OVER (PARTITION BY year, state, county_name, county_fips) > 0 AS has_total,
    COUNTIF(row_type = 'blank') OVER (PARTITION BY year, state, county_name, county_fips) > 0 AS has_blank
  FROM labeled
)

SELECT year, state, state_po, county_name, county_fips, candidate, party,
       SUM(candidatevotes) AS votes
FROM flagged
-- keep only the row type the rule picks for this county
WHERE row_type = CASE
                   WHEN has_total THEN 'total'
                   WHEN has_blank THEN 'blank'
                   ELSE 'breakdown'
                 END
GROUP BY year, state, state_po, county_name, county_fips, candidate, party;