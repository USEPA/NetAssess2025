##############################################################################
## Compare saved test probabilities with a full run, matching by tract ID.
## Run from the repository root:
##   Rscript tests/test_compare_excprobs.R excprobs_test/excprob_2020_2022.Rdata \
##     /path/to/reference/excprob_2020_2022.Rdata
## Differences are test minus full, in probability units (not percentages).
##############################################################################
args <- commandArgs(trailingOnly=TRUE)
if (length(args) != 2) {
  stop("Usage: Rscript compare_excprobs.R <test-file> <full-file>")
}

read.probabilities <- function(path) {
  path <- path.expand(path)
  if (!file.exists(path) || dir.exists(path) || file.access(path,4) != 0) {
    stop("Missing or unreadable probability file: ",path)
  }
  loaded <- new.env(parent=emptyenv())
  load(path,envir=loaded)
  if (!exists("prob.out",envir=loaded,inherits=FALSE)) {
    stop("Probability file does not contain prob.out: ",path)
  }
  probabilities <- loaded$prob.out
  required.columns <- c("CTFIPS","ozone_prob","pm25_prob")
  if (!is.data.frame(probabilities) || nrow(probabilities) == 0 ||
      !all(required.columns %in% names(probabilities))) {
    stop("Probability file must contain a nonempty prob.out data frame with ",
      paste(required.columns,collapse=", "),": ",path)
  }
  probabilities$CTFIPS <- as.character(probabilities$CTFIPS)
  if (anyNA(probabilities$CTFIPS) ||
      any(!grepl("^[0-9]{11}$",probabilities$CTFIPS)) ||
      anyDuplicated(probabilities$CTFIPS)) {
    stop("Missing, invalid, or duplicated tract IDs in: ",path)
  }
  for (column in required.columns[-1]) {
    values <- probabilities[[column]]
    if (!is.numeric(values) || any(!is.finite(values)) ||
        any(values < 0 | values > 1)) {
      stop("Invalid probabilities in column ",column,": ",path)
    }
  }
  probabilities[,required.columns,drop=FALSE]
}

test <- read.probabilities(args[1])
full <- read.probabilities(args[2])
missing.tracts <- setdiff(test$CTFIPS,full$CTFIPS)
if (length(missing.tracts) > 0) {
  stop("Test tracts missing from full file: ",
    paste(missing.tracts,collapse=", "))
}
matched <- full[match(test$CTFIPS,full$CTFIPS),,drop=FALSE]
comparison <- data.frame(
  CTFIPS=test$CTFIPS,
  ozone_test=test$ozone_prob,
  ozone_full=matched$ozone_prob,
  ozone_diff=test$ozone_prob-matched$ozone_prob,
  pm25_test=test$pm25_prob,
  pm25_full=matched$pm25_prob,
  pm25_diff=test$pm25_prob-matched$pm25_prob
)
cat("Test file: ",args[1],"\nFull file: ",args[2],"\n",sep="")
cat("Matched all ",nrow(test)," test tracts against ",nrow(full),
  " full-file tracts.\n\n",sep="")
print(comparison,row.names=FALSE,digits=6)
cat("\nDifferences are test minus full, in probability units.\n")
for (pollutant in c("ozone","pm25")) {
  differences <- comparison[[paste0(pollutant,"_diff")]]
  cat(pollutant,": ",sum(differences == 0),"/",nrow(test),
    " exact matches; mean absolute difference = ",
    format(mean(abs(differences)),digits=6),
    "; maximum absolute difference = ",
    format(max(abs(differences)),digits=6),"\n",sep="")
}
both.match <- comparison$ozone_diff == 0 & comparison$pm25_diff == 0
cat("Both pollutants match exactly for ",sum(both.match),"/",nrow(test),
  " tracts.\n",sep="")
