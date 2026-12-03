# 03_compare.R
# How far does the AI judge agree with the human grader?
# Outputs (in output/): agreement_by_criterion.csv, verdict_confusion.csv,
#   pass_rate_by_source.csv, disagreements.csv, agreement_chart.png, verdict_chart.png

library(dplyr)
library(tidyr)
library(readr)
library(readxl)
library(ggplot2)

criteria <- c("accuracy", "helpfulness", "tone", "clarity")

# Agreement statistics, written out so every step is visible ------------------
# Cohen's kappa; weight = "quadratic" gives weighted kappa for ordered 1-3 scores
kappa_stat <- function(a, b, levels, weight = c("none", "quadratic")) {
  weight <- match.arg(weight)
  a <- factor(a, levels); b <- factor(b, levels); k <- length(levels)
  p <- table(a, b) / length(a)                    # observed proportions
  e <- outer(rowSums(p), colSums(p))              # expected by chance
  w <- if (weight == "none") diag(k) else 1 - (outer(1:k, 1:k, "-") / (k - 1))^2
  (sum(w * p) - sum(w * e)) / (1 - sum(w * e))
}
# Gwet's AC1: stays stable when almost every answer gets the same verdict
gwet_ac1 <- function(a, b, levels) {
  a <- factor(a, levels); b <- factor(b, levels); k <- length(levels)
  pa <- mean(a == b)
  pi_k <- (table(a) + table(b)) / (2 * length(a))
  pe <- sum(pi_k * (1 - pi_k)) / (k - 1)
  (pa - pe) / (1 - pe)
}

# Load the three files ----------------------------------------------------------
# The human grades: Claude drafted them (data/claude_draft_grades.csv) and Philip
# reviewed every row in output/grading_sheet_REVIEW.xlsx, changing any he disagreed with
human_file <- if (file.exists("output/grading_sheet_REVIEW.xlsx")) "output/grading_sheet_REVIEW.xlsx" else "output/grading_sheet.xlsx"
human <- read_excel(human_file, sheet = "grades")
if (file.exists("data/claude_draft_grades.csv")) {
  draft <- read_csv("data/claude_draft_grades.csv", show_col_types = FALSE)
  cols <- c(criteria, "verdict", "failure_type")
  h <- human[match(draft$answer_id, human$answer_id), cols]
  d <- draft[, cols]
  same <- function(a, b) (is.na(a) & is.na(b)) | (!is.na(a) & !is.na(b) & as.character(a) == as.character(b))
  changed <- tibble(answer_id = draft$answer_id,
                    n_changes = rowSums(!sapply(cols, function(cl) same(h[[cl]], d[[cl]]))),
                    verdict_changed = !same(h$verdict, d$verdict))
  write_csv(filter(changed, n_changes > 0), "output/human_changes_to_draft.csv")
  cat("Rows Philip changed from the draft:", sum(changed$n_changes > 0),
      "| verdicts flipped:", sum(changed$verdict_changed), "\n")
}
ai    <- read_csv("output/ai_judge_grades.csv", show_col_types = FALSE)
key   <- read_csv("data/answers_50_key.csv", show_col_types = FALSE) |>
  select(answer_id, source)

# Use only the rows you have fully graded (you can grade in batches)
graded <- complete.cases(human[, c(criteria, "verdict")])
cat("Fully graded rows:", sum(graded), "of", nrow(human), "\n")
if (sum(graded) < 15) stop("Grade at least 15 rows (all 4 scores + verdict) before comparing.")
human <- human[graded, ]

both <- human |>
  select(answer_id, intent, customer_message, bot_answer,
         all_of(criteria), verdict, failure_type) |>
  inner_join(select(ai, answer_id, all_of(criteria), verdict, failure_type, reason),
             by = "answer_id", suffix = c("_human", "_ai")) |>
  left_join(key, by = "answer_id")
cat("Answers graded by both:", nrow(both), "\n")

# 1. Agreement on each 1-3 criterion ---------------------------------------------
by_criterion <- lapply(criteria, function(cr) {
  h <- both[[paste0(cr, "_human")]]; a <- both[[paste0(cr, "_ai")]]
  tibble(criterion = cr,
         exact_agreement_pct = round(100 * mean(h == a), 1),
         within_1_pct = round(100 * mean(abs(h - a) <= 1), 1),
         weighted_kappa = round(kappa_stat(h, a, 1:3, "quadratic"), 2),
         human_mean = round(mean(h), 2),
         ai_mean = round(mean(a), 2))
}) |> bind_rows()

# 2. Agreement on the Pass/Fail verdict ------------------------------------------
vh <- both$verdict_human; va <- both$verdict_ai
verdict_row <- tibble(
  criterion = "verdict (Pass/Fail)",
  exact_agreement_pct = round(100 * mean(vh == va), 1),
  within_1_pct = NA, weighted_kappa = NA,
  human_mean = round(100 * mean(vh == "Pass"), 1),   # here: % Pass
  ai_mean = round(100 * mean(va == "Pass"), 1),
  cohen_kappa = round(kappa_stat(vh, va, c("Pass", "Fail")), 2),
  gwet_ac1 = round(gwet_ac1(vh, va, c("Pass", "Fail")), 2)
)
agreement <- bind_rows(by_criterion, verdict_row)
write_csv(agreement, "output/agreement_by_criterion.csv")
print(agreement)

confusion <- as.data.frame.matrix(table(human = vh, ai = va))
write_csv(tibble::rownames_to_column(confusion, "human"), "output/verdict_confusion.csv")
print(table(human = vh, AI = va))

# 3. Pass rate by answer source (reference answers vs quick-setup bot) ----------
pass_by_source <- both |>
  group_by(source) |>
  summarise(n = n(),
            human_pass_pct = round(100 * mean(verdict_human == "Pass"), 1),
            ai_pass_pct = round(100 * mean(verdict_ai == "Pass"), 1),
            verdict_agreement_pct = round(100 * mean(verdict_human == verdict_ai), 1))
write_csv(pass_by_source, "output/pass_rate_by_source.csv")
print(pass_by_source)

# 4. Failure types, as the human saw them and as the AI saw them ---------------
failure_types <- bind_rows(
  count(filter(both, verdict_human == "Fail"), failure_type = failure_type_human) |>
    mutate(grader = "Human"),
  count(filter(both, verdict_ai == "Fail"), failure_type = failure_type_ai) |>
    mutate(grader = "AI judge")
)
write_csv(failure_types, "output/failure_types.csv")

# 5. Every disagreement, for reading one by one ----------------------------------
disagreements <- both |>
  mutate(max_gap = pmax(abs(accuracy_human - accuracy_ai), abs(helpfulness_human - helpfulness_ai),
                        abs(tone_human - tone_ai), abs(clarity_human - clarity_ai))) |>
  filter(verdict_human != verdict_ai | max_gap >= 2) |>
  arrange(desc(verdict_human != verdict_ai), desc(max_gap)) |>
  select(answer_id, source, intent, customer_message, bot_answer,
         verdict_human, verdict_ai, failure_type_human, failure_type_ai, reason, max_gap)
write_csv(disagreements, "output/disagreements.csv")
cat("Disagreements to review:", nrow(disagreements), "\n")

# 6. Charts ----------------------------------------------------------------------
p1 <- by_criterion |>
  select(criterion, `Exact match` = exact_agreement_pct, `Within 1 point` = within_1_pct) |>
  pivot_longer(-criterion, names_to = "measure", values_to = "pct") |>
  ggplot(aes(criterion, pct, fill = measure)) +
  geom_col(position = "dodge", width = 0.7) +
  geom_text(aes(label = paste0(pct, "%")), position = position_dodge(0.7),
            vjust = -0.4, size = 3.5) +
  scale_y_continuous(limits = c(0, 105)) +
  scale_fill_manual(values = c("#2F5597", "#9DC3E6")) +
  labs(title = "How often the AI judge agrees with the reviewed reference grades",
       subtitle = paste(nrow(both), "customer-support answers, scored 1-3 on each criterion"),
       x = NULL, y = "% of answers", fill = NULL) +
  theme_minimal(base_size = 12) + theme(legend.position = "top")
ggsave("output/agreement_chart.png", p1, width = 8, height = 5, dpi = 150, bg = "white")

p2 <- as.data.frame(table(Human = vh, AI = va)) |>
  ggplot(aes(AI, Human, fill = Freq)) +
  geom_tile(colour = "white") +
  geom_text(aes(label = Freq), size = 6) +
  scale_fill_gradient(low = "#F2F2F2", high = "#2F5597") +
  labs(title = "Pass/Fail verdicts: reference grades vs AI judge",
       subtitle = paste0("Agreement ", verdict_row$exact_agreement_pct, "%, Cohen's kappa ",
                         verdict_row$cohen_kappa, ", Gwet's AC1 ", verdict_row$gwet_ac1),
       x = "AI judge", y = "Reference grades (human-reviewed)") +
  theme_minimal(base_size = 12) + theme(legend.position = "none")
ggsave("output/verdict_chart.png", p2, width = 6, height = 5, dpi = 150, bg = "white")

cat("Done. Results are in the output folder.\n")
