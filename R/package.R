# fix for the NOTE in R CMD CHECK
# (packages defined in  Depends must have records in NAMESPACE)
#' @importFrom gDRimport load_data
#' @importFrom gDRcore merge_data
#' @importFrom gDRutils get_env_identifiers
#' @importFrom data.table :=
# MultiAssayExperiment is imported so that it loads with gDR: before it does, names() on an MAE
# read from a file dispatches to the default method and stays empty for the rest of the session
#' @importFrom MultiAssayExperiment experiments

#' @keywords internal
#' @return package help page
"_PACKAGE"
NULL

# data.table columns and symbols referenced by non-standard evaluation
utils::globalVariables(
  c(
    ".SD",
    "treatment"
  ),
  utils::packageName())
