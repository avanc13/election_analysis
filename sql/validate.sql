-- 03_validate.sql
-- Checks that 02_clean.sql didn't lose or double count anything.


-- 1. Same number of counties every year?
SELECT year, COUNT(DISTINCT county_fips) AS n_counties
FROM `elections.county_results`
GROUP BY year
ORDER BY year;
-- result: About 3,154 every year, including 2020 and 2024. Nothing dropped so good.


-- 2. Do national totals match the official results?
SELECT year, party, SUM(votes) AS national_votes
FROM `elections.county_results`
WHERE year IN (2020, 2024) AND party IN ('DEMOCRAT', 'REPUBLICAN')
GROUP BY year, party
ORDER BY year, party;
--                    my table      official      off by
-- 2020 Democrat      81,264,648    ~81,280,000   ~0.02%
-- 2020 Republican    74,218,999    74,223,975    0.007%
-- 2024 Democrat      75,012,514    75,019,257    0.009%
-- 2024 Republican    77,302,467    77,303,573    0.001%


-- Other things I found while checking:
-- - Virginia has cities with the same names as counties (Fairfax County vs
--   City of Fairfax), so always group by FIPS, not county name.
-- - States define "total votes" differently (some include undervotes, some
--   don't), so vote share is calculated from candidate votes, not totalvotes.
-- - 15 placeholder "counties" have 0 votes (overseas ballots, statewide
--   write-ins, etc). None are in 2020 or 2024.