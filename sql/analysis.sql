-- 04_analysis.sql
-- Which counties shifted the most between 2020 and 2024?
-- Uses elections.county_results from 02_clean.sql.
--
-- How I measure it:
-- - vote share = a party's votes / all candidates' votes in the county
--   (not the reported totalvotes, see 03_validate.sql)
-- - margin = Republican % minus Democratic %
--   (positive means Republicans led, negative means Democrats led)
-- - shift = 2024 margin minus 2020 margin
--   (positive means the county moved toward Republicans,
--   negative means it moved toward Democrats)
--
-- Example, Salt Lake County UT:
--   2020: R 42.1%, D 53.0%, margin -10.9
--   2024: R 43.5%, D 53.7%, margin -10.2
--   shift = -10.2 - (-10.9) = +0.7


-- 1. Vote share by party for each county (tested on Utah first)
-- SUM(...) OVER (PARTITION BY ...) is a window function. It works out the
-- county total and puts it on every row instead of collapsing the rows
-- like GROUP BY. Same idea as groupby().transform("sum") in pandas.
WITH party_votes AS (
  SELECT year, state, county_fips, county_name, party,
         SUM(votes) AS votes
  FROM `elections.county_results`
  GROUP BY year, state, county_fips, county_name, party
)
SELECT
  year, state, county_name, party, votes,
  SUM(votes) OVER (PARTITION BY year, state, county_fips, county_name) AS county_votes,
  ROUND(100 * votes / SUM(votes) OVER (PARTITION BY year, state, county_fips, county_name), 1) AS pct
FROM party_votes
WHERE year = 2024 AND state = 'UTAH'
ORDER BY county_name, pct DESC;

-- Percentages add up to 100 in every county. Most of Utah is very
-- Republican; Salt Lake, Summit and Grand went Democratic in 2024.


-- 2. Table with one row per county per year: each party's % and the margin
-- SUM(IF(party = ...)) turns party rows into columns, like a pivot table.
CREATE OR REPLACE TABLE `elections.county_margins` AS
WITH party_votes AS (
  SELECT year, state, state_po, county_fips, county_name, party,
         SUM(votes) AS votes
  FROM `elections.county_results`
  GROUP BY year, state, state_po, county_fips, county_name, party
),
with_totals AS (
  SELECT *,
         SUM(votes) OVER (PARTITION BY year, state, county_fips, county_name) AS county_total
  FROM party_votes
),
shares AS (
  -- skip the 0-vote placeholder rows (see 03_validate.sql, check D)
  -- SAFE_DIVIDE gives NULL instead of an error if it ever divides by 0
  SELECT *,
         100 * SAFE_DIVIDE(votes, county_total) AS pct
  FROM with_totals
  WHERE county_total > 0
)
SELECT
  year, state, state_po, county_fips, county_name,
  SUM(votes) AS total_votes,
  SUM(IF(party = 'REPUBLICAN', pct, 0)) AS rep_pct,
  SUM(IF(party = 'DEMOCRAT', pct, 0)) AS dem_pct,
  SUM(IF(party = 'REPUBLICAN', pct, 0)) - SUM(IF(party = 'DEMOCRAT', pct, 0)) AS margin
FROM shares
GROUP BY year, state, state_po, county_fips, county_name;


-- 3. Biggest shifts from 2020 to 2024
-- LAG(margin) gets the county's margin from the election before.
-- Same as groupby().shift(1) in pandas.
WITH with_prev AS (
  SELECT *,
         LAG(margin) OVER (PARTITION BY state, county_fips ORDER BY year) AS prev_margin,
         LAG(year) OVER (PARTITION BY state, county_fips ORDER BY year) AS prev_year
  FROM `elections.county_margins`
)
SELECT
  state_po, county_name, total_votes,
  ROUND(prev_margin, 1) AS margin_2020,
  ROUND(margin, 1) AS margin_2024,
  ROUND(margin - prev_margin, 1) AS shift
FROM with_prev
WHERE year = 2024 AND prev_year = 2020
  -- Alaska reports by state house district, not county, and redrew its
  -- districts in 2022. "District 33" in 2020 and 2024 aren't the same
  -- place, so it showed fake shifts of 40 to 90 points.
  AND state_po != 'AK'
ORDER BY ABS(margin - prev_margin) DESC
LIMIT 25;

-- All 25 of the biggest shifts were toward Republicans:
-- - Mexican border: Maverick TX (+27.9), Webb TX (+25.5), Imperial CA
--   (+25.2), Starr, Hidalgo, Cameron, El Paso TX, Santa Cruz AZ
-- - New York City area: Bronx (+21.5), Queens (+20.6), Passaic NJ,
--   Hudson NJ
-- - Florida: Miami-Dade (+18.8), Osceola, Hendry
-- - California farm counties: Merced, Sutter
-- Some of these are huge counties (Miami-Dade has over 1 million votes),
-- so this isn't just small-county noise.


-- 3b. Same list, but counties that moved most toward Democrats
WITH with_prev AS (
  SELECT *,
         LAG(margin) OVER (PARTITION BY state, county_fips ORDER BY year) AS prev_margin,
         LAG(year) OVER (PARTITION BY state, county_fips ORDER BY year) AS prev_year
  FROM `elections.county_margins`
)
SELECT
  state_po, county_name, total_votes,
  ROUND(prev_margin, 1) AS margin_2020,
  ROUND(margin, 1) AS margin_2024,
  ROUND(margin - prev_margin, 1) AS shift
FROM with_prev
WHERE year = 2024 AND prev_year = 2020 AND state_po != 'AK'
ORDER BY margin - prev_margin ASC
LIMIT 25;

-- These shifts are a lot smaller. The biggest was Henry County GA (-9.2).
-- The clearest group is the Atlanta suburbs: Henry, Rockdale, Douglas,
-- Newton, Paulding, Spalding. A lot of the rest are tiny counties (Loving
-- TX has 97 votes), where a few people can move the margin a lot.


-- 4. How many counties moved each way?
SELECT
  COUNTIF(margin - prev_margin > 0) AS moved_toward_rep,
  COUNTIF(margin - prev_margin < 0) AS moved_toward_dem,
  ROUND(AVG(margin - prev_margin), 1) AS avg_shift
FROM (
  SELECT *,
         LAG(margin) OVER (PARTITION BY state, county_fips ORDER BY year) AS prev_margin,
         LAG(year) OVER (PARTITION BY state, county_fips ORDER BY year) AS prev_year
  FROM `elections.county_margins`
)
WHERE year = 2024 AND prev_year = 2020 AND state_po != 'AK';

-- 2,793 counties moved toward Republicans, 318 toward Democrats.
-- That's about 9 out of 10. Average shift: +3.5.
-- So almost every county moved the same way. The border and NYC counties
-- stand out because they moved so much further than the rest.


-- 5. Same average, but weighted by how many people voted in each county
-- (in the plain average, a county with 97 votes counts the same as
-- Miami-Dade)
SELECT ROUND(SUM((margin - prev_margin) * total_votes) / SUM(total_votes), 1) AS weighted_avg_shift
FROM (
  SELECT *,
         LAG(margin) OVER (PARTITION BY state, county_fips ORDER BY year) AS prev_margin,
         LAG(year) OVER (PARTITION BY state, county_fips ORDER BY year) AS prev_year
  FROM `elections.county_margins`
)
WHERE year = 2024 AND prev_year = 2020 AND state_po != 'AK';

-- +4.8, higher than the plain +3.5, so bigger counties shifted more.
-- The national margin moved about 6 points (D+4.5 in 2020 to R+1.5 in
-- 2024). The gap between 4.8 and 6 is checked in the next query.


-- 6. Did the number of votes change differently in Dem vs Rep counties?
SELECT
  CASE WHEN prev_margin < 0 THEN 'Dem-leaning in 2020' ELSE 'Rep-leaning in 2020' END AS county_lean,
  SUM(prev_votes) AS votes_2020,
  SUM(total_votes) AS votes_2024,
  ROUND(100 * (SUM(total_votes) - SUM(prev_votes)) / SUM(prev_votes), 1) AS pct_change_in_votes
FROM (
  SELECT *,
         LAG(margin) OVER (PARTITION BY state, county_fips ORDER BY year) AS prev_margin,
         LAG(total_votes) OVER (PARTITION BY state, county_fips ORDER BY year) AS prev_votes,
         LAG(year) OVER (PARTITION BY state, county_fips ORDER BY year) AS prev_year
  FROM `elections.county_margins`
)
WHERE year = 2024 AND prev_year = 2020 AND state_po != 'AK'
GROUP BY county_lean;

--                        2020 votes    2024 votes    change
-- Rep-leaning counties   64,054,395    65,035,541    +1.5%
-- Dem-leaning counties   93,924,527    89,682,549    -4.5%
--
-- Dem-leaning counties cast about 4.2 million fewer votes in 2024, while
-- Rep-leaning counties cast about 1 million more. That pushes the national
-- margin toward Republicans even if nobody changed their vote, and it
-- explains most of the gap between +4.8 and the ~6 point national shift.
-- These are vote counts, not turnout rates. Some of the drop could be
-- people moving away (NYC and California lost people). The Census data
-- can help sort that out.


-- 7. Top 3 shifting counties in each state (counties with 10,000+ votes)
-- RANK() numbers counties 1, 2, 3... separately inside each state.
-- The rank has to be worked out in a CTE first, because you can't filter
-- on a window function in the same query that calculates it.
WITH shifts AS (
  SELECT state_po, county_name, total_votes,
         margin - LAG(margin) OVER (PARTITION BY state, county_fips ORDER BY year) AS shift,
         year,
         LAG(year) OVER (PARTITION BY state, county_fips ORDER BY year) AS prev_year
  FROM `elections.county_margins`
),
ranked AS (
  SELECT *,
         RANK() OVER (PARTITION BY state_po ORDER BY shift DESC) AS rank_in_state
  FROM shifts
  WHERE year = 2024 AND prev_year = 2020 AND state_po != 'AK'
    AND total_votes > 10000
)
SELECT state_po, rank_in_state, county_name, total_votes, ROUND(shift, 1) AS shift
FROM ranked
WHERE rank_in_state <= 3
ORDER BY state_po, rank_in_state;

-- The top counties in each state mostly fall into a few kinds of places.
-- These are guesses to test with Census data, not proven yet:
-- - Big, diverse city counties, often #1 in their state: Cook IL (Chicago),
--   Wayne MI (Detroit), Clark NV (Las Vegas), Suffolk MA (Boston),
--   Providence RI, Lake IN, Prince William VA
-- - Counties with a lot of Hispanic residents, even far from the border:
--   Finney KS, Franklin WA, Yakima WA, Umatilla OR, Morgan CO, Yuma AZ
-- - Counties with a lot of Native American residents: Apache AZ,
--   McKinley NM, Robeson NC, Jefferson OR, Lake MT, eastern Oklahoma
-- - Rural Southern counties with a lot of Black residents: Clarendon SC,
--   Marion SC, Panola MS, Marshall MS, Burke GA
-- - Maybe college towns: Latah ID, Albany WY, Brookings SD, Lafayette MS
-- How big the top shift is also depends a lot on the state:
-- Texas's top county moved 27.9 points, Utah's only 4.3.
--
-- These are results for counties, not people. "Counties with a lot of
-- Hispanic residents shifted the most" is fine to say. "Hispanic voters
-- shifted" is not, because county totals don't show who changed their vote.