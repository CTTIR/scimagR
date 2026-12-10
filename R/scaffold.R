#' Create a New SCI MRI/CT Analysis Project
#'
#' Sets up a workflowr-compatible project skeleton with directory structure,
#' pre-configured YAML files, template Rmd files, CSV templates, and
#' a `.gitignore` tuned for neuroimaging projects.
#' It creates `.here` and an RStudio project file but does not initialise Git
#' or publish a workflowr site. Configuration uses the created absolute root,
#' independent of the calling directory; set `SCIMAGR_PROJECT` after moving it.
#'
#' @param path Character. Directory for the new project.
#' @param title Character. Project title.
#' @param author Character. Author name.
#' @param seed Integer. Reproducibility seed. Default `20260411`.
#' @param open Logical. Open project in RStudio. Default `TRUE`.
#' @return Character. Path to created project (invisible).
#' @export
#' @examples
#' proj <- file.path(tempdir(), "my-sci-study")
#' sci_create_project(proj,
#'   title = "Cervical SCI Longitudinal MRI Analysis",
#'   author = "Jane Doe", open = FALSE
#' )
#' list.files(proj)
#' unlink(proj, recursive = TRUE)
sci_create_project <- function(path,
                               title = "SCI Imaging Analysis",
                               author = "Author Name",
                               seed = 20260411L,
                               open = TRUE) {
  rlang::check_required(path)
  for (name in c("path", "title", "author")) {
    value <- get(name)
    if (!is.character(value) || length(value) != 1L || is.na(value) ||
      !nzchar(value)) {
      cli::cli_abort("{.arg {name}} must be one nonempty string.")
    }
  }
  if (!is.numeric(seed) || length(seed) != 1L || is.na(seed) ||
    !is.finite(seed) || seed < 0 || seed > .Machine$integer.max ||
    seed != round(seed)) {
    cli::cli_abort("{.arg seed} must be a nonnegative integer.")
  }
  yaml_string <- function(x) as.character(jsonlite::toJSON(x, auto_unbox = TRUE))
  comment_text <- function(x) gsub("[\r\n]", " ", x)

  if (dir.exists(path)) {
    cli::cli_abort("Directory already exists: {.path {path}}")
  }

  cli::cli_h1("Creating SCI project: {title}")

  # Create directory structure
  dirs <- c(
    "analysis",
    "code",
    "data/raw/dicom",
    "data/raw/clinical",
    "data/nifti",
    "data/metadata",
    "data/segmentations",
    "data/parameters",
    "data/qc",
    "scripts",
    "results/figures",
    "results/tables",
    "results/models",
    "manuscript"
  )

  for (d in dirs) {
    target <- file.path(path, d)
    if (!dir.create(target, recursive = TRUE, showWarnings = FALSE) &&
      !dir.exists(target)) {
      cli::cli_abort("Cannot create {.path {target}}.")
    }
  }
  path <- normalizePath(path, winslash = "/", mustWork = TRUE)
  writeLines(character(), file.path(path, ".here"))
  writeLines(
    c(
      "Version: 1.0", "", "RestoreWorkspace: No", "SaveWorkspace: No",
      "AlwaysSaveHistory: No", "Encoding: UTF-8"
    ),
    file.path(path, "study.Rproj")
  )
  cli::cli_alert_success("Directory structure created.")

  # CSV templates shipped with the package
  template_dir <- system.file("templates", package = "scimagR")

  # _workflowr.yml
  writeLines(
    c(
      glue::glue("seed: {seed}"),
      "github: null"
    ),
    file.path(path, "analysis", "_workflowr.yml")
  )

  # _site.yml
  writeLines(
    c(
      paste0("name: ", yaml_string(title)),
      "output_dir: ../docs",
      "navbar:",
      paste0("  title: ", yaml_string(title)),
      "  left:",
      '    - text: "Home"',
      "      href: index.html",
      '    - text: "Pipeline"',
      "      menu:",
      '        - text: "00 Orchestrate"',
      "          href: 00-orchestrate.html",
      '        - text: "01 Data"',
      "          href: 01-data.html",
      '    - text: "Analysis"',
      "      menu:",
      '        - text: "02 Descriptive"',
      "          href: 02-descriptive.html",
      '        - text: "03 Lesion"',
      "          href: 03-lesion.html",
      '        - text: "04 Canal"',
      "          href: 04-canal.html",
      '        - text: "05 Longitudinal"',
      "          href: 05-longitudinal.html",
      '    - text: "Advanced"',
      "      menu:",
      '        - text: "06 Sensitivity"',
      "          href: 06-sensitivity.html",
      '        - text: "07 Prediction"',
      "          href: 07-prediction.html",
      '    - text: "Output"',
      "      menu:",
      '        - text: "08 Figures"',
      "          href: 08-manuscript-figures.html",
      '        - text: "09 Report"',
      "          href: 09-report.html",
      '    - text: "About"',
      "      href: about.html",
      '    - text: "Licence"',
      "      href: license.html",
      "output:",
      "  workflowr::wflow_html:",
      "    toc: true",
      "    toc_float: true",
      "    theme: cosmo",
      "    highlight: textmate"
    ),
    file.path(path, "analysis", "_site.yml")
  )

  # 00-config.R
  writeLines(
    c(
      "# Project configuration",
      paste0("# ", comment_text(title)),
      paste0("# Author: ", comment_text(author)),
      glue::glue("# Seed: {seed}"),
      "",
      "library(scimagR)",
      "library(dplyr)",
      "library(ggplot2)",
      "",
      "# Paths; set SCIMAGR_PROJECT after relocating this project.",
      paste0(
        "project_root <- normalizePath(Sys.getenv(\"SCIMAGR_PROJECT\", ",
        encodeString(path, quote = '"'), "), mustWork = TRUE)"
      ),
      'dir_data    <- file.path(project_root, "data")',
      'dir_raw     <- file.path(project_root, "data", "raw")',
      'dir_nifti   <- file.path(project_root, "data", "nifti")',
      'dir_meta    <- file.path(project_root, "data", "metadata")',
      'dir_seg     <- file.path(project_root, "data", "segmentations")',
      'dir_params  <- file.path(project_root, "data", "parameters")',
      'dir_qc      <- file.path(project_root, "data", "qc")',
      'dir_results <- file.path(project_root, "results")',
      'dir_figs    <- file.path(project_root, "results", "figures")',
      'dir_tables  <- file.path(project_root, "results", "tables")',
      'dir_models  <- file.path(project_root, "results", "models")',
      "",
      "# Theme & palettes",
      "ggplot2::theme_set(theme_sci())",
      "",
      glue::glue("set.seed({seed})")
    ),
    file.path(path, "code", "00-config.R")
  )

  # Template Rmds
  rmd_templates <- list(
    "index" = "Home",
    "about" = "About",
    "license" = "Licence",
    "00-orchestrate" = "Pipeline Orchestration",
    "01-data" = "Data Import & Preprocessing",
    "02-descriptive" = "Descriptive Statistics",
    "03-lesion" = "Lesion Analysis",
    "04-canal" = "Spinal Canal Analysis",
    "05-longitudinal" = "Longitudinal Analysis",
    "06-sensitivity" = "Sensitivity Analyses",
    "07-prediction" = "Prediction Models",
    "08-manuscript-figures" = "Manuscript Figures",
    "09-report" = "Summary Report"
  )

  for (name in names(rmd_templates)) {
    rmd_title <- rmd_templates[[name]]
    rmd_content <- c(
      "---",
      glue::glue('title: "{rmd_title}"'),
      paste0("author: ", yaml_string(author)),
      glue::glue("date: \"`r Sys.Date()`\""),
      "output: workflowr::wflow_html",
      "---",
      "",
      "```{r setup, include=FALSE}",
      "knitr::opts_chunk$set(echo = TRUE, warning = FALSE, message = FALSE)",
      'source(here::here("code", "00-config.R"))',
      "```",
      "",
      glue::glue("## {rmd_title}"),
      "",
      "<!-- Add analysis content here -->"
    )
    writeLines(rmd_content, file.path(path, "analysis", paste0(name, ".Rmd")))
  }

  # CSV templates (header-only), shipped in inst/templates
  copied <- file.copy(
    file.path(template_dir, c(
      "imaging_registry.csv", "clinical_data.csv", "qc_segmentation_log.csv"
    )),
    file.path(path, "data", "metadata")
  )
  if (!all(copied)) cli::cli_abort("Could not copy the registry and QC templates.")

  # .gitignore
  writeLines(
    c(
      "# Data (large files)",
      "data/raw/",
      "data/nifti/",
      "data/segmentations/",
      "data/qc/",
      "*.nii",
      "*.nii.gz",
      "*.dcm",
      "",
      "# R artefacts",
      ".Rhistory",
      ".Rdata",
      ".RData",
      ".Ruserdata",
      ".DS_Store",
      "",
      "# Sensitive",
      "*mapping*.csv",
      "",
      "# Output (regenerated)",
      "docs/",
      "results/models/*.rds"
    ),
    file.path(path, ".gitignore")
  )

  cli::cli_alert_success("Templates created.")

  can_open <- open && rlang::is_interactive() &&
    requireNamespace("rstudioapi", quietly = TRUE)
  if (can_open) {
    if (rstudioapi::isAvailable()) {
      rstudioapi::openProject(path, newSession = TRUE)
    }
  }

  cli::cli_alert_success("Project created at {.path {path}}")
  cli::cli_inform(c(
    "i" = "Next steps:",
    " " = "1. Place DICOM files in {.path data/raw/dicom/}",
    " " = "2. Fill in {.path data/metadata/imaging_registry.csv}",
    " " = "3. Fill in {.path data/metadata/clinical_data.csv}",
    " " = "4. Plan the processing steps with {.fn sci_run_pipeline}"
  ))

  invisible(path)
}
