suppressPackageStartupMessages({library(dplyr); library(arrow); library(data.table)})
set.seed(1)
n <- 2e6
df <- tibble(
  id = sprintf("%010d", sample.int(1e9, n)),
  prov = factor(sample(c("10","11","12","13","24","35","46","47","48","59","60","61","62"), n, TRUE)),
  inc = round(rlnorm(n, 10, 1), 2),
  n_hh = sample.int(8L, n, TRUE),
  flag = sample(c(TRUE, FALSE, NA), n, TRUE),
  dt = as.Date("2020-01-01") + sample.int(2000, n, TRUE),
  ts = as.POSIXct("2026-01-01", tz = "America/Edmonton") + sample.int(1e7, n, TRUE),
  pc = sample(c("T2S 1A1", "K1A 0B1", NA), n, TRUE)
)
dir <- tempfile(); dir.create(dir)
time_it <- function(expr) as.numeric(system.time(expr)["elapsed"])
res <- list()
f <- file.path(dir, "x")
for (fmt in c("rds", "qs2", "parquet_arrow", "parquet_nano")) {
  w <- switch(fmt,
    rds = time_it(saveRDS(df, f)),
    qs2 = time_it(qs2::qs_save(df, f)),
    parquet_arrow = time_it(arrow::write_parquet(df, f)),
    parquet_nano = time_it(nanoparquet::write_parquet(df, f)))
  sz <- file.size(f) / 1e6
  r <- switch(fmt,
    rds = time_it(x <- readRDS(f)),
    qs2 = time_it(x <- qs2::qs_read(f)),
    parquet_arrow = time_it(x <- arrow::read_parquet(f)),
    parquet_nano = time_it(x <- nanoparquet::read_parquet(f)))
  same <- isTRUE(all.equal(df, x, check.attributes = TRUE))
  res[[fmt]] <- tibble(format = fmt, write_s = w, read_s = r, MB = round(sz, 1), identical = identical(df, x), all_equal = same, class_back = paste(class(x), collapse = "/"))
  unlink(f)
}
print(bind_rows(res))
cat("in-memory MB:", round(as.numeric(object.size(df)) / 1e6), "\n")

# fidelity on tricky types (small)
tricky <- list(
  data.frame_plain = data.frame(a = 1:3, b = letters[1:3]),
  data.table_keyed = setkey(data.table(a = 3:1, b = letters[1:3]), a),
  tibble_listcol = tibble(a = 1:2, l = list(1:3, "x")),
  difftime = tibble(d = as.difftime(c(1, 2), units = "mins")),
  int64 = tibble(x = bit64::as.integer64(c("9007199254740993", "1"))),
  col_attr = { x <- tibble(a = 1:2); attr(x$a, "label") <- "Count"; x },
  ordered = tibble(o = factor(c("lo", "hi"), levels = c("lo", "hi"), ordered = TRUE)),
  rownames = data.frame(a = 1:2, row.names = c("r1", "r2")),
  posix_tz = tibble(t = as.POSIXct("2026-06-01 12:00", tz = "America/Edmonton")),
  hms = tibble(h = hms::as_hms(c(3600, 60)))
)
fid <- lapply(names(tricky), function(nm) {
  obj <- tricky[[nm]]
  rt <- function(w, r) tryCatch({ w(obj, f); y <- r(f); unlink(f); if (identical(obj, y)) "identical" else if (isTRUE(all.equal(obj, y))) "all.equal" else "DIFFERS" }, error = function(e) "ERROR")
  tibble(case = nm,
    qs2 = rt(qs2::qs_save, qs2::qs_read),
    arrow = rt(function(o, p) arrow::write_parquet(o, p), arrow::read_parquet),
    nanoparquet = rt(function(o, p) nanoparquet::write_parquet(o, p), nanoparquet::read_parquet))
})
print(bind_rows(fid), n = 50)
