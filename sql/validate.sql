-- 03_validate.sql
-- Checks on elections.county_results (built in 02_clean.sql) to make
-- sure the cleaning didn't lose or double count anything.


-- A. Rows and counties per year
SELECT year, COUNT(*) AS n_rows, COUNT(DISTINCT county_fips) AS n_counties
FROM `elections.county_results`
GROUP BY year
ORDER BY year;

-- About 3,154-3,155 counties every year, including 2020 and 2024.
-- So no counties got dropped in the years with messy reporting.


-- B. Do each county's candidate votes add up to its reported total?
-- Shows counties that are off by more than 1%.
SELECT year, state, county_fips, county_name,
       SUM(votes) AS sum_votes,
       MAX(county_totalvotes) AS reported_total
FROM `elections.county_results`
GROUP BY year, state, county_fips, county_name
HAVING ABS(SUM(votes) - MAX(county_totalvotes)) > 0.01 * MAX(county_totalvotes)
ORDER BY year, state, county_name;

-- What this turned up, in order:
-- 1. Virginia (Fairfax, Richmond, Roanoke, etc) looked way off. Turned
--    out Virginia has cities with the same names as counties (Fairfax
--    County and the City of Fairfax are separate). My first version
--    grouped by name only, which merged them. Grouping by FIPS fixed it.
--    Bedford stops showing up after 2012 because the city merged into
--    the county in 2013.
-- 2. A few Wyoming counties in 2024 were about 1% too high. Teton was
--    over by 138, which was exactly undervotes (137) + overvotes (1).
--    That's why those are removed in 02_clean.sql.
-- 3. After that, 17 counties in AZ, IA and VT (2024) are 1-2% too low.
--    Those states count undervotes and overvotes in their reported
--    total, Wyoming doesn't. Checked one county below.
--
-- Decision: states define totalvotes differently, so for vote share I
-- divide by the sum of all candidates' votes instead of totalvotes.


-- B2. Apache County, AZ: is the gap undervotes + overvotes?
SELECT candidate, SUM(candidatevotes) AS votes
FROM `elections.county_pres`
WHERE year = 2024 AND state = 'ARIZONA' AND county_name = 'APACHE'
  AND candidate IN ('TOTAL VOTES CAST', 'UNDERVOTES', 'OVERVOTES', 'SPOILED')
GROUP BY candidate;

-- Got overvotes 636 and undervotes 532 (1,168), exactly double the gap
-- of 584. Double because this query doesn't filter on mode, and Arizona
-- has both TOTAL and breakdown rows, so every vote is counted twice here.
-- Half of each (318 + 266) = 584, the exact gap.


-- C. National totals for the two main parties vs the official results
SELECT year, party, SUM(votes) AS national_votes
FROM `elections.county_results`
WHERE year IN (2020, 2024) AND party IN ('DEMOCRAT', 'REPUBLICAN')
GROUP BY year, party
ORDER BY year, party;

--                    my table      official      difference
-- 2020 Democrat      81,264,648    ~81,280,000   ~0.02%
-- 2020 Republican    74,218,999    74,223,975    0.007%
-- 2024 Democrat      75,012,514    75,019,257    0.009%
-- 2024 Republican    77,302,467    77,303,573    0.001%
--
-- Within 0.02% everywhere. Small gaps are normal for county-level data
-- (a few ballots like overseas votes aren't assigned to a county).


-- D. Counties with 0 total votes
SELECT year, state, county_fips, county_name, SUM(votes) AS total_votes
FROM `elections.county_results`
GROUP BY year, state, county_fips, county_name
HAVING SUM(votes) = 0
ORDER BY year, state;

-- 15 rows, all placeholders, none in 2020 or 2024:
-- Alaska District 99, Connecticut statewide write-ins, Maine overseas
-- and military ballots (UOCAVA), Rhode Island federal precinct,
-- Kansas City MO in 2000, and Bedford VA in 2016 (city that no longer
-- exists). These get skipped in 04_analysis.sql so we don't divide by 0.