# Offline Android emulator, virtual data only. Run in the folder with both CSVs.
load_export <- function(name){
  d <- read.csv(name, fileEncoding="UTF-8-BOM",colClasses="character",check.names=FALSE,na.strings="")
  stopifnot(nrow(d)==2L,!any(c("pid","name","note") %in% names(d)))
  d[order(d$assessed_at),,drop=FALSE]
}
a <- load_export("device-sorting.csv")
b <- load_export("device-bench.csv")
stopifnot(length(unique(a$patient_id))==1L,length(unique(a$encounter_id))==2L,
          all(a$patient_id==b$patient_id),all(a$encounter_id==b$encounter_id),
          identical(as.numeric(a$total),c(2.67,2.33)),identical(as.numeric(b$total),c(6,8)),
          all(b[["bench@1.left.unit"]]=="cm"), identical(as.numeric(b[["bench@1.left.raw"]]),c(4.5,6.5)),
          identical(as.numeric(b[["bench@1.elapsed.raw"]]),c(7.75,11.2)))
print(data.frame(visit=1:2,sorting=a$total,bench=b$total,left_cm=b[["bench@1.left.raw"]],seconds=b[["bench@1.elapsed.raw"]]))
cat("PASS: two Android exports, two encounters, same synthetic patient, totals, measurements and units.\n")
