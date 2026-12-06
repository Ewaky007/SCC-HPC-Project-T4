### Profil MPI profile_cpu_cpu-vec_N4_np1152_851776
1152 rangs MPI sur 4 noeud(s) -- outil : libmpiprof (PMPI)

**Top 3 -- tous les rangs**

| # | par nombre d'appels | appels | par temps | temps cumule (s) |
|---|---|---|---|---|
| 1 | MPI_Isend | 72,422,670 | MPI_File_open | 76181.039 |
| 2 | MPI_Irecv | 72,422,670 | MPI_Waitall | 24641.857 |
| 3 | MPI_Waitall | 12,006,110 | MPI_File_write_at | 1800.131 |

**Top 3 -- rangs 1..N-1 (sans le rang 0 coordinateur)**

| # | par nombre d'appels | appels | par temps | temps cumule (s) |
|---|---|---|---|---|
| 1 | MPI_Isend | 72,416,420 | MPI_File_open | 76121.371 |
| 2 | MPI_Irecv | 72,416,420 | MPI_Waitall | 24593.801 |
| 3 | MPI_Waitall | 11,996,106 | MPI_File_write_at | 1799.693 |

Part du temps dans MPI : min 55.6 %  /  moyenne 67.0 %  /  max 99.5 %  (rang 0 : 99.5 %)

