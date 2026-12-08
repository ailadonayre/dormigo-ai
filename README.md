<h1 align="center">DORMIGO</h1>
<h3 align="center">A Smart Pantry and Recipe Recommendation Mobile Application for Dormitory Students<br>extended with an on-device Waste Risk Predictor</h3>

<div align="center">

![Dart](https://img.shields.io/badge/Dart-Language-0175C2?style=flat-square&logo=dart)
![Flutter](https://img.shields.io/badge/Flutter-Framework-02569B?style=flat-square&logo=flutter)
![Supabase](https://img.shields.io/badge/Supabase-Backend-3FCF8E?style=flat-square&logo=supabase)
![PostgreSQL](https://img.shields.io/badge/PostgreSQL-Database-4169E1?style=flat-square&logo=postgresql)
![Python](https://img.shields.io/badge/Python-Machine%20Learning-3776AB?style=flat-square&logo=python)
![scikit-learn](https://img.shields.io/badge/scikit--learn-ML-F7931E?style=flat-square&logo=scikitlearn)
![Platform](https://img.shields.io/badge/Platform-Android-3DDC84?style=flat-square&logo=android)
![License](https://img.shields.io/badge/License-MIT-green?style=flat-square)
![Status](https://img.shields.io/badge/Status-In%20Development-yellow?style=flat-square)

</div>

![Dormigo](Dormigo.png)

DORMIGO helps dormitory students manage their food inventory, track expiration dates, and find recipes that fit their pantry and their limited cooking equipment. This repository is a **fork of [nikkibuttowsk/dormigo](https://github.com/nikkibuttowsk/dormigo)**. On top of the original Flutter application, it adds:

- **A Waste Risk Predictor** (`ai/` → `assets/models/` → `lib/services/`): a logistic regression model. It is trained in Python, exported as a small JSON file of weights, and runs offline on the phone to estimate each pantry item's probability of being thrown away.
- **A pantry event log** (`pantry_events` in Supabase) that records whether each removed item was *used* or *thrown away*. This history becomes the model's strongest input and, later, its real training data.

> [!NOTE]
> The Waste Risk Predictor is currently trained on **simulated** student behaviour, because no real usage history exists yet. Its metrics show that the pipeline works and how the models compare. They are not a measure of real-world accuracy. See [Project Scope and Limitations](#project-scope-and-limitations).

---

## Table of Contents

1. [Project Overview](#project-overview)
2. [Key Features](#key-features)
3. [Machine Learning Implementation: Waste Risk Predictor](#machine-learning-implementation-waste-risk-predictor)
   - [1. Problem framing and model choice](#1-problem-framing-and-model-choice)
   - [2. Data: event logging and simulation](#2-data-event-logging-and-simulation)
   - [3. Features](#3-features)
   - [4. Training and tuning](#4-training-and-tuning)
   - [5. Evaluation results](#5-evaluation-results)
   - [6. Deployment to Dart and app integration](#6-deployment-to-dart-and-app-integration)
   - [7. Testing](#7-testing)
4. [Workflow and Architecture](#workflow-and-architecture)
5. [Technology Stack](#technology-stack)
6. [Repository Structure](#repository-structure)
7. [Installation and Setup](#installation-and-setup)
8. [Project Scope and Limitations](#project-scope-and-limitations)
9. [Future Enhancements](#future-enhancements)
10. [Developers and Acknowledgements](#developers-and-acknowledgements)
11. [License](#license)
12. [References](#references)

---

## Project Overview

### The original application

DORMIGO is a Flutter mobile application written in Dart and backed by Supabase (PostgreSQL). It was designed for students in dormitories and boarding houses. These students deal with limited storage, busy academic schedules, and restricted cooking equipment. Without an organized inventory, ingredients are forgotten, expiration dates are overlooked, and unnecessary purchases add to food waste.

The original project covers the main food-management loop:

1. Add ingredients to a digital pantry.
2. Monitor their expiration dates.
3. Find recipes that match the pantry and the available dorm appliances.
4. Follow step-by-step cooking instructions.
5. Track what was used or discarded.

**Target users:**

- Dormitory students
- College students with limited time, budget, storage, and appliances
- Students in shared accommodation
- Future developers who maintain or extend the app

### What this fork adds

The original app warns about an item ("Use First!") only when it has 3 days or less left. However, *"expires soon"* is not the same as *"will be wasted"*: a student who always finishes their eggs doesn't need a warning, while one who keeps throwing away vegetables needs it earlier than 3 days out. This fork adds a model that answers a more useful question:

| Workstream | Question it answers | Status |
|---|---|---|
| **Waste Risk Predictor** (`ai/`, `lib/services/`) | Which pantry items is *this* student most likely to throw away, including items that still have more than 3 days left? | **Integrated** into the Pantry and Expiry Tracker screens. Trained on simulated data. |
| **Pantry event log** (`supabase/migrations/`) | What actually happened to each item the student removed? | **Integrated.** Every *used* / *thrown away* choice is saved and feeds the model's `past_waste_rate`. |

---

## Key Features

### Core application features (inherited from the original project)

| Feature | What it does |
|---|---|
| **Smart Digital Pantry** | Add, view, update, and remove food items with quantity, unit, storage location, and expiry date, through photo upload or manual entry. |
| **Expiry Date Tracker** | Monitors quantities and expiration dates and highlights items that should be eaten first. |
| **Smart Recipe Recommendations** | Suggests recipes from the ingredients in the pantry. |
| **Dorm Equipment Filter** | Filters recipes by the appliances the user has, such as a rice cooker, electric kettle, microwave, or hot plate. |
| **Step-by-Step Cooking Guide** | Ingredients, measurements, steps, and preparation time for each recipe. |
| **Food Waste Monitor** | A statistics screen for used vs. discarded food. |
| **User Profile Management** | Account information, pantry records, saved recipes, and preferences, synchronized across sessions. |

### Machine learning enhancements (added in this fork)

| Enhancement | Where it appears |
|---|---|
| **Waste risk level for every pantry item** | A *High risk* / *Med risk* / *Low risk* badge on each Pantry card and Expiry Tracker row. Holding the badge shows the exact percentage (*"72% chance this gets thrown away"*). |
| **Smarter "Use First!" banner** | Lists items that are high risk **or** expire within 3 days, highest risk first. The banner text gives the reason, for example *"Spinach · expires in 2 days · 87% waste risk"*. |
| **"Used it or threw it away?" prompt** | Removing an item from the Pantry screen asks what happened. *Added by mistake* removes it without counting toward waste history. The Expiry Tracker's buttons log the outcome directly. |
| **Personalised from the user's own history** | Each outcome is saved to a new `pantry_events` table. The per-user, per-category discard rate becomes the model's `past_waste_rate` input. |
| **Training notebook** | `ai/waste_risk_model.ipynb`: data simulation, exploration, baseline, tuning, evaluation, explanation charts, and export for the app. |

---

## Machine Learning Implementation: Waste Risk Predictor

A binary classifier that predicts, for every pantry item, the probability that it will end up **thrown away rather than used**. The full training process, with its outputs, is in [`ai/waste_risk_model.ipynb`](ai/waste_risk_model.ipynb). The charts below are exported from that notebook to [`ai/results/`](ai/results/).

### 1. Problem framing and model choice

The model must run **offline, on the phone, in plain Dart, with no ML runtime**, and its output must be easy to explain to a student. Three approaches are compared:

| Model | Role | Rationale |
|---|---|---|
| **Logistic regression** (balanced class weights, one-hot categorical features) | **Produces the risk shown in the app** | Gives a smooth probability from 0 to 100%. It is a weighted sum plus a sigmoid, so it ports to Dart in a few lines, and each weight is easy to interpret. |
| **Decision tree** (depth 5, `min_samples_leaf=40`) | Comparison and explanation | Readable if/else rules, but it scored lower and its probabilities are coarse. |
| **Baseline rule** `days_until_expiry <= 3` | Comparison only | The app's original "Use First!" behaviour. If a model can't beat it, it isn't worth adding. |

More complex models such as Random Forest or XGBoost were left out on purpose: they would be much harder to rebuild in Dart.

### 2. Data: event logging and simulation

- **Real data collection:** The migration [`supabase/migrations/20261207000000_pantry_events.sql`](supabase/migrations/20261207000000_pantry_events.sql) adds:
  - An append-only **`pantry_events`** table. Each row is a snapshot of the removed item (name, category, storage, quantity, expiry date, date added) plus the `outcome` (`used` / `discarded`).
  - A **`user_waste_rates`** view that computes `discarded / total` for each user and category, returning **0.3** when there is no history (cold start).
  - Row-level security, so each user can read and insert only their own rows. There are no update or delete policies, so the history can't be edited.
- **Training data (simulated):** Dormigo didn't record outcomes before this fork, so the notebook simulates **3,000 pantry items** (seed 42) based on typical dorm-student behaviour:
  - **Categories:** vegetables 30%, protein 20%, grains 20%, dairy 15%, other 15%, each with a realistic split across shelf, fridge, and freezer and a typical shelf life.
  - **Behaviour:** each item's chance of being wasted comes from a hidden formula in which `past_waste_rate` matters most, fewer days left adds risk, older items and larger quantities add risk, vegetables and dairy are riskier, grains and frozen food are safer, and random noise is added.
  - **Missing expiry:** about 10% of items have no expiry date and use 30 days, as the app does.
  - **Result:** **36.8%** of the simulated items are thrown away.

<p align="center"><img src="ai/results/eda_waste_rates.png" alt="Simulated waste rate by category, storage location, and past waste rate" width="800"></p>

### 3. Features

Each item is described by the same six inputs in the notebook and in the app (the "waste-risk contract"):

| Feature | Definition in the app |
|---|---|
| `category` | One of `vegetables`, `protein`, `grains`, `dairy`, `other` (one-hot, 5 columns) |
| `storage_location` | One of `shelf`, `fridge`, `freezer` (one-hot, 3 columns) |
| `days_until_expiry` | Calendar days from today to the expiry date. Negative if expired. **30** if the item has no expiry date. |
| `days_since_added` | Calendar days since the item was added, never below 0 |
| `quantity` | The item's quantity as entered |
| `past_waste_rate` | The user's discard rate for this category, from `pantry_events`. **0.3** with no history. |

**Output:** `risk` from 0.0 to 1.0, and a `level`: **high** if risk ≥ 0.6, **medium** if 0.3 to < 0.6, **low** if < 0.3.

### 4. Training and tuning

- **Split:** 80% training (2,400 items) and 20% test (600 items), stratified so both keep the same share of wasted items.
- **Hyperparameter search:** `GridSearchCV` with stratified 5-fold cross-validation, scored by ROC-AUC.

| Model | Settings tried | Best settings | CV ROC-AUC | Train ROC-AUC | Test ROC-AUC |
|---|---:|---|---:|---:|---:|
| Decision tree | 288 | `criterion=entropy`, `max_depth=5`, `min_samples_leaf=40`, `min_samples_split=2`, no class weights | 0.942 | 0.956 | 0.945 |
| Logistic regression | 12 | `C=1`, `class_weight=balanced` | 0.954 | 0.955 | **0.950** |

The training and test scores are close for both models, so neither is overfitting. The logistic regression scored the higher test ROC-AUC and was **chosen for the app**.

- **Reproducibility:** The seed is fixed at 42 for the data, the split, and the models.

### 5. Evaluation results

Results on the **600 held-out simulated items** (threshold 0.5):

| Model | Accuracy | Precision | Recall | F1 | ROC-AUC |
|---|---:|---:|---:|---:|---:|
| Baseline `days_until_expiry <= 3` | 0.867 | 0.793 | 0.864 | 0.827 | n/a |
| Decision tree (depth 5) | 0.873 | **0.811** | 0.855 | 0.833 | 0.945 |
| **Logistic regression (app)** | **0.888** | 0.787 | **0.955** | **0.863** | **0.950** |

**Early warnings.** This is the main reason for the model. The "3 days left" rule can never warn about an item with more than 3 days left. Of the 30 test items that were thrown away while they still had **more than 3 days left**:

| Model | Caught |
|---|---:|
| Baseline | 0 of 30 (0%) |
| Decision tree | 10 of 30 (33%) |
| **Logistic regression (app)** | **21 of 30 (70%)** |

What the results show:

- **The logistic regression beats the expiry-only rule.** It catches 211 of 221 wasted items (recall 0.955, vs. 0.864), and most of the extra catches are the early warnings the rule can't give.
- **The trade-off is more false alarms.** It flags 57 items that were actually used, vs. 50 for the baseline, so its precision is slightly lower (0.787 vs. 0.793).
- **Two inputs dominate.** `days_until_expiry` accounts for most of the tree's importance, and `past_waste_rate` has by far the largest logistic regression weight (+3.01). Vegetables and dairy push risk up, while "other", protein, and grains push it down.

| | |
|---|---|
| ![Confusion matrices](ai/results/confusion_matrices.png) | ![ROC curves](ai/results/roc_curve.png) |
| Confusion matrices on the 600 test items | ROC curves for the two models |
| ![Feature importance and LR weights](ai/results/feature_importance.png) | ![Decision tree](ai/results/decision_tree.png) |
| Tree importance and logistic regression weights (+ = more risk) | First 3 levels of the decision tree |

### 6. Deployment to Dart and app integration

The app computes:

```text
risk = sigmoid( intercept
              + Σ weight[f] × value[f]     for the 4 numeric features
              + category[item.category]
              + storage_location[item.storage] )
```

| Step | Artifact |
|---|---|
| Train, evaluate, and export the model | [`ai/waste_risk_model.ipynb`](ai/waste_risk_model.ipynb) (step 8 writes `waste_risk_model.json` and `test_cases.json`) |
| Model weights bundled with the app | [`assets/models/waste_risk_model.json`](assets/models/waste_risk_model.json) |
| Load the model, build the six inputs from a `PantryItem`, predict risk and level | [`lib/services/waste_risk_service.dart`](lib/services/waste_risk_service.dart) (`WasteRiskService`, `WasteRiskModel`, `WasteRiskInput`) |
| Event logging, per-category `past_waste_rate`, "Use First!" ordering | [`lib/providers/pantry_provider.dart`](lib/providers/pantry_provider.dart) (`pastWasteRate`, `riskFor`), [`lib/database/db_helper.dart`](lib/database/db_helper.dart) |
| UI | [`lib/widgets/waste_risk_badge.dart`](lib/widgets/waste_risk_badge.dart), [`lib/widgets/removal_outcome_dialog.dart`](lib/widgets/removal_outcome_dialog.dart), [`lib/screens/pantry_screen.dart`](lib/screens/pantry_screen.dart), [`lib/screens/expiry_tracker_screen.dart`](lib/screens/expiry_tracker_screen.dart) |
| Database | [`supabase/migrations/`](supabase/migrations/): parent schema (with RLS, grants, and storage buckets for a new project) and `pantry_events` |
| Test data for the badges | [`supabase/seed_waste_risk_test.sql`](supabase/seed_waste_risk_test.sql) |

If the model file fails to load, the app keeps working and simply shows no risk badges.

### 7. Testing

The notebook checks that a plain-Python rebuild of each model matches scikit-learn on all 600 test items (largest difference: **0.000001** for the logistic regression, **0.000047** for the tree). It then saves 10 test cases (4 hand-picked, 6 random from the test set) for the app.

The Flutter test suite runs those same cases against the Dart code. **All 12 tests pass** (`flutter test`):

| Test file | What it checks |
|---|---|
| [`test/waste_risk_service_test.dart`](test/waste_risk_service_test.dart) | Level thresholds; mapping a `PantryItem` to the six inputs (no expiry → 30, cold start → 0.3, expired → negative days, age never negative); the bundled model loads; unsupported model types are rejected; **the Dart model matches the notebook's 10 test cases within 0.01** |
| [`test/pantry_waste_events_test.dart`](test/pantry_waste_events_test.dart) | Cold start uses 0.3, then `discarded / total`; risk rises with waste history and high-risk items move to "Use First!"; *Added by mistake* doesn't count; rows from the parent schema are read correctly |
| [`test/widget_test.dart`](test/widget_test.dart) | The splash screen renders |

Test cases from the notebook ([`test/fixtures/waste_risk_test_cases.json`](test/fixtures/waste_risk_test_cases.json)):

| Category | Storage | Days left | Days since added | Qty | Past waste rate | Risk | Level |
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

---

## Workflow and Architecture

```mermaid
flowchart LR
    subgraph ML["ai/  Waste Risk Predictor training (Colab / Jupyter)"]
        G["Simulated dataset (3,000 items)"] --> T["Baseline + GridSearchCV: tree and logistic regression"]
        T --> EV["Evaluation and charts"]
        T --> EX["waste_risk_model.json + test_cases.json"]
    end

    subgraph APP["Flutter app  lib/"]
        RD["Pantry / Expiry Tracker: used or thrown away"] --> PP["PantryProvider"]
        PP --> RATE["past_waste_rate per category"]
        RATE --> WR["WasteRiskService"]
        WR --> UI["Risk badges and Use First! banner"]
    end

    DB[("Supabase: pantry_events, user_waste_rates")]

    EX --> WR
    PP <--> DB
    DB -. "future: export CSV and retrain" .-> T
```

- **Solid arrows** show what runs today.
- **The dotted arrow** shows a designed but not yet executed step: retraining on real `pantry_events` once enough history exists.

---

## Technology Stack

| Area | Technology | Role in this repository |
|---|---|---|
| **Mobile Development** | Dart (SDK ^3.14), Flutter | App UI and logic. On-device model inference in plain Dart. |
| | `provider`, `image_picker`, `intl`, `flutter_dotenv`, `sqflite` | State management, photo capture, date formatting, `.env` loading, local storage |
| **Backend and Database** | Supabase (`supabase_flutter`), PostgreSQL | Auth, `pantry_items`, `user_profiles`, `pantry_events` and `user_waste_rates` (RLS), Storage buckets |
| **Machine Learning** | Python, scikit-learn, NumPy, pandas, matplotlib, Jupyter / Google Colab | `ai/` simulation, tuning, training, evaluation, export |
| **Testing** | `flutter_test` | Model, event-log, and widget tests (`test/`) |
| **Development Tools** | VS Code, Android Studio, Figma, Git and GitHub | Editing, Android SDK and emulator, UI prototyping, version control |

---

## Repository Structure

```text
dormigo/
├── Dormigo.png                 # Project banner
├── ai/                         # [fork] Waste Risk Predictor training
│   ├── waste_risk_model.ipynb  # Simulation → tuning → evaluation → export
│   └── results/                # Charts exported from the notebook
├── assets/models/              # [fork] waste_risk_model.json (weights the app loads)
├── lib/                        # Flutter application
│   ├── database/               # Supabase data access (db_helper) and seed data
│   ├── models/                 # PantryItem, Recipe, Equipment
│   ├── providers/              # Auth, pantry (+ waste history and risk [fork]), recipes
│   ├── screens/                # Pantry, Expiry Tracker, Recipes, Cooking Guide, Waste Stats, Amigo, ...
│   ├── services/               # [fork] waste_risk_service.dart
│   ├── utils/  widgets/        # Theme, constants, shared UI (+ risk badge, removal dialog [fork])
│   └── main.dart               # Loads .env, initializes Supabase and the model, starts the app
├── supabase/                   # [fork] Migrations (parent schema, pantry_events) and test seed
├── test/                       # Model, event-log, and widget tests (+ fixtures/ test cases [fork])
├── android/  web/  windows/    # Flutter platform runners
├── .env.example                # Supabase URL / key template
└── pubspec.yaml
```

`[fork]` marks content added after forking from the original repository.

---

## Installation and Setup

### 1. Mobile application

**Prerequisites:**

- Flutter SDK with Dart ≥ 3.14
- Android Studio (Android SDK and emulator) or a physical Android device
- Git
- A Supabase project

```bash
git clone https://github.com/ailadonayre/dormigo.git
cd dormigo
flutter pub get
```

**Configure Supabase.** `pubspec.yaml` bundles `.env.local` as an asset, so create the file before building:

```bash
cp .env.example .env.local
```

```dotenv
SUPABASE_URL=https://<your-project>.supabase.co
SUPABASE_ANON_KEY=<your-anon-or-publishable-key>
```

If no valid configuration is found, the app starts without Supabase.

**Database.** Apply the migrations with `supabase db push`, or paste them into the Supabase SQL editor in this order:

1. `supabase/migrations/20261206000000_parent_schema.sql`: the parent project's tables, plus the RLS policies, grants, and storage buckets a **new** project needs. Skip the extra parts if you're using the parent project, which already has them.
2. `supabase/migrations/20261207000000_pantry_events.sql`: the event log and the `user_waste_rates` view.

**Optional test data.** To see a mix of high, medium, and low badges, sign up in the app, then run:

```bash
psql "$SUPABASE_DB_URL" -v email=you@example.com -f supabase/seed_waste_risk_test.sql
```

**Run, test, and build:**

```bash
flutter run                      # on a connected device or emulator
flutter test                     # model, event-log, and widget tests
flutter build apk --release      # → build/app/outputs/flutter-apk/app-release.apk
```

### 2. Waste Risk Predictor (`ai/`)

1. Open [`ai/waste_risk_model.ipynb`](ai/waste_risk_model.ipynb) in Google Colab (every library it uses is preinstalled) or in a local Jupyter environment with `numpy`, `pandas`, `matplotlib`, and `scikit-learn`.
2. Run all cells (**Runtime → Run all** in Colab). It writes `waste_dataset.csv`, `model.json`, `waste_risk_model.json`, and `test_cases.json`.
3. Copy the outputs into the app:

   | Notebook output | Copy to |
   |---|---|
   | `waste_risk_model.json` | `assets/models/waste_risk_model.json` |
   | `test_cases.json` | `test/fixtures/waste_risk_test_cases.json` |

4. Run `flutter test` to confirm the app reproduces the notebook's predictions.

To experiment, change `N_ROWS`, `CATEGORY_EFFECT`, or `STORAGE_EFFECT` in step 1 of the notebook.

---

## Project Scope and Limitations

### Application (original scope)

- **Platform:** Designed primarily for Android. Behaviour may vary with device and OS version.
- **Internet dependency:** Supabase sync and authentication need a connection.
- **AI identification accuracy:** Food identification may give inaccurate or incomplete results depending on image quality, lighting, and food similarity.
- **Manual data entry:** Users are responsible for accurate quantities and expiry dates.
- **Limited recipe collection:** The initial recipe database is designed to contain at least 30 seeded recipes.
- **Equipment:** Recipe filtering is limited to the supported dorm appliances.
- **Food safety:** DORMIGO does not determine whether food is safe to eat. Users must follow proper food handling and storage practices.

### Waste Risk Predictor

- **Simulated training data:** The model learns the rules written into the simulator, so its reported metrics are optimistic and do not describe real students.
- **Quantity is not unit-aware:** The model was trained on quantities from 0.5 to 5, but the app passes the raw number in whatever unit was entered. An item entered in grams (for example, 500 g of chicken) gets a very large quantity and scores close to **100% risk** even with 30 days left. Quantities need to be normalized per unit before they reach the model.
- **Coarse personal history:** `past_waste_rate` is per category, not per food, and jumps straight from the 0.3 default to the user's own rate after a single event, with no smoothing.
- **Precision vs. recall:** At 0.5 the model favours catching waste (recall 0.955) over avoiding false alarms (precision 0.787). About 1 in 5 flagged items would actually have been used.
- **Binary outcomes:** Partial use is not modelled.
- **Food Waste Monitor:** The statistics screen still shows the original placeholder values. It does not yet read `pantry_events`.

---

## Future Enhancements

These items are **planned, not implemented.**

**From the original roadmap:**

- Advanced AI food identification
- Personalized recipe recommendations
- Smart expiration notifications
- Nutritional information
- Budget and grocery tracking
- Offline access
- Richer food waste analytics

**Machine learning follow-ups:**

- Normalize `quantity` per unit (for example, divide by a typical amount for that unit) and retrain.
- Retrain on real `pantry_events` once enough history exists, and evaluate with a time-based split.
- Add per-food history and smooth `past_waste_rate` toward the category average for users with few events.
- Check calibration, so a "70%" risk really means about 7 in 10 such items are thrown away.
- Connect the Food Waste Monitor's statistics to `pantry_events`.
- Measure whether the risk badges actually reduce discards.

---

## Developers and Acknowledgements

### Original DORMIGO team

DORMIGO was developed by a team of students as part of an academic software development project.

| Name | GitHub |
|------|--------|
| Nikki C. Limboc | [@nikkibuttowsk](https://github.com/nikkibuttowsk) |
| Chloe Yzabelle M. Gonzaga | [@chlyzbll](https://github.com/chlyzbll) |
| Jisselle Mae M. Silla | [@ellemrsgn27](https://github.com/ellemrsgn27) |
| Lance T. Buenviaje | [@LncBnvj](https://github.com/LncBnvj) |

### Fork contributions (AI extension)

| Contributor | GitHub | Contribution |
|---|---|---|
| Aila Roshiele Donayre | [@ailaroshiele](https://github.com/ailaroshiele) | App integration: `pantry_events` and `user_waste_rates`, `WasteRiskService`, risk badges, "Use First!" ordering, migrations, tests; README documentation |
| Gil Bryan Guillermo | [@gritzoogil](https://github.com/gritzoogil) | Model training notebook, trained weights, and test cases (`ai/`) |
| Lenard Andrei Panganiban | [@LenardAndrei](https://github.com/LenardAndrei) | README documentation |
| Vince Anjo Villar | [@FerosC101](https://github.com/FerosC101) | AI application documentation |

### Acknowledgements

We would like to express our sincere gratitude to our project adviser for the continuous guidance, valuable insights, encouragement, and support throughout the development of DORMIGO.

We also extend our appreciation to our instructors, classmates, and everyone who shared their knowledge and provided assistance during the planning, development, and improvement of the application.

This project would not have been possible without the collaboration, dedication, and shared efforts of every member of the development team.

---

## License

```text
MIT License
Copyright (c) 2026 FundForest Development Team

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

---

## References

**Methods**

- Pedregosa, F., et al. (2011). Scikit-learn: Machine learning in Python. *JMLR, 12*, 2825–2830.
- Breiman, L., Friedman, J., Olshen, R., & Stone, C. (1984). *Classification and Regression Trees*. Wadsworth.
- Hosmer, D. W., Lemeshow, S., & Sturdivant, R. X. (2013). *Applied Logistic Regression* (3rd ed.). Wiley.

**Flutter resources**

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter documentation](https://docs.flutter.dev/)

<br>

<div align="center">

<i>DORMIGO: Making every ingredient count, one meal at a time.</i>

</div>
