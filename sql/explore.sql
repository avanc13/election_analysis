-- 01_explore.sql
-- Looking at the raw data (elections.county_pres) to figure out how to
-- get one vote count per county, year and candidate.
-- "mode" = how the votes were cast (TOTAL, ELECTION DAY, MAIL, etc).
-- questions to answer: how do I get exactly one correct vote count for each candidate, in each county, in each year?


-- 1. Which modes show up each year?
SELECT year, mode, COUNT(*) AS n_rows
FROM `elections.county_pres`
GROUP BY year, mode
ORDER BY year, n_rows DESC;
-- 2000-2016: all TOTAL. 2020 and 2024: TOTAL mixed with rows split by
-- voting method, plus some blank modes in 2024.


-- 2. How does each state report in 2020 and 2024?
SELECT year, state,
       COUNTIF(mode = 'TOTAL') AS total_rows,
       COUNTIF(mode = '') AS blank_rows,
       COUNTIF(mode NOT IN ('TOTAL', '')) AS breakdown_rows
FROM `elections.county_pres`
WHERE year IN (2020, 2024)
GROUP BY year, state
ORDER BY year, state;
-- Three ways of reporting:
--   TOTAL rows, blank rows (totals missing the label), or breakdown rows.
-- 2020: 10 states only have breakdown rows (AZ, AR, GA, IA, KY, MD, NC,
-- OK, SC, VA). Keeping only TOTAL rows would drop ~850 counties.
-- Some states have TOTAL and breakdown rows, so adding everything up
-- would count votes twice. States also switch styles between years.


-- 3. Utah 2020 has both kinds. What does each county have?
SELECT county_name,
       COUNTIF(mode = 'TOTAL') AS total_rows,
       COUNTIF(mode != 'TOTAL') AS breakdown_rows
FROM `elections.county_pres`
WHERE year = 2020 AND state = 'UTAH'
GROUP BY county_name;
-- 28 counties have both. Salt Lake only has breakdown rows.
-- So the rule has to be decided per county, not per state.


-- 4. Compare a normal Utah county with Salt Lake
SELECT county_name, candidate, mode, candidatevotes
FROM `elections.county_pres`
WHERE year = 2020 AND state = 'UTAH' AND county_name IN ('BEAVER', 'SALT LAKE')
ORDER BY county_name, candidate, mode;
-- Beaver: breakdown rows are all 0, real votes are in TOTAL.
-- Salt Lake: breakdown rows add up exactly to the county total (546,581).
-- Rule: use TOTAL rows if a county has them, else blank rows,
-- else add up the breakdown rows.


-- 5. Any "candidates" that aren't votes for anyone?
SELECT candidate, COUNT(*) AS n_rows
FROM `elections.county_pres`
WHERE party = '' OR party IS NULL
GROUP BY candidate;
-- TOTAL VOTES CAST (a county summary line), UNDERVOTES (skipped the race),
-- OVERVOTES (picked 2+ candidates), SPOILED (invalid). Removed in 02_clean.sql.\