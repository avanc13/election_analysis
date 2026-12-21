-- 05_census.sql
-- What do the counties that shifted most have in common?
-- Joins each county's shift to Census data (2016-2020 averages).
-- These are results about counties, not individual voters.


-- 1. Add Census numbers to each county
CREATE OR REPLACE TABLE `elections.county_shift_census` AS
SELECT
  s.*,
  c.total_pop,
  100 * c.hispanic_pop / c.total_pop AS pct_hispanic,
  100 * c.black_pop / c.total_pop AS pct_black,
  100 * c.amerindian_pop / c.total_pop AS pct_native,
  100 * c.bachelors_degree_or_higher_25_64 / c.pop_25_64 AS pct_college,
  -- Census uses -666666666 to mean "no estimate", so make it NULL
  IF(c.median_income < 0, NULL, c.median_income) AS median_income
FROM `elections.county_shift` s
-- inner join to keep only counties that exist in both tables (all 3,111)
JOIN `bigquery-public-data.census_bureau_acs.county_2020_5yr` c
  -- geo_id is missing the leading zero too ('1001'), so pad it
  ON s.county_fips = LPAD(c.geo_id, 5, '0');
-- All 3,111 counties matched.


-- 2. Average shift by Hispanic share   
SELECT
  CASE
    WHEN pct_hispanic < 10 THEN '1. under 10%'
    WHEN pct_hispanic < 30 THEN '2. 10-30%'
    WHEN pct_hispanic < 50 THEN '3. 30-50%'
    ELSE '4. 50%+'
  END AS hispanic_share,
  COUNT(*) AS counties,
  ROUND(AVG(shift), 1) AS avg_shift,
  ROUND(SUM(shift * votes_2024) / SUM(votes_2024), 1) AS weighted_avg_shift
FROM `elections.county_shift_census`
-- WHERE state_po != 'TX'   -- uncomment to check it's not just Texas
GROUP BY hispanic_share
ORDER BY hispanic_share;
-- Weighted: +2.8, +5.4, +8.2, +13.5. Goes up at every step.
-- Without Texas: +2.8, +5.5, +8.5, +13.8. Same pattern.
--
-- Same query with pct_black or pct_native in place of pct_hispanic:
-- Black share: no clear pattern (weighted +4.4, +5.8, +4.1, +3.8).
-- Native share: only counties 20%+ stand out a bit (+6.6).


-- 3. Average shift by income (4 equal groups, lowest to highest)
-- NTILE(4) splits counties into 4 groups of the same size, like pd.qcut.
SELECT income_group,
       COUNT(*) AS counties,
       ROUND(AVG(shift), 1) AS avg_shift,
       ROUND(SUM(shift * votes_2024) / SUM(votes_2024), 1) AS weighted_avg_shift
FROM (
  SELECT *, NTILE(4) OVER (ORDER BY median_income) AS income_group
  FROM `elections.county_shift_census`
  WHERE median_income IS NOT NULL
)
GROUP BY income_group
ORDER BY income_group;
-- Poorest 25% shifted most (+6.0 weighted); the rest about +4.3 to +4.9.
-- Same query with pct_college: weighted about +4.8 in every group.


-- 4. Average shift by county size
SELECT
  CASE
    WHEN total_pop < 25000 THEN '1. under 25k'
    WHEN total_pop < 100000 THEN '2. 25k-100k'
    WHEN total_pop < 500000 THEN '3. 100k-500k'
    ELSE '4. 500k+'
  END AS county_size,
  COUNT(*) AS counties,
  ROUND(SUM(shift * votes_2024) / SUM(votes_2024), 1) AS weighted_avg_shift
FROM `elections.county_shift_census`
GROUP BY county_size
ORDER BY county_size;
-- About +3 for every size except 500k+ (+6.7).


-- 5. Correlation of each factor with the shift (-1 to 1, 0 = no link)
SELECT
  ROUND(CORR(shift, pct_hispanic), 2) AS hispanic,
  ROUND(CORR(shift, pct_black), 2) AS black,
  ROUND(CORR(shift, pct_native), 2) AS native,
  ROUND(CORR(shift, pct_college), 2) AS college,
  ROUND(CORR(shift, median_income), 2) AS income,
  ROUND(CORR(shift, LOG10(total_pop)), 2) AS county_size
FROM `elections.county_shift_census`;
-- Hispanic 0.39 (strongest), Black 0.24, income -0.16, college -0.15,
-- size 0.13, Native 0.07. Before fixing the -666666666 income code,
-- income showed 0.02: the bad value hid a real (weak) pattern.