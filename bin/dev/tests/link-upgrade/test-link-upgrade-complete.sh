#!/bin/bash
# run the complete isolated link-upgrade test

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
exec "$SCRIPT_DIR/test-link-upgrade-client.pl" "$@"

#,,..,..,,,.,,.,,,,.,,,..,,.,,,.,,..,,..,,,,,,..,,...,...,,..,,,,,,,.,.,,,,.,,
#CRO7KPPO3KQG5ZA5XLIU6JJ4RNGFIGDB2KYPTI55TALX35SXHRZRFD4MIO5EZ7LVWYYPH7EQ4RLW2
#\\\|5SNL2EFYHCVQCFXLQ2PJLCIUYSBQ6FNIWBYIZFTVECXYI6CN3Y4 \ / AMOS7 \ YOURUM ::
#\[7]I5SILIO36DYWKZD4ZYGNUEG26XOW5HZSY65XHWF7Z5UPAUQTE4DA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
