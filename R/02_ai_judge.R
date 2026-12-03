# 02_ai_judge.R
# An AI judge grades the same 50 answers, using the SAME scoring guide you used.
# Output: output/ai_judge_grades.csv

library(dplyr)
library(readr)
library(ellmer)

source("R/00_gemini_setup.R")

judge_model <- gemini_model   # picked in 00_gemini_setup.R

answers <- read_csv("data/answers_50_key.csv", show_col_types = FALSE)
guide <- paste(readLines("SCORING_GUIDE.md", warn = FALSE), collapse = "\n")

judge_prompt <- paste(
  "You are a strict quality reviewer for customer-support chatbot answers.",
  "Grade each answer using ONLY this scoring guide:\n\n", guide
)

grade_type <- type_object(
  accuracy     = type_integer("1, 2 or 3"),
  helpfulness  = type_integer("1, 2 or 3"),
  tone         = type_integer("1, 2 or 3"),
  clarity      = type_integer("1, 2 or 3"),
  verdict      = type_enum(c("Pass", "Fail")),
  failure_type = type_enum(c("None", "Wrong or off-topic", "Invented facts or policy",
                             "Missing next steps", "Tone problem",
                             "Unclear or wrong length", "Other")),
  reason       = type_string("One short sentence explaining the verdict")
)

judge_one <- function(message, answer) {
  chat <- chat_google_gemini(system_prompt = judge_prompt, model = judge_model, echo = "none")
  task <- paste0("CUSTOMER MESSAGE:\n", message, "\n\nBOT ANSWER:\n", answer)
  out <- chat$chat_structured(task, type = grade_type)
  Sys.sleep(5)   # free-tier rate limit
  as.data.frame(out)
}

# If an earlier run stopped part-way, only judge the answers still missing
done <- if (file.exists("output/ai_judge_grades.csv")) {
  read_csv("output/ai_judge_grades.csv", show_col_types = FALSE,
           col_types = cols(.default = "c"))
} else NULL
todo <- which(!answers$answer_id %in% done$answer_id)

results <- vector("list", nrow(answers))
for (i in todo) {
  cat("Judging", answers$answer_id[i], "\n")
  for (attempt in 1:3) {   # Gemini is sometimes busy (HTTP 503): wait and try again
    res <- tryCatch(
      judge_one(answers$customer_message[i], answers$bot_answer[i]),
      error = function(e) { message("  failed (try ", attempt, "): ", conditionMessage(e)); NULL }
    )
    if (!is.null(res)) break
    Sys.sleep(15)
  }
  if (!is.null(res)) results[[i]] <- res   # never assign NULL: it would shorten the list
}

new <- bind_rows(setNames(results, answers$answer_id), .id = "answer_id")
if (nrow(new)) new <- new |>
  mutate(failure_type = if_else(failure_type == "None", NA_character_, failure_type))
ai <- bind_rows(done, mutate(new, across(everything(), as.character))) |>
  arrange(answer_id)
missing <- setdiff(answers$answer_id, ai$answer_id)
if (length(missing)) warning("No AI grade for: ", paste(missing, collapse = ", "),
                             ". Run this script again later for those.")

write_csv(ai, "output/ai_judge_grades.csv")
cat("Judge model:", judge_model, "\n",
    file = "data/build_info.txt", append = TRUE)
cat("Done. Saved output/ai_judge_grades.csv\n")
