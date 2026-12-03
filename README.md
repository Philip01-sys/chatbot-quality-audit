# AI Chatbot Quality Audit: can an AI judge grade support answers like a human?

Companies now let AI judges score their support chatbots. Before trusting one,
you need to know how often it agrees with a careful human reviewer, and where it goes wrong.

In this project I set a scoring guide, produced reviewed reference grades for 50 customer-support
chatbot answers, then had an AI judge (Google Gemini) grade the same answers with the same guide.
I measured agreement with Cohen's kappa, weighted kappa and Gwet's AC1, and read every disagreement.

## Key results

**The AI judge was far too lenient, and it missed every answer that made up facts.**

| Measure | Result |
|---|---|
| Pass rate: reference grades vs AI judge | 62% vs 88% |
| Pass/Fail agreement | 62% (Cohen's kappa 0.07, Gwet's AC1 0.39) |
| Failing answers the judge also failed | 3 of 19 |
| Answers with invented facts the judge caught | **0 of 9** |
| Weighted kappa: accuracy / helpfulness | 0.03 / 0.20 (near chance) |
| Weighted kappa: tone / clarity | 0.66 / 0.63 (substantial) |

What this means:

- **The judge grades style well and substance badly.** It agrees on tone and clarity, but on accuracy
  it gave a 3 out of 3 to almost everything (mean 2.94 vs 2.26).
- **Invented details get a free pass.** The quick-setup bot made up email addresses, a phone number,
  a "30-day" refund rule, shipping times and a "Section 6" of the terms. The judge called all of them
  accurate. It cannot know the company's real policy, so it rewards answers that *sound* confident.
- **The judge failed only 6 answers in total**, mostly for wordy or robotic style.
- **Quick-setup bot answers looked better to the judge than they were:** it passed 96% of them,
  against 60% in the reference grades.
- **Practical takeaway:** an LLM judge used on its own would let most policy hallucinations reach
  customers. It needs the company's real policy in its prompt, or a separate fact-check step, and a
  human audit of a sample of its verdicts.

![Agreement by criterion](output/agreement_chart.png)

![Pass/Fail confusion table](output/verdict_chart.png)

All 19 disagreements, with the judge's one-line reason, are in
[output/disagreements.csv](output/disagreements.csv).

## What I did

1. **Data.** 50 customer messages across all 27 intents of the public
   [Bitext customer-support dataset](https://huggingface.co/datasets/bitext/Bitext-customer-support-llm-chatbot-training-dataset).
   Half the answers are Bitext's reference answers. The other half come from a "quick-setup" Gemini bot
   with no company policy to look up, which is how many small businesses launch a bot.
2. **Scoring guide.** Four criteria scored 1 to 3 (accuracy, helpfulness, tone, clarity),
   a Pass/Fail verdict and a failure type. See [SCORING_GUIDE.md](SCORING_GUIDE.md).
3. **Reference grades (human-reviewed AI drafts).** An AI assistant (Claude) drafted grades for all 50
   answers with a one-line reason each. I then reviewed every row blind, without knowing which source
   wrote the answer, ready to change any score I disagreed with. In this first round I accepted all
   50 drafts without changes. The drafts are kept in `data/claude_draft_grades.csv`.
   So the agreement figures compare Gemini (the judge) against Claude-drafted, human-checked grades,
   which is a test of how far two different AI graders agree on the same scoring guide.
   In the next round (200 answers) I grade a fresh set myself from scratch.
4. **AI judge.** Gemini graded the same 50 answers, given only the same scoring guide.
5. **Agreement analysis in R.** Exact and within-one agreement, weighted kappa per criterion,
   Cohen's kappa and Gwet's AC1 for the verdict, pass rates by answer source, and a list of every disagreement.

## Run it yourself

1. Get a free Gemini API key from Google AI Studio and add `GEMINI_API_KEY=your_key` to your `.Renviron`.
2. In R: `install.packages(c("dplyr", "tidyr", "readr", "readxl", "openxlsx", "ggplot2", "ellmer"))`
3. Run `R/01_build_sample.R`, grade `output/grading_sheet.xlsx`, then run `R/02_ai_judge.R` and `R/03_compare.R`.

## Limits of this first round

- 50 answers is a small sample, so the kappa values have wide margins of error.
- The reference grades are AI-drafted and human-checked (see step 3), not written from scratch.
- The bot and the judge are the same model family (`gemini-flash-lite-latest`), and the free tier
  limited which model could be used.

Next round: 200 answers, graded from scratch, and a second judge that is given the store's policy.

## Tools

R (dplyr, ggplot2, ellmer), Google Gemini API, Excel.

## Data licence

The Bitext dataset is licensed under the
[Community Data License Agreement – Sharing 1.0](https://cdla.dev/sharing-1-0/).
The sample and grades in this repository are shared under the same licence.

## Author

Philip Nuhu, AI-Powered Data Analyst · [LinkedIn](https://www.linkedin.com/in/philip-nuhu-data-analyst)
