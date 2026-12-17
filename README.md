# pr_score

Scores a list of commits for **review complexity** and **commit message clarity**.

Raw line counts lie: a 600-line rename is easier to review than 40 lines of new logic. So
`pr_score` first computes an **effective size**, the amount of *distinct* change a reviewer
has to reason about, and builds every other score on top of it.

## Install

```fish
gem build pr_score.gemspec; and gem install pr_score-*.gem
# or, in a Gemfile
gem "pr_score", path: "path/to/pr_score"
```

Ruby ≥ 3.2, no runtime dependencies (shells out to `git`).

## CLI

```fish
pr_score                          # main..HEAD (falls back to master)
pr_score origin/main..my-branch
pr_score abc123 def456            # specific commits
pr_score -C ~/code/app --json main..HEAD
pr_score --max-complexity 10 --min-clarity 0.6   # exit 1 when over budget (CI gate)
```

Output for the last 12 commits of [rack](https://github.com/rack/rack):

```
PR complexity: 8.33 (moderate)   clarity: min 0.45 / avg 0.94   effective lines: 494.1 of 684 raw

  07de23cdef load  7.59  clarity 0.95  eff  147.2  (novel 146, moved 6, subst 0, rep 19, noise 0)  Use a RFC 9110-based parser…
  b432304e8d load  5.39  clarity 0.45  eff   41.0  (novel 41, moved 0, subst 0, rep 0, noise 0)  Update security-triage and…
  ...
Suggestions:
  - b432304e8d: Effective change is 41 lines but there is no body explaining why
```

Exit codes: `0` ok, `1` a threshold was exceeded, `2` git/usage error.

## Library

```ruby
require "pr_score"

report = PrScore.score("main..HEAD", repo: "~/code/app")
report.complexity   # => 8.33
report.grade        # => :moderate
report.clarity_min  # => 0.45
report.suggestions  # => ["… consider splitting it", …]
report.to_h         # everything, JSON-friendly

# Without a repo: build commits yourself (e.g. from the GitHub API)
commit = PrScore::Commit.new(sha: "abc", subject: "Add retry", body: "", diff: unified_diff_text)
PrScore::Report.new([commit]).complexity
```

## How it scores

### Effective size (per commit)

Every changed line goes through this pipeline, in order:

| Bucket | What | Cost |
|---|---|---|
| noise | lockfiles, `db/schema.rb`, snapshots, `vendor/`, minified assets, SVGs | 0 |
| moved | a deleted line that reappears as added (whitespace-insensitive): moves, re-indents | 0.05 / line |
| substituted | -/+ pairs in a hunk differing by the **same token edit** (`find_by → find_by!`, `(a) → (a, strict: true)`), ≥ 3 occurrences | 2 per distinct edit |
| repeated | the same line added/removed ≥ 3 times (magic comment in 300 files) | first copy 1, rest 0.05 |
| novel | everything else | 1 / line |

Blank lines are ignored. The report also includes a `compression_ratio` (deflated size ÷ raw
size of the relevant diff) as a cheap independent repetitiveness signal.

### Load

```
weight = effective_size × (1 + 0.15 × (dirs_touched − 1))   # dirs: two levels deep
load   = log2(1 + weight)
```

The log means the 500th line costs less attention than the 5th.

### PR complexity

```
complexity = log2(1 + max_weight + 0.3 × Σ other_weights)
```

The heaviest commit counts in full and the others are discounted: a PR split into atomic
commits can be reviewed one commit at a time, so it scores lower than the same change
squashed. A single-commit PR's complexity equals that commit's load.

Grades: `trivial` < 3 ≤ `easy` < 6 ≤ `moderate` < 9 ≤ `hard` < 12 ≤ `very_hard`.

### Clarity (per commit, 0..1)

`1 − Σ penalties`. Conventional-commit (`feat(api):`) and ticket (`ABC-123:`) prefixes are
stripped first, and trailing refs like `(#2597)` don't count toward subject length.

| Check | Penalty |
|---|---|
| empty subject | 1.0 |
| `fixup!` / `squash!` left in history | 0.5 |
| vague subject (`fix`, `wip`, `update`, one word…) | 0.4 |
| **no body although effective size > 30** | 0.35 |
| subject > 72 chars | 0.15 |
| not imperative (`Added`, `Fixing`) | 0.1 |
| trailing period | 0.05 |
| body lines > 72 chars (URLs, code and quotes exempt) | 0.05 |

Reported as `min` (the worst commit) and `avg`, and kept separate from complexity so a
well-written monster PR doesn't look fine.

### Flags

- `mixed_mechanical`: a substitution cluster next to ≥ 10 novel lines (the "rename + sneaky
  fix" commit). Suggests splitting.
- `binary_files`, `mostly_noise`.

## Configuration

```ruby
PrScore.configure do |c|
  c.noise_patterns << %r{\Aapp/assets/builds/}
  c.body_required_above = 50
  c.min_cluster_size = 5
  c.grades = { easy: 5, moderate: 8, hard: 11, very_hard: Float::INFINITY }
end
```

All knobs live in `PrScore::Config`.

## Not yet

- An LLM judge for "does the body explain *why*". This is the one clarity check heuristics can't do.
- Atomicity beyond `mixed_mechanical` (e.g. a refactor and a behavior change in one commit).
- GitHub API loader (`PrScore::Commit` is source-agnostic, so this is a thin adapter).

## Development

```fish
bundle install; and bundle exec rake
```
