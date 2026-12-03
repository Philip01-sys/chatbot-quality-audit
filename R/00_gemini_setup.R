# 00_gemini_setup.R  (used by scripts 01 and 02)
# Loads your key and picks a Gemini model that still has free quota today.

library(ellmer)

if (file.exists(".Renviron")) readRenviron(".Renviron")
if (!nzchar(Sys.getenv("GEMINI_API_KEY"))) stop("GEMINI_API_KEY not found. Check the .Renviron file in this folder.")

options(ellmer_max_tries = 1)   # if the free quota is used up, fail at once instead of waiting hours

pick_gemini_model <- function() {
  ml <- tryCatch(models_google_gemini(), error = function(e) NULL)
  all <- if (is.null(ml)) character() else as.character(if ("id" %in% names(ml)) ml$id else ml[[1]])
  all <- sub("^models/", "", all)
  # cheapest "flash-lite" models first: they have the biggest free daily quota
  cand <- all[grepl("flash", all) & !grepl("image|tts|audio|live|preview|exp|embed", all)]
  cand <- c(sort(cand[grepl("lite", cand)], decreasing = TRUE),
            sort(cand[!grepl("lite", cand)], decreasing = TRUE))
  if (!length(cand)) cand <- c("gemini-3.8-flash-lite", "gemini-2.5-flash-lite", "gemini-2.5-flash")
  for (m in cand) {
    ok <- tryCatch({
      chat_google_gemini(model = m, echo = "none")$chat("Reply with the word OK.")
      TRUE
    }, error = function(e) { cat("  ", m, "not available now\n"); FALSE })
    if (ok) { cat("Gemini key works. Using model:", m, "\n"); return(m) }
  }
  stop("No Gemini model has free quota left right now. Try again tomorrow morning.")
}

gemini_model <- pick_gemini_model()
