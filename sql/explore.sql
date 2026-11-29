-- =====================================================================
-- 01_explore.sql
-- Exploring the MIT Election Data + Science Lab (MEDSL) county-level
-- presidential returns, 2000-2024, loaded into BigQuery as
-- `elections.county_pres`.
--
-- Table grain: one row per county x year x candidate x mode,
-- where `mode` = how the votes were cast (TOTAL, ELECTION DAY, ABSENTEE, ...).
--
-- Goal of this file: understand the `mode` column well enough to build
-- a clean table with exactly ONE row per county x year x candidate.
--
-- Load note: missing values in the CSV are written as "NA". The table was
-- loaded with Null marker = NA so those become NULL. county_fips loaded
-- as INTEGER, which drops leading zeros (01001 -> 1001); pad it back to
-- 5 characters before joining to Census data.
-- =====================================================================


-- ---------------------------------------------------------------------
-- 1. Which vote-reporting modes appear in each year?
-- ---------------------------------------------------------------------
SELECT year, mode, COUNT(*) AS n_rows
FROM `elections.county_pres`
GROUP BY year, mode
ORDER BY year, n_rows DESC;

-- Findings:
--   * 2000-2016: every row is mode = 'TOTAL' (one row per candidate per county).
--   * 2020 and 2024: TOTAL rows mixed with breakdown rows
--     (ELECTION DAY, ABSENTEE, EARLY VOTING, PROVISIONAL, ...).
--   * 2024 has 2,795 rows where mode = '' (empty string, NOT NULL).


-- ---------------------------------------------------------------------
-- 2. All distinct mode labels
-- ---------------------------------------------------------------------
SELECT DISTINCT mode
FROM `elections.county_pres`;

-- Findings: 20 labels. Many are different states' names for the same
-- voting method, e.g. EARLY / EARLY VOTE / EARLY VOTING / ONE STOP,
-- and PROV / PROVISIONAL. Roughly 5 groups: total, election day,
-- early in-person, mail/absentee, provisional, plus blank.


-- ---------------------------------------------------------------------
-- 3. Look at example rows with a blank mode (2024)
-- ---------------------------------------------------------------------
SELECT state, county_name, candidate, mode, candidatevotes, totalvotes
FROM `elections.county_pres`
WHERE year = 2024 AND mode = ''
LIMIT 20;

-- Findings: the first 20 were all Idaho, but LIMIT only shows the first
-- matches, so this can't tell us which states are affected -> query 4.


-- ---------------------------------------------------------------------
-- 4. Which states have blank-mode rows in 2024?
-- ---------------------------------------------------------------------
SELECT state, COUNT(*) AS n_rows
FROM `elections.county_pres`
WHERE year = 2024 AND mode = ''
GROUP BY state;

-- Findings: 9 states: ID, NC, RI, TX, UT, WA, WV, WI, WY.
-- Texas has 254 blank rows = exactly 1 per county (TX has 254 counties),
-- so in Texas the blank rows are probably something extra, not totals.


-- ---------------------------------------------------------------------
-- 5. How does each state report its 2024 results?
--    COUNTIF counts the rows matching each condition within a group.
-- ---------------------------------------------------------------------
SELECT state,
       COUNTIF(mode = 'TOTAL') AS total_rows,
       COUNTIF(mode = '')      AS blank_rows,
       COUNTIF(mode NOT IN ('TOTAL', '')) AS breakdown_rows
FROM `elections.county_pres`
WHERE year = 2024
GROUP BY state
ORDER BY state;

-- Findings (2024): every state falls into one of four patterns:
--   A) TOTAL only: most states. Use the TOTAL rows.
--   B) Blank only, no TOTAL: ID, NC, RI, UT, WA, WV, WI, WY.
--      The blank rows appear to BE the totals with a missing label.
--   C) TOTAL + breakdown: AZ, AR, IA, LA, NM, OK, PA, SC, SD.
--      The breakdown rows are probably the pieces of the TOTAL, so
--      summing everything would double-count. Use TOTAL only.
--      (Still to verify: TOTAL = sum of the breakdown rows.)
--   D) TOTAL + blank + breakdown: TX only. Blank = 1 row per county;
--      still need to identify what those rows are.
--   In 2024, NO state reports breakdown rows without a TOTAL or blank row.


-- ---------------------------------------------------------------------
-- 6. Same check for 2020
-- ---------------------------------------------------------------------
SELECT state,
       COUNTIF(mode = 'TOTAL') AS total_rows,
       COUNTIF(mode = '')      AS blank_rows,
       COUNTIF(mode NOT IN ('TOTAL', '')) AS breakdown_rows
FROM `elections.county_pres`
WHERE year = 2020
GROUP BY state
ORDER BY state;

-- Findings (2020): 10 states report breakdown rows ONLY, no TOTAL:
--   AZ, AR, GA, IA, KY, MD, NC, OK, SC, VA (~850 counties).
--   WHERE mode = 'TOTAL' would silently drop all of them.
--   Reporting style changes between years (e.g. GA: breakdown-only in
--   2020, TOTAL in 2024), so the rule can't be hard-coded per state.
--   Utah has both TOTAL and breakdown rows -> query 6b.


-- ---------------------------------------------------------------------
-- 6b. Utah 2020: which counties have which kinds of rows?
-- ---------------------------------------------------------------------
SELECT county_name,
       COUNTIF(mode = 'TOTAL') AS total_rows,
       COUNTIF(mode NOT IN ('TOTAL', '')) AS breakdown_rows
FROM `elections.county_pres`
WHERE year = 2020 AND state = 'UTAH'
GROUP BY county_name
ORDER BY county_name;

-- Findings: 28 of 29 counties have BOTH (5 TOTAL + 15 breakdown rows).
-- Salt Lake County, the largest, has breakdown rows only.
-- So reporting style varies even WITHIN a state -> decide per county.


-- ---------------------------------------------------------------------
-- 6c. Where a county has both, does TOTAL = sum of breakdown?
-- ---------------------------------------------------------------------
SELECT county_name, candidate,
       SUM(IF(mode = 'TOTAL', candidatevotes, 0)) AS total_row,
       SUM(IF(mode != 'TOTAL', candidatevotes, 0)) AS breakdown_sum
FROM `elections.county_pres`
WHERE year = 2020 AND state = 'UTAH' AND county_name != 'SALT LAKE'
GROUP BY county_name, candidate
HAVING total_row != breakdown_sum;

-- Findings: every row mismatched, but breakdown_sum = 0 everywhere:
-- the breakdown rows are empty placeholders. TOTAL holds the real votes.


-- ---------------------------------------------------------------------
-- 6d. Compare the raw rows for a normal county vs. Salt Lake
-- ---------------------------------------------------------------------
SELECT county_name, candidate, mode, candidatevotes, totalvotes
FROM `elections.county_pres`
WHERE year = 2020 AND state = 'UTAH'
  AND county_name IN ('BEAVER', 'SALT LAKE')
ORDER BY county_name, candidate, mode;

-- Findings:
--   * Beaver: breakdown rows all 0; TOTAL rows have the votes.
--   * Salt Lake: breakdown rows have real votes, and they sum EXACTLY
--     to totalvotes (230,174 + 289,906 + 12,219 + 14,282 = 546,581).
--   * 'OTHER' appears on 2 rows per mode (two minor candidates share the
--     label), so votes must be SUMMED within the chosen rows.
-- => Rule: TOTAL if present, else blank, else sum breakdown. (02_clean.sql)


-- ---------------------------------------------------------------------
-- 7. What are Texas's blank-mode rows (2024)?
-- ---------------------------------------------------------------------
SELECT candidate, party, COUNT(*) AS n_rows, SUM(candidatevotes) AS votes
FROM `elections.county_pres`
WHERE year = 2024 AND state = 'TEXAS' AND mode = ''
GROUP BY candidate, party;

-- Findings: all 254 are candidate = 'TOTAL VOTES CAST' (one per county,
-- 11,388,674 votes in total). A county summary line stored as if it were
-- a candidate, not votes for anyone. Excluded explicitly in 02_clean.sql.


-- =====================================================================
-- NOT RUN YET
-- =====================================================================

-- 8. Pattern C check (2024): does TOTAL equal the sum of the breakdown rows?
--    Any rows returned are mismatches.
SELECT state, county_name, candidate,
       SUM(IF(mode = 'TOTAL', candidatevotes, 0)) AS total_row_votes,
       SUM(IF(mode NOT IN ('TOTAL', ''), candidatevotes, 0)) AS breakdown_sum
FROM `elections.county_pres`
WHERE year = 2024
  AND state IN ('ARIZONA','ARKANSAS','IOWA','LOUISIANA','NEW MEXICO',
                'OKLAHOMA','PENNSYLVANIA','SOUTH CAROLINA','SOUTH DAKOTA')
GROUP BY state, county_name, candidate
HAVING total_row_votes != breakdown_sum
LIMIT 50;