"""Return recorded loop_record.py tally output without reading fixture loops."""
import sys
from pathlib import Path

if sys.argv[1:3] != ['tally', '--json']:
    sys.exit('expected tally --json')
sys.stdout.write(Path('tally.json').read_text(encoding='utf-8'))
