# pr_score

Scores a commit, or a list of commits such as a PR, for **review complexity** and
**message clarity**.

It works on commits, diffs and plain text. It knows nothing about GitHub or any other system,
so you can feed it from wherever your PRs live.

Raw line counts lie: a 600-line rename is easier to review than 40 lines of new logic. So
`pr_score` first computes an **effective size**, the amount of *distinct* change a reviewer
has to reason about, and builds every other score on top of it.

## What is a good score

| Score | What it measures | Better when | Good | Acceptable | Worth a look |
|---|---|---|---|---|---|
| complexity | effort to review a PR, a commit or a diff | **lower** | below 6 | 6 to 9 | 9 or more: it could be split |
| clarity | how well a message explains the change | **higher** | 100% | 80% or more | below 80%: the message could be clearer |

Each complexity has a grade, so you don't need to remember the numbers:

| Grade | Complexity |
|---|---|
| Trivial | below 3 |
| Very easy | 3 to 4.5 |
| Easy | 4.5 to 6 |
| Moderate | 6 to 9 |
| Hard | 9 to 12 |
| Very hard | 12 or more |

To give an idea: among the latest merged PRs, 55 of 60 in Rails and 61 of 80 in Opal have a
complexity below 6. Only 7 of those 140 reach 9.

Each point of complexity is about twice the work, so 9 is roughly eight times 6. One line of
new code scores 1, 30 lines about 5, 60 lines about 6, 500 lines about 9.

These are starting points, not rules. A PR of 9 can be fine when the change can't be split. The
suggestions are guesses too: what looks like a mechanical edit can be boilerplate, such as
documentation comments. That is why they say "looks like" and "could".

## Install

```fish
gem build pr_score.gemspec; and gem install pr_score-*.gem
# or, in a Gemfile
gem "pr_score", github: "nebulab/pr_score"
```

Ruby ≥ 3.2, no runtime dependencies (shells out to `git`).

## CLI

```fish
pr_score                          # your branch: origin/HEAD..HEAD, or main..HEAD
pr_score origin/main..my-branch
pr_score --base main --head my-branch
pr_score abc123 def456            # specific commits
pr_score -C ~/code/app --json main..HEAD
pr_score --max-complexity 10 --min-clarity 0.6   # exit 1 when over budget (CI gate)
```

Add the PR title and description to check them too. Each one is optional:

```fish
pr_score --title "Add retry to the webhook" --description "Stripe times out." main..HEAD
pr_score --description-file description.md main..HEAD
pbpaste | pr_score --description-file - main..HEAD
```

Output for a merged PR of [Opal](https://github.com/opal/opal/pull/2793), shortened. It ran with the title only, so the
missing description is expected:

```
PR complexity: Moderate (7.54), good is below 6   message clarity: min 100%, average 100%   effective lines: 199.25 of 1057 raw
Final diff: Moderate (8.07)   effective lines: 185.25
Title and description: clarity 65%

  2d39f2a9dd Easy (5.13)        clarity 100%  eff   34.0  (novel 34, test 0, moved 0, subst 0, rep 0, noise 774)  Make bin/setup work…
  7496853425 Moderate (7.41)    clarity 100%  eff  147.2  (novel 140, test 0, moved 8, subst 28, rep 17, noise 0)  Fix the broken…
  ...
Suggestions:
  - Title and description: Effective change is 185 lines and there is no body; a short why could help
```

Exit codes: `0` ok, `1` a threshold was exceeded or `--lint` found problems, `2` git/usage error.

### Lint

`--lint` prints only the suggestions, and exits with `1` if there are any. A clean PR prints
nothing. For example, in a `pre-push` hook:

```sh
pr_score --lint --max-complexity 10
```

### See how a score is calculated

Repeat `-v` for more detail:

| Option | Shows |
|---|---|
| `-v` | the formulas, with the real numbers |
| `-vv` | the lines, files and directories behind the numbers |
| `-vvv` | every changed line, and how it is counted |

Each commit is printed as soon as it is ready. It goes to stderr, so it works with `--json` and
pipes too.

````
$ pr_score -vv main..HEAD
7496853425 Fix the broken commands in HACKING.md
  lines      224 = 0 noise + 8 moved + 28 substituted + 17 repeated + 0 test + 140 novel + 31 blank
  effective  147.25 = 140 novel + 0.5 × 0 test + 0.05 × 8 moved + 0.05 × 17 repeated + 2 × 3 distinct edits
             edits: 7× bundle exec → bin /, 4×  → console, 3×  → sh
             repeated: 8× ```sh, 6× ```, 3× Calculating -------------------------------------
             novel: 134× HACKING.md, 6× .github/PULL_REQUEST_TEMPLATE.md
             directories: .github, .
  weight     169.34 = 147.25 × (1 + 0.15 × 1 extra directories)
  complexity 7.41 = log2(1 + 169.34)
  clarity    100% = 100%
...
total
  complexity 7.54 = log2(1 + 169.34 heaviest commit + 0.3 × 52.0 other commits)
````

### Combine it with other commands

With `-` it reads stdin, and recognizes three inputs:

| Input | Example | Needs the repository |
|---|---|---|
| patches: commits with message and diff | `git format-patch --stdout main`, `gh pr diff 42 --patch` | no |
| a diff, with no message to check | `git diff --cached`, `gh pr diff 42` | no |
| commits, one per line | `git log --oneline --no-merges -5`, `git rev-list --no-merges main..` | yes |

```sh
# what you are about to commit
git diff --cached | pr_score -

# a PR on GitHub, without a clone
gh pr diff 42 --patch | pr_score -

# the same, with title and description
gh pr diff 42 --patch | pr_score --lint \
  --title "$(gh pr view 42 --json title --jq .title)" \
  --description "$(gh pr view 42 --json body --jq .body)" -

# a local branch, with the description of its PR
gh pr view --json body --jq .body | pr_score --base main --description-file -

# all your open PRs
gh pr list --author @me --json number --jq '.[].number' | while read -r pr; do
  echo "#$pr $(gh pr diff "$pr" --patch | pr_score - | head -1)"
done

# only the hard commits
pr_score --json | jq -r '.commits[] | select(.load > 6) | "\(.load) \(.subject)"'
```

The final diff is not in the patches, so its score is there only when you score a repository.

## Library

From a git repository:

```ruby
require "pr_score"

commit = PrScore.commit("abc123", repo: "~/code/app")
commit.load         # => 5.13
commit.grade        # => :easy
commit.rating       # => "Easy (5.13)"
commit.clarity      # => 1.0

report = PrScore.score("main..HEAD", repo: "~/code/app", title: "Add retry", description: "Stripe times out.")
report.complexity       # => 7.54, the total for the list of commits
report.grade            # => :moderate
report.clarity_min      # => 1.0
report.final_diff.load  # => 8.07
report.message.clarity  # => 1.0, for the title and description
report.suggestions      # => ["… it could be worth splitting", …]
report.to_h             # everything, JSON-friendly
```

From your own data, without a repository. Only the commits are required:

```ruby
commits = [PrScore::Commit.new(sha: "abc", subject: "Add retry", body: "", diff: unified_diff_text)]

PrScore::CommitScore.new(commits.first).load
PrScore::Report.new(commits, final_diff: unified_diff_text, title: "Add retry", description: "…").complexity
```

`PrScore::Patches.parse(text)` reads the commits from the output of `git format-patch --stdout`.

## How it scores

### Effective size (per commit)

Every changed line goes through this pipeline, in order:

| Bucket | What | Cost |
|---|---|---|
| noise | lockfiles, `db/schema.rb`, snapshots, `vendor/`, minified assets, SVGs | 0 |
| moved | a deleted line that reappears as added (whitespace-insensitive): moves, re-indents | 0.05 / line |
| substituted | -/+ pairs in a hunk differing by the **same token edit** (`find_by → find_by!`, `(a) → (a, strict: true)`), ≥ 3 occurrences | 2 per distinct edit |
| repeated | the same line added/removed ≥ 3 times (magic comment in 300 files) | first copy 1, rest 0.05 |
| test | new lines in test files: a `spec/`, `test/`, `tests/`, `__tests__/` or `cypress/` folder, or a name like `test_a.py`, `a_test.go`, `a.spec.ts` | 0.5 / line |
| novel | everything else | 1 / line |

Blank lines are ignored. The report also includes a `compression_ratio` (deflated size ÷ raw
size of the relevant diff) as a cheap independent repetitiveness signal.

### Commit complexity

```
weight     = effective_size × (1 + 0.15 × (dirs_touched − 1))   # dirs: two levels deep
complexity = log2(1 + weight)
```

In Ruby and in the JSON it is called `load`, for cognitive load.

The log means the 500th line costs less attention than the 5th.

### PR complexity

```
complexity = log2(1 + max_weight + 0.3 × Σ other_weights)
```

The heaviest commit counts in full and the others are discounted: a PR split into atomic
commits can be reviewed one commit at a time, so it scores lower than the same change
squashed. A PR of one commit has the same complexity as the commit.

### Grades

The PR, each commit and the final diff have a grade, on the same scale:

`trivial` < 3 ≤ `very_easy` < 4.5 ≤ `easy` < 6 ≤ `moderate` < 9 ≤ `hard` < 12 ≤ `very_hard`

### Final diff

The diff that is left once all the commits are applied. It has its own complexity, and it does
not change the one of the PR. Compare the two:

- **Final diff harder than the PR**: the commits make the PR easier to review. Read it
  commit by commit.
- **Final diff much smaller than the commits**: later commits undo earlier ones. Below half of
  their effective size, the report suggests a squash.

A list of commits that don't follow each other has no final diff.

### Clarity (per commit)

`100% − Σ penalties`. In Ruby, in the JSON and in `--min-clarity` it goes from 0 to 1.
Conventional-commit (`feat(api):`) and ticket (`ABC-123:`) prefixes are stripped first, and
trailing refs like `(#2597)` don't count toward subject length.

| Check | Penalty |
|---|---|
| empty subject | 100% |
| `fixup!` / `squash!` left in history | 50% |
| vague subject (`fix`, `wip`, `update`, one word…) | 40% |
| **no body although effective size > 30** | 35% |
| subject > 72 chars | 15% |
| not imperative (`Added`, `Fixing`) | 10% |
| trailing period | 5% |

Reported as `min` (the worst commit) and `avg`, and kept separate from complexity so a
well-written monster PR doesn't look fine.

The PR title and description get the same checks, as if they were the subject and body of one
commit with the final diff. Their clarity is separate too.

### Flags

- `mixed_mechanical`: a substitution cluster next to ≥ 10 new lines, tests included (the "rename + sneaky
  fix" commit). Suggests splitting.
- `binary_files`, `mostly_noise`.

## Configuration

```ruby
PrScore.configure do |c|
  c.noise_patterns << %r{\Aapp/assets/builds/}
  c.test_patterns << %r{\Ae2e/}
  c.test_line_weight = 1 # same as the other code
  c.body_required_above = 50
  c.min_cluster_size = 5
  c.undone_work_below = 0.3
  c.grades = { trivial: 2, very_easy: 3.5, easy: 5, moderate: 8, hard: 11, very_hard: Float::INFINITY }
end
```

All knobs live in `PrScore::Config`.

## Not yet

- An LLM judge for "does the body explain *why*". This is the one clarity check heuristics can't do.
- Atomicity beyond `mixed_mechanical` (e.g. a refactor and a behavior change in one commit).

## Development

```fish
bundle install; and bundle exec rake
```
