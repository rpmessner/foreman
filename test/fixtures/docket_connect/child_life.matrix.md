| state | event | result | effects |
| --- | --- | --- | --- |
| pending | reconcile | stay | launch_child() |
| pending | launch | -> launching |  |
| pending | attached | invalid |  |
| pending | done | invalid |  |
| pending | ended | invalid |  |
| launching | reconcile | stay | find_child() |
| launching | launch | invalid |  |
| launching | attached | -> active |  |
| launching | done | invalid |  |
| launching | ended | invalid |  |
| active | reconcile | ignored |  |
| active | launch | invalid |  |
| active | attached | invalid |  |
| active | done | -> retiring |  |
| active | ended | invalid |  |
| retiring | reconcile | stay | end_child() |
| retiring | launch | invalid |  |
| retiring | attached | invalid |  |
| retiring | done | invalid |  |
| retiring | ended | -> returned |  |
| returned | reconcile | ignored |  |
| returned | launch | invalid |  |
| returned | attached | invalid |  |
| returned | done | invalid |  |
| returned | ended | invalid |  |
