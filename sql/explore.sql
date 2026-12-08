-- 01_explore.sql
-- First look at the MIT Election Data + Science Lab county presidential
-- results (2000-2024), loaded into BigQuery as elections.county_pres.
--
-- Each row is one candidate's votes in one county in one year, for one
-- "mode". The mode is how the votes were cast (TOTAL, ELECTION DAY,
-- MAIL, etc).
--
-- Goal here: figure out how to get exactly one vote count per county,
-- year and candidate.
--
-- Notes from loading the CSV:
-- - Missing values are written as "NA", so I set the null marker to NA.
-- - county_fips loaded as a number, which drops leading zeros
--   (01001 becomes 1001). I fix this in 02_clean.sql.


-- 1. Which modes show up in each year?
SELECT year, mode, COUNT(*) AS n_rows
FROM `elections.county_pres`
GROUP BY year, mode
ORDER BY year, n_rows DESC;

-- 2000 to 2016: every row is TOTAL.
-- 2020 and 2024: TOTAL rows mixed with rows split by voting method.
-- 2024 also has 2,795 rows where mode is an empty string (not NULL).


-- 2. All the different mode labels
SELECT DISTINCT mode
FROM `elections.county_pres`;

-- 20 labels. A lot of them mean the same thing in different states,
-- like EARLY / EARLY VOTE / EARLY VOTING / ONE STOP, or PROV / PROVISIONAL.


-- 3. Some example rows with a blank mode
SELECT state, county_name, candidate, mode, candidatevotes, totalvotes
FROM `elections.county_pres`
WHERE year = 2024 AND mode = ''
LIMIT 20;

-- All 20 were Idaho, but LIMIT only shows the first matches. Checked
-- all states in the next query.


-- 4. Which states have blank-mode rows in 2024?
SELECT state, COUNT(*) AS n_rows
FROM `elections.county_pres`
WHERE year = 2024 AND mode = ''
GROUP BY state;

-- 9 states: ID, NC, RI, TX, UT, WA, WV, WI, WY.
-- Texas has 254 blank rows, one per county, so those are probably
-- something different (see query 10).


-- 5. How does each state report its results in 2024?
SELECT state,
       COUNTIF(mode = 'TOTAL') AS total_rows,
       COUNTIF(mode = '') AS blank_rows,
       COUNTIF(mode NOT IN ('TOTAL', '')) AS breakdown_rows
FROM `elections.county_pres`
WHERE year = 2024
GROUP BY state
ORDER BY state;

-- Every state fits one of these:
-- - TOTAL rows only: most states.
-- - Blank rows only: ID, NC, RI, UT, WA, WV, WI, WY. The blank rows
--   are the totals, just missing the label.
-- - TOTAL plus breakdown rows: AZ, AR, IA, LA, NM, OK, PA, SC, SD.
--   Adding all rows here would count votes twice.
-- - TOTAL, blank and breakdown: TX only.
-- No state in 2024 has breakdown rows without a TOTAL or blank row.


-- 6. Same thing for 2020
SELECT state,
       COUNTIF(mode = 'TOTAL') AS total_rows,
       COUNTIF(mode = '') AS blank_rows,
       COUNTIF(mode NOT IN ('TOTAL', '')) AS breakdown_rows
FROM `elections.county_pres`
WHERE year = 2020
GROUP BY state
ORDER BY state;

-- 10 states have breakdown rows only, with no TOTAL row:
-- AZ, AR, GA, IA, KY, MD, NC, OK, SC, VA (about 850 counties).
-- Filtering to mode = 'TOTAL' would drop all of them without any error.
-- States also change how they report from year to year (GA had no TOTAL
-- rows in 2020 but did in 2024), so I can't just hard-code a rule per state.
-- Utah has both TOTAL and breakdown rows, checked below.


-- 7. Utah 2020: what does each county have?
SELECT county_name,
       COUNTIF(mode = 'TOTAL') AS total_rows,
       COUNTIF(mode NOT IN ('TOTAL', '')) AS breakdown_rows
FROM `elections.county_pres`
WHERE year = 2020 AND state = 'UTAH'
GROUP BY county_name
ORDER BY county_name;

-- 28 of 29 counties have both (5 TOTAL rows and 15 breakdown rows).
-- Salt Lake County, the biggest one, only has breakdown rows.
-- So even inside one state, counties report differently. The rule has
-- to be decided county by county.


-- 8. When a county has both, does TOTAL match the sum of the breakdown?
SELECT county_name, candidate,
       SUM(IF(mode = 'TOTAL', candidatevotes, 0)) AS total_row,
       SUM(IF(mode != 'TOTAL', candidatevotes, 0)) AS breakdown_sum
FROM `elections.county_pres`
WHERE year = 2020 AND state = 'UTAH' AND county_name != 'SALT LAKE'
GROUP BY county_name, candidate
HAVING total_row != breakdown_sum;

-- Every row came back, but breakdown_sum was 0 every time. The breakdown
-- rows in these counties are empty placeholders. The real votes are in
-- the TOTAL rows.


-- 9. Raw rows for a normal Utah county vs Salt Lake
SELECT county_name, candidate, mode, candidatevotes, totalvotes
FROM `elections.county_pres`
WHERE year = 2020 AND state = 'UTAH'
  AND county_name IN ('BEAVER', 'SALT LAKE')
ORDER BY county_name, candidate, mode;

-- Beaver: breakdown rows are all 0, TOTAL rows have the votes.
-- Salt Lake: breakdown rows have real votes and add up exactly to the
-- county total (230,174 + 289,906 + 12,219 + 14,282 = 546,581).
-- Also, OTHER shows up on two rows per mode (two small candidates share
-- the label), so votes have to be added up, not just picked from one row.
--
-- Rule I'm going with, per county:
--   use TOTAL rows if there are any,
--   otherwise use blank rows,
--   otherwise add up the breakdown rows.


-- 10. What are the blank rows in Texas?
SELECT candidate, party, COUNT(*) AS n_rows, SUM(candidatevotes) AS votes
FROM `elections.county_pres`
WHERE year = 2024 AND state = 'TEXAS' AND mode = ''
GROUP BY candidate, party;

-- All 254 are candidate = 'TOTAL VOTES CAST', one per county, 11,388,674
-- votes in total. It's a county summary line, not votes for anyone.


-- 11. Any other "candidates" that aren't really candidates?
-- Rows like that usually have an empty party.
SELECT candidate, party, COUNT(*) AS n_rows
FROM `elections.county_pres`
WHERE party = '' OR party IS NULL OR candidate IN ('OTHER', 'WRITEIN')
GROUP BY candidate, party
ORDER BY n_rows DESC;

-- Found 4 that aren't votes for anyone:
--   TOTAL VOTES CAST (427 rows, not just Texas)
--   UNDERVOTES (ballots that skipped the race)
--   OVERVOTES (ballots that picked more than one candidate)
--   SPOILED (damaged or invalid ballots)
-- These get removed in 02_clean.sql.
-- OTHER with party GREEN is a real candidate, so it stays.