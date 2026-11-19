# TabA9Plus boot animation slot

Upload the two animation archives for the **TabA9Plus** target (profile
`SM-X216B`, model `SM-X216B`) into this folder:

1. `bootanimation.zip`
2. `shutdownanimation.zip`

The build engine copies them automatically into the finished ROM:

| File | Destination inside the ROM |
| --- | --- |
| `bootanimation.zip` | `/system/media/bootanimation.zip` |
| `shutdownanimation.zip` | `/system/media/shutdownanimation.zip` |

When a file is missing the build continues with the stock Samsung
animation from the base firmware. ZineROM never generates, downloads,
or substitutes a placeholder animation.

See [`target/README.md`](../../../README.md) for the full media rules.
