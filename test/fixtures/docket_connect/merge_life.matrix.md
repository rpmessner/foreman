| state | event | result | effects |
| --- | --- | --- | --- |
| discovering | reconcile | stay | discover_pull() |
| discovering | ask | -> waiting |  |
| discovering | answer | invalid |  |
| discovering | dispatch | invalid |  |
| discovering | stop | stay | drop_intent() |
| waiting | reconcile | ignored |  |
| waiting | ask | invalid |  |
| waiting | answer [sent_back?] | stay | return_to_build() |
| waiting | answer | -> checking |  |
| waiting | dispatch | invalid |  |
| waiting | stop | stay | drop_intent() |
| checking | reconcile | stay | check_answer() |
| checking | ask | -> waiting |  |
| checking | answer | invalid |  |
| checking | dispatch | -> dispatched |  |
| checking | stop [already_merged?] | stay |  |
| checking | stop | stay | drop_intent() |
| dispatched | reconcile | stay | verify_dispatch() |
| dispatched | ask | invalid |  |
| dispatched | answer | invalid |  |
| dispatched | dispatch | invalid |  |
| dispatched | stop | ignored |  |
