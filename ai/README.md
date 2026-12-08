# Waste Risk Predictor

This folder holds the machine learning side of Dormigo. It's a small model that looks at each item in a student's pantry and estimates how likely that item is to end up in the trash instead of being eaten.

The app already had a "Use First!" warning, but it only fired when something had 3 days or less left. That's a reasonable rule, but it treats every student the same. Someone who always finishes their eggs doesn't need a warning about eggs. Someone who has thrown out half a bag of spinach three weeks in a row probably needs a warning about spinach well before day 3. So instead of asking "is this about to expire?", the model asks "is *this person* likely to waste *this item*?"

Everything here was built under one hard constraint: the model has to run on the phone, offline, in plain Dart, with no ML library. That ruled out a lot of options early and shaped most of the decisions below.

> **Heads up:** the model is trained on simulated data, not real student behaviour. Dormigo never logged what happened to removed items before this extension, so there was nothing real to learn from. The numbers in this document show that the pipeline works end to end and how the models compare against each other. They are not a claim about how accurate it will be with real users. More on this in [Known issues](#known-issues).

## Contents

- [What's in this folder](#whats-in-this-folder)
- [How it works, in short](#how-it-works-in-short)
- [The data](#the-data)
- [Inputs and output](#inputs-and-output)
- [Choosing a model](#choosing-a-model)
- [Results](#results)
- [What the model actually learned](#what-the-model-actually-learned)
- [Getting the model into the app](#getting-the-model-into-the-app)
- [How the app uses it](#how-the-app-uses-it)
- [Testing](#testing)
- [Retraining or experimenting](#retraining-or-experimenting)
- [Known issues](#known-issues)
- [What we'd do next](#what-wed-do-next)

## What's in this folder

```text
ai/
├── waste_risk_model.ipynb   the whole pipeline: simulate, explore, tune, evaluate, export
└── results/
    ├── eda_waste_rates.png      waste rate by category, storage, and past habits
    ├── confusion_matrices.png   baseline vs. tree vs. logistic regression
    ├── roc_curve.png            ROC curves for both models
    ├── feature_importance.png   tree importances and logistic regression weights
    └── decision_tree.png        top 3 levels of the tuned tree
```

The notebook is the source of truth. The other AI-related files live where the app expects them:

| File | What it is |
|---|---|
| `assets/models/waste_risk_model.json` | The trained weights the app loads at startup |
| `lib/services/waste_risk_service.dart` | The Dart version of the model |
| `lib/providers/pantry_provider.dart` | Works out each user's past waste rate and builds the "Use First!" list |
| `lib/widgets/waste_risk_badge.dart` | The High / Med / Low badge |
| `lib/widgets/removal_outcome_dialog.dart` | The "Used it or threw it away?" prompt |
| `supabase/migrations/20261207000000_pantry_events.sql` | The event log and the `user_waste_rates` view |
| `test/fixtures/waste_risk_test_cases.json` | Test cases exported by the notebook |

## How it works, in short

1. The notebook generates 3,000 fake pantry items, each with a known outcome (used or thrown away).
2. It trains a decision tree and a logistic regression on them and compares both against the app's old 3-day rule.
3. The logistic regression wins, so its weights get written to a tiny JSON file (about 20 numbers).
4. The app ships that file as an asset. When the pantry loads, Dart does a weighted sum and a sigmoid for each item. That's the entire inference step.
5. Whenever a student removes an item, the app asks whether it was used or thrown away and saves the answer to Supabase. Those answers feed back into the model as the student's personal waste rate, and later they can become real training data.

## The data

### Why it's simulated

To train a "will this be wasted?" model you need examples of items that were wasted and items that weren't. Dormigo didn't record that. We added the `pantry_events` table so the app starts collecting it, but a new table starts empty, and we needed something to train on in the meantime.

So the notebook writes its own data, based on how dorm students tend to behave. The important thing to understand is that **the model can only learn back the rules we put into the simulator.** If the simulator is wrong about students, the model will be wrong in the same way, and the test scores won't tell you.

### How each fake item is made

For every one of the 3,000 rows (seed 42):

- **Category** is drawn with these odds: vegetables 30%, protein 20%, grains 20%, dairy 15%, other 15%.
- **Storage** depends on the category. Dairy goes in the fridge 90% of the time, grains sit on the shelf 90% of the time, protein is split between fridge (55%) and freezer (30%), and so on.
- **Shelf life** comes from a lookup by category and storage. For example, vegetables last about 5 days on a shelf, 9 in the fridge, and 60 in the freezer. Grains last 120 days or more anywhere.
- **Days since added** is a random whole number from 0 to 14.
- **Days until expiry** is shelf life minus days since added, plus a bit of noise. About 10% of items get no expiry date, and those are set to 30, the same default the app uses.
- **Quantity** is a random number from 0.5 to 5.
- **Past waste rate** is drawn from a Beta distribution centred on a typical habit for that category: 40% for vegetables, 30% dairy, 25% protein, 20% other, 10% grains. So most students waste some vegetables, a few waste a lot, and almost nobody wastes rice.

Then the outcome is decided by a hidden formula:

```text
z = -1.3
    + 3.2  × past_waste_rate
    - 0.22 × min(days_until_expiry, 30)
    + 0.08 × days_since_added
    + 0.15 × quantity
    + category effect   (vegetables +0.6, dairy +0.3, protein +0.1, other -0.2, grains -0.6)
    + storage effect    (shelf 0, fridge +0.2, freezer -1.2)
    + random noise      (normal, sd 0.6)

thrown away with probability sigmoid(z)
```

In plain terms: your own history matters most, running out of time matters a lot, food that's been sitting around gets forgotten, buying too much hurts, vegetables and dairy go bad easily, and frozen food almost never gets tossed.

The result is a dataset where **36.8%** of items are thrown away. That's high enough that the classes aren't wildly unbalanced, but still a minority.

<p align="center"><img src="results/eda_waste_rates.png" alt="Simulated waste rate by category, storage location, and past waste rate" width="800"></p>

## Inputs and output

The notebook and the app have to agree exactly on what goes into the model, or the weights mean nothing. We kept it to six inputs that the app already has, or can compute, for every item:

| Input | How the app gets it |
|---|---|
| `category` | `vegetables`, `protein`, `grains`, `dairy`, or `other`, straight from the item |
| `storage_location` | `shelf`, `fridge`, or `freezer`, straight from the item |
| `days_until_expiry` | Calendar days from today to the expiry date. Negative once it's expired. **30** if there's no expiry date. |
| `days_since_added` | Calendar days since the item was added, never below 0 |
| `quantity` | Whatever number the user typed in |
| `past_waste_rate` | This user's share of thrown-away items in this category, from `pantry_events`. **0.3** if they have no history yet. |

Category and storage are one-hot encoded, so the model really sees 12 columns: the four numbers plus five category flags and three storage flags.

The output is a probability from 0 to 1, which the app turns into a level:

| Risk | Level | Badge |
|---|---|---|
| 0.6 and up | high | High risk |
| 0.3 to under 0.6 | medium | Med risk |
| under 0.3 | low | Low risk |

## Choosing a model

We compared three things:

**The old rule** (`days_until_expiry <= 3`). Not a model, but it's what the app did before, so it's the bar to clear. If a model can't beat a one-line rule, it doesn't belong in the app.

**A decision tree.** Trees are nice because you can read them as if/else rules and copy them into any language. We tuned it with a grid search over 288 settings (criterion, depth 3 to 6, minimum split and leaf sizes, class weights). The best one was an entropy tree, depth 5, at least 40 items per leaf. We kept the depth small on purpose so the rules stay short enough to explain.

**Logistic regression.** A weighted sum pushed through a sigmoid. It gives a smooth probability instead of the tree's handful of fixed values, every weight has a clear meaning (positive pushes risk up, negative pushes it down), and porting it to Dart takes about ten lines. We tuned the regularisation strength `C` and whether to balance class weights, 12 settings in total. The best was `C=1` with balanced class weights.

Both searches used stratified 5-fold cross-validation scored by ROC-AUC, on an 80/20 stratified split (2,400 training items, 600 test items).

We deliberately didn't try random forests, gradient boosting, or neural nets. They might score a little higher, but rebuilding hundreds of trees or a network in hand-written Dart isn't worth it for a feature like this, and it would make the predictions much harder to explain to a student.

| Model | Settings tried | CV ROC-AUC | Train ROC-AUC | Test ROC-AUC |
|---|---:|---:|---:|---:|
| Decision tree | 288 | 0.942 | 0.956 | 0.945 |
| Logistic regression | 12 | 0.954 | 0.955 | **0.950** |

Training and test scores are close for both, so neither is overfitting. Logistic regression came out ahead, and it's the one the app uses.

## Results

All numbers below are on the 600 held-out test items, using 0.5 as the cutoff for "will be wasted".

| Model | Accuracy | Precision | Recall | F1 | ROC-AUC |
|---|---:|---:|---:|---:|---:|
| Old rule (≤ 3 days) | 0.867 | 0.793 | 0.864 | 0.827 | n/a |
| Decision tree | 0.873 | **0.811** | 0.855 | 0.833 | 0.945 |
| **Logistic regression** | **0.888** | 0.787 | **0.955** | **0.863** | **0.950** |

The old rule is honestly not bad. Expiry is a strong signal, and the rule gets 87% accuracy on its own. Where the model earns its place is recall: out of 221 items that were actually thrown away, the logistic regression flags 211, against 191 for the rule.

The more interesting number is what we called **early warnings**. These are items that were thrown away while they still had more than 3 days left. The old rule can't catch any of them by definition, because it only looks at the last 3 days. There were 30 of these in the test set:

| Model | Early warnings caught |
|---|---:|
| Old rule | 0 of 30 |
| Decision tree | 10 of 30 |
| **Logistic regression** | **21 of 30** |

That's the whole point of the feature. Telling a student about their spinach on day 6 gives them time to actually cook it.

The cost is a few more false alarms. The logistic regression flags 57 items that ended up being used, compared to 50 for the old rule, which is why its precision is slightly lower. Roughly 1 in 5 items it flags would have been fine. For a nudge to "eat this soon", we think that trade is worth it, since a false alarm costs the student nothing but a glance.

| | |
|---|---|
| ![Confusion matrices](results/confusion_matrices.png) | ![ROC curves](results/roc_curve.png) |
| Confusion matrices on the test set | ROC curves |

## What the model actually learned

Since we wrote the simulator, we can check the trained weights against the rules we put in. This is a useful sanity check you don't usually get with real data.

These are the weights in `assets/models/waste_risk_model.json` next to the values from the hidden formula:

| Input | Simulator | Learned |
|---|---:|---:|
| `past_waste_rate` | +3.20 | +3.01 |
| `days_until_expiry` | -0.22 | -0.21 |
| `days_since_added` | +0.08 | +0.07 |
| `quantity` | +0.15 | +0.12 |
| vegetables | +0.6 | +0.28 |
| dairy | +0.3 | +0.26 |
| grains | -0.6 | -0.09 |
| other | -0.2 | -0.40 |
| protein | +0.1 | -0.18 |
| freezer | -1.2 | -0.04 |

The four numeric weights came back almost exactly. Past waste rate is by far the strongest input, which is what we intended.

The category and storage weights are where it gets interesting. They don't match the simulator, and the freezer is the clearest example: we gave it a big -1.2, and the model learned almost nothing (-0.04). That's not a bug. Frozen items also have very long expiry dates (60 to 180 days), so by the time the model has accounted for `days_until_expiry`, there's not much left for the freezer flag to explain. The same thing happens with grains. The two inputs overlap, and the model gives the credit to the one that's measured more precisely. The category weights are also only meaningful relative to each other, because all five flags are kept and the regularisation spreads the effect around.

The decision tree agrees: almost all of its importance goes to `days_until_expiry`, with `past_waste_rate` second.

| | |
|---|---|
| ![Feature importance and weights](results/feature_importance.png) | ![Decision tree](results/decision_tree.png) |
| Tree importance (left) and logistic regression weights (right) | First 3 levels of the tree |

### A worked example

Take a bag of vegetables in the fridge with 4 days left, added 3 days ago, quantity 1, from a student who has thrown away 75% of their vegetables before:

```text
z = -0.0982                  intercept
    - 0.2124 × 4             days until expiry
    + 0.0734 × 3             days since added
    + 0.1192 × 1             quantity
    + 3.0123 × 0.75          past waste rate
    + 0.2788                 vegetables
    - 0.0059                 fridge
  = 1.924

risk = 1 / (1 + e^-1.924) = 0.873  →  high
```

The old rule would say nothing about this item, because it has 4 days left. The model gives it 87% and puts it near the top of "Use First!". Most of that comes from the student's history: give the same bag to a student with a 10% vegetable waste rate and the risk drops to about 49%, which is medium.

## Getting the model into the app

The model has to run in Dart with no dependencies, so the export format is deliberately simple. The last section of the notebook writes the logistic regression as:

```json
{
  "type": "logistic_regression",
  "intercept": -0.098163,
  "weights": {
    "days_until_expiry": -0.212369,
    "days_since_added": 0.07339,
    "quantity": 0.11923,
    "past_waste_rate": 3.012338
  },
  "category": { "vegetables": 0.278827, "protein": -0.184929, "grains": -0.086782, "dairy": 0.261158, "other": -0.401506 },
  "storage_location": { "shelf": -0.087624, "fridge": -0.005899, "freezer": -0.039708 }
}
```

Instead of twelve flat weights, the one-hot columns are grouped into lookup tables. That way the Dart side doesn't need to know the column order. It just looks up `category[item.category]` and `storage_location[item.storage]` and adds them in. Any category it doesn't recognise contributes 0.

On the Dart side ([`lib/services/waste_risk_service.dart`](../lib/services/waste_risk_service.dart)) there are three pieces:

- **`WasteRiskInput`** builds the six inputs from a `PantryItem`. This is where the contract rules live: no expiry date becomes 30, age can't go negative, and the waste rate is clamped to 0–1. Days are counted as calendar days, not 24-hour blocks, to match how the notebook defines them.
- **`WasteRiskModel`** parses the JSON and runs the weighted sum and sigmoid. It refuses any `type` other than `logistic_regression`, so a tree export dropped in by mistake fails loudly at load time instead of giving garbage.
- **`WasteRiskService`** is a singleton that loads the asset once at startup. If loading fails for any reason, it logs the error and stays "not ready", and every prediction returns `null`. The app treats `null` as "no badge", so a broken model file means the feature quietly disappears rather than taking the pantry screen down with it.

The notebook also exports the decision tree (as nested JSON in `model.json`), but the app doesn't use it.

## How the app uses it

**Risk badges.** Every card on the Pantry screen and every row in the Expiry Tracker shows a High / Med / Low badge. Long-pressing the badge shows the actual number, like "72% chance this gets thrown away".

**"Use First!" banner.** The banner used to list items with 3 days or less left. Now it lists anything that's high risk *or* within 3 days, sorted by risk (ties broken by soonest expiry). Expired items are left out since it's too late for them. Each entry says why it's there, for example "Spinach · expires in 2 days · 87% waste risk".

**Logging what happened.** When a student removes an item from the Pantry screen, the app asks whether they used it or threw it away. There's also an "Added by mistake" option that deletes the item without counting it, so typos don't pollute anyone's history. The Expiry Tracker has separate buttons for used and thrown away, so it logs the outcome directly.

Each answer is written to `pantry_events` as a snapshot of the item at the moment it was removed (name, category, storage, quantity, expiry date, date added, outcome). The table is append-only: row-level security lets users insert and read their own rows, but there's no update or delete policy, so the history can't be rewritten. Logging is best effort. If the insert fails, the item is still removed and the app just prints a debug message.

**Personal waste rate.** On load, the app reads the `user_waste_rates` view, which works out `discarded / total` per user per category. The provider keeps those counts in memory and bumps them locally every time a new outcome is logged, so badges update right away without another round trip. If the view isn't there or the phone is offline, every category falls back to 0.3.

## Testing

Two layers of checks make sure the app gives the same answer as the notebook.

**In the notebook.** After training, we rewrote both models in plain Python (no scikit-learn) the same way the Dart code would do it, and ran them over all 600 test items. The largest difference from scikit-learn was 0.000001 for the logistic regression and 0.000047 for the tree. Then the notebook saves 10 test cases, 4 picked by hand to cover obvious situations and 6 random ones from the test set, with their expected risk.

**In Flutter.** `test/waste_risk_service_test.dart` loads the bundled model and runs those same 10 cases through the Dart code. Each one has to match the notebook within 0.01. The same file also checks the level cutoffs, the input-building rules (no expiry, cold start, expired items, negative age), and that unsupported model types are rejected. `test/pantry_waste_events_test.dart` covers the history side: cold start, the rate updating after events, a risky item moving into "Use First!", and "Added by mistake" not counting.

```bash
flutter test
```

All 12 tests pass at the time of writing.

| Category | Storage | Days left | Days since added | Qty | Past waste rate | Expected risk | Level |
|---|---|---:|---:|---:|---:|---:|---|
| vegetables | fridge | 4 | 3 | 1.0 | 0.75 | 0.8726 | high |
| grains | shelf | 90 | 10 | 2.0 | 0.05 | 0.0000 | low |
| dairy | fridge | 1 | 8 | 1.0 | 0.40 | 0.8648 | high |
| protein | freezer | 60 | 2 | 3.0 | 0.30 | 0.0000 | low |
| vegetables | shelf | 0 | 4 | 2.7 | 0.30 | 0.8337 | high |
| grains | shelf | 117 | 1 | 2.9 | 0.11 | 0.0000 | low |
| grains | shelf | 112 | 9 | 1.8 | 0.01 | 0.0000 | low |
| other | shelf | 23 | 6 | 3.7 | 0.18 | 0.0172 | low |
| other | shelf | 18 | 10 | 3.5 | 0.21 | 0.0675 | low |
| protein | freezer | 76 | 14 | 1.9 | 0.16 | 0.0000 | low |

If you want to see the badges in a running app without waiting for real history, `supabase/seed_waste_risk_test.sql` fills an account with items and past events that produce a mix of high, medium, and low:

```bash
psql "$SUPABASE_DB_URL" -v email=you@example.com -f supabase/seed_waste_risk_test.sql
```

## Retraining or experimenting

You can run the notebook in Google Colab without installing anything, or locally with Python 3 and `numpy`, `pandas`, `matplotlib`, and `scikit-learn`.

1. Open `ai/waste_risk_model.ipynb` and run all cells. The grid search is small, so a full run is quick.
2. It writes four files next to the notebook (or downloads them, in Colab):
   - `waste_dataset.csv`: the simulated data
   - `model.json`: both models in the notebook's own format
   - `waste_risk_model.json`: the logistic regression in the app's format
   - `test_cases.json`: the 10 test cases
3. Copy two of them into the app:
   - `waste_risk_model.json` → `assets/models/waste_risk_model.json`
   - `test_cases.json` → `test/fixtures/waste_risk_test_cases.json`
4. Run `flutter test`. If the Dart model doesn't match the new test cases, something in the export or the input contract has drifted.

To play with the simulation, change `N_ROWS`, `CATEGORY_EFFECT`, `STORAGE_EFFECT`, or the hidden formula in step 1. It's a good way to see how sensitive the models are to assumptions. For example, try taking `past_waste_rate` out of the formula and see how much of the early-warning advantage is left.

**If you change the inputs** (add a feature, rename a category, change the no-expiry default), you have to change three places together: the notebook, `WasteRiskInput.fromItem` in Dart, and the test fixtures. The weights file alone isn't enough.

## Known issues

These are real problems we know about, not hypothetical ones.

**The training data is made up.** Covered above, but it's the biggest one. The test scores are optimistic because the model is learning a formula we wrote, with noise we chose. Real students will be messier.

**Quantity isn't unit-aware.** This is a bug, and it's a bad one. The model was trained on quantities between 0.5 and 5, but the app passes whatever number the user typed, in whatever unit. Enter "500 g" of chicken and the model sees `quantity = 500`. With a weight of +0.12, that adds about 60 to `z`, so the item shows close to 100% risk even with a month left. Quantities need to be normalised per unit before they go into the model, and then it needs retraining.

**Past waste rate is too blunt.** It's per category, not per food, so throwing out lettuce makes your carrots look risky too. It also jumps straight from the 0.3 default to your real rate after a single event: throw away one vegetable as a new user and your vegetable rate is 100%. It should be smoothed toward the default until there's enough history.

**The percentages run high.** Training with balanced class weights tells the model to treat wasted and used items as equally common, when really only 37% are wasted. That helps recall, but it pushes every probability up, so "70%" doesn't literally mean 7 in 10. Fine for ranking and for the badge levels, less fine if you read the number at face value.

**Used or thrown away, nothing in between.** Eating half and tossing the rest has to be logged as one or the other.

**The Food Waste Monitor screen doesn't use any of this yet.** It still shows placeholder numbers instead of reading `pantry_events`.

## What we'd do next

Roughly in order of how much we think they matter:

1. Fix the quantity units problem and retrain.
2. Once there are a few hundred real events, export `pantry_events` to CSV with the same columns and retrain on that. Split by time (train on older events, test on newer ones) so the test reflects actually predicting the future.
3. Smooth `past_waste_rate`, for example `(discarded + 0.3 × k) / (total + k)` for some small `k`, and consider per-food history once there's enough data.
4. Check calibration on real data and either drop the balanced weights or calibrate the outputs, so the percentage means what it says.
5. Hook the Food Waste Monitor up to `pantry_events`.
6. Measure whether students who see the badges actually throw away less. That's the only result that really matters, and nothing above tells us yet.

## References

- Pedregosa, F., et al. (2011). Scikit-learn: Machine learning in Python. *Journal of Machine Learning Research, 12*, 2825–2830.
- Hosmer, D. W., Lemeshow, S., & Sturdivant, R. X. (2013). *Applied Logistic Regression* (3rd ed.). Wiley.
- Breiman, L., Friedman, J., Olshen, R., & Stone, C. (1984). *Classification and Regression Trees*. Wadsworth.
