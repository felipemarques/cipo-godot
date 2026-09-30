# Graph Report - godot  (2026-09-30)

## Corpus Check
- 2 files · ~5,911 words
- Verdict: corpus is large enough that graph structure adds value.

## Summary
- 20 nodes · 19 edges · 2 communities
- Extraction: 100% EXTRACTED · 0% INFERRED · 0% AMBIGUOUS
- Token cost: 0 input · 0 output

## Graph Freshness
- Built from commit: `bd7c416a`
- Run `git rev-parse HEAD` and compare to check if the graph is stale.
- Run `graphify update .` after code changes (no API cost).

## Community Hubs (Navigation)
- Cipó Livre (Godot)
- serve_web.py

## God Nodes (most connected - your core abstractions)
1. `Cipó Livre (Godot)` - 13 edges
2. `Handler` - 3 edges
3. `addresses()` - 2 edges
4. `certificate()` - 2 edges
5. `Rodar` - 1 edges
6. `Editando no Godot` - 1 edges
7. `Casas na árvore e trilhas` - 1 edges
8. `Outros indígenas` - 1 edges
9. `Controles` - 1 edges
10. `Menu` - 1 edges

## Surprising Connections (you probably didn't know these)
- None detected - all connections are within the same source files.

## Import Cycles
- None detected.

## Communities (2 total, 0 thin omitted)

### Community 0 - "Cipó Livre (Godot)"
Cohesion: 0.14
Nodes (13): Ainda não portado, Android, Casas na árvore e trilhas, Cipó Livre (Godot), Controles, Desempenho, Editando no Godot, Estrutura (+5 more)

### Community 1 - "serve_web.py"
Cohesion: 0.40
Nodes (3): addresses(), certificate(), Handler

## Knowledge Gaps
- **12 isolated node(s):** `Rodar`, `Editando no Godot`, `Casas na árvore e trilhas`, `Outros indígenas`, `Controles` (+7 more)
  These have ≤1 connection - possible missing edges or undocumented components.

## Suggested Questions
_Questions this graph is uniquely positioned to answer:_

- **What connects `Rodar`, `Editando no Godot`, `Casas na árvore e trilhas` to the rest of the system?**
  _12 weakly-connected nodes found - possible documentation gaps or missing edges._
- **Should `Cipó Livre (Godot)` be split into smaller, more focused modules?**
  _Cohesion score 0.14285714285714285 - nodes in this community are weakly interconnected._