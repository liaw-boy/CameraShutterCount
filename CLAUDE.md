# CLAUDE.md

Build, test and safety rules live in [AGENTS.md](AGENTS.md); read it first.

- Build: `swift build`
- Test: `swift test` (Linux edition: `python3 -m unittest discover -s linux/tests`)
- After code changes run `graphify update .`; `graphify-out/graph.json` is committed, the rest of `graphify-out/` is ignored.
