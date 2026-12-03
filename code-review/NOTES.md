# targets code review (fork notes)

- **Reviewed:** upstream `ropensci/targets` @ `56317c8` (1.12.1.9000, Nov 29 2026) = this fork's `main`. Review date: 2026-12-03.
- **Branch:** `0-code-review` (notes + fork-only tests). Never PR this to upstream.
- **Fork issues:** [#1](https://github.com/colin-ww/fork--targets/issues/1)–[#7](https://github.com/colin-ww/fork--targets/issues/7): bugs and things worth filing upstream. Everything else is here.
- **Tests:** `tests/testthat/test-zz-code-review.R` (19 tests). Run: see [Tests](#tests).

## Contents

1. [Verdict](#verdict)
2. [Bugs found (fork issues)](#bugs)
3. [Gotchas (documented by "pin" tests)](#gotchas)
4. [Errors, warnings, messages](#errors)
5. [Style, lint, tests, performance](#style)
6. [Dependencies](#deps)
7. [Upstream issues + PRs](#upstream)
8. [Features worth adding (ideas from Python tools etc.)](#features)
9. [Helpers / wrappers users would want](#helpers)
10. [Parquet as default? (your question)](#parquet)
11. [Maintainer + ecosystem](#ecosystem)
12. [For sc-nts-frame](#frame)
13. [Tests](#tests)


## <a name="verdict"></a>1. Verdict

- **Solid core, thin edges.** 1628 upstream tests, 0 failures here (54 skipped: clustermq, AWS, GCP, torch, keras not installed), ~3 min. 100% line coverage is a stated policy (`# nocov` only for interactive/cloud bits). The scheduling/hashing/metadata core held up in every probe.
- **Where bugs live: the option plumbing.** Each option is spelled out in ~10 places (`options_init`, `options_new`, R6 fields, `initialize`, `export`, `import`, `reset`, getters, setters, validators, `tar_option_set()`, `tar_option_get()`, `tar_target_raw()`). Not DRY, so copy-paste slips get through:
  - upstream issue 1587 (Apr 2026): `tar_validate()` rejected `error = "trim"` that `tar_option_set()` accepted (hard-coded list out of sync)
  - upstream PR 1606 (Nov 29): `tar_option_with()` didn't restore unset options
  - new here: [#1](https://github.com/colin-ww/fork--targets/issues/1), 3 validators check the wrong variable
  - Coverage doesn't catch these: the lines run, they just test the wrong thing. A table-driven option spec would fix the class of bug; upstream won't take a refactor that big, so file the point fixes.
- **Your memory of "skip error + tar_manifest PR":** no such PR. Closest: issue 1587 (`error = "trim"` vs `tar_validate()`, by `koefoeden`, Apr 2026) and PR 1599 (`tar_manifest()` column by column, same author, Oct 2026). Probably merged in memory. Same contributor also found the `error = "trim"` + crew hang (discussion 1481, 2025).
- **Robust enough for production?** Yes, with the gotchas below in mind. Riskiest for you: [#2](https://github.com/colin-ww/fork--targets/issues/2) (`tar_destroy()` + store typo) and [#6](https://github.com/colin-ww/fork--targets/issues/6) part 2 (`error = "trim"` exits 0).


## <a name="bugs"></a>2. Bugs found (fork issues)

| # | What | Severity | Upstream? | Size |
|---|---|---|---|---|
| [#1](https://github.com/colin-ww/fork--targets/issues/1) | `validate_debug/workspaces/workspace_on_error` check `trust_timestamps` (copy-paste); `tidy_eval = NA` unchecked → late cryptic error | low-med | yes | XS |
| [#2](https://github.com/colin-ww/fork--targets/issues/2) | `tar_destroy()` deletes any dir `store` points at, no store check, no prompt non-interactively. Verified: wiped a scratch project | **high** (data loss, rare) | yes | S |
| [#3](https://github.com/colin-ww/fork--targets/issues/3) | `aws_s3_exists()` drops `s3_force_path_style`, `seconds_timeout`, `close_connection` | low-med | yes | XS |
| [#4](https://github.com/colin-ww/fork--targets/issues/4) | trust gate (1.12.1): blocks tarchetypes' own formats non-interactively; `TAR_ASK` conflates "trust stores" + "don't confirm deletes"; asks on every read | med (UX) | Discussion first | M |
| [#5](https://github.com/colin-ww/fork--targets/issues/5) | typo'd `TAR_PROJECT` silently uses built-in defaults (`_targets/`); YAML Norway problem in project names | med (gotcha) | yes | S |
| [#6](https://github.com/colin-ww/fork--targets/issues/6) | error condition lacks the target name; `error = trim/continue/abridge/null` → `tar_make()` exits 0 | med | yes | S |
| [#7](https://github.com/colin-ww/fork--targets/issues/7) | nits: `tar_option_unset()` deprecated name crash, `seed` coercion (2^31 → NA = no seeds), `garbage_collection` type split, unvalidated NAs, typos in user-facing text | low | typos PR | XS |

How found: probing scripts in scratch projects; `codetools::findGlobals()` scan of R6 methods for bare field names (#1); unused-argument scan over the namespace (#3); `codespell` (#7).


## <a name="gotchas"></a>3. Gotchas (documented by "pin" tests)

Behaviour that's by design or documented, but bites:

- **Target named like a global function** (`tar_target(clean, ...)` + `clean <- function()`): warning, then the target shadows the function in the graph. `y = clean(2)` still *calls* the function (R skips non-functions in call position) but only *depends on* the target. Edit the function → `y` is **not** outdated. Pin test.
- **`format = "parquet"`** returns a tibble for a plain `data.frame` (`df[, "a"]` then returns a tibble, not a vector, once tibble is loaded). See [§10](#parquet).
- **`format = "auto"`** = `"file"` or `"qs"` only. Never parquet.
- **Default `format` is `"rds"`**, the slowest (gzip): 8 s vs 1 s write on 2M rows ([§10](#parquet)). Set `tar_option_set(format = "qs")` in every project (you already do).
- **Non-stop error modes exit 0** ([#6](https://github.com/colin-ww/fork--targets/issues/6)): check `tar_errored()` after `tar_make()` in scripted runs.
- **`tar_target(garbage_collection = 1)` = `FALSE`** ([#7](https://github.com/colin-ww/fork--targets/issues/7)).
- **`tar_source()` with a missing file** only *messages*; the pipeline then fails later with "could not find function".
- **Env vars aren't tracked.** Anything read via `Sys.getenv()` inside a target needs `cue = tar_cue("always")` on a small target that returns the value (your `cfg_raw` pattern is right), or `tarchetypes::tar_change(..., change = Sys.getenv(...))`.
- **Package-level objects are hashed if they're globals:** a box module (`pkg <- box::use(...)`), an R6 generator, an environment, a config list. A package update changes the hash → everything downstream reruns (your B0). `pkg::fn()` isn't tracked at all.
- **Trust gate** ([#4](https://github.com/colin-ww/fork--targets/issues/4)): since 1.12.1, non-interactive `tar_read()` of `tar_format()`/`tar_repository_cas()`/`tarchetypes::tar_nanoparquet()` targets errors unless `TAR_ASK=false`.
- **`as_job = TRUE`** (RStudio jobs) deparses the call and runs it in a fresh session with `importEnv = FALSE`: `tar_make(names = any_of(my_vec), as_job = TRUE)` fails (no `my_vec`).


## <a name="errors"></a>4. Errors, warnings, messages

Probed ~20 common mistakes. Most messages are good: they name the problem, often the fix, and link the manual.

- **Good:** duplicate names, cycles (suggests `tar_igraph()` + `igraph::find_cycle()`), `tar_make()` inside `_targets.R` (recursion guard), branching over empty/unknown targets, missing `format = "file"` files, parquet on a non-data-frame, unknown package, script not ending in a list (explains the fix), `names` typo (tidyselect strict since 1.12.0), name collisions with globals (warns + says how to silence).
- **Could be better:**
  - target errors don't name the target in the condition ([#6](https://github.com/colin-ww/fork--targets/issues/6))
  - NA options fail late with "missing value where TRUE/FALSE needed" ([#1](https://github.com/colin-ww/fork--targets/issues/1))
  - `tar_option_unset("trust_object_timestamps")` → "cannot add bindings to a locked environment" ([#7](https://github.com/colin-ww/fork--targets/issues/7))
  - validation message lists deprecated `"workspace"` as a valid `error` value ([#7](https://github.com/colin-ww/fork--targets/issues/7))
  - `_targets.R` ending in `NULL` → "! empty pipeline" with the default reporter only; silent with `reporter = "silent"`. Fine.
  - typo'd `TAR_PROJECT`: nothing at all ([#5](https://github.com/colin-ww/fork--targets/issues/5))


## <a name="style"></a>5. Style, lint, tests, performance

- **lintr** with the repo's `.lintr`: 42 lints, all trivial (40 `pipe_consistency` in roxygen examples mixing `%>%`/`|>`, 2 `seq_len(length(x))`). Clean.
- **codespell:** 5 real typos, 2 user-facing ([#7](https://github.com/colin-ww/fork--targets/issues/7)).
- **Style:** consistent, explicit, base R + R6, `R >= 3.5` (so no native pipe in package code). Verbose by design: e.g. `tar_option_set()` is 26 `if_any(is.null(x), NULL, tar_options$set_x(x))` lines. Readable, but not DRY ([§1](#verdict)).
- **Duplicated definitions** were found upstream by the Jarl linter (issue 1569, fixed Feb 2026): another sign that a linter pass beyond lintr pays off.
- **Tests:** ~1600 unit tests + manual `tests/interactive/`, `tests/hpc/`, `tests/aws/`. Gaps found: NA inputs to options; `tar_destroy()` on a non-store; arg pass-through in AWS helpers (mocking would catch these). Tests use `tar_test()` (temp dir, resets options and `TAR_ASK`).
- **Performance:** recent work targets 100k–1M-target pipelines (issues 1597/1598 → PRs 1599/1600, Oct 2026: 4–5× faster `tar_manifest()`, fewer file stats). For pipelines your size (~20 targets) overhead is negligible; time is all in your targets. Real wins for you: `format = "qs"` (have it) and `qs2` threads for big objects (`tar_resources(qs = tar_resources_qs(nthreads = 4))`).


## <a name="deps"></a>6. Dependencies

16 Imports, all mainstream and actively maintained: `R6`, `rlang`, `cli`, `tibble`, `tidyselect`, `vctrs` (r-lib/tidyverse); `data.table` (fast meta read/write, `fread`/`fwrite`); `igraph` (DAG, topological sort, cycles); `callr`, `ps` (process isolation, PID checks); `secretbase` (hashing; by the `mirai` author); `codetools` (finding globals, base-R recommended pkg); `yaml`; `knitr`; `prettyunits`; `base64url`.

- **Fine overall: not excessive** for what it does. Heaviest are `igraph` (compiled, had breaking changes: upstream PR 1389) and `data.table`, both justified.
- **Could be lighter:** `knitr` is in Imports only for Target Markdown (`tar_engine_knitr()`), could be Suggests; `base64url` (last release 2018, 6 uses) could be replaced by `secretbase`/base R. Minor.
- **Suggests** is long (36) because of the many backends (AWS, GCP, clustermq, future, crew, keras, torch, fst, arrow...). Normal for this package.


## <a name="upstream"></a>7. Upstream issues + PRs (as of 2026-12-03)

**Open: 0 issues, 0 PRs.** The maintainer closes fast (most in 1–3 days) and routes help/ideas to [GitHub Discussions](https://github.com/ropensci/targets/discussions) (CONTRIBUTING.md: issues = maintenance + feature requests; "propose an idea in a discussion before contributing code"; security: private reporting since Nov 19 2026). So "examine open issues" = recent closed ones + open discussions:

| Date | # | What | Scope / fix | Effort | Helpful? | Maintainer |
|---|---|---|---|---|---|---|
| Nov 29 2026 | PR 1606 | `tar_option_with()` restores unset options | save/restore raw fields | S | yes (bug) | merged same week, "looks good" |
| Nov 29 | issue 1605 | `tar_load` hanging-comma errors via `tar_make` | (closed, bug) | ? | ? | closed |
| Nov 19 | issue 1603 | progress bar showing remaining | feature | ? | nice | closed |
| Nov 18–19 | issue 1602 / PR 1604 | **security:** arbitrary code exec from a shared store's custom-format read fn (CWE-95) | trust gate in `tar_read/load/workspace` + SECURITY.md; 1.12.1 released next day | M | yes, important; side effects → [#4](https://github.com/colin-ww/fork--targets/issues/4) | fixed in 1 day, thanked reporter |
| Oct 29 | issue 1601 | `format = "file"` returning `character(0)` is never rerun | labelled feature, closed | S | edge case | closed |
| Oct 16–26 | issues 1597/1598, PRs 1599/1600 | big-pipeline speed: file info only for live objects; manifest column by column | perf | M | yes (100k+ targets) | "open to it, PR would be great", merged |
| Sep 3 | issue 1594 | input-addressed storage | feature | L | niche | closed |
| Jul 24 | issue 1591 | `tar_read()` re-downloads unchanged CAS `format = "file"` targets | perf | S | CAS users | closed |
| May 12–13 | issue 1588 | wrap description text in graphs | `label_width` wraps, new `label_length` | S | nice | done next day |
| Apr 28–29 | issue 1587 | `tar_validate()` rejected `error = "trim"` | harmonized option lists | XS | yes (bug) | fixed next day |
| Apr 21 | issue 1582 | ggplot2 objects carry the target's environment | bug | ? | memory/size | closed |
| Mar 2026 | issues 1573/1574/1577 | per-target logging; attribute to skip downstream invalidation; surface purrr/cli progress bars | features | M | 1577 nice | closed |
| Feb 2026 | issues 1563/1566/1569 | warn on misspelled `names` → `strict = TRUE`; R-devel hash stability; duplicated fns | fixes | S | yes | fixed |

**Open discussions worth knowing (Ideas/Help):**
- "Monitoring memory and CPU usage" (Sep 2026, unanswered) → see [§8](#features) peak memory
- "Proposal: cache marshalled target values for custom formats" (Apr 2026, Ideas)
- "External databases for metadata management" (maintainer, Jan 2025, Ideas): meta in SQLite/DuckDB instead of text files
- "Object storage with Rclone" (maintainer, Mar 2025, Ideas)
- "compatibility with `pkgload::load_all()`" (maintainer, Jan 2024, Ideas)
- "1 million targets challenge" (maintainer, Mar 2025)
- Show and tell: `{tarpolyglot}` (Jul 2026, R + Python/other languages), Docker + DuckDB + renv, `{condathis}` CLI tools

Not read in detail: issues 1601, 1603, 1605 (titles only); discussions page 2. GitHub API was blocked from this session for upstream, so this came from the public web pages.


## <a name="features"></a>8. Features worth adding (ideas from Python tools etc.)

Ranked by value for typical users (and you):

1. **"Why does this rerun?"** per target, which cue fired and which upstream object changed. Snakemake: `--reason`, `--list-changes code|input|params`; DVC: `dvc status`; drake had `deps_profile()`. targets has `tar_sitrep()` (cues) + `tar_outdated()` but nothing joins them. Prototype: [`code-review/tar_why.R`](tar_why.R) (uses only exported fns, tested). → upstream Discussion (Ideas).
2. **Per-target retries on error** (`tar_target(..., retries = 3, retry_delay = 30)`): Prefect, Airflow, Dagster, Snakemake `--retries`. targets only retries cloud/network I/O and crashed crew workers. Flaky DB connections (Oracle `ORA-12541`) are the classic case. Workaround: wrap the command in `purrr::insistently()` / a `with_retry()` helper.
3. **Fail at the end** for non-stop error modes ([#6](https://github.com/colin-ww/fork--targets/issues/6)): Snakemake `--keep-going` still exits non-zero.
4. **Run history**: each `tar_make()` overwrites `_targets/meta/progress`. Dagster/Prefect keep a run log (start, end, what ran, errors, code version). A `_targets/meta/runs` append-only file + `tar_runs()` would cover your "run record" plan.
5. **Peak memory per target** in `tar_meta()` (Snakemake `benchmark:` records max RSS). Today: `seconds` + `bytes` (on disk) only; `autometric` logs memory for crew workers. Discussion from Sep 2026 asks for exactly this.
6. **Data checks attached to targets** (Dagster asset checks, Kedro hooks): e.g. `tar_target(x, ..., check = ~ nrow(.x) > 0)`. Today: separate validation targets, or `tarchetypes::tar_hook_*`.
7. **Freeze/pin a target** ("don't rerun this even if outdated, until I say so"): Snakemake `--omit-from`, Dagster partitions. Today: `tar_cue(mode = "never")` (only if already built), or `names = !...` + `shortcut = TRUE` like your skip-T1 runs. A first-class `tar_freeze(names)` stored in the project would be safer than remembering the `names` filter.
8. **Warn on unknown `TAR_PROJECT`** ([#5](https://github.com/colin-ww/fork--targets/issues/5)).
9. **Trust "once"** for the store trust gate ([#4](https://github.com/colin-ww/fork--targets/issues/4)).
10. **Metadata in DuckDB/SQLite** (maintainer's own idea): would make `tar_meta()` history/run queries easy. Big.

Already covered (don't request): dry run = `tar_outdated()`/`tar_visnetwork()`; partitions = dynamic branching; parameter sweeps = `tarchetypes::tar_map()`; time-based expiry = `tarchetypes::tar_age()`; multiple pipelines = projects in `_targets.yaml`; cloud = AWS/GCP/CAS; reports = `tar_quarto()`; parallel = `crew`.


## <a name="helpers"></a>9. Helpers / wrappers users would want

Things many users hand-roll (you did several in `run_prod.R`):

- **`tar_why()`** ([§8](#features) 1): prototype here.
- **Run summary**: name, minutes, size, built when, warnings, errors, for the last run. You do this with `tar_meta() |> filter(type == "stem") |> ...` twice in `run_prod.R`. A `tar_summary()` = `tar_progress()` ⨝ `tar_meta(fields = c(seconds, bytes, time, warnings, error))` would be a nice upstream/tarchetypes helper.
- **Warnings/errors report** after a run: `tar_meta(fields = c(warnings, error), complete_only = TRUE)`. Note warnings are cut at 2048 chars and 50 warnings.
- **"Stop if anything errored"**: `if (length(tar_errored())) stop("errored: ", toString(tar_errored()))`.
- **Env-var-tracked config target** (`tar_target(cfg_raw, ..., cue = tar_cue("always"))` → small `cfg_*` slices): a documented pattern would help; tarchetypes `tar_change()`/`tar_force()` exist but are little known.
- **Format shortcuts**: already in tarchetypes: `tar_qs()`, `tar_parquet()`, `tar_nanoparquet()`, `tar_file_read()`, `tar_files_input()`.


## <a name="parquet"></a>10. Parquet as default? (your question)

**Today:** default `format = "rds"`. `"auto"` = `"file"` (if it returns existing paths) else `"qs"` (qs2). No "parquet if data frame, else qs2" mode.

**Benchmark** (`code-review/bench_formats.R`, 2M rows × 8 cols: id string, factor, double, int, lgl+NA, Date, POSIXct, string+NA; 232 MB in RAM):

| format | write s | read s | MB on disk | identical after round trip |
|---|---|---|---|---|
| rds (default) | 7.9 | 2.4 | 36 | yes |
| qs (qs2) | 1.0 | 1.2 | 37 | yes |
| parquet (arrow, snappy) | 1.4 | 0.1* | 51 | yes (this tibble) |
| parquet (nanoparquet) | 0.8 | 1.0 | 50 | **no** (types/class) |

\* arrow reads lazily (ALTREP), so real read cost shows up later.

**Round-trip fidelity** (small cases):

| case | qs2 | arrow parquet | nanoparquet |
|---|---|---|---|
| plain data.frame | identical | **becomes tibble** | differs |
| keyed data.table | all.equal | all.equal | differs |
| list column (mixed types) | identical | **error** | error |
| difftime | identical | **units change** | differs |
| integer64, labelled col, ordered factor, POSIXct tz, hms | identical | identical | differs |
| row names | identical | **dropped** | differs |

**Recommendation:**
- **Don't** make parquet an automatic default. It silently changes objects (data.frame → tibble changes `df[, "a"]` semantics; row names and difftime units lost; mixed list columns fail). An "auto" that picks by object type would make a target's *type* depend on its data.
- **Do** keep `tar_option_set(format = "qs")` as the project default (8× faster writes than rds, exact round trip of anything).
- **Use `format = "parquet"` explicitly** for big final tibbles you want readable *outside* R/targets: DuckDB (`read_parquet('_targets_prod/objects/tbl_stratify')`), Python, SAS 9.4M8+/Viya, `arrow::open_dataset()`. E.g. `tbl_stratify`, `tbl_bufsef`. Cost: `arrow` in the project's packages.
- Avoid `tarchetypes::tar_nanoparquet()`/custom `tar_format()` for this now: they trigger the 1.12.1 trust gate on every non-interactive `tar_read()` ([#4](https://github.com/colin-ww/fork--targets/issues/4)). Built-in `"parquet"` doesn't.
- Upstream feature request? A `format = "auto"` variant for data frames is defensible only as opt-in; low priority. Not worth an issue.


## <a name="ecosystem"></a>11. Maintainer + ecosystem

- **Maintainer:** Will Landau (Eli Lilly; Lilly is copyright holder and funder in DESCRIPTION). Very responsive (most issues closed in 1–3 days), writes most code, accepts focused PRs after a discussion. Took over from his own `drake` (superseded by targets).
- **Also maintains** (verified on CRAN: `targets` 1.12.1, `tarchetypes` 0.14.2, `crew` 1.3.3; from memory, not re-checked: `crew.cluster` (SLURM/SGE/PBS/LSF), `crew.aws.batch`, `autometric` (CPU/memory logging), `stantargets`, `jagstargets`, `gittargets`, `instantiate`).
- **`crew`** (worker launcher, Landau) is built on **`mirai`/`nanonext`** (Charlie Gao, Posit; `mirai` 2.7.4). `crew` is the recommended parallel backend: `tar_option_set(controller = crew::crew_controller_local(workers = 4))`. `clustermq`/`future` backends are legacy (`tar_make_clustermq()`, `tar_make_future()` still exist).
- **Often used together:** `tarchetypes` (archetypes: `tar_map`, `tar_quarto`, `tar_age`, `tar_change`, format shortcuts), `crew`/`crew.cluster`, `qs2`, `arrow`/`nanoparquet`, `quarto`, `renv`, `visNetwork`. CRAN reverse imports of targets: geotargets, gittargets, jagstargets, nlmixr2targets, ravepipeline, sqltargets, tarchetypes, tarchives, tarpolyglot.
- **Bus factor:** essentially 1 maintainer. Mitigated by rOpenSci peer review/hosting, Lilly funding, MIT license, large user base.


## <a name="frame"></a>12. For sc-nts-frame

What I looked at: `_targets.R`, `_targets.yaml`, `run_prod.R`, STATUS.md B0. Concrete, small:

- **`error = "trim"` exits 0** ([#6](https://github.com/colin-ww/fork--targets/issues/6)). `run_prod.R` prints warnings/errors from `tar_meta()` (good), but nothing stops the script. Add after `tar_make()`: `if (length(tar_errored())) stop("errored: ", toString(tar_errored()))`, before the `rvs_*` steps run on stale values.
- **`_targets.yaml` has absolute store paths** (`/home/jovyan/workspace/repositories/sampling-frame/_targets_prod`). Relative (`store: _targets_prod`) works since `run_prod.R` `setwd(here::here())`, survives a repo rename/move (STATUS.md §4.11 rename plan), and avoids [#2](https://github.com/colin-ww/fork--targets/issues/2)-style accidents. Also add `main:` with an obviously wrong store if you never use it, e.g. `store: _targets_main_unused`, so a typo'd `TAR_PROJECT` ([#5](https://github.com/colin-ww/fork--targets/issues/5)) doesn't land in `_targets/`.
- **Never run `tar_destroy()` from a script** without checking `tar_config_get("store")` first ([#2](https://github.com/colin-ww/fork--targets/issues/2)).
- **B0 "why did it rerun":** `code-review/tar_why.R` answers it directly (which cue, which changed function/target) in 1 call. Copy it into the frame repo's helpers if useful.
- **Skip-T1 runs:** `tar_make(names = !starts_with("tbl_t1"), shortcut = TRUE)` works as intended (`tbl_imputed` uses the stored T1). Alternative that can't be forgotten in a copy-pasted run script: an env var + `cue = if (freeze_t1) tar_cue("never") else tar_cue()` on the 2 T1 targets (`"never"` still builds a target that has no stored value).
- **Parquet:** `tbl_stratify` (the frame) as `format = "parquet"` would let DuckDB/SAS read it straight from the store ([§10](#parquet)); check it's a tibble/data.frame without list columns first.
- **`cfg_verb_test` returning `NULL`** with `cue = "always"`: fine; its value is `NULL` every time so downstream never reruns from it.


## <a name="tests"></a>13. Tests

`tests/testthat/test-zz-code-review.R`, fork only. 19 tests:
- **known bug** (6): assert the wanted behaviour, skipped unless `CR_KNOWN_BUGS=true`. Each names its fork issue. Fail today, as intended.
- **pin** (11): document current gotchas; pass today. If upstream changes one, the test fails → update these notes.
- **helper** (2): `tar_destroy()` on a real store; `tar_why()` prototype.

```sh
# from the repo root; TAR_NOT_CRAN is targets' own switch for its slow tests
TAR_NOT_CRAN=true NOT_CRAN=true Rscript -e 'testthat::test_local(".", filter = "zz-code-review")'
CR_KNOWN_BUGS=true TAR_NOT_CRAN=true NOT_CRAN=true Rscript -e 'testthat::test_local(".", filter = "zz-code-review")'
# full suite (~3 min): drop the filter
```

Results 2026-12-03 (R 4.x, Linux): full suite 1628 tests / 0 failed / 54 skipped; this file 19 / 0 failed / 6 skipped (known bugs).
