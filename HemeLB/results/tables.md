# HemeLB -- resultats (genere par make_figures.py)

## Scalabilite (Aneurysm-VIRTUAL)

| mode | noeuds | rangs | MLUPS total | MLUPS/coeur ou /GPU | speedup | efficacite |
|---|---|---|---|---|---|---|
| cpu | 1 | 288 | 1352.0 | 4.711 | 1.00 | 100 % |
| cpu | 2 | 576 | 2561.3 | 4.454 | 1.89 | 95 % |
| cpu | 4 | 1152 | 4804.3 | 4.174 | 3.55 | 89 % |
| gpu | 1 | 5 | 12496.1 | 3124.032 | 1.00 | 100 % |
| gpu | 2 | 9 | 24257.2 | 3032.149 | 1.94 | 97 % |
| gpu | 4 | 17 | 43947.3 | 2746.707 | 3.52 | 88 % |

## Effet du nombre de rangs MPI (CPU, 1 noeud)

| rangs | MLUPS | MLUPS/coeur |
|---|---|---|
| 36 | 312.0 | 8.915 |
| 72 | 740.8 | 10.434 |
| 144 | 1201.1 | 8.399 |
| 288 | 1352.0 | 4.711 |

## (b) CPU: stability monitoring

| serie | 1 noeud(s) | 2 noeud(s) | 4 noeud(s) |
|---|---|---|---|
| with <monitoring> | 1352.0 | 2561.3 | 4804.3 |
| without <monitoring> | 1536.8 | - | 4010.1 |

## (c) CPU: vectorisation

| serie | 1 noeud(s) | 2 noeud(s) | 4 noeud(s) |
|---|---|---|---|
| auto-vectorised (-O3) | 1352.0 | 2561.3 | 4804.3 |
| -fno-tree-vectorize | 1352.0 | - | 3524.6 |

## (d) GPU: output frequency

| serie | 1 noeud(s) | 2 noeud(s) | 4 noeud(s) |
|---|---|---|---|
| 10x more | 7805.1 | 15860.5 | 29631.5 |
| reference | 12496.1 | 24257.2 | 43947.3 |
| 10x less | 13231.2 | 25586.7 | 48514.4 |
| no output | 13594.7 | 26017.2 | 45068.0 |

## GPU : 4N+1 rangs (tous les GPU calculent) vs 4N rangs

| noeuds | 4N+1 | 4N |
|---|---|---|
| 1 | 12496.1 | 9896.9 |
| 4 | 43947.3 | 41237.2 |

## GPU : 1, 2, 4 GPU sur un noeud

| GPU | MLUPS | MLUPS/GPU |
|---|---|---|
| 2 | 6360.5 | 3180.2 |
| 4 | 12496.1 | 3124.0 |

