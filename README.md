# Where Did the Vote Shift? U.S. Counties, 2020 to 2024

Nearly 9 in 10 U.S. counties shifted toward Republicans between the 2020 and 2024 presidential elections. The counties with more Hispanic residents shifted the most: about 13.5 points where Hispanic residents are a majority, compared with about 3 points where they are under 10% of the population.

All of the data work in this project was done in SQL in Google BigQuery.

## The question

Which U.S. counties shifted the most between the 2020 and 2024 presidential elections, and what do those counties have in common?

The national result moved from a Democratic win in 2020 to a Republican win in 2024. That single number hides a lot. Looking at all ~3,100 counties shows where the change actually happened.

## Why I did this project

Most of my data work had been in Python with pandas and CSV files. I wanted to learn SQL skills (joins, window functions, working with relational data) using a messy, real-world dataset instead of practice problems.

I picked election data because it's topic I am interested in. It's also public. I was able to clea messy data, join two sources, check the results, and explaining findings.

## Data

**Election results:** MIT Election Data and Science Lab, *County Presidential Election Returns 2000-2024*, from Harvard Dataverse ([doi:10.7910/DVN/VOQCHQ](https://doi.org/10.7910/DVN/VOQCHQ)). Votes for each presidential candidate in each county. I downloaded the CSV and uploaded it to BigQuery.

**Demographics:** U.S. Census Bureau, American Community Survey 5-year estimates (2016-2020), from BigQuery's public datasets (`bigquery-public-data.census_bureau_acs.county_2020_5yr`). Population, race and ethnicity, income and education for each county. I queried it directly in BigQuery.

The two are joined using each county's FIPS code, a standard 5-digit ID for every U.S. county.

## Cleaning the data

states all report votes in different ways:

- **One total per candidate** (labeled `TOTAL`)
- **A total with the label missing** (blank)
- **Votes split by how people voted** (election day, early, mail, etc.), with no total

The style changes by state, by year, and sometimes by county within the same state. Some counties have both a total and the split-up rows.

Two simple approaches both give wrong answers:

- Keeping only `TOTAL` rows would have silently dropped about **850 counties** in 2020, including all of Georgia, Arizona and North Carolina.
- Adding up every row would count votes twice in counties that have both.

The rule I used, decided county by county: use the total rows if the county has them, otherwise the unlabeled rows, otherwise add up the split-up rows.

I also removed rows that look like candidates but aren't votes for anyone: `UNDERVOTES`, `OVERVOTES`, `SPOILED`, and `TOTAL VOTES CAST` (a county summary line).

## How I measured the shift

- **Margin** = Republican % minus Democratic %
- **Shift** = 2024 margin minus 2020 margin. Positive means the county moved toward Republicans.

Most averages are **weighted by the number of voters**, so a county with a million voters counts more than one with a few hundred. This keeps the results closer to what happened for the typical voter.

## Findings

**1. The shift happened almost everywhere.** 2,793 counties moved toward Republicans and 318 moved toward Democrats. The weighted average shift was +4.8 points.

**2. The biggest shifts were concentrated.** The counties that moved most were along the Mexican border (Maverick, TX +27.9; Webb, TX +25.5; Imperial, CA +25.2), in the New York City area (Bronx +21.5; Queens +20.6; Passaic and Hudson, NJ), and in South Florida (Miami-Dade +18.8). Some of these are among the largest counties in the country, so this isn't small-county noise.

**3. Shifts toward Democrats were small.** The largest was Henry County, GA (-9.2). The clearest group was the Atlanta suburbs.

**4. Counties with more Hispanic residents shifted the most.** This was the strongest pattern in every test.

| Hispanic share of county | Counties | Weighted avg shift |
|---|---|---|
| Under 10% | 2,328 | +2.8 |
| 10-30% | 549 | +5.4 |
| 30-50% | 130 | +8.2 |
| 50% or more | 104 | +13.5 |

The shift goes up at every step. With Texas removed, the pattern is almost the same (+2.8, +5.5, +8.5, +13.8), so it isn't just a Texas effect.

**5. Other factors mattered less.**

| Factor | Correlation with shift |
|---|---|
| Hispanic share | 0.39 |
| Black share | 0.24 |
| Median income | -0.16 |
| College degree share | -0.15 |
| County size | 0.13 |
| Native American share | 0.07 |

- The largest counties (500,000+ people) shifted about twice as much as others (+6.7 vs about +3).
- The lowest-income 25% of counties shifted somewhat more (+6.0 vs about +4.6).
- Black share, Native American share and education showed weak or mixed patterns.

**6. Fewer votes were cast in Democratic-leaning counties.** Counties that leaned Democratic in 2020 cast 4.5% fewer votes in 2024 (about 4.2 million fewer), while Republican-leaning counties cast 1.5% more. That's part of why the national margin moved about 6 points, more than the +4.8 average shift within counties.

## Limitations

- **These results are about counties, not people.** They show that counties with more Hispanic residents shifted more, not that Hispanic voters shifted. County totals can't show who changed their vote.
- **This shows where the vote shifted, not why.**
- **Census data is from 2016-2020**, so it describes counties before the 2024 election.
- **Vote counts aren't turnout rates.** Fewer votes in a county could partly be people moving away.
- **Very small counties have noisy numbers**, both in vote shifts and in Census estimates.
- **Alaska is not included.**

## Repo structure

| File | What it does |
|---|---|
| `sql/01_explore.sql` | Looks at the raw data and finds the different ways states report votes |
| `sql/02_clean.sql` | Builds a clean table with one vote count per county, candidate and year |
| `sql/03_validate.sql` | Checks the clean table against county counts and official national totals |
| `sql/04_analysis.sql` | Calculates each county's 2020 to 2024 shift and finds the biggest movers |
| `sql/05_census.sql` | Joins Census data and tests what the biggest-shifting counties have in common |

## Tools

Google BigQuery (SQL), MIT Election Data and Science Lab data, U.S. Census Bureau ACS data.