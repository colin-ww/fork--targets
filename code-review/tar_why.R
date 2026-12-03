# tar_why(): why would each outdated target rerun? (like Snakemake --reason)
# Uses only exported targets functions; runs _targets.R 4 times (sitrep, outdated x2, network).
# cues:          its own cues that fire (depend = an upstream hash changed, command = code edited, ...)
# changed_deps:  direct upstream globals/targets that are new/changed/outdated themselves
#                (no cue + changed_deps = only reruns because something upstream will rerun first)
tar_why <- function(script = targets::tar_config_get("script"),
                    store = targets::tar_config_get("store")) {
  args <- list(script = script, store = store)
  cues <- do.call(targets::tar_sitrep, args)
  stale_all <- do.call(targets::tar_outdated, c(args, targets_only = FALSE))
  stale_tgt <- do.call(targets::tar_outdated, args)
  edges <- do.call(targets::tar_network, c(args, targets_only = FALSE))$edges
  tibble::tibble(name = stale_tgt) |>
    dplyr::left_join(
      cues |>
        tidyr::pivot_longer(-name, names_to = "cue", values_to = "fired") |>
        dplyr::filter(fired %in% TRUE) |>
        dplyr::summarise(cues = toString(cue), .by = name),
      by = "name"
    ) |>
    dplyr::left_join(
      edges |>
        dplyr::filter(from %in% stale_all) |>
        dplyr::summarise(changed_deps = toString(from), .by = to),
      by = c(name = "to")
    )
}
