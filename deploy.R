## Run from the repository root with source("deploy.R") or Rscript deploy.R.
## Configure CONNECT_STAGING_SERVER locally and verify that its URL is staging.
## local() keeps deployment variables out of the calling R session.
local({
library(rsconnect)

app_dir <- normalizePath(".", winslash = "/", mustWork = TRUE)
required_files <- c("global.r", "server.r", "www/index.html",
  "www/data/sites.geojson", "netassess.sqlite")
missing_files <- required_files[!file.exists(file.path(app_dir, required_files))]
if (length(missing_files)) {
  stop("Run from the repository root with the app database and site data available. Missing: ",
    paste(missing_files, collapse = ", "))
}
database_file <- file.path(app_dir, "netassess.sqlite")
if (dir.exists(database_file) || file.access(database_file, 4) != 0 ||
    is.na(file.info(database_file)$size) || file.info(database_file)$size == 0) {
  stop("netassess.sqlite must be a readable, non-empty database file.")
}

## Read home settings first; project settings, including blanks, take precedence.
for (env_file in c(path.expand("~/.Renviron"), file.path(app_dir, ".Renviron"))) {
  if (file.exists(env_file) &&
      (dir.exists(env_file) || file.access(env_file, 4) != 0 || !readRenviron(env_file))) {
    stop("Unable to read environment settings from: ", env_file)
  }
}

## Read metadata from this checkout; stop rather than deploy with unknown identity.
get_git_value <- function(args) {
  value <- system2("git", c("-C", shQuote(app_dir), args),
    stdout = TRUE, stderr = TRUE)
  status <- attr(value, "status")
  if (!is.null(status) && status != 0) {
    stop("Unable to read Git deployment metadata: ", paste(value, collapse = "\n"))
  }
  trimws(paste(value, collapse = "\n"))
}

## Use the branch name directly, without commit IDs or hash suffixes.
get_app_name <- function(branch) {
  if (identical(branch, "HEAD")) {
    stop("Check out a named branch before deploying; detached HEAD is not supported.")
  }
  ## Reject rather than rewrite names, so feature/foo cannot overwrite feature_foo.
  if (!grepl("^[A-Za-z0-9_-]+$", branch)) {
    stop("Deploy from a branch using only letters, digits, underscores, and hyphens.")
  }
  name <- paste0("netassess2025_staging_", branch)
  if (nchar(name) > 64) {
    stop("Use a shorter branch name; the staging app name must be at most 64 characters.")
  }
  name
}

## Record the commit in bundle metadata, not in the app name.
current_branch <- get_git_value(c("rev-parse", "--abbrev-ref", "HEAD"))
git_commit <- get_git_value(c("rev-parse", "HEAD"))
current_commit <- substr(git_commit, 1, 7)
app_name <- get_app_name(current_branch)

## Check that this URL is the staging server before deploying.
connect_server_url <- trimws(Sys.getenv("CONNECT_STAGING_SERVER"))
if (!nzchar(connect_server_url)) {
  stop("Set CONNECT_STAGING_SERVER to the staging Posit Connect URL.")
}

connect_account <- trimws(Sys.getenv("CONNECT_STAGING_ACCOUNT"))
if (!nzchar(connect_account)) {
  connect_account <- "dmap"
}
connect_api_key <- Sys.getenv("CONNECT_STAGING_API_KEY")
## Match the existing rsconnect server alias where the staging accounts are saved.
connect_server_name <- "dmap"

## Register the staging URL locally. Without a supplied key, use saved credentials.
rsconnect::addServer(url = connect_server_url, name = connect_server_name)
if (nzchar(connect_api_key)) {
  rsconnect::connectApiUser(
    account = connect_account,
    server = connect_server_name,
    apiKey = connect_api_key
  )
}

## Build a temporary copy so deployment does not change the working files.
deployment_dir <- tempfile("netassess2025_deploy_")
if (!dir.create(deployment_dir)) stop("Unable to create the deployment directory.")
on.exit(unlink(deployment_dir, recursive = TRUE), add = TRUE)

## Copy the app's web files, but not local settings or generated trend charts.
copy_app_files <- function(source_dir, target_dir) {
  entries <- list.files(source_dir, all.files = TRUE, no.. = TRUE)
  entries <- entries[!grepl("^\\.|\\.log$|\\.sqlite$|\\.Rdata$", entries, ignore.case = TRUE)]
  for (entry in entries) {
    source <- file.path(source_dir, entry)
    target <- file.path(target_dir, entry)
    if (identical(source, file.path(app_dir, "www", "images", "temp"))) next
    if (nzchar(Sys.readlink(source))) {
      stop("Remove the symbolic link before deploying: ", source)
    }
    if (dir.exists(source)) {
      if (!dir.create(target)) stop("Unable to create deployment directory: ", target)
      copy_app_files(source, target)
    } else if (!file.copy(source, target, overwrite = TRUE)) {
      stop("Unable to package deployment file: ", source)
    }
  }
}

## Only the app scripts, database, and web files are needed to run the app.
for (file in c("global.r", "server.r", "netassess.sqlite")) {
  if (!file.copy(file.path(app_dir, file), file.path(deployment_dir, file))) {
    stop("Unable to package deployment file: ", file)
  }
}
if (!dir.create(file.path(deployment_dir, "www"))) {
  stop("Unable to create the web directory in the deployment copy.")
}
copy_app_files(file.path(app_dir, "www"), file.path(deployment_dir, "www"))

## Include checkout identity and packaging time in the bundle for traceability.
deployed_at <- format(Sys.time(), "%Y-%m-%d %H:%M")
writeLines(c(
  paste0("branch: ", current_branch),
  paste0("commit: ", current_commit),
  paste0("deployed: ", deployed_at)
), file.path(deployment_dir, "git_info.txt"))

message(
  "Deploying ", app_name, " with ",
  "bundled netassess.sqlite data to the staging Connect server."
)

## Upload immediately, without a confirmation prompt or opening a browser.
## forceUpdate replaces this branch's existing staging app.
rsconnect::deployApp(
  appDir = deployment_dir,
  appName = app_name,
  account = connect_account,
  server = connect_server_name,
  launch.browser = FALSE,
  forceUpdate = TRUE
)
})
