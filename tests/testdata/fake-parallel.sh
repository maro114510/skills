#!/bin/sh
# A GNU parallel that only records its use in the file PARALLEL_USED names, so a run that reaches for it is seen.
echo used >"${PARALLEL_USED}"
exit 127
