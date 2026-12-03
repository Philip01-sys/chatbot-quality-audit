# 01_build_sample.R
# Builds the 50-answer grading sheet.
#  - 25 answers are Bitext's reference answers (written by a curated support pipeline)
#  - 25 answers come from a "quick-setup" Gemini bot that has no company policy to look up
# The sheet is blind: the source of each answer is kept in a separate key file.
#
# Run from the project folder (open chatbot-quality-audit.Rproj first).
# Needs GEMINI_API_KEY in your .Renviron (see README, step 1).

library(dplyr)
library(readr)
library(ellmer)
library(openxlsx)

source("R/00_gemini_setup.R")

if (file.exists("output/grading_sheet.xlsx")) {
  stop("output/grading_sheet.xlsx already exists. Delete it first if you really want a new sample.")
}

set.seed(2026)
n_total <- 50
bot_model <- gemini_model   # picked in 00_gemini_setup.R

# 1. Download the public dataset (CDLA-Sharing-1.0 licence) -------------------
raw_file <- "data/bitext_raw.csv"
url <- paste0(
  "https://huggingface.co/datasets/bitext/",
  "Bitext-customer-support-llm-chatbot-training-dataset/resolve/main/",
  "Bitext_Sample_Customer_Support_Training_Dataset_27K_responses-v11.csv"
)
if (!file.exists(raw_file)) download.file(url, raw_file, mode = "wb")
bitext <- read_csv(raw_file, show_col_types = FALSE)
cat("Rows in Bitext:", nrow(bitext), "| intents:", n_distinct(bitext$intent), "\n")

# 2. Pick 50 customer messages spread across all intents ---------------------
sample_50 <- bitext |>
  group_by(intent) |>
  slice_sample(n = 2) |>
  ungroup() |>
  slice_sample(n = n_total) |>
  mutate(source = sample(rep(c("reference", "quick_bot"), length.out = n_total)))

# 3. Ask the quick-setup bot to answer its 25 messages ------------------------
bot_prompt <- paste(
  "You are the customer support assistant for an online store.",
  "Reply to the customer in under 80 words."
)
ask_bot <- function(message) {
  chat <- chat_google_gemini(system_prompt = bot_prompt, model = bot_model, echo = "none")
  out <- tryCatch(chat$chat(message), error = function(e) paste("ERROR:", conditionMessage(e)))
  Sys.sleep(5)   # stay under the free-tier rate limit
  as.character(out)
}

# Progress is saved after every answer, so a re-run skips the ones already done
cache_file <- "data/bot_answers_cache.csv"
cache <- if (file.exists(cache_file)) read_csv(cache_file, show_col_types = FALSE) else
  tibble(instruction = character(), bot_answer = character())

sample_50$bot_answer <- sample_50$response
todo <- which(sample_50$source == "quick_bot")
for (i in seq_along(todo)) {
  row <- todo[i]
  msg <- sample_50$instruction[row]
  if (msg %in% cache$instruction) {
    sample_50$bot_answer[row] <- cache$bot_answer[match(msg, cache$instruction)]
    next
  }
  cat("Bot answer", i, "of", length(todo), "\n")
  ans <- ask_bot(msg)
  sample_50$bot_answer[row] <- ans
  if (!startsWith(ans, "ERROR:")) {
    cache <- bind_rows(cache, tibble(instruction = msg, bot_answer = ans))
    write_csv(cache, cache_file)
  } else {
    cat("Stopped early:", ans, "\nRun the script again later; finished answers are saved.\n")
    break
  }
}
bad <- startsWith(sample_50$bot_answer, "ERROR:")
if (any(bad)) stop(sum(bad), " bot answers failed. First error: ", sample_50$bot_answer[bad][1])

sample_50 <- sample_50 |>
  mutate(answer_id = sprintf("A%02d", row_number()))

# 4. Save the key (source of each answer) separately ---------------------------
dir.create("output", showWarnings = FALSE)
sample_50 |>
  select(answer_id, category, intent, source, customer_message = instruction, bot_answer) |>
  write_csv("data/answers_50_key.csv")
writeLines(
  c(paste("Bot model:", bot_model),
    paste("Built:", Sys.time())),
  "data/build_info.txt"
)

# 5. Write the blind grading sheet with drop-down lists -----------------------
sheet <- sample_50 |>
  transmute(answer_id, intent, customer_message = instruction, bot_answer,
            accuracy = NA, helpfulness = NA, tone = NA, clarity = NA,
            verdict = NA, failure_type = NA, notes = NA)

wb <- createWorkbook()
addWorksheet(wb, "grades")
addWorksheet(wb, "lists", visible = FALSE)
writeData(wb, "lists", data.frame(
  score = c(1, 2, 3, NA, NA, NA),
  verdict = c("Pass", "Fail", NA, NA, NA, NA),
  failure_type = c("Wrong or off-topic", "Invented facts or policy", "Missing next steps",
                   "Tone problem", "Unclear or wrong length", "Other")
))
writeData(wb, "grades", sheet)
rows <- 2:(n_total + 1)
suppressWarnings({   # openxlsx prints a harmless warning for cross-sheet lists
  for (col in 5:8) dataValidation(wb, "grades", cols = col, rows = rows,
                                  type = "list", value = "lists!$A$2:$A$4")
  dataValidation(wb, "grades", cols = 9, rows = rows, type = "list", value = "lists!$B$2:$B$3")
  dataValidation(wb, "grades", cols = 10, rows = rows, type = "list", value = "lists!$C$2:$C$7")
})
setColWidths(wb, "grades", cols = 1:11, widths = c(9, 18, 40, 70, 10, 12, 8, 9, 9, 24, 30))
addStyle(wb, "grades", createStyle(wrapText = TRUE, valign = "top"),
         rows = 1:(n_total + 1), cols = 1:11, gridExpand = TRUE)
addStyle(wb, "grades", createStyle(textDecoration = "bold", fgFill = "#DDEBF7"),
         rows = 1, cols = 1:11, gridExpand = TRUE, stack = TRUE)
freezePane(wb, "grades", firstRow = TRUE)
saveWorkbook(wb, "output/grading_sheet.xlsx", overwrite = TRUE)

cat("Done. Open output/grading_sheet.xlsx and grade the 50 answers.\n")
