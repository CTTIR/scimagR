# Contract fixtures write real staged outputs instead of empty placeholders.
unquote_dicom_arg <- function(x) {
  if (substr(x, 1, 1) %in% c("'", '"')) substr(x, 2, nchar(x) - 1L) else x
}

fake_anonymization_receipt <- function(command, args, ...) {
  mapping <- unquote_dicom_arg(args[[3]])
  writeLines(c("original_id,anon_id", "P1,SCI001"), mapping)
  jsonlite::write_json(list(status = "complete", processed = 1, failed = 0),
    paste0(mapping, ".receipt.json"),
    auto_unbox = TRUE
  )
  0L
}

fake_metadata_output <- function(command, args, ...) {
  output <- unquote_dicom_arg(args[[3]])
  writeLines(c("pat_id,session,study_date,modality", "P1,s1,2024-01-20,MR"), output)
  0L
}

fake_conversion_output <- function(command, args, ...) {
  output <- unquote_dicom_arg(args[[match("-o", args) + 1L]])
  compressed <- args[[match("-z", args) + 1L]] == "y"
  write_sct_nifti(
    array(1, dim = c(3, 3, 3)),
    file.path(output, if (compressed) "sub-01.nii.gz" else "sub-01.nii")
  )
  character()
}
