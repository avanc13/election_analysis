-- 04_analysis.sql
-- Which counties shifted the most between 2020 and 2024?
--
-- margin = Republican % minus Democratic % (positive = Republicans led)
-- shift  = 2024 margin minus 2020 margin (positive = moved toward Republicans)


-- 1. One row per county: margins in 2020 and 2024, and the shift
-- making a new table so we can query it multiple times without recalculating
CREATE OR REPLACE TABLE `elections.county_shift` AS

WITH by_year AS (
  -- select the counties that exist in both years, and calculate their margins
  SELECT year, state_po, county_fips, ANY_VALUE(county_name) AS county_name,
         SUM(votes) AS total_votes,
         100 * (SUM(IF(party = 'REPUBLICAN', votes, 0))
              - SUM(IF(party = 'DEMOCRAT', votes, 0))) / SUM(votes) AS margin
  FROM `elections.county_results`
  WHERE year IN (2020, 2024)
    AND county_fips IS NOT NULL   -- skip placeholder rows with no county
    AND state_po != 'AK'          -- Alaska uses districts that were redrawn in 2022
  GROUP BY year, state_po, county_fips
  HAVING SUM(votes) > 0
)

SELECT state_po, county_fips, ANY_VALUE(county_name) AS county_name,
       MAX(IF(year = 2020, total_votes, NULL)) AS votes_2020,
       MAX(IF(year = 2024, total_votes, NULL)) AS votes_2024,
       MAX(IF(year = 2020, margin, NULL)) AS margin_2020,
       MAX(IF(year = 2024, margin, NULL)) AS margin_2024,
       MAX(IF(year = 2024, margin, NULL)) - MAX(IF(year = 2020, margin, NULL)) AS shift
FROM by_year
GROUP BY state_po, county_fips
HAVING COUNT(*) = 2;   -- county has both years


-- 2. Biggest shifts toward Republicans
SELECT state_po, county_name, votes_2024, ROUND(shift, 1) AS shift
FROM `elections.county_shift`
ORDER BY shift DESC
LIMIT 25;
-- All along the Mexican border (Maverick TX +27.9, Webb TX, Imperial CA),
-- in the NYC area (Bronx +21.5, Queens, Passaic NJ, Hudson NJ), and in
-- South Florida (Miami-Dade +18.8, Osceola).


-- 3. Biggest shifts toward Democrats (change DESC to ASC)
SELECT state_po, county_name, votes_2024, ROUND(shift, 1) AS shift
FROM `elections.county_shift`
ORDER BY shift
LIMIT 25;
-- Much smaller. Biggest was Henry County GA (-9.2). Clearest group is
-- the Atlanta suburbs. Many others are tiny counties.


-- 4. Overall: how many moved each way, and the average shift
SELECT
  COUNTIF(shift > 0) AS toward_rep,
  COUNTIF(shift < 0) AS toward_dem,
  ROUND(AVG(shift), 1) AS avg_shift,
  -- weighted: bigger counties count more
  ROUND(SUM(shift * votes_2024) / SUM(votes_2024), 1) AS weighted_avg_shift
FROM `elections.county_shift`;
-- 2,793 toward Republicans, 318 toward Democrats (about 9 in 10).
-- Average +3.5, weighted +4.8, so bigger counties shifted more.


-- 5. Did the number of votes change differently in Dem vs Rep counties?
SELECT IF(margin_2020 < 0, 'Dem-leaning', 'Rep-leaning') AS county_lean,
       SUM(votes_2020) AS votes_2020,
       SUM(votes_2024) AS votes_2024,
       ROUND(100 * (SUM(votes_2024) - SUM(votes_2020)) / SUM(votes_2020), 1) AS pct_change
FROM `elections.county_shift`
GROUP BY county_lean;
-- Dem-leaning counties cast 4.5% fewer votes (-4.2 million), Rep-leaning
-- 1.5% more. This is why the national shift (~6 pts) is bigger than +4.8.
-- These are vote counts, not turnout rates (people could have moved).


-- 6. Top 3 shifts in each state (counties with 10,000+ votes)
-- QUALIFY filters on a window function, like WHERE does for normal columns.
SELECT state_po, county_name, votes_2024, ROUND(shift, 1) AS shift,
       RANK() OVER (PARTITION BY state_po ORDER BY shift DESC) AS rank_in_state
FROM `elections.county_shift`
WHERE votes_2024 > 10000
QUALIFY rank_in_state <= 3
ORDER BY state_po, rank_in_state;
-- Top counties are often big city counties (Cook, Wayne, Clark), counties
-- with many Hispanic residents (even in KS, WA, OR), or counties with many
-- Native American residents. Tested in 05_census.sql.