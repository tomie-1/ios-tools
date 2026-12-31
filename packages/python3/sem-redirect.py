"""Keep POSIX semaphore names in the kernel namespace, outside file mapping."""
from pathlib import Path
import sys

source = Path(sys.argv[1]).read_text()
anchor = "    g_processed_count++;"
if source.count(anchor) != 1:
    raise SystemExit("Unexpected symredirect processSymbol implementation")
print(source.replace(anchor, anchor + """
    if (!strcmp(symbol, "_sem_open") || !strcmp(symbol, "_sem_unlink"))
        return false;"""))
