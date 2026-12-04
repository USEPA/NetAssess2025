## Run from the repository root with Rscript --vanilla tests/test_staging_deployment.R.
## This checks the deployment bundle without contacting Posit Connect.
local({
  repo <- normalizePath(".", winslash = "/", mustWork = TRUE)
  scratch <- tempfile("netassess-deployment-test-")
  dir.create(scratch)
  old.dir <- getwd()
  old.home <- Sys.getenv("HOME")
  on.exit({ setwd(old.dir); Sys.setenv(HOME = old.home); unlink(scratch, recursive = TRUE) },
    add = TRUE)
  dir.create(file.path(scratch, "home"))
  app <- file.path(scratch, "app")
  dir.create(app)
  dir.create(file.path(app, "www", "data"), recursive = TRUE)
  dir.create(file.path(app, "www", "images", "temp"), recursive = TRUE)
  dir.create(file.path(app, "data"))
  dir.create(file.path(app, "tests"))
  stopifnot(file.copy(file.path(repo, "deploy.R"), app))
  for (file in c("global.r", "server.r", "netassess.sqlite",
      "www/index.html", "www/data/sites.geojson", "www/images/temp/trend.png",
      "data/input.txt", "tests/test.R", "www/.Renviron")) {
    writeLines("test", file.path(app, file))
  }
  writeLines('CONNECT_STAGING_SERVER="https://home.invalid"',
    file.path(scratch, "home", ".Renviron"))
  writeLines(c('CONNECT_STAGING_SERVER="https://project.invalid"',
    'CONNECT_STAGING_ACCOUNT="test-account"', 'CONNECT_STAGING_API_KEY="test-key"'),
    file.path(app, ".Renviron"))
  Sys.setenv(HOME = file.path(scratch, "home"))
  setwd(app)
  stopifnot(system2("git", c("init", "-q")) == 0)
  stopifnot(system2("git", c("checkout", "-q", "-b", "staging-test")) == 0)
  stopifnot(system2("git", c("add", "global.r")) == 0)
  stopifnot(system2("git", c("-c", "commit.gpgsign=false",
    "-c", "user.name=Test", "-c", "user.email=test@example.invalid",
    "commit", "-q", "-m", "test")) == 0)

  ## Replace network calls only inside this test process.
  ns <- asNamespace("rsconnect")
  original <- lapply(c("addServer", "connectApiUser", "deployApp"),
    get, envir = ns, inherits = FALSE)
  names(original) <- c("addServer", "connectApiUser", "deployApp")
  replace.function <- function(name, value) {
    unlockBinding(name, ns)
    assign(name, value, envir = ns)
    lockBinding(name, ns)
  }
  on.exit(for (name in names(original)) replace.function(name, original[[name]]), add = TRUE)
  calls <- new.env()
  replace.function("addServer", function(url, name) {
    calls$server <- c(url = url, name = name)
  })
  replace.function("connectApiUser", function(account, server, apiKey) {
    calls$account <- c(account = account, server = server, key = apiKey)
  })
  replace.function("deployApp", function(appDir, appName, account, server,
      launch.browser, forceUpdate) {
    calls$dir <- appDir
    calls$files <- rsconnect::listDeploymentFiles(appDir)
    calls$database <- readLines(file.path(appDir, "netassess.sqlite"))
    calls$metadata <- readLines(file.path(appDir, "git_info.txt"))
    calls$name <- appName
    stopifnot(identical(account, "test-account"), identical(server, "dmap"),
      identical(launch.browser, FALSE), identical(forceUpdate, TRUE))
  })

  source("deploy.R")
  stopifnot(identical(unname(calls$server["url"]), "https://project.invalid"),
    identical(unname(calls$account["account"]), "test-account"),
    identical(calls$name, "netassess2025_staging_staging-test"),
    identical(calls$database, "test"),
    any(grepl("^branch: staging-test$", calls$metadata)),
    all(c("global.r", "server.r", "netassess.sqlite", "git_info.txt",
      "www/index.html", "www/data/sites.geojson") %in% calls$files),
    !any(grepl("(^data/|^tests/|\\.Renviron|images/temp/|deploy\\.R)", calls$files)),
    !dir.exists(calls$dir))

  ## A blank project URL must stop deployment even when the home URL is set.
  writeLines('CONNECT_STAGING_SERVER=""', file.path(app, ".Renviron"))
  calls$server <- NULL
  failure <- tryCatch({ source("deploy.R"); NULL }, error = function(e) conditionMessage(e))
  stopifnot(!is.null(failure), grepl("Set CONNECT_STAGING_SERVER", failure, fixed = TRUE),
    is.null(calls$server))

  ## A missing database must stop deployment before contacting the server.
  unlink(file.path(app, "netassess.sqlite"))
  failure <- tryCatch({ source("deploy.R"); NULL }, error = function(e) conditionMessage(e))
  stopifnot(!is.null(failure), grepl("netassess.sqlite", failure, fixed = TRUE),
    is.null(calls$server))
  cat("Staging deployment packaging test passed.\n")
})
