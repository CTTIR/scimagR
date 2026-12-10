# scimagR SCT integration and real-data validation implementation plan

**Goal:** Deliver a locally installed, reproducible scimagR/SCT workflow with verified real image execution, failure recovery, quantitative validation, and corrected package defects.

**Architecture:** Keep external tools optional and independently versioned. Preserve the existing planning API; add an explicit manifest-driven image runner with recorded commands, input/output fingerprints and durable per-step receipts. Separate raw source data, derived results, package tests and scientific performance claims.

**Tech stack:** R >= 4.1, testthat 3, SCT 7.4 (pinned stable release), its isolated Python 3.11 environment, pydicom, dcm2niix, NIfTI validation and standard SCT evaluation tools.

**Spec:** The scope and acceptance contract below records the requested exhaustive audit, online dataset/code research, local installation, deep integration, iterative real-data testing and refinement.

## Scope and acceptance contract

1. Read all functional R/Python modules, tests, vignettes and packaging/CI configuration. Maintain a function-to-test/real-data coverage matrix and a prioritised finding log.
2. Research current official SCT interfaces and related open-source pipelines; record versions, primary URLs, licences and useful design lessons. Research open datasets broadly and distinguish downloadable/licensed data, gated data, synthetic lesions and model-training overlap.
3. Install a durable, isolated local SCT toolchain and DICOM conversion support; verify installed binaries, dependencies, commands and inherited CPU restrictions.
4. Repair demonstrated defects with regression tests that fail before the fix. Preserve old API behavior where safe; document intentional stricter validation.
5. Provide an executable image workflow that cannot call a missing, stale or failed output complete, does not overwrite raw images, and resumes only when receipts and file content match.
6. Exercise real public images through cord segmentation, SCI lesion inference where appropriate, vertebral labelling, morphometry, lesion analysis and QC. Evaluate masks/geometry and metrics quantitatively against available reference masks. Real data integration success and clinical generalisation remain separate conclusions.
7. Test DICOM helpers with synthetic/deidentified fixtures and actual converters, including nested metadata, partial failures and stable ID mapping.
8. Complete the package suite, source build/check, coverage and lint review; independently review the final diff. Install the tested package locally and leave repeatable entrypoints plus a final handover and receipts.

## Global constraints

- Start from `b5ed612ec78c5e8048e691685bf5bab7c2694d46`; an isolated worktree on branch `audit/sct-integration-20261210`.
- Original main checkout stays intact. No publication or changes to remote branches in this plan.
- Preserve effective configured author and committer identity; verify before commits. No generated attribution or co-author trailers.
- All compute uses the machine's shared resource budget; BLAS/OpenMP threads one unless explicitly budgeted. Preserve other sessions' services and inspect shared GPU leases before acquiring a GPU.
- Use a unique encrypted temporary workspace and a separate durable local evidence directory.
- Install in a dedicated local toolchain directory; store source datasets and derived validation results under the evidence root. Record exact URLs, licences, sizes and checksums; do not redistribute restricted/unclear data in the package.
- Initial data/tool allocation target <= 25 GiB; inspect free space before expansion. Use a diverse, documented subset instead of blindly downloading entire cohorts.
- No inference/test result is a clinical safety or external validation claim. Training overlap, healthy-control data and synthetic lesions are disclosed in each result.
- No dataset access terms are accepted on the user's behalf; request-controlled data stay research leads unless already openly accessible.

## Review focus

- Zero-byte, truncated, stale or geometrically mismatched masks must never become successful checkpoints.
- Relative paths, spaces, quotes, Unicode, duplicate basenames and path traversal must not corrupt commands or raw source images.
- Interrupted or partial multi-output runs must preserve prior complete results and rerun incomplete work.
- Missing/unknown dates, IDs and QC grades must not create falsely evaluable records or silently misjoin subjects.
- DICOM sequences, unreadable files and reused mapping files must not leak the explicitly targeted identifiers or report full completion after partial failure.

## Task 1: Baseline, audit and research

**Files:** evidence `BASELINE-AUDIT.md`, `DATASET-RESEARCH.md`, `CODE-RESEARCH.md`, `baseline-tests.log`, `progress.md`.
**Consumes:** current source and primary upstream references.
**Produces:** prioritised reproducible findings, source/licence manifest and the exact installed tool versions for later tasks.

- [x] Record original source SHA, status, test environment, all package functions and module coverage.
- [x] Run baseline `testthat::test_local(reporter="summary")`; record skips and environment failures separately.
- [x] Research SCT, spine-generic, SCIsegV2, contrast-agnostic segmentation, TotalSpineSeg, ivadomed, SCT reference tests, DICOM tooling and CT limitations.
- [x] Research SCT testing/course fixtures, Spine Generic, SCI lesion datasets, MS/lesion cohorts, OpenNeuro and vertebral CT datasets. Record direct access versus controlled access and training overlap.
- [x] Select small licensed test sources with cord/vertebral references plus distinct real SCI lesions if obtainable. Pin every download and retain immutable source files.

**Verification:** reports cite primary sources; each high-priority finding has a reproducer; baseline log is retained.

## Task 2: Isolated machine toolchain

**Files:** A versioned `sct-7.4/` installation, local activation/launcher files, evidence `INSTALLATION.md`, installation logs and inventory JSON.
**Consumes:** pinned stable release, official installer and licence review from Task 1.
**Produces:** explicit `SCT_DIR`, executable PATH and `PYTHON_BIN` for all later test commands without modifying unrelated Python/R environments.

- [x] Download the official pinned source/installer and inspect installation behavior before running it.
- [x] Install SCT in an owned directory. Prevent unrequested shell startup modifications; retain installer provenance and any minimal adaptation diff.
- [x] Install dcm2niix and pydicom in isolated local tool locations, record versions and release checksums.
- [x] Run `sct_check_dependencies`, `sct_version`, dcm2niix version and pydicom import tests; distinguish optional GUI checks on headless execution.
- [x] Verify `os.sched_getaffinity(0)`, tool thread settings and GPU visibility. Install CPU inference first if no safe GPU lease is available.
- [x] Run a small official SCT reference-data smoke test before package changes.

**Verification:** tools execute from a new shell via the documented activation/launcher; source pins and dependency outputs are saved.

## Task 3: Tool discovery and safe SCT wrappers

**Files:** `R/sct-utils.R`, `R/sct-check.R`, `R/sct-segment.R`, `R/sct-label.R`, `R/sct-analyze.R`, `R/sct-qc.R`; matching `tests/testthat/test-sct-*.R` and generated `man/` pages.
**Consumes:** isolated SCT installation and its actual CLI/output contracts.
**Produces:** compatible wrappers that validate inputs, return only complete outputs and expose necessary documented controls for real image workflows.

- [x] Add failing tests for unavailable/non-executable/broken probes, failed version commands, invalid scalar arguments, output/input collisions, missing output directories and invalid vertebral ranges.
- [x] Add failing tests for empty/truncated cached outputs, stale outputs after unsuccessful overwrite, partial lesion/cord pairs and QC exit-zero without a report.
- [x] Repair discovery/probes and isolate temporary command outputs. Validate file content and relevant geometry using optional installed image tooling in integration mode; never treat mere directory existence as QC.
- [x] Stage command outputs before publishing; protect input images and old complete outputs from failed reruns. Preserve return types and warn/return `NA` consistently on external failures.
- [x] Add SCT-supported initialization/contrast controls where required by observed labelling failures, rather than silently making scientific choices.
- [x] Run targeted regression tests, then actual SCT commands against licensed fixtures. Confirm returned file paths, geometry, nonempty image masks and readable metric tables.

**Verification:** before/after regression logs; actual command lines, exit codes, versions and image validation receipts.

## Task 4: DICOM integrity and stable registry/QC behavior

**Files:** `R/dicom-*.R`, `inst/python/*.py`, `R/registry-*.R`, `R/qc-*.R`, `R/metrics-*.R`, `R/integrity.R`, `R/scaffold.R`, `R/export.R`; matching tests and documentation.
**Consumes:** demonstrated audit defects and actual pydicom/dcm2niix tools.
**Produces:** checked metadata/conversion outputs, stable pseudonyms, preserved string IDs and explicit missing-data policy.

- [x] Reproduce nested identifying-tag retention, overwritten/reassigned mappings, silent per-file failures, and metadata extraction without a valid output.
- [x] Make target-tag handling recursive and mapping append-only/stable. Fail clearly on partial work and leave a count/diagnostic receipt; do not claim full PS3.15 de-identification.
- [x] Reproduce converter success without a new image and unrelated output discovery; isolate conversion and validate generated outputs before returning them.
- [x] Add regression cases for zero-padded/missing IDs, duplicate joins, invalid dates, unknown QC grades, nonfinite/invalid metric denominators, and CSV round trips.
- [x] Repair validated defects, retaining documented NA behavior for genuine missing measurements and rejecting invalid values without accidental recycling.
- [x] Reproduce scaffold root/escaping defects and make created projects deterministic independently of caller working directory.
- [x] Run targeted tests, full package suite, Python fixture tests and actual DICOM conversion/anonymisation/metadata round trip. Confirm source files unchanged for copy-mode work.

**Verification:** no false completion or silent subject reassignment; all new regressions and actual tool fixtures pass.

## Task 5: Executable, resumable image workflow

**Files:** create `R/pipeline-execute.R`, `R/pipeline-manifest.R`, `R/pipeline-checkpoint.R`; modify `R/pipeline-run.R` only for precise planning/status semantics; create `tests/testthat/test-pipeline-execute.R` and checkpoint tests; generated manual pages.
**Consumes:** validated image manifest and safe wrappers from Task 3.
**Produces:** exported `sci_process_images(manifest, output_dir, tasks, resume = TRUE, overwrite = FALSE, stop_on_error = FALSE, verbose = TRUE)` returning one status row per image/task with artifact paths and diagnostics.

Manifest required columns: `pat_id`, `session`, `input`; optional `contrast` (`t1`/`t2`, default `t2`), `sc_seg`, `lesion_seg`, `vert_labels` for supplied, validated derivatives. Reject duplicate subject/session rows, unsafe IDs and absent inputs before any writes. Default tasks: `segment_sc`, `label_vertebrae`, `morphometry`, `qc`; lesion inference/analysis are explicit tasks. Inputs and outputs are fingerprinted; checkpoints include package/tool versions, parameters and upstream fingerprints. Results distinguish `complete`, `cached`, `failed`, `blocked` and `skipped` without inventing success.

- [x] Write failing tests for manifest validation, task dependency ordering, separate subject outputs, raw-image protection and absent dependencies.
- [x] Write failing tests for successful multi-step execution, a failed dependency blocking downstream work, independent subjects continuing, and `stop_on_error` behavior.
- [x] Write failing tests for cache hits, changed inputs/parameters/tools, modified/truncated outputs, partial receipts and interrupted runs.
- [x] Implement deterministic per-subject directories, atomic receipts and validated reuse; store command/error diagnostics and never evaluate arbitrary project configuration code.
- [x] Implement explicit lesion tasks and supplied masks so healthy-control, SCI and reference-mask evaluation remain separate.
- [x] Exercise the runner with actual SCT on at least two images, repeat to prove cache reuse, damage a copied output to prove selective repair, then change a parameter/input to prove invalidation.
- [x] Update the existing planner/status docs to direct users to the executable API and to distinguish detected files from verified workflow results.

**Verification:** durable status/receipt files match actual outputs; no recomputation on an unchanged rerun; corrupt or changed work is rerun or explicitly blocked.

## Task 6: Reproducible public-data validation and iteration

**Files:** `tools/validation/` entrypoints, evidence `datasets/`, `results/`, `VALIDATION.md`, source/derived checksum manifests and quantitative CSV/JSON outputs.
**Consumes:** selected licensed datasets, toolchain, safe wrappers and executable pipeline.
**Produces:** repeatable real-data evidence and a clear statement of which capabilities and populations were tested.

- [x] Run official SCT fixtures for morphology, vertebral levels, cord segmentation and QC, including a path containing spaces.
- [x] Select a small multi-site/multi-contrast Spine Generic sample with reference masks. Record inclusion rules before inspecting results.
- [x] Run SCIsegV2 on real open SCI images if licensing/access permits; keep synthetic/tutorial lesion measurements in a distinct test set.
- [x] Calculate Dice at a stated threshold, reference/predicted volume, geometry consistency, per-level CSA and paired absolute/relative errors. State empty-mask handling explicitly.
- [x] Inspect image overlays/QC and numeric outputs. Investigate poor results as image/model/configuration failures; do not alter manual labels or cherry-pick only successful images.
- [x] Test malformed inputs, missing tools, partial/corrupt outputs, restarts and paths with special characters. Preserve failed receipts as well as successful reruns.
- [x] Fix reproducible package defects uncovered by these runs using failing regressions, then rerun only affected cases before the final aggregate run.
- [x] Document cohort coverage, licensing constraints, unavailable datasets, training overlap and remaining external/scientific validation needs.

**Verification:** every selected case has a terminal outcome, paired metrics where references exist, and provenance back to immutable downloads.

## Task 7: Package quality, documentation and independent review

**Files:** README, NEWS, vignettes, generated manual pages, `DESCRIPTION`, `NAMESPACE`, validation guide, final diff review and test evidence.
**Consumes:** final implemented code and real-data results.
**Produces:** installable package with accurate documented behavior and independently reviewed changes.

- [x] Regenerate documentation, add executable workflow examples and version-aware installation instructions; remove misleading completeness/idempotency guarantees.
- [x] Run full test suite with optional tools available and explicitly disabled; capture case/assertion/skip counts.
- [x] Build source tarball and run `R CMD check --as-cran`, examples/vignettes/manual where installed prerequisites permit. Resolve package defects; label environment/network notes honestly.
- [x] Compute coverage and lint; inspect uncovered scientific/data-integrity paths. Introduce a meaningful coverage floor only if supported by a stable measured baseline.
- [x] Obtain an independent review of the final code, tests, documentation and receipts. Resolve important findings with regressions and re-run affected validation.
- [x] Verify configured Git author/committer identity and all outgoing text, then commit reviewed source changes on the local branch.

**Verification:** no unresolved critical/important package defect, clean source check or explicitly documented external limitation, review report and exact tested commit.

## Task 8: Local installation and handover

**Files:** isolated R library, local launcher, evidence `FINAL-REPORT.md`, `HANDOVER.md`, `progress.md` and final inventory.
**Consumes:** tested source tarball and durable tool/data installation.
**Produces:** usable local installation with exact repeat/resume instructions.

- [x] Install the built package in a dedicated local library and run the documented workflow from a fresh shell, verifying library/tool versions.
- [x] Compare main checkout and remote SHA to the initial snapshot, and record the local branch/worktree commit without publishing.
- [x] Provide the plan completion table, defect fixes, dataset/code research catalogue, quantitative results, remaining limitations and exact entrypoint commands.
- [x] Remove only this session's temporary scratch after needed logs/results have been retained; leave installed tools, licensed raw data and durable evidence in their final locations.

**Verification:** clean fresh-shell smoke test and complete durable handover; no orphan owned compute jobs or leases.

## Local imaging-integration checkpoint — 10 December 2026

All eight planned tasks are complete within the prespecified local engineering
and selected-public-data scope. Source code is committed and installed as 0.3.0;
final documentation records the terminal results. The acquisition catalogue
contains 23 detailed dataset assessments and 49 additional discovery leads;
17 source repositories have recorded pins/licences. Five data sources contributed
375 immutable files, all rechecked after inference.

| Task | Completion evidence |
|---|---|
| 1. Audit/research | Baseline function matrix, 20 prioritised findings, dataset/code reports and frozen selection protocol |
| 2. Toolchain | Isolated SCT 7.4, dcm2niix/pydicom, CPU affinity inventory, actual inference/QC; GUI limitation documented |
| 3. SCT wrappers | Regression failures/fixes, real fixture and image runs, durable group recovery, strict geometry and units |
| 4. DICOM/registry | Targeted and Python tests, real 140-slice roundtrip and exact 36,700,160-pixel physical-coordinate comparison |
| 5. Workflow | 72 final MRI tasks, 72 fresh-process cache hits; actual corrupt-output, missing-receipt and changed-input recovery |
| 6. Public validation | 18 MRI scans and 3 overlapping SCI T2 cases; all 9 lesion tasks complete; quantitative masks, CSA, landmarks and overlays |
| 7. Quality/review | All important independent-review findings fixed; 746 source assertions; check 0 errors/0 warnings/1 incoming NOTE; coverage 92.62% |
| 8. Installation/handover | Fresh-shell installed smoke/resume, identical executable functions, local signed commits, durable final report/handover and owned-scratch cleanup |

All 54 final MRI cord/level/disc outputs match their earlier evaluated products
byte-for-byte. SCI subjects 16/25 reused six checkpoints; subject 15's earlier
wrapper outputs were revalidated with final validators without claiming a new
cache identity. Original failures and reference-informed refinements remain
separate. No remote branch was changed.

The observed Philips automatic level error, structural training overlap,
algorithmic postoperative references, lack of real manual lesion truth, limited
DICOM header policy, headless GUI boundary and untested native operating systems
remain explicit limitations. These are not unresolved claims of successful
clinical validation. Details and exact reuse commands are in the durable
`FINAL-REPORT.md`, `HANDOVER.md` and `completion-checkpoint.json` at the evidence
directory; public quantitative results are in `docs/validation/2026-12-10.md`.

The later visual-documentation and publication step was separately authorized.
This plan records the completed local audit scope; the public showcase extends
its results in the getting-started and deep-dive vignettes. Machine-specific
paths and operational receipts are retained outside the source repository.

## Visualisation and publication extension

The subsequent scope adds reproducible, attributed MRI figures and quantitative
charts to the README, an executable getting-started guide, and a deep dive into
workflow recovery and scientific interpretation. Physical-coordinate surface
reconstruction and optional interactive 2D/3D views extend the public API.

The publication sequence is to review mesh geometry and resource limits,
exercise the browser controls and mobile layouts, rebuild the guides without
network downloads, and rerun source tests, coverage and package checks. The
reviewed tree is then committed and pushed to `main`, with remote commit,
continuous-integration and deployed-site verification. The validation report
records the final software qualification separately from the imaging checkpoint
above; the latter's image outputs and scientific denominators remain unchanged.
