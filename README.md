# NetAssess2025
Tools for the 2025 5-year Ambient Air Monitoring Network Assessments

URL: https://rconnect-public.epa.gov/NetAssess2025/

Update of the NetAssess2020 app (https://sti-r-shiny.shinyapps.io/epa_network_assessment)

Based on the NetAssess app from LADCO (https://ladco.shinyapps.io/NetAssessApp/)

Author: Ben Wells, US EPA

Latest Update: November 12, 2026

## Description

The NetAssess2025 app is meant to assist State, Local and Tribal air monitoring agencies with the 5-year Ambient Air Monitoring Network Assessments as required by 40 CFR §58.10(d). The tool provides several data analysis options, including adding and removing sites from the air monitoring network, estimating the population served by each monitor, calculating correlation between monitors, estimating monitor removal bias, and probability of NAAQS exceedances based on data fusion products.

## Repository contents

This repository contains the source code and other files for the NetAssess2025 R shiny app. The app data is contained in an RSQLite database, which is not provided in this repository as it is too large, but can be obtained by contacting the app author at Wells.Benjamin@epa.gov. The data refresh script used to update the app is included in this repository for developers, but it requires direct SQL access to the AQS database. Individual file contents are listed below.
1. `global.r` - Loads dependencies and sets global environment variables used in the NetAssess2025 app.
2. `server.r` - R shiny server-side functions that control how data processing is handled in the app.
3. `deploy.R` - Deployment script for Posit Connect deployments to the staging server only.
4. `updatedb.R` - Script used to refresh the app data in `netassess.sqlite`. Provided for developers only, not needed to run the app.
5. `excprobs.R` - Script used to generate the ozone and PM2.5 exceedance probability layers. Provided for developers only, not needed to run the app.
6. `www/index.html` - Primary script controlling the user-interface.
7. `www/css/` - Folder containing CSS scripts used in the app.
8. `www/data/` - Folder containing data files used in the app.
9. `www/fonts/` - Folder containing custom fonts used in the app.
10. `www/images/` - Folder containing images used in the app.
11. `www/js` - Folder containing Javascript scripts used in the app.

## Requirements and credentials needed
The app requires the R packages data.table, deldir, plyr, reshape2, RSQLite, sf, stringr, and shiny; deploy.R additionally requires rsconnect and Git.

To run the app, request `netassess.sqlite` from the author and place it in the
repository root. The app does not need AQS credentials. To run the developer
scripts, copy `.Renviron.example` to `.Renviron` without overwriting an existing
file, then fill in the settings needed for your task. Do not commit credentials.

The refresh requires `NETASSESS_WORKDIR`, `AQS_HELPER_PATH`, `AQS_userid`,
and `AQS_passwd`. The helper `get_aqs_data.r` is not included;
request it and its package requirements from the author. The refresh also
requires data.table, DBI, plyr, RSQLite, sf, and shapefiles. The county
geography assignments use `sf`; the retired `rgeos` package is not required.

The refresh reads `~/.Renviron` first and the project `.Renviron` second.
Project entries, including blank entries, override home and shell settings.
Remove a blank project entry if you want to use the value from home.

`AQS_DB_NAME` is optional. Leave it unset or blank to keep the original
connections: some queries use the helper's operating-system-specific default,
daily and annual queries use `aqsprod`, and design-value queries use
`aqsprod.world`. To use one connection name for all refresh queries, set
`AQS_DB_NAME` to that name. Ask the database administrator or app author
which name works in your environment; the names may not be interchangeable.
This setting does not change the app's local SQLite database.

## How to refresh the supporting data
The data file `netassess.sqlite` is not available in this repository but can be obtained by contacting the app author at Wells.Benjamin@epa.gov. The script `updatedb.R` can also be used to create this file. The script primarily retrieves AQS data and stores it in database tables, but it also pulls from some U.S. Census Bureau datasets, which must be downloaded manually. Download instructions are contained in the `updatedb.R` script.

The refresh expects `excprob_2020_2022.Rdata` in `data/`, or in the folder
specified by `EXCPROB_DATA_DIR`. Back up `netassess.sqlite` and
`www/data/sites.geojson` first: the refresh replaces database tables and
regenerates the map data. It can reuse `temp.Rdata` query results; use an
existing checkpoint only for the same refresh.

The county table now uses the `cbsa` and `csa` column names expected by the app.
The previous refresh code wrote these as `cbsa_name` and `csa_name`.

To test the geography assignments without running a refresh, run:

```sh
Rscript --vanilla tests/test_refresh_geography.R
```

The test checks how the script handles separate boundary pieces, holes, and
overlapping areas. To also compare every county with a saved database, pass
its path:

```sh
Rscript --vanilla tests/test_refresh_geography.R /path/to/netassess.sqlite
```

The database is read only; the test does not change it or connect to AQS.
Use a saved database with county, CBSA, and CSA boundaries from the same
Census year as the refresh. Differences stop the test with the county codes.

## Probability calculations and tests

Run commands from the repository root. The year selects a three-year period;
2022 means 2020-2022. If omitted, the script uses `EXCPROB_END_YEAR` or
checks EPA for the latest available year.

```sh
Rscript excprobs.R test 2022
```

The test uses up to 10 tracts and 1,000 simulations and writes
`data/excprobs_test/excprob_test_2020_2022.Rdata`. Repeating a test with the
same year and simulation count replaces its output. Set
`EXCPROB_TEST_SIMULATIONS` to a positive integer to change the test count.
Other counts have a suffix, for example `_500sim`, so they do not overwrite
the default result. The full calculation always uses 1,000 simulations:

```sh
env EXCPROB_TEST_SIMULATIONS=500 Rscript --vanilla excprobs.R test 2022
Rscript excprobs.R bootstrap 2022
```

The `--vanilla` example uses the shell setting instead of reading
`.Renviron`. If your cached inputs are not in the default folder, also pass
`EXCPROB_WORK_DIR` in that command.

The full calculation can take hours and replaces
`data/excprob_2020_2022.Rdata`. Every 1,000 tracts it saves a separate
`_checkpoint.Rdata` snapshot, removed on success; this is not an automatic
restart file. Neither calculation stage generates maps.

Inputs are cached in `data/excprobs_work/` by default. Set `EXCPROB_WORK_DIR`
to reuse an existing folder of `DSoutput_ozone_<year>_v2.Rdata` and
`DSoutput_PM25_<year>_v2.Rdata` files. Missing inputs are downloaded, which
can take substantial time and memory even for a test. Test mode loads each
full input file before keeping the selected tracts.

Compare a test with a saved full probability file, replacing the reference
path with your file:

```sh
Rscript compare_excprobs.R data/excprobs_test/excprob_test_2020_2022.Rdata /path/to/excprob_2020_2022.Rdata
```

The comparison matches results by tract ID and reports exact matches and
differences. Use the same inputs, years, and simulation count for an exact
comparison. The original Downscaler input processing assumes a particular
record order.

To test the probability calculation against a saved reference, set
`EXCPROB_DATA_DIR` in your project `.Renviron` to a folder containing
`excprob_2020_2022.Rdata` and the six cached ozone and PM2.5 `_v2.Rdata`
inputs for 2020, 2021, and 2022. Then run:

```sh
Rscript tests/test_probability_workflow.R
```

Omit `--vanilla` so R loads the project `.Renviron`. Leave the setting
unset or blank to skip the test. If set, it compares 10 tracts at
1,000 simulations and reports an error if files are missing or results differ.
It does not download inputs. The check can take time and substantial memory
because it reads the full cached inputs. Use the same inputs that produced the
reference file. All test outputs are temporary; the app's database and saved
outputs are unchanged. `EXCPROB_DATA_DIR` also selects the probability file
used by the refresh.

For an offline check of the refresh settings, run:

```sh
Rscript --vanilla tests/test_refresh_settings.R
```

That check uses generated inputs in a temporary directory.

### Generate probability maps

The `maps` stage uses Ben Wells's external `rmapfuns.r` helper, which is not
included in the repository. Request it and its package requirements from Ben.
Then set its path in the project `.Renviron`:

```text
RMAP_HELPER_PATH="/path/to/rmapfuns.r"
```

The stage requires `sf`, `fields`, and a saved probability file. For example,
the command below reads `excprob_2020_2022.Rdata` from `EXCPROB_DATA_DIR`, or
from `data/` if that setting is blank. It does not rerun the probability
calculation. It reuses the 2021 Census tract boundaries in `data/` or downloads
them if needed.

From the repository root, run:

```sh
Rscript excprobs.R maps 2022
```

This writes `ozone_prob.png`, `pm25_prob.png`, and `probLegend.png` to
`www/images/`, replacing any existing files with those names. To test without
replacing the app's maps, set `EXCPROB_MAP_OUTPUT_DIR` in `.Renviron` to a
separate directory first. The map stage also writes
`data/census_tract_shape_2020.Rdata`.

The probability test does not check map generation or alignment. Before
using newly generated images in the app, check that they align with the map.

## How to get this application running locally
1. Clone this repository to your local machine.
2. Contact the app author at Wells.Benjamin@epa.gov to request the `netassess.sqlite` data file needed to run the app. This file should be copied to your local clone of this repository.
3. In RStudio, open the repository folder, then run the app from server.r, or run shiny::runApp() from the R console.

## Using the application
The app opens with a tour explaining how to use each feature within the app. The tour can be accessed at any time using the `Help` button on the right hand side of the screen.

## Testing and deployment to staging
Local deployments will need to request the `netassess.sqlite` data file or refresh it using the `updatedb.R` script.

### Option 1: Deploy to staging from RStudio
1) Check out the feature or review branch you want to test.
2) Run the app locally and confirm it uses the bundled data.
3) Use RStudio's **Publish** button and select the staging Connect server and account.

### Option 2: Deploy to staging with `deploy.R`
This script packages the app and `netassess.sqlite` in a temporary directory
and deploys them to Posit Connect. It does not change the files in your
checkout. Configure the staging server and credentials in your local
`.Renviron` file (or in the deployment environment):

```text
CONNECT_STAGING_SERVER=https://your-staging-server
CONNECT_STAGING_ACCOUNT=your_account
CONNECT_STAGING_API_KEY=your_api_key
```

Run `Rscript deploy.R` from the repository root. Check the URL carefully:
the script requires a server URL but does not verify that it is staging.
It reads `~/.Renviron` first and the project `.Renviron` second; blank project
entries override home and shell settings.
`CONNECT_STAGING_ACCOUNT` defaults to `dmap`, and the API key can be omitted
if `rsconnect` is already configured for that staging server and account.
The app name is `netassess2025_staging_` followed by the branch name.
Branch names must contain only letters, numbers, underscores, and hyphens,
and the complete app name must be no more than 64 characters. A deployment
updates the existing staging app with that name. This new prefix will not
update an app deployed under the older prefix.

The bundle includes the app scripts, database, and `www/` assets; it excludes
local settings and generated trend charts. Make sure `www/data/sites.geojson`
is consistent with the database before deploying.

To check the deployment packaging without deploying, run this command from the
repository root:

```sh
Rscript --vanilla tests/test_staging_deployment.R
```

The packaging test uses temporary files and does not contact Posit Connect.

## Public deployment
`deploy.R` does not deploy to the public server. Public deployment must use a separate, explicitly reviewed workflow; confirm the target, app name, data source, and hosted credentials with the developer before publishing public content.

## Contact
Ben Wells, US EPA (Wells.Benjamin@epa.gov)
