##############################################################################
## Calculate ozone and PM2.5 exceedance probabilities using Downscaler outputs
## Run from the repository root:
##   Rscript scripts/excprobs.R test 2022
##   Rscript scripts/excprobs.R boot 2022
##   Rscript scripts/excprobs.R maps 2022
## Test mode runs 10 census tracts with 1000 simulations by default
## Boot mode runs all census tracts with 1000 simulations by default
##############################################################################
options(stringsAsFactors=FALSE,timeout=3600)
args <- commandArgs(trailingOnly=TRUE)
if (length(args) < 1 || length(args) > 2 ||
    !(args[1] %in% c("boot","test","maps"))) {
  stop("Usage: Rscript scripts/excprobs.R boot|test|maps [end-year]")
}
stage <- args[1]
work.dir <- Sys.getenv("NETASSESS_DIR")
data.dir <- file.path(work.dir,"data")
setwd(work.dir)
if ((!dir.exists(data.dir) && !dir.create(data.dir)) || file.access(data.dir,2) != 0) {
  stop("Unable to access or create the data directory in NETASSESS_DIR.")
}

## Add a timestamp so progress messages show when each step happened.
log.progress <- function(...) {
  cat(format(Sys.time(),"%Y-%m-%d %H:%M:%S"),"|",...,"\n")
  flush(stdout())
}

## Get year of most recent Downscaler run from EPA website
get.latest.year <- function() {
  page.file <- tempfile()
  on.exit(unlink(page.file),add=TRUE)
  download.file(url="https://www.epa.gov/hesc/rsig-related-downloadable-data-files",destfile=page.file)
  page <- paste(readLines(page.file,warn=FALSE),collapse=" ")
  page <- gsub("<[^>]*>"," ",page)
  page <- gsub("&nbsp;|&#160;"," ",page)
  candidates <- regmatches(page,gregexpr(
    "20[0-9]{2}[[:space:][:punct:]]{0,30}\\(CONUS\\)",page,perl=TRUE))[[1]]
  years <- as.integer(substr(candidates,1,4))
  years <- years[!is.na(years)]
  if (!length(years)) {
    stop("Unable to determine the latest Downscaler year. Please set an end year.")
  }
  return(max(years))
}
curr.year <- ifelse(length(args) == 2,as.integer(args[2]),get.latest.year())

## Download and process daily ozone and PM2.5 outputs from RSIG website
get.ds.output <- function(year) {
  base.url <- "https://ofmpub.epa.gov/rsig/rsigserver?data/FAQSD/outputs/"
  file.out <- file.path(data.dir,paste("DSoutput_ozone_",year,".Rdata",sep=""))
  file.gz <- gsub(".Rdata",".txt.gz",file.out)
  if (!file.exists(file.out)) {
    download.file(url=paste(base.url,year,"_ozone_daily_8hour_maximum.txt.gz",sep=""),destfile=file.gz)
    ozone <- read.csv(gzfile(file.gz),colClasses=c(rep("character",2),rep("numeric",4)))
    colnames(ozone) <- c("date","fips","lon","lat","pred","stderr")
    dates <- gsub("/","-",unique(ozone$date)); tracts <- unique(ozone$fips);
    ozone.pred <- matrix(ozone$pred,nrow=length(tracts),ncol=length(dates),dimnames=list(tracts,dates))
    ozone.stderr <- matrix(ozone$stderr,nrow=length(tracts),ncol=length(dates),dimnames=list(tracts,dates))
    ozone.pred <- ozone.pred[order(rownames(ozone.pred)),]
    ozone.stderr <- ozone.stderr[order(rownames(ozone.stderr)),]
    colnames(ozone.pred) <- colnames(ozone.stderr) <- as.character(seq(as.Date(paste(year,"01-01",sep="-")),
      as.Date(paste(year,"12-31",sep="-")),1))
    save(list=c("ozone.pred","ozone.stderr"),file=file.out)
    unlink(file.gz)
  }
  file.out <- gsub("ozone","PM25",file.out); file.gz <- gsub("ozone","PM25",file.gz);
  if (!file.exists(file.out)) {
    download.file(url=paste(base.url,year,"_pm25_daily_average.txt.gz",sep=""),destfile=file.gz)
    pm25 <- read.csv(gzfile(file.gz),colClasses=c(rep("character",2),rep("numeric",4)))
    colnames(pm25) <- c("date","fips","lon","lat","pred","stderr")
    dates <- gsub("/","-",unique(pm25$date)); tracts <- unique(pm25$fips);
    pm25.pred <- matrix(pm25$pred,nrow=length(tracts),ncol=length(dates),dimnames=list(tracts,dates))
    pm25.stderr <- matrix(pm25$stderr,nrow=length(tracts),ncol=length(dates),dimnames=list(tracts,dates))
    pm25.pred <- pm25.pred[order(rownames(pm25.pred)),]
    pm25.stderr <- pm25.stderr[order(rownames(pm25.stderr)),]
    colnames(pm25.pred) <- colnames(pm25.stderr) <- as.character(seq(as.Date(paste(year,"01-01",sep="-")),
      as.Date(paste(year,"12-31",sep="-")),1))
    save(list=c("pm25.pred","pm25.stderr"),file=file.out)
    unlink(file.gz)
  }
}

## Use bootstrapping to estimate ozone and PM2.5 exceedance probabilities
## Note: this part of the script takse several hours to run for the full set of 83,776 census tracts
## For debugging, test mode will run only the first 10 tracts
if (stage %in% c("boot","test")) {
  test.mode <- stage == "test"
  n.simulations <- 1000
  if (test.mode) { 
    test.dir <- file.path(work.dir,"excprobs_test") 
    dir.create(test.dir)
  }
  output.dir <- ifelse(test.mode,test.dir,data.dir)
  output.file <- file.path(output.dir,paste("excprob_",curr.year-2,"_",curr.year,".Rdata",sep=""))
  temp.file <- gsub(".Rdata","_temp.Rdata",output.file)
  
  for (y in (curr.year-2):(curr.year)) {
    get.ds.output(y)
    log.progress("Loading Downscaler inputs for",y,"...")
    load(file.path(data.dir,paste("DSoutput_ozone_",y,".Rdata",sep="")))
    load(file.path(data.dir,paste("DSoutput_PM25_",y,".Rdata",sep="")))
    tract.ids <- rownames(ozone.pred)
    if (test.mode) { 
      tract.ids <- tract.ids[1:10]
      ozone.pred <- ozone.pred[tract.ids,]
      ozone.stderr <- ozone.stderr[tract.ids,]
      pm25.pred <- pm25.pred[tract.ids,]
      pm25.stderr <- pm25.stderr[tract.ids,]
    }
    assign(paste("ozone.pred",y,sep="."),ozone.pred)
    assign(paste("ozone.stderr",y,sep="."),ozone.stderr)
    assign(paste("pm25.pred",y,sep="."),pm25.pred)
    assign(paste("pm25.stderr",y,sep="."),pm25.stderr)
    rm(ozone.pred,pm25.pred,ozone.stderr,pm25.stderr)
    log.progress("Done loading Downscaler inputs for",y); gc();
  }
  
  set.seed(8675309)
  prob.out <- data.frame(CTFIPS=tract.ids,ozone_prob=NA,pm25_prob=NA)
  for (i in 1:nrow(prob.out)) {
    assign(paste("ozone.boot",(curr.year-2),sep="."),
      mapply(function(pred,stderr) pmax(rnorm(n.simulations,pred,stderr),0),
      pred=eval(parse(text=paste("ozone.pred.",(curr.year-2),"[i,]",sep=""))),
      stderr=eval(parse(text=paste("ozone.stderr.",(curr.year-2),"[i,]",sep="")))))
    assign(paste("ozone.boot",(curr.year-1),sep="."),
      mapply(function(pred,stderr) pmax(rnorm(n.simulations,pred,stderr),0),
      pred=eval(parse(text=paste("ozone.pred.",(curr.year-1),"[i,]",sep=""))),
      stderr=eval(parse(text=paste("ozone.stderr.",(curr.year-1),"[i,]",sep="")))))
    assign(paste("ozone.boot",curr.year,sep="."),
      mapply(function(pred,stderr) pmax(rnorm(n.simulations,pred,stderr),0),
      pred=eval(parse(text=paste("ozone.pred.",curr.year,"[i,]",sep=""))),
      stderr=eval(parse(text=paste("ozone.stderr.",curr.year,"[i,]",sep="")))))
    assign(paste("ozone.max4",(curr.year-2),sep="."),
      apply(eval(parse(text=paste("ozone.boot",(curr.year-2),sep="."))),1,
      function(x) x[order(x,decreasing=TRUE)][4]))
    assign(paste("ozone.max4",(curr.year-1),sep="."),
      apply(eval(parse(text=paste("ozone.boot",(curr.year-1),sep="."))),1,
      function(x) x[order(x,decreasing=TRUE)][4]))
    assign(paste("ozone.max4",curr.year,sep="."),
      apply(eval(parse(text=paste("ozone.boot",curr.year,sep="."))),1,
      function(x) x[order(x,decreasing=TRUE)][4]))
    ozone.dv <- (eval(parse(text=paste("ozone.max4",(curr.year-2),sep="."))) + 
      eval(parse(text=paste("ozone.max4",(curr.year-1),sep="."))) + 
      eval(parse(text=paste("ozone.max4",curr.year,sep="."))))/3
    prob.out$ozone_prob[i] <- sum(ozone.dv >= 71)/n.simulations
    assign(paste("pm25.boot",(curr.year-2),sep="."),
      mapply(function(pred,stderr) pmax(rnorm(n.simulations,pred,stderr),0),
      pred=eval(parse(text=paste("pm25.pred.",(curr.year-2),"[i,]",sep=""))),
      stderr=eval(parse(text=paste("pm25.stderr.",(curr.year-2),"[i,]",sep="")))))
    assign(paste("pm25.boot",(curr.year-1),sep="."),
      mapply(function(pred,stderr) pmax(rnorm(n.simulations,pred,stderr),0),
      pred=eval(parse(text=paste("pm25.pred.",(curr.year-1),"[i,]",sep=""))),
      stderr=eval(parse(text=paste("pm25.stderr.",(curr.year-1),"[i,]",sep="")))))
    assign(paste("pm25.boot",curr.year,sep="."),
      mapply(function(pred,stderr) pmax(rnorm(n.simulations,pred,stderr),0),
      pred=eval(parse(text=paste("pm25.pred.",curr.year,"[i,]",sep=""))),
      stderr=eval(parse(text=paste("pm25.stderr.",curr.year,"[i,]",sep="")))))
    ly <- as.numeric(c((curr.year-2):curr.year) %% 4 == 0)
    q <- data.frame(b=rep(c(1,91,182,274),times=3)+rep(ly,each=4),
      e=rep(c(90,181,273,365),times=3)+rep(ly,each=4)); q$b[c(1,5,9)] <- 1;
    assign(paste("pm25.mean",(curr.year-2),sep="."),
      apply(eval(parse(text=paste("pm25.boot",(curr.year-2),sep="."))),1,
      function(x) (mean(x[q$b[1]:q$e[1]]) + mean(x[q$b[2]:q$e[2]]) + 
        mean(x[q$b[3]:q$e[3]]) + mean(x[q$b[4]:q$e[4]]))/4))
    assign(paste("pm25.mean",(curr.year-1),sep="."),
      apply(eval(parse(text=paste("pm25.boot",(curr.year-1),sep="."))),1,
      function(x) (mean(x[q$b[5]:q$e[5]]) + mean(x[q$b[6]:q$e[6]]) + 
        mean(x[q$b[7]:q$e[7]]) + mean(x[q$b[8]:q$e[8]]))/4))
    assign(paste("pm25.mean",curr.year,sep="."),
      apply(eval(parse(text=paste("pm25.boot",curr.year,sep="."))),1,
      function(x) (mean(x[q$b[9]:q$e[9]]) + mean(x[q$b[10]:q$e[10]]) + 
        mean(x[q$b[11]:q$e[11]]) + mean(x[q$b[12]:q$e[12]]))/4))
    pm25.annual <- (eval(parse(text=paste("pm25.mean",(curr.year-2),sep="."))) + 
      eval(parse(text=paste("pm25.mean",(curr.year-1),sep="."))) + 
      eval(parse(text=paste("pm25.mean",curr.year,sep="."))))/3
    assign(paste("pm25.p98",(curr.year-2),sep="."),
      apply(eval(parse(text=paste("pm25.boot",(curr.year-2),sep="."))),1,
      function(x) x[order(x,decreasing=TRUE)][8]))
    assign(paste("pm25.p98",(curr.year-1),sep="."),
      apply(eval(parse(text=paste("pm25.boot",(curr.year-1),sep="."))),1,
      function(x) x[order(x,decreasing=TRUE)][8]))
    assign(paste("pm25.p98",curr.year,sep="."),
      apply(eval(parse(text=paste("pm25.boot",curr.year,sep="."))),1,
      function(x) x[order(x,decreasing=TRUE)][8]))
    pm25.daily <- (eval(parse(text=paste("pm25.p98",(curr.year-2),sep="."))) + 
      eval(parse(text=paste("pm25.p98",(curr.year-1),sep="."))) + 
      eval(parse(text=paste("pm25.p98",curr.year,sep="."))))/3
    prob.out$pm25_prob[i] <- sum(pm25.annual >= 9.05 | pm25.daily >= 35.5)/n.simulations
    if (i %% 1000 == 0) {
      save(prob.out,file=temp.file)
      log.progress(i,"Census Tracts complete.")
    }
  }
  save(prob.out,file=output.file)
  if (file.exists(temp.file)) { unlink(temp.file) }
  log.progress("Saved probability data to",output.file)
}

## Create maps of the census tract probabilities for ozone and PM2.5
if (stage == "maps") {
  ## Load packages, source mapping script
  library(fields); library(sf);
  source("scripts/rmapfuns.R")
  
  ## Check to make sure exceedance probabilities file exists
  prob.file <- file.path(data.dir,paste("excprob_",curr.year-2,"_",curr.year,".Rdata",sep=""))
  if (!file.exists(prob.file) || file.access(prob.file,4) != 0) {
    stop("Missing or unreadable probability file: ",prob.file)
  }
  load(prob.file)
  
  ## Download and process Census tract shapefile, if needed
  tract.file <- file.path(data.dir,"census_tract_shape_2020.Rdata")
  if (!file.exists(tract.file)) {
    shape.name <- "cb_2021_us_tract_500k"
    shape.zip <- file.path(work.dir,"data",paste(shape.name,".zip",sep=""))
    shape.files <- file.path(work.dir,"data",paste(shape.name,c(".shp",".shx",".dbf"),sep=""))
    if (!all(file.exists(shape.files))) {
      if (!file.exists(shape.zip)) {
        download.file(paste0("https://www2.census.gov/geo/tiger/GENZ2021/shp/",shape.name,".zip"),destfile=shape.zip)
      }
      unzip(shape.zip,exdir=data.dir)
    }
    temp <- st_read(dsn=data.dir,layer=shape.name)
    coord <- subset(as.data.frame(st_coordinates(temp)),L1 == 1)
    tract.shape <- data.frame(fips=temp$GEOID[coord$L3],id=coord$L2,lon=coord$X,lat=coord$Y)
    tract.shape <- tract.shape[order(tract.shape$fips,tract.shape$id),]
    coord <- sf_project(pts=tract.shape[,c("lon","lat")],from=st_crs(4269),
      to="+proj=merc +a=6378137 +b=6378137 +lat_ts=0.0 +lon_0=0.0 +x_0=0.0 +y_0=0")
    tract.shape$X <- coord[,1]; tract.shape$Y <- coord[,2];
    save(tract.shape,file=tract.file)
  }
  
  ## Generate ozone and PM2.5 exceedance probability maps for the network assessment app overlays
  load(prob.file); load(tract.file);
  map.dir <- file.path(work.dir,"www/images/")
  conus.tracts <- subset(tract.shape,fips %in% prob.out$CTFIPS)
  tracts <- split(conus.tracts,conus.tracts$fips)
  ozone.col <- assign.colors(prob.out$ozone_prob,range=c(0,1),palette=tim.colors(16)[4:13])
  pm25.col <- assign.colors(prob.out$pm25_prob,range=c(0,1),palette=tim.colors(16)[4:13])
  ctfips <- names(tracts)
  
  ## Ozone exceedance probability map
  png(file=file.path(map.dir,"ozone_prob.png"),width=10000,height=5000,bg="transparent")
  par(mar=c(0,0,0,0))
  plot(x=NULL,y=NULL,type='n',axes=FALSE,xaxs='i',xlab="",xlim=range(conus.tracts$X),
    yaxs='i',ylab="",ylim=range(conus.tracts$Y),main="")
  for (i in 1:length(tracts)) {
    k <- match(ctfips[i],prob.out$CTFIPS)
    add.layer(type="polygon",x=tracts[[i]]$X,y=tracts[[i]]$Y,
      id=tracts[[i]]$id,rescale=FALSE,border=NA,col=ozone.col[k])
  }
  dev.off()
  
  ## PM2.5 exceedance probability map
  png(file=file.path(map.dir,"pm25_prob.png"),width=10000,height=5000,bg="transparent")
  par(mar=c(0,0,0,0))
  plot(x=NULL,y=NULL,type='n',axes=FALSE,xaxs='i',xlab="",xlim=range(conus.tracts$X),
    yaxs='i',ylab="",ylim=range(conus.tracts$Y),main="")
  for (i in 1:length(tracts)) {
    k <- match(ctfips[i],prob.out$CTFIPS)
    add.layer(type="polygon",x=tracts[[i]]$X,y=tracts[[i]]$Y,
      id=tracts[[i]]$id,border=NA,col=pm25.col[k],rescale=FALSE)
  }
  dev.off()
  
  ## Create the probability bar for the app legend
  png(file=file.path(map.dir,"probLegend.png"),width=350,height=70)
  par(mar=c(2.5,1.5,0.5,1.5),cex.axis=1.5,cex.lab=1.5)
  image(x=c(1:10)-0.5,y=1,z=matrix(c(1:10),10,1),xlim=c(0,10),ylim=c(0,1),zlim=c(0,10),
    axes=FALSE,col=tim.colors(16)[4:13])
  axis(side=1,at=seq(0,10,2),labels=paste(seq(0,100,20),"%",sep=""))
  box(); dev.off();
  log.progress("Saved probability maps to",map.dir)
}