# NetAssess2025
Tools for the 2025 5-year Ambient Air Monitoring Network Assessments

URL: https://rconnect-public.epa.gov/NetAssess2025/

Update of the NetAssess2020 app (https://sti-r-shiny.shinyapps.io/epa_network_assessment)

Based on the NetAssess app from LADCO (https://ladco.shinyapps.io/NetAssessApp/)

Author: Ben Wells, US EPA

Latest Update: December 10, 2026

## Description

The NetAssess2025 app is meant to assist State, Local and Tribal air monitoring agencies with the 5-year Ambient Air Monitoring Network Assessments as required by 40 CFR §58.10(d). The tool provides several data analysis options, including adding and removing sites from the air monitoring network, estimating the population served by each monitor, calculating correlation between monitors, estimating monitor removal bias, and probability of NAAQS exceedances.

## Repository contents

This repository contains the source code and other files for the NetAssess2025 R shiny app. The app data is contained in a file called `netassess.sqlite`, which is not provided in this repository as it is too large, but can be obtained by contacting the app author at Wells.Benjamin@epa.gov. The refresh script used to update `netassess.sqlite` is included in this repository for developers, but it requires direct SQL access to the AQS database. Individual file contents are listed below.
1. `global.r` - Loads dependencies and sets global environment variables used in the NetAssess2025 app.
2. `server.r` - R shiny server-side functions that control how data processing is handled in the app.
3. `deploy.R` - Deployment script for Posit Connect deployments to the staging server only.
4. `scripts/get_aqs_data.R` - Script used to connect to the AQS database and run SQL queries. Provided for developers only, not needed to run the app.
5. `scripts/excprobs.R` - Script used to generate the ozone and PM2.5 exceedance probability layers. Provided for developers only, not needed to run the app.
6. `scripts/rmapfuns.R` - Mapping functions used by `scripts/excprobs.R` to create probability-map images. Provided for developers only, not needed to run the app.
7. `scripts/updatedb.R` - Script used to refresh the app data in `netassess.sqlite`. Provided for developers only, not needed to run the app.
8. `tests/` - Folder containing example R scripts to help with testing and debugging. Provided for developers only, not needed to run the app.
9. `www/index.html` - Primary script controlling the user-interface.
10. `www/css/` - Folder containing CSS scripts used in the app.
11. `www/data/` - Folder containing data files used in the app.
12. `www/fonts/` - Folder containing custom fonts used in the app.
13. `www/images/` - Folder containing images used in the app.
14. `www/js` - Folder containing Javascript scripts used in the app.

## Requirements and credentials needed

The app requires the R packages data.table, deldir, plyr, reshape2, RSQLite, sf, stringr, and shiny; deploy.R additionally requires rsconnect and Git. To run the app, request `netassess.sqlite` from the author and place it in the repository root. The app does not need AQS credentials. To run the developer scripts, copy `.Renviron.example` to `.Renviron` without overwriting an existing file, then fill in the settings needed for your task. Do not commit credentials.

To refresh the data, set `NETASSESS_DIR`, `AQS_USER`, and `AQS_PASSWORD`. Set `NETASSESS_DIR` to the full path of the repository root—the folder containing `global.r`, `server.r`, and `scripts/`. The refresh uses [scripts/get_aqs_data.R](scripts/get_aqs_data.R) to connect to AQS. This requires the `ROracle` R package and a working Oracle client connection. The refresh also uses data.table, DBI, plyr, RSQLite, sf, and shapefiles.

The refresh reads `~/.Renviron` first, then the project's `.Renviron` file. Project settings take precedence, even when a project setting is blank. Remove a blank project setting if you want to use the value from `~/.Renviron`.

The environment variable `AQS_DBNAME` is optional. Leave it unset or blank to use the script's default AQS connections. To use one connection for all refresh queries, set `AQS_DBNAME` to an AQS database connection name configured in your local `tnsnames.ora` file. This setting does not change the app's local SQLite database.

## How to refresh exceedance probability layers

The app uses ozone and PM2.5 exceedance probabilities for Census tracts. The probability script uses EPA Downscaler data and simulations to calculate those probabilities and saves them in an `.Rdata` file. It can also use that file to create the map images shown in the app.

You do not need to run the probability script just to use an existing app database and its map images. To refresh the database, you need a full `excprob_2020_2022.Rdata` file: ask Ben for one or calculate it yourself as described below. Place the file in `data/` before running the database refresh. The test calculation covers only 10 tracts and cannot be used for the refresh. The probability calculation does not update the database; the refresh script does that separately. The map images are also generated separately from the saved probability file.

Before changing the database, the refresh checks that the file has the required columns, more than 10 tracts, and finite probabilities between 0 and 1. This rejects the standard test output, but does not verify that the file covers every tract.

The current database refresh looks specifically for `excprob_2020_2022.Rdata`. A calculation for a different three-year period produces a different filename and will not automatically be included in the refresh. The app's probability map legend also labels the period as 2020-2022.

### Calculate probabilities

Set `NETASSESS_DIR` to the repository root before running the probability script. Run `scripts/excprobs.R` from the repository root. The script creates `data/` if it does not exist. The year you provide is the last year in a three-year period: for example, 2022 means 2020-2022. If you omit the year, the script checks the EPA RSIG website for the latest available year.

Test mode calculates results for the first 10 tracts, using 1,000 simulations. It writes `excprobs_test/excprob_2020_2022.Rdata` under `NETASSESS_DIR`. Running the same test again replaces that file. The `boot` mode calculates results for all tracts, also using 1,000 simulations:

```sh
Rscript scripts/excprobs.R test 2022
Rscript scripts/excprobs.R boot 2022
```

To capture test output and errors in `excprobs_test.log`, use the command for your shell. This overwrites any existing log. Progress messages include timestamps.

```csh
Rscript scripts/excprobs.R test 2022 >&! excprobs_test.log
```

In bash or sh, use:

```sh
Rscript scripts/excprobs.R test 2022 > excprobs_test.log 2>&1
```

The full calculation can take hours. For a 2022 end year, it writes `data/excprob_2020_2022.Rdata` and saves a temporary checkpoint every 1,000 tracts. It removes the checkpoint when the calculation finishes successfully.

The script caches Downscaler inputs in `data/` as `DSoutput_ozone_<year>.Rdata` and `DSoutput_PM25_<year>.Rdata`. It downloads any missing inputs. Downloads can take time and use substantial memory, even in test mode. Test mode reads each full input file before selecting the 10 test tracts.

### Optional: Test probability calculations

To compare a test result with a saved full result, replace the example reference path with the path to your file:

```sh
Rscript tests/test_compare_excprobs.R excprobs_test/excprob_2020_2022.Rdata /path/to/excprob_2020_2022.Rdata
```

The comparison matches results by tract ID and reports which values match. For an exact match, use the same inputs, years, and simulation count as the full result.

To check environment-setting precedence without connecting to AQS, run:

```sh
Rscript --vanilla tests/test_refresh_settings.R
```

That check uses temporary settings files and does not connect to AQS.

### Generate probability maps

The `maps` stage uses [`scripts/rmapfuns.R`](scripts/rmapfuns.R). It needs the R packages `sf` and `fields`, plus a saved probability file. It does not recalculate probabilities. For example, with 2022 as the end year, it reads `data/excprob_2020_2022.Rdata`. It reuses the 2021 Census tract boundaries in `data/`, or downloads them if they are missing.

With `NETASSESS_DIR` set, run this command from the repository root:

```sh
Rscript scripts/excprobs.R maps 2022
```

The script writes `ozone_prob.png`, `pm25_prob.png`, and `probLegend.png` to `www/images/`, replacing files with the same names. It also downloads 2021 Census tract boundaries and saves the processed data as `data/census_tract_shape_2020.Rdata`. The filename says `2020`, but the boundary data comes from 2021. The probability test does not check the maps. Check that new images line up with the app map before using them.

## How to refresh the supporting data

The repository does not include `netassess.sqlite`. Request it from the app author at Wells.Benjamin@epa.gov. The refresh script, [`scripts/updatedb.R`](scripts/updatedb.R), updates an existing database; it does not create one. It gets data from AQS and Census Bureau datasets.

Before refreshing, download and extract these two Census files into `data/`. The refresh reads them directly and does not download them:

- `2021_Gaz_tracts_national.txt`: get it from the [2021 Census Gazetteer directory](https://www2.census.gov/geo/docs/maps-data/data/gazetteer/2021_Gazetteer/).
- `DECENNIALDP2020.DP1-Data.csv`: download the DP1 table from [data.census.gov](https://data.census.gov/table/). Choose **Census Tract** geography and the **Decennial Census** survey, then download and extract the file.

Create the `data/` folder first if it does not exist. The refresh downloads other Census boundary files as needed.

Set the three required environment variables described above. Make sure `netassess.sqlite` is in the repository root (`NETASSESS_DIR`) and is writable. Place the full `excprob_2020_2022.Rdata` probability file in `data/` before refreshing; the app's area-served calculation needs these probabilities. Make backup copies of `netassess.sqlite` and `www/data/sites.geojson` before you start. The refresh replaces database tables and map files.

During the refresh, the script saves completed design-value queries in `data/temp.Rdata`. If the refresh stops before finishing, it can reuse this file when you rerun the same refresh and skip queries it already completed. You do not need to create this file yourself. Remove it before starting a different refresh.

The county table must use the column names `cbsa` and `csa`, which the app expects. Older refreshes used `cbsa_name` and `csa_name`.

Run the refresh from the repository root:

```sh
Rscript scripts/updatedb.R
```

To capture output and errors in `updatedb.log`, use the command for your shell. This overwrites any existing log.

```csh
Rscript scripts/updatedb.R >&! updatedb.log
```

In bash or sh, use:

```sh
Rscript scripts/updatedb.R > updatedb.log 2>&1
```

After all refresh steps and the database disconnect succeed, the log ends with
the timestamped message `Database refresh completed successfully.` An absent
message means the log does not confirm completion.

### Optional: Test county geography assignments

The refresh assigns counties to metropolitan and combined statistical areas (CBSAs and CSAs), which the app uses for geographic information. If you are changing the refresh code, you can run this test to check that it handles tricky boundary shapes and rejects ambiguous or invalid areas. The test uses example shapes; it does not check every real county.

```sh
Rscript --vanilla tests/test_refresh_geography.R
```

To check whether the current refresh code would produce the same county assignments as a saved database, add that database's path:

```sh
Rscript --vanilla tests/test_refresh_geography.R /path/to/netassess.sqlite
```

The test recalculates assignments using the boundaries stored in that database, then compares them with the assignments saved there. This can help identify unexpected changes in the refresh code. Use a saved database with county, CBSA, and CSA boundaries from the same Census year as the refresh. If assignments differ, the test reports the affected county codes; investigate the differences rather than assuming either result is correct. The test does not compare two databases or verify that the Census boundaries are current.

Both commands run without refreshing the database or connecting to AQS. The optional comparison opens the saved database in read-only mode.

## How to get this application running locally
1. Clone this repository to your local machine.
2. Contact the app author at Wells.Benjamin@epa.gov to request the `netassess.sqlite` data file needed to run the app. This file should be copied to your local clone of this repository.
3. In RStudio, open the repository folder, then run the app from server.r, or run shiny::runApp() from the R console.

## Using the application
The app opens with a tour explaining how to use each feature within the app. The tour can be accessed at any time using the `Help` button on the right hand side of the screen.

## Testing and deployment to staging
To run the app locally, request `netassess.sqlite` or refresh an existing database with [`scripts/updatedb.R`](scripts/updatedb.R).

### Option 1: Deploy to staging from RStudio
1. Switch to the feature or review branch you want to test.
2. Run the app locally and confirm it uses the expected data.
3. Select **Publish** in RStudio, then choose the staging Connect server and account.

### Option 2: Deploy to staging with `deploy.R`
This script copies the app and `netassess.sqlite` to a temporary folder, then deploys them to Posit Connect. It does not change your repository files. Add the staging server and credentials to your local `.Renviron` file or deployment environment:

```text
CONNECT_SERVER=https://your-staging-server
CONNECT_ACCOUNT=your_account
CONNECT_API_KEY=your_api_key
```

Run `Rscript deploy.R` from the repository root. Check `CONNECT_SERVER` carefully: the script uses the URL you provide and does not confirm that it points to staging. It reads `~/.Renviron` first and the project `.Renviron` second. A project setting overrides a home setting, even if the project value is blank.

If you do not set `CONNECT_ACCOUNT`, the script uses `dmap`. You can leave out the API key if `rsconnect` already has credentials saved for that server and account.

The script names the deployed app `netassess2025_staging_` followed by the current branch name. Use only letters, numbers, underscores, and hyphens in the branch name. The full app name must be no longer than 64 characters. Deploying again from the same branch updates its staging app. The new name prefix will not update an app deployed with the old prefix.

The deployment bundle includes the app scripts, database, and `www/` files. It leaves out local settings and generated trend charts. Before deploying, make sure `www/data/sites.geojson` matches the database. To check the bundle without deploying, run this command from the repository root:

```sh
Rscript --vanilla tests/test_staging_deployment.R
```

The test uses temporary files and does not contact Posit Connect.

## Public deployment
`deploy.R` does not deploy to the public server. Use a separate, reviewed process for public releases. Before publishing, confirm the server, app name, data source, and credentials with the developer.

## License

This project is licensed under the [MIT License](LICENSE).

## Contact
Ben Wells, US EPA (Wells.Benjamin@epa.gov)
